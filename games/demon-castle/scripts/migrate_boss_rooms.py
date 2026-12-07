#!/usr/bin/env python3
"""Move curated boss beats onto their original map rooms.

The remake originally kept four boss events on curated rooms whose source
maps did not match the original scenes.  This migration is intentionally
deterministic and idempotent:

* fire apostle: clock-sanctum -> orig-38 (map 38)
* William: gallery-sanctum -> orig-55 (map 55)
* Dracula: throne-hall -> orig-66 (map 66)
* Ice apostle: catacomb-sanctum -> library-seal (map 31)

The map-31 room keeps its existing three-sigil gate, but its water-prison
identity now matches the original scene.  The old catacomb room becomes a
quiet one-time search scene.
"""

from __future__ import annotations

import copy
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DATA_PATH = ROOT / "godot" / "data" / "game_data.json"


FIRE_EVENT = {
    "id": "fireApostle",
    "flag": "fireApostleDefeated",
    "encounter": "boss-fire-apostle",
    "pre": "fire-apostle-pre",
    "post": "fire-apostle-post",
    "reward": {
        "items": {"hi-potion": 3, "revive-candle": 1},
        "gold": 520,
    },
}

WILLIAM_EVENT = {
    "id": "williamFallen",
    "flag": "williamFreed",
    "encounter": "boss-william",
    "pre": "gallery-oath-pre",
    "post": "william-post",
    "reward": {
        "equipment": ["weapon-kong-moon"],
        "items": {"hi-potion": 3, "revive-candle": 1},
        "gold": 760,
    },
}

DRACULA_EVENT = {
    "id": "dracula",
    "flag": "draculaDefeated",
    "encounter": "boss-dracula",
    "pre": "dracula-pre",
    "post": "dracula-post",
    "reward": {"items": {"blood-rose": 1}, "gold": 1600},
}

ICE_EVENT = {
    "id": "iceApostle",
    "flag": "iceApostleDefeated",
    "encounter": "boss-ice-apostle",
    "pre": "ice-apostle-pre",
    "post": "ice-apostle-post",
    "reward": {
        "items": {"hi-potion": 2, "hi-ether": 1},
        "gold": 380,
    },
}


def load_json(path: Path) -> dict:
    with path.open("r", encoding="utf-8") as handle:
        payload = json.load(handle)
    if not isinstance(payload, dict):
        raise ValueError(f"{path} does not contain a JSON object")
    return payload


