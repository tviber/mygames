from __future__ import annotations

import importlib.util
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / "analysis" / "godot-art-work" / "raw" / "characters"
OUT = ROOT / "godot" / "assets" / "characters"
PREVIEW = ROOT / "analysis" / "godot-art-work" / "previews"
REPORT = ROOT / "analysis" / "godot-art-work" / "character-remaster-report.json"
IDS = ["kong", "helen", "william", "simpe", "barbara", "asura"]
MAGENTA = (255, 0, 255, 255)


def load_process_module():
    path = Path(__file__).with_name("process-art.py")
    spec = importlib.util.spec_from_file_location("process_art_character", path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


PROCESS = load_process_module()


def matte(image: Image.Image) -> Image.Image:
    return PROCESS.magenta_matte(image.convert("RGBA"))


def content_bbox(image: Image.Image, threshold: int = 8) -> tuple[int, int, int, int]:
    alpha = np.asarray(image.getchannel("A"))
    ys, xs = np.where(alpha > threshold)
    if len(xs) == 0:
        raise ValueError("empty cutout")
    return int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1


def fit_center(image: Image.Image, size: int, max_w: int, max_h: int, margin: int = 6) -> Image.Image:
    bbox = content_bbox(image)
    subject = image.crop(bbox)
    scale = min(max_w / subject.width, max_h / subject.height)
    subject = subject.resize(
        (max(1, round(subject.width * scale)), max(1, round(subject.height * scale))),
        Image.Resampling.LANCZOS,
    )
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    canvas.alpha_composite(subject, ((size - subject.width) // 2, (size - subject.height) // 2))
    return canvas


def fit_bottom(image: Image.Image, canvas_size: int, max_w: int, max_h: int, bottom: int = 8) -> Image.Image:
    bbox = content_bbox(image)
    subject = image.crop(bbox)
    scale = min(max_w / subject.width, max_h / subject.height)
    subject = subject.resize(
        (max(1, round(subject.width * scale)), max(1, round(subject.height * scale))),
        Image.Resampling.LANCZOS,
    )
    canvas = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    canvas.alpha_composite(subject, ((canvas_size - subject.width) // 2, canvas_size - bottom - subject.height))
    return canvas


def process_portrait(cid: str) -> dict:
    source_path = RAW / f"{cid}-portrait.png"
    with Image.open(source_path) as raw:
        matted = matte(raw)
        source_size = list(raw.size)
    output = fit_center(matted, 512, 500, 500, 4)
    target = OUT / cid / "portrait.png"
    target.parent.mkdir(parents=True, exist_ok=True)
    PROCESS.save_rgba(output, target)
    alpha = np.asarray(output.getchannel("A"))
    return {
        "source": str(source_path.relative_to(ROOT)),
        "source_size": source_size,
        "output": str(target.relative_to(ROOT)),
        "output_size": list(output.size),
        "transparent_fraction": round(float(np.mean(alpha == 0)), 4),
    }


def process_battle(cid: str) -> dict:
    source_path = RAW / f"{cid}-battle.gif"
    frames = PROCESS.open_gif_frames(source_path)
    if len(frames) != 8:
        raise ValueError(f"{source_path} has {len(frames)} frames, expected 8")
    matted = [matte(frame) for frame in frames]
    bboxes = [content_bbox(frame) for frame in matted]
    max_w = max(x1 - x0 for x0, y0, x1, y1 in bboxes)
    max_h = max(y1 - y0 for x0, y0, x1, y1 in bboxes)
    scale = min(480 / max_w, 464 / max_h)
    sheet = Image.new("RGBA", (8 * 512, 512), (0, 0, 0, 0))
    frame_meta = []
    for index, (frame, bbox) in enumerate(zip(matted, bboxes)):
        subject = frame.crop(bbox)
        subject = subject.resize(
            (max(1, round(subject.width * scale)), max(1, round(subject.height * scale))),
            Image.Resampling.LANCZOS,
        )
        canvas = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
        canvas.alpha_composite(subject, ((512 - subject.width) // 2, 512 - 8 - subject.height))
        sheet.alpha_composite(canvas, (index * 512, 0))
        frame_meta.append({"bbox": bbox, "size": [subject.width, subject.height]})
    target = OUT / cid / "battle_sheet.png"
    target.parent.mkdir(parents=True, exist_ok=True)
    PROCESS.save_rgba(sheet, target)
    return {
        "source": str(source_path.relative_to(ROOT)),
        "source_size": list(frames[0].size),
        "frames": len(frames),
        "output": str(target.relative_to(ROOT)),
        "output_size": list(sheet.size),
        "frame_meta": frame_meta,
    }


def process_walk(cid: str) -> dict:
    source_path = RAW / f"{cid}-walk.png"
    with Image.open(source_path) as raw:
        sheet_in = matte(raw)
        source_size = list(raw.size)
    content_box = content_bbox(sheet_in)
    content_w = content_box[2] - content_box[0]
    content_h = content_box[3] - content_box[1]
    cell_w = content_w / 3.0
    cell_h = content_h / 4.0
    cells: list[Image.Image] = []
    boxes: list[tuple[int, int, int, int]] = []
    for row in range(4):
        for col in range(3):
            left = content_box[0] + round(col * cell_w)
            top = content_box[1] + round(row * cell_h)
            right = content_box[0] + round((col + 1) * cell_w)
            bottom = content_box[1] + round((row + 1) * cell_h)
            cell = sheet_in.crop((left, top, right, bottom))
            cell_bbox = content_bbox(cell)
            cells.append(cell)
            boxes.append(cell_bbox)
    max_w = max(x1 - x0 for x0, y0, x1, y1 in boxes)
    max_h = max(y1 - y0 for x0, y0, x1, y1 in boxes)
    scale = min(66 / max_w, 112 / max_h)
    output = Image.new("RGBA", (216, 480), (0, 0, 0, 0))
    frame_meta = []
    for index, (cell, bbox) in enumerate(zip(cells, boxes)):
        subject = cell.crop(bbox)
        subject = subject.resize(
            (max(1, round(subject.width * scale)), max(1, round(subject.height * scale))),
            Image.Resampling.LANCZOS,
        )
        frame = Image.new("RGBA", (72, 120), (0, 0, 0, 0))
        frame.alpha_composite(subject, ((72 - subject.width) // 2, 120 - 4 - subject.height))
        output.alpha_composite(frame, ((index % 3) * 72, (index // 3) * 120))
        frame_meta.append({"index": index, "size": [subject.width, subject.height]})
    target = OUT / "walk" / f"{cid}.png"
    target.parent.mkdir(parents=True, exist_ok=True)
    PROCESS.save_rgba(output, target)
    return {
        "source": str(source_path.relative_to(ROOT)),
        "source_size": source_size,
        "output": str(target.relative_to(ROOT)),
        "output_size": list(output.size),
        "frame_meta": frame_meta,
    }


def contact_sheet(paths: list[tuple[str, Path]], target: Path, cell_w: int, cell_h: int) -> None:
    sheet = Image.new("RGB", (len(paths) * cell_w, cell_h), (30, 36, 44))
    draw = ImageDraw.Draw(sheet)
    for index, (label, path) in enumerate(paths):
        image = Image.open(path).convert("RGBA")
        image.thumbnail((cell_w - 12, cell_h - 28), Image.Resampling.LANCZOS)
        sheet.paste(image, (index * cell_w + (cell_w - image.width) // 2, 24), image)
        draw.text((index * cell_w + 4, 4), label, fill=(255, 255, 255))
    sheet.save(target)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    PREVIEW.mkdir(parents=True, exist_ok=True)
    report = {}
    portrait_paths = []
    walk_paths = []
    for cid in IDS:
        report[cid] = {
            "portrait": process_portrait(cid),
            "battle": process_battle(cid),
            "walk": process_walk(cid),
        }
        portrait_paths.append((cid, OUT / cid / "portrait.png"))
        walk_paths.append((cid, OUT / "walk" / f"{cid}.png"))
    contact_sheet(portrait_paths, PREVIEW / "characters-portraits-contact.png", 300, 300)
    contact_sheet(walk_paths, PREVIEW / "characters-walk-contact.png", 240, 500)
    REPORT.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Processed {len(IDS)} characters into {OUT}")


if __name__ == "__main__":
    main()
