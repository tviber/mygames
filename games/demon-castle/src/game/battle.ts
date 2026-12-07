import {
  CHARACTERS,
  ENCOUNTERS,
  ENEMIES,
  EQUIPMENT,
  ITEMS,
  SKILLS,
} from "./data";
import {
  activeHeroes,
  addExperience,
  effectiveHeroStats,
  spendItem,
  usableItems,
} from "./state";
import type {
  BattleAlly,
  BattleCommand,
  BattleEnemy,
  BattleLogEntry,
  BattlePhase,
  BattleReward,
  CharacterId,
  Combatant,
  Element,
  EncounterDef,
  EnemyMove,
  GameState,
  SkillDef,
  StatusId,
  StatusState,
} from "./types";

export type BattleResultKind = "victory" | "defeat" | "fled";

export interface BattleResult {
  kind: BattleResultKind;
  reward?: BattleReward;
}

export interface BattleEffect {
  kind: "slash" | "thrust" | "ice" | "fire" | "holy" | "dark" | "axe" | "star" | "enemy";
  sourceUid: string;
  targetUids: string[];
  label: string;
}

export interface BattleHit {
  uid: string;
  amount: number;
  kind: "damage" | "heal" | "crit" | "miss";
  text?: string;
}

export type BattleCommandMode = "root" | "skills" | "items" | "target";

interface PendingAction {
  type: "attack" | "skill" | "item";
  id: string;
  targetKind: "enemy" | "ally" | "none";
}

const STATUS_INFO: Record<
  StatusId,
  { name: string; short: string; className: string; description: string }
> = {
  burn: {
    name: "灼烧",
    short: "灼",
    className: "burn",
    description: "回合开始时损失生命。",
  },
  chill: {
    name: "霜寒",
    short: "霜",
    className: "chill",
    description: "速度降低。",
  },
  weaken: {
    name: "虚弱",
    short: "弱",
    className: "weaken",
    description: "攻击与魔力降低。",
  },
  might: {
    name: "战意",
    short: "勇",
    className: "might",
    description: "攻击与魔力提高。",
  },
  shield: {
    name: "护盾",
    short: "盾",
    className: "shield",
    description: "防御提高。",
  },
  haste: {
    name: "疾行",
    short: "疾",
    className: "haste",
    description: "速度提高。",
  },
};

const ELEMENT_NAMES: Record<Element, string> = {
  physical: "物理",
  ice: "冰霜",
  fire: "火焰",
  holy: "神圣",
  dark: "暗影",
  arcane: "奥术",
};

const sleep = (ms: number) => new Promise((resolve) => window.setTimeout(resolve, ms));

function clamp(value: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, value));
}

function statusValue(combatant: Combatant, id: StatusId): number {
  return combatant.statuses.find((status) => status.id === id)?.turns ?? 0;
}

function effectiveAtk(combatant: Combatant): number {
  let value = combatant.atk;
  if (statusValue(combatant, "might") > 0) value *= 1.26;
  if (statusValue(combatant, "weaken") > 0) value *= 0.76;
  return value;
}

function effectiveMag(combatant: Combatant): number {
  let value = combatant.mag;
  if (statusValue(combatant, "might") > 0) value *= 1.24;
  if (statusValue(combatant, "weaken") > 0) value *= 0.76;
  return value;
}

function effectiveDef(combatant: Combatant): number {
  let value = combatant.def;
  if (statusValue(combatant, "shield") > 0) value *= 1.45;
  if (combatant.guarding) value *= 1.55;
  return value;
}

function effectiveSpd(combatant: Combatant): number {
  let value = combatant.spd;
  if (statusValue(combatant, "haste") > 0) value *= 1.28;
  if (statusValue(combatant, "chill") > 0) value *= 0.72;
  return value;
}

function animationForElement(element: Element): BattleEffect["kind"] {
  if (element === "ice") return "ice";
  if (element === "fire") return "fire";
  if (element === "holy") return "holy";
  if (element === "dark") return "dark";
  if (element === "arcane") return "star";
  return "slash";
}

export class BattleEngine {
  readonly encounter: EncounterDef;
  readonly boss: boolean;
  readonly allies: BattleAlly[];
  readonly enemies: BattleEnemy[];
  readonly logs: BattleLogEntry[] = [];
  logsExpanded = false;
  phase: BattlePhase = "intro";
  mode: BattleCommandMode = "root";
  pendingAction?: PendingAction;
  round = 0;
  activeUid?: string;
  orderUids: string[] = [];
  effect?: BattleEffect;
  lastHits: BattleHit[] = [];
  notice?: string;
  auto: boolean;
  victoryReward?: BattleReward;
  result?: BattleResult;

  private readonly state: GameState;
  private readonly onUpdate: () => void;
  private commandResolver?: (command: BattleCommand) => void;
  private autoTimer?: number;
  private logId = 0;
  private readonly damageNumbers = new Map<string, number>();

