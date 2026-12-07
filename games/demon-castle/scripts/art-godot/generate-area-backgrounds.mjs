import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const ENDPOINT = "http://127.0.0.1:3425/v1/images/edits";
const MODEL = "gptfree-pool/gpt-image-2.6-flare";
const RAW_DIR = path.join(ROOT, "analysis", "area-art-work", "raw");
const META_DIR = path.join(ROOT, "analysis", "area-art-work", "responses");

const BASE_PROMPT =
  "Create one brand-new wide 16:9 battle-stage background illustration for a classic Japanese anime fantasy JRPG. " +
  "Polished hand-painted 2D game art, luminous cel-shaded rendering, bright saturated colors, clean readable shapes, " +
  "cheerful adventurous 2000s console-RPG mood. Wide horizontal camera at normal eye level, straight-on perspective, " +
  "no dutch angle. Low visual clutter and a large unobstructed standing area across the center and lower half of the image. " +
  "Frame the scene with architecture or scenery at the sides and upper area, but keep the middle open for combatants. " +
  "Use soft edge lighting and airy ambient light; do not add a heavy dark vignette. " +
  "The supplied reference images are mood/material references only. Reference 1 is an old low-resolution map or tileset: " +
  "extract its castle architecture, ornament, material language and palette, but completely reimagine it as a frontal, " +
  "cinematic stage scene; never copy the top-down map layout, tile grid or game-map perspective. " +
  "If an additional reference is supplied, use it only for wide-stage composition, lighting and rendering polish. " +
  "Output one seamless environment scene only, not a collage, not a split image, not a map, not a tile sheet. " +
  "Absolutely no people, no humanoid figures, no characters, no creatures, no monsters, no text, no letters, " +
  "no numbers, no UI, no signage, no frame, no border, no logo, no watermark.";

const AREAS = [
  {
    id: "castle",
    refs: [
      "original/mappic/5.png",
      "godot/assets/backgrounds/throne.png",
    ],
    prompt:
      "Area: the grand interior entrance hall and stone gallery of a vast vampire castle, reimagined as a bright, opulent anime JRPG stage. " +
      "Towering ivory and warm-gray Gothic stone arches, polished crimson carpet runner, honey-gold chandeliers, gilded balustrades, " +
      "jewel-toned stained-glass windows casting ruby, sapphire and emerald light. Rich burgundy drapery, elegant candelabra, " +
      "warm golden glow, clean pale marble floor. Majestic and luxurious, welcoming and adventurous, never oppressive, never black or grimy. " +
      "Keep the central red carpet and lower floor clear and readable.",
  },
  {
    id: "graveyard",
    refs: [
      "godot/assets/maps/fullroom/gate-bailey.webp",
      "godot/assets/backgrounds/gate.png",
    ],
    prompt:
      "Area: a bright moonlit graveyard outside a pale stone chapel. Lush blue-green grass, white and pale-gray tombstones, " +
      "delicate iron lanterns with warm amber light, flowering shrubs, a luminous deep-sapphire night sky with a large soft moon, " +
      "and the chapel's tall windows glowing gold. Silver-blue moonlight keeps every path and stone clearly visible. " +
      "Serene, magical and adventurous rather than frightening; no zombies, skeletons, ghosts, monsters, corpses or horror imagery. " +
      "A broad clear grassy clearing in the foreground serves as the battle floor.",
  },
  {
    id: "sanctuary",
    refs: [
      "original/mappic/1.png",
      "godot/assets/backgrounds/catacomb.png",
    ],
    prompt:
      "Area: a magnificent cathedral sanctuary and prayer hall made of white and gold stone. Tall ivory columns, pointed arches, " +
      "a huge jewel-toned rose window, rows of tall stained glass, a gilded abstract sunburst altar, white marble inlay, " +
      "ivory pews and vases of pale flowers. Radiant shafts of holy golden light descend from above through a slight blue-white haze. " +
      "Serene, luminous, joyous and majestic, with high visibility throughout. No humanoid statues or religious figures. " +
      "The broad pale marble nave floor is clean and open for combat.",
  },
  {
    id: "huts",
    refs: [
      "analysis/map-art/gate-approach-candidate-a.png",
      "godot/assets/backgrounds/library.png",
    ],
    prompt:
      "Area: a cozy forest memory-village and safe house clearing. Enormous emerald trees, vivid moss, blue wildflowers and sunlit leaves, " +
      "three charming timber cabins with warm amber windows and hanging lanterns, natural stone paths, a little wooden well and herb garden, " +
      "dappled golden sunlight and glimpses of clear sky. Warm, safe, nostalgic and inviting, with bright saturated greens and honey wood. " +
      "A broad open mossy forest clearing in the lower half remains completely unobstructed.",
  },
  {
    id: "maze",
    refs: [
      "original/mappic/4.png",
      "godot/assets/backgrounds/gallery.png",
    ],
    prompt:
      "Area: the final castle mirror-maze gallery. Symmetrical violet marble arches, tall ornate mirrors with sapphire and amethyst reflections, " +
      "thin traceries of bright blue-violet magic, gold filigree, polished pale marble inlay and softly glowing crystal sconces. " +
      "The mirrors create depth and mystery, but the whole hall remains brightly illuminated and easy to read. " +
      "Elegant, dreamlike and magical, not dark, not smoky and not oppressive. A large clear mirrored marble floor dominates the lower half.",
  },
  {
    id: "timegate",
    refs: [
      "original/mappic/2.png",
      "godot/assets/backgrounds/clocktower.png",
    ],
    prompt:
      "Area: a vast time corridor with a radiant astral teleport gate. A gigantic circular portal opens onto a turquoise starfield and soft luminous nebulae, " +
      "surrounded by concentric antique-gold clockwork rings, floating abstract runic sparks, glassy cyan pillars and ivory stone. " +
      "Teal, cobalt and gold palette, dreamlike sparkling light, gentle lens glow and a polished floor that reflects the portal. " +
      "Bright, wondrous and clearly readable. No readable letters or numbers. A wide open floor in the foreground is kept clear.",
  },
  {
    id: "variants",
    refs: [
      "original/mappic/3.png",
      "godot/assets/backgrounds/catacomb.png",
    ],
    prompt:
      "Area: a hidden crystal-cavern trial chamber. Giant luminous teal, aquamarine and emerald crystals grow from white limestone, " +
      "an ancient circular trial dais of ivory stone sits in a clear cavern floor, shallow turquoise water channels glow from within, " +
      "moss and delicate blue flowers soften the edges. Bright magical daylight radiates from the crystal clusters, creating vivid green-cyan reflections. " +
      "Clean, mysterious and beautiful, never dark or claustrophobic. The central stone dais and lower floor stay open for combat.",
  },
];

