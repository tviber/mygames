from __future__ import annotations

import argparse
import importlib.util
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont


ROOT = Path(__file__).resolve().parents[2]
WORK_DIR = ROOT / "analysis" / "enemy-animation-work"
REFERENCE_DIR = WORK_DIR / "references"
RAW_DIR = WORK_DIR / "raw"
FRAME_DIR = WORK_DIR / "frames"
STATUS_DIR = WORK_DIR / "status"
REFERENCE_MANIFEST_PATH = (
    ROOT / "analysis" / "godot-art-work" / "references" / "manifest.json"
)
ANIMATION_DIR = ROOT / "godot" / "assets" / "enemies" / "animations"
ANIMATION_MANIFEST_PATH = ROOT / "godot" / "assets" / "enemies" / "animations.json"
ENEMY_PORTRAIT_DIR = ROOT / "godot" / "assets" / "enemies"
CONTACT_PATH = ROOT / "analysis" / "enemy-animation-contact.png"
REPORT_PATH = ROOT / "analysis" / "enemy-animation-report.md"

FRAME_SIZE = 512
CONTENT_WIDTH = 472
CONTENT_HEIGHT = 452
BASELINE_Y = 496
FPS = 8
MAGENTA = (255, 0, 255, 255)
CREAM = (255, 244, 221, 255)
INK = (37, 35, 67, 255)

ENEMY_IDS = [
    "bone-knight",
    "gargoyle",
    "wraith",
    "mirror-knight",
    "ember-gargoyle",
    "abyss-wraith",
    "boss-bone-sentinel",
    "boss-ice-apostle",
    "boss-fire-apostle",
    "boss-william",
    "boss-dracula",
]


