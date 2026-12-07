from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont


ROOT = Path(__file__).resolve().parents[2]
CHARACTERS = ROOT / "godot" / "assets" / "characters"
BACKGROUNDS = ROOT / "godot" / "assets" / "backgrounds"
ENEMIES = ROOT / "godot" / "assets" / "enemies"
UI = ROOT / "godot" / "assets" / "ui"
PREVIEW = ROOT / "analysis" / "godot-art-preview.png"
REPORT = ROOT / "analysis" / "godot-art-work" / "validation-report.json"

CHARACTER_IDS = ["kong", "helen", "william", "simpe", "barbara", "asura"]
BACKGROUND_IDS = ["gate", "catacomb", "clocktower", "gallery", "library", "throne"]
ENEMY_IDS = [
    "bone-knight",
    "gargoyle",
    "wraith",
    "boss-bone-sentinel",
    "boss-ice-apostle",
    "boss-fire-apostle",
    "boss-william",
    "boss-dracula",
]

COLORS = {
    "paper": (247, 243, 234, 255),
    "ink": (46, 39, 52, 255),
    "muted": (104, 94, 112, 255),
    "line": (215, 203, 218, 255),
    "shadow": (231, 222, 230, 255),
    "accent": (210, 64, 104, 255),
    "white": (255, 255, 255, 255),
}


def font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    candidates = [
        Path("C:/Windows/Fonts/segoeuib.ttf" if bold else "C:/Windows/Fonts/segoeui.ttf"),
        Path("C:/Windows/Fonts/arialbd.ttf" if bold else "C:/Windows/Fonts/arial.ttf"),
    ]
    for candidate in candidates:
        if candidate.exists():
            return ImageFont.truetype(str(candidate), size)
    return ImageFont.load_default()