  constructor(state: GameState, encounterId: string, onUpdate: () => void) {
    const encounter = ENCOUNTERS[encounterId];
    if (!encounter) throw new Error(`Unknown encounter: ${encounterId}`);
    this.state = state;
    this.encounter = encounter;
    this.boss = Boolean(encounter.boss);
    this.auto = state.settings.autoBattle;
    this.onUpdate = onUpdate;
    this.allies = activeHeroes(state).map((id) => this.createAlly(id));
    this.enemies = this.createEnemies(encounter);
  }

  get activeCombatant(): Combatant | undefined {
    return [...this.allies, ...this.enemies].find((unit) => unit.uid === this.activeUid);
  }

  get activeAlly(): BattleAlly | undefined {
    return this.allies.find((ally) => ally.uid === this.activeUid);
  }

  get allCombatants(): Combatant[] {
    return [...this.allies, ...this.enemies];
  }

  get actorSkills(): SkillDef[] {
    const ally = this.activeAlly;
    if (!ally) return [];
    return this.skillsFor(ally);
  }

  get actorItems() {
    return usableItems(this.state, "battle");
  }

  get canFlee(): boolean {
    return !this.boss && this.phase === "choose";
  }

  get isCommandable(): boolean {
    return this.phase === "choose" && Boolean(this.activeAlly);
  }

  get logsToShow(): BattleLogEntry[] {
    return this.logs.slice(this.logsExpanded ? -14 : -5);
  }

  statusInfo(id: StatusId) {
    return STATUS_INFO[id];
  }

  allyCharacter(id: CharacterId) {
    return CHARACTERS[id];
  }

  combatantByUid(uid: string): Combatant | undefined {
    return this.allCombatants.find((unit) => unit.uid === uid);
  }

  skillsFor(ally: BattleAlly): SkillDef[] {
    const def = CHARACTERS[ally.characterId];
    return def.unlocks
      .filter((unlock) => unlock.level <= this.state.party[ally.characterId]?.level!)
      .map((unlock) => SKILLS[unlock.skill])
      .filter(Boolean);
  }

  async start(): Promise<BattleResult> {
    this.log(`遭遇 ${this.encounter.name}`, "system");
    this.log(this.encounter.subtitle, "normal");
    this.onUpdate();
    await sleep(950);
    this.round = 1;
    while (!this.result) {
      this.orderUids = this.buildTurnOrder();
      this.log(`第 ${this.round} 回合`, "system");
      this.onUpdate();
      await sleep(320);
      for (const uid of this.orderUids) {
        if (this.result) break;
        const combatant = this.combatantByUid(uid);
        if (!combatant || combatant.hp <= 0) continue;
        this.activeUid = uid;
        this.pendingAction = undefined;
        this.mode = "root";
        this.notice = undefined;
        this.phase = combatant.kind === "ally" ? "choose" : "animating";
        await this.tickTurnStart(combatant);
        if (this.result || combatant.hp <= 0) continue;
        if (combatant.kind === "ally") {
          const command = await this.awaitCommand();
          if (this.result) break;
          await this.performAllyCommand(combatant, command);
        } else {
          this.onUpdate();
          await sleep(520);
          await this.performEnemyTurn(combatant);
        }
        this.checkOutcome();
        if (this.result) break;
        this.onUpdate();
        await sleep(240);
      }
      if (!this.result) {
        this.round += 1;
        await sleep(240);
      }
    }
    this.syncAllies();
    this.onUpdate();
    return this.result;
  }

  openSkills(): void {
    if (!this.isCommandable) return;
    this.cancelAuto();
    this.mode = "skills";
    this.pendingAction = undefined;
    this.notice = undefined;
    this.onUpdate();
  }

  beginAttack(): void {
    if (!this.isCommandable) return;
    this.cancelAuto();
    this.pendingAction = {
      type: "attack",
      id: "attack",
      targetKind: "enemy",
    };
    this.mode = "target";
    this.notice = undefined;
    this.onUpdate();
  }

  openItems(): void {
    if (!this.isCommandable) return;
    this.cancelAuto();
    this.mode = "items";
    this.pendingAction = undefined;
    this.notice = undefined;
    this.onUpdate();
  }

  backToRoot(): void {
    if (!this.isCommandable) return;
    this.mode = "root";
    this.pendingAction = undefined;
    this.notice = undefined;
    this.onUpdate();
  }

  selectSkill(skillId: string): void {
    if (!this.isCommandable) return;
    const actor = this.activeAlly;
    const skill = SKILLS[skillId];
    if (!actor || !skill) return;
    if (!this.skillsFor(actor).some((entry) => entry.id === skillId)) return;
    if (actor.mp < skill.mp) {
      this.notice = "魔力不足。";
      this.onUpdate();
      return;
    }
    if (skill.target === "enemy" || skill.target === "ally") {
      this.pendingAction = {
        type: "skill",
        id: skillId,
        targetKind: skill.target,
      };
      this.mode = "target";
      this.notice = undefined;
      this.onUpdate();
      return;
    }
    this.commitAction({ type: "skill", skill: skillId });
  }

