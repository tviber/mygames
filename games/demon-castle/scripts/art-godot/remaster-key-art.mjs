import fs from "node:fs/promises";
import path from "node:path";
import { execFileSync } from "node:child_process";

const ROOT = path.resolve(new URL("../..", import.meta.url).pathname);
const ORIGINAL_ART = path.join(ROOT, "original", "other", "2.png");
const ORIGINAL_BG = path.join(ROOT, "original", "other", "99.png");
const KONG = path.join(ROOT, "public", "assets", "cutouts", "char-kong.webp");
const HELEN = path.join(ROOT, "public", "assets", "cutouts", "char-helen.webp");
const OUT_DIR = path.join(ROOT, "analysis", "godot-art-work", "raw", "key-art");
const ENDPOINT = "http://127.0.0.1:3425/v1/images/edits";
const MODEL = "gptfree-pool/gpt-image-2.6-flare";

const PROMPT = [
  'Faithful high-resolution widescreen remaster of the original 2006 mobile JRPG "Call of Blood" key visual.',
  "The first reference image is the original official cover and is the single authority for composition and identity: Helen floats in the upper-left background, Kong stands in the foreground lower-right, both against a moonlit gothic castle.",
  "The second reference is the original title background. The third and fourth references are the approved high-resolution remaster designs of Kong and Helen; preserve their faces, hairstyles, exact costume colors and weapons.",
  "",
  "Kong: young male swordsman, dark eggplant-purple tousled hair with long side locks and a thin braid, warm amber-brown eyes, gold drop earring, long crimson scarf, long dark indigo-violet coat over silver-blue segmented armor, dark gloves and boots, one silver longsword.",
  "Helen: young female mage, long flowing ice-blue hair, blue eyes, dark navy high collar, layered violet-blue dress with silver and cyan accents, tall slender staff topped with a blue crystal.",
  "",
  "Composition designed for a 16:9 crop: keep the left 32% of the frame almost empty, only stormy indigo clouds and dark sea, reserved for the title menu. Helen stands in the center-right rear, her full head and staff inside the horizontal range 42%-66% and vertical range 16%-78%. Kong stands in the right foreground, his full head and shoulders inside 64%-88% and vertical range 38%-92%. No face, hair or weapon may touch the top edge, and keep clear sky above Helen's head.",
  "The gothic castle and a full blue-white moon sit on the right behind them, bats and stormy indigo clouds above, dark sea below.",
  "2000s gothic anime JRPG cover illustration recreated at premium modern resolution: hand-painted cel shading, crisp ink outlines, luminous rim light, rich indigo/violet/crimson palette.",
  "Characters must match the supplied remaster designs, not generic fantasy heroes. Leave the bottom-left area darker and less busy for the game logo overlay. No text, no logo, no watermark, no UI, no border."
].join("\n");

await fs.mkdir(OUT_DIR, { recursive: true });

const REF_DIR = path.join(OUT_DIR, "refs");
await fs.mkdir(REF_DIR, { recursive: true });

async function loadImage(file, index) {
  const output = path.join(REF_DIR, `ref-${index + 1}.png`);
  if (!(await fs.stat(output).catch(() => null))) {
    execFileSync("python3", [
      "-c",
      [
        "from PIL import Image",
        `im = Image.open(${JSON.stringify(file)})`,
        "im = im.convert('RGBA')",
        `im.save(${JSON.stringify(output)})`
      ].join("\n")
    ]);
  }
  return fs.readFile(output);
}

async function generate() {
  for (let attempt = 1; attempt <= 3; attempt++) {
    try {
      console.log(`start key-art attempt ${attempt}`);
      const files = await Promise.all(
        [ORIGINAL_ART, ORIGINAL_BG, KONG, HELEN].map(loadImage)
      );
      const form = new FormData();
      form.append("model", MODEL);
      form.append("prompt", PROMPT);
      files.forEach((buffer, index) => {
        form.append("image", new Blob([buffer], { type: "image/png" }), `ref-${index + 1}.png`);
      });
      form.append("size", "1536x1024");
      form.append("quality", "high");
      form.append("n", "1");
      form.append("output_format", "png");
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
      const item = JSON.parse(body)?.data?.[0];
      if (!item) throw new Error("No image in response");
      let bytes;
      if (item.b64_json) bytes = Buffer.from(item.b64_json, "base64");
      else if (item.url) {
        const imageResponse = await fetch(item.url);
        if (!imageResponse.ok) throw new Error(`download ${imageResponse.status}`);
        bytes = Buffer.from(await imageResponse.arrayBuffer());
      } else throw new Error("No b64_json or url");
      if (bytes.length < 4096) throw new Error(`small payload ${bytes.length}`);
      const output = path.join(OUT_DIR, "key-art-raw-v2.png");
      await fs.writeFile(output, bytes);
      console.log(`done ${output} ${(bytes.length / 1024 / 1024).toFixed(2)}MB`);
      return;
    } catch (error) {
      console.error(`fail attempt ${attempt}: ${error.message}`);
      if (attempt === 3) process.exitCode = 2;
      else await new Promise((resolve) => setTimeout(resolve, 4000 * attempt));
    }
  }
}

await generate();
