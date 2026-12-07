import { CHARACTERS } from "@/game/data";
import type { CharacterId } from "@/game/types";

const ENEMY_PORTRAITS: Record<string, string> = {
  "enemy-bone-knight": "/assets/cutouts/enemy-bone-knight.webp",
  "enemy-gargoyle": "/assets/cutouts/enemy-gargoyle.webp",
  "enemy-wraith": "/assets/cutouts/enemy-wraith.webp",
  "enemy-mirror-knight": "/assets/cutouts/enemy-mirror-knight.webp",
  "enemy-ember-gargoyle": "/assets/cutouts/enemy-ember-gargoyle.webp",
  "enemy-abyss-wraith": "/assets/cutouts/enemy-abyss-wraith.webp",
  "boss-bone-sentinel": "/assets/cutouts/boss-bone-sentinel.webp",
  "boss-ice-apostle": "/assets/cutouts/boss-ice-apostle.webp",
  "boss-fire-apostle": "/assets/cutouts/boss-fire-apostle.webp",
  "boss-william": "/assets/cutouts/boss-william.webp",
  "boss-dracula": "/assets/cutouts/boss-dracula.webp",
};

export function portraitPath(id?: string): string | undefined {
  if (!id) return undefined;
  if (id in CHARACTERS) return CHARACTERS[id as CharacterId].artwork;
  return ENEMY_PORTRAITS[id];
}
