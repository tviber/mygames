from __future__ import annotations

import argparse
import base64
import io
import json
import os
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

import requests
from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[2]
SOURCE_DIR = ROOT / "original" / "mappic"
WORK_DIR = ROOT / "analysis" / "map-art"
REF_DIR = WORK_DIR / "refs"
RAW_DIR = WORK_DIR / "raw"
ATLAS_OUT = ROOT / "godot" / "assets" / "maps" / "tilesets"
REPORT_PATH = WORK_DIR / "atlas-generation.json"

ENDPOINT = "http://127.0.0.1:3425/v1/images/edits"
MODEL = "gptfree-pool/gpt-image-2.6-flare"
SOURCE_COLUMNS = 8
SOURCE_ROWS = 16
SOURCE_TILE = 16
OUTPUT_SIZE = "1024x2048"

ATLAS_DESCRIPTIONS = {
    1: "gatehouse halls of cream limestone, sapphire-blue banners, teal water and warm gold trim",
    2: "clocktower and royal halls of pale blue-gray stone, sapphire glass, brass mechanisms and crimson carpet",
    3: "catacomb library interiors of warm ivory masonry, honey oak shelves, amber candlelight, deep red carpet and jewel-toned stained glass",
    4: "gallery vaults of amethyst stone, moonlit blue glass, silver ironwork and antique gold ornaments",
    5: "an ornate throne gallery of violet marble, royal purple drapery, crimson carpet, gold filigree and luminous jewel-toned windows",
}

BASE_PROMPT = (
    "Faithful high-resolution remake of the supplied classic mobile JRPG tile atlas. "
    "The reference is exactly {columns} columns by {rows} rows, a sheet of individual 16 by 16 game tiles. "
    "Preserve the exact {columns} by {rows} cell layout and preserve the meaning, object silhouette, "
    "orientation, occupancy, transparency and approximate composition of every cell in the same slot. "
    "This is a game tile atlas, not a continuous illustration: each cell must read within its own cell "
    "boundaries and must not borrow, extend, merge or drift artwork into a neighboring cell. "
    "Redraw it as a polished hand-painted 2D Japanese anime-fantasy RPG castle atlas in {description}. "
    "Use bright saturated color, clean dark ink outlines, fine readable material detail, luminous highlights, "
    "a friendly classic JRPG mood, and absolutely no murky grimdark shading. "
    "Lift the value of dark source areas while preserving their hue and contrast against neighboring tiles. "
    "Floors, walls, stairs, doors, columns, statues, carpets, water, windows and props must keep their "
    "original direction and approximate shape. Keep transparent and empty cells flat uniform #ff00ff. "
    "Do not draw grid lines, separators, labels, numbers, text, characters, creatures, UI, border or watermark. "
    "Output one single {columns} columns by {rows} rows atlas in exactly the same order as the reference."
)


def build_reference(atlas_id: int) -> Path:
    source = Image.open(SOURCE_DIR / f"{atlas_id}.png").convert("RGBA")
    canvas = Image.new("RGBA", (SOURCE_COLUMNS * SOURCE_TILE, SOURCE_ROWS * SOURCE_TILE), (0, 0, 0, 0))
    canvas.alpha_composite(source.crop((0, 0, min(source.width, canvas.width), min(source.height, canvas.height))))
    magenta = Image.new("RGBA", canvas.size, (255, 0, 255, 255))
    magenta.alpha_composite(canvas)
    reference = magenta.convert("RGB").resize((1024, 2048), Image.Resampling.NEAREST)
    REF_DIR.mkdir(parents=True, exist_ok=True)
    path = REF_DIR / f"atlas-{atlas_id}-ref-8x16.png"
    reference.save(path, optimize=True)
    return path


def decode_response(payload: dict) -> bytes:
    item = (payload.get("data") or [{}])[0]
    if item.get("b64_json"):
        return base64.b64decode(item["b64_json"])
    if item.get("url"):
        response = requests.get(item["url"], timeout=180)
        response.raise_for_status()
        return response.content
    raise RuntimeError("Image response contained neither b64_json nor url")


def generate_atlas(atlas_id: int, force: bool) -> Path:
    output_path = RAW_DIR / f"atlas-{atlas_id}-8x16.png"
    response_path = RAW_DIR / f"atlas-{atlas_id}-response.json"
    if output_path.exists() and output_path.stat().st_size > 4096 and not force:
        print(f"atlas {atlas_id}: reuse {output_path.relative_to(ROOT)}", flush=True)
        return output_path

    reference_path = build_reference(atlas_id)
    prompt = BASE_PROMPT.format(
        columns=SOURCE_COLUMNS,
        rows=SOURCE_ROWS,
        description=ATLAS_DESCRIPTIONS[atlas_id],
    )
    with reference_path.open("rb") as image_file:
        response = requests.post(
            ENDPOINT,
            headers={
                "Authorization": "Bearer magpie",
                "x-openai-actor-authorization": "magpie",
            },
            files={"image": (reference_path.name, image_file, "image/png")},
            data={
                "model": MODEL,
                "prompt": prompt,
                "size": OUTPUT_SIZE,
                "quality": "high",
                "n": "1",
                "output_format": "png",
            },
            timeout=900,
        )
    response.raise_for_status()
    payload = response.json()
    image_bytes = decode_response(payload)
    if len(image_bytes) < 4096:
        raise RuntimeError(f"Atlas {atlas_id} payload is suspiciously small: {len(image_bytes)} bytes")
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(image_bytes)
    response_path.write_text(json.dumps(payload), encoding="utf-8")
    with Image.open(io.BytesIO(image_bytes)) as raw:
        print(
            f"atlas {atlas_id}: generated {raw.size[0]}x{raw.size[1]} "
            f"({len(image_bytes) / 1024 / 1024:.2f} MiB) -> {output_path.relative_to(ROOT)}",
            flush=True,
        )
    return output_path