def save_json(path: Path, payload: dict) -> None:
    path.write_text(
        json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


def room(data: dict, room_id: str) -> dict:
    rooms = data.setdefault("rooms", {})
    payload = rooms.get(room_id)
    if not isinstance(payload, dict):
        raise KeyError(f"missing room {room_id}")
    return payload


def move_boss_beats(data: dict) -> None:
    clock = room(data, "clock-sanctum")
    clock.pop("event", None)
    clock.update(
        {
            "name": "熄灭的炉座",
            "subtitle": "火焰离开后的空壳",
            "description": (
                "辛普曾被锁在这里的铜炉下。如今炉火已经熄灭，"
                "只剩铁链与焦黑的脚印，证明那场战斗确实发生过。"
            ),
            "search": {
                "id": "furnace-embers",
                "label": "拾取炉灰中的余温",
                "description": (
                    "铜炉已经冷却，炉灰深处却还埋着几瓶没有被烧裂的药剂。"
                ),
                "loot": {"items": {"ether": 2, "hi-potion": 1}},
            },
        }
    )

    gallery = room(data, "gallery-sanctum")
    gallery.pop("event", None)
    gallery.update(
        {
            "name": "破碎肖像厅",
            "subtitle": "镜子退潮之后",
            "description": (
                "镜面已经黯淡，威廉留下的黑刺碎成满地紫晶。"
                "最深处那面完好的镜子，映出的却是一口地下石棺。"
            ),
            "search": {
                "id": "tomb-mirror",
                "label": "查看完好的镜子",
                "description": (
                    "镜中没有你的倒影，只有一条通往地下墓穴的湿冷石阶。"
                    "镜框下压着一小瓶尚未干涸的圣水。"
                ),
                "loot": {"items": {"holy-water": 1, "hi-ether": 1}},
            },
        }
    )

    throne = room(data, "throne-hall")
    throne.pop("event", None)
    throne.update(
        {
            "name": "空王座",
            "subtitle": "血月下的回声",
            "description": (
                "黑曜石王座依旧悬浮在破碎月窗前，但王座上已经没有人。"
                "真正的德古拉大殿在最终迷宫的尽头等待着。"
            ),
            "search": {
                "id": "throne-embers",
                "label": "查看王座的余烬",
                "description": (
                    "王座扶手上落着一层温热的灰。灰烬里埋着一支尚未燃尽的往生烛，"
                    "以及一小瓶凝成星形的月露。"
                ),
                "loot": {"items": {"hi-ether": 1, "revive-candle": 1}},
            },
        }
    )

    fire_room = room(data, "orig-38")
    fire_room.update(
        {
            "name": "灰烬钟层",
            "subtitle": "辛普被囚的焚炉",
            "description": (
                "塔楼五层的铜钟被烈火熔成赤红。辛普被锁在钟摆之下，"
                "衣甲焦黑，却仍朝你们咧嘴大笑。"
            ),
            "event": copy.deepcopy(FIRE_EVENT),
            "encounters": [],
        }
    )

    william_room = room(data, "orig-55")
    william_room.update(
        {
            "name": "德古拉之墓",
            "subtitle": "空棺与旧友",
            "description": (
                "地下墓穴最深处立着一口刻有德古拉名字的空棺。"
                "威廉站在棺前，黑刺从肩甲里生长出来，像一棵倒错的树。"
            ),
            "event": copy.deepcopy(WILLIAM_EVENT),
            "encounters": [],
            "search": {
                "id": "william-tomb",
                "label": "查看空棺旁的遗物",
                "description": (
                    "石棺旁放着一件叠得整齐的旧披风。"
                    "威廉说，等他卸下黑刺，再回来取。"
                ),
                "loot": {"items": {"hi-potion": 2, "ether": 1}},
            },
        }
    )

    dracula_room = room(data, "orig-66")
    dracula_room.update(
        {
            "name": "德古拉大殿",
            "subtitle": "血月最高处",
            "description": (
                "巨大黑曜石王座悬浮在破碎月窗前。德古拉背对你们，"
                "正在看一场只有他能看见的日出。"
            ),
            "event": copy.deepcopy(DRACULA_EVENT),
            "encounters": [],
        }
    )

    catacomb = room(data, "catacomb-sanctum")
    catacomb.pop("event", None)
    catacomb.update(
        {
            "name": "\u6c89\u6c34\u7a7a\u5802",
            "subtitle": "\u51b0\u5c42\u6d88\u878d\u540e\u7684\u56de\u54cd",
            "description": (
                "\u5802\u5185\u7684\u51b0\u5df2\u7ecf\u878d\u5316\uff0c"
                "\u53ea\u5269\u4e0b\u6e7f\u6f09\u6f09\u7684\u77f3\u9636\u4e0e"
                "\u7a7a\u8361\u7684\u796d\u575b\u3002\u82ad\u82ad\u62c9\u5df2\u7ecf"
                "\u4e0d\u5728\u8fd9\u91cc\uff0c\u4f46\u51b0\u6c34\u8fd8\u7559\u7740"
                "\u5979\u7684\u7977\u8bcd\u56de\u58f0\u3002"
            ),
            "search": {
                "id": "melted-cell",
                "label": "\u641c\u67e5\u878d\u51b0\u7684\u7262\u623f",
                "description": (
                    "\u788e\u51b0\u4e0b\u538b\u7740\u4e00\u5c0f\u74f6\u8fd8\u672a"
                    "\u51bb\u7ed3\u7684\u5723\u6c34\uff0c\u4ee5\u53ca\u4e00\u5c01"
                    "\u88ab\u6c34\u6d78\u900f\u7684\u65e7\u4fe1\u3002"
                ),
                "loot": {"items": {"holy-water": 1, "hi-ether": 1}},
            },
        }
    )

    ice_room = room(data, "library-seal")
    ice_room.update(
        {
            "name": "\u51b0\u7262\u5c01\u5370",
            "subtitle": "\u971c\u4e4b\u5723\u5370\u4e0e\u6c38\u591c\u4e4b\u95e8",
            "description": (
                "\u4e66\u5e93\u6700\u6df1\u5904\u7684\u77f3\u7ea7\u901a\u5411"
                "\u4e00\u5ea7\u6c34\u7262\u3002\u5bd2\u51b0\u5c01\u4f4f\u4e86"
                "\u56da\u7b3c\uff0c\u4e5f\u5c01\u4f4f\u4e86\u738b\u5ea7\u7684"
                "\u5fc3\u8df3\u3002\u4e09\u9053\u5723\u5370\u5c31\u5728\u8fd9\u91cc"
                "\u7b49\u5f85\u91cd\u9e23\u3002"
            ),
            "event": copy.deepcopy(ICE_EVENT),
            "encounters": [],
        }
    )
    ice_room.pop("search", None)

    # Scene 92's north hotspot targets scene 93, which is the empty post-fight
    # hall.  Collapsing it to the same room created a confusing self-loop.
    # Keep the real exit to the entrance and require the final victory flag.
    drac_exits = dracula_room.get("exits", [])
    filtered_exits = []
    for exit_data in drac_exits:
        if not isinstance(exit_data, dict):
            continue
        if str(exit_data.get("room", "")) == "orig-66":
            continue
        if str(exit_data.get("room", "")) == "gate-approach":
            exit_data["requires"] = {"flags": ["draculaDefeated"]}
        filtered_exits.append(exit_data)
    dracula_room["exits"] = filtered_exits

    # The final maze can be entered from the gate hall after the first two
    # sigils, but the throne room itself must wait for William's dawn sigil.
    final_maze = room(data, "orig-65")
    for exit_data in final_maze.get("exits", []):
        if str(exit_data.get("room", "")) != "orig-66":
            continue
        exit_data["requires"] = {"flags": ["sigilDawn"]}
        exit_data["lockedMessage"] = (
            "德古拉大殿被晨星的光封住。先去德古拉之墓找回威廉。"
        )


def update_cutscenes(data: dict) -> None:
    cutscenes = data.get("story", {}).get("cutscenes", {})
    if not isinstance(cutscenes, dict):
        raise KeyError("story.cutscenes is missing")

    fire_pre = cutscenes.get("fire-apostle-pre")
    if isinstance(fire_pre, dict):
        fire_pre["title"] = "灰烬钟层"
        fire_pre["subtitle"] = "每一声钟响都在焚烧记忆"

    fire_post = cutscenes.get("fire-apostle-post")
    if isinstance(fire_post, dict):
        for line in fire_post.get("lines", []):
            if line.get("speaker") == "辛普" and "画像长廊" in str(line.get("text", "")):
                line["text"] = (
                    "画像长廊的最深处有一面通往地下的镜子。"
                    "镜子尽头是座假墓，威廉的气息就在那里。"
                )

    william_pre = cutscenes.get("gallery-oath-pre")
    if isinstance(william_pre, dict):
        william_pre["title"] = "德古拉之墓"
        william_pre["subtitle"] = "旧友在空棺前等待"
        william_pre["background"] = "/assets/backdrops/bg-catacomb.webp"
        lines = william_pre.get("lines", [])
        if lines:
            lines[0]["text"] = (
                "地下墓穴最深处的石门后，摆着一口刻有德古拉名字的空棺。"
                "威廉站在棺前，黑刺从肩甲里生长出来，像一棵倒错的树。"
            )

    william_post = cutscenes.get("william-post")
    if isinstance(william_post, dict):
        william_post["background"] = "/assets/backdrops/bg-catacomb.webp"
        for line in william_post.get("lines", []):
            if line.get("narration") and "最后一道黑刺断裂" in str(line.get("text", "")):
                line["text"] = (
                    "最后一道黑刺断裂。威廉跪倒在空棺前，"
                    "晨星长剑上的污黑被一点点照成金色。"
                )


def main() -> int:
    data = load_json(DATA_PATH)
    move_boss_beats(data)
    update_cutscenes(data)
    save_json(DATA_PATH, data)
    print("boss migration complete")
    print("fire: orig-38 (map 38)")
    print("william: orig-55 (map 55)")
    print("dracula: orig-66 (map 66)")
    print("ice: library-seal (map 31)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
