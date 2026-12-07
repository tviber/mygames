import fs from "node:fs/promises";
import path from "node:path";

const endpoint = "http://127.0.0.1:3425/v1/images/generations";
const model = "gptfree-pool/gpt-image-2.6-flare";
const rawDir = path.resolve("analysis/godot-art-work/raw");

const animeStyle =
  "High-resolution Japanese anime cel-shaded JRPG game illustration for a 2006 fantasy adventure remake, " +
  "bright cheerful colors, vivid sapphire, teal, honey gold, ivory, rose and crimson palette, clean confident ink outlines, " +
  "luminous hand-painted 2D game art, expressive faces, adventurous and friendly mood, 80% modern anime RPG and 20% classic 2000s JRPG charm, " +
  "not photorealistic, not gothic horror, not grimdark, no grime, no muted colors, no text, no logo, no watermark, no UI.";

const cutoutBase =
  "Single isolated full-body character illustration, three-quarter view facing left, entire figure from hair to boots and all weapon extremities fully visible, " +
  "generous clean margin on every side, perfectly centered at a consistent scale, feet near the bottom of the image. " +
  "Perfectly flat uniform solid magenta #ff00ff background covering every pixel around the character, no gradient, no texture, no floor, no cast shadow, " +
  "no scenery, no frame, no border, no text, no watermark. Crisp clean silhouette with no magenta spill on the character.";

const animationBase =
  "An animated GIF containing exactly 8 sequential full-canvas animation frames played one at a time, " +
  "NOT a sprite sheet, NOT a grid, NOT a filmstrip, NOT a collage, and no frame numbers. " +
  "Every frame shows the same single character with identical face, hair, costume, colors, body proportions and scale, framed identically, full body, " +
  "three-quarter view facing left, entire body and weapon visible with generous margin and feet on the same baseline. " +
  "Sequence requirement: frame 0 and frame 1 are a subtle idle breathing loop; frame 2 begins the attack lunge, frames 3, 4 and 5 continue a clear readable weapon swing; " +
  "frame 6 and frame 7 are a confident victory pose. " +
  "Perfectly flat uniform solid magenta #ff00ff background in every frame, no gradient, no shadow, no floor, no scenery, no border, no labels, no text, no watermark. " +
  "Clean high-resolution Japanese anime cel-shaded 2D game animation, bright saturated colors, clean dark outlines, polished in-between motion.";

const characterDesigns = {
  kong:
    "Kong, the earnest young male hero, about 20 years old, East Asian fantasy adventurer, messy jet-black hair with a red headband, warm brown eyes, " +
    "bright blue sleeveless adventurer tunic with ivory trim, supple brown leather belt and boots, long red scarf flowing behind him, " +
    "a clean silver longsword in his right hand. The heroic original 2006 box-art swordsman, cheerful and determined, NOT silver-haired, NOT dark armored.",
  helen:
    "Helen, a calm young female mage, long flowing silver hair, clear blue-violet eyes, gentle confident expression, " +
    "elegant layered violet and sky-blue dress with white lace and small gold star ornaments, short violet capelet, " +
    "a tall crystal-and-star staff topped with a luminous blue crystal. Graceful classic JRPG heroine.",
  william:
    "William, a noble young male paladin, short golden-blond hair, steady blue eyes, " +
    "polished ivory-white and royal-blue cleric-knight armor with gold sun-cross trim, white mantle, " +
    "a silver longsword and a round blue-and-ivory kite shield bearing a golden sun emblem. Heroic, kind and disciplined.",
  simpe:
    "Simpe, a powerful dark-skinned male tribal warrior, short cropped black hair, striking red eyes, confident grin, " +
    "muscular build, ornate teal and gold tribal armor with turquoise beads and warm bronze plates, " +
    "carrying an enormous ceremonial double-headed battle axe. Proud, warm and battle-ready.",
  barbara:
    "Barbara, a warm blonde female priestess, wavy shoulder-length golden hair, bright blue eyes, a genuinely kind smile, " +
    "white and blue priestess robes with gold trim under a flowing pink-magenta cape, " +
    "an elegant white staff crowned with a large white lily and soft golden sparkles. Gentle, hopeful and inviting.",
  asura:
    "Asura, a young male half-demon swordsman, spiky vivid cobalt-blue hair, intense crimson-red eyes, " +
    "dark indigo long coat over lacquered navy-and-black demonic light armor with red cord accents, " +
    "twin curved silver-and-crimson blades held in a ready stance. Agile, dangerous but noble, anime antihero energy.",
};

