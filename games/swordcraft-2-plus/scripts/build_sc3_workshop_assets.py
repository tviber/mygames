#!/usr/bin/env python3
"""Package independently extracted SC3 rules and original glyph name bitmaps."""
import hashlib
import json
from pathlib import Path
import shutil
import struct

from build_sc2_font_extension import LOW3, HIGH3, location, parse_name, sc3_glyph_as_sc2
from extract_sc3_database import decode_sc3_str

ROOT = Path(__file__).resolve().parent.parent


def main():
    from PIL import Image
    source = ROOT / "analysis/sc3_forging_rules.json"
    report = json.loads(source.read_text())
    rom = (ROOT / ".tools/sc3-original.gba").read_bytes()
    assert hashlib.sha256(rom).hexdigest() == report["source_sc3_sha256"]
    destination = ROOT / "godot/data/sc3_forging"
    for kind in ("materials", "weapons", "arts", "effects"):
        (destination / "names" / kind).mkdir(parents=True, exist_ok=True)
        for row in report[kind]:
            target = destination / "names" / kind / f"{row['id']:03d}.png"
            shutil.copyfile(ROOT / row["name_image"], target)
            row["name_image"] = "res://" + str(target.relative_to(ROOT / "godot"))
    report["ores"] = []
    (destination / "names/ores").mkdir(parents=True, exist_ok=True)
    for item_id in range(50, 90):
        address = 0xBBCA9C + item_id * 0x54
        raw = rom[address:address + 0x54]
        codes = parse_name(raw[:18])
        image = Image.new("RGBA", (len(codes) * 12, 12), (0, 0, 0, 0))
        for col, code in enumerate(codes):
            index = struct.unpack_from("<H", rom, location(code, LOW3, HIGH3))[0] - 1
            bitmap = sc3_glyph_as_sc2(rom, index)
            for y in range(12):
                pixels = bitmap[y * 2] << 8 | bitmap[y * 2 + 1]
                for x in range(12):
                    if pixels & (0x8000 >> x):
                        image.putpixel((col * 12 + x, y), (36, 30, 22, 255))
        path = destination / "names/ores" / f"{item_id:03d}.png"
        image.save(path)
        report["ores"].append({"id": item_id, "name": decode_sc3_str(raw[:18]), "raw_hex": raw.hex(),
                               "name_image": "res://" + str(path.relative_to(ROOT / "godot"))})
    report["host_package"] = {"rules_source_sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
                               "scope": "Rules and exact name glyphs; no acquisition or story gate is asserted."}
    (destination / "rules.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print("SC3_WORKSHOP_ASSETS_READY 431 exact source names")


if __name__ == "__main__":
    main()
