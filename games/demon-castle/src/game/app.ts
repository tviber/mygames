import {
  AREAS,
  CHARACTERS,
  CHARACTER_LIST,
  CUTSCENES,
  ENCOUNTERS,
  ENDING_LINES,
  EQUIPMENT,
  EQUIPMENT_LIST,
  INTRO_SLIDES,
  ITEMS,
  ITEM_LIST,
  PRAYER_ROOMS,
  ROOMS,
  ROOM_LIST,
  SHOP_STOCK,
  SKILLS,
  xpForNextLevel,
} from "./data";
import {
  activeHeroes,
  applyLoot,
  applyStoryEffects,
  clearSaveGame,
  createNewGame,
  currentObjective,
  effectiveHeroStats,
  enterRoom,
  equipmentForSlot,
  equipItem,
  formatPlayTime,
  hasSaveGame,
  itemCount,
  loadGame,
  meetsRequirement,
  partyHeroes,
  restParty,
  saveGame,
  spendItem,
  unequipSlot,
  usableItems,
} from "./state";
import { BattleEngine, STATUS_INFO } from "./battle";
import type {
  BattleAlly,
  BattleEnemy,
  BattleReward,
  CharacterId,
  GameSettings,
  GameState,
  HeroState,
  Loot,
  RoomDef,
  RoomExit,
  StatusId,
} from "./types";
import { audio } from "./audio";
import { icon, type IconName } from "./icons";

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
type MenuTab = "party" | "items" | "quests" | "system";
type EquipSlot = "weapon" | "armor" | "relic";

interface MoveOptions {
  resume?: boolean;
  initial?: boolean;
  skipEncounter?: boolean;
}

const DIRECTIONS: Record<string, IconName> = {
  north: "north",
  south: "south",
  east: "east",
  west: "west",
  up: "up",
  down: "down",
};

const ENEMY_PORTRAITS: Record<string, string> = {
  "enemy-bone-knight": "/assets/cutouts/enemy-bone-knight.webp",
  "enemy-gargoyle": "/assets/cutouts/enemy-gargoyle.webp",
  "enemy-wraith": "/assets/cutouts/enemy-wraith.webp",
  "boss-ice-apostle": "/assets/cutouts/boss-ice-apostle.webp",
  "boss-fire-apostle": "/assets/cutouts/boss-fire-apostle.webp",
  "boss-william": "/assets/cutouts/boss-william.webp",
  "boss-dracula": "/assets/cutouts/boss-dracula.webp",
};

const ROMAN = ["", "I", "II", "III", "IV", "V", "VI"];

function clamp(value: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, value));
}