  selectItem(itemId: string): void {
    if (!this.isCommandable) return;
    const item = ITEMS[itemId];
    if (!item || (this.state.inventory[itemId] ?? 0) < 1) return;
    if (itemId === "smoke-bomb") {
      if (this.boss) {
        this.notice = "强敌封锁了退路，退魔烟无法生效。";
        this.mode = "root";
        this.onUpdate();
        return;
      }
      this.commitAction({ type: "item", item: itemId });
      return;
    }
    if (!item.use) return;
    this.pendingAction = {
      type: "item",
      id: itemId,
      targetKind: "ally",
    };
    this.mode = "target";
    this.notice = undefined;
    this.onUpdate();
  }

  selectTarget(uid: string): void {
    if (!this.isCommandable || !this.pendingAction) return;
    const pending = this.pendingAction;
    if (pending.type === "attack") {
      this.commitAction({ type: "attack", target: uid });
    } else if (pending.type === "skill") {
      this.commitAction({
        type: "skill",
        skill: pending.id,
        target: uid,
      });
    } else {
      this.commitAction({
        type: "item",
        item: pending.id,
        target: uid,
      });
    }
  }

  attack(uid: string): void {
    if (!this.isCommandable) return;
    this.commitAction({ type: "attack", target: uid });
  }

  defend(): void {
    if (!this.isCommandable) return;
    this.commitAction({ type: "defend" });
  }

  flee(): void {
    if (!this.isCommandable) return;
    this.commitAction({ type: "flee" });
  }

  toggleAuto(): void {
    this.auto = !this.auto;
    this.state.settings.autoBattle = this.auto;
    if (this.auto) {
      this.scheduleAuto();
    } else {
      this.cancelAuto();
    }
    this.onUpdate();
  }

  toggleLogs(): void {
    this.logsExpanded = !this.logsExpanded;
    this.onUpdate();
  }

  isTargetValid(uid: string): boolean {
    const pending = this.pendingAction;
    if (!pending) return false;
    const target = this.combatantByUid(uid);
    if (!target) return false;
    const revive = pending.type === "skill" && SKILLS[pending.id]?.kind === "revive";
    const itemRevive = pending.type === "item" && ITEMS[pending.id]?.use?.kind === "revive";
    if (pending.targetKind === "enemy") {
      return target.kind === "enemy" && target.hp > 0;
    }
    if (pending.targetKind === "ally") {
      if (revive || itemRevive) return target.kind === "ally" && target.hp <= 0;
      return target.kind === "ally" && target.hp > 0;
    }
    return false;
  }

  private createAlly(id: CharacterId): BattleAlly {
    const def = CHARACTERS[id];
    const hero = this.state.party[id]!;
    const stats = effectiveHeroStats(this.state, id);
    const hp = clamp(hero.hp, 0, stats.hp);
    const mp = clamp(hero.mp, 0, stats.mp);
    hero.hp = hp;
    hero.mp = mp;
    return {
      kind: "ally",
      uid: `ally-${id}`,
      characterId: id,
      name: def.name,
      level: hero.level,
      hp,
      maxHp: stats.hp,
      mp,
      maxMp: stats.mp,
      atk: stats.atk,
      def: stats.def,
      mag: stats.mag,
      spd: stats.spd,
      luck: stats.luck,
      statuses: [],
      guarding: false,
    };
  }

  private createEnemies(encounter: EncounterDef): BattleEnemy[] {
    const suffixes = ["甲", "乙", "丙", "丁"];
    const total = new Map<string, number>();
    encounter.enemies.forEach((id) => total.set(id, (total.get(id) ?? 0) + 1));
    const seen = new Map<string, number>();
    return encounter.enemies.map((id, index) => {
      const def = ENEMIES[id];
      if (!def) throw new Error(`Unknown enemy: ${id}`);
      const count = seen.get(id) ?? 0;
      seen.set(id, count + 1);
      const suffix = (total.get(id) ?? 0) > 1 ? ` ${suffixes[count]}` : "";
      return {
        kind: "enemy",
        uid: `enemy-${index}-${id}`,
        enemyId: id,
        name: `${def.name}${suffix}`,
        title: def.title,
        artwork: def.artwork,
        hp: def.hp,
        maxHp: def.hp,
        atk: def.atk,
        def: def.def,
        mag: def.mag,
        spd: def.spd,
        luck: def.luck,
        xp: def.xp,
        gold: def.gold,
        statuses: [],
        guarding: false,
        boss: Boolean(def.boss),
      };
    });
  }

