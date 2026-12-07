import fs from "node:fs/promises";
import path from "node:path";

const ROOT = path.resolve(new URL("../..", import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, "$1"));
const REFERENCE_DIR = path.join(ROOT, "analysis", "godot-art-work", "references");
const RAW_DIR = path.join(ROOT, "analysis", "godot-art-work", "raw", "reference-edit");
const MANIFEST_PATH = path.join(REFERENCE_DIR, "manifest.json");
const ENDPOINT = "http://127.0.0.1:3425/v1/images/edits";
const MODEL = "gptfree-pool/gpt-image-2.6-flare";

const commonEnemyPrompt =
  "Faithful high-resolution modern remake of the exact creature shown in the supplied low-resolution 2006 mobile JRPG sprite. " +
  "Preserve its identity, silhouette, limb count, face, horns, wings, armor layout, weapons, stance, facing direction, important color families and its charmingly strange original proportions. " +
  "Do not replace it with an unrelated generic monster. Render one isolated full-body Japanese anime cel-shaded JRPG enemy illustration with bright saturated colors, crisp dark ink outlines, clean readable shapes, fine armor and cloth detail, and a dramatic but friendly classic JRPG mood. " +
  "Center the whole creature with generous margin and feet near the bottom. No scenery, floor, cast shadow, frame, text, logo, UI or watermark. " +
  "Use a perfectly flat uniform solid magenta #ff00ff background around the creature, with no gradient or texture and no magenta spill on the character.";

const commonTilePrompt =
  "Faithful high-resolution remake of the supplied classic 8 by 8 JRPG dungeon tileset collage. " +
  "The reference is exactly 8 columns and 8 rows; every 128 by 128 pixel cell is one tile and must stay in exactly the same slot. " +
  "Redraw the entire atlas as a polished hand-painted 2D Japanese anime-fantasy RPG tileset. " +
  "Preserve the exact grid layout and the purpose of every occupied tile: floors remain floors, walls remain walls, stairs keep their direction, doors and gates keep their opening, columns, statues, carpets, water, windows and props keep their orientation and approximate silhouette. " +
  "Do not rearrange, duplicate, add or remove cells. Increase resolution and material detail only. " +
  "Every occupied tile must still read clearly at game scale and tile edge-to-edge with matching neighboring pieces. " +
  "Do not draw grid lines, seams, borders, labels, numbers, text, characters, creatures, UI or a frame. " +
  "Use bright saturated classic JRPG colors, clean dark outlines and luminous finish, never murky grimdark. " +
  "For any empty cell that is flat magenta in the reference, keep that cell perfectly flat uniform magenta #ff00ff. " +
  "Output one single square 8 by 8 atlas with no border.";

const enemyDescriptions = {
  "bone-knight":
    "The creature is the original extremely emaciated skeletal soldier: small bare skull under a narrow conical blue helmet, exposed ribcage and spine, stick-thin bone limbs, blue segmented shoulder and hip armor, ragged blue sash, and a long dark polearm with a pale curved blade. Keep the lanky skeleton silhouette; do not bulk it into a plated knight.",
  gargoyle:
    "The creature is the original broad green armored beast-sentinel: squat reptilian stance, two large crimson horns sweeping back from the head and shoulders, pale green luminous chest core, layered moss-green armor plates, oversized clawed forearms, heavy feet, jagged back plates and crackling cyan lightning. It has no bat wings, no beak and no human knight anatomy.",
  wraith:
    "The creature is the original headless crimson mourner: tall blood-red hood and mantle over a pale blue skeletal torso with exposed ribs and a neck stump, long dark ragged burial robe, and one outstretched spectral arm holding its own small pale-blue severed head. The main body must stay clearly headless.",
  "mirror-knight":
    "The creature is the original crouched masked flame assassin: narrow black horned mask with red eye slits, magenta face and chest, dark purple-green segmented bodysuit, oversized clawed gauntlets, and exactly one long straight sword wreathed in orange-red fire. Do not give it paired blades, a cape or mirror armor.",
  "ember-gargoyle":
    "The creature is the original towering living-flame giant with a tiny head, broad burning shoulders, clawed arms and a molten lower body. Add stone-crack details lit by embers.",
  "abyss-wraith":
    "The creature is the original hooded abyss sorcerer: tall floating figure in a black and violet layered robe with lavender trim, deep hood with two tiny glowing red eyes, skeletal hands, tattered hem, and a crooked dark staff topped with a star-shaped blue crystal. It has no wings and no icy body.",
  "boss-bone-sentinel":
    "The creature is the original ancient skeletal reaper boss, hunched inside a long tattered olive grave robe and swinging an enormous curved scythe.",
  "boss-ice-apostle":
    "The creature is the original slender crystalline ice spirit: masked feminine face, six tall translucent blue crystal wing-petals, luminous cyan core, segmented icy body, ribbon-like dangling legs in a ring and a small floating snowflake rune. Do not turn it into a robed priestess with a scepter.",
  "boss-fire-apostle":
    "The creature is the original horned living-flame demon with a tall scarlet core, flame-crown horns, heavy shoulders, clawed arms and a bonfire lower body. Make it a ceremonial fire apostle.",
  "boss-william":
    "The creature is the original pale-blue-haired fallen knight: long silver-blue hair falling around a pale face, dark blue-violet layered plate armor, long tattered royal-blue cape, and a single glowing pale-blue sword. No helmet, no shield and no mask.",
  "boss-dracula":
    "The creature is the original immense bat-winged devil king with a tall horn crown, many angular black-red wings, crimson armored torso, long clawed limbs and a sweeping cape. Preserve the towering silhouette.",
};

