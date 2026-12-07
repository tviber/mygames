import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";

const ROOT = path.resolve(new URL("../..", import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, "$1"));
const WORK_DIR = path.join(ROOT, "analysis", "enemy-animation-work");
const REFERENCE_DIR = path.join(WORK_DIR, "references");
const RAW_DIR = path.join(WORK_DIR, "raw");
const STATUS_DIR = path.join(WORK_DIR, "status");
const REFERENCE_MANIFEST = path.join(ROOT, "analysis", "godot-art-work", "references", "manifest.json");
const PROCESS_SCRIPT = path.join(ROOT, "scripts", "art-godot", "process-enemy-animations.py");
const ENDPOINT = "http://127.0.0.1:3425/v1/images/edits";
const MODEL = "gptfree-pool/gpt-image-2.6-flare";

function resolvePython() {
  const candidates = [
    process.env.PYTHON,
    "python3",
    "python",
    path.join(os.homedir(), ".uv", "envs", "default", "Scripts", "python.exe"),
    path.join(os.homedir(), ".venv", "Scripts", "python.exe"),
  ].filter(Boolean);
  for (const candidate of candidates) {
    const probe = spawnSync(candidate, ["--version"], {
      stdio: "ignore",
      windowsHide: true,
    });
    if (probe.status === 0) {
      return candidate;
    }
  }
  throw new Error("Could not find Python. Set PYTHON to the interpreter path.");
}

const PYTHON = resolvePython();

const ANIMATION_NOTES = {
  "bone-knight":
    "Idle: the long polearm tip and ragged blue sash sway while the exposed ribcage gently rises. Attack: a compact forward polearm thrust with a short skeletal lunge and a pale cyan crescent trail.",
  gargoyle:
    "Idle: the crimson horns and layered green shoulder plates settle while the luminous chest core pulses and cyan lightning crackles. Attack: rear back slightly, then lunge with both oversized claws extended.",
  wraith:
    "Idle: the crimson hood, mantle and tattered hem drift as the headless ghost floats, with its severed head hanging at one side. Attack: thrust the arm holding the pale-blue severed head forward and release a compact crescent curse.",
  "mirror-knight":
    "Idle: the single long sword stays lowered in a crouched poised guard while its orange-red flame trail flickers. Attack: a quick rising diagonal sword slash with one clear fiery arc.",
  "ember-gargoyle":
    "Idle: the molten core pulses and flame edges flicker. Attack: draw one heavy claw back, then drive forward in a fiery punch.",
  "abyss-wraith":
    "Idle: the violet-black robe, hem and staff ember drift in a slow float. Attack: lift the crooked staff and release one compact violet crescent curse.",
  "boss-bone-sentinel":
    "Idle: the tattered grave robe and scythe tip sway. Attack: a broad wind-up followed by an unmistakable sweeping scythe arc.",
  "boss-ice-apostle":
    "Idle: crystalline wing-petals and dangling icy ribbons ripple around a calm floating stance. Attack: spread the crystal petals and release one compact cyan ice shard.",
  "boss-fire-apostle":
    "Idle: bonfire lower body and flame crown pulse brightly. Attack: spread both clawed arms and push a compact wave of fire toward the party.",
  "boss-william":
    "Idle: the long tattered royal-blue cape settles while the single pale-blue sword stays lowered. Attack: a quick rising diagonal sword slash with a clear pale-blue trail; do not add a shield.",
  "boss-dracula":
    "Idle: many wings and the crimson cape slowly unfurl. Attack: sweep the wings and slash forward with one long clawed arm.",
};

