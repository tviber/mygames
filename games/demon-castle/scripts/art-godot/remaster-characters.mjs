import fs from "node:fs/promises";
import path from "node:path";

const ROOT = path.resolve(new URL("../..", import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, "$1"));
const REF_DIR = path.join(ROOT, "analysis", "godot-art-work", "references", "characters");
const OUT_DIR = path.join(ROOT, "analysis", "godot-art-work", "raw", "characters");
const ENDPOINT = "http://127.0.0.1:3425/v1/images/edits";
const MODEL = "gptfree-pool/gpt-image-2.6-flare";

const CHARACTERS = {
  kong: {
    design:
      "箜 (Kong), a quiet young male swordsman, dark eggplant-purple tousled hair with long side locks and a thin braid, warm amber-brown eyes, small gold drop earring, a long crimson scarf wrapped around his neck, a long dark indigo-violet coat over silver-blue segmented light armor, dark gloves and boots, one slender silver longsword.",
    portrait:
      "Preserve the exact hairstyle, hair color, eye color, earring, scarf and high collar from the reference. Confident quiet expression, three-quarter view facing left but looking toward the viewer.",
    battle:
      "Preserve the exact dark purple hair, braid, gold earring, long crimson scarf, long indigo coat, silver-blue segmented armor and single silver sword. Frames 3-4 wind-up and forward lunge; frames 5-6 a clear silver sword slash with a pale blue crescent trail; frames 7-8 a confident victory pose.",
    walk:
      "Preserve the exact dark purple hair, crimson scarf, long indigo coat, silver-blue accents, dark boots and small sword at his side."
  },
  helen: {
    design:
      "海伦 (Helen), a calm young female mage with long flowing ice-blue hair, clear blue eyes, fair skin, a dark navy high collar and an elegant layered violet-blue dress with silver and cyan accents, holding a tall slender staff topped with a small blue crystal.",
    portrait:
      "Preserve the exact long ice-blue hair, blue eyes, pale skin, dark navy high collar and violet-blue costume from the reference. Calm, intelligent expression, three-quarter view facing left but looking toward the viewer.",
    battle:
      "Preserve the exact long ice-blue hair, blue eyes, dark navy high collar, layered violet-blue dress and slender blue-crystal staff. Frames 3-4 raise the staff in a wind-up; frames 5-6 release a bright cyan ice-star spell; frames 7-8 a serene victory pose.",
    walk:
      "Preserve the exact long ice-blue hair, violet-blue dress, cyan accents and small staff."
  },
  william: {
    design:
      "威廉, a noble young male knight with long golden-blond hair, steady brown eyes, a pale blue-white hood and high collar, dark violet-blue segmented plate armor, a long royal-blue cape and one silver longsword. No shield, no helmet.",
    portrait:
      "Preserve the exact long golden hair, brown eyes, pale hood/high collar and dark violet-blue armor from the reference. Disciplined, kind expression, three-quarter view facing left but looking toward the viewer.",
    battle:
      "Preserve the exact long golden hair, pale hood, dark violet-blue segmented armor, long royal-blue cape and single silver sword. NO shield and NO helmet. Frames 3-4 step forward; frames 5-6 a broad diagonal sword slash; frames 7-8 a steady victory pose.",
    walk:
      "Preserve the exact long golden hair, pale hood, dark violet-blue armor, royal-blue cape and single sword. No shield."
  },
  simpe: {
    design:
      "辛普 (Simpe), a powerful dark-skinned male tribal warrior with short cropped black hair, confident grin, muscular bare chest, a broad silver necklace, a green loincloth, wrist and ankle wraps, and an enormous ceremonial double-headed battle axe.",
    portrait:
      "Preserve the exact dark skin, short black hair, facial features, silver necklace and bare muscular shoulders from the reference. Warm confident grin, three-quarter view facing left but looking toward the viewer.",
    battle:
      "Preserve the exact dark skin, short black hair, bare muscular chest, silver necklace, green loincloth, wraps and huge double-headed axe. Frames 3-4 raise the axe; frames 5-6 a heavy overhead cleave; frames 7-8 a proud victory pose.",
    walk:
      "Preserve the exact dark skin, short black hair, silver necklace, bare chest, green loincloth and huge axe."
  },
  barbara: {
    design:
      "芭芭拉 (Barbara), a warm young female priestess with wavy golden-blonde hair, bright blue eyes, a blue high-collared bodysuit, a flowing magenta cape, red boots and a slender silver staff.",
    portrait:
      "Preserve the exact wavy golden hair, blue eyes, blue high collar and magenta cape from the reference. Warm, genuinely kind smile, three-quarter view facing left but looking toward the viewer.",
    battle:
      "Preserve the exact wavy golden hair, blue bodysuit, magenta cape, red boots and slender silver staff. Frames 3-4 raise the staff; frames 5-6 release a soft golden healing light; frames 7-8 a gentle victory pose.",
    walk:
      "Preserve the exact wavy golden hair, blue bodysuit, magenta cape, red boots and slender staff."
  },
  asura: {
    design:
      "阿修罗 (Asura), a young male half-demon swordsman with spiky vivid cobalt-blue hair, intense crimson-red eyes, a red earring, a long blue coat with bright yellow piping and trim, dark teal trousers, brown boots and one slender silver sword.",
    portrait:
      "Preserve the exact spiky cobalt-blue hair, crimson eyes, red earring, blue high collar and yellow-trimmed coat from the reference. Sharp, dangerous but noble expression, three-quarter view facing left but looking toward the viewer.",
    battle:
      "Preserve the exact spiky cobalt-blue hair, crimson eyes, red earring, long blue coat with yellow piping, teal trousers and single silver sword. Frames 3-4 crouch and wind up; frames 5-6 a fast crimson-edged sword slash; frames 7-8 a confident victory pose.",
    walk:
      "Preserve the exact spiky cobalt-blue hair, red earring, blue coat with yellow trim, teal trousers and single sword."
  }
};