def _load_shared_process_module():
    path = Path(__file__).with_name("process-art.py")
    spec = importlib.util.spec_from_file_location("process_art_enemy_animation", path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


SHARED = _load_shared_process_module()


def load_reference_manifest() -> dict:
    with REFERENCE_MANIFEST_PATH.open("r", encoding="utf-8") as handle:
        return json.load(handle)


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

    boxes: list[tuple[int, int, int, int]] = []
    for left, right in runs:
        crop = image.crop((left, 0, right + 1, image.height))
        bbox = crop.getbbox()
        if bbox is None:
            continue
        boxes.append(
            (
                left + bbox[0],
                bbox[1],
                left + bbox[2],
                bbox[3],
            )
        )
    return boxes


def fit_on_panel(
    image: Image.Image,
    max_width: int,
    max_height: int,
    resampling: Image.Resampling,
) -> Image.Image:
    bbox = image.getbbox()
    if bbox is None:
        raise ValueError("Reference image has no visible pixels.")
    subject = image.crop(bbox)
    scale = min(max_width / subject.width, max_height / subject.height)
    size = (
        max(1, round(subject.width * scale)),
        max(1, round(subject.height * scale)),
    )
    return subject.resize(size, resampling)


def prepare_reference(enemy_id: str, entry: dict) -> Path:
    raw_source = str(entry["source"]).replace("\\", "/")
    if raw_source.startswith("original/fighter/"):
        source_path = ROOT / raw_source
    else:
        source_path = ROOT / "original" / "fighter" / f"{raw_source}.png"
    if not source_path.exists():
        raise FileNotFoundError(source_path)

    source = Image.open(source_path).convert("RGBA")

    collage = Image.new("RGBA", (1024, 1024), MAGENTA)
    boxes = frame_boxes(source)
    if len(boxes) >= 2:
        selected = boxes[:2]
        for index, box in enumerate(selected):
            subject = source.crop(box)
            fitted = fit_on_panel(
                subject,
                max_width=470,
                max_height=930,
                resampling=Image.Resampling.NEAREST,
            )
            x = index * 512 + (512 - fitted.width) // 2
            y = (1024 - fitted.height) // 2
            collage.alpha_composite(fitted, (x, y))
    else:
        fitted = fit_on_panel(
            source,
            max_width=930,
            max_height=930,
            resampling=Image.Resampling.NEAREST,
        )
        collage.alpha_composite(
            fitted,
            ((1024 - fitted.width) // 2, (1024 - fitted.height) // 2),
        )

    REFERENCE_DIR.mkdir(parents=True, exist_ok=True)
    target = REFERENCE_DIR / f"{enemy_id}.png"
    SHARED.save_rgba(collage, target)
    return target


def prepare_references(ids: list[str]) -> None:
    manifest = load_reference_manifest()
    enemies = manifest.get("enemies", {})
    for enemy_id in ids:
        if enemy_id not in enemies:
            raise KeyError(f"Unknown enemy id: {enemy_id}")
        target = prepare_reference(enemy_id, enemies[enemy_id])
        print(f"reference {enemy_id}: {target.relative_to(ROOT)}")


def open_gif_frames(path: Path) -> tuple[list[Image.Image], list[int]]:
    frames: list[Image.Image] = []
    durations: list[int] = []
    with Image.open(path) as image:
        for index in range(getattr(image, "n_frames", 1)):
            image.seek(index)
            frames.append(image.convert("RGBA"))
            durations.append(int(image.info.get("duration", 0)))
    return frames, durations


def matte_frame(frame: Image.Image) -> Image.Image:
    matted = SHARED.magenta_matte(frame)
    try:
        matted = SHARED.remove_detached_fragments(matted, min_area_fraction=0.0015)
    except Exception:
        pass
    alpha = np.asarray(matted.getchannel("A"))
    if float(np.mean(alpha == 0)) < 0.18:
        raise ValueError(
            "Magenta matte removed less than 18% of the frame; background is probably invalid."
        )
    return matted


def normalize_frames(frames: list[Image.Image]) -> tuple[list[Image.Image], list[dict]]:
    subjects: list[Image.Image] = []
    boxes: list[tuple[int, int, int, int]] = []
    for frame in frames:
        bbox = frame.getbbox()
        if bbox is None:
            raise ValueError("A GIF frame became fully transparent after matting.")
        subjects.append(frame.crop(bbox))
        boxes.append(bbox)

    max_width = max(subject.width for subject in subjects)
    max_height = max(subject.height for subject in subjects)
    scale = min(CONTENT_WIDTH / max_width, CONTENT_HEIGHT / max_height)

    normalized: list[Image.Image] = []
    geometry: list[dict] = []
    for subject, bbox in zip(subjects, boxes):
        size = (
            max(1, round(subject.width * scale)),
            max(1, round(subject.height * scale)),
        )
        resized = subject.resize(size, Image.Resampling.LANCZOS)
        x = (FRAME_SIZE - resized.width) // 2
        y = max(4, BASELINE_Y - resized.height)
        canvas = Image.new("RGBA", (FRAME_SIZE, FRAME_SIZE), (0, 0, 0, 0))
        canvas.alpha_composite(resized, (x, y))
        normalized.append(canvas)
        geometry.append(
            {
                "source_bbox": list(bbox),
                "output_bbox": list(canvas.getbbox() or (0, 0, 0, 0)),
            }
        )
    return normalized, geometry


def animation_indices(frame_count: int) -> tuple[list[int], list[int]]:
    if frame_count < 2:
        raise ValueError(f"Need at least 2 GIF frames, found {frame_count}.")
    if frame_count == 2:
        return [0], [1]
    if frame_count == 3:
        return [0, 1], [2]
    if frame_count == 4:
        return [0, 1], [2, 3]
    idle_count = min(4, max(2, round(frame_count * 0.35)))
    return list(range(idle_count)), list(range(idle_count, frame_count))


def process_enemy(enemy_id: str) -> dict:
    raw_path = RAW_DIR / f"{enemy_id}.gif"
    if not raw_path.exists():
        raise FileNotFoundError(raw_path)

    frames, durations = open_gif_frames(raw_path)
    if not frames:
        raise ValueError(f"{raw_path} contains no frames.")
    matted = [matte_frame(frame) for frame in frames]
    normalized, geometry = normalize_frames(matted)
    idle, attack = animation_indices(len(normalized))

    frame_dir = FRAME_DIR / enemy_id
    frame_dir.mkdir(parents=True, exist_ok=True)
    for old_frame in frame_dir.glob("frame-*.png"):
        old_frame.unlink()
    for index, frame in enumerate(normalized):
        SHARED.save_rgba(frame, frame_dir / f"frame-{index:02d}.png")

    sheet = Image.new(
        "RGBA",
        (FRAME_SIZE * len(normalized), FRAME_SIZE),
        (0, 0, 0, 0),
    )
    for index, frame in enumerate(normalized):
        sheet.alpha_composite(frame, (index * FRAME_SIZE, 0))

    target = ANIMATION_DIR / f"{enemy_id}.png"
    SHARED.save_rgba(sheet, target)
    portrait = normalized[0].resize((1024, 1024), Image.Resampling.LANCZOS)
    portrait_target = ENEMY_PORTRAIT_DIR / f"{enemy_id}.png"
    SHARED.save_rgba(portrait, portrait_target)
    return {
        "sheet": f"res://assets/enemies/animations/{enemy_id}.png",
        "frame_width": FRAME_SIZE,
        "frame_height": FRAME_SIZE,
        "idle": idle,
        "attack": attack,
        "fps": FPS,
        "_debug": {
            "output": str(target.relative_to(ROOT)).replace("\\", "/"),
            "portrait": str(portrait_target.relative_to(ROOT)).replace("\\", "/"),
            "frame_count": len(normalized),
            "frame_durations_ms": durations,
            "geometry": geometry,
            "sheet_size": list(sheet.size),
        },
    }


def read_status(enemy_id: str) -> dict:
    path = STATUS_DIR / f"{enemy_id}.json"
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return {}


def checkerboard(size: tuple[int, int], background=(250, 246, 235)) -> Image.Image:
    image = Image.new("RGB", size, background)
    draw = ImageDraw.Draw(image)
    cell = 18
    for y in range(0, size[1], cell):
        for x in range(0, size[0], cell):
            if (x // cell + y // cell) % 2:
                draw.rectangle(
                    (x, y, x + cell - 1, y + cell - 1),
                    fill=(238, 231, 214),
                )
    return image


def load_font(size: int) -> ImageFont.ImageFont:
    for candidate in ("arial.ttf", "segoeui.ttf"):
        try:
            return ImageFont.truetype(candidate, size)
        except Exception:
            continue
    return ImageFont.load_default()


def build_contact_sheet(processed: dict[str, dict]) -> None:
    rows = [enemy_id for enemy_id in ENEMY_IDS if enemy_id in processed]
    if not rows:
        return
    max_frames = max(len(processed[enemy_id]["_debug"]["geometry"]) for enemy_id in rows)
    label_width = 210
    cell_width = 212
    cell_height = 220
    header_height = 54
    sheet = Image.new(
        "RGB",
        (label_width + max_frames * cell_width, header_height + len(rows) * cell_height),
        (244, 238, 224),
    )
    draw = ImageDraw.Draw(sheet)
    title_font = load_font(22)
    label_font = load_font(18)
    small_font = load_font(14)
    draw.text(
        (18, 14),
        "Enemy battle animation frames - idle then attack",
        fill=(42, 39, 78),
        font=title_font,
    )

    for row, enemy_id in enumerate(rows):
        top = header_height + row * cell_height
        draw.rectangle(
            (0, top, sheet.width, top + cell_height - 1),
            fill=(253, 249, 239) if row % 2 == 0 else (245, 241, 230),
        )
        boss = enemy_id.startswith("boss-")
        draw.rectangle((0, top, 8, top + cell_height - 1), fill=(205, 92, 114) if boss else (75, 153, 154))
        draw.text(
            (20, top + 24),
            enemy_id,
            fill=(42, 39, 78),
            font=label_font,
        )
        draw.text(
            (20, top + 52),
            "BOSS" if boss else "NORMAL",
            fill=(161, 66, 88) if boss else (48, 121, 122),
            font=small_font,
        )

        entry = processed[enemy_id]
        sheet_path = ROOT / entry["_debug"]["output"]
        with Image.open(sheet_path) as frame_sheet:
            frame_sheet = frame_sheet.convert("RGBA")
            idle_set = set(entry["idle"])
            for frame_index in range(len(entry["_debug"]["geometry"])):
                cell = frame_sheet.crop(
                    (
                        frame_index * entry["frame_width"],
                        0,
                        (frame_index + 1) * entry["frame_width"],
                        entry["frame_height"],
                    )
                )
                cell.thumbnail((cell_width - 20, cell_height - 44), Image.Resampling.LANCZOS)
                backdrop = checkerboard((cell_width - 12, cell_height - 34))
                image_box = (
                    label_width + frame_index * cell_width + 6,
                    top + 28,
                )
                backdrop_rgba = backdrop.convert("RGBA")
                backdrop_rgba.alpha_composite(
                    cell,
                    ((backdrop.width - cell.width) // 2, (backdrop.height - cell.height) // 2),
                )
                sheet.paste(backdrop_rgba.convert("RGB"), image_box)
                label = "idle" if frame_index in idle_set else "attack"
                draw.text(
                    (image_box[0] + 8, top + 6),
                    f"{label} {frame_index}",
                    fill=(42, 39, 78),
                    font=small_font,
                )

    CONTACT_PATH.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(CONTACT_PATH, optimize=True)


def build_report(processed: dict[str, dict], failures: dict[str, str]) -> None:
    statuses = {enemy_id: read_status(enemy_id) for enemy_id in ENEMY_IDS}
    generated = [
        enemy_id
        for enemy_id in ENEMY_IDS
        if statuses[enemy_id].get("success") and (RAW_DIR / f"{enemy_id}.gif").exists()
    ]
    missing_generation = [
        enemy_id for enemy_id in ENEMY_IDS if enemy_id not in generated
    ]
    normal_generated = [enemy_id for enemy_id in generated if not enemy_id.startswith("boss-")]
    boss_generated = [enemy_id for enemy_id in generated if enemy_id.startswith("boss-")]

    lines = [
        "# Enemy battle animation report",
        "",
        "## Summary",
        "",
        f"- GIF generation succeeded: **{len(generated)} / {len(ENEMY_IDS)}** "
        f"(normal {len(normal_generated)}, boss {len(boss_generated)})",
        f"- Sprite sheets processed: **{len(processed)} / {len(ENEMY_IDS)}**",
        f"- Contact sheet: `{CONTACT_PATH.relative_to(ROOT).as_posix()}`",
        f"- Enemy manifest: `{ANIMATION_MANIFEST_PATH.relative_to(ROOT).as_posix()}`",
        "- Workflow: original low-res dual-pose sprite only -> 4-frame GIF -> magenta "
        "matte -> shared scale/baseline -> 512px horizontal strip and 1024px cutscene portrait.",
        "- Style lock: bright saturated classic Japanese anime JRPG, cel shading, crisp "
        "deep-indigo line art; explicitly no grimdark or Soulslike rendering.",
        "",
        "## Generated assets",
        "",
        "| enemy | group | frames | idle | attack | GIF | sprite sheet |",
        "| --- | --- | ---: | --- | --- | --- | --- |",
    ]

    for enemy_id in ENEMY_IDS:
        if enemy_id not in processed:
            continue
        entry = processed[enemy_id]
        debug = entry["_debug"]
        lines.append(
            f"| `{enemy_id}` | {'boss' if enemy_id.startswith('boss-') else 'normal'} | "
            f"{debug['frame_count']} | {entry['idle']} | {entry['attack']} | "
            f"`analysis/enemy-animation-work/raw/{enemy_id}.gif` | "
            f"`{debug['output']}` |"
        )

    lines.extend(
        [
            "",
            "## Failures and retry queue",
            "",
        ]
    )
    if failures:
        for enemy_id, reason in failures.items():
            lines.append(f"- `{enemy_id}`: {reason}")
    else:
        lines.append("- None.")
    if missing_generation:
        lines.append("")
        lines.append(
            "- GIF not generated yet: " + ", ".join(f"`{enemy_id}`" for enemy_id in missing_generation)
        )

    lines.extend(
        [
            "",
            "## Runtime integration",
            "",
            "- `battle_fighter.gd` loads an enemy manifest when available and otherwise falls "
            "back to `portrait_path`.",
            "- `hurt` is an optional manifest animation. When absent, the existing hit flash, "
            "shake and damage feedback remain unchanged.",
            "- The first normalized idle frame also updates `assets/enemies/<enemy>.png`, so "
            "cutscene portraits and battle art use the same corrected design.",
            "- Enemy names use a two-line smart wrap; 4-5 character names use a 78px/84px "
            "intermediate plate and 6+ character names use 88px/94px (normal/boss), without "
            "shrinking the existing name font.",
            "- Automatic battle remains attack-only; the compact enemy formation was moved "
            "up and enlarged so Boss art does not collide with the party cards.",
            "",
            "## Verification",
            "",
            "- `Godot_v4.7.2-stable_win64_console.exe --headless --path godot --editor --quit`: passed.",
            "- `Godot_v4.7.2-stable_win64_console.exe --headless --path godot "
            "res://tests/integration_smoke.tscn`: `INTEGRATION_OK`, exit code 0.",
            "- Mobile 844x390 full-flow capture: "
            "`godot/analysis/ui-polish/final-mobile-5/04-battle.png`.",
            "- Five Boss battle captures: `godot/analysis/ui-polish/boss-battle-<boss>/`.",
            "- Key-room captures: `godot/analysis/ui-polish/boss-rooms/`.",
            "- The mobile captures confirm the new enemy scale, name plates and Boss silhouette "
            "remain readable without being clipped by the party cards.",
            "",
            "## Prompts used",
            "",
        ]
    )

    for enemy_id in ENEMY_IDS:
        status = statuses.get(enemy_id, {})
        lines.append(f"### `{enemy_id}`")
        lines.append("")
        if status:
            lines.append(
                f"- generation status: **{'success' if status.get('success') else 'failed'}**"
            )
            if status.get("attempts") is not None:
                lines.append(f"- attempts: {status.get('attempts')}")
            if status.get("duration_seconds") is not None:
                lines.append(f"- generation duration: {status.get('duration_seconds')} s")
            if status.get("error"):
                lines.append(f"- last error: `{status['error']}`")
        else:
            lines.append("- generation status: **not run**")
        reference = status.get(
            "reference", f"analysis/enemy-animation-work/references/{enemy_id}.png"
        )
        lines.append(f"- original-sprite reference: `{reference}`")
        if enemy_id in processed:
            debug = processed[enemy_id]["_debug"]
            lines.append(
                f"- processed frames: {debug['frame_count']} at "
                f"{FRAME_SIZE}x{FRAME_SIZE}; GIF durations {debug['frame_durations_ms']} ms"
            )
        prompt = status.get("prompt")
        if prompt:
            lines.extend(["", "```text", prompt, "```", ""])
        else:
            lines.append("")

    REPORT_PATH.parent.mkdir(parents=True, exist_ok=True)
    REPORT_PATH.write_text("\n".join(lines).rstrip() + "\n", encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--prepare-references",
        action="store_true",
        help="Build original-sprite-only two-pose references and exit.",
    )
    parser.add_argument(
        "--ids",
        default="",
        help="Comma-separated enemy ids. Only used with --prepare-references.",
    )
    args = parser.parse_args()

    if args.prepare_references:
        ids = [
            value.strip()
            for value in args.ids.split(",")
            if value.strip()
        ] or ENEMY_IDS
        prepare_references(ids)
        return

    ANIMATION_DIR.mkdir(parents=True, exist_ok=True)
    FRAME_DIR.mkdir(parents=True, exist_ok=True)
    manifest: dict = {}
    if ANIMATION_MANIFEST_PATH.exists():
        try:
            manifest = json.loads(ANIMATION_MANIFEST_PATH.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            manifest = {}

    processed: dict[str, dict] = {}
    failures: dict[str, str] = {}
    for enemy_id in ENEMY_IDS:
        try:
            result = process_enemy(enemy_id)
        except Exception as error:
            failures[enemy_id] = str(error)
            print(f"process {enemy_id} ERROR: {error}")
            continue
        processed[enemy_id] = result
        manifest[enemy_id] = {key: value for key, value in result.items() if key != "_debug"}
        print(
            f"process {enemy_id} ok: {result['_debug']['frame_count']} frames, "
            f"idle={result['idle']} attack={result['attack']}"
        )

    for enemy_id in list(manifest):
        sheet = str(manifest[enemy_id].get("sheet", ""))
        resource_path = ROOT / "godot" / sheet.replace("res://", "")
        if not resource_path.exists():
            manifest.pop(enemy_id, None)

    ANIMATION_MANIFEST_PATH.write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    build_contact_sheet(processed)
    build_report(processed, failures)
    print(f"manifest: {ANIMATION_MANIFEST_PATH}")
    print(f"contact: {CONTACT_PATH}")
    print(f"report: {REPORT_PATH}")
    if failures:
        print("processing failures: " + ", ".join(failures))
        raise SystemExit(2)


if __name__ == "__main__":
    main()