def normalize_atlas(atlas_id: int, raw_path: Path, cell_size: int = 64) -> dict:
    source = Image.open(SOURCE_DIR / f"{atlas_id}.png").convert("RGBA")
    raw = Image.open(raw_path).convert("RGB").resize((1024, 2048), Image.Resampling.LANCZOS)
    target = Image.new(
        "RGBA",
        (SOURCE_COLUMNS * cell_size, SOURCE_ROWS * cell_size),
        (0, 0, 0, 0),
    )
    source_cell = 128
    for row in range(SOURCE_ROWS):
        if row * SOURCE_TILE >= source.height:
            continue
        for column in range(SOURCE_COLUMNS):
            source_tile = Image.new("RGBA", (SOURCE_TILE, SOURCE_TILE), (0, 0, 0, 0))
            crop = source.crop(
                (
                    column * SOURCE_TILE,
                    row * SOURCE_TILE,
                    min((column + 1) * SOURCE_TILE, source.width),
                    min((row + 1) * SOURCE_TILE, source.height),
                )
            )
            source_tile.alpha_composite(crop)
            if not source_tile.getchannel("A").getbbox():
                continue
            generated = raw.crop(
                (
                    column * source_cell,
                    row * source_cell,
                    (column + 1) * source_cell,
                    (row + 1) * source_cell,
                )
            ).convert("RGBA")
            generated = generated.resize((cell_size, cell_size), Image.Resampling.LANCZOS)
            alpha = source_tile.getchannel("A").resize((cell_size, cell_size), Image.Resampling.LANCZOS)
            generated.putalpha(alpha)
            target.alpha_composite(generated, (column * cell_size, row * cell_size))
    ATLAS_OUT.mkdir(parents=True, exist_ok=True)
    target_path = ATLAS_OUT / f"atlas-{atlas_id}.png"
    target.save(target_path, optimize=True)

    preview = Image.new("RGBA", target.size, (244, 238, 222, 255))
    preview.alpha_composite(target)
    preview_path = WORK_DIR / f"atlas-{atlas_id}-processed.png"
    preview.convert("RGB").save(preview_path, optimize=True)
    return {
        "atlas_id": atlas_id,
        "raw": str(raw_path.relative_to(ROOT)),
        "processed": str(target_path.relative_to(ROOT)),
        "processed_size": list(target.size),
        "bytes": target_path.stat().st_size,
    }


def make_contact_sheet(results: list[dict]) -> None:
    if not results:
        return
    margin = 18
    width = 280
    height = 560
    sheet = Image.new("RGB", (width * len(results), height + 36), (24, 27, 34))
    draw = ImageDraw.Draw(sheet)
    for index, result in enumerate(results):
        atlas_id = result["atlas_id"]
        image = Image.open(WORK_DIR / f"atlas-{atlas_id}-processed.png").convert("RGB")
        image.thumbnail((width - 2 * margin, height - 2 * margin), Image.Resampling.LANCZOS)
        x = index * width + (width - image.width) // 2
        y = 32 + (height - image.height) // 2
        sheet.paste(image, (x, y))
        draw.text((index * width + margin, 9), f"atlas {atlas_id}", fill=(246, 236, 213))
    sheet.save(WORK_DIR / "atlases-processed-contact.png", optimize=True)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--concurrency", type=int, default=2)
    parser.add_argument("--skip-generate", action="store_true")
    args = parser.parse_args()

    WORK_DIR.mkdir(parents=True, exist_ok=True)
    RAW_DIR.mkdir(parents=True, exist_ok=True)

    raw_paths: dict[int, Path] = {}
    if not args.skip_generate:
        with ThreadPoolExecutor(max_workers=max(1, min(3, args.concurrency))) as executor:
            futures = {
                executor.submit(generate_atlas, atlas_id, args.force): atlas_id
                for atlas_id in range(1, 6)
            }
            for future in as_completed(futures):
                atlas_id = futures[future]
                raw_paths[atlas_id] = future.result()
    else:
        for atlas_id in range(1, 6):
            raw_paths[atlas_id] = RAW_DIR / f"atlas-{atlas_id}-8x16.png"

    results = [normalize_atlas(atlas_id, raw_paths[atlas_id]) for atlas_id in range(1, 6)]
    make_contact_sheet(results)
    report = {
        "generated_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "model": MODEL,
        "size_requested": OUTPUT_SIZE,
        "results": results,
    }
    REPORT_PATH.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"processed {len(results)} atlases; report {REPORT_PATH.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