const commonPrompt =
  "Create one animated GIF containing exactly four sequential animation frames of the SAME single enemy. " +
  "This must be one animated GIF loop, never a four-panel sprite sheet, never four copies standing together, and never a static image. " +
  "The reference is a design sheet made ONLY from the original game's low-resolution two-pose enemy sprite, enlarged: " +
  "the left pose is the original idle and the right pose is the original attack. " +
  "This original sprite is the single authority for identity. Ignore and do not imitate any earlier AI reinterpretation. " +
  "Reproduce the same creature, not a generic fantasy archetype: preserve its exact silhouette, body plan, head shape, limb count, face, horns, wings, armor layout, weapons, costume pieces, stance, facing direction and color placement. " +
  "A player familiar with the original game must immediately recognize this as the same monster, now illustrated at high resolution. " +
  "Render it as bright classic Japanese RPG monster art for a cheerful 1990s-2000s console adventure: " +
  "smooth high-resolution hand-painted 2D anime illustration, crisp cel shading, clean expressive line art, saturated jewel-like colors and high-key sunlit fantasy lighting. " +
  "Do not apply a pixel-art filter, do not preserve visible pixel blocks, and do not add realistic fur, skin pores, grime or 3D-render materials. " +
  "Do not add armor, horns, wings, weapons, masks, clothing layers or magical sigils that are absent from the original reference. " +
  "Keep the original color families, but lift muddy near-black areas into readable indigo, blue, violet or warm brown while retaining thin dark outlines. " +
  "Absolutely no grimdark, Soulslike, gothic horror, desaturated, murky, black-crushed, photorealistic or 3D-render look. " +
  "All four frames must keep exactly the same full-body size, proportions, camera angle, facing direction and baseline position. " +
  "Use a perfectly flat uniform solid magenta #ff00ff background in every frame, with no gradient, texture, floor, cast shadow, scenery, border, panel line, text, logo, UI or watermark. " +
  "Keep the whole creature inside the frame with generous margin. " +
  "Frames 1 and 2 form a restrained looping idle. Frames 3 and 4 form one readable attack action with anticipation and follow-through. ";

const args = new Map(
  process.argv.slice(2).map((argument) => {
    const [name, value = "true"] = argument.replace(/^--/, "").split("=");
    return [name, value];
  })
);

const group = args.get("group") || "all";
const only = new Set(
  (args.get("only") || "")
    .split(",")
    .map((value) => value.trim())
    .filter(Boolean)
);
const force = args.get("force") === "true";
const skipProcess = args.get("skip-process") === "true";
const concurrency = Math.max(1, Math.min(3, Number(args.get("concurrency") || 2)));

function isBoss(enemyId) {
  return enemyId.startsWith("boss-");
}

function matchesGroup(enemyId) {
  if (group === "all") return true;
  if (group === "normal") return !isBoss(enemyId);
  if (group === "boss") return isBoss(enemyId);
  throw new Error(`Unknown --group=${group}; use all, normal or boss.`);
}

async function usableFile(target) {
  try {
    return (await fs.stat(target)).size > 4096;
  } catch {
    return false;
  }
}

async function writeStatus(enemyId, payload) {
  await fs.mkdir(STATUS_DIR, { recursive: true });
  await fs.writeFile(
    path.join(STATUS_DIR, `${enemyId}.json`),
    JSON.stringify(payload, null, 2) + "\n",
    "utf8"
  );
}

const referenceManifest = JSON.parse(await fs.readFile(REFERENCE_MANIFEST, "utf8"));
const enemyEntries = Object.entries(referenceManifest.enemies || {});
const selectedJobs = enemyEntries
  .filter(([enemyId]) => matchesGroup(enemyId))
  .filter(([enemyId]) => only.size === 0 || only.has(enemyId))
  .map(([enemyId, entry]) => {
    const note = ANIMATION_NOTES[enemyId];
    if (!note) {
      throw new Error(`Missing animation direction for ${enemyId}`);
    }
    return {
      id: enemyId,
      boss: isBoss(enemyId),
      reference: path.join(REFERENCE_DIR, `${enemyId}.png`),
      output: path.join(RAW_DIR, `${enemyId}.gif`),
      prompt:
        `${commonPrompt}IDENTITY LOCK: ${entry.design}. ` +
        `ANIMATION: ${note} ` +
        "The two idle frames should differ only subtly; the two attack frames must clearly read as wind-up and strike. " +
        "Do not add a new weapon, extra limbs, extra heads, a rider, scenery or another character.",
    };
  });

if (selectedJobs.length === 0) {
  console.error("No matching enemy-animation jobs.");
  process.exit(1);
}

await fs.mkdir(RAW_DIR, { recursive: true });
console.log("Preparing composite enemy references...");
const prepareArgs = [PROCESS_SCRIPT, "--prepare-references"];
if (only.size) {
  prepareArgs.push(`--ids=${[...only].join(",")}`);
}
const prepare = spawnSync(PYTHON, prepareArgs, {
  cwd: ROOT,
  stdio: "inherit",
});
if (prepare.status !== 0) {
  throw new Error(`Reference preparation failed with exit code ${prepare.status}`);
}

