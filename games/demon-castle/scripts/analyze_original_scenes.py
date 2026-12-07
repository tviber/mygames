from __future__ import annotations

import json
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SCENE_DIR = ROOT / "original" / "scene"
OUT = ROOT / "analysis" / "original-scenes.json"

SCENE_RE = re.compile(r"scene (\d+) (-?\d+) (-?\d+) (-?\d+);")
INFO_RE = re.compile(r"info ([^;]+);")
PSOUND_RE = re.compile(r'psound "([^"]+)"')
EVENT_RE = re.compile(r"event\[(\d+)\]")
ITEM_RE = re.compile(r"item\[(\d+)")


def parse_scene(path: Path) -> dict:
    data = path.read_bytes()
    text = data.decode("utf-8", "ignore")
    transitions = [tuple(int(value) for value in match.groups()) for match in SCENE_RE.finditer(text)]
    return {
        "scene": int(path.stem),
        "map": data[1] if len(data) > 1 else None,
        "style": data[0] if data else None,
        "names": INFO_RE.findall(text)[:4],
        "transitions": transitions,
        "music": PSOUND_RE.findall(text),
        "flags": sorted({int(value) for value in EVENT_RE.findall(text)}),
        "items": sorted({int(value) for value in ITEM_RE.findall(text)}),
    }


def main() -> None:
    scenes = [parse_scene(path) for path in sorted(SCENE_DIR.glob("*.sce"), key=lambda item: int(item.stem))]
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(scenes, ensure_ascii=False, indent=2), encoding="utf-8")
    for scene in scenes:
        name = scene["names"][0] if scene["names"] else ""
        print(
            f"{scene['scene']:3d} map={scene['map']:3d} style={scene['style']} "
            f"name={name!r} trans={scene['transitions']} music={scene['music'][:2]}"
        )


if __name__ == "__main__":
    main()