function parseArgs() {
  const args = process.argv.slice(2);
  const options = {
    only: null,
    variants: 2,
    concurrency: 2,
    force: false,
    quality: "high",
  };
  for (let index = 0; index < args.length; index++) {
    const arg = args[index];
    if (arg === "--only") options.only = new Set(args[++index].split(","));
    else if (arg === "--variants") options.variants = Number.parseInt(args[++index], 10);
    else if (arg === "--concurrency") options.concurrency = Number.parseInt(args[++index], 10);
    else if (arg === "--force") options.force = true;
    else if (arg === "--quality") options.quality = args[++index];
    else throw new Error(`Unknown argument: ${arg}`);
  }
  if (!Number.isInteger(options.variants) || options.variants < 1) {
    throw new Error("--variants must be a positive integer");
  }
  if (!Number.isInteger(options.concurrency) || options.concurrency < 1) {
    throw new Error("--concurrency must be a positive integer");
  }
  return options;
}

function mimeType(filePath) {
  switch (path.extname(filePath).toLowerCase()) {
    case ".png":
      return "image/png";
    case ".webp":
      return "image/webp";
    case ".jpg":
    case ".jpeg":
      return "image/jpeg";
    default:
      throw new Error(`Unsupported reference image type: ${filePath}`);
  }
}

async function usableFile(filePath) {
  try {
    const stat = await fs.stat(filePath);
    return stat.isFile() && stat.size > 4096;
  } catch {
    return false;
  }
}

function sanitizePayload(payload) {
  const items = (payload?.data ?? []).map((item) => {
    const copy = { ...item };
    delete copy.b64_json;
    return copy;
  });
  return {
    created: payload?.created,
    model: payload?.model,
    usage: payload?.usage,
    data: items,
  };
}

function decodeImage(payload) {
  const item = payload?.data?.[0];
  if (!item) throw new Error("Image response contained no data item");
  if (item.b64_json) return Buffer.from(item.b64_json, "base64");
  throw new Error("Image response did not include b64_json");
}

