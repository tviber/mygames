import fs from "node:fs/promises";
import path from "node:path";

const ROOT = path.resolve(new URL("../..", import.meta.url).pathname);
const REF_DIR = path.join(ROOT, "analysis", "godot-art-work", "references", "effects");
const RAW_DIR = path.join(ROOT, "analysis", "godot-art-work", "raw", "skill-fx");
const ENDPOINT = "http://127.0.0.1:3425/v1/images/edits";
const MODEL = "gptfree-pool/gpt-image-2.6-flare";

const jobs = [
  {
    kind: "slash",
    source: 14,
    frames: 3,
    prompt:
      "the original 2006 game's three-frame red-orange triple claw slash: three long curved talon-like crescents sweeping down-right, with hot white cores, orange midtones and deep crimson edges",
  },
  {
    kind: "dark",
    source: 44,
    frames: 3,
    prompt:
      "the original 2006 game's three-frame violet astral burst: a radial starburst with a white-blue core, deep indigo/violet inner rays, and magenta-pink shards and diagonal beams",
  },
  {
    kind: "ice",
    source: 37,
    frames: 4,
    prompt:
      "the original 2006 game's four-frame ice crystal strike: sharp pale-blue and white ice shards erupting upward and outward, with bright cyan highlights and a scattering of small frozen fragments",
  },
  {
    kind: "star",
    source: 27,
    frames: 3,
    prompt:
      "the original 2006 game's three-frame pale-blue starburst: many slender radial star rays with white-cyan centers, ice-blue midtones and deep blue tips, expanding outward in three stages",
  },
  {
    kind: "holy",
    source: 50,
    frames: 4,
    prompt:
      "the original 2006 game's four-frame green-white holy sparkle: small glowing four-point crosses and diamond stars in pale mint-green, white and soft gold, gently expanding and scattering",
  },
  {
    kind: "axe",
    source: 62,
    frames: 4,
    prompt:
      "the original 2006 game's four-frame earth eruption: a tall jagged pillar of violet-white rock and dust bursting up from the ground, with brown stone debris and purple energy cracks, in four progressive stages",
  },
  {
    kind: "thrust",
    source: 60,
    frames: 2,
    prompt:
      "the original 2006 game's two-frame afterimage sword thrust: a dark indigo-coated swordsman afterimage lunging left-to-right with a long pale-blue sword trail; preserve the small human silhouette and the long bright thrust streak in both frames",
  },
  {
    kind: "fire",
    source: 72,
    frames: 3,
    prompt:
      "the original 2006 game's three-frame orange flame burst: a low spreading fireball that grows into a bright yellow-orange explosion with red edge flames, sparks and a tall central flame tongue",
  },
];

const only = new Set((process.argv.find((arg) => arg.startsWith("--only=")) || "").slice(7).split(",").filter(Boolean));
const force = process.argv.includes("--force=true");

async function usable(p) {
  try { return (await fs.stat(p)).size > 4096; } catch { return false; }
}

async function generate(job) {
  const target = path.join(RAW_DIR, `${job.kind}-${job.source}.png`);
  if (!force && (await usable(target))) {
    console.log(`skip ${job.kind}`);
    return true;
  }
  const ref = await fs.readFile(path.join(REF_DIR, `effect-${job.source}-ref.png`));
  const prompt =
    `Faithful high-resolution remake of the supplied horizontal ${job.frames}-frame spell-effect strip from a 2006 mobile JRPG. ` +
    `The reference is the single authority for identity, frame count, left-to-right order, spacing, silhouette, motion and color placement. ` +
    `Recreate ${job.prompt}. Preserve exactly ${job.frames} evenly spaced frames in one horizontal strip; do not add, remove, merge or duplicate frames. ` +
    `Output ONE horizontal strip on a perfectly flat uniform solid magenta #ff00ff background, with clear magenta gaps between frames. ` +
    `No grid, panel lines, borders, labels, numbers, text, UI, watermark, characters (except where the reference shows one), scenery or floor. ` +
    `Render every frame as polished modern Japanese anime cel-shaded JRPG spell FX: crisp glowing 2D shapes, clean dark ink outlines, luminous gradients, ` +
    `fine particle and energy detail, saturated colors, high-resolution hand-painted game art. Do not preserve visible pixel blocks; do not use 3D, photorealism or a pixel-art filter. ` +
    `Each frame must be complete with generous margin and must keep the same scale and screen position across the sequence. ` +
    `Size: ${job.frames === 4 ? "1024x1024 with four equal columns" : "1536x1024 with three equal columns"}.`;
  for (let attempt = 1; attempt <= 4; attempt++) {
    try {
      console.log(`start ${job.kind} attempt ${attempt}`);
      const form = new FormData();
      form.append("model", MODEL);
      form.append("prompt", prompt);
      form.append("image", new Blob([ref], { type: "image/png" }), `effect-${job.source}-ref.png`);
      form.append("size", job.frames === 4 ? "1024x1024" : "1536x1024");
      form.append("quality", "high");
      form.append("n", "1");
      form.append("output_format", "png");
      const started = Date.now();
      const response = await fetch(ENDPOINT, {
        method: "POST",
        headers: { Authorization: "Bearer magpie", "x-openai-actor-authorization": "magpie" },
        body: form,
        signal: AbortSignal.timeout(900000),
      });
      const body = await response.text();
      if (!response.ok) throw new Error(`HTTP ${response.status}: ${body.slice(0, 700)}`);
      const payload = JSON.parse(body);
      const item = payload?.data?.[0];
      if (!item) throw new Error("No image in response");
      let bytes;
      if (item.b64_json) bytes = Buffer.from(item.b64_json, "base64");
      else {
        const downloaded = await fetch(item.url);
        if (!downloaded.ok) throw new Error(`download ${downloaded.status}`);
        bytes = Buffer.from(await downloaded.arrayBuffer());
      }
      await fs.writeFile(target, bytes);
      console.log(`done ${job.kind} ${(bytes.length / 1024).toFixed(0)}KB ${((Date.now() - started) / 1000).toFixed(0)}s`);
      return true;
    } catch (error) {
      console.error(`fail ${job.kind}: ${error.message}`);
      await new Promise((r) => setTimeout(r, 4000 * attempt));
    }
  }
  return false;
}

await fs.mkdir(RAW_DIR, { recursive: true });
let ok = true;
for (const job of jobs) {
  if (only.size && !only.has(job.kind)) continue;
  ok = (await generate(job)) && ok;
}
if (!ok) process.exitCode = 2;
