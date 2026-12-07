#!/usr/bin/env python3
"""Subset NotoSansSC.ttf to only glyphs used by the Godot project plus ASCII.

Usage (requires fonttools: `pip install fonttools`):
    python3 scripts/subset_font.py --dry-run
    python3 scripts/subset_font.py --apply
    python3 scripts/subset_font.py --output /tmp/NotoSansSC-subset.ttf
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GODOT = ROOT / "godot"
FONT_PATH = GODOT / "assets" / "ui" / "fonts" / "NotoSansSC.ttf"

SCAN_GLOBS = (
    ("data", "*.json"),
    ("scripts", "**/*.gd"),
    ("scenes", "**/*.tscn"),
    ("themes", "**/*.tres"),
)

SCAN_FILES = (GODOT / "project.godot",)

EXTRA_CHARS = (
    "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
    " !\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"
    "，。！？、；：“”‘’（）【】《》—…·×−▶◀◆•°%+-/:"
)


def collect_characters() -> set[str]:
    chars = set(EXTRA_CHARS)
    for subdir, pattern in SCAN_GLOBS:
        base = GODOT / subdir
        if not base.exists():
            continue
        for path in base.glob(pattern):
            if not path.is_file():
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue
            chars.update(ch for ch in text if ord(ch) >= 32)
    for path in SCAN_FILES:
        if not path.is_file():
            continue
        chars.update(ch for ch in path.read_text(encoding="utf-8") if ord(ch) >= 32)
    return chars


def main() -> int:
    parser = argparse.ArgumentParser(description="Subset Godot NotoSansSC.ttf font.")
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Only report the collected glyphs and the current font size.",
    )
    parser.add_argument(
        "--apply",
        action="store_true",
        help="Overwrite NotoSansSC.ttf in place (creates .bak first unless --no-backup).",
    )
    parser.add_argument(
        "--no-backup",
        action="store_true",
        help="Do not write a .bak backup file when using --apply.",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=None,
        help="Optional output TTF path instead of overwriting in place.",
    )
    args = parser.parse_args()
    if args.dry_run and (args.apply or args.output is not None):
        parser.error("--dry-run cannot be combined with --apply or --output")

    if not FONT_PATH.exists():
        print(f"Font not found: {FONT_PATH}", file=sys.stderr)
        return 1

    chars = collect_characters()
    orig_mb = FONT_PATH.stat().st_size / (1024 * 1024)
    print(
        f"Collected {len(chars)} unique glyphs from "
        "Godot data/scripts/scenes/themes/project.godot."
    )
    print(f"Source font: {FONT_PATH} ({orig_mb:.2f} MB)")

    if args.dry_run or (not args.apply and args.output is None):
        print("Dry-run complete. Re-run with --apply (or --output PATH) to subset.")
        return 0

    try:
        from fontTools.subset import Options, Subsetter, load_font, save_font
    except ImportError:
        print(
            "Missing dependency: fonttools. Install via `pip install fonttools` and re-run.",
            file=sys.stderr,
        )
        return 2

    target = args.output or FONT_PATH
    if args.apply and args.output is None and not args.no_backup:
        backup = FONT_PATH.with_suffix(".ttf.bak")
        backup.write_bytes(FONT_PATH.read_bytes())
        print(f"Backup written to {backup}")

    options = Options()
    options.layout_features = ["*"]
    options.name_IDs = ["*"]
    font = load_font(str(FONT_PATH), options)
    subsetter = Subsetter(options=options)
    subsetter.populate(text="".join(sorted(chars)))
    subsetter.subset(font)
    save_font(font, str(target), options)

    new_mb = target.stat().st_size / (1024 * 1024)
    print(f"Subset font written to {target} ({new_mb:.2f} MB, saved {orig_mb - new_mb:.2f} MB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
