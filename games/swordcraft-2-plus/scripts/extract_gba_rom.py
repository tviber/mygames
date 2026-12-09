#!/usr/bin/env python3
"""
Phase 0 GBA ROM Inspector & Flight-Plan CG4 / CG8 / PAL / LZ77 Asset Extractor
for Summon Night: Swordcraft Story 2 (BSKJ) & Swordcraft Story 3: Hajimari no Ishi (B3CJ).

Decodes Flight-Plan's self-contained CG4 / CG8 headers:
  0x00: "CG4 " / "CG8 "
  0x14: uint32 tile_data_size
  0x18: uint32 palette_size
  0x1C: uint32 tile_count
  0x20: uint32 palette_colors
  0x24: uint32 tile_data_offset
  0x28: uint32 palette_offset

Usage:
  python3 scripts/extract_gba_rom.py <rom_or_zip_path> [--out analysis/rom_extract] [--max-cg 80]
"""

from __future__ import annotations

import argparse
import json
import struct
import zipfile
import zlib
from pathlib import Path
from typing import Any

try:
    from PIL import Image
except ImportError:
    Image = None


KNOWN_GAME_CODES = {
    "BSKJ": "Summon Night: Craft Sword Monogatari 2 (JP / CN Patch)",
    "B2SE": "Summon Night: Swordcraft Story 2 (US)",
    "B3CJ": "Summon Night: Craft Sword Monogatari - Hajimari no Ishi (JP / CN Patch)",
}


def load_rom_bytes(path: Path) -> tuple[bytes, str]:
    if path.suffix.lower() == ".zip":
        with zipfile.ZipFile(path, "r") as zf:
            gba_members = [m for m in zf.namelist() if m.lower().endswith(".gba")]
            if not gba_members:
                raise ValueError(f"No .gba file found inside archive: {path}")
            member = gba_members[0]
            return zf.read(member), member
    return path.read_bytes(), path.name


def parse_gba_header(rom: bytes) -> dict[str, Any]:
    if len(rom) < 0xC0:
        raise ValueError("File is smaller than a valid GBA ROM header (192 bytes).")
    title = rom[0xA0:0xAC].split(b"\x00")[0].decode("ascii", errors="replace").strip()
    game_code = rom[0xAC:0xB0].decode("ascii", errors="replace").strip()
    maker_code = rom[0xB0:0xB2].decode("ascii", errors="replace").strip()
    fixed_val = rom[0xB2]
    version = rom[0xBC]
    header_chk = rom[0xBD]
    calc_chk = 0
    for b in rom[0xA0:0xBD]:
        calc_chk = (calc_chk - b) & 0xFF
    calc_chk = (calc_chk - 0x19) & 0xFF
    return {
        "title": title,
        "game_code": game_code,
        "known_game": KNOWN_GAME_CODES.get(game_code, "Unknown / Patched GBA ROM"),
        "maker_code": maker_code,
        "version": version,
        "fixed_0x96_valid": fixed_val == 0x96,
        "header_checksum_valid": header_chk == calc_chk,
        "rom_size_bytes": len(rom),
        "crc32": f"{zlib.crc32(rom) & 0xFFFFFFFF:08X}",
    }


def decompress_lz77_10(data: bytes, offset: int, max_out: int = 0x40000) -> tuple[bytes, int] | None:
    if offset + 4 > len(data) or data[offset] != 0x10:
        return None
    decomp_size = data[offset + 1] | (data[offset + 2] << 8) | (data[offset + 3] << 16)
    if decomp_size < 0x40 or decomp_size > max_out:
        return None
    out = bytearray()
    pos = offset + 4
    n = len(data)
    while len(out) < decomp_size:
        if pos >= n:
            return None
        flags = data[pos]
        pos += 1
        for bit in range(8):
            if len(out) >= decomp_size:
                break
            if flags & (0x80 >> bit):
                if pos + 2 > n:
                    return None
                b1 = data[pos]
                b2 = data[pos + 1]
                pos += 2
                length = ((b1 >> 4) & 0x0F) + 3
                disp = (((b1 & 0x0F) << 8) | b2) + 1
                if disp > len(out):
                    return None
                for _ in range(length):
                    if len(out) >= decomp_size:
                        break
                    out.append(out[-disp])
            else:
                if pos >= n:
                    return None
                out.append(data[pos])
                pos += 1
    if len(out) != decomp_size:
        return None
    return bytes(out), pos - offset


def rgb555_to_rgba(val: int, transparent: bool = False) -> tuple[int, int, int, int]:
    r = ((val & 0x1F) * 255) // 31
    g = (((val >> 5) & 0x1F) * 255) // 31
    b = (((val >> 10) & 0x1F) * 255) // 31
    return (r, g, b, 0 if transparent else 255)


