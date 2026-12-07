from __future__ import annotations

import importlib.util
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / "analysis" / "godot-art-work" / "raw" / "reference-edit"
PREVIEWS = ROOT / "analysis" / "godot-art-work" / "previews"
ENEMY_OUT = ROOT / "godot" / "assets" / "enemies"
TILESET_OUT = ROOT / "godot" / "assets" / "maps" / "tilesets"
ORIGINAL_ATLAS_DIR = ROOT / "original" / "mappic"
REPORT_PATH = ROOT / "analysis" / "godot-art-work" / "reference-process-report.json"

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

TILE_SIZE = 64
ATLAS_COLUMNS = 8
ATLAS_ROWS = 16
TILE_SEAM_TRIM = 4


def _load_process_module():
    path = Path(__file__).with_name("process-art.py")
    spec = importlib.util.spec_from_file_location("process_art_shared", path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


PROCESS_ART = _load_process_module()


def save_preview(image: Image.Image, path: Path, background=(238, 233, 220)) -> None:
    checker = Image.new("RGB", image.size, background)
    draw = ImageDraw.Draw(checker)
    checker_size = 24
    for y in range(0, image.height, checker_size):
        for x in range(0, image.width, checker_size):
            if (x // checker_size + y // checker_size) % 2:
                draw.rectangle(
                    (x, y, x + checker_size - 1, y + checker_size - 1),
                    fill=(222, 216, 202),
                )
    checker.paste(image.convert("RGBA"), (0, 0), image.convert("RGBA"))
    path.parent.mkdir(parents=True, exist_ok=True)
    checker.save(path, optimize=True)


def process_enemy(enemy_id: str) -> dict:
    source_path = RAW / f"{enemy_id}.png"
    if not source_path.exists():
        raise FileNotFoundError(source_path)
    with Image.open(source_path) as raw:
        matted = PROCESS_ART.magenta_matte(raw.convert("RGBA"))
        source_size = list(raw.size)
    output = PROCESS_ART.fit_bottom_center(
        matted,
        canvas_size=1024,
        max_width=1000,
        max_height=1000,
        bottom_margin=12,
    )
    target = ENEMY_OUT / f"{enemy_id}.png"
    target.parent.mkdir(parents=True, exist_ok=True)
    PROCESS_ART.save_rgba(output, target)
    alpha = np.asarray(output.getchannel("A"))
    return {
        "source": str(source_path.relative_to(ROOT)),
        "source_size": source_size,
        "output": str(target.relative_to(ROOT)),
        "transparent_fraction": round(float(np.mean(alpha == 0)), 4),
    }


def source_tile(atlas: Image.Image, column: int, row: int) -> Image.Image | None:
    left = column * 16
    top = row * 16
    if top >= atlas.height:
        return None
    tile = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    cropped = atlas.crop((left, top, left + 16, min(top + 16, atlas.height)))
    tile.alpha_composite(cropped, (0, 0))
    return tile


def process_tileset(atlas_id: int) -> dict:
    original = Image.open(ORIGINAL_ATLAS_DIR / f"{atlas_id}.png").convert("RGBA")
    output = Image.new(
        "RGBA",
        (ATLAS_COLUMNS * TILE_SIZE, ATLAS_ROWS * TILE_SIZE),
        (0, 0, 0, 0),
    )
    missing_cells = 0
    generated_cells = 0
    for half, start_row in (("top", 0), ("bottom", 8)):
        source_path = RAW / f"atlas-{atlas_id}-{half}.png"
        if not source_path.exists():
            raise FileNotFoundError(source_path)
        with Image.open(source_path) as raw:
            generated = PROCESS_ART.magenta_matte(raw.convert("RGBA"))
        if generated.size != (1024, 1024):
            generated = generated.resize((1024, 1024), Image.Resampling.LANCZOS)
        for row in range(8):
            for column in range(8):
                original_tile = source_tile(original, column, start_row + row)
                if original_tile is None:
                    missing_cells += 1
                    continue
                original_alpha = np.asarray(original_tile.getchannel("A"))
                if not np.any(original_alpha > 8):
                    missing_cells += 1
                    continue

                cell = generated.crop(
                    (
                        column * 128,
                        row * 128,
                        (column + 1) * 128,
                        (row + 1) * 128,
                    )
                )
                if float(np.mean(original_alpha > 8)) >= 0.999:
                    cell = cell.crop(
                        (
                            TILE_SEAM_TRIM,
                            TILE_SEAM_TRIM,
                            128 - TILE_SEAM_TRIM,
                            128 - TILE_SEAM_TRIM,
                        )
                    )
                cell = cell.resize((TILE_SIZE, TILE_SIZE), Image.Resampling.LANCZOS)
                alpha = (
                    original_tile.getchannel("A")
                    .resize((TILE_SIZE, TILE_SIZE), Image.Resampling.NEAREST)
                )
                cell.putalpha(alpha)
                output.alpha_composite(
                    cell,
                    (column * TILE_SIZE, (start_row + row) * TILE_SIZE),
                )
                generated_cells += 1

    TILESET_OUT.mkdir(parents=True, exist_ok=True)
    target = TILESET_OUT / f"atlas-{atlas_id}.png"
    PROCESS_ART.save_rgba(output, target)
    save_preview(
        output,
        PREVIEWS / f"tileset-{atlas_id}-preview.png",
    )
    alpha = np.asarray(output.getchannel("A"))
    return {
        "source_atlas": f"original/mappic/{atlas_id}.png",
        "generated_cells": generated_cells,
        "missing_or_empty_cells": missing_cells,
        "output": str(target.relative_to(ROOT)),
        "output_size": list(output.size),
        "transparent_fraction": round(float(np.mean(alpha == 0)), 4),
    }


def make_atlas_contact_sheet(paths: list[Path], target: Path) -> None:
    cell_width = 240
    cell_height = 450
    sheet = Image.new(
        "RGB",
        (cell_width * len(paths), cell_height),
        (28, 30, 36),
    )
    draw = ImageDraw.Draw(sheet)
    for index, path in enumerate(paths):
        image = Image.open(path).convert("RGBA")
        image.thumbnail(
            (cell_width - 20, cell_height - 40),
            Image.Resampling.LANCZOS,
        )
        background = Image.new("RGBA", image.size, (225, 220, 207, 255))
        background.alpha_composite(image)
        sheet.paste(
            background.convert("RGB"),
            (index * cell_width + 10, 30),
        )
        draw.text((index * cell_width + 10, 8), path.stem, fill=(255, 255, 255))
    sheet.save(target)


def main() -> None:
    report = {}
    for enemy_id in ENEMY_IDS:
        try:
            report[f"enemy:{enemy_id}"] = process_enemy(enemy_id)
            print(f"enemy {enemy_id} ok")
        except Exception as error:
            report[f"enemy:{enemy_id}"] = f"ERROR: {error}"
            print(f"enemy {enemy_id} ERROR: {error}")

    atlas_paths = []
    for atlas_id in range(1, 6):
        try:
            report[f"tileset:{atlas_id}"] = process_tileset(atlas_id)
            atlas_paths.append(PREVIEWS / f"tileset-{atlas_id}-preview.png")
            print(f"tileset {atlas_id} ok")
        except Exception as error:
            report[f"tileset:{atlas_id}"] = f"ERROR: {error}"
            print(f"tileset {atlas_id} ERROR: {error}")

    if atlas_paths:
        make_atlas_contact_sheet(
            atlas_paths,
            ROOT / "analysis" / "godot-art-work" / "tileset-contact.png",
        )
    REPORT_PATH.parent.mkdir(parents=True, exist_ok=True)
    REPORT_PATH.write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"Report: {REPORT_PATH}")


if __name__ == "__main__":
    main()