async function generate(job) {
  if (!force && (await usableFile(job.output))) {
    console.log(`skip ${job.id} (existing GIF)`);
    const previous = await fs
      .readFile(path.join(STATUS_DIR, `${job.id}.json`), "utf8")
      .then((text) => JSON.parse(text))
      .catch(() => ({}));
    await writeStatus(job.id, {
      ...previous,
      id: job.id,
      group: job.boss ? "boss" : "normal",
      success: true,
      skipped: true,
      output: path.relative(ROOT, job.output).replaceAll("\\", "/"),
      reference: path.relative(ROOT, job.reference).replaceAll("\\", "/"),
      model: MODEL,
      prompt: job.prompt,
    });
    return true;
  }

  for (let attempt = 1; attempt <= 4; attempt++) {
    const started = Date.now();
    try {
      console.log(`start ${job.id} attempt ${attempt}`);
      const referenceBytes = await fs.readFile(job.reference);
      const form = new FormData();
      form.append("model", MODEL);
      form.append("prompt", job.prompt);
      form.append(
        "image",
        new Blob([referenceBytes], { type: "image/png" }),
        `${job.id}-animation-reference.png`
      );
      form.append("size", "1024x1024");
      form.append("quality", "high");
      form.append("n", "1");
      form.append("output_format", "gif");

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
      const signature = bytes.subarray(0, 6).toString("ascii");
      if (signature !== "GIF87a" && signature !== "GIF89a") {
        throw new Error(`Expected GIF output, received signature ${JSON.stringify(signature)}.`);
      }
      if (bytes.length < 4096) {
        throw new Error(`Suspiciously small GIF payload: ${bytes.length} bytes`);
      }

      await fs.writeFile(job.output, bytes);
      const durationSec = Number(((Date.now() - started) / 1000).toFixed(1));
      await writeStatus(job.id, {
        id: job.id,
        group: job.boss ? "boss" : "normal",
        success: true,
        skipped: false,
        model: MODEL,
        endpoint: ENDPOINT,
        reference: path.relative(ROOT, job.reference).replaceAll("\\", "/"),
        output: path.relative(ROOT, job.output).replaceAll("\\", "/"),
        bytes: bytes.length,
        attempts: attempt,
        duration_seconds: durationSec,
        mime_type: item.mime_type || null,
        revised_prompt: item.revised_prompt || null,
        prompt: job.prompt,
        completed_at: new Date().toISOString(),
      });
      console.log(
        `done ${job.id} ${(bytes.length / 1024 / 1024).toFixed(2)}MB ${durationSec}s`
      );
      return true;
    } catch (error) {
      console.error(`fail ${job.id} attempt ${attempt}: ${error.message}`);
      await writeStatus(job.id, {
        id: job.id,
        group: job.boss ? "boss" : "normal",
        success: false,
        model: MODEL,
        endpoint: ENDPOINT,
        reference: path.relative(ROOT, job.reference).replaceAll("\\", "/"),
        output: path.relative(ROOT, job.output).replaceAll("\\", "/"),
        attempts: attempt,
        error: error.message,
        prompt: job.prompt,
        failed_at: new Date().toISOString(),
      });
      if (attempt === 4) {
        console.error(`FAILED ${job.id}`);
        return false;
      }
      await new Promise((resolve) => setTimeout(resolve, 3500 * attempt));
    }
  }
  return false;
}

const results = [];
let cursor = 0;
async function worker() {
  while (cursor < selectedJobs.length) {
    const index = cursor++;
    results[index] = await generate(selectedJobs[index]);
  }
}

console.log(
  `Generating ${selectedJobs.length} enemy animation GIF(s) with concurrency ${concurrency}.`
);
await Promise.all(
  Array.from({ length: Math.min(concurrency, selectedJobs.length) }, () => worker())
);

const failures = selectedJobs
  .filter((_, index) => !results[index])
  .map((job) => job.id);
if (failures.length) {
  console.error(`Failed jobs: ${failures.join(", ")}`);
} else {
  console.log("All requested GIF jobs completed.");
}

if (!skipProcess) {
  console.log("Processing GIF frames, sprite sheets, contact sheet and report...");
  const processResult = spawnSync(PYTHON, [PROCESS_SCRIPT], {
    cwd: ROOT,
    stdio: "inherit",
  });
  if (processResult.status !== 0) {
    console.error(`Processing failed with exit code ${processResult.status}`);
    process.exitCode = Math.max(process.exitCode || 0, processResult.status || 1);
  }
}

if (failures.length) {
  process.exitCode = 2;
}
