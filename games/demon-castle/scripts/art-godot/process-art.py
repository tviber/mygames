from __future__ import annotations

import argparse
import json
import math
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

try:
    import cv2
except ImportError:
    cv2 = None


ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / "analysis" / "godot-art-work" / "raw"
PREVIEWS = ROOT / "analysis" / "godot-art-work" / "previews"
CHARACTERS = ROOT / "godot" / "assets" / "characters"
BACKGROUNDS = ROOT / "godot" / "assets" / "backgrounds"
ENEMIES = ROOT / "godot" / "assets" / "enemies"
UI = ROOT / "godot" / "assets" / "ui"
REPORT_PATH = ROOT / "analysis" / "godot-art-work" / "process-report.json"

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


@dataclass
class RawInfo:
    source: str
    source_size: list[int]
    frames: int | None = None
    subject_bboxes: list[list[int]] | None = None
    output_size: list[int] | None = None
    transparent_fraction: float | None = None


def save_rgba(image: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, format="PNG", optimize=True)


def magenta_matte(image: Image.Image) -> Image.Image:
    """Remove a flat magenta backdrop while preserving enclosed magenta details."""
    rgba = image.convert("RGBA")
    arr = np.asarray(rgba).astype(np.int16)
    rgb = arr[:, :, :3]
    red, green, blue = (rgb[:, :, index] for index in range(3))

    border_width = max(4, min(image.size) // 80)
    border_parts = [
        rgb[:border_width, :, :].reshape(-1, 3),
        rgb[-border_width:, :, :].reshape(-1, 3),
        rgb[:, :border_width, :].reshape(-1, 3),
        rgb[:, -border_width:, :].reshape(-1, 3),
    ]
    border_pixels = np.concatenate(border_parts, axis=0)
    bg = np.median(border_pixels, axis=0)

    distance = np.sqrt(np.sum((rgb - bg) ** 2, axis=2))
    magenta_signature = (
        (red > 145)
        & (blue > 145)
        & (green < 105)
        & (np.abs(red - blue) < 65)
        & (green < np.minimum(red, blue) - 55)
    )

    core = (distance < 48) & magenta_signature
    near = (distance < 175) & magenta_signature
    if not core.any():
        # The background is so far from #ff00ff that it is safer to leave the
        # image intact than to punch holes in the artwork.
        return rgba

    core_image = Image.fromarray((core * 255).astype(np.uint8), mode="L")
    core_near = core_image.filter(ImageFilter.MaxFilter(13))
    foreground_background = ((near & (np.asarray(core_near) > 0)) | core).astype(np.uint8) * 255

    # Add a narrow, fuzzy transition so the cutout does not look stair-stepped.
    transition = Image.fromarray(foreground_background, mode="L").filter(
        ImageFilter.GaussianBlur(0.55)
    )
    alpha = 255 - np.asarray(transition).copy()
    alpha[np.asarray(core_near) == 0] = 255
    alpha[core] = 0

    # Despill only the thin boundary ring. This retains pink and violet costume
    # details while removing magenta contamination from anti-aliased edges.
    removed = alpha < 240
    removed_image = Image.fromarray((removed * 255).astype(np.uint8), mode="L")
    ring = np.asarray(removed_image.filter(ImageFilter.MaxFilter(5))) > 0
    ring &= alpha > 0
    spill = np.minimum(red - green, blue - green)
    despill_mask = (
        ring
        & (spill > 12)
        & (np.abs(red - blue) < 85)
        & (green < 180)
    )
    if despill_mask.any():
        reduction = np.clip(spill[despill_mask] * 0.75, 0, 120).astype(np.int16)
        rgb[despill_mask, 0] -= reduction
        rgb[despill_mask, 1] = np.minimum(
            rgb[despill_mask, 1] + (reduction // 5), 255
        )
        rgb[despill_mask, 2] -= reduction

    arr[:, :, :3] = rgb
    arr[:, :, 3] = alpha
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="RGBA")


def content_bbox(image: Image.Image, threshold: int = 10) -> tuple[int, int, int, int]:
    alpha = np.asarray(image.getchannel("A"))
    ys, xs = np.where(alpha > threshold)
    if len(xs) == 0:
        raise ValueError("Cutout contains no visible pixels.")
    return int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1


def crop_to_content(image: Image.Image) -> Image.Image:
    return image.crop(content_bbox(image))


def remove_detached_fragments(image: Image.Image, min_area_fraction: float = 0.01) -> Image.Image:
    """Drop tiny disconnected GIF artifacts without removing large slash effects."""
    if cv2 is None:
        return image
    alpha = np.asarray(image.getchannel("A"))
    visible = (alpha > 10).astype(np.uint8)
    count, labels, stats, _ = cv2.connectedComponentsWithStats(visible, 8)
    if count <= 2:
        return image
    areas = stats[1:, cv2.CC_STAT_AREA]
    largest = int(areas.max()) if len(areas) else 0
    minimum = max(24, round(largest * min_area_fraction))
    keep = np.zeros((count,), dtype=bool)
    keep[1:] = areas >= minimum
    keep[0] = False
    cleaned = image.copy()
    cleaned_alpha = alpha.copy()
    cleaned_alpha[~keep[labels]] = 0
    cleaned.putalpha(Image.fromarray(cleaned_alpha, mode="L"))
    return cleaned


def fit_bottom_center(
    image: Image.Image,
    canvas_size: int,
    max_width: int,
    max_height: int,
    bottom_margin: int = 8,
) -> Image.Image:
    bbox = content_bbox(image)
    subject = image.crop(bbox)
    scale = min(max_width / subject.width, max_height / subject.height)
    if not math.isfinite(scale) or scale <= 0:
        raise ValueError("Invalid scale for cutout.")
    size = (
        max(1, round(subject.width * scale)),
        max(1, round(subject.height * scale)),
    )
    subject = subject.resize(size, Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    x = (canvas_size - subject.width) // 2
    y = canvas_size - bottom_margin - subject.height
    canvas.alpha_composite(subject, (x, y))
    return canvas


def open_gif_frames(path: Path) -> list[Image.Image]:
    frames: list[Image.Image] = []
    with Image.open(path) as image:
        for index in range(getattr(image, "n_frames", 1)):
            image.seek(index)
            frames.append(image.convert("RGBA"))
    return frames


def build_character_sheet(character_id: str) -> RawInfo:
    source = RAW / f"{character_id}-battle.gif"
    if not source.exists():
        raise FileNotFoundError(source)

    raw_frames = open_gif_frames(source)
    if len(raw_frames) != 8:
        raise ValueError(
            f"{source.name} contains {len(raw_frames)} frames; exactly 8 are required."
        )

    matted = [
        remove_detached_fragments(magenta_matte(frame)) for frame in raw_frames
    ]
    bboxes = [content_bbox(frame) for frame in matted]
    max_width = max(x1 - x0 for x0, y0, x1, y1 in bboxes)
    max_height = max(y1 - y0 for x0, y0, x1, y1 in bboxes)

    # One shared scale across every frame is essential for a stable animation.
    scale = min(480 / max_width, 464 / max_height)
    outputs: list[Image.Image] = []
    for frame, bbox in zip(matted, bboxes):
        subject = frame.crop(bbox)
        resized = subject.resize(
            (
                max(1, round(subject.width * scale)),
                max(1, round(subject.height * scale)),
            ),
            Image.Resampling.LANCZOS,
        )
        canvas = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
        x = (512 - resized.width) // 2
        y = 508 - resized.height
        canvas.alpha_composite(resized, (x, y))
        outputs.append(canvas)

    sheet = Image.new("RGBA", (8 * 512, 512), (0, 0, 0, 0))
    for index, frame in enumerate(outputs):
        sheet.alpha_composite(frame, (index * 512, 0))
    save_rgba(sheet, CHARACTERS / character_id / "battle_sheet.png")

    preview_path = PREVIEWS / f"{character_id}-battle-preview.gif"
    previews = [frame.copy() for frame in outputs]
    previews[0].save(
        preview_path,
        format="GIF",
        save_all=True,
        append_images=previews[1:],
        duration=round(1000 / 9),
        loop=0,
        disposal=2,
        transparency=0,
        optimize=False,
    )

    alpha = np.asarray(sheet.getchannel("A"))
    return RawInfo(
        source=str(source.relative_to(ROOT)),
        source_size=list(raw_frames[0].size),
        frames=len(raw_frames),
        subject_bboxes=[list(bbox) for bbox in bboxes],
        output_size=list(sheet.size),
        transparent_fraction=round(float(np.mean(alpha == 0)), 4),
    )


def process_portrait(character_id: str) -> RawInfo:
    source = RAW / f"{character_id}-portrait.png"
    if not source.exists():
        raise FileNotFoundError(source)
    with Image.open(source) as raw:
        matted = magenta_matte(raw)
        source_size = list(raw.size)
    output = fit_bottom_center(
        matted,
        canvas_size=512,
        max_width=494,
        max_height=500,
        bottom_margin=6,
    )
    save_rgba(output, CHARACTERS / character_id / "portrait.png")
    alpha = np.asarray(output.getchannel("A"))
    return RawInfo(
        source=str(source.relative_to(ROOT)),
        source_size=source_size,
        subject_bboxes=[list(content_bbox(matted))],
        output_size=list(output.size),
        transparent_fraction=round(float(np.mean(alpha == 0)), 4),
    )


def process_enemy(enemy_id: str) -> RawInfo:
    source = RAW / f"{enemy_id}.png"
    if not source.exists():
        raise FileNotFoundError(source)
    with Image.open(source) as raw:
        matted = magenta_matte(raw)
        source_size = list(raw.size)
    output = fit_bottom_center(
        matted,
        canvas_size=768,
        max_width=744,
        max_height=750,
        bottom_margin=8,
    )
    save_rgba(output, ENEMIES / f"{enemy_id}.png")
    alpha = np.asarray(output.getchannel("A"))
    return RawInfo(
        source=str(source.relative_to(ROOT)),
        source_size=source_size,
        subject_bboxes=[list(content_bbox(matted))],
        output_size=list(output.size),
        transparent_fraction=round(float(np.mean(alpha == 0)), 4),
    )


def process_wide_png(source: Path, target: Path) -> RawInfo:
    if not source.exists():
        raise FileNotFoundError(source)
    with Image.open(source) as raw:
        rgb = raw.convert("RGB")
        source_size = list(rgb.size)
        target_ratio = 16 / 9
        ratio = rgb.width / rgb.height
        if abs(ratio - target_ratio) > 0.001:
            if ratio > target_ratio:
                crop_width = round(rgb.height * target_ratio)
                left = (rgb.width - crop_width) // 2
                rgb = rgb.crop((left, 0, left + crop_width, rgb.height))
            else:
                crop_height = round(rgb.width / target_ratio)
                top = (rgb.height - crop_height) // 2
                rgb = rgb.crop((0, top, rgb.width, top + crop_height))
        rgb = rgb.resize((1920, 1080), Image.Resampling.LANCZOS)
    target.parent.mkdir(parents=True, exist_ok=True)
    rgb.save(target, format="PNG", optimize=True)
    return RawInfo(
        source=str(source.relative_to(ROOT)),
        source_size=source_size,
        output_size=[1920, 1080],
    )


def write_animations_json() -> None:
    payload = {}
    for character_id in CHARACTER_IDS:
        payload[character_id] = {
            "sheet": f"res://assets/characters/{character_id}/battle_sheet.png",
            "frame_width": 512,
            "frame_height": 512,
            "idle": [0, 1],
            "attack": [2, 3, 4, 5],
            "victory": [6, 7],
            "fps": 9,
        }
    path = CHARACTERS / "animations.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", help="Process a single job id (character id, background id, etc.).")
    parser.add_argument("--group", choices=["characters", "backgrounds", "enemies", "key-art"])
    args = parser.parse_args()

    report: dict[str, RawInfo | str] = {}

    def selected(group: str, item_id: str) -> bool:
        if args.only and args.only != item_id:
            return False
        if args.group and args.group != group:
            return False
        return True

    for character_id in CHARACTER_IDS:
        if selected("characters", character_id):
            try:
                report[f"character:{character_id}:battle"] = build_character_sheet(character_id)
                report[f"character:{character_id}:portrait"] = process_portrait(character_id)
            except Exception as error:
                report[f"character:{character_id}"] = f"ERROR: {error}"
                print(f"ERROR character {character_id}: {error}")

    for background_id in BACKGROUND_IDS:
        if selected("backgrounds", background_id):
            try:
                report[f"background:{background_id}"] = process_wide_png(
                    RAW / f"{background_id}.png",
                    BACKGROUNDS / f"{background_id}.png",
                )
            except Exception as error:
                report[f"background:{background_id}"] = f"ERROR: {error}"
                print(f"ERROR background {background_id}: {error}")

    for enemy_id in ENEMY_IDS:
        if selected("enemies", enemy_id):
            try:
                report[f"enemy:{enemy_id}"] = process_enemy(enemy_id)
            except Exception as error:
                report[f"enemy:{enemy_id}"] = f"ERROR: {error}"
                print(f"ERROR enemy {enemy_id}: {error}")

    if selected("key-art", "key-art"):
        try:
            report["key-art"] = process_wide_png(RAW / "key-art.png", UI / "key-art.png")
        except Exception as error:
            report["key-art"] = f"ERROR: {error}"
            print(f"ERROR key art: {error}")

    write_animations_json()
    REPORT_PATH.parent.mkdir(parents=True, exist_ok=True)
    serializable = {
        key: value if isinstance(value, str) else value.__dict__
        for key, value in report.items()
    }
    REPORT_PATH.write_text(json.dumps(serializable, indent=2) + "\n", encoding="utf-8")
    print(f"Processed {len(report)} job(s). Report: {REPORT_PATH}")


if __name__ == "__main__":
    main()
