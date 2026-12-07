import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const root = path.resolve(import.meta.dirname, "..");
const outDir = path.join(root, "godot", "data");

const characters = require(path.join(root, "analysis", "characters.cjs"));
const enemies = require(path.join(root, "analysis", "enemies.cjs"));
const rooms = require(path.join(root, "analysis", "rooms.cjs"));
const story = require(path.join(root, "analysis", "story.cjs"));

const data = {
  source: {
    game: "恶魔城RPG-血之召唤加强版",
    note: "Data extracted from the original Java ME decompilation for the non-commercial Godot remake."
  },
  areas: rooms.AREAS,
  rooms: rooms.ROOMS,
  prayerRooms: rooms.PRAYER_ROOMS,
  shopStock: rooms.SHOP_STOCK,
  characters: characters.CHARACTERS,
  characterOrder: ["kong", "helen", "william", "simpe", "barbara", "asura"],
  equipment: characters.EQUIPMENT,
  items: characters.ITEMS,
  skills: characters.SKILLS,
  enemies: enemies.ENEMIES,
  encounters: enemies.ENCOUNTERS,
  story: {
    introSlides: story.INTRO_SLIDES,
    cutscenes: story.CUTSCENES,
    endingLines: story.ENDING_LINES
  }
};

fs.mkdirSync(outDir, { recursive: true });
fs.writeFileSync(
  path.join(outDir, "game_data.json"),
  JSON.stringify(data, null, 2),
  "utf8"
);

console.log(
  `wrote ${path.relative(root, path.join(outDir, "game_data.json"))} ` +
    `(${Object.keys(rooms.ROOMS).length} rooms, ${Object.keys(enemies.ENEMIES).length} enemies)`
);
