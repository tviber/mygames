import {
  CHARACTERS,
  CUTSCENES,
  ENCOUNTERS,
  EQUIPMENT,
  INTRO_SLIDES,
  ITEMS,
  ROOMS,
} from "./data";
import {
  activeHeroes,
  applyLoot,
  applyStoryEffects,
  clearSaveGame,
  createNewGame,
  effectiveHeroStats,
  enterRoom,
  equipItem,
  hasSaveGame,
  loadGame,
  meetsRequirement,
  partyHeroes,
  restParty,
  saveGame,
  spendItem,
  unequipSlot,
} from "./state";
import { BattleEngine } from "./battle";
import type {
  BattleReward,
  CharacterId,
  GameSettings,
  GameState,
  RoomDef,
  RoomExit,
} from "./types";
import { audio } from "./audio";
import { icon } from "./icons";
import { onOverlayCloseRequest } from "@/ui/bridge";
import {
  publishUi,
  type EquipSlot,
  type MenuTab,
  type OverlayView,
} from "@/ui/store";

type Screen = "title" | "explore" | "battle" | "ending";
type OverlayKind =
  | "none"
  | "dialogue"
  | "intro"
  | "menu"
  | "shop"
  | "prayer"
  | "help"
  | "objective"
  | "confirm"
  | "loot"
  | "reward"
  | "defeat";

interface MoveOptions {
  resume?: boolean;
  initial?: boolean;
  skipEncounter?: boolean;
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => window.setTimeout(resolve, ms));
}

function escapeHtml(value: string): string {
  return value
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#039;");
}

export class GameApp {
  private readonly toastRoot =
    document.querySelector<HTMLDivElement>("#toast-root")!;

  private screen: Screen = "title";
  private state: GameState | null = null;
  private battle?: BattleEngine;
  private busy = false;
  private saveAvailable = false;
  private titleSettings: GameSettings = {
    music: true,
    sfx: true,
    autoBattle: false,
  };
  private overlayKind: OverlayKind = "none";
  private overlayView: OverlayView = { kind: "none" };
  private storyNext?: () => void;
  private storySkip?: () => void;
  private introNext?: () => void;
  private introSkip?: () => void;
  private menuTab: MenuTab = "party";
  private menuHero?: CharacterId;
  private menuEquipSlot?: EquipSlot;
  private menuItemTarget?: CharacterId;
  private shopTab: "items" | "equipment" = "items";
  private playTimer?: number;
  private audioInitialized = false;
  private lastTick = Date.now();
  private victoryResolver?: () => void;
  private defeatResolver?: (choice: "retry" | "retreat") => void;

  init(): void {
    this.saveAvailable = hasSaveGame();
    this.render();
    document.addEventListener("click", (event) => {
      const overlayTarget = (event.target as Element).closest(
        "[data-overlay-action]"
      );
      if (overlayTarget) {
        this.handleOverlayClick(event);
        return;
      }
      this.handleClick(event);
    });
    onOverlayCloseRequest(() => this.closeOverlay());
    document.addEventListener("keydown", (event) => this.handleKeyDown(event));
    document.addEventListener(
      "pointerdown",
      () => {
        this.ensureAudio();
      },
      { once: true }
    );
    window.addEventListener("beforeunload", () => {
      if (this.state && this.screen !== "battle") saveGame(this.state);
    });
    this.lastTick = Date.now();
    this.playTimer = window.setInterval(() => this.tick(), 1000);
  }

  private currentSettings(): GameSettings {
    return this.state?.settings ?? this.titleSettings;
  }

  private ensureAudio(): void {
    if (!this.audioInitialized) {
      audio.updateSettings(this.currentSettings());
      audio.init();
      this.audioInitialized = true;
    }
    this.syncAudioTheme();
  }

  private tick(): void {
    const now = Date.now();
    const delta = Math.floor((now - this.lastTick) / 1000);
    this.lastTick = now;
    if (this.state && this.screen === "explore" && delta > 0) {
      this.state.playSeconds += delta;
    }
  }

  private render(): void {
    document.body.dataset.screen = this.screen;
    publishUi({
      screen: this.screen,
      state: this.state,
      battle: this.battle ?? null,
      overlay: this.overlayView,
      saveAvailable: this.saveAvailable,
      busy: this.busy,
      titleSettings: { ...this.titleSettings },
      menuTab: this.menuTab,
      menuHero: this.menuHero,
      menuEquipSlot: this.menuEquipSlot,
      menuItemTarget: this.menuItemTarget,
      shopTab: this.shopTab,
    });
    this.syncAudioTheme();
  }

