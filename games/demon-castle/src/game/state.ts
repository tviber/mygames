import {
  CHARACTERS,
  EQUIPMENT,
  ITEMS,
  ROOMS,
  heroStats,
  xpForNextLevel,
} from "./data";
import type {
  CharacterId,
  GameState,
  HeroState,
  Loot,
  RoomRequirement,
  StatBlock,
  StoryEffect,
} from "./types";

export const SAVE_KEY = ["demon", "castle", "blood", "summon", "save", "v1"].join(
  "."
);
export const SAVE_VERSION = 1;
export const MAX_LEVEL = 20;

export function newHeroState(id: CharacterId, level?: number): HeroState {
  const def = CHARACTERS[id];
  const hero: HeroState = {
    level: level ?? def.startLevel,
    xp: 0,
    hp: 1,
    mp: 1,
    equipment: { ...def.startingEquipment },
  };
  const stats = effectiveHeroStatsFor(id, hero);
  hero.hp = stats.hp;
  hero.mp = stats.mp;
  return hero;
}

export function createNewGame(): GameState {
  const now = Date.now();
  const state: GameState = {
    version: SAVE_VERSION,
    currentRoom: "gate-approach",
    lastSanctuary: "gate-approach",
    chapter: 1,
    gold: 80,
    party: {
      kong: newHeroState("kong"),
      helen: newHeroState("helen"),
    },
    activeParty: ["kong", "helen"],
    inventory: {
      potion: 3,
      ether: 2,
      "holy-water": 1,
      "smoke-bomb": 1,
    },
    equipmentBag: {},
    flags: {},
    visited: { "gate-approach": true },
    explored: {},
    eventSeen: {},
    encounterMeter: 0,
    playSeconds: 0,
    createdAt: now,
    updatedAt: now,
    settings: {
      music: true,
      sfx: true,
      autoBattle: false,
    },
  };
  return state;
}