  private async awaitCommand(): Promise<BattleCommand> {
    this.phase = "choose";
    this.mode = "root";
    this.pendingAction = undefined;
    this.onUpdate();
    return new Promise<BattleCommand>((resolve) => {
      this.commandResolver = resolve;
      this.scheduleAuto();
    });
  }

  private commitAction(command: BattleCommand): void {
    if (!this.commandResolver) return;
    this.cancelAuto();
    const resolve = this.commandResolver;
    this.commandResolver = undefined;
    this.phase = "animating";
    this.mode = "root";
    this.pendingAction = undefined;
    this.notice = undefined;
    this.onUpdate();
    resolve(command);
  }

  private scheduleAuto(): void {
    this.cancelAuto();
    if (!this.auto || !this.commandResolver || this.mode !== "root") return;
    this.autoTimer = window.setTimeout(() => {
      if (!this.auto || !this.commandResolver || !this.isCommandable) return;
      const actor = this.activeAlly;
      if (!actor) return;
      const command = this.buildAutoCommand(actor);
      this.commitAction(command);
    }, 620);
  }

  private cancelAuto(): void {
    if (this.autoTimer) window.clearTimeout(this.autoTimer);
    this.autoTimer = undefined;
  }

  private buildAutoCommand(actor: BattleAlly): BattleCommand {
    const livingAllies = this.allies.filter((ally) => ally.hp > 0);
    const livingEnemies = this.enemies.filter((enemy) => enemy.hp > 0);
    const lowestAlly = [...livingAllies].sort(
      (a, b) => a.hp / a.maxHp - b.hp / b.maxHp
    )[0];
    const lowestEnemy = [...livingEnemies].sort((a, b) => a.hp - b.hp)[0];
    const skills = this.skillsFor(actor).filter((skill) => skill.mp <= actor.mp);
    const healSkills = skills
      .filter((skill) => skill.kind === "heal" && skill.target !== "enemy")
      .sort((a, b) => b.power - a.power);

    if (lowestAlly && lowestAlly.hp / lowestAlly.maxHp < 0.5 && healSkills.length > 0) {
      const skill = healSkills[0];
      if (skill.target === "all-allies" || skill.target === "self") {
        return { type: "skill", skill: skill.id };
      }
      return { type: "skill", skill: skill.id, target: lowestAlly.uid };
    }

    if (actor.hp / actor.maxHp < 0.3) {
      const potion = (this.state.inventory["hi-potion"] ?? 0) > 0 ? "hi-potion" : "potion";
      if ((this.state.inventory[potion] ?? 0) > 0) {
        return { type: "item", item: potion, target: actor.uid };
      }
    }

    const damageSkills = skills
      .filter((skill) => ["physical", "magic", "drain"].includes(skill.kind))
      .sort((a, b) => b.power * (b.hits ?? 1) - a.power * (a.hits ?? 1));
    if (damageSkills.length > 0 && Math.random() < 0.72) {
      const aoe = damageSkills.find(
        (skill) => skill.target === "all-enemies" && livingEnemies.length > 1
      );
      const chosen = aoe ?? damageSkills[0];
      if (chosen.target === "all-enemies") {
        return { type: "skill", skill: chosen.id };
      }
      return { type: "skill", skill: chosen.id, target: lowestEnemy?.uid };
    }

    return { type: "attack", target: lowestEnemy?.uid ?? "" };
  }

  private buildTurnOrder(): string[] {
    return this.allCombatants
      .filter((unit) => unit.hp > 0)
      .map((unit) => ({
        uid: unit.uid,
        speed: effectiveSpd(unit) + Math.random() * 4,
      }))
      .sort((a, b) => b.speed - a.speed)
      .map((entry) => entry.uid);
  }

  private async tickTurnStart(combatant: Combatant): Promise<void> {
    combatant.guarding = false;
    const burn = combatant.statuses.find((status) => status.id === "burn");
    if (burn && burn.turns > 0) {
      const damage = Math.max(2, Math.round(combatant.maxHp * 0.055));
      combatant.hp = Math.max(0, combatant.hp - damage);
      this.log(
        `${combatant.name} 受到灼烧，失去 ${damage} 点生命。`,
        combatant.kind === "enemy" ? "good" : "bad"
      );
      this.lastHits = [{ uid: combatant.uid, amount: damage, kind: "damage" }];
      this.onUpdate();
      await sleep(420);
      this.lastHits = [];
      if (combatant.hp <= 0) {
        this.handleDeath(combatant);
        this.checkOutcome();
        this.onUpdate();
        return;
      }
    }
    for (const status of combatant.statuses) status.turns -= 1;
    combatant.statuses = combatant.statuses.filter((status) => status.turns > 0);
    this.onUpdate();
  }