  private setOverlay(view: OverlayView): void {
    this.overlayView = view;
    this.overlayKind =
      view.kind === "none" ? "none" : (view.kind as OverlayKind);
    this.render();
  }

  private clearOverlayView(): void {
    this.overlayView = { kind: "none" };
    this.overlayKind = "none";
    this.render();
  }

  private syncAudioTheme(): void {
    if (!this.audioInitialized) return;
    audio.updateSettings(this.currentSettings());
    if (this.screen === "title") audio.setTheme("title");
    else if (this.screen === "ending") audio.setTheme("ending");
    else if (this.screen === "battle") {
      audio.setTheme(this.battle?.boss ? "boss" : "battle");
    } else if (this.state) {
      const room = ROOMS[this.state.currentRoom];
      if (room?.safe) audio.setTheme("safe");
      else if (room?.area === "catacomb" || room?.area === "throne") {
        audio.setTheme("catacomb");
      } else audio.setTheme("explore");
    }
  }


  private async beginNewGame(force = false): Promise<void> {
    if (this.saveAvailable && !force) {
      this.openNewGameConfirm();
      return;
    }
    this.ensureAudio();
    clearSaveGame();
    this.state = createNewGame();
    this.state.settings = {
      ...this.state.settings,
      music: this.titleSettings.music,
      sfx: this.titleSettings.sfx,
    };
    this.busy = false;
    await this.playIntroSlides();
    if (!this.state) return;
    this.screen = "explore";
    this.saveAvailable = true;
    saveGame(this.state);
    this.render();
    await this.moveToRoom("gate-approach", {
      initial: true,
      skipEncounter: true,
    });
  }

  private async continueGame(): Promise<void> {
    const loaded = loadGame();
    if (!loaded) {
      this.toast("没有找到可继续的血之记忆。", "bad");
      this.saveAvailable = false;
      this.render();
      return;
    }
    this.ensureAudio();
    this.state = loaded;
    this.busy = false;
    this.screen = "explore";
    const active = activeHeroes(loaded);
    if (active.length > 0 && active.every((id) => (loaded.party[id]?.hp ?? 0) <= 0)) {
      restParty(loaded);
      saveGame(loaded);
    }
    if (loaded.flags.draculaDefeated && !loaded.flags.endingSeen) {
      this.showEnding();
      return;
    }
    this.render();
    await this.moveToRoom(loaded.currentRoom, { resume: true, skipEncounter: true });
  }

  private openNewGameConfirm(): void {
    this.setOverlay({ kind: "confirm", purpose: "overwrite" });
  }

  private async playIntroSlides(): Promise<void> {
    await new Promise<void>((resolve) => {
      let index = 0;
      const slides = INTRO_SLIDES.filter(
        (slide) =>
          !/现代重制|付费|短信|浏览器|重新生成/.test(
            `${slide.kicker ?? ""} ${slide.text ?? ""}`
          )
      );
      const finish = () => {
        this.introNext = undefined;
        this.introSkip = undefined;
        this.clearOverlayView();
        resolve();
      };
      const show = () => {
        const slide = slides[index];
        if (!slide) {
          finish();
          return;
        }
        this.setOverlay({ kind: "intro", slideIndex: index });
      };
      this.introNext = () => {
        index += 1;
        if (index >= slides.length) finish();
        else show();
      };
      this.introSkip = finish;
      show();
    });
  }

  private async playCutscene(id: string): Promise<void> {
    if (!this.state) return;
    const scene = CUTSCENES[id];
    if (!scene) return;
    if (scene.flag) this.state.flags[scene.flag] = true;
    this.state.eventSeen[id] = true;
    const messages = applyStoryEffects(this.state, scene.effects);
    saveGame(this.state);
    await new Promise<void>((resolve) => {
      let index = 0;
      const finish = () => {
        this.storyNext = undefined;
        this.storySkip = undefined;
        this.clearOverlayView();
        resolve();
      };
      const show = () => {
        const line = scene.lines[index];
        if (!line) {
          finish();
          return;
        }
        this.setOverlay({ kind: "dialogue", sceneId: id, lineIndex: index });
      };
      this.storyNext = () => {
        index += 1;
        if (index >= scene.lines.length) finish();
        else show();
      };
      this.storySkip = finish;
      show();
    });

    if (!this.state) return;
    saveGame(this.state);
    for (const message of messages) this.toast(message, "good");
    this.syncAudioTheme();
  }


