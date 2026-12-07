from __future__ import annotations

import importlib.util
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / "analysis" / "godot-art-work" / "raw" / "skill-fx"
OUT = ROOT / "godot" / "assets" / "effects"
PREVIEW_DIR = ROOT / "analysis" / "godot-art-work" / "previews"
REPORT = ROOT / "analysis" / "godot-art-work" / "skill-fx-report.json"
FRAME_SIZE = 512
CONTENT_LIMIT = 460

JOBS = {
    "slash": ("slash-14.png", 3),
    "dark": ("dark-44.png", 3),
    "ice": ("ice-37.png", 4),
    "star": ("star-27.png", 3),
    "holy": ("holy-50.png", 4),
    "axe": ("axe-62.png", 4),
    "thrust": ("thrust-29.png", 4),
}


def load_process_art():
    path = Path(__file__).with_name("process-art.py")
    spec = importlib.util.spec_from_file_location("process_art_fx", path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


PROCESS_ART = load_process_art()


def bbox_of(image: Image.Image) -> tuple[int, int, int, int]:
    alpha = np.asarray(image.getchannel("A"))
    ys, xs = np.where(alpha > 8)
    if len(xs) == 0:
        raise ValueError("empty effect frame")
    return int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1


def checkerboard(size: tuple[int, int]) -> Image.Image:
    image = Image.new("RGB", size, (238, 233, 220))
    draw = ImageDraw.Draw(image)
    cell = 24
    for y in range(0, size[1], cell):
        for x in range(0, size[0], cell):
            if (x // cell + y // cell) % 2:
                draw.rectangle((x, y, x + cell - 1, y + cell - 1), fill=(222, 216, 202))
    return image


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
    report = {}
    preview_frames: list[tuple[str, Image.Image]] = []

    for kind, (filename, frame_count) in JOBS.items():
        source_path = RAW / filename
        source = Image.open(source_path).convert("RGB")
        width, height = source.size
        cell_width = width / frame_count
        frames: list[Image.Image] = []
        boxes = []
        for index in range(frame_count):
            left = round(index * cell_width)
            right = round((index + 1) * cell_width)
            cell = source.crop((left, 0, right, height))
            matted = PROCESS_ART.magenta_matte(cell.convert("RGBA"))
            bbox = bbox_of(matted)
            boxes.append(bbox)
            frames.append(matted.crop(bbox))

        max_width = max(frame.width for frame in frames)
        max_height = max(frame.height for frame in frames)
        shared_scale = min(CONTENT_LIMIT / max_width, CONTENT_LIMIT / max_height)
        target_dir = OUT / kind
        target_dir.mkdir(parents=True, exist_ok=True)
        outputs = []
        for index, frame in enumerate(frames):
            resized = frame.resize(
                (
                    max(1, round(frame.width * shared_scale)),
                    max(1, round(frame.height * shared_scale)),
                ),
                Image.Resampling.LANCZOS,
            )
            canvas = Image.new("RGBA", (FRAME_SIZE, FRAME_SIZE), (0, 0, 0, 0))
            canvas.alpha_composite(
                resized,
                ((FRAME_SIZE - resized.width) // 2, (FRAME_SIZE - resized.height) // 2),
            )
            if kind == "star" and index == 1:
                alpha = np.asarray(canvas.getchannel("A")).copy()
                alpha[:, :140] = 0
                canvas.putalpha(Image.fromarray(alpha, mode="L"))
            path = target_dir / f"{kind}-{index}.png"
            canvas.save(path, "PNG", optimize=True)
            outputs.append(str(path.relative_to(ROOT)))
            preview_frames.append((f"{kind} {index}", canvas))

        report[kind] = {
            "source": str(source_path.relative_to(ROOT)),
            "source_size": [width, height],
            "frames": frame_count,
            "crop_boxes": boxes,
            "shared_scale": round(shared_scale, 4),
            "outputs": outputs,
        }
        print(f"{kind}: {frame_count} frames")

    columns = 4
    cell = 300
    rows = (len(preview_frames) + columns - 1) // columns
    sheet = checkerboard((columns * cell, rows * cell))
    draw = ImageDraw.Draw(sheet)
    for index, (label, frame) in enumerate(preview_frames):
        preview = frame.copy()
        preview.thumbnail((cell - 20, cell - 42), Image.Resampling.LANCZOS)
        x = (index % columns) * cell
        y = (index // columns) * cell
        sheet.paste(preview, (x + (cell - preview.width) // 2, y + 32), preview)
        draw.text((x + 8, y + 8), label, fill=(20, 20, 20))
    contact = PREVIEW_DIR / "skill-fx-contact.png"
    sheet.save(contact)
    report["contact_sheet"] = str(contact.relative_to(ROOT))
    REPORT.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"contact: {contact}")


if __name__ == "__main__":
    main()
