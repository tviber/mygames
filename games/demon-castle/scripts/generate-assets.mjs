import fs from "node:fs/promises";
import path from "node:path";

const endpoint = "http://127.0.0.1:3425/v1/images/generations";
const outputDir = path.resolve("public/assets/art");
const model = "gptfree-pool/gpt-image-2.6-flare";

const style =
  "Premium dark fantasy 2D action-RPG remake, original Castlevania-inspired gothic atmosphere, " +
  "painterly semi-realistic game illustration, cinematic chiaroscuro, midnight indigo and obsidian stone, " +
  "restrained crimson and antique gold accents, intricate architectural and fabric detail, crisp edges, " +
  "mature console-game concept art, no text, no logo, no watermark, no UI.";

const cutoutStyle =
  "Full-body character game asset, centered, entire figure from head to boots fully visible with generous margin, " +
  "three-quarter view facing left, neutral battle-ready pose, isolated on a perfectly flat uniform pure magenta #ff00ff background, " +
  "no floor, no cast shadow, no scenery, no frame, clean silhouette edges, high detail, no text, no watermark.";

const jobs = [
  {
    id: "bg-gate",
    group: "backdrops",
    size: "1536x1024",
    prompt:
      `${style} Wide side-view environment plate for a castle gate battle stage: rain-lashed outer bailey of a colossal Gothic castle at midnight, ` +
      "black iron portcullis, towering stone arch, broken statues, crimson banners, distant sea storm and huge blood moon, wet flagstone floor across the lower third, " +
      "clear open center for characters, no people, volumetric fog, dramatic depth."
  },
  {
    id: "bg-catacomb",
    group: "backdrops",
    size: "1536x1024",
    prompt:
      `${style} Wide side-view environment plate for a flooded catacomb battle stage: ancient ribbed vaults, stone sarcophagi, shallow luminous teal water, ` +
      "hanging chains, candle shrines, blue mist, roots and bone relics, broad clear stone aisle across the foreground, no people, eerie depth and reflections."
  },
  {
    id: "bg-clocktower",
    group: "backdrops",
    size: "1536x1024",
    prompt:
      `${style} Wide side-view environment plate for a burning clocktower battle stage: immense brass clockwork gears, broken pendulum, gothic arches and moonlit glass, ` +
      "embers and smoke, molten orange light against cold blue shadows, iron catwalk and broad stable floor at the bottom, clear center, no people, epic scale."
  },
  {
    id: "bg-library",
    group: "backdrops",
    size: "1536x1024",
    prompt:
      `${style} Wide side-view environment plate for a safe-haven occult library: towering dark oak bookshelves, warm candelabras, floating dust, circular alchemical sigil inlaid in the stone floor, ` +
      "velvet armchairs, brass astrolabe, rain on tall stained glass, calm amber light, clear central floor, no people, inviting but mysterious."
  },
  {
    id: "bg-gallery",
    group: "backdrops",
    size: "1536x1024",
    prompt:
      `${style} Wide side-view environment plate for a haunted portrait gallery battle stage: long crimson carpet, rows of tall gilded mirrors reflecting distorted shadows, ` +
      "black marble columns, torn white banners, blood-red candle flames, shattered rose window, clear central aisle, no people, elegant and foreboding."
  },
  {
    id: "bg-throne",
    group: "backdrops",
    size: "1536x1024",
    prompt:
      `${style} Wide side-view environment plate for the final vampire throne hall: enormous obsidian throne framed by a broken rose window and huge crimson moon, ` +
      "black marble pillars, long red carpet, floating ash and bats outside, candelabras with ghostly flames, clear broad floor for a boss duel, no people, awe-inspiring final arena."
  },
  {
    id: "char-kong",
    group: "characters",
    size: "1024x1536",
    prompt:
      `${cutoutStyle} Kong, an East Asian male vampire hunter in his early twenties, long silver-white hair tied high, sharp handsome features, ` +
      "black gothic plate armor with crimson long coat and scarf, silver filigree, slender longsword held low, confident quiet intensity."
  },
  {
    id: "char-helen",
    group: "characters",
    size: "1024x1536",
    prompt:
      `${cutoutStyle} Helen, a young Antarctic holy mage, waist-length platinum hair, pale blue eyes, layered midnight-sapphire hooded battle robe, ` +
      "silver constellation embroidery, crescent crystal staff, composed intelligence, cold blue magical glow."
  },
  {
    id: "char-barbara",
    group: "characters",
    size: "1024x1536",
    prompt:
      `${cutoutStyle} Barbara, a South American saint and healer, warm brown skin, dark braided hair with gold rings, ivory and emerald vestments with gold trim, ` +
      "long white staff crowned by a lily, gentle determined expression, soft warm holy light."
  },
  {
    id: "char-simpe",
    group: "characters",
    size: "1024x1536",
    prompt:
      `${cutoutStyle} Simpe, a towering African holy warrior, shaved head, ritual scars, powerful build, obsidian and aged bronze armor with a lion motif, ` +
      "massive double-headed battle axe, weathered confident grin, earth-toned cloth and gold accents."
  },
  {
    id: "char-william",
    group: "characters",
    size: "1024x1536",
    prompt:
      `${cutoutStyle} William, a European paladin of the holy blood, golden-brown hair, noble weary expression, ivory and antique-gold full plate armor with sun-cross motifs, ` +
      "longsword in right hand, tall kite shield, white mantle, disciplined heroic stance."
  },
  {
    id: "char-asura",
    group: "characters",
    size: "1024x1536",
    prompt:
      `${cutoutStyle} Asura, a half-demon warrior with dark bronze skin, wild white hair, subtle crimson eyes, black lacquered samurai-inspired armor, ` +
      "crimson sash and demonic oni ornament, twin curved blades, dangerous but noble stance."
  },
  {
    id: "enemy-bone-knight",
    group: "enemies",
    size: "1024x1536",
    prompt:
      `${cutoutStyle} A cursed skeletal knight, jagged blackened plate armor, exposed ivory ribs and burning eye sockets, torn crimson tabard, ` +
      "chipped ancient longsword, rusted tower shield, aggressive hunched stance."
  },
  {
    id: "enemy-gargoyle",
    group: "enemies",
    size: "1024x1536",
    prompt:
      `${cutoutStyle} A living Gothic gargoyle made of dark weathered stone, horned demonic face, spread bat wings, clawed stone fists, ` +
      "glowing ember eyes, cracks leaking molten red light, crouched ready to leap."
  },
  {
    id: "enemy-wraith",
    group: "enemies",
    size: "1024x1536",
    prompt:
      `${cutoutStyle} A floating banshee wraith, gaunt pale spirit face, long black lace burial gown fading into smoke, skeletal hands, ` +
      "cold blue soul fire, mourning veil, sorrowful yet predatory pose."
  },
  {
    id: "boss-ice-apostle",
    group: "enemies",
    size: "1024x1536",
    prompt:
      `${cutoutStyle} The Ice Apostle, a towering frozen revenant high priest in blue-black ornate armor, crown of black icicles, glowing white eyes, ` +
      "long crystal trident, frost halo and shards, regal boss presence, cold mist."
  },
  {
    id: "boss-fire-apostle",
    group: "enemies",
    size: "1024x1536",
    prompt:
      `${cutoutStyle} The Fire Apostle, a horned molten demon bishop, massive muscular silhouette in obsidian armor cracked with lava, ` +
      "crown of flames, burning censer-flail, violent orange rim light, menacing boss stance."
  },
  {
    id: "boss-william",
    group: "enemies",
    size: "1024x1536",
    prompt:
      `${cutoutStyle} A fallen holy paladin boss, once noble ivory-and-gold armor now corrupted by black tendrils and crimson runes, ` +
      "face hidden behind a cracked sun-cross helm, broken longsword, no shield, sorrowful tragic menace, dark aura."
  },
  {
    id: "boss-dracula",
    group: "enemies",
    size: "1024x1536",
    prompt:
      `${cutoutStyle} Dracula, the vampire king, tall regal figure, long black hair, pale aristocratic face, black and gold ceremonial armor under a vast crimson cape, ` +
      "long rapier-like sword, subtle bat-wing silhouette, overpowering calm menace, red moonlight."
  },
  {
    id: "castle-map",
    group: "ui",
    size: "1024x1536",
    prompt:
      `${style} A vertical illustrated cutaway map of a five-level Gothic vampire castle, isometric bird's-eye view, towers, flooded dungeon, clocktower, library, throne hall, ` +
      "stone chambers connected by narrow corridors, rivers of deep blue shadow and crimson torchlight, dark slate background with antique-gold cartography ink, " +
      "ornate compass rose and border, no labels, no letters, no people."
  }
];