  private async moveToRoom(roomId: string, options: MoveOptions = {}): Promise<void> {
    if (!this.state || this.busy) return;
    const targetRoom = ROOMS[roomId];
    if (!targetRoom) return;
    this.busy = true;
    this.ensureAudio();
    audio.sfx("door");
    if (!this.state.visited[roomId]) {
      this.state.encounterMeter = targetRoom.safe
        ? 0
        : this.state.encounterMeter + 1;
    }
    enterRoom(this.state, roomId);
    this.screen = "explore";
    saveGame(this.state);
    this.render();
    await sleep(180);

    const stopped = await this.processCurrentRoom(options);
    if (stopped) {
      this.busy = false;
      this.render();
      return;
    }

    if (
      !options.skipEncounter &&
      !targetRoom.safe &&
      targetRoom.encounters.length > 0 &&
      this.screen === "explore" &&
      this.state.currentRoom === roomId
    ) {
      const chance = Math.min(
        0.55,
        targetRoom.danger * 0.24 + this.state.encounterMeter * 0.043
      );
      if (Math.random() < chance) {
        this.state.encounterMeter = 0;
        const encounterId =
          targetRoom.encounters[
            Math.floor(Math.random() * targetRoom.encounters.length)
          ];
        const result = await this.runEncounter(encounterId);
        if (result === "retreat") {
          this.busy = false;
          this.render();
          return;
        }
      }
    }
    this.busy = false;
    saveGame(this.state);
    this.render();
  }

  private async processCurrentRoom(options: MoveOptions = {}): Promise<boolean> {
    if (!this.state) return true;
    const room = ROOMS[this.state.currentRoom];
    if (!room) return true;

    if (room.onEnter && !this.state.flags[room.onEnterFlag ?? ""]) {
      await this.playCutscene(room.onEnter);
      if (room.onEnterFlag) {
        this.state.flags[room.onEnterFlag] = true;
      }
      saveGame(this.state);
      this.render();
    }

    if (room.event && !this.state.flags[room.event.flag]) {
      const stopped = await this.triggerRoomEvent(room, options);
      if (stopped) return true;
    }
    return false;
  }

  private async triggerRoomEvent(
    room: RoomDef,
    options: MoveOptions = {}
  ): Promise<boolean> {
    if (!this.state || !room.event) return false;
    const event = room.event;
    const encounter = ENCOUNTERS[event.encounter];
    if (!encounter) return false;

    if (event.pre && !this.state.eventSeen[event.id]) {
      this.state.eventSeen[event.id] = true;
      saveGame(this.state);
      await this.playCutscene(event.pre);
      this.render();
    }

    const result = await this.runEncounter(event.encounter);
    if (result === "retreat") {
      return true;
    }
    if (result === "fled") {
      this.toast("你暂时撤出了这场战斗。可以从原地再次挑战。", "bad");
      saveGame(this.state);
      return true;
    }

    this.state.flags[event.flag] = true;
    const lootMessages = applyLoot(this.state, event.reward);
    saveGame(this.state);
    if (event.post) {
      await this.playCutscene(event.post);
    }
    for (const message of lootMessages) this.toast(`战利品：${message}`, "good");
    saveGame(this.state);
    this.render();

    if (event.id === "dracula") {
      await sleep(350);
      this.showEnding();
      return true;
    }
    return false;
  }

  private async searchCurrentRoom(): Promise<void> {
    if (!this.state || this.busy) return;
    const room = ROOMS[this.state.currentRoom];
    if (!room?.search) return;
    if (this.state.explored[room.search.id]) {
      this.toast("这里已经没有任何值得带走的东西了。", "normal");
      return;
    }
    this.state.explored[room.search.id] = true;
    const messages = applyLoot(this.state, room.search.loot);
    if (room.search.effect) {
      messages.push(...applyStoryEffects(this.state, [room.search.effect]));
    }
    saveGame(this.state);
    audio.sfx("shop");
    this.render();
    await this.showLootModal(room.search.label, messages);
  }

  private async showLootModal(title: string, messages: string[]): Promise<void> {
    this.setOverlay({ kind: "loot", title, messages: [...messages] });
    audio.sfx("confirm");
  }

