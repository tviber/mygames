export type CharacterId =
  | "kong"
  | "helen"
  | "barbara"
  | "simpe"
  | "william"
  | "asura";

export type AreaId =
  | "gate"
  | "catacomb"
  | "clocktower"
  | "gallery"
  | "library"
  | "throne";

export type ExitDirection = "north" | "south" | "east" | "west" | "up" | "down";
export type Element = "physical" | "ice" | "fire" | "holy" | "dark" | "arcane";
export type StatusId = "burn" | "chill" | "weaken" | "might" | "shield" | "haste";
export type BattlePhase =
  | "intro"
  | "choose"
  | "command"
  | "target"
  | "animating"
  | "victory"
  | "defeat"
  | "fled";

export interface StatBlock {
  hp: number;
  mp: number;
  atk: number;
  def: number;
  mag: number;
  spd: number;
  luck: number;
}

export interface SkillUnlock {
  level: number;
  skill: string;
}

export interface CharacterDef {
  id: CharacterId;
  name: string;
  english: string;
  title: string;
  role: "剑士" | "法师" | "祭司" | "守护者" | "圣骑士" | "半魔武士";
  bloodSource: string;
  color: string;
  artwork: string;
  portraitPosition?: string;
  tagline: string;
  description: string;
  base: StatBlock;
  growth: Omit<StatBlock, "luck"> & { luck: number };
  unlocks: SkillUnlock[];
  startLevel: number;
  startingEquipment: {
    weapon: string;
    armor: string;
    relic?: string;
  };
}

export interface SkillDef {
  id: string;
  name: string;
  shortName?: string;
  description: string;
  mp: number;
  kind: "physical" | "magic" | "heal" | "buff" | "revive" | "drain";
  target: "enemy" | "all-enemies" | "ally" | "all-allies" | "self";
  element: Element;
  power: number;
  hits?: number;
  status?: StatusId;
  statusChance?: number;
  statusTurns?: number;
  healRatio?: number;
  cleanse?: boolean;
  animation?: "slash" | "thrust" | "ice" | "fire" | "holy" | "dark" | "axe" | "star";
}

export interface ItemDef {
  id: string;
  name: string;
  description: string;
  category: "consumable" | "key" | "treasure";
  price: number;
  use?: {
    kind: "heal" | "mana" | "revive" | "cure";
    power: number;
    target: "ally" | "all-allies";
  };
  battleOnly?: boolean;
}

export interface EquipmentDef {
  id: string;
  name: string;
  description: string;
  slot: "weapon" | "armor" | "relic";
  price: number;
  allowed?: CharacterId[];
  bonus: Record<string, number>;
}

export interface EnemyMove {
  name: string;
  kind: "physical" | "magic" | "aoe" | "drain" | "buff" | "heal";
  power: number;
  weight: number;
  element: Element;
  status?: StatusId;
  statusChance?: number;
  statusTurns?: number;
}

export interface EnemyDef {
  id: string;
  name: string;
  english: string;
  title: string;
  artwork: string;
  level: number;
  hp: number;
  atk: number;
  def: number;
  mag: number;
  spd: number;
  luck: number;
  xp: number;
  gold: number;
  boss?: boolean;
  description: string;
  moves: EnemyMove[];
}

export interface EncounterDef {
  id: string;
  name: string;
  subtitle: string;
  enemies: string[];
  boss?: boolean;
  bg: string;
}

export interface StoryEffect {
  type: "recruit" | "flag" | "item" | "equipment" | "gold" | "restore" | "chapter";
  id?: string;
  amount?: number;
  level?: number;
}

export interface DialogueLine {
  speaker?: string;
  portrait?: CharacterId | string;
  text: string;
  narration?: boolean;
  tone?: "soft" | "danger" | "holy";
}

export interface CutsceneDef {
  id: string;
  title: string;
  subtitle?: string;
  background?: string;
  lines: DialogueLine[];
  effects?: StoryEffect[];
  flag?: string;
}

export interface Loot {
  items?: Record<string, number>;
  equipment?: string[];
  gold?: number;
}

export interface RoomRequirement {
  flags?: string[];
  anyFlags?: string[];
  items?: string[];
  level?: number;
}

export interface RoomExit {
  room: string;
  label: string;
  direction: ExitDirection;
  requires?: RoomRequirement;
  lockedMessage?: string;
}

export interface SearchSpot {
  id: string;
  label: string;
  description: string;
  loot?: Loot;
  effect?: StoryEffect;
}

export interface FightEvent {
  id: string;
  flag: string;
  encounter: string;
  pre?: string;
  post?: string;
  reward?: Loot;
}

export interface RoomDef {
  id: string;
  area: AreaId;
  name: string;
  subtitle: string;
  bg: string;
  description: string;
  danger: number;
  safe?: boolean;
  shop?: boolean;
  prayer?: boolean;
  exits: RoomExit[];
  search?: SearchSpot;
  event?: FightEvent;
  onEnter?: string;
  onEnterFlag?: string;
  encounters: string[];
  map: { x: number; y: number; floor: number };
}

export interface AreaDef {
  id: AreaId;
  name: string;
  english: string;
  numeral: string;
  description: string;
  accent: string;
}

export interface HeroState {
  level: number;
  xp: number;
  hp: number;
  mp: number;
  equipment: {
    weapon?: string;
    armor?: string;
    relic?: string;
  };
}

export interface GameSettings {
  music: boolean;
  sfx: boolean;
  autoBattle: boolean;
}

export interface GameState {
  version: number;
  currentRoom: string;
  lastSanctuary: string;
  chapter: number;
  gold: number;
  party: Partial<Record<CharacterId, HeroState>>;
  activeParty: CharacterId[];
  inventory: Record<string, number>;
  equipmentBag: Record<string, number>;
  flags: Record<string, boolean>;
  visited: Record<string, boolean>;
  explored: Record<string, boolean>;
  eventSeen: Record<string, boolean>;
  encounterMeter: number;
  playSeconds: number;
  createdAt: number;
  updatedAt: number;
  settings: GameSettings;
}

export interface StatusState {
  id: StatusId;
  turns: number;
}

export interface BattleAlly {
  kind: "ally";
  uid: string;
  characterId: CharacterId;
  name: string;
  level: number;
  hp: number;
  maxHp: number;
  mp: number;
  maxMp: number;
  atk: number;
  def: number;
  mag: number;
  spd: number;
  luck: number;
  statuses: StatusState[];
  guarding: boolean;
}

export interface BattleEnemy {
  kind: "enemy";
  uid: string;
  enemyId: string;
  name: string;
  title: string;
  artwork: string;
  hp: number;
  maxHp: number;
  atk: number;
  def: number;
  mag: number;
  spd: number;
  luck: number;
  xp: number;
  gold: number;
  statuses: StatusState[];
  guarding: boolean;
  boss: boolean;
}

export type Combatant = BattleAlly | BattleEnemy;

export type BattleCommand =
  | { type: "attack"; target: string }
  | { type: "skill"; skill: string; target?: string }
  | { type: "item"; item: string; target?: string }
  | { type: "defend" }
  | { type: "flee" }
  | { type: "auto" };

export interface BattleLogEntry {
  id: number;
  text: string;
  tone?: "normal" | "good" | "bad" | "critical" | "system";
}

export interface BattleReward {
  xp: number;
  gold: number;
  items: Record<string, number>;
  equipment: string[];
  levels: { hero: CharacterId; level: number }[];
}