const backgroundBase =
  "Bright polished Japanese anime JRPG battle stage background, wide 16:9 side-view game art, hand-painted high-resolution 2D illustration, " +
  "clear focal depth, inviting saturated colors, clean readable shapes, broad open floor across the lower third for turn-based combat, " +
  "no people, no characters, no creatures, no UI, no text, no logo, no watermark. " +
  "Adventurous fantasy atmosphere, not oppressive black, not photorealistic, not gothic grimdark.";

const portraitBase =
  "Single character bust portrait, waist-up composition, facing three-quarter toward the left while calmly looking toward the viewer, " +
  "head and shoulders fully visible with generous margin, perfectly centered, " +
  "perfectly flat uniform solid magenta #ff00ff background, no shadow, no frame, no scenery, no text, no watermark, no UI. " +
  "High-resolution Japanese anime cel-shaded JRPG character portrait, clean ink outlines, vivid luminous colors, friendly bright 2006 adventure-game charm, " +
  "matching the supplied character design exactly.";

const enemyBase =
  "Single full-body anime JRPG enemy monster illustration, three-quarter view facing left, complete creature and all extremities visible, " +
  "generous margin, centered, perfectly flat uniform solid magenta #ff00ff background, no floor, no shadow, no scenery, no frame, no text, no watermark. " +
  "High-resolution Japanese anime cel-shaded game art, vivid but slightly eerie original-game-inspired fantasy creature design, clear dark outlines, " +
  "strong readable silhouette, clean colors, not photorealistic, not grimdark.";