  private async runEncounter(
    encounterId: string
  ): Promise<"victory" | "fled" | "retreat"> {
    if (!this.state) return "retreat";
    while (true) {
      this.screen = "battle";
      this.ensureAudio();
      this.battle = new BattleEngine(this.state, encounterId, () => {
        if (this.screen === "battle") this.render();
      });
      this.render();
      saveGame(this.state);
      const result = await this.battle.start();
      if (result.kind === "victory") {
        await sleep(550);
        saveGame(this.state);
        await this.showVictoryModal(result.reward);
        this.battle = undefined;
        this.state.encounterMeter = 0;
        this.screen = "explore";
        saveGame(this.state);
        this.render();
        return "victory";
      }
      if (result.kind === "defeat") {
        const choice = await this.showDefeatModal();
        this.battle = undefined;
        restParty(this.state);
        if (choice === "retry") {
          saveGame(this.state);
          continue;
        }
        enterRoom(this.state, this.state.lastSanctuary);
        this.state.encounterMeter = 0;
        this.screen = "explore";
        saveGame(this.state);
        this.render();
        this.toast("圣血源将你带回了最近的祈祷之地。", "normal");
        return "retreat";
      }
      this.battle = undefined;
      this.screen = "explore";
      saveGame(this.state);
      this.render();
      return "fled";
    }
  }


  private async showVictoryModal(reward?: BattleReward): Promise<void> {
    this.setOverlay({ kind: "reward", reward });
    audio.sfx("victory");
    await new Promise<void>((resolve) => {
      this.victoryResolver = resolve;
    });
    audio.sfx("confirm");
  }

  private async showDefeatModal(): Promise<"retry" | "retreat"> {
    this.setOverlay({ kind: "defeat" });
    audio.sfx("defeat");
    return await new Promise<"retry" | "retreat">((resolve) => {
      this.defeatResolver = resolve;
    });
  }

  private showEnding(): void {
    if (!this.state) return;
    this.battle = undefined;
    this.overlayView = { kind: "none" };
    this.overlayKind = "none";
    this.state.flags.endingSeen = true;
    saveGame(this.state);
    this.screen = "ending";
    this.render();
  }


  private openMenu(tab: MenuTab = "party", heroId?: CharacterId): void {
    if (!this.state || this.screen !== "explore") return;
    const party = partyHeroes(this.state);
    this.menuTab = tab;
    this.menuHero =
      heroId && this.state.party[heroId]
        ? heroId
        : this.menuHero && this.state.party[this.menuHero]
          ? this.menuHero
          : this.state.activeParty[0] ?? party[0];
    this.menuItemTarget =
      this.menuItemTarget && this.state.party[this.menuItemTarget]
        ? this.menuItemTarget
        : this.menuHero;
    this.menuEquipSlot = undefined;
    this.overlayKind = "menu";
    this.renderMenu();
    audio.sfx("ui");
  }

  private renderMenu(): void {
    if (!this.state) return;
    this.setOverlay({ kind: "menu" });
  }


  private toggleHeroActive(id: CharacterId): void {
    if (!this.state || !this.state.party[id]) return;
    const index = this.state.activeParty.indexOf(id);
    if (index >= 0) {
      if (this.state.activeParty.length <= 1) {
        this.toast("至少需要一名成员留在上阵队伍中。", "bad");
        return;
      }
      this.state.activeParty.splice(index, 1);
      this.toast(`${CHARACTERS[id].name} 已回到后备。`, "normal");
    } else {
      if (this.state.activeParty.length >= 3) {
        this.toast("上阵队伍最多容纳 3 人。", "bad");
        return;
      }
      this.state.activeParty.push(id);
      this.toast(`${CHARACTERS[id].name} 已加入上阵队伍。`, "good");
    }
    saveGame(this.state);
    audio.sfx("confirm");
    this.renderMenu();
  }

  private useFieldItem(itemId: string): void {
    if (!this.state) return;
    const item = ITEMS[itemId];
    const targetId =
      (this.menuItemTarget && this.state.party[this.menuItemTarget]
        ? this.menuItemTarget
        : this.menuHero) as CharacterId | undefined;
    if (!item?.use || !targetId) return;
    const hero = this.state.party[targetId];
    if (!hero) return;
    const stats = effectiveHeroStats(this.state, targetId);
    if (item.use.kind === "revive") {
      if (hero.hp > 0) {
        this.toast("往生烛只能用于已经倒下的同伴。", "bad");
        return;
      }
      hero.hp = Math.max(1, Math.round(stats.hp * item.use.power));
      spendItem(this.state, itemId);
      audio.sfx("heal");
      this.toast(`${CHARACTERS[targetId].name} 重新站了起来。`, "good");
    } else if (item.use.kind === "mana") {
      if (hero.hp <= 0) {
        this.toast("无法对倒下的同伴使用。", "bad");
        return;
      }
      if (hero.mp >= stats.mp) {
        this.toast("魔力已经充盈。", "normal");
        return;
      }
      const restored = Math.min(stats.mp - hero.mp, item.use.power);
      hero.mp += restored;
      spendItem(this.state, itemId);
      audio.sfx("heal");
      this.toast(`${CHARACTERS[targetId].name} 恢复了 ${restored} 点魔力。`, "good");
    } else if (item.use.kind === "heal" || item.use.kind === "cure") {
      if (hero.hp <= 0) {
        this.toast("需要先让倒下的同伴复苏。", "bad");
        return;
      }
      if (hero.hp >= stats.hp && item.use.kind === "heal") {
        this.toast("生命已经充盈。", "normal");
        return;
      }
      const restored = Math.min(stats.hp - hero.hp, item.use.power);
      hero.hp += restored;
      spendItem(this.state, itemId);
      audio.sfx("heal");
      this.toast(`${CHARACTERS[targetId].name} 恢复了 ${restored} 点生命。`, "good");
    }
    saveGame(this.state);
    this.renderMenu();
  }