const args = new Map(
  process.argv.slice(2).map((argument) => {
    const [name, value = "true"] = argument.replace(/^--/, "").split("=");
    return [name, value];
  })
);

const group = args.get("group") || "all";
const only = args.get("only") || "";
const force = args.get("force") === "true";
const concurrency = Math.max(1, Math.min(3, Number(args.get("concurrency") || 2)));

const manifest = JSON.parse(await fs.readFile(MANIFEST_PATH, "utf8"));
await fs.mkdir(RAW_DIR, { recursive: true });

const jobs = [];
if (group === "all" || group === "enemies") {
  for (const [id, entry] of Object.entries(manifest.enemies)) {
    if (only && only !== id) continue;
    jobs.push({
      id,
      kind: "enemy",
      reference: path.join(ROOT, entry.reference),
      output: path.join(RAW_DIR, `${id}.png`),
      prompt: `${commonEnemyPrompt} ${enemyDescriptions[id] || entry.design}`,
    });
  }
}
if (group === "all" || group === "tiles") {
  for (const [id, entry] of Object.entries(manifest.tiles)) {
    if (only && only !== id) continue;
    jobs.push({
      id,
      kind: "tiles",
      reference: path.join(ROOT, entry.reference),
      output: path.join(RAW_DIR, `${id}.png`),
      prompt: `${commonTilePrompt} This atlas represents ${entry.description}.`,
    });
  }
}

if (jobs.length === 0) {
  console.error("No matching reference-art jobs.");
  process.exit(1);
}

const results = [];

async function hasUsableFile(target) {
  try {
    return (await fs.stat(target)).size > 4096;
  } catch {
    return false;
  }
}

async function generate(job) {
  if (!force && (await hasUsableFile(job.output))) {
    console.log(`skip ${job.id}`);
    return true;
  }

  for (let attempt = 1; attempt <= 4; attempt++) {
    try {
      console.log(`start ${job.id} (${job.kind}) attempt ${attempt}`);
      const referenceBytes = await fs.readFile(job.reference);
      const form = new FormData();
      form.append("model", MODEL);
      form.append("prompt", job.prompt);
      form.append(
        "image",
        new Blob([referenceBytes], { type: "image/png" }),
        `${job.id}-reference.png`
      );
      form.append("size", "1024x1024");
      form.append("quality", "high");
      form.append("n", "1");
      form.append("output_format", "png");

      const started = Date.now();
      const response = await fetch(ENDPOINT, {
        method: "POST",
        headers: {
          Authorization: "Bearer magpie",
          "x-openai-actor-authorization": "magpie",
        },
        body: form,
        signal: AbortSignal.timeout(900000),
      });
      const body = await response.text();
      if (!response.ok) {
        throw new Error(`HTTP ${response.status}: ${body.slice(0, 900)}`);
      }
      const payload = JSON.parse(body);
      const item = payload?.data?.[0];
      if (!item) {
        throw new Error("Response contained no image.");
      }

      let bytes;
      if (item.b64_json) {
        bytes = Buffer.from(item.b64_json, "base64");
      } else if (item.url) {
        const imageResponse = await fetch(item.url);
        if (!imageResponse.ok) {
          throw new Error(`Image download failed: HTTP ${imageResponse.status}`);
        }
        bytes = Buffer.from(await imageResponse.arrayBuffer());
      } else {
        throw new Error("Image response had neither b64_json nor url.");
      }
      if (bytes.length < 4096) {
        throw new Error(`Suspiciously small image payload: ${bytes.length} bytes`);
      }
      await fs.writeFile(job.output, bytes);
      console.log(
        `done ${job.id} ${(bytes.length / 1024 / 1024).toFixed(2)}MB ` +
          `${((Date.now() - started) / 1000).toFixed(1)}s`
      );
      return true;
    } catch (error) {
      console.error(`fail ${job.id} attempt ${attempt}: ${error.message}`);
      if (attempt === 4) {
        console.error(`FAILED ${job.id}`);
        return false;
      }
      await new Promise((resolve) => setTimeout(resolve, 3500 * attempt));
    }
  }
  return false;
}

let cursor = 0;
async function worker() {
  while (cursor < jobs.length) {
    const index = cursor++;
    results[index] = await generate(jobs[index]);
  }
}

console.log(`Generating ${jobs.length} reference-edit job(s), concurrency ${concurrency}.`);
await Promise.all(Array.from({ length: Math.min(concurrency, jobs.length) }, worker));
const failures = jobs.filter((_, index) => !results[index]).map((job) => job.id);
console.log(failures.length ? `Failed jobs: ${failures.join(", ")}` : "All jobs complete.");
if (failures.length) {
  process.exitCode = 2;
}
