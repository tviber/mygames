from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[2]
FIGHTER_DIR = ROOT / "original" / "fighter"
ATLAS_DIR = ROOT / "original" / "mappic"
REFERENCE_DIR = ROOT / "analysis" / "godot-art-work" / "references"
ENEMY_REFERENCE_DIR = REFERENCE_DIR / "enemies"
TILE_REFERENCE_DIR = REFERENCE_DIR / "tiles"

MAGENTA = (255, 0, 255, 255)

ENEMY_SOURCES = {
    "bone-knight": {
        "source": 13,
        "frame": 1,
        "design": (
            "the original game's extremely emaciated skeletal soldier: small bare skull "
            "under a narrow conical blue helmet, exposed ribcage and spine, stick-thin bone "
            "limbs, blue segmented shoulder and hip armor, ragged blue sash, wielding a long "
            "dark polearm with a pale curved blade and a pale cyan slash arc; keep the lanky "
            "skeleton silhouette and do not bulk it into a plated knight"
        ),
    },
    "gargoyle": {
        "source": 62,
        "frame": 1,
        "box": [48, 0, 94, 56],
        "design": (
            "the original game's broad green armored beast-sentinel: squat reptilian stance, "
            "two large crimson horns sweeping back from the head and shoulders, pale green "
            "luminous chest core, layered moss-green armor plates, oversized clawed forearms, "
            "heavy feet, jagged back plates and crackling cyan lightning; no bat wings, no "
            "beak and no human knight anatomy"
        ),
    },
    "wraith": {
        "source": 53,
        "frame": 1,
        "design": (
            "the original game's headless crimson mourner: a tall blood-red hood and mantle "
            "over a pale blue skeletal torso with exposed ribs and a neck stump, long dark "
            "ragged burial robe and floating torn hem, one outstretched spectral arm holding "
            "its own small pale-blue severed head; keep the main body clearly headless"
        ),
    },
    "mirror-knight": {
        "source": 33,
        "frame": 1,
        "box": [42, 0, 84, 35],
        "design": (
            "the original game's crouched masked flame assassin: narrow black horned mask "
            "with red eye slits, magenta face and chest, dark purple-green segmented "
            "bodysuit, oversized clawed gauntlets, and exactly one long straight sword "
            "wreathed in orange-red fire; no paired blades, no cape and no mirror armor"
        ),
    },
    "ember-gargoyle": {
        "source": 30,
        "frame": 1,
        "design": (
            "the original game's upright flame spirit: a towering humanoid made entirely of "
            "layered red, orange and yellow fire, crown-like flame spikes, broad shoulders, "
            "heavy clawed hands and two flame legs; no armor, wings, stone or weapon"
        ),
    },
    "abyss-wraith": {
        "source": 55,
        "frame": 1,
        "design": (
            "the original game's hooded abyss sorcerer: a tall floating figure in a black "
            "and violet layered robe with lavender trim, deep hood with two tiny glowing red "
            "eyes, skeletal hands, tattered hem and a crooked dark staff topped with a "
            "star-shaped blue crystal; no wings and no icy body"
        ),
    },
    "boss-bone-sentinel": {
        "source": 56,
        "frame": 1,
        "design": (
            "the original game's ancient skeletal reaper boss: hunched skull and ribcage, "
            "long tattered olive grave robe, enormous curved purple-black scythe with a "
            "bright pale blade and a wide sweeping attack stance"
        ),
    },
    "boss-ice-apostle": {
        "source": 25,
        "frame": 1,
        "design": (
            "the original game's slender crystalline ice spirit: masked feminine face, six "
            "tall translucent blue crystal wing-petals, luminous cyan core, segmented icy "
            "body, ribbon-like dangling legs in a ring and a small floating snowflake rune; "
            "no robe, no scepter and no human priestess anatomy"
        ),
    },
    "boss-fire-apostle": {
        "source": 34,
        "frame": 1,
        "design": (
            "the original game's horned flame apostle: tall scarlet core and face, "
            "crown-like flame horns, heavy shoulders, glowing yellow-orange robe and flame "
            "legs, one clawed arm extended; keep the exact ceremonial flame giant anatomy"
        ),
    },
    "boss-william": {
        "source": 57,
        "frame": 1,
        "design": (
            "the original game's pale-blue-haired fallen knight: long silver-blue hair "
            "falling around a pale face, dark blue-violet layered plate armor, long tattered "
            "royal-blue cape, and a single glowing pale-blue sword; no helmet, no shield and "
            "no mask"
        ),
    },
    "boss-dracula": {
        "source": 74,
        "frame": 1,
        "design": (
            "the original game's immense bat-winged devil king: tall crown-like horns, "
            "many angular black-red bat wings, crimson armored torso, long black clawed "
            "limbs, segmented tail and pointed ears; preserve the exact monstrous silhouette "
            "instead of turning him into a human nobleman"
        ),
    },
}

TILE_DESCRIPTIONS = {
    1: (
        "cool ivory and blue castle-gate masonry: pale stone walls, floors, arches, "
        "gatehouse ornaments, braziers, columns and doorway pieces"
    ),
    2: (
        "warm bronze clocktower and royal interior set: brass mechanisms, stone stairs, "
        "ivory columns, crimson carpet, banners, cages, thrones and ornate wall pieces"
    ),
    3: (
        "pale limestone catacomb and royal-library set: crypt floors, ribbed vaults, "
        "water channels, bookshelves, tables, candles, statues, carpets and door frames"
    ),
    4: (
        "classic castle dungeon set: gray brick floors and walls, stairs, pillars, "
        "iron gates, doors, pits, windows and small dungeon props"
    ),
    5: (
        "elegant lavender portrait-gallery set: marble floors, purple stone walls, "
        "arched windows, carved statues, mirrors, paintings and ceremonial dais pieces"
    ),
}