  private openPrayer(): void {
    if (!this.state) return;
    this.overlayKind = "prayer";
    this.renderPrayer();
    audio.sfx("ui");
  }

  private renderPrayer(): void {
    if (!this.state) return;
    this.setOverlay({ kind: "prayer" });
  }

  private fastTravel(roomId: string): void {
    if (!this.state || this.busy || !ROOMS[roomId]) return;
    this.closeOverlay();
    audio.sfx("door");
    enterRoom(this.state, roomId);
    this.state.encounterMeter = 0;
    saveGame(this.state);
    this.screen = "explore";
    this.render();
    this.toast(`烛火将你们带到了 ${ROOMS[roomId].name}。`, "good");
  }

  private openShop(): void {
    if (!this.state) return;
    this.overlayKind = "shop";
    this.renderShop();
    audio.sfx("shop");
  }

  private renderShop(): void {
    if (!this.state) return;
    this.setOverlay({ kind: "shop" });
  }

  private buyShopItem(id: string): void {
    if (!this.state) return;
    const item = ITEMS[id];
    if (!item || this.state.gold < item.price) return;
    this.state.gold -= item.price;
    this.state.inventory[id] = (this.state.inventory[id] ?? 0) + 1;
    saveGame(this.state);
    audio.sfx("shop");
    this.toast(`购入 ${item.name} ×1`, "good");
    this.renderShop();
  }

  private buyShopEquipment(id: string): void {
    if (!this.state) return;
    const piece = EQUIPMENT[id];
    if (!piece || this.state.flags[`shop-sold-${id}`] || this.state.gold < piece.price)
      return;
    this.state.gold -= piece.price;
    this.state.equipmentBag[id] = (this.state.equipmentBag[id] ?? 0) + 1;
    this.state.flags[`shop-sold-${id}`] = true;
    saveGame(this.state);
    audio.sfx("shop");
    this.toast(`购入装备：${piece.name}`, "good");
    this.renderShop();
  }

  private openObjective(): void {
    if (!this.state) return;
    this.setOverlay({ kind: "objective" });
  }

  private openHelp(): void {
    const returnTo = this.overlayKind === "menu" ? "menu" : "none";
    this.setOverlay({ kind: "help", returnTo });
  }

  private closeOverlay(): void {
    if (this.overlayKind === "reward" || this.overlayKind === "defeat") return;
    this.storyNext = undefined;
    this.storySkip = undefined;
    this.introNext = undefined;
    this.introSkip = undefined;
    audio.sfx("back");
    if (this.overlayView.kind === "help" && this.overlayView.returnTo === "menu") {
      this.overlayView = { kind: "menu" };
      this.overlayKind = "menu";
      this.render();
      return;
    }
    this.clearOverlayView();
  }

  private toast(
    message: string,
    tone: "normal" | "good" | "bad" | "story" = "normal"
  ): void {
    const toast = document.createElement("div");
    toast.className = `toast toast-${tone}`;
    const iconName =
      tone === "good" ? "sparkle" : tone === "bad" ? "skull" : tone === "story" ? "scroll" : "moon";
    toast.innerHTML = `<span class="toast-icon">${icon(iconName, 16)}</span><span>${escapeHtml(message)}</span>`;
    this.toastRoot.append(toast);
    while (this.toastRoot.children.length > 4) {
      this.toastRoot.firstElementChild?.remove();
    }
    window.setTimeout(() => {
      toast.classList.add("leaving");
      window.setTimeout(() => toast.remove(), 320);
    }, 3200);
  }

  private tapFeedback(): void {
    if (window.matchMedia("(pointer: coarse)").matches) {
      navigator.vibrate?.(15);
    }
  }