const commonPortrait =
  "Faithful high-resolution remaster of the exact character face shown in the supplied 2006 mobile JRPG portrait reference. The reference is the single authority for identity. Do not invent a different character or costume. Render a single waist-up anime JRPG character portrait, three-quarter view facing left but looking toward the viewer. Modern high-resolution Japanese anime cel-shaded game art, crisp clean ink outlines, luminous 2D painting, premium 2020s JRPG remaster detail. Perfectly flat uniform solid magenta #ff00ff background covering every pixel around the character, no scenery, no floor, no cast shadow, no frame, no text, no logo, no UI, no watermark.";

const commonBattle =
  "Create one animated GIF containing exactly 8 sequential full-canvas animation frames of the SAME single character. This must be one animated GIF loop, never a sprite sheet, never a grid, never eight copies standing together, and never a static image. The reference is a design sheet made ONLY from the original 2006 game's low-resolution six-pose battle sprite; it is the single authority for identity. Reproduce the same character, not a generic hero. Preserve the exact silhouette, hairstyle, face, costume pieces, weapon count, facing direction and color placement. A player familiar with the original game must immediately recognize this as the same character at high resolution. Render as polished modern Japanese anime cel-shaded 2D JRPG battle animation: high-resolution hand-painted 2D, crisp clean ink outlines, luminous saturated colors, smooth in-between motion, premium 2020s JRPG remaster quality. Every frame shows the same full-body character with identical costume, proportions, camera angle and scale, three-quarter view facing left, entire body and weapon visible with generous margin and feet on the same baseline. Frames 1-2 subtle idle breathing loop; frames 3-4 wind-up; frames 5-6 clear attack; frames 7-8 confident victory pose. Perfectly flat uniform solid magenta #ff00ff background in every frame, no gradient, no texture, no floor, no cast shadow, no scenery, no border, no panel lines, no labels, no text, no watermark, no UI.";

const commonWalk =
  "Faithful high-resolution remaster of the exact 3-column by 4-row top-down walking sprite sheet shown in the supplied reference. This is ONE single sprite sheet, not an animation and not a collage. The reference sheet is the single authority. Preserve the exact same 3x4 grid, the same twelve poses, the same row order (row 1 back/up, row 2 left, row 3 front/down, row 4 right), the same character, the same outfit and the same top-down chibi proportions. Every cell must contain exactly one full-body walking figure, aligned to the same baseline and scale. Render as clean modern high-resolution 2D pixel-art-inspired JRPG map sprite sheet: crisp hand-painted pixel clusters, smooth shading, rich color, readable at small size, premium 2020s remaster, but still unmistakably the same tiny original sprite. No blur, no 3D, no realism. Perfectly flat uniform solid magenta #ff00ff background in every cell, no gradient, no texture, no floor, no shadows, no grid lines, no borders, no labels, no text, no watermark. Keep generous margin around each figure inside its cell.";

