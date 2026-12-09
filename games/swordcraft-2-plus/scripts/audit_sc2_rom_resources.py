#!/usr/bin/env python3
"""Export a lossless, provenance-bearing SC2 resource inventory.

This is deliberately not a world generator.  CG4/SC4/MD storage order does
not establish room names, event order, tile-bank bindings, or exit targets.
The export preserves those unknowns instead of inventing them.  It does not
write any Godot runtime data or overwrite the existing game's art.
"""

from __future__ import annotations

import argparse
import collections
import hashlib
import json
import struct
from pathlib import Path

from PIL import Image, ImageDraw

from extract_gba_rom import decompress_lz77_10, load_rom_bytes, parse_gba_header


ROOT = Path(__file__).resolve().parent.parent
MAGICS = (b"CG4 ", b"SC4 ", b"MD  ")


def write_json(path: Path, value: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def scan_archives(rom: bytes) -> list[dict]:
    """Validate Flight-Plan count/version + shift + offset/size tables.

    Unlike CG4/SC4 adjacency, these offsets are explicit ROM descriptors.
    Zero-length entries are retained and not mistaken for unique assets.
    """
    archives = []
    for base in range(0x1000, len(rom) - 32, 16):
        count_version, shift = struct.unpack_from("<II", rom, base)
        if count_version >> 16 != 1 or shift != 4:
            continue
        count = count_version & 0xFFFF
        if not 1 <= count <= 10000 or base + 8 + count * 8 > len(rom):
            continue
        first, _ = struct.unpack_from("<II", rom, base + 8)
        if not 8 + count * 8 <= first * 16 <= 16 + count * 8:
            continue
        entries, previous_end, valid = [], base + 8 + count * 8, True
        for index in range(count):
            relative, size_units = struct.unpack_from("<II", rom, base + 8 + index * 8)
            start, size = base + relative * 16, size_units * 16
            if start < previous_end or start + size > len(rom):
                valid = False
                break
            previous_end = start + size
            entries.append({"index": index, "table_entry_offset": f"0x{base + 8 + index * 8:08X}",
                            "rom_offset": f"0x{start:08X}", "stored_size_bytes": size,
                            "relative_offset_units": relative, "size_units": size_units})
        if valid:
            archives.append({"rom_offset": f"0x{base:08X}", "count": count, "offset_unit_shift": shift,
                             "version": count_version >> 16, "end_offset": f"0x{previous_end:08X}",
                             "entries": entries})
    return archives


def scan_resources(rom: bytes) -> list[dict]:
    blocks = []
    offset = 0x1000
    while offset + 8 < len(rom):
        result = decompress_lz77_10(rom, offset) if rom[offset] == 0x10 else None
        if result:
            raw, compressed_size = result
            if raw[:4] in MAGICS:
                blocks.append({"offset": offset, "raw": raw, "compressed_size": compressed_size})
            offset = (offset + compressed_size + 3) & ~3
        else:
            offset += 4
    return blocks


def palette_value(value: int, transparent: bool = False) -> tuple[int, int, int, int]:
    return ((value & 31) * 255 // 31, (value >> 5 & 31) * 255 // 31,
            (value >> 10 & 31) * 255 // 31, 0 if transparent else 255)


def render_tiles(raw: bytes, columns: int, palette_bank: int = 0) -> Image.Image:
    tile_bytes, palette_bytes, tile_count, _, tile_offset, palette_offset = struct.unpack_from("<6I", raw, 0x14)
    tile_count = min(tile_count, tile_bytes // 32)
    if tile_offset + tile_bytes > len(raw) or palette_offset + palette_bytes > len(raw):
        raise ValueError("CG4 bounds exceed decompressed resource")
    if (palette_bank + 1) * 32 > palette_bytes:
        raise ValueError("CG4 palette bank does not exist")
    palette = [palette_value(struct.unpack_from("<H", raw, palette_offset + palette_bank * 32 + i * 2)[0], i == 0)
               for i in range(16)]
    image = Image.new("RGBA", (columns * 8, ((tile_count + columns - 1) // columns) * 8))
    pixels = image.load()
    for tile in range(tile_count):
        left, top = tile % columns * 8, tile // columns * 8
        start = tile_offset + tile * 32
        for y in range(8):
            for pair in range(4):
                value = raw[start + y * 4 + pair]
                pixels[left + pair * 2, top + y] = palette[value & 15]
                pixels[left + pair * 2 + 1, top + y] = palette[value >> 4]
    return image


def md_preview(values: list[int], columns: int, rows: int) -> Image.Image:
    """Show distinct raw values, not a claim about walkability."""
    image = Image.new("RGB", (columns, rows))
    colors = []
    for value in values:
        if value == 0:
            colors.append((238, 232, 198))
        elif value == 7:
            colors.append((39, 42, 51))
        else:
            colors.append((64 + ((value * 71) & 127), 64 + ((value * 53) & 127), 64 + ((value * 29) & 127)))
    image.putdata(colors)
    return image.resize((columns * 4, rows * 4), Image.Resampling.NEAREST)


def contact_sheet(entries: list[tuple[str, Path]], destination: Path, cell_width: int = 180,
                  cell_height: int = 160, columns: int = 6) -> None:
    sheet = Image.new("RGB", (columns * cell_width, ((len(entries) + columns - 1) // columns) * cell_height), "#161923")
    draw = ImageDraw.Draw(sheet)
    for i, (label, path) in enumerate(entries):
        image = Image.open(path).convert("RGBA")
        image.thumbnail((cell_width - 12, cell_height - 28), Image.Resampling.NEAREST)
        left, top = (i % columns) * cell_width, (i // columns) * cell_height
        sheet.paste(image, (left + (cell_width - image.width) // 2, top + 24), image)
        draw.text((left + 5, top + 5), label, fill="#eeeecc")
    sheet.save(destination)


def export(rom_path: Path, out: Path) -> dict:
    rom, member = load_rom_bytes(rom_path)
    header = parse_gba_header(rom)
    if header["game_code"] not in ("BSKJ", "B2SE"):
        raise ValueError(f"Expected SC2, got {header['game_code']}")
    blocks = scan_resources(rom)
    out.mkdir(parents=True, exist_ok=True)
    for name in ("md", "sc4", "sprites", "animation"):
        (out / name).mkdir(exist_ok=True)
    inventory, maps, sheets = [], [], []
    sheet_contacts, md_contacts = [], []
    for block_index, block in enumerate(blocks):
        offset, raw = block["offset"], block["raw"]
        magic = raw[:4].decode("ascii").strip()
        meta = {"resource_index": block_index, "kind": magic, "rom_offset": f"0x{offset:08X}",
                "compressed_bytes": block["compressed_size"], "decompressed_bytes": len(raw),
                "decompressed_sha256": digest(raw), "header_hex": raw[:48].hex(),
                "shared_format_header_hex": raw[4:12].hex()}
        if magic == "CG4":
            tile_bytes, palette_bytes, tile_count, palette_colors, tile_offset, palette_offset = struct.unpack_from("<6I", raw, 0x14)
            meta.update(tile_count=tile_count, tile_bytes=tile_bytes, palette_bytes=palette_bytes,
                        palette_colors=palette_colors, tile_offset=tile_offset, palette_offset=palette_offset)
            if 48 <= tile_count <= 144 and palette_colors == 16:
                sheet_id = len(sheets)
                name = f"sheet_{sheet_id:03d}_{offset:08X}"
                p4, p8 = out / "sprites" / f"{name}_tw4.png", out / "sprites" / f"{name}_tw8.png"
                render_tiles(raw, 4).save(p4)
                render_tiles(raw, 8).save(p8)
                sheets.append({"scan_index": sheet_id, "rom_offset": meta["rom_offset"],
                               "decompressed_sha256": meta["decompressed_sha256"],
                               "tile_count": tile_count, "tw4_preview": str(p4.relative_to(out)),
                               "tw8_preview": str(p8.relative_to(out)), "character_identity": None,
                               "animation_layout": None,
                               "interpretation": "4/8 columns are diagnostic tile arrangements; neither proves an OBJ frame or identity"})
                sheet_contacts.append((f"{sheet_id:03d} @{offset:08X}", p4))
        elif magic == "SC4":
            width, height, tile_bytes, stored_bytes, tile_offset = struct.unpack_from("<HHHHI", raw, 0x14)
            meta.update(width=width, height=height, tile_bytes=tile_bytes,
                        stored_bytes=stored_bytes, tile_offset=tile_offset)
            # Preserve literal entries; do not choose an unproven tile bank.
            path = out / "sc4" / f"sc4_{offset:08X}.bin"
            path.write_bytes(raw)
            meta["raw_file"] = str(path.relative_to(out))
        elif magic == "MD":
            columns, rows, data_size, data_offset = struct.unpack_from("<BBHI", raw, 0x10)
            if len(raw) != data_offset + data_size or columns * rows * 2 != data_size:
                raise ValueError(f"Inconsistent MD header at {offset:#x}")
            values = list(struct.unpack_from(f"<{columns * rows}H", raw, data_offset))
            counts = collections.Counter(values)
            name = f"md_{len(maps):03d}_{offset:08X}"
            raw_path, json_path, preview_path = (out / "md" / f"{name}{suffix}" for suffix in (".bin", ".json", ".png"))
            raw_path.write_bytes(raw)
            # Adjacent SC4s are evidence of storage only, not a descriptor.
            sc_indices = []
            cursor = block_index - 1
            while cursor >= 0 and blocks[cursor]["raw"][:4] == b"SC4 ":
                sc_indices.append(cursor)
                cursor -= 1
            sc_indices.reverse()
            cg_indices = []
            while cursor >= 0 and blocks[cursor]["raw"][:4] == b"CG4 ":
                cg_indices.append(cursor)
                cursor -= 1
            cg_indices.reverse()
            record = {"md_index": len(maps), "rom_offset": meta["rom_offset"],
                      "decompressed_sha256": meta["decompressed_sha256"],
                      "native_cell_pixels": 8, "columns": columns, "rows": rows,
                      "native_width": columns * 8, "native_height": rows * 8,
                      "data_offset": data_offset, "data_bytes": data_size,
                      "raw_file": str(raw_path.relative_to(out)), "attributes_file": str(json_path.relative_to(out)),
                      "preview_file": str(preview_path.relative_to(out)),
                      "values": [[value, count] for value, count in sorted(counts.items())],
                      "immediately_preceding_sc4_offsets": [f"0x{blocks[j]['offset']:08X}" for j in sc_indices],
                      "preceding_cg4_run_offsets": [f"0x{blocks[j]['offset']:08X}" for j in cg_indices],
                      "map_name": None, "event_room_id": None, "exits": None,
                      "binding_status": "storage adjacency only; script/resource descriptor not decoded",
                      "attribute_semantics": "unknown; u16 preserved without conversion or connected-component filtering"}
            write_json(json_path, {"source_rom_sha256": digest(rom), "source_offset": meta["rom_offset"],
                                   "columns": columns, "rows": rows, "native_cell_pixels": 8,
                                   "attribute_u16_rows": [values[y * columns:(y + 1) * columns] for y in range(rows)]})
            md_preview(values, columns, rows).save(preview_path)
            maps.append(record)
            md_contacts.append((f"{len(maps)-1:03d} @{offset:08X}", preview_path))
            meta.update(columns=columns, rows=rows, data_offset=data_offset, data_bytes=data_size,
                        native_cell_pixels=8, raw_file=str(raw_path.relative_to(out)))
        inventory.append(meta)
    format_counts = collections.Counter(item["shared_format_header_hex"] for item in inventory if item["kind"] == "SC4")
    summary = {"source": {**header, "archive": rom_path.name, "member": member, "sha256": digest(rom)},
               "scope": "4-byte-aligned valid LZ77 resources found from ROM 0x1000; no claim of exhaustive uncompressed resource coverage",
               "counts": dict(collections.Counter(item["kind"] for item in inventory)),
               "single_palette_sprite_candidates": len(sheets),
               "sc4_shared_header_counts": dict(format_counts),
               "interpretation_limits": ["MD sequence numbers are file-scan indices, not original event room IDs",
                                          "CG4/SC4 bytes 4:12 are shared format headers, not matching resource identifiers",
                                          "MD high/low attribute-byte semantics need engine/script verification",
                                          "SC4 pixel dimensions can differ across layers; do not silently drop smaller layers",
                                          "Map names, exits, spawns, layer order, CG4 binding and OBJ animation remain unproven"]}
    write_json(out / "inventory.json", {**summary, "resources": inventory})
    write_json(out / "maps.json", {"source_rom_sha256": digest(rom), "maps": maps})
    write_json(out / "sprite_candidates.json", {"source_rom_sha256": digest(rom), "sheets": sheets})
    for page, start in enumerate(range(0, len(sheet_contacts), 60)):
        contact_sheet(sheet_contacts[start:start + 60], out / f"sprite_contact_{page:02d}.png")
    for page, start in enumerate(range(0, len(md_contacts), 60)):
        contact_sheet(md_contacts[start:start + 60], out / f"md_contact_{page:02d}.png")
    # Existing prototype's portrait indices, reproduced as diagnostic evidence.
    # Their semantic character identities are intentionally not assigned.
    portrait_indices = list(range(8, 21))
    portrait_sheet = Image.new("RGBA", (7 * 160, 2 * 240), "#191923")
    draw = ImageDraw.Draw(portrait_sheet)
    for cell, sheet_index in enumerate(portrait_indices):
        candidate = sheets[sheet_index]
        image = Image.open(out / candidate["tw8_preview"]).convert("RGBA")
        image = image.crop((0, 0, 64, min(96, image.height)))
        image = image.resize((image.width * 2, image.height * 2), Image.Resampling.NEAREST)
        left, top = cell % 7 * 160, cell // 7 * 240
        portrait_sheet.alpha_composite(image, (left + 16, top + 28))
        draw.text((left + 4, top + 6), f"{sheet_index:03d} {candidate['rom_offset']}", fill="white")
    portrait_sheet.convert("RGB").save(out / "portrait_candidates.png")
    archives = scan_archives(rom)
    archive_bases = {int(archive["rom_offset"], 16) for archive in archives}
    by_offset = {item["rom_offset"]: item for item in inventory}
    for archive in archives:
        kinds = collections.Counter()
        for entry in archive["entries"]:
            offset, size = int(entry["rom_offset"], 16), entry["stored_size_bytes"]
            if size == 0:
                entry["kind"] = "empty"
                continue
            if offset in archive_bases:
                entry["kind"] = "archive"
                continue
            stored = rom[offset:offset + size]
            result = decompress_lz77_10(rom, offset) if rom[offset] == 0x10 else None
            raw = result[0] if result else stored
            entry["compressed_lz77"] = bool(result)
            entry["stored_sha256"] = digest(stored)
            entry["payload_sha256"] = digest(raw)
            entry["header_hex"] = raw[:48].hex()
            entry["kind"] = raw[:4].decode("ascii", errors="replace").strip()
            kinds[entry["kind"]] += 1
            if entry["rom_offset"] in by_offset:
                entry["lz77_inventory_resource_index"] = by_offset[entry["rom_offset"]]["resource_index"]
            if raw[:4] in (b"SCA ", b"PAL ", b"PLA ", b"ANP "):
                path = out / "animation" / f"{entry['kind'].lower()}_{offset:08X}.bin"
                path.write_bytes(raw)
                entry["raw_file"] = str(path.relative_to(out))
        archive["kind_counts"] = dict(kinds)
    write_json(out / "archive_inventory.json", {"source_rom_sha256": digest(rom),
               "format": "u16le count; u16le version=1; u32le offset_unit_shift=4; count pairs of u32le relativeOffsetUnits,sizeUnits; base + (offsetUnits << shift)",
               "validation": "16-byte aligned candidates with exact table size, monotonic nonoverlapping payload extents, all bounds within ROM",
               "archives": archives})
    summary["explicit_archive_tables"] = len(archives)
    map_archive = next(archive for archive in archives if archive["rom_offset"] == "0x00C099C0")
    summary["map_archive_counts"] = map_archive["kind_counts"]
    write_json(out / "inventory.json", {**summary, "resources": inventory})
    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rom", nargs="?", type=Path)
    parser.add_argument("--out", type=Path, default=ROOT / "analysis" / "sc2_resource_audit")
    args = parser.parse_args()
    rom_path = args.rom or next((ROOT / "original").glob("*铸剑物语+2*.zip"))
    print(json.dumps(export(rom_path, args.out), ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