  private async performAllyCommand(
    actor: BattleAlly,
    command: BattleCommand
  ): Promise<void> {
    if (command.type === "defend") {
      actor.guarding = true;
      this.log(`${actor.name} 举起了防御姿态。`, "good");
      this.effect = {
        kind: "star",
        sourceUid: actor.uid,
        targetUids: [actor.uid],
        label: "防御",
      };
      this.onUpdate();
      await sleep(480);
      this.clearEffect();
      return;
    }

    if (command.type === "flee") {
      const chance = this.boss ? 0 : 0.68;
      if (this.boss) {
        this.log("恶魔城的核心封锁了退路。", "bad");
        this.notice = "强敌封锁了退路。";
        this.phase = "animating";
        this.onUpdate();
        return;
      }
      if (Math.random() < chance) {
        this.log("你们趁空隙撤出了战斗。", "system");
        this.phase = "fled";
        this.result = { kind: "fled" };
        this.onUpdate();
        await sleep(520);
        return;
      }
      this.log("撤退失败。恶魔城的阴影缠住了脚步。", "bad");
      this.phase = "animating";
      this.effect = {
        kind: "dark",
        sourceUid: actor.uid,
        targetUids: [actor.uid],
        label: "撤退失败",
      };
      this.onUpdate();
      await sleep(520);
      this.clearEffect();
      return;
    }

    if (command.type === "attack") {
      const target = this.combatantByUid(command.target);
      if (!target || target.kind !== "enemy" || target.hp <= 0) {
        this.log(`${actor.name} 失去了攻击目标。`, "bad");
        return;
      }
      this.effect = {
        kind: "slash",
        sourceUid: actor.uid,
        targetUids: [target.uid],
        label: "攻击",
      };
      this.onUpdate();
      await sleep(260);
      const hit = this.calculateDamage(actor, target, 1, "physical");
      this.applyDamage(target, hit.amount);
      this.lastHits = [
        {
          uid: target.uid,
          amount: hit.amount,
          kind: hit.critical ? "crit" : "damage",
        },
      ];
      this.log(
        `${actor.name} 攻击 ${target.name}，造成 ${hit.amount} 点伤害${hit.critical ? "（会心）" : ""}。`,
        hit.critical ? "critical" : "normal"
      );
      this.onUpdate();
      await sleep(650);
      this.finishDamage(target);
      this.clearEffect();
      return;
    }

    if (command.type === "skill") {
      await this.performSkill(actor, command.skill, command.target);
      return;
    }

    if (command.type === "item") {
      await this.performItem(actor, command.item, command.target);
    }
  }