  private handleClick(event: MouseEvent): void {
    const target = (event.target as Element).closest<HTMLElement>("[data-action]");
    if (!target || target.hasAttribute("disabled")) return;
    const action = target.dataset.action;
    if (!action) return;
    this.tapFeedback();

    switch (action) {
      case "title-new":
        this.ensureAudio();
        void this.beginNewGame();
        break;
      case "title-continue":
        this.ensureAudio();
        void this.continueGame();
        break;
      case "title-help":
        this.ensureAudio();
        this.openHelp();
        break;
      case "title-audio": {
        this.titleSettings.music = !this.titleSettings.music;
        this.titleSettings.sfx = this.titleSettings.music;
        this.ensureAudio();
        audio.updateSettings(this.titleSettings);
        if (this.titleSettings.music) audio.sfx("confirm");
        this.render();
        break;
      }
      case "move": {
        if (this.busy) return;
        if (target.dataset.locked === "true") {
          const message =
            target.dataset.message || "这条路目前还无法通行。";
          this.toast(message, "bad");
          audio.sfx("back");
          return;
        }
        const room = target.dataset.room;
        if (room) void this.moveToRoom(room);
        break;
      }
      case "search":
        void this.searchCurrentRoom();
        break;
      case "prayer":
        this.openPrayer();
        break;
      case "shop":
        this.openShop();
        break;
      case "menu": {
        const heroId = target.dataset.hero as CharacterId | undefined;
        this.openMenu("party", heroId);
        break;
      }
      case "objective":
        this.openObjective();
        break;
      case "quick-save":
        if (this.state) {
          saveGame(this.state);
          this.saveAvailable = true;
          this.toast("血之记忆已保存。", "good");
          audio.sfx("confirm");
        }
        break;
      case "trigger-event":
        void this.fightPendingEvent();
        break;
      case "battle-attack":
        this.battle?.beginAttack();
        break;
      case "battle-skills":
        this.battle?.openSkills();
        break;
      case "battle-items":
        this.battle?.openItems();
        break;
      case "battle-defend":
        this.battle?.defend();
        break;
      case "battle-flee":
        this.battle?.flee();
        break;
      case "battle-auto":
        this.battle?.toggleAuto();
        break;
      case "battle-logs":
        this.battle?.toggleLogs();
        break;
      case "battle-back":
        this.battle?.backToRoot();
        break;
      case "battle-skill": {
        const id = target.dataset.id;
        if (id) this.battle?.selectSkill(id);
        break;
      }
      case "battle-item": {
        const id = target.dataset.id;
        if (id) this.battle?.selectItem(id);
        break;
      }
      case "battle-target": {
        const uid = target.dataset.uid;
        if (uid && this.battle?.isTargetValid(uid)) {
          this.battle.selectTarget(uid);
        }
        break;
      }
      case "ending-explore":
        this.screen = "explore";
        saveGame(this.state!);
        this.saveAvailable = true;
        this.render();
        this.toast("恶魔城的余烬仍在等待。你可以在已探索区域继续漫游。", "story");
        break;
      case "ending-title":
        this.returnToTitle();
        break;
      default:
        break;
    }
  }

  private async fightPendingEvent(): Promise<void> {
    if (!this.state || this.busy) return;
    const room = ROOMS[this.state.currentRoom];
    if (!room?.event || this.state.flags[room.event.flag]) return;
    this.busy = true;
    const stopped = await this.triggerRoomEvent(room);
    this.busy = false;
    if (this.state) {
      saveGame(this.state);
      this.render();
    }
    if (stopped && this.state?.flags[room.event.flag]) {
      audio.sfx("confirm");
    }
  }