const jobs = [
  ...Object.entries(characterDesigns).flatMap(([id, design]) => [
    {
      id: `${id}-battle`,
      group: "character-animations",
      format: "gif",
      size: "1024x1024",
      file: `${id}-battle.gif`,
      prompt: `${animationBase} ${animeStyle} Character: ${design}`
    },
    {
      id: `${id}-portrait`,
      group: "portraits",
      format: "png",
      size: "1024x1024",
      file: `${id}-portrait.png`,
      prompt: `${portraitBase} Character: ${design} The portrait must clearly match the original 2006 game character identity.`
    }
  ]),
  {
    id: "gate",
    group: "backgrounds",
    format: "png",
    size: "1536x1024",
    file: "gate.png",
    prompt:
      `${backgroundBase} Area: the outer castle gate in cool blue rain. Pale ivory stone gatehouse and noble arches, ` +
      "soft cobalt rain veils, silver puddles, bright sapphire banners, wet flagstone courtyard glowing with cool daylight, " +
      "distant castle towers framed by pale clouds. Pale stone and blue-rain palette, elegant and adventurous."
  },
  {
    id: "catacomb",
    group: "backgrounds",
    format: "png",
    size: "1536x1024",
    file: "catacomb.png",
    prompt:
      `${backgroundBase} Area: a luminous flooded catacomb chapel. Bright turquoise shallow water, pale limestone ribbed vaults, ` +
      "teal crystal lanterns, white stone shrines, gentle reflections, emerald moss, small schools of glowing motes. " +
      "Luminous aqua and ivory palette, mysterious but beautiful, never pitch black."
  },
  {
    id: "clocktower",
    group: "backgrounds",
    format: "png",
    size: "1536x1024",
    file: "clocktower.png",
    prompt:
      `${backgroundBase} Area: a grand warm-gold clocktower interior. Huge polished brass gears, honey-bronze beams, ` +
      "sunlit amber glass, elegant pendulums, copper railings, floating golden dust, blue-sky glimpses through tall arched windows. " +
      "Warm gold and bronze palette with cheerful sky accents, majestic and inviting."
  },
  {
    id: "gallery",
    group: "backgrounds",
    format: "png",
    size: "1536x1024",
    file: "gallery.png",
    prompt:
      `${backgroundBase} Area: an elegant portrait gallery. Lavender marble arches, rose-pink carpet and curtains, ` +
      "ornate gilded picture frames, tall pastel mirrors and stained glass, fresh pink flowers in urns, soft daylight and gentle magic sparkles. " +
      "Lavender, rose and pearl palette, refined, luminous and friendly."
  },
  {
    id: "library",
    group: "backgrounds",
    format: "png",
    size: "1536x1024",
    file: "library.png",
    prompt:
      `${backgroundBase} Area: a sunlit royal library. Honey-oak bookshelves, tall teal-and-sky-blue windows, ` +
      "warm golden sunbeams, emerald reading lamps, cerulean upholstered chairs, pale marble floor, floating dust motes sparkle like stars. " +
      "Honey wood, teal and gold palette, tranquil, bright and scholarly."
  },
  {
    id: "throne",
    group: "backgrounds",
    format: "png",
    size: "1536x1024",
    file: "throne.png",
    prompt:
      `${backgroundBase} Area: the royal throne hall. Rich crimson velvet carpet and banners, gleaming gold columns and filigree, ` +
      "a majestic gilded throne, tall arched windows with rose light, warm chandeliers, crimson moonlight softened by golden sparkles, " +
      "clear open marble floor. Royal crimson and gold palette, grand and dramatic but richly illuminated, not black or oppressive."
  },
  {
    id: "bone-knight",
    group: "enemies",
    format: "png",
    size: "1024x1024",
    file: "bone-knight.png",
    prompt:
      `${enemyBase} Bone Knight: a cursed skeletal knight in tarnished silver-blue plate armor, bleached skull visible inside a horned helm, ` +
      "blue-violet tattered tabard, round rusted shield, chipped broadsword, glowing icy blue eye sockets, aggressive but readable stance."
  },
  {
    id: "gargoyle",
    group: "enemies",
    format: "png",
    size: "1024x1024",
    file: "gargoyle.png",
    prompt:
      `${enemyBase} Gargoyle: a living stone gargoyle with slate-gray hide, broad bat wings, curved ivory horns, taloned fists, ` +
      "teal crystal cracks and warm ember-orange eyes, crouched to leap. Neutral stone-and-teal palette suitable for recoloring."
  },
  {
    id: "wraith",
    group: "enemies",
    format: "png",
    size: "1024x1024",
    file: "wraith.png",
    prompt:
      `${enemyBase} Wraith: a sorrowful floating spirit with a pale serene face, long aqua-white burial robes fading into luminous mist, ` +
      "silver mourning veil, spectral blue hands, cold cyan soul flame, elegant hovering pose. Eerie but beautifully drawn, not gory."
  },
  {
    id: "boss-bone-sentinel",
    group: "enemies",
    format: "png",
    size: "1024x1024",
    file: "boss-bone-sentinel.png",
    prompt:
      `${enemyBase} Boss Bone Sentinel: an enormous ancient skeletal guardian in ivory bone and antique-gold ceremonial armor, ` +
      "glowing emerald eye sockets, huge crescent-bladed halberd, cracked funerary shield, floating bone fragments, imposing boss silhouette."
  },
  {
    id: "boss-ice-apostle",
    group: "enemies",
    format: "png",
    size: "1024x1024",
    file: "boss-ice-apostle.png",
    prompt:
      `${enemyBase} Boss Ice Apostle: a regal frozen high priest in ornate sapphire-blue and silver-white vestments, ` +
      "crown of translucent icicles, pale glowing eyes, long crystal scepter, floating snowflake halo, calm commanding boss pose. " +
      "Luminous ice-blue palette with pearl and silver highlights."
  },
  {
    id: "boss-fire-apostle",
    group: "enemies",
    format: "png",
    size: "1024x1024",
    file: "boss-fire-apostle.png",
    prompt:
      `${enemyBase} Boss Fire Apostle: a powerful horned demon bishop in crimson-and-gold ceremonial armor, ` +
      "burning halo of orange flames, molten gold censer-flail, glowing yellow eyes, flowing scarlet vestments, fierce boss stance. " +
      "Vivid crimson, orange and gold palette; bright and intense, not murky."
  },
  {
    id: "boss-william",
    group: "enemies",
    format: "png",
    size: "1024x1024",
    file: "boss-william.png",
    prompt:
      `${enemyBase} Boss William: a fallen paladin resembling a blond young knight, ivory-white and sapphire-blue armor possessed by violet shadow magic, ` +
      "gold sun-cross motifs now glowing magenta-violet, torn white mantle, longsword and round shield, sorrowful glowing eyes beneath a cracked helm. " +
      "Tragic but still colorful and anime-styled, not gory."
  },
  {
    id: "boss-dracula",
    group: "enemies",
    format: "png",
    size: "1024x1024",
    file: "boss-dracula.png",
    prompt:
      `${enemyBase} Boss Dracula: the vampire king, an elegant tall aristocrat with long black hair, pale refined face and crimson eyes, ` +
      "black-and-gold ceremonial armor beneath a vast royal crimson cape, ornate gold crown, long elegant sword, swirl of crimson bats and rose petals. " +
      "Regal, charismatic final-boss presence, vivid and dramatic but not horrifying."
  },
  {
    id: "key-art",
    group: "key-art",
    format: "png",
    size: "1536x1024",
    file: "key-art.png",
    prompt:
      "Bright Japanese anime JRPG key art, cinematic wide composition, high-resolution hand-painted 2D fantasy adventure illustration, " +
      "Kong the young black-haired swordsman in a blue sleeveless tunic with a flowing red scarf and longsword, and Helen the silver-haired mage " +
      "in a violet-and-blue layered dress holding a crystal star staff, standing together on a flowered cliff path before an immense fairy-tale vampire castle " +
      "under a huge luminous crimson moon. Adventurous, friendly, hopeful and colorful; sapphire magic and warm gold sunrise, pink clouds, fireflies, " +
      "heroic 2006 JRPG remake mood, modern high-resolution anime finish, clean outlines, luminous cel shading, no text, no logo, no watermark, no UI. " +
      "Characters fully visible with comfortable margins, castle majestic rather than oppressive, vivid not photorealistic."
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
const concurrency = Math.max(1, Math.min(4, Number(args.get("concurrency") || 2)));

const selected = jobs.filter(
  (job) => (!group || job.group === group) && (!only || job.id === only)
);

if (selected.length === 0) {
  console.error("No matching art jobs.");
  process.exit(1);
}

await fs.mkdir(rawDir, { recursive: true });

async function hasUsableFile(target) {
  try {
    return (await fs.stat(target)).size > 1024;
  } catch {
    return false;
  }
}

async function generate(job) {
  const target = path.join(rawDir, job.file);
  if (!force && (await hasUsableFile(target))) {
    console.log(`skip ${job.id}`);
    return true;
  }

  for (let attempt = 1; attempt <= 4; attempt++) {
    try {
      console.log(`start ${job.id} (${job.format}) attempt ${attempt}`);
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
          output_format: job.format
        }),
        signal: AbortSignal.timeout(900000)
      });

      if (!response.ok) {
        const body = await response.text();
        throw new Error(`HTTP ${response.status}: ${body.slice(0, 700)}`);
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
          throw new Error(`Image download failed: HTTP ${imageResponse.status}`);
        }
        bytes = Buffer.from(await imageResponse.arrayBuffer());
      } else {
        throw new Error("Image response had neither b64_json nor url.");
      }

      if (bytes.length < 1024) {
        throw new Error(`Suspiciously small image payload: ${bytes.length} bytes`);
      }

      await fs.writeFile(target, bytes);
      console.log(
        `done ${job.id} ${(bytes.length / 1024 / 1024).toFixed(2)}MB ${(
          (Date.now() - started) /
          1000
        ).toFixed(1)}s`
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
const results = [];
async function worker() {
  while (cursor < selected.length) {
    const index = cursor++;
    results[index] = await generate(selected[index]);
  }
}

console.log(`Generating ${selected.length} job(s), concurrency ${concurrency}.`);
await Promise.all(Array.from({ length: Math.min(concurrency, selected.length) }, worker));
const failures = selected.filter((_, index) => !results[index]).map((job) => job.id);
console.log(failures.length ? `Failed jobs: ${failures.join(", ")}` : "All jobs complete.");
if (failures.length) {
  process.exitCode = 2;
}