  private async performSkill(
    actor: BattleAlly,
    skillId: string,
    targetUid?: string
  ): Promise<void> {
    const skill = SKILLS[skillId];
    if (!skill) return;
    if (actor.mp < skill.mp) {
      this.log(`${actor.name} 的魔力不足。`, "bad");
      return;
    }
    actor.mp -= skill.mp;
    this.syncAlly(actor);
    const label = skill.name;
    this.effect = {
      kind: skill.animation ?? animationForElement(skill.element),
      sourceUid: actor.uid,
      targetUids: [],
      label,
    };
    this.log(`${actor.name} 使用「${skill.name}」。`, "system");

    if (skill.kind === "heal") {
      const targets =
        skill.target === "all-allies"
          ? this.allies.filter((ally) => ally.hp > 0)
          : skill.target === "self"
            ? [actor]
            : this.allies.filter((ally) => ally.uid === targetUid && ally.hp > 0);
      this.effect.targetUids = targets.map((target) => target.uid);
      this.onUpdate();
      await sleep(300);
      const healPower = Math.round(actor.mag * skill.power + actor.level * 2 + 24);
      this.lastHits = [];
      for (const target of targets) {
        const healed = Math.min(target.maxHp - target.hp, healPower);
        target.hp += healed;
        if (skill.cleanse) target.statuses = [];
        this.lastHits.push({ uid: target.uid, amount: healed, kind: "heal" });
        this.log(`${target.name} 恢复了 ${healed} 点生命。`, "good");
        if (target.kind === "ally") this.syncAlly(target);
      }
      this.onUpdate();
      await sleep(760);
      this.clearEffect();
      return;
    }

    if (skill.kind === "revive") {
      const target = this.allies.find((ally) => ally.uid === targetUid && ally.hp <= 0);
      this.effect.targetUids = target ? [target.uid] : [];
      this.onUpdate();
      await sleep(300);
      if (target) {
        target.hp = Math.max(1, Math.round(target.maxHp * (skill.healRatio ?? 0.4)));
        target.statuses = [];
        this.lastHits = [{ uid: target.uid, amount: target.hp, kind: "heal", text: "复苏" }];
        this.log(`${target.name} 在圣光中重新站起。`, "good");
        this.syncAlly(target);
      }
      this.onUpdate();
      await sleep(820);
      this.clearEffect();
      return;
    }

    if (skill.kind === "buff") {
      const targets =
        skill.target === "all-allies"
          ? this.allies.filter((ally) => ally.hp > 0)
          : skill.target === "self"
            ? [actor]
            : this.allies.filter((ally) => ally.uid === targetUid && ally.hp > 0);
      this.effect.targetUids = targets.map((target) => target.uid);
      this.onUpdate();
      await sleep(280);
      for (const target of targets) {
        if (skill.power > 0) {
          const healed = Math.round(target.maxHp * skill.power);
          target.hp = Math.min(target.maxHp, target.hp + healed);
          if (target.kind === "ally") this.syncAlly(target);
        }
        if (skill.status) {
          this.applyStatus(target, skill.status, skill.statusTurns ?? 3, 1);
        }
      }
      this.log(`${actor.name} 展开「${skill.name}」。`, "good");
      this.onUpdate();
      await sleep(760);
      this.clearEffect();
      return;
    }

    let targets: Combatant[];
    if (skill.target === "all-enemies") {
      targets = this.enemies.filter((enemy) => enemy.hp > 0);
    } else {
      const single = this.enemies.find(
        (enemy) => enemy.uid === targetUid && enemy.hp > 0
      );
      targets = single ? [single] : [];
    }
    this.effect.targetUids = targets.map((target) => target.uid);
    this.onUpdate();
    await sleep(300);

    const hits = skill.hits ?? 1;
    let totalDamage = 0;
    this.lastHits = [];
    for (const target of targets) {
      let damage = 0;
      let critical = false;
      for (let i = 0; i < hits; i++) {
        if (target.hp <= 0) break;
        const hit = this.calculateDamage(
          actor,
          target,
          skill.power,
          skill.element,
          skill.kind === "magic"
        );
        damage += hit.amount;
        critical = critical || hit.critical;
        this.applyDamage(target, hit.amount);
      }
      totalDamage += damage;
      this.lastHits.push({
        uid: target.uid,
        amount: damage,
        kind: critical ? "crit" : "damage",
      });
      if (skill.status && Math.random() < (skill.statusChance ?? 0.25)) {
        this.applyStatus(target, skill.status, skill.statusTurns ?? 2, 1);
      }
      this.log(
        `${target.name} 受到 ${damage} 点${ELEMENT_NAMES[skill.element]}伤害${critical ? "（会心）" : ""}。`,
        critical ? "critical" : "normal"
      );
    }
    if (skill.kind === "drain" && totalDamage > 0) {
      const healed = Math.min(
        actor.maxHp - actor.hp,
        Math.round(totalDamage * (skill.healRatio ?? 0.45))
      );
      actor.hp += healed;
      this.lastHits.push({ uid: actor.uid, amount: healed, kind: "heal" });
      this.log(`${actor.name} 汲取了 ${healed} 点生命。`, "good");
      this.syncAlly(actor);
    }
    this.onUpdate();
    await sleep(760);
    for (const target of targets) this.finishDamage(target);
    this.clearEffect();
  }

  private async performItem(
    actor: BattleAlly,
    itemId: string,
    targetUid?: string
  ): Promise<void> {
    const item = ITEMS[itemId];
    if (!item) return;
    if ((this.state.inventory[itemId] ?? 0) < 1) {
      this.log("背包中已没有该物品。", "bad");
      return;
    }
    if (itemId === "smoke-bomb") {
      if (this.boss) return;
      spendItem(this.state, itemId);
      this.effect = {
        kind: "dark",
        sourceUid: actor.uid,
        targetUids: this.allies.map((ally) => ally.uid),
        label: "退魔烟",
      };
      this.onUpdate();
      await sleep(360);
      this.log("退魔烟散开，你们趁乱撤离了战斗。", "system");
      this.phase = "fled";
      this.result = { kind: "fled" };
      this.onUpdate();
      await sleep(600);
      return;
    }
    if (!item.use) return;
    const target = this.allies.find((ally) => ally.uid === targetUid);
    if (!target) return;
    if (item.use.kind !== "revive" && target.hp <= 0) return;
    if (item.use.kind === "revive" && target.hp > 0) return;
    spendItem(this.state, itemId);
    this.effect = {
      kind: "holy",
      sourceUid: actor.uid,
      targetUids: [target.uid],
      label: item.name,
    };
    this.onUpdate();
    await sleep(300);
    if (item.use.kind === "heal") {
      const healed = Math.min(target.maxHp - target.hp, item.use.power);
      target.hp += healed;
      this.lastHits = [{ uid: target.uid, amount: healed, kind: "heal" }];
      this.log(`${target.name} 使用 ${item.name}，恢复了 ${healed} 点生命。`, "good");
    } else if (item.use.kind === "mana") {
      const restored = Math.min(target.maxMp - target.mp, item.use.power);
      target.mp += restored;
      this.lastHits = [{ uid: target.uid, amount: restored, kind: "heal", text: "MP" }];
      this.log(`${target.name} 使用 ${item.name}，恢复了 ${restored} 点魔力。`, "good");
    } else if (item.use.kind === "revive") {
      target.hp = Math.max(1, Math.round(target.maxHp * item.use.power));
      target.statuses = [];
      this.lastHits = [{ uid: target.uid, amount: target.hp, kind: "heal", text: "复苏" }];
      this.log(`${target.name} 在往生烛的火焰中醒来。`, "good");
    } else if (item.use.kind === "cure") {
      target.statuses = [];
      const healed = Math.min(target.maxHp - target.hp, item.use.power);
      target.hp += healed;
      this.lastHits = [{ uid: target.uid, amount: healed, kind: "heal" }];
      this.log(`${target.name} 的异常状态被净化。`, "good");
    }
    this.syncAlly(target);
    this.onUpdate();
    await sleep(660);
    this.clearEffect();
  }