function pct(value: number, max: number): number {
  if (max <= 0) return 0;
  return clamp(Math.round((value / max) * 100), 0, 100);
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

function romanChapter(chapter: number): string {
  return ROMAN[clamp(chapter, 1, ROMAN.length - 1)];
}

export class GameApp {
  private readonly root = document.querySelector<HTMLDivElement>("#app")!;
  private readonly overlayRoot =
    document.querySelector<HTMLDivElement>("#overlay-root")!;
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

  init(): void {
    this.saveAvailable = hasSaveGame();
    this.render();
    this.root.addEventListener("click", (event) => this.handleClick(event));
    this.overlayRoot.addEventListener("click", (event) =>
      this.handleOverlayClick(event)
    );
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
    if (this.screen === "title" || !this.state) {
      this.root.innerHTML = this.renderTitle();
    } else if (this.screen === "explore") {
      this.root.innerHTML = this.renderExplore();
    } else if (this.screen === "battle") {
      this.root.innerHTML = this.renderBattle();
    } else if (this.screen === "ending") {
      this.root.innerHTML = this.renderEnding();
    }
    this.root.className = `game-root screen-${this.screen}`;
    this.syncAudioTheme();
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

  private renderTitle(): string {
    const save = this.saveAvailable;
    return `
      <div class="title-screen">
        <div class="title-art"></div>
        <div class="title-wash"></div>
        <div class="grain-layer"></div>
        <div class="title-vignette"></div>
        <header class="title-header">
          <div class="brandmark">
            <span class="brandmark-crest">${this.crestSvg()}</span>
            <span class="brandmark-copy">
              <strong>DEMON CASTLE</strong>
              <small>ANNO DOMINI 1779</small>
            </span>
          </div>
          <button class="title-audio icon-button" data-action="title-audio" aria-label="切换音律">
            ${icon(this.titleSettings.music ? "sound" : "mute")}
            <span>${this.titleSettings.music ? "音律已启" : "静默模式"}</span>
          </button>
        </header>

        <main class="title-content">
          <div class="title-eyebrow"><span></span> A MODERN GOTHIC RPG TRIBUTE <span></span></div>
          <div class="title-lockup">
            <span class="title-prelude">恶 魔 城</span>
            <h1>血之召唤</h1>
            <div class="title-english">BLOOD <i>SUMMON</i></div>
          </div>
          <div class="title-ornament">
            <span></span>${this.crossSigilSvg()}<span></span>
          </div>
          <p class="title-tagline">
            当血月再次升起，<br class="mobile-break" />五道圣血源将回答同一道召唤。
          </p>
          <nav class="title-menu" aria-label="主菜单">
            <button class="title-menu-button primary" data-action="title-new">
              <span class="menu-index">I</span>
              <span class="menu-copy"><strong>开始新的血契</strong><small>NEW JOURNEY</small></span>
              ${icon("arrow")}
            </button>
            <button class="title-menu-button" data-action="title-continue" ${save ? "" : "disabled"}>
              <span class="menu-index">II</span>
              <span class="menu-copy"><strong>继续未归之旅</strong><small>${save ? "RESUME MEMORY" : "NO MEMORY RECORDED"}</small></span>
              ${icon(save ? "play" : "lock")}
            </button>
            <button class="title-menu-button" data-action="title-help">
              <span class="menu-index">III</span>
              <span class="menu-copy"><strong>翻阅旅途卷轴</strong><small>GUIDE & CREDITS</small></span>
              ${icon("scroll")}
            </button>
          </nav>
        </main>

        <aside class="title-side-note">
          <span class="vertical-rule"></span>
          <div class="side-note-copy">
            <span class="side-kicker">THE CURSE AWAKENS</span>
            <p>“我拥有不死之身。<br />你们永远消灭不了我。”</p>
            <small>— 德古拉</small>
          </div>
        </aside>

        <footer class="title-footer">
          <div><span class="live-dot"></span> 单人浏览器 RPG · 自动存档 · 键盘 / 鼠标 / 触屏</div>
          <div>非商业同人重制 · 全新高清美术 · 原作付费机制已全部移除</div>
        </footer>
        <div class="title-stats">
          <span>探索</span><i></i><span>回合战斗</span><i></i><span>六名可用角色</span><i></i><span>五位区域首领</span>
        </div>
      </div>
    `;
  }

  private crestSvg(): string {
    return `
      <svg viewBox="0 0 64 64" aria-hidden="true">
        <path d="M32 3 56 12v17c0 15-10.4 25.4-24 32C18.4 54.4 8 44 8 29V12L32 3Z" fill="none" stroke="currentColor" stroke-width="1.4"/>
        <path d="M32 12v35M22 24h20M32 20l6 8-6 8-6-8 6-8Z" fill="none" stroke="currentColor" stroke-width="1.2"/>
        <circle cx="32" cy="13" r="2.2" fill="currentColor"/>
        <path d="M19 46c4-6 8-9 13-9s9 3 13 9" fill="none" stroke="currentColor" stroke-width="1"/>
      </svg>
    `;
  }

  private crossSigilSvg(): string {
    return `
      <svg class="cross-sigil" viewBox="0 0 84 84" aria-hidden="true">
        <circle cx="42" cy="42" r="39" fill="none" stroke="currentColor" stroke-width=".7" opacity=".6"/>
        <circle cx="42" cy="42" r="30" fill="none" stroke="currentColor" stroke-width=".5" opacity=".35"/>
        <path d="M42 12v54M23 35h38M32 23l10 9 10-9M29 60l13-9 13 9" fill="none" stroke="currentColor" stroke-width="1.1"/>
        <circle cx="42" cy="42" r="4" fill="none" stroke="currentColor" stroke-width="1"/>
        <path d="M6 42h10M68 42h10M42 6v10M42 68v10" stroke="currentColor" stroke-width=".8"/>
      </svg>
    `;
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
    this.overlayKind = "confirm";
    this.overlayRoot.innerHTML = `
      <div class="modal-scrim">
        <section class="modal-card compact-modal">
          <div class="modal-kicker">OVERWRITE MEMORY</div>
          <h2>抹去旧的血之记忆？</h2>
          <p>新的血契会覆盖当前存档。已获得的角色、装备与旅途记录都将消失。</p>
          <div class="modal-actions">
            <button class="button ghost" data-overlay-action="close">返回</button>
            <button class="button danger" data-overlay-action="confirm-new">开始新的血契</button>
          </div>
        </section>
      </div>
    `;
  }

  private async playIntroSlides(): Promise<void> {
    await new Promise<void>((resolve) => {
      let index = 0;
      this.overlayKind = "intro";
      const finish = () => {
        this.introNext = undefined;
        this.introSkip = undefined;
        this.overlayKind = "none";
        this.overlayRoot.innerHTML = "";
        resolve();
      };
      const show = () => {
        const slide = INTRO_SLIDES[index];
        if (!slide) {
          finish();
          return;
        }
        this.overlayRoot.innerHTML = `
          <div class="intro-screen">
            <div class="intro-bg" style="background-image:url('${slide.background}')"></div>
            <div class="intro-wash"></div>
            <div class="grain-layer"></div>
            <header class="intro-header">
              <span>DEMON CASTLE · PROLOGUE</span>
              <button class="text-button" data-overlay-action="intro-skip">跳过序章 ${icon("arrow", 16)}</button>
            </header>
            <div class="intro-rule top"></div>
            <main class="intro-copy">
              <div class="intro-kicker">${escapeHtml(slide.kicker)}</div>
              <h2>${escapeHtml(slide.title)}</h2>
              <p>${escapeHtml(slide.text)}</p>
            </main>
            <div class="intro-rule bottom"></div>
            <footer class="intro-footer">
              <div class="intro-progress">
                ${INTRO_SLIDES.map(
                  (_, slideIndex) =>
                    `<span class="${slideIndex === index ? "active" : ""}"></span>`
                ).join("")}
              </div>
              <div class="intro-counter">${String(index + 1).padStart(2, "0")} / ${String(
                INTRO_SLIDES.length
              ).padStart(2, "0")}</div>
              <button class="button primary intro-next-button" data-overlay-action="intro-next">
                ${index === INTRO_SLIDES.length - 1 ? "踏入恶魔城" : "继续"}
                ${icon("arrow")}
              </button>
            </footer>
          </div>
        `;
      };
      this.introNext = () => {
        index += 1;
        if (index >= INTRO_SLIDES.length) finish();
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
      this.overlayKind = "dialogue";
      const finish = () => {
        this.storyNext = undefined;
        this.storySkip = undefined;
        this.overlayRoot.innerHTML = "";
        this.overlayKind = "none";
        resolve();
      };
      const show = () => {
        const line = scene.lines[index];
        if (!line) {
          finish();
          return;
        }
        const portrait = this.portraitPath(line.portrait);
        const isNarration = line.narration || !line.speaker;
        this.overlayRoot.innerHTML = `
          <div class="story-screen tone-${line.tone ?? "normal"}">
            <div class="story-bg" style="background-image:url('${scene.background ?? "/assets/backdrops/key-art.webp"}')"></div>
            <div class="story-wash"></div>
            <div class="grain-layer"></div>
            <header class="story-header">
              <div>
                <span>${escapeHtml(scene.title)}</span>
                ${scene.subtitle ? `<small>${escapeHtml(scene.subtitle)}</small>` : ""}
              </div>
              <button class="text-button" data-overlay-action="story-skip">跳过 ${icon("arrow", 16)}</button>
            </header>
            <div class="story-vignette"></div>
            <main class="story-stage ${isNarration ? "narration" : "has-portrait"}">
              ${
                !isNarration && portrait
                  ? `<div class="story-portrait" style="--portrait:url('${portrait}')">
                       <div class="portrait-glow"></div>
                       <div class="portrait-frame"></div>
                     </div>`
                  : ""
              }
              <div class="story-dialogue ${isNarration ? "narration" : ""}">
                <div class="dialogue-ornament">${icon("sparkle", 16)}</div>
                ${
                  !isNarration
                    ? `<div class="speaker-name">${escapeHtml(line.speaker ?? "")}</div>`
                    : `<div class="speaker-name narrator">旁 白</div>`
                }
                <p>${escapeHtml(line.text)}</p>
                <div class="dialogue-footer">
                  <span class="dialogue-count">${index + 1} / ${scene.lines.length}</span>
                  <button class="story-next" data-overlay-action="story-next">
                    ${index === scene.lines.length - 1 ? "合上这一页" : "继续"}
                    ${icon("arrow")}
                  </button>
                </div>
              </div>
            </main>
            <div class="story-bottom-rule"></div>
          </div>
        `;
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

  private portraitPath(id?: string): string | undefined {
    if (!id) return undefined;
    if (id in CHARACTERS) return CHARACTERS[id as CharacterId].artwork;
    return ENEMY_PORTRAITS[id];
  }

  private renderExplore(): string {
    if (!this.state) return "";
    const room = ROOMS[this.state.currentRoom];
    if (!room) return "";
    const area = AREAS[room.area];
    const party = partyHeroes(this.state);
    const active = activeHeroes(this.state);
    const leaderId = active[0] ?? party[0];
    const leader = leaderId ? CHARACTERS[leaderId] : undefined;
    const risk = room.safe
      ? 0
      : Math.round(
          Math.min(1, room.danger * 0.55 + this.state.encounterMeter * 0.07) * 100
        );
    const eventPending = Boolean(
      room.event && !this.state.flags[room.event.flag]
    );
    const searched = Boolean(room.search && this.state.explored[room.search.id]);

    return `
      <div class="explore-screen" style="--area-accent:${area.accent}">
        <div class="room-backdrop" style="background-image:url('${room.bg}')"></div>
        <div class="room-wash"></div>
        <div class="room-grain grain-layer"></div>
        <div class="room-vignette"></div>
        <div class="ambient-motes">${this.moteMarkup()}</div>

        <header class="game-topbar">
          <button class="topbar-crest" data-action="menu" aria-label="打开队伍菜单">
            ${this.crestSvg()}
          </button>
          <div class="topbar-location">
            <span>CHAPTER ${romanChapter(this.state.chapter)} · ${escapeHtml(area.english)}</span>
            <strong>${escapeHtml(area.name)} <i></i> ${escapeHtml(room.name)}</strong>
          </div>
          <div class="topbar-tools">
            <button class="objective-chip" data-action="objective" title="查看当前目标">
              ${icon("scroll", 16)}<span>${escapeHtml(currentObjective(this.state))}</span>
            </button>
            <div class="gold-chip">${icon("star", 15)}<strong>${this.state.gold}</strong><span>G</span></div>
            <button class="icon-button square" data-action="quick-save" title="保存进度">
              ${icon("save")}
            </button>
            <button class="icon-button square menu-trigger" data-action="menu" title="菜单">
              ${icon("menu")}
            </button>
          </div>
        </header>

        <main class="explore-layout">
          <section class="scene-card">
            <div class="scene-kicker">
              <span class="area-numeral">${area.numeral}</span>
              <span>${escapeHtml(area.name)} · ${escapeHtml(area.description)}</span>
            </div>
            <div class="scene-heading">
              <p>${escapeHtml(room.subtitle)}</p>
              <h2>${escapeHtml(room.name)}</h2>
              <div class="scene-heading-rule"><span></span><i></i><span></span></div>
            </div>
            <p class="scene-description">${escapeHtml(room.description)}</p>
            <div class="scene-status-row">
              <div class="risk-meter ${room.safe ? "safe" : ""}">
                <div class="risk-copy">
                  <span>${room.safe ? "庇护之地" : "暗潮危险度"}</span>
                  <strong>${room.safe ? "SAFE" : risk + "%"}</strong>
                </div>
                <div class="risk-track"><i style="width:${risk}%"></i></div>
              </div>
              <div class="scene-tags">
                ${room.safe ? `<span>${icon("pray", 13)} 无随机遭遇</span>` : ""}
                ${this.state.visited[room.id] ? `<span>${icon("eye", 13)} 已探索</span>` : ""}
                ${eventPending ? `<span class="danger-tag">${icon("skull", 13)} 战斗尚未结束</span>` : ""}
              </div>
            </div>
            ${
              leader
                ? `<div class="character-figure" style="--char-color:${leader.color}">
                     <div class="figure-aura"></div>
                     <img src="${leader.artwork}" alt="${escapeHtml(leader.name)}" draggable="false" />
                     <div class="figure-plaque">
                       <span>${escapeHtml(leader.english)}</span>
                       <strong>${escapeHtml(leader.name)}</strong>
                       <small>Lv.${this.state.party[leader.id]?.level ?? 1} · ${escapeHtml(leader.role)}</small>
                     </div>
                   </div>`
                : ""
            }
          </section>

          <aside class="explore-sidebar">
            ${this.renderAreaMap(room)}
            ${this.renderPartyStack()}
          </aside>
        </main>

        <footer class="explore-toolbar">
          <div class="exit-panel">
            <div class="toolbar-label"><span>前 路</span><small>PATHS</small></div>
            <div class="exit-grid">
              ${room.exits
                .map((exit) => {
                  const target = ROOMS[exit.room];
                  const requirement = meetsRequirement(this.state!, exit.requires);
                  return `
                    <button class="exit-button ${requirement.ok ? "" : "locked"}"
                      data-action="move"
                      data-room="${exit.room}"
                      data-locked="${requirement.ok ? "false" : "true"}"
                      data-message="${escapeHtml(requirement.ok ? "" : exit.lockedMessage ?? requirement.message)}">
                      <span class="exit-direction">${icon(DIRECTIONS[exit.direction] ?? "compass", 20)}</span>
                      <span class="exit-copy">
                        <small>${escapeHtml(target?.name ?? exit.room)}</small>
                        <strong>${escapeHtml(exit.label)}</strong>
                      </span>
                      ${icon(requirement.ok ? "arrow" : "lock", 17)}
                    </button>
                  `;
                })
                .join("")}
            </div>
          </div>
          <div class="action-panel">
            <div class="toolbar-label"><span>行 动</span><small>ACTIONS</small></div>
            <div class="action-grid">
              ${
                room.search
                  ? `<button class="action-button" data-action="search" ${searched ? "disabled" : ""}>
                       ${icon("chest")}
                       <span><strong>${searched ? "已搜寻" : escapeHtml(room.search.label)}</strong><small>${searched ? "只剩尘埃" : "SEARCH"}</small></span>
                     </button>`
                  : ""
              }
              ${
                room.prayer
                  ? `<button class="action-button" data-action="prayer">${icon("pray")}<span><strong>祈祷与传送</strong><small>SANCTUARY</small></span></button>`
                  : ""
              }
              ${
                room.shop
                  ? `<button class="action-button" data-action="shop">${icon("shop")}<span><strong>渡鸦商人</strong><small>TRADE</small></span></button>`
                  : ""
              }
              ${
                eventPending
                  ? `<button class="action-button danger" data-action="trigger-event">${icon("sword")}<span><strong>直面未尽之战</strong><small>ENCOUNTER</small></span></button>`
                  : ""
              }
              <button class="action-button" data-action="menu">${icon("team")}<span><strong>队伍与行囊</strong><small>PARTY</small></span></button>
            </div>
          </div>
        </footer>

        <div class="explore-corner-note">
          <span>${formatPlayTime(this.state.playSeconds)}</span>
          <i></i>
          <span>探索 ${Object.keys(this.state.visited).length} / ${ROOM_LIST.length}</span>
        </div>
      </div>
    `;
  }

  private moteMarkup(): string {
    return Array.from({ length: 14 }, (_, index) => {
      const left = 6 + ((index * 37) % 88);
      const delay = -((index * 1.7) % 9);
      const duration = 7 + (index % 5) * 1.4;
      const size = 1 + (index % 3) * 0.7;
      return `<i style="left:${left}%;--delay:${delay}s;--duration:${duration}s;--size:${size}px"></i>`;
    }).join("");
  }

  private renderAreaMap(room: RoomDef): string {
    if (!this.state) return "";
    const areaRooms = ROOM_LIST.filter((entry) => entry.area === room.area);
    const links = new Set<string>();
    const lines: string[] = [];
    for (const current of areaRooms) {
      for (const exit of current.exits) {
        const target = ROOMS[exit.room];
        if (!target || target.area !== room.area) continue;
        const key = [current.id, target.id].sort().join("|");
        if (links.has(key)) continue;
        links.add(key);
        lines.push(
          `<line x1="${current.map.x}" y1="${current.map.y}" x2="${target.map.x}" y2="${target.map.y}" />`
        );
      }
    }
    const area = AREAS[room.area];
    return `
      <section class="map-card">
        <div class="sidebar-heading">
          <span>区域图</span><small>${escapeHtml(area.english)}</small>
        </div>
        <div class="map-plot">
          <svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
            <g>${lines.join("")}</g>
          </svg>
          ${areaRooms
            .map((entry) => {
              const visited = this.state!.visited[entry.id];
              const current = entry.id === room.id;
              return `<div class="map-node ${visited ? "visited" : ""} ${current ? "current" : ""}"
                style="left:${entry.map.x}%;top:${entry.map.y}%"
                title="${escapeHtml(entry.name)}">
                <i></i>${current ? `<span>${escapeHtml(entry.name)}</span>` : ""}
              </div>`;
            })
            .join("")}
          <div class="map-compass">${icon("compass", 26)}</div>
        </div>
        <div class="map-caption">
          <span><i class="legend-dot current"></i>当前位置</span>
          <span><i class="legend-dot visited"></i>已探索</span>
          <span><i class="legend-dot unknown"></i>未知</span>
        </div>
      </section>
    `;
  }

  private renderPartyStack(): string {
    if (!this.state) return "";
    const party = partyHeroes(this.state);
    return `
      <section class="party-card">
        <div class="sidebar-heading">
          <span>圣血源</span><small>${party.length} / 6</small>
        </div>
        <div class="mini-party-list">
          ${party
            .map((id) => {
              const def = CHARACTERS[id];
              const hero = this.state!.party[id]!;
              const stats = effectiveHeroStats(this.state!, id);
              const active = this.state!.activeParty.includes(id);
              const hpPct = pct(hero.hp, stats.hp);
              const mpPct = pct(hero.mp, stats.mp);
              return `
                <button class="mini-hero ${active ? "in-party" : ""} ${hero.hp <= 0 ? "fallen" : ""}"
                  data-action="menu" data-hero="${id}" title="查看 ${escapeHtml(def.name)}">
                  <span class="mini-portrait" style="--portrait:url('${def.artwork}')">
                    <img src="${def.artwork}" alt="" />
                    ${active ? `<i class="party-mark">${icon("check", 10)}</i>` : ""}
                  </span>
                  <span class="mini-hero-copy">
                    <span class="mini-hero-name"><strong>${escapeHtml(def.name)}</strong><small>Lv.${hero.level}</small></span>
                    <span class="mini-bars">
                      <i class="hp" style="width:${hpPct}%"></i>
                      <i class="mp" style="width:${mpPct}%"></i>
                    </span>
                    <span class="mini-values"><em>${hero.hp}/${stats.hp}</em><em>${hero.mp}/${stats.mp}</em></span>
                  </span>
                </button>
              `;
            })
            .join("")}
        </div>
        <div class="party-card-footer">
          <span>${icon("sparkle", 13)} 后备成员同样获得经验</span>
          <button class="text-button" data-action="menu">整备队伍 ${icon("arrow", 14)}</button>
        </div>
      </section>
    `;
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
    this.overlayKind = "loot";
    this.overlayRoot.innerHTML = `
      <div class="modal-scrim">
        <section class="modal-card loot-modal">
          <div class="loot-emblem">${icon("chest", 34)}</div>
          <div class="modal-kicker">FOUND SOMETHING</div>
          <h2>${escapeHtml(title)}</h2>
          <div class="loot-list">
            ${
              messages.length
                ? messages.map((message) => `<div>${icon("sparkle", 15)}<span>${escapeHtml(message)}</span></div>`).join("")
                : `<p>只有一层薄薄的灰尘。</p>`
            }
          </div>
          <button class="button primary" data-overlay-action="close">收入行囊</button>
        </section>
      </div>
    `;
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

  private renderBattle(): string {
    const battle = this.battle;
    if (!battle) return "";
    const encounter = battle.encounter;
    const active = battle.activeCombatant;
    const targetMode = battle.mode === "target";
    return `
      <div class="battle-screen ${battle.boss ? "boss-battle" : ""}">
        <div class="battle-backdrop" style="background-image:url('${encounter.bg}')"></div>
        <div class="battle-wash"></div>
        <div class="battle-grain grain-layer"></div>
        <div class="battle-vignette"></div>
        <div class="battle-embers">${this.moteMarkup()}</div>

        <header class="battle-header">
          <div class="battle-round">
            <span>ROUND</span><strong>${String(battle.round || 1).padStart(2, "0")}</strong>
          </div>
          <div class="battle-location">
            <span>${battle.boss ? "BOSS ENCOUNTER" : "BLOOD ENCOUNTER"}</span>
            <h2>${escapeHtml(encounter.name)}</h2>
            <p>${escapeHtml(encounter.subtitle)}</p>
          </div>
          <div class="battle-tools">
            <button class="tool-pill ${battle.auto ? "active" : ""}" data-action="battle-auto">
              ${icon("auto", 16)}<span>自动 ${battle.auto ? "ON" : "OFF"}</span>
            </button>
            <button class="tool-pill ${battle.logsExpanded ? "active" : ""}" data-action="battle-logs">
              ${icon("scroll", 16)}<span>战报</span>
            </button>
          </div>
        </header>

        <div class="battle-order">
          <span class="order-label">行动顺序</span>
          ${battle.orderUids
            .map((uid) => {
              const unit = battle.combatantByUid(uid);
              if (!unit) return "";
              const isEnemy = unit.kind === "enemy";
              const color =
                unit.kind === "ally" ? CHARACTERS[unit.characterId].color : "#b8a09b";
              return `<i class="order-token ${isEnemy ? "enemy" : "ally"} ${uid === battle.activeUid ? "current" : ""} ${unit.hp <= 0 ? "dead" : ""}" style="--token-color:${color}" title="${escapeHtml(unit.name)}">${escapeHtml(unit.name.slice(0, 1))}</i>`;
            })
            .join("")}
        </div>

        <main class="battle-field">
          <div class="battle-side-label party-label">
            <span>YOUR BLOOD</span><strong>圣血源</strong>
          </div>
          <div class="battle-side-label enemy-label">
            <span>HOSTILE SHADOWS</span><strong>${battle.boss ? "首领" : "敌人"}</strong>
          </div>

          <div class="battle-party">
            ${battle.allies.map((ally, index) => this.renderBattleAlly(ally, index)).join("")}
          </div>

          <div class="battle-versus">
            <span></span>${this.crossSigilSvg()}<span></span>
          </div>

          <div class="battle-enemy-line ${battle.enemies.length >= 3 ? "swarm" : battle.boss ? "boss" : "duo"}">
            ${battle.enemies.map((enemy, index) => this.renderBattleEnemy(enemy, index)).join("")}
          </div>

          ${
            battle.effect
              ? `<div class="battle-effect fx-${battle.effect.kind}">
                   <div class="effect-ring ring-a"></div>
                   <div class="effect-ring ring-b"></div>
                   <div class="effect-streak streak-a"></div>
                   <div class="effect-streak streak-b"></div>
                   <span>${escapeHtml(battle.effect.label)}</span>
                 </div>`
              : ""
          }
          ${
            targetMode
              ? `<div class="target-mode-banner">${icon("compass", 16)} 选择一个目标 <button class="text-button" data-action="battle-back">取消</button></div>`
              : ""
          }
        </main>

        <aside class="battle-log-panel ${battle.logsExpanded ? "expanded" : ""}">
          <div class="battle-log-heading">
            <span>战 报</span>
            <button class="text-button" data-action="battle-logs">${battle.logsExpanded ? "收起" : "展开"}</button>
          </div>
          <div class="battle-log-entries">
            ${battle.logsToShow
              .map(
                (entry) =>
                  `<p class="log-${entry.tone ?? "normal"}">${escapeHtml(entry.text)}</p>`
              )
              .join("")}
          </div>
        </aside>

        <section class="battle-command-pane">
          <div class="active-turn">
            <span class="turn-kicker">${battle.phase === "choose" ? "YOUR TURN" : "BATTLE FLOW"}</span>
            ${
              active
                ? `<strong>${escapeHtml(active.name)}</strong><small>${
                    active.kind === "ally"
                      ? "Lv." + active.level
                      : escapeHtml(active.title)
                  }</small>`
                : `<strong>暗潮涌动</strong><small>THE CASTLE BREATHES</small>`
            }
          </div>
          ${this.renderBattleCommand()}
        </section>
      </div>
    `;
  }

  private renderBattleAlly(ally: BattleAlly, index: number): string {
    const battle = this.battle;
    if (!battle) return "";
    const def = CHARACTERS[ally.characterId];
    const targetable =
      battle.mode === "target" && battle.isTargetValid(ally.uid);
    const isHit = Boolean(battle.effect?.targetUids.includes(ally.uid));
    const hit = battle.lastHits.find((entry) => entry.uid === ally.uid);
    const hpPct = pct(ally.hp, ally.maxHp);
    const mpPct = pct(ally.mp, ally.maxMp);
    return `
      <article class="battle-unit ally-unit ${ally.hp <= 0 ? "dead" : ""} ${ally.uid === battle.activeUid ? "active" : ""} ${isHit ? "is-hit" : ""} ${targetable ? "targetable" : ""}">
        <div class="unit-status-strip">
          ${ally.statuses
            .map((status) => {
              const info = STATUS_INFO[status.id];
              return `<span class="status-chip ${info.className}" title="${info.description}">${info.short}</span>`;
            })
            .join("")}
        </div>
        <button class="unit-sprite-wrap" ${targetable ? `data-action="battle-target" data-uid="${ally.uid}"` : 'tabindex="-1"'} aria-label="${escapeHtml(ally.name)}">
          <span class="unit-aura" style="--unit-color:${def.color}"></span>
          <img class="unit-sprite ally-sprite" src="${def.artwork}" alt="${escapeHtml(ally.name)}" draggable="false" />
          <span class="ground-shadow"></span>
          ${
            hit
              ? `<span class="hit-float ${hit.kind}">${hit.kind === "heal" ? "+" : "−"}${hit.amount}${hit.text ? `<small>${escapeHtml(hit.text)}</small>` : ""}</span>`
              : ""
          }
        </button>
        <div class="unit-data">
          <div class="unit-name-row">
            <strong>${escapeHtml(ally.name)}</strong>
            <small>Lv.${ally.level}</small>
          </div>
          <div class="unit-bars">
            <span class="bar hp"><i style="width:${hpPct}%"></i><em>${ally.hp} / ${ally.maxHp}</em></span>
            <span class="bar mp"><i style="width:${mpPct}%"></i><em>${ally.mp} / ${ally.maxMp}</em></span>
          </div>
        </div>
      </article>
    `;
  }

  private renderBattleEnemy(enemy: BattleEnemy, index: number): string {
    const battle = this.battle;
    if (!battle) return "";
    const targetable =
      battle.mode === "target" && battle.isTargetValid(enemy.uid);
    const isHit = Boolean(battle.effect?.targetUids.includes(enemy.uid));
    const hit = battle.lastHits.find((entry) => entry.uid === enemy.uid);
    const hpPct = pct(enemy.hp, enemy.maxHp);
    return `
      <article class="battle-unit enemy-unit ${enemy.hp <= 0 ? "dead" : ""} ${enemy.boss ? "boss-unit" : ""} ${isHit ? "is-hit" : ""} ${targetable ? "targetable" : ""}" style="--unit-index:${index}">
        <div class="unit-status-strip">
          ${enemy.statuses
            .map((status) => {
              const info = STATUS_INFO[status.id];
              return `<span class="status-chip ${info.className}" title="${info.description}">${info.short}</span>`;
            })
            .join("")}
        </div>
        <button class="unit-sprite-wrap" ${targetable ? `data-action="battle-target" data-uid="${enemy.uid}"` : 'tabindex="-1"'} aria-label="${escapeHtml(enemy.name)}">
          <span class="unit-aura enemy-aura"></span>
          <img class="unit-sprite enemy-sprite" src="${enemy.artwork}" alt="${escapeHtml(enemy.name)}" draggable="false" />
          <span class="ground-shadow"></span>
          ${
            hit
              ? `<span class="hit-float ${hit.kind}">${hit.kind === "heal" ? "+" : "−"}${hit.amount}${hit.text ? `<small>${escapeHtml(hit.text)}</small>` : ""}</span>`
              : ""
          }
        </button>
        <div class="unit-data">
          <div class="unit-name-row">
            <strong>${escapeHtml(enemy.name)}</strong>
            ${enemy.boss ? `<small class="boss-mark">BOSS</small>` : `<small>Lv.? </small>`}
          </div>
          <div class="unit-bars">
            <span class="bar hp enemy"><i style="width:${hpPct}%"></i><em>${enemy.hp} / ${enemy.maxHp}</em></span>
          </div>
        </div>
      </article>
    `;
  }

  private renderBattleCommand(): string {
    const battle = this.battle;
    if (!battle) return "";
    const actor = battle.activeAlly;
    const notice = battle.notice
      ? `<div class="battle-notice">${icon("sparkle", 14)} ${escapeHtml(battle.notice)}</div>`
      : "";

    if (battle.phase === "choose" && actor) {
      if (battle.mode === "skills") {
        const skills = battle.actorSkills;
        return `
          <div class="command-main">
            <div class="command-subhead">
              <button class="back-chip" data-action="battle-back">${icon("west", 15)} 返回</button>
              <div><span>血源术式</span><small>${actor.name} · MP ${actor.mp} / ${actor.maxMp}</small></div>
            </div>
            <div class="choice-list skill-choice-list">
              ${skills
                .map((skill) => {
                  const disabled = skill.mp > actor.mp;
                  return `
                    <button class="choice-card ${disabled ? "disabled" : ""}" data-action="battle-skill" data-id="${skill.id}" ${disabled ? "disabled" : ""}>
                      <span class="choice-icon">${icon(this.skillIcon(skill.element), 19)}</span>
                      <span class="choice-copy">
                        <strong>${escapeHtml(skill.name)} <em>${skill.mp} MP</em></strong>
                        <small>${escapeHtml(skill.description)}</small>
                      </span>
                      ${disabled ? `<span class="choice-lock">${icon("lock", 15)}</span>` : icon("arrow", 15)}
                    </button>
                  `;
                })
                .join("")}
            </div>
            ${notice}
          </div>
        `;
      }

      if (battle.mode === "items") {
        const items = battle.actorItems;
        return `
          <div class="command-main">
            <div class="command-subhead">
              <button class="back-chip" data-action="battle-back">${icon("west", 15)} 返回</button>
              <div><span>行囊</span><small>战斗道具</small></div>
            </div>
            <div class="choice-list item-choice-list">
              ${
                items.length
                  ? items
                      .map(
                        ({ item, count }) => `
                        <button class="choice-card" data-action="battle-item" data-id="${item.id}">
                          <span class="choice-icon">${icon(item.use?.kind === "mana" ? "moon" : item.id === "smoke-bomb" ? "flee" : item.use?.kind === "revive" ? "flame" : "flask", 19)}</span>
                          <span class="choice-copy">
                            <strong>${escapeHtml(item.name)} <em>×${count}</em></strong>
                            <small>${escapeHtml(item.description)}</small>
                          </span>
                          ${icon("arrow", 15)}
                        </button>
                      `
                      )
                      .join("")
                  : `<p class="empty-command">行囊中没有任何可以用于战斗的道具。</p>`
              }
            </div>
            ${notice}
          </div>
        `;
      }

      if (battle.mode === "target") {
        const pending = battle.pendingAction;
        const targetKind = pending?.targetKind ?? "enemy";
        const validTargets = battle.allCombatants.filter((unit) =>
          battle.isTargetValid(unit.uid)
        );
        return `
          <div class="command-main target-command">
            <div class="command-subhead">
              <button class="back-chip" data-action="battle-back">${icon("west", 15)} 返回</button>
              <div><span>选择目标</span><small>${
                pending?.type === "skill"
                  ? escapeHtml(SKILLS[pending.id]?.name ?? "")
                  : pending?.type === "item"
                    ? escapeHtml(ITEMS[pending.id]?.name ?? "")
                    : "普通攻击"
              }</small></div>
            </div>
            <div class="target-choice-row">
              ${validTargets
                .map(
                  (target) => `
                    <button class="target-choice" data-action="battle-target" data-uid="${target.uid}">
                      <span class="target-type">${icon(targetKind === "enemy" ? "skull" : "heart", 16)}</span>
                      <span><strong>${escapeHtml(target.name)}</strong><small>${target.hp} / ${target.maxHp} HP</small></span>
                      ${icon("arrow", 15)}
                    </button>
                  `
                )
                .join("")}
            </div>
            ${notice}
          </div>
        `;
      }

      return `
        <div class="command-main root-command">
          <div class="command-actor">
            <span class="command-actor-portrait" style="--portrait:url('${CHARACTERS[actor.characterId].artwork}')">
              <img src="${CHARACTERS[actor.characterId].artwork}" alt="" />
            </span>
            <span>
              <strong>${escapeHtml(actor.name)}</strong>
              <small>${escapeHtml(CHARACTERS[actor.characterId].title)} · Lv.${actor.level}</small>
            </span>
          </div>
          <div class="command-grid">
            <button class="combat-command primary" data-action="battle-attack">
              ${icon("sword", 24)}<span><strong>攻击</strong><small>ATTACK</small></span>
            </button>
            <button class="combat-command" data-action="battle-skills">
              ${icon("magic", 24)}<span><strong>术式</strong><small>ARCANA</small></span>
            </button>
            <button class="combat-command" data-action="battle-items">
              ${icon("item", 24)}<span><strong>道具</strong><small>ITEMS</small></span>
            </button>
            <button class="combat-command" data-action="battle-defend">
              ${icon("defend", 24)}<span><strong>防御</strong><small>GUARD</small></span>
            </button>
            <button class="combat-command subtle" data-action="battle-flee" ${battle.boss ? "disabled" : ""}>
              ${icon("flee", 21)}<span><strong>撤离</strong><small>${battle.boss ? "封锁" : "FLEE"}</small></span>
            </button>
          </div>
          ${notice}
        </div>
      `;
    }

    if (battle.phase === "victory") {
      return `<div class="command-waiting victory-wait"><span>${icon("crown", 22)}</span><div><strong>战斗胜利</strong><small>THE SHADOW RECEDES</small></div></div>`;
    }
    if (battle.phase === "defeat") {
      return `<div class="command-waiting defeat-wait"><span>${icon("moon", 22)}</span><div><strong>圣血源熄灭</strong><small>THE NIGHT CLAIMS ALL</small></div></div>`;
    }
    if (battle.phase === "fled") {
      return `<div class="command-waiting"><span>${icon("flee", 22)}</span><div><strong>撤离战场</strong><small>INTO THE FOG</small></div></div>`;
    }
    return `<div class="command-waiting"><span class="waiting-pulse"></span><div><strong>${battle.activeCombatant?.kind === "enemy" ? "敌方行动" : "命运正在转动"}</strong><small>PLEASE WAIT</small></div></div>`;
  }

  private skillIcon(element: string): IconName {
    if (element === "ice") return "snow";
    if (element === "fire") return "flame";
    if (element === "holy") return "sparkle";
    if (element === "dark") return "moon";
    if (element === "arcane") return "star";
    return "sword";
  }

  private async showVictoryModal(reward?: BattleReward): Promise<void> {
    this.overlayKind = "reward";
    this.overlayRoot.innerHTML = `
      <div class="modal-scrim result-scrim">
        <section class="modal-card battle-result-card victory-card">
          <div class="result-halo">${this.crossSigilSvg()}</div>
          <div class="modal-kicker">VICTORY · BLOOD MOON RECEDES</div>
          <h2>战斗胜利</h2>
          ${
            reward
              ? `<div class="reward-summary">
                   <div class="reward-stat"><span>经验</span><strong>${reward.xp}</strong><small>XP</small></div>
                   <div class="reward-stat"><span>金币</span><strong>${reward.gold}</strong><small>G</small></div>
                 </div>
                 ${
                   reward.levels.length
                     ? `<div class="level-up-list">${reward.levels
                         .map(
                           (entry) =>
                             `<span>${icon("sparkle", 15)} ${escapeHtml(
                               CHARACTERS[entry.hero].name
                             )} 达到 Lv.${entry.level}</span>`
                         )
                         .join("")}</div>`
                     : ""
                 }
                 <div class="reward-drops">
                   ${
                     Object.entries(reward.items).length
                       ? Object.entries(reward.items)
                           .map(
                             ([id, count]) =>
                               `<span>${icon("bag", 14)}${escapeHtml(
                                 ITEMS[id]?.name ?? id
                               )} ×${count}</span>`
                           )
                           .join("")
                       : `<span class="muted">敌人没有留下可用的战利品。</span>`
                   }
                 </div>`
              : `<p class="muted">浓雾散去，前路重新显现。</p>`
          }
          <button class="button primary wide-result-button" id="victory-continue">
            继续深入 ${icon("arrow")}
          </button>
        </section>
      </div>
    `;
    audio.sfx("victory");
    await new Promise<void>((resolve) => {
      const button = document.getElementById("victory-continue");
      button?.addEventListener("click", () => {
        this.overlayRoot.innerHTML = "";
        this.overlayKind = "none";
        resolve();
      });
    });
    audio.sfx("confirm");
  }

  private async showDefeatModal(): Promise<"retry" | "retreat"> {
    this.overlayKind = "defeat";
    this.overlayRoot.innerHTML = `
      <div class="modal-scrim result-scrim defeat-scrim">
        <section class="modal-card battle-result-card defeat-card">
          <div class="result-halo moon">${this.crossSigilSvg()}</div>
          <div class="modal-kicker">THE BLOOD OATH REMAINS</div>
          <h2>血之誓约未断</h2>
          <p>圣血源会在黎明前重新燃起。这里没有付费复活，也不会失去金币与进度。</p>
          <div class="defeat-choices">
            <button class="button primary" id="defeat-retry">再战一次 ${icon("sword")}</button>
            <button class="button ghost" id="defeat-retreat">返回祈祷之地 ${icon("pray")}</button>
          </div>
          <small class="defeat-note">再次挑战时，队伍将以完整状态开始。</small>
        </section>
      </div>
    `;
    audio.sfx("defeat");
    return await new Promise<"retry" | "retreat">((resolve) => {
      document.getElementById("defeat-retry")?.addEventListener("click", () => {
        this.overlayRoot.innerHTML = "";
        this.overlayKind = "none";
        resolve("retry");
      });
      document.getElementById("defeat-retreat")?.addEventListener("click", () => {
        this.overlayRoot.innerHTML = "";
        this.overlayKind = "none";
        resolve("retreat");
      });
    });
  }

  private showEnding(): void {
    if (!this.state) return;
    this.battle = undefined;
    this.overlayRoot.innerHTML = "";
    this.overlayKind = "none";
    this.state.flags.endingSeen = true;
    saveGame(this.state);
    this.screen = "ending";
    this.render();
  }

  private renderEnding(): string {
    if (!this.state) return "";
    const members = partyHeroes(this.state);
    return `
      <div class="ending-screen">
        <div class="ending-backdrop"></div>
        <div class="ending-wash"></div>
        <div class="ending-grain grain-layer"></div>
        <div class="ending-vignette"></div>
        <div class="ending-moon"></div>
        <header class="ending-header">
          <span>DEMON CASTLE · BLOOD SUMMON</span>
          <span>FIN · 1779</span>
        </header>
        <main class="ending-content">
          <div class="ending-title-block">
            <p>THE FIRST CHAPTER ENDS</p>
            <h1>血月落尽</h1>
            <div class="title-ornament"><span></span>${this.crossSigilSvg()}<span></span></div>
          </div>
          <div class="ending-narrative">
            ${ENDING_LINES.map(
              (line, index) => `
                <p class="${line.speaker === "旁白" ? "narration" : "spoken"}" style="--line-index:${index}">
                  ${line.speaker !== "旁白" ? `<strong>${escapeHtml(line.speaker)}</strong>` : ""}
                  <span>${escapeHtml(line.text)}</span>
                </p>
              `
            ).join("")}
          </div>
          <div class="ending-stats">
            <div><span>旅途时间</span><strong>${formatPlayTime(this.state.playSeconds)}</strong></div>
            <div><span>探索房间</span><strong>${Object.keys(this.state.visited).length} / ${ROOM_LIST.length}</strong></div>
            <div><span>最终金币</span><strong>${this.state.gold} G</strong></div>
            <div><span>幸存队伍</span><strong>${members.length} / 6</strong></div>
          </div>
          <div class="ending-roster">
            ${members
              .map((id) => {
                const def = CHARACTERS[id];
                const hero = this.state!.party[id];
                return `<div class="ending-hero" style="--hero-color:${def.color}">
                  <span style="--portrait:url('${def.artwork}')"><img src="${def.artwork}" alt="" /></span>
                  <strong>${escapeHtml(def.name)}</strong><small>Lv.${hero?.level ?? 1}</small>
                </div>`;
              })
              .join("")}
          </div>
          <div class="ending-actions">
            <button class="button primary" data-action="ending-explore">继续在王城中漫游 ${icon("compass")}</button>
            <button class="button ghost" data-action="ending-title">回到标题 ${icon("moon")}</button>
          </div>
          <div class="ending-credits">
            <span>基于 2006 年 Java ME 手机游戏《恶魔城RPG · 血之召唤加强版》的现代同人重制</span>
            <span>全新高清美术 · 原版玩法现代化 · 非商业用途 · 原作版权归原权利人所有</span>
          </div>
        </main>
      </div>
    `;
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
    this.overlayKind = "menu";
    this.overlayRoot.innerHTML = `
      <div class="modal-scrim menu-scrim">
        <section class="menu-modal">
          <header class="menu-header">
            <div>
              <span class="modal-kicker">THE BLOOD ARCHIVE</span>
              <h2>旅途整备</h2>
            </div>
            <div class="menu-meta">
              <span>${icon("star", 14)} ${this.state.gold} G</span>
              <span>${icon("moon", 14)} ${formatPlayTime(this.state.playSeconds)}</span>
              <button class="icon-button square" data-overlay-action="close" aria-label="关闭">${icon("close")}</button>
            </div>
          </header>
          <nav class="menu-tabs">
            <button class="${this.menuTab === "party" ? "active" : ""}" data-overlay-action="menu-tab" data-tab="party">${icon("team", 17)} 队伍</button>
            <button class="${this.menuTab === "items" ? "active" : ""}" data-overlay-action="menu-tab" data-tab="items">${icon("bag", 17)} 行囊</button>
            <button class="${this.menuTab === "quests" ? "active" : ""}" data-overlay-action="menu-tab" data-tab="quests">${icon("scroll", 17)} 旅途</button>
            <button class="${this.menuTab === "system" ? "active" : ""}" data-overlay-action="menu-tab" data-tab="system">${icon("gear", 17)} 系统</button>
          </nav>
          <div class="menu-body">
            ${this.renderMenuContent()}
          </div>
        </section>
      </div>
    `;
  }

  private renderMenuContent(): string {
    if (!this.state) return "";
    if (this.menuTab === "party") return this.renderPartyMenu();
    if (this.menuTab === "items") return this.renderItemsMenu();
    if (this.menuTab === "quests") return this.renderQuestMenu();
    return this.renderSystemMenu();
  }

  private renderPartyMenu(): string {
    if (!this.state) return "";
    const party = partyHeroes(this.state);
    const selected =
      this.menuHero && this.state.party[this.menuHero] ? this.menuHero : party[0];
    if (!selected) return "";
    this.menuHero = selected;
    return `
      <div class="party-menu-layout">
        <aside class="roster-column">
          <div class="menu-section-title"><span>圣血源名录</span><small>${party.length} / 6</small></div>
          <div class="roster-list">
            ${party
              .map((id) => {
                const def = CHARACTERS[id];
                const hero = this.state!.party[id]!;
                const active = this.state!.activeParty.includes(id);
                const stats = effectiveHeroStats(this.state!, id);
                return `
                  <button class="roster-entry ${id === selected ? "selected" : ""} ${active ? "active-member" : ""}" data-overlay-action="menu-hero" data-id="${id}">
                    <span class="roster-portrait" style="--hero-color:${def.color};--portrait:url('${def.artwork}')">
                      <img src="${def.artwork}" alt="" />
                    </span>
                    <span class="roster-copy">
                      <strong>${escapeHtml(def.name)}</strong>
                      <small>${escapeHtml(def.role)} · Lv.${hero.level}</small>
                      <span class="roster-hp"><i style="width:${pct(hero.hp, stats.hp)}%"></i></span>
                    </span>
                    ${active ? `<em class="active-dot" title="当前上阵">${icon("check", 10)}</em>` : ""}
                  </button>
                `;
              })
              .join("")}
          </div>
          <div class="roster-note">${icon("sparkle", 14)} 最多 3 人上阵；后备成员仍会获得全部经验。</div>
        </aside>
        <section class="hero-detail-column">
          ${this.renderHeroDetail(selected)}
        </section>
      </div>
    `;
  }

  private renderHeroDetail(id: CharacterId): string {
    if (!this.state) return "";
    const def = CHARACTERS[id];
    const hero = this.state.party[id]!;
    const stats = effectiveHeroStats(this.state, id);
    const active = this.state.activeParty.includes(id);
    const nextXp = hero.level >= 20 ? 0 : xpForNextLevel(hero.level);
    const xpPct = hero.level >= 20 ? 100 : pct(hero.xp, nextXp);
    if (this.menuEquipSlot) {
      return this.renderEquipmentPicker(id, this.menuEquipSlot);
    }
    const slots: { slot: EquipSlot; label: string; icon: IconName }[] = [
      { slot: "weapon", label: "武器", icon: "sword" },
      { slot: "armor", label: "护甲", icon: "shield" },
      { slot: "relic", label: "圣遗物", icon: "sparkle" },
    ];
    return `
      <div class="hero-detail">
        <div class="hero-detail-hero">
          <div class="hero-detail-art" style="--hero-color:${def.color}">
            <div class="detail-art-glow"></div>
            <img src="${def.artwork}" alt="${escapeHtml(def.name)}" />
          </div>
          <div class="hero-detail-heading">
            <div class="hero-name-english">${escapeHtml(def.english)}</div>
            <h3>${escapeHtml(def.name)}</h3>
            <p>${escapeHtml(def.title)} · ${escapeHtml(def.role)}</p>
            <div class="hero-bloodline">${icon("sparkle", 13)} 圣血源：${escapeHtml(def.bloodSource)}</div>
            <p class="hero-description">${escapeHtml(def.description)}</p>
            <div class="hero-active-row">
              <span class="${active ? "in" : "out"}">${active ? "当前上阵" : "后备待命"}</span>
              <button class="button small ${active ? "ghost" : "primary"}" data-overlay-action="menu-toggle-active" data-id="${id}" ${!active && this.state.activeParty.length >= 3 ? "disabled" : ""}>
                ${active ? "移出上阵队伍" : "加入上阵队伍"}
              </button>
            </div>
          </div>
        </div>
        <div class="level-progress">
          <div><strong>Lv.${hero.level}</strong><span>${hero.xp} / ${hero.level >= 20 ? "MAX" : nextXp} XP</span></div>
          <div class="xp-track"><i style="width:${xpPct}%"></i></div>
        </div>
        <div class="stats-grid">
          ${this.statCell("生命", stats.hp, hero.hp)}
          ${this.statCell("魔力", stats.mp, hero.mp)}
          <div class="stat-cell"><span>攻击</span><strong>${stats.atk}</strong></div>
          <div class="stat-cell"><span>防御</span><strong>${stats.def}</strong></div>
          <div class="stat-cell"><span>魔力强度</span><strong>${stats.mag}</strong></div>
          <div class="stat-cell"><span>速度</span><strong>${stats.spd}</strong></div>
          <div class="stat-cell"><span>幸运</span><strong>${stats.luck}</strong></div>
        </div>
        <div class="hero-detail-grid">
          <section class="equipment-panel">
            <div class="menu-section-title"><span>装备</span><small>EQUIPMENT</small></div>
            <div class="equipment-slots">
              ${slots
                .map((slot) => {
                  const equipped = hero.equipment[slot.slot];
                  const piece = equipped ? EQUIPMENT[equipped] : undefined;
                  return `
                    <button class="equipment-slot" data-overlay-action="menu-slot" data-slot="${slot.slot}">
                      <span class="slot-icon">${icon(slot.icon, 19)}</span>
                      <span class="slot-copy">
                        <small>${slot.label}</small>
                        <strong>${escapeHtml(piece?.name ?? "未装备")}</strong>
                        <em>${piece ? this.bonusSummary(piece.bonus) : "点击选择装备"}</em>
                      </span>
                      ${icon("arrow", 15)}
                    </button>
                  `;
                })
                .join("")}
            </div>
          </section>
          <section class="skill-panel">
            <div class="menu-section-title"><span>血源术式</span><small>ARCANA</small></div>
            <div class="skill-list">
              ${def.unlocks
                .map((unlock) => {
                  const skill = SKILLS[unlock.skill];
                  const unlocked = hero.level >= unlock.level;
                  return `
                    <div class="skill-row ${unlocked ? "unlocked" : "locked"}">
                      <span class="skill-glyph">${icon(unlocked ? this.skillIcon(skill.element) : "lock", 16)}</span>
                      <span>
                        <strong>${escapeHtml(skill.name)} <em>${skill.mp} MP</em></strong>
                        <small>${unlocked ? escapeHtml(skill.description) : `Lv.${unlock.level} 解锁`}</small>
                      </span>
                    </div>
                  `;
                })
                .join("")}
            </div>
          </section>
        </div>
      </div>
    `;
  }

  private statCell(label: string, max: number, current: number): string {
    return `<div class="stat-cell"><span>${label}</span><strong>${max}</strong><small>${current} / ${max}</small></div>`;
  }

  private bonusSummary(bonus: Record<string, number | undefined>): string {
    const names: Record<string, string> = {
      hp: "生命",
      mp: "魔力",
      atk: "攻击",
      def: "防御",
      mag: "魔强",
      spd: "速度",
      luck: "幸运",
    };
    return Object.entries(bonus)
      .filter((entry): entry is [string, number] => typeof entry[1] === "number")
      .map(([key, value]) => `${names[key] ?? key} +${value}`)
      .join(" · ");
  }

  private renderEquipmentPicker(id: CharacterId, slot: EquipSlot): string {
    if (!this.state) return "";
    const def = CHARACTERS[id];
    const hero = this.state.party[id]!;
    const currentId = hero.equipment[slot];
    const current = currentId ? EQUIPMENT[currentId] : undefined;
    const available = equipmentForSlot(this.state, id, slot);
    const slotLabel = slot === "weapon" ? "武器" : slot === "armor" ? "护甲" : "圣遗物";
    return `
      <div class="equipment-picker">
        <button class="back-chip" data-overlay-action="menu-equip-back">${icon("west", 15)} 返回角色</button>
        <div class="menu-section-title"><span>选择${slotLabel}</span><small>${escapeHtml(def.name)}</small></div>
        <div class="current-equipment">
          <small>当前装备</small>
          <strong>${escapeHtml(current?.name ?? "未装备")}</strong>
          <span>${current ? this.bonusSummary(current.bonus) : "该栏位为空"}</span>
          ${current ? `<button class="button ghost small" data-overlay-action="menu-unequip" data-id="${id}" data-slot="${slot}">卸下</button>` : ""}
        </div>
        <div class="equipment-option-list">
          ${
            available.length
              ? available
                  .map(
                    ({ equipment, count }) => `
                    <button class="equipment-option" data-overlay-action="menu-equip" data-id="${id}" data-equipment="${equipment.id}">
                      <span class="slot-icon">${icon(slot === "weapon" ? "sword" : slot === "armor" ? "shield" : "sparkle", 20)}</span>
                      <span class="slot-copy">
                        <strong>${escapeHtml(equipment.name)} ${count > 1 ? `×${count}` : ""}</strong>
                        <small>${escapeHtml(equipment.description)}</small>
                        <em>${this.bonusSummary(equipment.bonus)}</em>
                      </span>
                      ${icon("arrow", 16)}
                    </button>
                  `
                  )
                  .join("")
              : `<div class="empty-panel"><p>行囊中没有适合该栏位的其他装备。</p><small>探索宝箱与击败首领可获得更好的武器和护甲。</small></div>`
          }
        </div>
      </div>
    `;
  }

  private renderItemsMenu(): string {
    if (!this.state) return "";
    const party = partyHeroes(this.state);
    const target =
      (this.menuItemTarget && this.state.party[this.menuItemTarget]
        ? this.menuItemTarget
        : this.menuHero ?? party[0]) as CharacterId;
    if (this.menuItemTarget !== target) this.menuItemTarget = target;
    const consumables = ITEM_LIST.filter(
      (item) => item.category === "consumable" && itemCount(this.state!, item.id) > 0
    );
    const keys = ITEM_LIST.filter(
      (item) =>
        item.category !== "consumable" && itemCount(this.state!, item.id) > 0
    );
    return `
      <div class="items-menu-layout">
        <section class="items-panel">
          <div class="menu-section-title"><span>消耗品</span><small>CONSUMABLES</small></div>
          <div class="item-target-row">
            <span>使用对象</span>
            ${party
              .map((id) => {
                const def = CHARACTERS[id];
                const hero = this.state!.party[id]!;
                const stats = effectiveHeroStats(this.state!, id);
                return `<button class="target-hero-chip ${id === target ? "selected" : ""} ${hero.hp <= 0 ? "fallen" : ""}" data-overlay-action="menu-item-target" data-id="${id}" style="--hero-color:${def.color}">
                  <span><img src="${def.artwork}" alt="" /></span>
                  <strong>${escapeHtml(def.name)}</strong>
                  <small>${hero.hp}/${stats.hp}</small>
                </button>`;
              })
              .join("")}
          </div>
          <div class="item-grid">
            ${
              consumables.length
                ? consumables
                    .map((item) => {
                      const count = itemCount(this.state!, item.id);
                      return `
                        <div class="item-entry">
                          <span class="item-icon">${icon(item.use?.kind === "mana" ? "moon" : item.use?.kind === "revive" ? "flame" : "flask", 21)}</span>
                          <span class="item-copy">
                            <strong>${escapeHtml(item.name)} <em>×${count}</em></strong>
                            <small>${escapeHtml(item.description)}</small>
                          </span>
                          <button class="button small ghost" data-overlay-action="menu-use-item" data-id="${item.id}">使用</button>
                        </div>
                      `;
                    })
                    .join("")
                : `<div class="empty-panel"><p>行囊里没有可使用的消耗品。</p></div>`
            }
          </div>
        </section>
        <aside class="key-items-panel">
          <div class="menu-section-title"><span>钥匙与信物</span><small>KEY ITEMS</small></div>
          ${
            keys.length
              ? keys
                  .map(
                    (item) => `
                    <div class="key-item">
                      <span>${icon(item.category === "key" ? "key" : "sparkle", 20)}</span>
                      <div><strong>${escapeHtml(item.name)}</strong><small>${escapeHtml(item.description)}</small></div>
                    </div>
                  `
                  )
                  .join("")
              : `<div class="empty-panel"><p>尚未找到特殊信物。</p></div>`
          }
          <div class="bag-equipment-summary">
            <span>${icon("sword", 17)} 背包中的未装备物品</span>
            <strong>${Object.values(this.state.equipmentBag).reduce((sum, count) => sum + count, 0)} 件</strong>
            <small>在「队伍 → 角色 → 装备」中更换。</small>
          </div>
        </aside>
      </div>
    `;
  }

  private renderQuestMenu(): string {
    if (!this.state) return "";
    const milestones = [
      {
        flag: "introGate",
        title: "血月门庭",
        text: "穿过风暴抵达恶魔城，寻找失散的圣血源战士。",
      },
      {
        flag: "boneSentinelDefeated",
        title: "最后一位守门人",
        text: "击败骨誓守卫，取得打开私葬墓室的骨质钥匙。",
      },
      {
        flag: "sigilIce",
        title: "沉水之下",
        text: "击败冰魔使徒，救出白鸢尾圣女芭芭拉，取得霜之圣印。",
      },
      {
        flag: "sigilFire",
        title: "灰烬钟声",
        text: "登上钟楼击败炎魔使徒，救出狮心战士辛普，取得炎之圣印。",
      },
      {
        flag: "sigilDawn",
        title: "晨星归位",
        text: "击碎黑刺、解放威廉，取得最后一道晨星之印。",
      },
      {
        flag: "asuraJoined",
        title: "无明之刃",
        text: "在忆之书库获得阿修罗的协助，打开通往下层的封印。",
      },
      {
        flag: "throneSealSeen",
        title: "永夜王座",
        text: "三道圣印齐鸣，踏入王座大殿终结德古拉。",
      },
      {
        flag: "draculaDefeated",
        title: "血月落尽",
        text: "击败永夜之主，追入时空门后的黑暗。",
      },
    ];
    const firstUndone = milestones.findIndex((entry) => !this.state!.flags[entry.flag]);
    return `
      <div class="quest-menu-layout">
        <section class="main-quest-card">
          <span class="modal-kicker">CURRENT OATH</span>
          <h3>${escapeHtml(currentObjective(this.state))}</h3>
          <p>建议等级与装备都已在祈祷室自动记录。即使战败，也可以免费再次挑战。</p>
          <div class="main-quest-meta">
            <span>${icon("compass", 15)} ${escapeHtml(AREAS[ROOMS[this.state.currentRoom].area].name)}</span>
            <span>${icon("team", 15)} ${partyHeroes(this.state).length} 名同伴</span>
            <span>${icon("crown", 15)} ${Object.keys(this.state.visited).length} 个房间</span>
          </div>
        </section>
        <section class="milestone-panel">
          <div class="menu-section-title"><span>血之章节</span><small>JOURNEY</small></div>
          <div class="milestone-list">
            ${milestones
              .map((entry, index) => {
                const done = Boolean(this.state!.flags[entry.flag]);
                const active = !done && index === firstUndone;
                return `
                  <div class="milestone ${done ? "done" : ""} ${active ? "current" : ""}">
                    <span class="milestone-node">${done ? icon("check", 13) : active ? icon("sparkle", 13) : index + 1}</span>
                    <div>
                      <strong>${escapeHtml(entry.title)}</strong>
                      <small>${escapeHtml(entry.text)}</small>
                    </div>
                    <em>${done ? "已完成" : active ? "进行中" : "未解锁"}</em>
                  </div>
                `;
              })
              .join("")}
          </div>
        </section>
        <aside class="bestiary-panel">
          <div class="menu-section-title"><span>首领记录</span><small>BOSSES</small></div>
          ${[
            ["boneSentinelDefeated", "骨誓守卫·奥列格"],
            ["iceApostleDefeated", "冰魔使徒·维洛妮卡"],
            ["fireApostleDefeated", "炎魔使徒·卡戎"],
            ["williamFreed", "堕落圣骑士·威廉"],
            ["draculaDefeated", "德古拉"],
          ]
            .map(
              ([flag, name]) => `
                <div class="boss-record ${this.state!.flags[flag] ? "defeated" : ""}">
                  <span>${icon(this.state!.flags[flag] ? "check" : "skull", 16)}</span>
                  <strong>${escapeHtml(name)}</strong>
                  <small>${this.state!.flags[flag] ? "已击破" : "尚未遭遇"}</small>
                </div>
              `
            )
            .join("")}
          <div class="bestiary-tip">
            ${icon("eye", 16)}
            <p>在镜影画廊检查那朵染血蔷薇，能发现关于阿修罗与王座捷径的额外记录。</p>
          </div>
        </aside>
      </div>
    `;
  }

  private renderSystemMenu(): string {
    if (!this.state) return "";
    return `
      <div class="system-menu-layout">
        <section class="system-card">
          <div class="menu-section-title"><span>旅程记录</span><small>PROGRESS</small></div>
          <div class="system-stat-grid">
            <div><span>当前章节</span><strong>${romanChapter(this.state.chapter)}</strong></div>
            <div><span>游玩时间</span><strong>${formatPlayTime(this.state.playSeconds)}</strong></div>
            <div><span>探索房间</span><strong>${Object.keys(this.state.visited).length} / ${ROOM_LIST.length}</strong></div>
            <div><span>金币</span><strong>${this.state.gold} G</strong></div>
          </div>
          <button class="button primary wide" data-overlay-action="menu-save">${icon("save")} 保存此刻的血之记忆</button>
          <small class="autosave-note">游戏也会在进入房间、完成剧情、休息与战斗后自动存档。</small>
        </section>
        <section class="settings-card">
          <div class="menu-section-title"><span>设置</span><small>OPTIONS</small></div>
          <button class="setting-row" data-overlay-action="menu-setting" data-setting="music">
            <span>${icon(this.state.settings.music ? "sound" : "mute")} 环境音律</span>
            <em class="${this.state.settings.music ? "on" : ""}">${this.state.settings.music ? "开启" : "关闭"}</em>
          </button>
          <button class="setting-row" data-overlay-action="menu-setting" data-setting="sfx">
            <span>${icon("sparkle")} 战斗音效</span>
            <em class="${this.state.settings.sfx ? "on" : ""}">${this.state.settings.sfx ? "开启" : "关闭"}</em>
          </button>
          <button class="setting-row" data-overlay-action="menu-setting" data-setting="autoBattle">
            <span>${icon("auto")} 默认自动战斗</span>
            <em class="${this.state.settings.autoBattle ? "on" : ""}">${this.state.settings.autoBattle ? "开启" : "关闭"}</em>
          </button>
          <button class="setting-row" data-overlay-action="menu-help">
            <span>${icon("book")} 操作与系统说明</span>
            <em>查看</em>
          </button>
        </section>
        <section class="danger-zone-card">
          <div class="menu-section-title"><span>离开旅途</span><small>EXIT</small></div>
          <p>返回标题前会保留当前自动存档。之后可以从「继续未归之旅」恢复。</p>
          <button class="button danger wide" data-overlay-action="menu-title">返回标题画面</button>
        </section>
      </div>
    `;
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
    const current = ROOMS[this.state.currentRoom];
    this.overlayRoot.innerHTML = `
      <div class="modal-scrim">
        <section class="modal-card prayer-modal">
          <div class="prayer-emblem">${this.crossSigilSvg()}</div>
          <div class="modal-kicker">SANCTUARY · SAFE PASSAGE</div>
          <h2>${escapeHtml(current.name)}的烛火</h2>
          <p class="prayer-flavor">烛火不会替你抹去伤痛，但它会为下一次启程留一盏灯。</p>
          <div class="prayer-actions">
            <button class="button primary" data-overlay-action="prayer-rest">
              ${icon("pray")} 休息、恢复并保存
            </button>
            <button class="button ghost" data-overlay-action="close">继续赶路</button>
          </div>
          <div class="travel-heading">
            <span>已点燃的祈祷之地</span>
            <small>免费传送 · 不触发随机遭遇</small>
          </div>
          <div class="travel-grid">
            ${PRAYER_ROOMS.map((roomId) => {
              const room = ROOMS[roomId];
              const visited = Boolean(this.state!.visited[roomId]);
              const here = roomId === current.id;
              return `
                <button class="travel-point ${visited ? "" : "locked"} ${here ? "current" : ""}" data-overlay-action="prayer-travel" data-id="${roomId}" ${visited && !here ? "" : "disabled"}>
                  <span>${icon(here ? "pray" : visited ? "flame" : "lock", 18)}</span>
                  <span><strong>${escapeHtml(room.name)}</strong><small>${here ? "当前所在" : visited ? escapeHtml(AREAS[room.area].name) : "尚未抵达"}</small></span>
                  ${visited && !here ? icon("arrow", 15) : ""}
                </button>
              `;
            }).join("")}
          </div>
        </section>
      </div>
    `;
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
    this.overlayKind = "shop";
    this.overlayRoot.innerHTML = `
      <div class="modal-scrim menu-scrim">
        <section class="menu-modal shop-modal">
          <header class="menu-header">
            <div>
              <span class="modal-kicker">THE RAVEN MERCHANT</span>
              <h2>渡鸦商人的临时摊位</h2>
            </div>
            <div class="menu-meta">
              <span>${icon("star", 14)} ${this.state.gold} G</span>
              <button class="icon-button square" data-overlay-action="close">${icon("close")}</button>
            </div>
          </header>
          <div class="shop-intro">
            <p>“我卖药品、旧圣物，也收购没人敢讲的故事。价格公道——至少对还活着的人来说。”</p>
            <span>${icon("eye", 15)} 全部交易使用游戏内金币</span>
          </div>
          <nav class="menu-tabs shop-tabs">
            <button class="${this.shopTab === "items" ? "active" : ""}" data-overlay-action="shop-tab" data-tab="items">${icon("flask", 17)} 消耗品</button>
            <button class="${this.shopTab === "equipment" ? "active" : ""}" data-overlay-action="shop-tab" data-tab="equipment">${icon("shield", 17)} 圣遗物</button>
          </nav>
          <div class="shop-list">
            ${
              this.shopTab === "items"
                ? SHOP_STOCK.items
                    .map((id) => {
                      const item = ITEMS[id];
                      if (!item) return "";
                      const affordable = this.state!.gold >= item.price;
                      return `
                        <div class="shop-entry">
                          <span class="shop-icon">${icon(item.use?.kind === "mana" ? "moon" : item.use?.kind === "revive" ? "flame" : "flask", 21)}</span>
                          <span class="shop-copy">
                            <strong>${escapeHtml(item.name)}</strong>
                            <small>${escapeHtml(item.description)}</small>
                            <em>持有 ${itemCount(this.state!, id)}</em>
                          </span>
                          <button class="buy-button ${affordable ? "" : "disabled"}" data-overlay-action="shop-buy-item" data-id="${id}" ${affordable ? "" : "disabled"}>
                            <strong>${item.price}</strong><small>G</small>
                          </button>
                        </div>
                      `;
                    })
                    .join("")
                : SHOP_STOCK.equipment
                    .map((id) => {
                      const piece = EQUIPMENT[id];
                      if (!piece) return "";
                      const sold = this.state!.flags[`shop-sold-${id}`];
                      const affordable = this.state!.gold >= piece.price;
                      return `
                        <div class="shop-entry ${sold ? "sold" : ""}">
                          <span class="shop-icon">${icon(piece.slot === "weapon" ? "sword" : piece.slot === "armor" ? "shield" : "sparkle", 21)}</span>
                          <span class="shop-copy">
                            <strong>${escapeHtml(piece.name)}</strong>
                            <small>${escapeHtml(piece.description)}</small>
                            <em>${this.bonusSummary(piece.bonus)}</em>
                          </span>
                          <button class="buy-button ${sold || !affordable ? "disabled" : ""}" data-overlay-action="shop-buy-equipment" data-id="${id}" ${sold || !affordable ? "disabled" : ""}>
                            <strong>${sold ? "售罄" : piece.price}</strong>${sold ? "" : "<small>G</small>"}
                          </button>
                        </div>
                      `;
                    })
                    .join("")
            }
          </div>
          <div class="shop-footer">
            <span>${icon("sparkle", 14)} 购买后会自动放入行囊。</span>
            <button class="text-button" data-overlay-action="close">离开摊位 ${icon("arrow", 14)}</button>
          </div>
        </section>
      </div>
    `;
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
    this.overlayKind = "objective";
    const progress = [
      ["boneSentinelDefeated", "门庭"],
      ["sigilIce", "霜印"],
      ["sigilFire", "炎印"],
      ["sigilDawn", "晨星"],
      ["asuraJoined", "无明"],
      ["draculaDefeated", "永夜"],
    ] as const;
    this.overlayRoot.innerHTML = `
      <div class="modal-scrim">
        <section class="modal-card objective-modal">
          <div class="modal-kicker">CURRENT OATH</div>
          <h2>此刻的旅途</h2>
          <p class="objective-main">${escapeHtml(currentObjective(this.state))}</p>
          <div class="objective-progress">
            ${progress
              .map(
                ([flag, label], index) => `
                  <span class="${this.state!.flags[flag] ? "done" : ""}">
                    <i>${this.state!.flags[flag] ? icon("check", 11) : index + 1}</i>${label}
                  </span>
                `
              )
              .join("")}
          </div>
          <div class="objective-hint">
            ${icon("compass", 18)}
            <p>祈祷室可免费恢复队伍并传送到已探索的安全区域。战斗失败不会损失进度与金币。</p>
          </div>
          <div class="modal-actions">
            <button class="button ghost" data-overlay-action="close">继续深入</button>
            <button class="button primary" data-overlay-action="menu-quests">打开旅途记录</button>
          </div>
        </section>
      </div>
    `;
  }

  private openHelp(): void {
    this.overlayKind = "help";
    this.overlayRoot.innerHTML = `
      <div class="modal-scrim menu-scrim">
        <section class="menu-modal help-modal">
          <header class="menu-header">
            <div>
              <span class="modal-kicker">TRAVELER'S SCROLL</span>
              <h2>旅途卷轴</h2>
            </div>
            <div class="menu-meta">
              <button class="icon-button square" data-overlay-action="close">${icon("close")}</button>
            </div>
          </header>
          <div class="help-grid">
            <section>
              <div class="menu-section-title"><span>探索</span><small>EXPLORATION</small></div>
              <p>以房间为单位探索恶魔城。每次进入危险房间都会提高暗潮值，暗潮值越高，随机遭遇越容易出现。</p>
              <ul>
                <li><kbd>WASD</kbd> / 方向键：由底部出口按钮移动；数字键 <kbd>1</kbd>–<kbd>4</kbd> 可直达对应出口。</li>
                <li><kbd>E</kbd> 搜寻房间；<kbd>P</kbd> 在祈祷室休息与传送；<kbd>M</kbd> 打开队伍菜单。</li>
                <li>祈祷室会恢复所有生命与魔力、自动保存，并解除随机遭遇。</li>
              </ul>
            </section>
            <section>
              <div class="menu-section-title"><span>战斗</span><small>COMBAT</small></div>
              <p>上阵队伍最多 3 人，按速度轮流行动。攻击、术式、道具与防御各有不同用途。</p>
              <ul>
                <li>点击敌人卡牌或底部目标列表选择目标。</li>
                <li>战斗中可用数字键 <kbd>1</kbd> 攻击、<kbd>2</kbd> 术式、<kbd>3</kbd> 道具、<kbd>4</kbd> 防御。</li>
                <li>自动战斗可随时开关；它会在队伍需要治疗时优先使用回复术式。</li>
                <li>首领战无法撤离。普通战可用道具「退魔烟」确保脱离。</li>
              </ul>
            </section>
            <section>
              <div class="menu-section-title"><span>成长</span><small>PROGRESSION</small></div>
              <p>击败敌人获得经验与金币。所有已加入同伴都会获得经验，后备成员不会掉队。</p>
              <ul>
                <li>角色升级会自动解锁新的血源术式。</li>
                <li>在「队伍」中切换上阵成员，并为每个角色更换武器、护甲与圣遗物。</li>
                <li>消耗品与装备可以在渡鸦商人处购买；探索宝箱也能找到独特装备。</li>
              </ul>
            </section>
            <section class="help-remake-note">
              <div class="menu-section-title"><span>现代重制说明</span><small>REMAKE</small></div>
              <p>本作保留原版探索、队伍战斗、圣血源与剧情主干，同时重制为横屏响应式浏览器游戏。</p>
              <ul>
                <li>彻底移除短信付费、付费开门、付费复活与金币购买限制。</li>
                <li>战败后可免费再战，或回到最近的祈祷室。</li>
                <li>所有正式画面均使用重新生成的高清美术；原版素材仅用于机制对照，不会出现在游戏画面中。</li>
                <li>非商业同人致敬作品，原作及相关权利归原权利人所有。</li>
              </ul>
            </section>
          </div>
          <div class="help-footer">
            <span>自动存档 · 桌面 / 平板 / 手机 · 无需联网账号</span>
            <button class="button primary" data-overlay-action="close">合上卷轴</button>
          </div>
        </section>
      </div>
    `;
  }

  private closeOverlay(): void {
    if (this.overlayKind === "reward" || this.overlayKind === "defeat") return;
    this.overlayRoot.innerHTML = "";
    this.overlayKind = "none";
    this.storyNext = undefined;
    this.storySkip = undefined;
    this.introNext = undefined;
    this.introSkip = undefined;
    audio.sfx("back");
    if (this.state && this.screen !== "battle") this.render();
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

  private handleClick(event: MouseEvent): void {
    const target = (event.target as Element).closest<HTMLElement>("[data-action]");
    if (!target || target.hasAttribute("disabled")) return;
    const action = target.dataset.action;
    if (!action) return;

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

    switch (action) {
      case "close":
        this.closeOverlay();
        break;
      case "confirm-new":
        this.overlayRoot.innerHTML = "";
        this.overlayKind = "none";
        void this.beginNewGame(true);
        break;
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
    this.overlayKind = "confirm";
    this.overlayRoot.innerHTML = `
      <div class="modal-scrim">
        <section class="modal-card compact-modal">
          <div class="modal-kicker">LEAVE THE CASTLE</div>
          <h2>返回标题画面？</h2>
          <p>当前进度会先写入血之记忆。之后可以从标题界面继续。</p>
          <div class="modal-actions">
            <button class="button ghost" data-overlay-action="return-title-no">留在恶魔城</button>
            <button class="button danger" data-overlay-action="return-title-yes">保存并返回</button>
          </div>
        </section>
      </div>
    `;
  }

  private returnToTitle(): void {
    if (this.state) saveGame(this.state);
    this.saveAvailable = hasSaveGame();
    this.state = null;
    this.battle = undefined;
    this.busy = false;
    this.screen = "title";
    this.overlayKind = "none";
    this.overlayRoot.innerHTML = "";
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