def checkerboard(size: tuple[int, int], cell: int = 20) -> Image.Image:
    image = Image.new("RGBA", size, (251, 249, 252, 255))
    draw = ImageDraw.Draw(image)
    for y in range(0, size[1], cell):
        for x in range(0, size[0], cell):
            if (x // cell + y // cell) % 2:
                draw.rectangle(
                    (x, y, min(size[0], x + cell), min(size[1], y + cell)),
                    fill=(235, 231, 239, 255),
                )
    return image


def fit_image(image: Image.Image, box: tuple[int, int]) -> Image.Image:
    scale = min(box[0] / image.width, box[1] / image.height)
    return image.resize(
        (max(1, round(image.width * scale)), max(1, round(image.height * scale))),
        Image.Resampling.LANCZOS,
    )


def paste_asset(
    canvas: Image.Image,
    image: Image.Image,
    xy: tuple[int, int],
    box: tuple[int, int],
    transparent: bool,
) -> tuple[int, int, int, int]:
    thumbnail = fit_image(image, box)
    x, y = xy
    width, height = thumbnail.size
    if transparent:
        panel = checkerboard((width, height))
        panel.alpha_composite(thumbnail if thumbnail.mode == "RGBA" else thumbnail.convert("RGBA"))
    else:
        panel = thumbnail.convert("RGBA")
    canvas.alpha_composite(panel, (x, y))
    return x, y, x + width, y + height


def image_stats(path: Path, expected_size: tuple[int, int], transparent: bool) -> dict:
    result: dict[str, object] = {
        "path": str(path.relative_to(ROOT)).replace("\\", "/"),
        "exists": path.exists(),
        "expected_size": list(expected_size),
        "transparent": transparent,
    }
    if not path.exists():
        result["ok"] = False
        result["error"] = "missing"
        return result

    with Image.open(path) as image:
        result["size"] = list(image.size)
        result["mode"] = image.mode
        size_ok = image.size == expected_size
        if transparent:
            rgba = image.convert("RGBA")
            alpha = np.asarray(rgba.getchannel("A"))
            rgb = np.asarray(rgba)[:, :, :3].astype(np.int16)
            red, green, blue = (rgb[:, :, index] for index in range(3))
            magenta = (
                (red > 195)
                & (blue > 195)
                & (green < 90)
                & (np.abs(red - blue) < 55)
                & (alpha > 24)
            )
            content_ok = bool((alpha > 16).sum() > image.width * image.height * 0.02)
            corners_clear = all(
                int(alpha[y, x]) == 0
                for x, y in [
                    (0, 0),
                    (image.width - 1, 0),
                    (0, image.height - 1),
                    (image.width - 1, image.height - 1),
                ]
            )
            result["alpha_transparent_fraction"] = round(float(np.mean(alpha == 0)), 4)
            result["magenta_fringe_pixels"] = int(magenta.sum())
            result["corners_clear"] = corners_clear
            result["content_ok"] = content_ok
        else:
            size_ok = size_ok and image.mode in {"RGB", "RGBA"}
            content_ok = True
            corners_clear = True
        result["size_ok"] = size_ok
        result["ok"] = bool(size_ok and content_ok and corners_clear)
    return result


def validate() -> dict:
    checks: dict[str, dict] = {}
    for character_id in CHARACTER_IDS:
        checks[f"character:{character_id}:battle_sheet"] = image_stats(
            CHARACTERS / character_id / "battle_sheet.png", (4096, 512), True
        )
        checks[f"character:{character_id}:portrait"] = image_stats(
            CHARACTERS / character_id / "portrait.png", (512, 512), True
        )
    for background_id in BACKGROUND_IDS:
        checks[f"background:{background_id}"] = image_stats(
            BACKGROUNDS / f"{background_id}.png", (1920, 1080), False
        )
    for enemy_id in ENEMY_IDS:
        checks[f"enemy:{enemy_id}"] = image_stats(
            ENEMIES / f"{enemy_id}.png", (768, 768), True
        )
    checks["ui:key-art"] = image_stats(UI / "key-art.png", (1920, 1080), False)

    expected_manifest = {
        character_id: {
            "sheet": f"res://assets/characters/{character_id}/battle_sheet.png",
            "frame_width": 512,
            "frame_height": 512,
            "idle": [0, 1],
            "attack": [2, 3, 4, 5],
            "victory": [6, 7],
            "fps": 9,
        }
        for character_id in CHARACTER_IDS
    }
    manifest_path = CHARACTERS / "animations.json"
    manifest_ok = False
    manifest_error = None
    if manifest_path.exists():
        try:
            manifest_ok = json.loads(manifest_path.read_text(encoding="utf-8")) == expected_manifest
        except Exception as error:
            manifest_error = str(error)
    else:
        manifest_error = "missing"
    checks["characters:animations.json"] = {
        "path": str(manifest_path.relative_to(ROOT)).replace("\\", "/"),
        "exists": manifest_path.exists(),
        "ok": manifest_ok,
        "error": manifest_error,
    }
    return checks


def draw_section(
    canvas: Image.Image,
    draw: ImageDraw.ImageDraw,
    title: str,
    y: int,
) -> int:
    draw.rectangle((50, y, 2750, y + 2), fill=COLORS["line"])
    draw.text((50, y + 14), title, font=font(38, bold=True), fill=COLORS["ink"])
    return y + 72


def build_contact_sheet() -> None:
    width = 2800
    canvas = Image.new("RGBA", (width, 5400), COLORS["paper"])
    draw = ImageDraw.Draw(canvas)

    draw.text((50, 34), "DemonCastle — Bright Anime JRPG Art Contact Sheet", font=font(52, bold=True), fill=COLORS["ink"])
    draw.text(
        (50, 98),
        "Original 2006 character identities • high-resolution cel-shaded remake • magenta-keyed cutouts",
        font=font(25),
        fill=COLORS["muted"],
    )

    y = 158
    y = draw_section(canvas, draw, "Playable characters — 8-frame battle sheets and portraits", y)
    for character_id in CHARACTER_IDS:
        row_top = y
        draw.text(
            (50, row_top + 72),
            character_id.upper(),
            font=font(28, bold=True),
            fill=COLORS["accent"],
        )
        portrait_path = CHARACTERS / character_id / "portrait.png"
        if portrait_path.exists():
            with Image.open(portrait_path) as portrait:
                paste_asset(
                    canvas,
                    portrait.convert("RGBA"),
                    (50, row_top),
                    (260, 260),
                    transparent=True,
                )
        draw.rounded_rectangle(
            (50, row_top, 310, row_top + 260),
            radius=12,
            outline=COLORS["line"],
            width=2,
        )
        sheet_path = CHARACTERS / character_id / "battle_sheet.png"
        if sheet_path.exists():
            with Image.open(sheet_path) as sheet:
                paste_asset(
                    canvas,
                    sheet.convert("RGBA"),
                    (350, row_top + 16),
                    (2390, 298),
                    transparent=True,
                )
        draw.rounded_rectangle(
            (350, row_top + 16, 2740, row_top + 314),
            radius=12,
            outline=COLORS["line"],
            width=2,
        )
        y += 336

    y = draw_section(canvas, draw, "Battle backgrounds — bright 1920×1080 JRPG stages", y + 8)
    for index, background_id in enumerate(BACKGROUND_IDS):
        row = index // 3
        col = index % 3
        x = 50 + col * 900
        top = y + row * 540
        draw.text((x, top), background_id.upper(), font=font(25, bold=True), fill=COLORS["accent"])
        path = BACKGROUNDS / f"{background_id}.png"
        if path.exists():
            with Image.open(path) as image:
                paste_asset(canvas, image, (x, top + 34), (850, 478), transparent=False)
        draw.rounded_rectangle(
            (x, top + 34, x + 850, top + 512),
            radius=12,
            outline=COLORS["line"],
            width=2,
        )
    y += 1100

    y = draw_section(canvas, draw, "Enemies — anime JRPG monster illustrations", y + 8)
    for index, enemy_id in enumerate(ENEMY_IDS):
        row = index // 4
        col = index % 4
        x = 50 + col * 685
        top = y + row * 390
        draw.text((x, top), enemy_id.upper(), font=font(23, bold=True), fill=COLORS["accent"])
        path = ENEMIES / f"{enemy_id}.png"
        if path.exists():
            with Image.open(path) as image:
                paste_asset(canvas, image.convert("RGBA"), (x, top + 30), (340, 340), transparent=True)
        draw.rounded_rectangle(
            (x, top + 30, x + 340, top + 370),
            radius=12,
            outline=COLORS["line"],
            width=2,
        )
    y += 820

    y = draw_section(canvas, draw, "Title key art", y + 8)
    key_art = UI / "key-art.png"
    draw.text((50, y), "KEY ART — Kong and Helen before the crimson moon", font=font(25, bold=True), fill=COLORS["accent"])
    if key_art.exists():
        with Image.open(key_art) as image:
            paste_asset(canvas, image, (50, y + 34), (1280, 720), transparent=False)
    draw.rounded_rectangle(
        (50, y + 34, 1330, y + 754),
        radius=12,
        outline=COLORS["line"],
        width=2,
    )
    y += 810

    final = canvas.crop((0, 0, width, min(canvas.height, y + 30)))
    PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    final.convert("RGB").save(PREVIEW, format="PNG", optimize=True)


def main() -> None:
    checks = validate()
    REPORT.parent.mkdir(parents=True, exist_ok=True)
    REPORT.write_text(
        json.dumps(checks, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    build_contact_sheet()
    failed = [name for name, result in checks.items() if not result.get("ok")]
    print(f"Contact sheet: {PREVIEW}")
    print(f"Validation report: {REPORT}")
    print(f"{len(checks) - len(failed)}/{len(checks)} checks passed.")
    if failed:
        print("Failed checks:")
        for name in failed:
            print(f"- {name}: {checks[name].get('error', checks[name])}")


if __name__ == "__main__":
    main()