  private async performEnemyTurn(enemy: BattleEnemy): Promise<void> {
    const def = ENEMIES[enemy.enemyId];
    if (!def) return;
    const livingAllies = this.allies.filter((ally) => ally.hp > 0);
    if (livingAllies.length === 0) return;
    const move = this.pickEnemyMove(enemy, def.moves);
    this.log(`${enemy.name} 使用「${move.name}」。`, "bad");
    this.effect = {
      kind: animationForElement(move.element),
      sourceUid: enemy.uid,
      targetUids: [],
      label: move.name,
    };
    this.onUpdate();
    await sleep(320);

    if (move.kind === "buff") {
      this.effect.targetUids = [enemy.uid];
      if (move.status) {
        this.applyStatus(enemy, move.status, move.statusTurns ?? 3, 1);
      }
      this.log(`${enemy.name} 的气息增强了。`, "bad");
      this.onUpdate();
      await sleep(760);
      this.clearEffect();
      return;
    }

    if (move.kind === "heal") {
      this.effect.targetUids = [enemy.uid];
      const healed = Math.round(enemy.maxHp * move.power);
      const actual = Math.min(enemy.maxHp - enemy.hp, healed);
      enemy.hp += actual;
      this.lastHits = [{ uid: enemy.uid, amount: actual, kind: "heal" }];
      this.log(`${enemy.name} 恢复了 ${actual} 点生命。`, "bad");
      this.onUpdate();
      await sleep(760);
      this.clearEffect();
      return;
    }

    const targets =
      move.kind === "aoe"
        ? livingAllies
        : [
            livingAllies
              .slice()
              .sort((a, b) => a.hp / a.maxHp - b.hp / b.maxHp)[
                Math.random() < 0.35 ? 0 : Math.floor(Math.random() * livingAllies.length)
              ],
          ].filter(Boolean);
    this.effect.targetUids = targets.map((target) => target.uid);
    this.onUpdate();
    await sleep(280);
    let totalDamage = 0;
    this.lastHits = [];
    for (const target of targets) {
      const hit = this.calculateDamage(
        enemy,
        target,
        move.power,
        move.element,
        move.kind === "magic" || move.kind === "drain"
      );
      this.applyDamage(target, hit.amount);
      totalDamage += hit.amount;
      this.lastHits.push({
        uid: target.uid,
        amount: hit.amount,
        kind: hit.critical ? "crit" : "damage",
      });
      this.log(
        `${target.name} 受到 ${hit.amount} 点${ELEMENT_NAMES[move.element]}伤害${hit.critical ? "（会心）" : ""}。`,
        hit.critical ? "critical" : "normal"
      );
      if (
        move.status &&
        target.hp > 0 &&
        Math.random() < (move.statusChance ?? 0.2)
      ) {
        this.applyStatus(target, move.status, move.statusTurns ?? 2, 1);
      }
      this.syncAlly(target);
    }
    if (move.kind === "drain" && totalDamage > 0) {
      const healed = Math.min(
        enemy.maxHp - enemy.hp,
        Math.round(totalDamage * 0.42)
      );
      enemy.hp += healed;
      this.lastHits.push({ uid: enemy.uid, amount: healed, kind: "heal" });
      this.log(`${enemy.name} 汲取了 ${healed} 点生命。`, "bad");
    }
    this.onUpdate();
    await sleep(760);
    for (const target of targets) this.finishDamage(target);
    this.clearEffect();
  }

  private pickEnemyMove(enemy: BattleEnemy, moves: EnemyMove[]): EnemyMove {
    const available = moves.filter((move) => {
      if (move.kind === "buff" && move.status) {
        return statusValue(enemy, move.status) < 1;
      }
      if (move.kind === "heal") {
        return enemy.hp / enemy.maxHp < 0.55;
      }
      return true;
    });
    const pool = available.length > 0 ? available : moves;
    const totalWeight = pool.reduce((sum, move) => sum + move.weight, 0);
    let roll = Math.random() * totalWeight;
    for (const move of pool) {
      roll -= move.weight;
      if (roll <= 0) return move;
    }
    return pool[pool.length - 1];
  }

