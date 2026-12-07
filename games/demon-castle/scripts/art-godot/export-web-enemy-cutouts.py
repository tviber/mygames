from __future__ import annotations

from pathlib import Path

from PIL import Image


ROOT = Path(__file__).resolve().parents[2]
SOURCE_DIR = ROOT / "godot" / "assets" / "enemies"
OUTPUT_DIR = ROOT / "public" / "assets" / "cutouts"
CANVAS = 768
SUBJECT_BOX = 690

ENEMIES = {
    "bone-knight": "enemy-bone-knight.webp",
    "gargoyle": "enemy-gargoyle.webp",
    "wraith": "enemy-wraith.webp",
    "mirror-knight": "enemy-mirror-knight.webp",
    "ember-gargoyle": "enemy-ember-gargoyle.webp",
    "abyss-wraith": "enemy-abyss-wraith.webp",
    "boss-bone-sentinel": "boss-bone-sentinel.webp",
    "boss-ice-apostle": "boss-ice-apostle.webp",
    "boss-fire-apostle": "boss-fire-apostle.webp",
    "boss-william": "boss-william.webp",
    "boss-dracula": "boss-dracula.webp",
}


def export_cutout(enemy_id: str, filename: str) -> None:
    image = Image.open(SOURCE_DIR / f"{enemy_id}.png").convert("RGBA")
    bbox = image.getchannel("A").getbbox()
    if bbox is None:
        raise ValueError(f"{enemy_id} has no opaque pixels")
    subject = image.crop(bbox)
    scale = min(SUBJECT_BOX / subject.width, SUBJECT_BOX / subject.height)
    subject = subject.resize(
        (max(1, round(subject.width * scale)), max(1, round(subject.height * scale))),
        Image.Resampling.LANCZOS,
    )
    canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    canvas.alpha_composite(
        subject,
        ((CANVAS - subject.width) // 2, (CANVAS - subject.height) // 2),
    )
    canvas.save(OUTPUT_DIR / filename, "WEBP", quality=92, method=6)


def main() -> None:
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    for enemy_id, filename in ENEMIES.items():
        export_cutout(enemy_id, filename)
        print(f"{enemy_id} -> {filename}")


if __name__ == "__main__":
    main()