def decode_cg_block(raw: bytes) -> tuple[Any, dict[str, Any]] | None:
    if Image is None or len(raw) < 0x30:
        return None
    magic = raw[:4]
    if magic not in (b"CG4 ", b"CG8 "):
        return None
    tile_size_bytes, pal_size, tile_count, pal_colors, tile_off, pal_off = struct.unpack_from("<6I", raw, 0x14)
    if tile_off < 0x2C or tile_off + tile_size_bytes > len(raw):
        return None
    if pal_off < 0x2C or pal_off + pal_size > len(raw) or pal_size < 32:
        return None

    is_8bpp = magic == b"CG8 "
    bpt = 64 if is_8bpp else 32
    ntiles = min(tile_count, tile_size_bytes // bpt)
    if ntiles <= 0:
        return None

    n_cols = min(256 if is_8bpp else 16, pal_size // 2)
    pal = [rgb555_to_rgba(struct.unpack_from("<H", raw, pal_off + i * 2)[0], i == 0) for i in range(n_cols)]
    while len(pal) < (256 if is_8bpp else 16):
        pal.append((0, 0, 0, 255))

    # Choose a readable tile grid width (common GBA widths: 8, 16, 4)
    tiles_w = 8 if ntiles in (32, 48, 64, 96, 128) else (16 if ntiles > 64 else 8)
    tiles_h = (ntiles + tiles_w - 1) // tiles_w
    img = Image.new("RGBA", (tiles_w * 8, tiles_h * 8), (0, 0, 0, 0))
    px = img.load()
    for t in range(ntiles):
        tx = (t % tiles_w) * 8
        ty = (t // tiles_w) * 8
        base = tile_off + t * bpt
        if is_8bpp:
            for y in range(8):
                for x in range(8):
                    px[tx + x, ty + y] = pal[raw[base + y * 8 + x]]
        else:
            for y in range(8):
                for xp in range(4):
                    b = raw[base + y * 4 + xp]
                    px[tx + xp * 2, ty + y] = pal[b & 0x0F]
                    px[tx + xp * 2 + 1, ty + y] = pal[(b >> 4) & 0x0F]
    meta = {
        "magic": magic.decode("ascii").strip(),
        "tiles": ntiles,
        "colors": pal_colors,
        "width": img.width,
        "height": img.height,
    }
    return img, meta


def extract_flightplan_cg(rom: bytes, out_dir: Path, max_cg: int = 80) -> list[dict[str, Any]]:
    cg_dir = out_dir / "cg"
    cg_dir.mkdir(parents=True, exist_ok=True)
    extracted: list[dict[str, Any]] = []
    off = 0x1000
    n = len(rom)
    while off + 8 < n and len(extracted) < max_cg:
        if rom[off] == 0x10:
            res = decompress_lz77_10(rom, off)
            if res is not None:
                raw, clen = res
                if raw[:4] in (b"CG4 ", b"CG8 "):
                    decoded = decode_cg_block(raw)
                    if decoded is not None:
                        img, meta = decoded
                        idx = len(extracted)
                        fname = f"cg_{idx:03d}_{meta['magic']}_0x{off:08X}.png"
                        img.save(cg_dir / fname)
                        meta["offset"] = f"0x{off:08X}"
                        meta["file"] = f"cg/{fname}"
                        extracted.append(meta)
                off = ((off + clen + 3) // 4) * 4
                continue
        off += 4

    # Build a compact contact sheet of up to 32 extracted CG blocks
    if Image is not None and extracted:
        cols = 8
        cell = 96
        items = extracted[:32]
        rows = (len(items) + cols - 1) // cols
        sheet = Image.new("RGBA", (cols * cell, rows * cell), (18, 16, 26, 255))
        for i, item in enumerate(items):
            im = Image.open(out_dir / item["file"]).convert("RGBA")
            im.thumbnail((cell - 8, cell - 8), Image.Resampling.NEAREST)
            cx = (i % cols) * cell + (cell - im.width) // 2
            cy = (i // cols) * cell + (cell - im.height) // 2
            sheet.paste(im, (cx, cy), im)
        sheet.save(out_dir / "cg_contact_sheet.png")
    return extracted


def main() -> int:
    parser = argparse.ArgumentParser(description="Inspect and extract Flight-Plan CG4/CG8/LZ77 assets from GBA Swordcraft ROMs.")
    parser.add_argument("rom_path", type=Path, help="Path to .gba ROM or .zip containing .gba")
    parser.add_argument("--out", type=Path, default=Path("analysis/rom_extract"), help="Output directory")
    parser.add_argument("--max-cg", type=int, default=80, help="Max CG4/CG8 blocks to decode")
    args = parser.parse_args()

    rom, member_name = load_rom_bytes(args.rom_path)
    header = parse_gba_header(rom)

    out_dir = args.out / (header["game_code"] or "ROM")
    out_dir.mkdir(parents=True, exist_ok=True)
    cg_items = extract_flightplan_cg(rom, out_dir, max_cg=args.max_cg)

    manifest = {
        "source_file": str(args.rom_path),
        "rom_member": member_name,
        "header": header,
        "extracted_cg_blocks": len(cg_items),
        "cg_blocks": cg_items,
    }
    (out_dir / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"Decoded {len(cg_items)} Flight-Plan CG4/CG8 full-color sprites from {header['game_code']} ({header['known_game']}) -> {out_dir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