  private calculateDamage(
    attacker: Combatant,
    defender: Combatant,
    power: number,
    _element: Element,
    magic = false
  ): { amount: number; critical: boolean } {
    const offensive = magic ? effectiveMag(attacker) : effectiveAtk(attacker);
    const defensive = effectiveDef(defender);
    const statPower = magic ? 1.02 : 1.08;
    let raw = offensive * power * statPower - defensive * (magic ? 0.32 : 0.58);
    raw = Math.max(3, raw);
    const variance = 0.92 + Math.random() * 0.16;
    const critical = Math.random() < 0.045 + attacker.luck * 0.0035;
    let amount = Math.round(raw * variance * (critical ? 1.62 : 1));
    if (defender.guarding) amount = Math.round(amount * 0.5);
    amount = Math.max(1, amount);
    return { amount, critical };
  }

  private applyDamage(target: Combatant, amount: number): void {
    target.hp = Math.max(0, target.hp - amount);
  }

  private finishDamage(target: Combatant): void {
    if (target.hp <= 0) this.handleDeath(target);
  }

  private handleDeath(target: Combatant): void {
    if (target.hp > 0) return;
    if (target.kind === "enemy") {
      this.log(`${target.name} 化为尘埃。`, "good");
    } else {
      this.log(`${target.name} 倒下了。`, "bad");
      this.syncAlly(target);
    }
    this.onUpdate();
  }

  private applyStatus(
    target: Combatant,
    id: StatusId,
    turns: number,
    chance: number
  ): void {
    if (target.hp <= 0 || Math.random() > chance) return;
    const existing = target.statuses.find((status) => status.id === id);
    if (existing) {
      existing.turns = Math.max(existing.turns, turns);
    } else {
      target.statuses.push({ id, turns });
    }
    this.log(`${target.name} 获得了「${STATUS_INFO[id].name}」。`, id === "burn" || id === "weaken" || id === "chill" ? "bad" : "good");
    if (target.kind === "ally") this.syncAlly(target);
  }

  private checkOutcome(): void {
    if (this.result) return;
    if (this.enemies.every((enemy) => enemy.hp <= 0)) {
      this.completeVictory();
      return;
    }
    if (this.allies.every((ally) => ally.hp <= 0)) {
      this.phase = "defeat";
      this.result = { kind: "defeat" };
      this.log("队伍的圣血源相继熄灭……", "bad");
      this.onUpdate();
    }
  }

  private completeVictory(): void {
    if (this.result) return;
    const xp = this.enemies.reduce((sum, enemy) => sum + enemy.xp, 0);
    const gold = this.enemies.reduce((sum, enemy) => sum + enemy.gold, 0);
    const items: Record<string, number> = {};
    for (const enemy of this.enemies) {
      if (Math.random() < 0.3) {
        items.potion = (items.potion ?? 0) + 1;
      }
      if (Math.random() < 0.13) {
        items.ether = (items.ether ?? 0) + 1;
      }
      if (enemy.boss) {
        items["hi-potion"] = (items["hi-potion"] ?? 0) + 1;
        items.ether = (items.ether ?? 0) + 1;
      }
    }
    this.state.gold += gold;
    for (const [id, quantity] of Object.entries(items)) {
      this.state.inventory[id] = (this.state.inventory[id] ?? 0) + quantity;
    }
    const levels = addExperience(this.state, xp);
    this.victoryReward = { xp, gold, items, equipment: [], levels };
    this.phase = "victory";
    this.result = { kind: "victory", reward: this.victoryReward };
    this.log("战斗胜利。", "good");
    this.log(`获得 ${xp} 经验与 ${gold} 金币。`, "system");
    for (const level of levels) {
      this.log(`${CHARACTERS[level.hero].name} 提升至 Lv.${level.level}。`, "good");
    }
    this.syncAllies();
    this.onUpdate();
  }

  private syncAlly(ally: BattleAlly): void {
    const hero = this.state.party[ally.characterId];
    if (!hero) return;
    hero.hp = clamp(ally.hp, 0, ally.maxHp);
    hero.mp = clamp(ally.mp, 0, ally.maxMp);
  }

  private syncAllies(): void {
    for (const ally of this.allies) this.syncAlly(ally);
  }

  private log(text: string, tone: BattleLogEntry["tone"] = "normal"): void {
    this.logs.push({
      id: (this.logId += 1),
      text,
      tone,
    });
    if (this.logs.length > 30) this.logs.splice(0, this.logs.length - 30);
  }

  private clearEffect(): void {
    this.effect = undefined;
    this.lastHits = [];
    this.onUpdate();
  }
}

export { STATUS_INFO };