export function loadGame(): GameState | null {
  try {
    const raw = localStorage.getItem(SAVE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as GameState;
    if (parsed.version !== SAVE_VERSION || !parsed.party?.kong || !parsed.party?.helen) {
      return null;
    }
    if (!ROOMS[parsed.currentRoom]) parsed.currentRoom = "gate-approach";
    if (!ROOMS[parsed.lastSanctuary]) parsed.lastSanctuary = "gate-approach";
    parsed.settings = {
      music: parsed.settings?.music ?? true,
      sfx: parsed.settings?.sfx ?? true,
      autoBattle: parsed.settings?.autoBattle ?? false,
    };
    parsed.activeParty = (parsed.activeParty ?? ["kong", "helen"])
      .filter((id) => parsed.party[id])
      .slice(0, 3);
    if (parsed.activeParty.length === 0) parsed.activeParty = ["kong"];
    return parsed;
  } catch {
    return null;
  }
}

export function saveGame(state: GameState): boolean {
  try {
    state.updatedAt = Date.now();
    localStorage.setItem(SAVE_KEY, JSON.stringify(state));
    return true;
  } catch {
    return false;
  }
}

export function hasSaveGame(): boolean {
  return loadGame() !== null;
}

export function clearSaveGame(): void {
  try {
    localStorage.removeItem(SAVE_KEY);
  } catch {
    // Local storage may be unavailable in restricted browser modes.
  }
}

export function equippedPieces(hero: HeroState) {
  return [hero.equipment.weapon, hero.equipment.armor, hero.equipment.relic]
    .filter((id): id is string => Boolean(id))
    .map((id) => EQUIPMENT[id])
    .filter(Boolean);
}

export function effectiveHeroStatsFor(id: CharacterId, hero: HeroState): StatBlock {
  return heroStats(CHARACTERS[id], hero.level, equippedPieces(hero));
}

export function effectiveHeroStats(state: GameState, id: CharacterId): StatBlock {
  const hero = state.party[id];
  if (!hero) return heroStats(CHARACTERS[id], 1);
  return effectiveHeroStatsFor(id, hero);
}

export function activeHeroes(state: GameState): CharacterId[] {
  return state.activeParty.filter((id) => Boolean(state.party[id]));
}

export function partyHeroes(state: GameState): CharacterId[] {
  return (Object.keys(CHARACTERS) as CharacterId[]).filter((id) => Boolean(state.party[id]));
}

export function recruitHero(
  state: GameState,
  id: CharacterId,
  forcedLevel?: number
): HeroState {
  if (state.party[id]) {
    return state.party[id]!;
  }
  const recruited = partyHeroes(state);
  const averageLevel =
    recruited.length > 0
      ? recruited.reduce((sum, member) => sum + (state.party[member]?.level ?? 1), 0) /
        recruited.length
      : CHARACTERS[id].startLevel;
  const level = Math.min(
    MAX_LEVEL,
    Math.max(1, forcedLevel ?? CHARACTERS[id].startLevel, Math.round(averageLevel))
  );
  const hero = newHeroState(id, level);
  state.party[id] = hero;
  if (state.activeParty.length < 3) {
    state.activeParty.push(id);
  }
  return hero;
}

export function addExperience(state: GameState, amount: number): {
  hero: CharacterId;
  level: number;
}[] {
  const levelUps: { hero: CharacterId; level: number }[] = [];
  for (const id of partyHeroes(state)) {
    const hero = state.party[id];
    if (!hero) continue;
    hero.xp += amount;
    let guard = 0;
    while (hero.level < MAX_LEVEL && hero.xp >= xpForNextLevel(hero.level) && guard < 50) {
      hero.xp -= xpForNextLevel(hero.level);
      hero.level += 1;
      const stats = effectiveHeroStatsFor(id, hero);
      hero.hp = stats.hp;
      hero.mp = stats.mp;
      levelUps.push({ hero: id, level: hero.level });
      guard += 1;
    }
    if (hero.level >= MAX_LEVEL) hero.xp = 0;
  }
  return levelUps;
}

export function restParty(state: GameState): void {
  for (const id of partyHeroes(state)) {
    const hero = state.party[id];
    if (!hero) continue;
    const stats = effectiveHeroStatsFor(id, hero);
    hero.hp = stats.hp;
    hero.mp = stats.mp;
  }
}

export function applyLoot(state: GameState, loot?: Loot): string[] {
  if (!loot) return [];
  const messages: string[] = [];
  if (loot.gold) {
    state.gold += loot.gold;
    messages.push(`金币 +${loot.gold}`);
  }
  if (loot.items) {
    for (const [id, quantity] of Object.entries(loot.items)) {
      if (!ITEMS[id] || quantity <= 0) continue;
      state.inventory[id] = (state.inventory[id] ?? 0) + quantity;
      messages.push(`${ITEMS[id].name} ×${quantity}`);
    }
  }
  if (loot.equipment) {
    for (const id of loot.equipment) {
      if (!EQUIPMENT[id]) continue;
      state.equipmentBag[id] = (state.equipmentBag[id] ?? 0) + 1;
      messages.push(`装备：${EQUIPMENT[id].name}`);
    }
  }
  return messages;
}

export function applyStoryEffects(state: GameState, effects?: StoryEffect[]): string[] {
  if (!effects) return [];
  const messages: string[] = [];
  for (const effect of effects) {
    if (effect.type === "flag" && effect.id) {
      state.flags[effect.id] = true;
    } else if (effect.type === "recruit" && effect.id) {
      const id = effect.id as CharacterId;
      if (CHARACTERS[id] && !state.party[id]) {
        recruitHero(state, id, effect.level);
        messages.push(`${CHARACTERS[id].name} 加入了队伍`);
        state.flags[`joined-${id}`] = true;
      }
    } else if (effect.type === "item" && effect.id) {
      state.inventory[effect.id] = (state.inventory[effect.id] ?? 0) + (effect.amount ?? 1);
      messages.push(`${ITEMS[effect.id]?.name ?? effect.id} ×${effect.amount ?? 1}`);
    } else if (effect.type === "equipment" && effect.id) {
      state.equipmentBag[effect.id] = (state.equipmentBag[effect.id] ?? 0) + 1;
      messages.push(`获得装备：${EQUIPMENT[effect.id]?.name ?? effect.id}`);
    } else if (effect.type === "gold") {
      state.gold += effect.amount ?? 0;
      messages.push(`金币 +${effect.amount ?? 0}`);
    } else if (effect.type === "restore") {
      restParty(state);
      messages.push("全队生命与魔力已恢复");
    } else if (effect.type === "chapter") {
      state.chapter = Math.max(state.chapter, effect.amount ?? state.chapter);
    }
  }
  return messages;
}

export function meetsRequirement(
  state: GameState,
  requirement?: RoomRequirement
): { ok: boolean; message: string } {
  if (!requirement) return { ok: true, message: "" };
  if (requirement.flags) {
    const missing = requirement.flags.filter((flag) => !state.flags[flag]);
    if (missing.length > 0) return { ok: false, message: "封印尚未解除。" };
  }
  if (requirement.anyFlags && !requirement.anyFlags.some((flag) => state.flags[flag])) {
    return { ok: false, message: "尚未获得所需的圣印。" };
  }
  if (requirement.items) {
    const missing = requirement.items.filter((id) => (state.inventory[id] ?? 0) < 1);
    if (missing.length > 0) return { ok: false, message: "缺少必要的钥匙或信物。" };
  }
  if (requirement.level) {
    const maxLevel = Math.max(
      ...partyHeroes(state).map((id) => state.party[id]?.level ?? 1)
    );
    if (maxLevel < requirement.level) {
      return { ok: false, message: `需要至少 Lv.${requirement.level}。` };
    }
  }
  return { ok: true, message: "" };
}

export function enterRoom(state: GameState, roomId: string): void {
  state.currentRoom = roomId;
  state.visited[roomId] = true;
  const room = ROOMS[roomId];
  if (room?.prayer) {
    state.lastSanctuary = roomId;
  }
  if (room?.safe) state.encounterMeter = 0;
}

export function itemCount(state: GameState, id: string): number {
  return state.inventory[id] ?? 0;
}

export function spendItem(state: GameState, id: string): boolean {
  const count = state.inventory[id] ?? 0;
  if (count < 1) return false;
  if (count === 1) delete state.inventory[id];
  else state.inventory[id] = count - 1;
  return true;
}

export function equipItem(
  state: GameState,
  heroId: CharacterId,
  equipmentId: string
): { ok: boolean; message: string } {
  const hero = state.party[heroId];
  const piece = EQUIPMENT[equipmentId];
  if (!hero || !piece) return { ok: false, message: "无法装备此物品。" };
  if (piece.allowed && !piece.allowed.includes(heroId)) {
    return { ok: false, message: "这件装备不适合该角色。" };
  }
  if ((state.equipmentBag[equipmentId] ?? 0) < 1) {
    return { ok: false, message: "背包中没有这件装备。" };
  }
  const previous = hero.equipment[piece.slot];
  if (previous) {
    state.equipmentBag[previous] = (state.equipmentBag[previous] ?? 0) + 1;
  }
  if ((state.equipmentBag[equipmentId] ?? 1) <= 1) delete state.equipmentBag[equipmentId];
  else state.equipmentBag[equipmentId] = (state.equipmentBag[equipmentId] ?? 1) - 1;
  hero.equipment[piece.slot] = equipmentId;
  const stats = effectiveHeroStatsFor(heroId, hero);
  hero.hp = Math.min(hero.hp, stats.hp);
  hero.mp = Math.min(hero.mp, stats.mp);
  return { ok: true, message: `已装备 ${piece.name}` };
}

export function unequipSlot(
  state: GameState,
  heroId: CharacterId,
  slot: "weapon" | "armor" | "relic"
): { ok: boolean; message: string } {
  const hero = state.party[heroId];
  if (!hero) return { ok: false, message: "角色不存在。" };
  const id = hero.equipment[slot];
  if (!id) return { ok: false, message: "该栏位没有装备。" };
  state.equipmentBag[id] = (state.equipmentBag[id] ?? 0) + 1;
  delete hero.equipment[slot];
  const stats = effectiveHeroStatsFor(heroId, hero);
  hero.hp = Math.min(hero.hp, stats.hp);
  hero.mp = Math.min(hero.mp, stats.mp);
  return { ok: true, message: `已卸下 ${EQUIPMENT[id]?.name ?? "装备"}` };
}

export function usableItems(state: GameState, mode: "battle" | "field" = "field") {
  return Object.entries(state.inventory)
    .filter(([id, count]) => count > 0 && ITEMS[id]?.use)
    .filter(([id]) => mode === "battle" || !ITEMS[id].battleOnly)
    .map(([id, count]) => ({ item: ITEMS[id], count }));
}

export function equipmentForSlot(
  state: GameState,
  heroId: CharacterId,
  slot: "weapon" | "armor" | "relic"
) {
  return Object.entries(state.equipmentBag)
    .filter(([id, count]) => {
      const piece = EQUIPMENT[id];
      return (
        count > 0 &&
        piece &&
        piece.slot === slot &&
        (!piece.allowed || piece.allowed.includes(heroId))
      );
    })
    .map(([id, count]) => ({ equipment: EQUIPMENT[id], count }));
}

export function formatPlayTime(seconds: number): string {
  const hours = Math.floor(seconds / 3600);
  const minutes = Math.floor((seconds % 3600) / 60);
  return `${hours.toString().padStart(2, "0")}:${minutes.toString().padStart(2, "0")}`;
}

export function currentObjective(state: GameState): string {
  if (state.flags.draculaDefeated) return "血月已经落尽。";
  if (state.flags.throneSealSeen) return "踏入永夜王座，终结德古拉。";
  if (state.flags.asuraJoined) return "带着三道圣印前往书库尽头。";
  if (state.flags.williamFreed) return "前往忆之书库，寻找阿修罗。";
  if (state.flags.sigilFire) return "追入镜影画廊，寻找威廉的下落。";
  if (state.flags.sigilIce) return "登上灰烬钟楼，救出辛普。";
  if (state.flags.boneSentinelDefeated) return "深入沉水墓穴，寻找芭芭拉。";
  return "穿过外庭，进入恶魔城前厅。";
}