  private handleOverlayClick(event: MouseEvent): void {
    const target = (event.target as Element).closest<HTMLElement>(
      "[data-overlay-action]"
    );
    if (!target || target.hasAttribute("disabled")) return;
    const action = target.dataset.overlayAction;
    if (!action) return;
    this.tapFeedback();

    switch (action) {
      case "close":
        this.closeOverlay();
        break;
      case "confirm-new":
        this.clearOverlayView();
        void this.beginNewGame(true);
        break;
      case "victory-continue": {
        const resolve = this.victoryResolver;
        this.victoryResolver = undefined;
        this.clearOverlayView();
        resolve?.();
        break;
      }
      case "defeat-retry": {
        const resolve = this.defeatResolver;
        this.defeatResolver = undefined;
        this.clearOverlayView();
        resolve?.("retry");
        break;
      }
      case "defeat-retreat": {
        const resolve = this.defeatResolver;
        this.defeatResolver = undefined;
        this.clearOverlayView();
        resolve?.("retreat");
        break;
      }
      case "intro-next":
        this.introNext?.();
        break;
      case "intro-skip":
        this.introSkip?.();
        break;
      case "story-next":
        this.storyNext?.();
        break;
      case "story-skip":
        this.storySkip?.();
        break;
      case "menu-tab": {
        const tab = target.dataset.tab as MenuTab | undefined;
        if (tab && ["party", "items", "quests", "system"].includes(tab)) {
          this.menuTab = tab;
          this.menuEquipSlot = undefined;
          audio.sfx("ui");
          this.renderMenu();
        }
        break;
      }
      case "menu-hero": {
        const id = target.dataset.id as CharacterId | undefined;
        if (id && this.state?.party[id]) {
          this.menuHero = id;
          this.menuEquipSlot = undefined;
          audio.sfx("ui");
          this.renderMenu();
        }
        break;
      }
      case "menu-toggle-active": {
        const id = target.dataset.id as CharacterId | undefined;
        if (id) this.toggleHeroActive(id);
        break;
      }
      case "menu-slot": {
        const slot = target.dataset.slot as EquipSlot | undefined;
        if (slot && ["weapon", "armor", "relic"].includes(slot)) {
          this.menuEquipSlot = slot;
          audio.sfx("ui");
          this.renderMenu();
        }
        break;
      }
      case "menu-equip-back":
        this.menuEquipSlot = undefined;
        this.renderMenu();
        break;
      case "menu-equip": {
        if (!this.state) break;
        const heroId = target.dataset.id as CharacterId | undefined;
        const equipmentId = target.dataset.equipment;
        if (heroId && equipmentId) {
          const result = equipItem(this.state, heroId, equipmentId);
          this.toast(result.message, result.ok ? "good" : "bad");
          if (result.ok) {
            saveGame(this.state);
            audio.sfx("confirm");
          }
          this.renderMenu();
        }
        break;
      }
      case "menu-unequip": {
        if (!this.state) break;
        const heroId = target.dataset.id as CharacterId | undefined;
        const slot = target.dataset.slot as EquipSlot | undefined;
        if (heroId && slot) {
          const result = unequipSlot(this.state, heroId, slot);
          this.toast(result.message, result.ok ? "good" : "bad");
          if (result.ok) {
            saveGame(this.state);
            audio.sfx("back");
          }
          this.renderMenu();
        }
        break;
      }
      case "menu-item-target": {
        const id = target.dataset.id as CharacterId | undefined;
        if (id && this.state?.party[id]) {
          this.menuItemTarget = id;
          audio.sfx("ui");
          this.renderMenu();
        }
        break;
      }
      case "menu-use-item": {
        const id = target.dataset.id;
        if (id) this.useFieldItem(id);
        break;
      }
      case "menu-save":
        if (this.state) {
          saveGame(this.state);
          this.saveAvailable = true;
          this.toast("血之记忆已刻录。", "good");
          audio.sfx("confirm");
          this.renderMenu();
        }
        break;
      case "menu-setting": {
        if (!this.state) break;
        const setting = target.dataset.setting;
        if (
          setting === "music" ||
          setting === "sfx" ||
          setting === "autoBattle"
        ) {
          this.state.settings[setting] = !this.state.settings[setting];
          audio.updateSettings(this.state.settings);
          saveGame(this.state);
          audio.sfx("ui");
          this.renderMenu();
        }
        break;
      }
      case "menu-help":
        this.openHelp();
        break;
      case "menu-quests":
        this.openMenu("quests");
        break;
      case "menu-title":
        this.openReturnTitleConfirm();
        break;
      case "return-title-yes":
        this.returnToTitle();
        break;
      case "return-title-no":
        this.overlayKind = "menu";
        this.renderMenu();
        break;
      case "shop-tab": {
        const tab = target.dataset.tab;
        if (tab === "items" || tab === "equipment") {
          this.shopTab = tab;
          audio.sfx("ui");
          this.renderShop();
        }
        break;
      }
      case "shop-buy-item": {
        const id = target.dataset.id;
        if (id) this.buyShopItem(id);
        break;
      }
      case "shop-buy-equipment": {
        const id = target.dataset.id;
        if (id) this.buyShopEquipment(id);
        break;
      }
      case "prayer-rest":
        if (this.state) {
          restParty(this.state);
          saveGame(this.state);
          this.saveAvailable = true;
          audio.sfx("heal");
          this.toast("圣血源重新燃起。队伍已完全恢复。", "good");
          this.renderPrayer();
        }
        break;
      case "prayer-travel": {
        const id = target.dataset.id;
        if (id) this.fastTravel(id);
        break;
      }
      default:
        break;
    }
  }

  private openReturnTitleConfirm(): void {
    this.setOverlay({ kind: "confirm", purpose: "return-title" });
  }