async function buildFormData(area) {
  const form = new FormData();
  for (const relativePath of area.refs) {
    const absolutePath = path.join(ROOT, relativePath);
    const bytes = await fs.readFile(absolutePath);
    form.append(
      "image[]",
      new Blob([bytes], { type: mimeType(absolutePath) }),
      path.basename(absolutePath),
    );
  }
  form.append("model", MODEL);
  form.append("prompt", `${BASE_PROMPT}\n\n${area.prompt}`);
  form.append("size", "1536x1024");
  form.append("quality", "high");
  form.append("n", "1");
  form.append("output_format", "png");
  return form;
}

async function generateVariant(area, variant, options) {
  const target = path.join(RAW_DIR, `${area.id}-v${variant}.png`);
  const metaTarget = path.join(META_DIR, `${area.id}-v${variant}.json`);
  if (!options.force && (await usableFile(target))) {
    console.log(`[skip] ${area.id} v${variant} -> ${path.relative(ROOT, target)}`);
    return { area: area.id, variant, status: "skipped", target };
  }

  const maxAttempts = 4;
  for (let attempt = 1; attempt <= maxAttempts; attempt++) {
    const startedAt = Date.now();
    try {
      console.log(`[start] ${area.id} v${variant} attempt ${attempt}`);
      const response = await fetch(ENDPOINT, {
        method: "POST",
        headers: {
          Authorization: "Bearer magpie",
          "x-openai-actor-authorization": "magpie",
        },
        body: await buildFormData(area),
        signal: AbortSignal.timeout(900_000),
      });
      if (!response.ok) {
        const body = await response.text();
        throw new Error(`HTTP ${response.status}: ${body.slice(0, 1200)}`);
      }
      const payload = await response.json();
      const bytes = decodeImage(payload);
      if (bytes.length < 4096) {
        throw new Error(`Suspiciously small image payload: ${bytes.length} bytes`);
      }
      await fs.mkdir(RAW_DIR, { recursive: true });
      await fs.mkdir(META_DIR, { recursive: true });
      await fs.writeFile(target, bytes);
      const meta = {
        area: area.id,
        variant,
        endpoint: ENDPOINT,
        model: MODEL,
        references: area.refs,
        prompt: `${BASE_PROMPT}\n\n${area.prompt}`,
        attempt,
        elapsed_seconds: Math.round((Date.now() - startedAt) / 1000),
        bytes: bytes.length,
        response: sanitizePayload(payload),
      };
      await fs.writeFile(metaTarget, `${JSON.stringify(meta, null, 2)}\n`, "utf8");
      console.log(
        `[done]  ${area.id} v${variant} attempt ${attempt} in ${meta.elapsed_seconds}s ` +
          `(${(bytes.length / 1024 / 1024).toFixed(2)} MiB)`,
      );
      return { area: area.id, variant, status: "done", target };
    } catch (error) {
      console.error(
        `[error] ${area.id} v${variant} attempt ${attempt}: ${String(error.message ?? error)}`,
      );
      if (attempt === maxAttempts) return { area: area.id, variant, status: "failed", error: String(error) };
      const delay = 5000 * 2 ** (attempt - 1);
      await new Promise((resolve) => setTimeout(resolve, delay));
    }
  }
  return { area: area.id, variant, status: "failed" };
}

async function runPool(tasks, concurrency) {
  let nextIndex = 0;
  const results = [];
  async function worker() {
    while (nextIndex < tasks.length) {
      const index = nextIndex++;
      results[index] = await tasks[index]();
    }
  }
  await Promise.all(Array.from({ length: Math.min(concurrency, tasks.length) }, () => worker()));
  return results;
}

async function main() {
  const options = parseArgs();
  const selectedAreas = options.only
    ? AREAS.filter((area) => options.only.has(area.id))
    : AREAS;
  if (selectedAreas.length === 0) {
    throw new Error(`No matching area ids. Valid ids: ${AREAS.map((area) => area.id).join(", ")}`);
  }

  await fs.mkdir(RAW_DIR, { recursive: true });
  await fs.mkdir(META_DIR, { recursive: true });
  const tasks = selectedAreas.flatMap((area) =>
    Array.from({ length: options.variants }, (_, index) => () =>
      generateVariant(area, index + 1, options),
    ),
  );
  const results = await runPool(tasks, options.concurrency);
  const failed = results.filter((result) => result?.status === "failed");
  console.log(`\nGenerated: ${results.length - failed.length}/${results.length}`);
  if (failed.length) {
    for (const result of failed) {
      console.error(`FAILED ${result.area} v${result.variant}: ${result.error ?? "unknown error"}`);
    }
    process.exitCode = 1;
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