const args = new Map(
  process.argv.slice(2).map((argument) => {
    const [name, value = "true"] = argument.replace(/^--/, "").split("=");
    return [name, value];
  })
);
const only = new Set((args.get("only") || "").split(",").map((v) => v.trim()).filter(Boolean));
const force = args.get("force") === "true";
const concurrency = Math.max(1, Math.min(2, Number(args.get("concurrency") || 1)));

await fs.mkdir(OUT_DIR, { recursive: true });
const jobs = [];
for (const [id, spec] of Object.entries(CHARACTERS)) {
  if (only.size && !only.has(id)) continue;
  jobs.push(
    {
      id: `${id}-portrait`,
      ref: path.join(REF_DIR, `${id}-portrait-ref.png`),
      output: path.join(OUT_DIR, `${id}-portrait.png`),
      format: "png",
      prompt: `${commonPortrait} Character identity: ${spec.design} ${spec.portrait}`
    },
    {
      id: `${id}-battle`,
      ref: path.join(REF_DIR, `${id}-fighter-ref.png`),
      output: path.join(OUT_DIR, `${id}-battle.gif`),
      format: "gif",
      prompt: `${commonBattle} Character identity: ${spec.design} ${spec.battle}`
    },
    {
      id: `${id}-walk`,
      ref: path.join(REF_DIR, `${id}-walk-ref.png`),
      output: path.join(OUT_DIR, `${id}-walk.png`),
      format: "png",
      prompt: `${commonWalk} Character identity: ${spec.design} ${spec.walk}`
    }
  );
}

async function usable(file) {
  try { return (await fs.stat(file)).size > 4096; } catch { return false; }
}

async function generate(job) {
  if (!force && (await usable(job.output))) {
    console.log(`skip ${job.id}`);
    return true;
  }
  for (let attempt = 1; attempt <= 3; attempt++) {
    try {
      console.log(`start ${job.id} attempt ${attempt}`);
      const ref = await fs.readFile(job.ref);
      const form = new FormData();
      form.append("model", MODEL);
      form.append("prompt", job.prompt);
      form.append("image", new Blob([ref], { type: "image/png" }), `${job.id}-ref.png`);
      form.append("size", "1024x1024");
      form.append("quality", "high");
      form.append("n", "1");
      form.append("output_format", job.format);
      const response = await fetch(ENDPOINT, {
        method: "POST",
        headers: {
          Authorization: "Bearer magpie",
          "x-openai-actor-authorization": "magpie"
        },
        body: form,
        signal: AbortSignal.timeout(900000)
      });
      const body = await response.text();
      if (!response.ok) throw new Error(`HTTP ${response.status}: ${body.slice(0, 900)}`);
      const payload = JSON.parse(body);
      const item = payload?.data?.[0];
      if (!item) throw new Error("No image in response");
      let bytes;
      if (item.b64_json) bytes = Buffer.from(item.b64_json, "base64");
      else if (item.url) {
        const imageResponse = await fetch(item.url);
        if (!imageResponse.ok) throw new Error(`download ${imageResponse.status}`);
        bytes = Buffer.from(await imageResponse.arrayBuffer());
      } else throw new Error("No b64_json or url");
      if (bytes.length < 4096) throw new Error(`small payload ${bytes.length}`);
      await fs.writeFile(job.output, bytes);
      console.log(`done ${job.id} ${(bytes.length / 1024 / 1024).toFixed(2)}MB`);
      return true;
    } catch (error) {
      console.error(`fail ${job.id} attempt ${attempt}: ${error.message}`);
      if (attempt === 3) return false;
      await new Promise((r) => setTimeout(r, 4000 * attempt));
    }
  }
  return false;
}

const results = [];
let cursor = 0;
async function worker() {
  while (cursor < jobs.length) {
    const index = cursor++;
    results[index] = await generate(jobs[index]);
  }
}
console.log(`Generating ${jobs.length} character assets, concurrency ${concurrency}.`);
await Promise.all(Array.from({ length: Math.min(concurrency, jobs.length) }, worker));
const failures = jobs.filter((_, i) => !results[i]).map((j) => j.id);
console.log(failures.length ? `FAILED: ${failures.join(", ")}` : "All character jobs complete.");
if (failures.length) process.exitCode = 2;