  private returnToTitle(): void {
    if (this.state) saveGame(this.state);
    this.saveAvailable = hasSaveGame();
    this.state = null;
    this.battle = undefined;
    this.busy = false;
    this.screen = "title";
    this.overlayKind = "none";
    this.overlayView = { kind: "none" };
    this.render();
    audio.sfx("back");
  }

  private handleKeyDown(event: KeyboardEvent): void {
    if (
      event.target instanceof HTMLInputElement ||
      event.target instanceof HTMLTextAreaElement ||
      event.target instanceof HTMLSelectElement
    ) {
      return;
    }

    if (this.overlayKind !== "none") {
      if (this.overlayKind === "dialogue") {
        if (event.key === " " || event.key === "Enter") {
          event.preventDefault();
          this.storyNext?.();
        } else if (event.key === "Escape") {
          event.preventDefault();
          this.storySkip?.();
        }
      } else if (this.overlayKind === "intro") {
        if (event.key === " " || event.key === "Enter") {
          event.preventDefault();
          this.introNext?.();
        } else if (event.key === "Escape") {
          event.preventDefault();
          this.introSkip?.();
        }
      } else if (
        ["menu", "shop", "prayer", "help", "objective", "loot", "confirm"].includes(
          this.overlayKind
        ) &&
        event.key === "Escape"
      ) {
        event.preventDefault();
        this.closeOverlay();
      }
      return;
    }

    if (!this.state) return;
    if (this.screen === "explore") {
      if (this.busy) return;
      if (event.key.toLowerCase() === "m") {
        event.preventDefault();
        this.openMenu("party");
        return;
      }
      if (event.key === "Escape") {
        event.preventDefault();
        this.openMenu("party");
        return;
      }
      if (event.key.toLowerCase() === "e") {
        const room = ROOMS[this.state.currentRoom];
        if (room.search && !this.state.explored[room.search.id]) {
          event.preventDefault();
          void this.searchCurrentRoom();
        }
        return;
      }
      if (event.key.toLowerCase() === "p") {
        const room = ROOMS[this.state.currentRoom];
        if (room.prayer) {
          event.preventDefault();
          this.openPrayer();
        }
        return;
      }
      const directionKeys: Record<string, RoomExit["direction"][]> = {
        w: ["north", "up"],
        arrowup: ["north", "up"],
        s: ["south", "down"],
        arrowdown: ["south", "down"],
        a: ["west"],
        arrowleft: ["west"],
        d: ["east"],
        arrowright: ["east"],
      };
      const directions = directionKeys[event.key.toLowerCase()];
      if (directions) {
        const room = ROOMS[this.state.currentRoom];
        const exit = room.exits.find((candidate) =>
          directions.includes(candidate.direction)
        );
        if (exit) {
          event.preventDefault();
          this.useRoomExit(exit);
        }
        return;
      }
      if (/^[1-9]$/.test(event.key)) {
        const room = ROOMS[this.state.currentRoom];
        const exit = room.exits[Number(event.key) - 1];
        if (exit) {
          event.preventDefault();
          this.useRoomExit(exit);
        }
      }
      return;
    }

    if (this.screen === "battle" && this.battle) {
      const battle = this.battle;
      if (event.key === "Escape") {
        if (battle.phase === "choose" && battle.mode !== "root") {
          event.preventDefault();
          battle.backToRoot();
        }
        return;
      }
      if (battle.phase !== "choose") return;
      if (battle.mode === "root") {
        if (event.key === "1") {
          event.preventDefault();
          battle.beginAttack();
        } else if (event.key === "2") {
          event.preventDefault();
          battle.openSkills();
        } else if (event.key === "3") {
          event.preventDefault();
          battle.openItems();
        } else if (event.key === "4") {
          event.preventDefault();
          battle.defend();
        } else if (event.key.toLowerCase() === "f" && !battle.boss) {
          event.preventDefault();
          battle.flee();
        } else if (event.key.toLowerCase() === "a") {
          event.preventDefault();
          battle.toggleAuto();
        }
      } else if (battle.mode === "target" && /^[1-9]$/.test(event.key)) {
        const valid = battle.allCombatants.filter((unit) => battle.isTargetValid(unit.uid));
        const target = valid[Number(event.key) - 1];
        if (target) {
          event.preventDefault();
          battle.selectTarget(target.uid);
        }
      }
    }
  }

  private useRoomExit(exit: RoomExit): void {
    if (!this.state) return;
    const requirement = meetsRequirement(this.state, exit.requires);
    if (!requirement.ok) {
      this.toast(exit.lockedMessage ?? requirement.message, "bad");
      return;
    }
    void this.moveToRoom(exit.room);
  }
}