def frame_boxes(image: Image.Image) -> list[tuple[int, int, int, int]]:
    alpha = np.asarray(image.getchannel("A"))
    occupied = np.where(alpha.max(axis=0) > 10)[0]
    if len(occupied) == 0:
        return []
    runs: list[tuple[int, int]] = []
    start = previous = int(occupied[0])
    for raw_column in occupied[1:]:
        column = int(raw_column)
        if column > previous + 1:
            runs.append((start, previous))
            start = column
        previous = column
    runs.append((start, previous))

    boxes = []
    full_bbox = image.getbbox() or (0, 0, image.width, image.height)
    for left, right in runs:
        crop = image.crop((left, 0, right + 1, image.height))
        bbox = crop.getbbox()
        if bbox is None:
            continue
        boxes.append(
            (
                left + bbox[0],
                full_bbox[1] + bbox[1],
                left + bbox[2],
                full_bbox[1] + bbox[3],
            )
        )
    return boxes


def make_enemy_reference(enemy_id: str, config: dict) -> Image.Image:
    source = Image.open(FIGHTER_DIR / f"{config['source']}.png").convert("RGBA")
    if "box" in config:
        subject = source.crop(tuple(config["box"]))
    else:
        boxes = frame_boxes(source)
        if not boxes:
            raise ValueError(f"fighter {config['source']}.png has no visible frame")
        frame_index = min(int(config["frame"]), len(boxes) - 1)
        subject = source.crop(boxes[frame_index])
    bbox = subject.getbbox()
    if bbox is not None:
        subject = subject.crop(bbox)

    canvas = Image.new("RGBA", (1024, 1024), MAGENTA)
    scale = min(860 / subject.width, 860 / subject.height)
    resized = subject.resize(
        (
            max(1, round(subject.width * scale)),
            max(1, round(subject.height * scale)),
        ),
        Image.Resampling.NEAREST,
    )
    canvas.alpha_composite(
        resized,
        ((1024 - resized.width) // 2, (1024 - resized.height) // 2),
    )
    return canvas


def make_tile_reference(atlas_id: int, half: str) -> Image.Image:
    atlas = Image.open(ATLAS_DIR / f"{atlas_id}.png").convert("RGBA")
    start_row = 0 if half == "top" else 8
    canvas = Image.new("RGBA", (1024, 1024), MAGENTA)
    for row in range(8):
        for column in range(8):
            source_y = (start_row + row) * 16
            if source_y >= atlas.height:
                continue
            source_box = (
                column * 16,
                source_y,
                column * 16 + 16,
                min(source_y + 16, atlas.height),
            )
            tile = atlas.crop(source_box)
            if tile.height < 16:
                padded = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
                padded.alpha_composite(tile, (0, 0))
                tile = padded
            tile = tile.resize((128, 128), Image.Resampling.NEAREST)
            canvas.alpha_composite(tile, (column * 128, row * 128))
    return canvas


def make_contact_sheet(paths: list[tuple[str, Path]], target: Path) -> None:
    cell = 280
    columns = 4
    rows = (len(paths) + columns - 1) // columns
    sheet = Image.new("RGB", (cell * columns, cell * rows), (30, 32, 38))
    draw = ImageDraw.Draw(sheet)
    for index, (label, path) in enumerate(paths):
        image = Image.open(path).convert("RGB")
        image.thumbnail((cell - 20, cell - 42), Image.Resampling.LANCZOS)
        x = (index % columns) * cell
        y = (index // columns) * cell
        sheet.paste(image, (x + (cell - image.width) // 2, y + 30))
        draw.text((x + 8, y + 7), label, fill=(255, 255, 255))
    sheet.save(target)


def main() -> None:
    ENEMY_REFERENCE_DIR.mkdir(parents=True, exist_ok=True)
    TILE_REFERENCE_DIR.mkdir(parents=True, exist_ok=True)

    enemy_manifest = {}
    enemy_paths = []
    for enemy_id, config in ENEMY_SOURCES.items():
        image = make_enemy_reference(enemy_id, config)
        path = ENEMY_REFERENCE_DIR / f"{enemy_id}.png"
        image.save(path)
        enemy_manifest[enemy_id] = {
            "reference": str(path.relative_to(ROOT)),
            "source": f"original/fighter/{config['source']}.png",
            "frame": config["frame"],
            "design": config["design"],
        }
        enemy_paths.append((enemy_id, path))

    tile_manifest = {}
    tile_paths = []
    for atlas_id in range(1, 6):
        for half in ("top", "bottom"):
            image = make_tile_reference(atlas_id, half)
            path = TILE_REFERENCE_DIR / f"atlas-{atlas_id}-{half}.png"
            image.save(path)
            key = f"atlas-{atlas_id}-{half}"
            tile_manifest[key] = {
                "reference": str(path.relative_to(ROOT)),
                "atlas_id": atlas_id,
                "start_row": 0 if half == "top" else 8,
                "description": TILE_DESCRIPTIONS[atlas_id],
            }
            tile_paths.append((key, path))

    REFERENCE_DIR.mkdir(parents=True, exist_ok=True)
    (REFERENCE_DIR / "manifest.json").write_text(
        json.dumps(
            {"enemies": enemy_manifest, "tiles": tile_manifest},
            ensure_ascii=False,
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )
    make_contact_sheet(enemy_paths, REFERENCE_DIR / "enemy-references.png")
    make_contact_sheet(tile_paths, REFERENCE_DIR / "tile-references.png")
    print(
        f"Built {len(enemy_manifest)} enemy references and "
        f"{len(tile_manifest)} tileset references."
    )


if __name__ == "__main__":
    main()