const args = new Map(
  process.argv.slice(2).map((argument) => {
    const [name, value = "true"] = argument.replace(/^--/, "").split("=");
    return [name, value];
  })
);

const group = args.get("group");
const only = args.get("only");
const force = args.get("force") === "true";
const concurrency = Number(args.get("concurrency") || 2);

const selected = jobs.filter(
  (job) => (!group || job.group === group) && (!only || job.id === only)
);

if (selected.length === 0) {
  console.error("No matching asset jobs.");
  process.exit(1);
}

await fs.mkdir(outputDir, { recursive: true });

async function generate(job) {
  const target = path.join(outputDir, `${job.id}.png`);
  try {
    if (!force && (await fs.stat(target)).size > 1024) {
      console.log(`skip ${job.id}`);
      return;
    }
  } catch {}

  for (let attempt = 1; attempt <= 3; attempt++) {
    try {
      console.log(`start ${job.id} attempt ${attempt}`);
      const started = Date.now();
      const response = await fetch(endpoint, {
        method: "POST",
        headers: {
          Authorization: "Bearer magpie",
          "x-openai-actor-authorization": "magpie",
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          model,
          prompt: job.prompt,
          size: job.size,
          quality: "high",
          n: 1,
          output_format: "png"
        }),
        signal: AbortSignal.timeout(600000)
      });

      if (!response.ok) {
        const body = await response.text();
        throw new Error(`HTTP ${response.status}: ${body.slice(0, 500)}`);
      }

      const payload = await response.json();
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
          throw new Error(`Image download failed: ${imageResponse.status}`);
        }
        bytes = Buffer.from(await imageResponse.arrayBuffer());
      } else {
        throw new Error("Image response had neither b64_json nor url.");
      }

      await fs.writeFile(target, bytes);
      console.log(
        `done ${job.id} ${(bytes.length / 1024 / 1024).toFixed(2)}MB ${(
          (Date.now() - started) /
          1000
        ).toFixed(1)}s`
      );
      return;
    } catch (error) {
      console.error(`fail ${job.id} attempt ${attempt}: ${error.message}`);
      if (attempt === 3) {
        console.error(`FAILED ${job.id}`);
        return;
      }
      await new Promise((resolve) => setTimeout(resolve, 2500 * attempt));
    }
  }
}

let cursor = 0;
async function worker() {
  while (cursor < selected.length) {
    const job = selected[cursor++];
    await generate(job);
  }
}

await Promise.all(
  Array.from({ length: Math.max(1, Math.min(concurrency, selected.length)) }, worker)
);
console.log("batch complete");
