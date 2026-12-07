import { shallowRef } from "vue";
import type { BattleEngine } from "@/game/battle";
import type {
  BattleReward,
  CharacterId,
  GameSettings,
  GameState,
} from "@/game/types";

export type Screen = "title" | "explore" | "battle" | "ending";
export type MenuTab = "party" | "items" | "quests" | "system";
export type EquipSlot = "weapon" | "armor" | "relic";

export type OverlayView =
  | { kind: "none" }
  | { kind: "confirm"; purpose: "overwrite" | "return-title" }
  | { kind: "intro"; slideIndex: number }
  | { kind: "dialogue"; sceneId: string; lineIndex: number }
  | { kind: "menu" }
  | { kind: "shop" }
  | { kind: "prayer" }
  | { kind: "help"; returnTo: "none" | "menu" }
  | { kind: "objective" }
  | { kind: "loot"; title: string; messages: string[] }
  | { kind: "reward"; reward?: BattleReward }
  | { kind: "defeat" };

export interface UiSnapshot {
  version: number;
  screen: Screen;
  state: GameState | null;
  battle: BattleEngine | null;
  overlay: OverlayView;
  saveAvailable: boolean;
  busy: boolean;
  titleSettings: GameSettings;
  menuTab: MenuTab;
  menuHero?: CharacterId;
  menuEquipSlot?: EquipSlot;
  menuItemTarget?: CharacterId;
  shopTab: "items" | "equipment";
}

function initialSnapshot(): UiSnapshot {
  return {
    version: 0,
    screen: "title",
    state: null,
    battle: null,
    overlay: { kind: "none" },
    saveAvailable: false,
    busy: false,
    titleSettings: {
      music: true,
      sfx: true,
      autoBattle: false,
    },
    menuTab: "party",
    shopTab: "items",
  };
}

export const uiStore = shallowRef<UiSnapshot>(initialSnapshot());

export function publishUi(snapshot: Omit<UiSnapshot, "version">) {
  uiStore.value = {
    ...snapshot,
    state: snapshot.state ? structuredClone(snapshot.state) : null,
    version: uiStore.value.version + 1,
  };
}
