#!/usr/bin/env python3
"""Extract original DemonCastle scene scripts into structured event data.

The .sce files are a small binary container around three UTF-8 command
strings.  Commands are semicolon-delimited inside those strings, but binary
sprite records sit between the strings.  This extractor follows the loader
in decompiled/aj.java and decompiled/ab.java rather than looking for command
text in the raw file.
"""

from __future__ import annotations

import json
import re
import struct
from collections import Counter, defaultdict, deque
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Iterable


ROOT = Path(__file__).resolve().parents[1]
SCENE_DIR = ROOT / "original" / "scene"
PROPERTY_BIN = ROOT / "original" / "property.bin"
ITEM_BIN = ROOT / "original" / "item.bin"
EVENT_BIN = ROOT / "original" / "event.bin"
CFG_BIN = ROOT / "original" / "cfg.bin"
AUDIT_FILE = ROOT / "godot" / "docs" / "CONTENT_AUDIT.md"
JSON_OUT = ROOT / "reference" / "scene-events.json"
REPORT_OUT = ROOT / "analysis" / "scene-events-report.md"

SCHEMA_VERSION = "scene-events/v1"
CFG_KEY = b"Castlevania"

SHOP_KIND_LABELS = {
    # The first integer after "shop 0" is a stock/menu kind.  Keep the raw
    # value and avoid inventing a player-facing name unless it is clear.
}


class SceneParseError(RuntimeError):
    pass


class ByteReader:
    def __init__(self, data: bytes, label: str = "") -> None:
        self.data = data
        self.pos = 0
        self.label = label

    def take(self, count: int) -> bytes:
        end = self.pos + count
        if end > len(self.data):
            raise SceneParseError(
                f"{self.label}: wanted {count} bytes at {self.pos}, "
                f"file has {len(self.data)}"
            )
        value = self.data[self.pos:end]
        self.pos = end
        return value

    def u8(self) -> int:
        return self.take(1)[0]

    def i8(self) -> int:
        return struct.unpack(">b", self.take(1))[0]

    def i16(self) -> int:
        return struct.unpack(">h", self.take(2))[0]

    def u16(self) -> int:
        return struct.unpack(">H", self.take(2))[0]

    def i32(self) -> int:
        return struct.unpack(">i", self.take(4))[0]

    def custom_string(self) -> str | None:
        """Match decompiled/ab.java's one-byte/0xff length string.

        The 0xff form is a little-endian unsigned short on disk.  A zero
        length maps to null in the original loader.
        """

        length = self.u8()
        if length == 0:
            return None
        if length == 255:
            length = int.from_bytes(self.take(2), "little")
        return self.take(length).decode("utf-8")

    def java_utf(self) -> str:
        """Read a Java DataInputStream.readUTF payload."""

        length = self.u16()
        raw = self.take(length)
        # The config strings in this game are ordinary UTF-8 for the
        # represented characters.  Replace the one modified-UTF sequence
        # that can occur in these strings before decoding defensively.
        raw = raw.replace(b"\xc0\x80", b"\x00")
        try:
            return raw.decode("utf-8")
        except UnicodeDecodeError:
            return raw.decode("utf-8", "surrogatepass")


def parse_number_list(text: str | None) -> list[int]:
    """Parse the semicolon/space number-list format used by ab.d/ab.e."""

    if not text:
        return []
    first = text.split(";", 1)[0].strip()
    if not first:
        return []
    values: list[int] = []
    for token in first.split():
        try:
            values.append(int(token))
        except ValueError:
            return []
    return values


def split_raw(text: str, separator: str, quote_aware: bool = False) -> list[str]:
    """Mirror ab.a(String, char, char).

    The Java implementation only toggles quote handling when splitting the
    command's argument list on spaces.  Semicolon splitting is deliberately
    not quote-aware.
    """

    parts: list[str] = []
    start = 0
    in_quote = False
    for index, char in enumerate(text):
        if quote_aware and char == '"':
            in_quote = not in_quote
        if char == separator and not in_quote:
            parts.append(text[start:index])
            start = index + 1
    parts.append(text[start:])
    return parts


def strip_argument_quotes(value: str) -> str:
    if value.startswith('"'):
        value = value[1:]
    if value.endswith('"'):
        value = value[:-1]
    return value


def parse_command_list(text: str | None) -> list[dict[str, Any]]:
    if not text:
        return []
    result: list[dict[str, Any]] = []
    for raw_segment in split_raw(text, ";"):
        raw = raw_segment.strip()
        if not raw:
            continue
        args = [
            strip_argument_quotes(token)
            for token in split_raw(raw, " ", quote_aware=True)
            if token != ""
        ]
        if not args:
            continue
        result.append({"raw": raw, "op": args[0], "args": args})
    return result


def text_from_args(args: list[str], start: int) -> str:
    return " ".join(args[start:]).strip()


def int_or_none(value: str | None) -> int | None:
    if value is None:
        return None
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def read_scene(path: Path) -> dict[str, Any]:
    """Read one scene container, including all three command-bearing areas."""

    reader = ByteReader(path.read_bytes(), path.name)
    style = reader.u8()
    map_id = reader.u8()
    random_encounter_raw = reader.custom_string()
    save_allowed = bool(reader.u8())
    hotspots_raw = reader.custom_string()
    entry_raw = reader.custom_string()
    sprite_count = reader.i32()
    if sprite_count < 0:
        raise SceneParseError(f"{path.name}: negative sprite count")

    hotspots: list[dict[str, Any]] = []
    for index, group in enumerate((hotspots_raw or "").split("$")):
        if not group.strip():
            continue
        if "#" not in group:
            raise SceneParseError(f"{path.name}: hotspot without '#': {group!r}")
        coords_text, command_text = group.split("#", 1)
        coords = []
        for pair in coords_text.split("/"):
            if not pair:
                continue
            bits = pair.split(",", 1)
            if len(bits) != 2:
                raise SceneParseError(f"{path.name}: bad hotspot coords {pair!r}")
            coords.append([int(bits[0]), int(bits[1])])
        hotspots.append(
            {
                "index": index,
                "coords": coords,
                "commands": parse_command_list(command_text),
            }
        )

    sprites: list[dict[str, Any]] = []
    for index in range(sprite_count):
        sprite_id = reader.i8()
        name = reader.custom_string()
        x = reader.i16()
        y = reader.i16()
        binary_fields = [reader.i8(), reader.i8(), reader.i8(), reader.i8()]
        animation = reader.custom_string()
        sprite_asset = reader.custom_string()
        control_mode = reader.custom_string()
        serial = reader.custom_string()
        binary_fields.append(reader.i8())
        commands = parse_command_list(reader.custom_string())
        sprites.append(
            {
                "index": index,
                "id": sprite_id,
                "name": name,
                "x": x,
                "y": y,
                "binary_fields": binary_fields,
                "animation": animation,
                "sprite": sprite_asset,
                "mode": control_mode,
                "serial": serial,
                "commands": commands,
            }
        )

    if reader.pos != len(reader.data):
        raise SceneParseError(
            f"{path.name}: parser stopped at {reader.pos}/{len(reader.data)} bytes"
        )

    return {
        "scene": int(path.stem),
        "file": path.relative_to(ROOT).as_posix(),
        "style": style,
        "map": map_id,
        "random_encounter_raw": random_encounter_raw,
        "random_encounter": parse_random_encounter(random_encounter_raw),
        "save_allowed": save_allowed,
        "hotspots": hotspots,
        "sprites": sprites,
        "entry_commands": parse_command_list(entry_raw),
        "entry_raw": entry_raw,
        "hotspots_raw": hotspots_raw,
    }


def parse_random_encounter(raw: str | None) -> dict[str, Any] | None:
    """Decode the scene's weighted encounter table.

    In decompiled/aj.c the first value is the battle background and each
    subsequent four-value record is [enemy id, weight for 1 enemy, weight
    for 2 enemies, weight for 3 enemies].  The fourth record can be present
    in the file but is not reachable through the loader's 1..3 selection.
    """

    values = parse_number_list(raw)
    if not values:
        return None
    records: list[dict[str, Any]] = []
    for offset in range(1, len(values) - 3, 4):
        records.append(
            {
                "enemy_id": values[offset],
                "weights_for_enemy_counts": values[offset + 1 : offset + 4],
            }
        )
    return {
        "raw": raw,
        "values": values,
        "battle_background": values[0],
        "records": records,
        "possible_enemy_ids": sorted({record["enemy_id"] for record in records}),
        "loader_note": (
            "weights are indexed by 1/2/3-enemy encounter size; "
            "the loader selects at most three records"
        ),
    }


def load_property(path: Path) -> dict[int, dict[str, Any]]:
    reader = ByteReader(path.read_bytes(), path.name)
    count = reader.i32()
    result: dict[int, dict[str, Any]] = {}
    for _ in range(count):
        fighter_id = reader.i32()
        name = reader.custom_string()
        values = parse_number_list(reader.custom_string())
        arrays = [
            parse_number_list(reader.custom_string()),
            parse_number_list(reader.custom_string()),
            parse_number_list(reader.custom_string()),
        ]
        result[fighter_id] = {
            "id": fighter_id,
            "name": name,
            "values": values,
            "arrays": arrays,
        }
    if reader.pos != len(reader.data):
        raise SceneParseError(f"{path.name}: {reader.pos}/{len(reader.data)} bytes read")
    return result


def load_items(path: Path) -> dict[int, dict[str, Any]]:
    reader = ByteReader(path.read_bytes(), path.name)
    count = reader.i32()
    result: dict[int, dict[str, Any]] = {}
    for _ in range(count):
        item_id = reader.i32()
        item_type = reader.i8()
        name = reader.custom_string()
        description = reader.custom_string()
        price = reader.i16()
        effects = parse_number_list(reader.custom_string())
        properties = parse_number_list(reader.custom_string())
        result[item_id] = {
            "id": item_id,
            "type": item_type,
            "name": name,
            "description": description,
            "price": price,
            "effects": effects,
            "properties": properties,
        }
    if reader.pos != len(reader.data):
        raise SceneParseError(f"{path.name}: {reader.pos}/{len(reader.data)} bytes read")
    return result


def load_event_file(path: Path) -> dict[str, Any]:
    reader = ByteReader(path.read_bytes(), path.name)
    count = reader.i32()
    events: list[dict[str, Any]] = []
    for _ in range(count):
        event_id = reader.i32()
        byte_a = reader.u8()
        byte_b = reader.u8()
        command_text = reader.custom_string()
        commands = parse_command_list(command_text)
        events.append(
            {
                "id": event_id,
                "byte_a": byte_a,
                "byte_b": byte_b,
                "commands": commands,
            }
        )
    if reader.pos != len(reader.data):
        raise SceneParseError(f"{path.name}: {reader.pos}/{len(reader.data)} bytes read")
    return {
        "count": count,
        "nonempty": [event for event in events if event["commands"]],
    }


def load_config_messages(path: Path) -> dict[int, str]:
    """Decrypt cfg.bin and read the x/w system-message tables."""

    raw = path.read_bytes()
    if len(raw) < 4:
        return {}
    length = int.from_bytes(raw[:4], "big")
    payload = bytearray(raw[4 : 4 + length])
    for index in range(len(payload)):
        payload[index] ^= CFG_KEY[index % len(CFG_KEY)]
    reader = ByteReader(bytes(payload), path.name)
    result: dict[int, str] = {}
    for _ in range(reader.i32()):
        reader.java_utf()
    for index in range(reader.i32()):
        result[index] = reader.java_utf()
    return result


def parse_condition(expression: str) -> dict[str, Any]:
    clauses: list[dict[str, Any]] = []
    for raw in expression.split("&"):
        token = raw.strip()
        if not token:
            continue
        negated = token.startswith("!")
        if negated:
            token = token[1:]
        match = re.fullmatch(r"event\[(\d+)\]", token)
        if match:
            clauses.append(
                {
                    "kind": "event_flag",
                    "id": int(match.group(1)),
                    "negated": negated,
                }
            )
            continue
        match = re.fullmatch(r"item\[(\d+),(\d+)\]", token)
        if match:
            clauses.append(
                {
                    "kind": "item",
                    "id": int(match.group(1)),
                    "quantity": int(match.group(2)),
                    "negated": negated,
                }
            )
            continue
        match = re.fullmatch(r"money<(-?\d+)", token)
        if match:
            clauses.append(
                {
                    "kind": "money",
                    "comparison": "<",
                    "amount": int(match.group(1)),
                    "negated": negated,
                }
            )
            continue
        match = re.fullmatch(r"(choice|pay|result|random|verify)=(-?\d+)", token)
        if match:
            clauses.append(
                {
                    "kind": match.group(1),
                    "value": int(match.group(2)),
                    "negated": negated,
                }
            )
            continue
        clauses.append({"kind": "raw", "raw": raw.strip(), "negated": negated})
    return {"raw": expression, "clauses": clauses}


@dataclass
class ExtractionContext:
    fighters: dict[int, dict[str, Any]]
    items: dict[int, dict[str, Any]]
    system_messages: dict[int, str]


def fighter_name(ctx: ExtractionContext, fighter_id: int | None) -> str | None:
    if fighter_id is None:
        return None
    fighter = ctx.fighters.get(fighter_id)
    if not fighter:
        return None
    return fighter.get("name")


def item_record(ctx: ExtractionContext, item_id: int | None) -> dict[str, Any] | None:
    if item_id is None:
        return None
    item = ctx.items.get(item_id)
    if not item:
        return None
    return {
        "id": item["id"],
        "name": item.get("name"),
        "type": item.get("type"),
        "description": item.get("description"),
        "price": item.get("price"),
    }


def origin_public(origin: dict[str, Any]) -> dict[str, Any]:
    if origin["kind"] == "entry":
        return {"kind": "entry"}
    if origin["kind"] == "hotspot":
        return {
            "kind": "hotspot",
            "index": origin["index"],
            "coords": origin["coords"],
        }
    return {
        "kind": "sprite",
        "index": origin["index"],
        "id": origin["id"],
        "name": origin["name"],
        "x": origin["x"],
        "y": origin["y"],
    }


def origin_ref(origin: dict[str, Any]) -> str:
    if origin["kind"] == "entry":
        return "entry"
    if origin["kind"] == "hotspot":
        return f"hotspot:{origin['index']}"
    return f"sprite:{origin['index']}"


def source_commands(scene: dict[str, Any]) -> Iterable[tuple[dict[str, Any], list[dict[str, Any]]]]:
    yield (
        {"kind": "entry", "index": 0},
        scene["entry_commands"],
    )
    for hotspot in scene["hotspots"]:
        yield (
            {
                "kind": "hotspot",
                "index": hotspot["index"],
                "coords": hotspot["coords"],
            },
            hotspot["commands"],
        )
    for sprite in scene["sprites"]:
        yield (
            {
                "kind": "sprite",
                "index": sprite["index"],
                "id": sprite["id"],
                "name": sprite["name"],
                "x": sprite["x"],
                "y": sprite["y"],
            },
            sprite["commands"],
        )


def build_actor_names(scenes: list[dict[str, Any]]) -> dict[int, dict[int, str]]:
    names_by_scene: dict[int, dict[int, str]] = {}
    for scene in scenes:
        names: dict[int, str] = {}
        for sprite in scene["sprites"]:
            if sprite["name"]:
                names[sprite["id"]] = sprite["name"]
        for _, commands in source_commands(scene):
            for command in commands:
                if command["op"] == "csprite" and len(command["args"]) >= 3:
                    actor_id = int_or_none(command["args"][1])
                    name = command["args"][2]
                    if actor_id is not None and name and actor_id not in names:
                        names[actor_id] = name
        names_by_scene[scene["scene"]] = names
    return names_by_scene


def source_text_for_command(
    commands: list[dict[str, Any]], index: int
) -> str | None:
    for candidate in range(index - 1, -1, -1):
        command = commands[candidate]
        if command["op"] in {"say", "info", "choose", "black", "amission"}:
            start = 3 if command["op"] == "say" else 1
            if command["op"] == "choose":
                start = 3
            text = text_from_args(command["args"], start)
            if text:
                return text
    return None


def negative_money_near(commands: list[dict[str, Any]], index: int) -> int | None:
    for offset in range(1, 5):
        for candidate in (index + offset, index - offset):
            if candidate < 0 or candidate >= len(commands):
                continue
            command = commands[candidate]
            if command["op"] == "money":
                amount = int_or_none(command["args"][1] if len(command["args"]) > 1 else None)
                if amount is not None and amount < 0:
                    return abs(amount)
    return None


def classify_heal(
    scene: dict[str, Any],
    origin: dict[str, Any],
    commands: list[dict[str, Any]],
    cost: int | None,
) -> str:
    texts = []
    has_fight = False
    for command in commands:
        if command["op"] == "fight":
            has_fight = True
        if command["op"] in {"say", "info", "black"}:
            start = 3 if command["op"] == "say" else 1
            if command["op"] == "black":
                start = 2
            texts.append(text_from_args(command["args"], start))
    text = " ".join(texts)
    if cost is not None and any(word in text for word in ("回复", "圣光", "生命", "魔法")):
        return "paid_service"
    if has_fight:
        return "post_fight"
    if scene["map"] == 50 and origin["kind"] == "sprite":
        return "safe_hub"
    if any(word in text for word in ("回复", "圣光", "生命", "魔法")):
        return "free_or_scripted"
    return "scripted"


def make_action(
    ctx: ExtractionContext,
    scene: dict[str, Any],
    actor_names: dict[int, str],
    origin: dict[str, Any],
    commands: list[dict[str, Any]],
    command: dict[str, Any],
    index: int,
    guards: list[str],
) -> tuple[str | None, dict[str, Any] | None]:
    op = command["op"]
    args = command["args"]
    public_origin = origin_public(origin)
    command_ref = f"{origin_ref(origin)}:{index}"
    base = {
        "command_ref": command_ref,
        "source": public_origin,
        "guards": guards,
    }
    context_text = source_text_for_command(commands, index)

    if op == "info":
        return "message", {**base, "text": text_from_args(args, 1)}

    if op == "say":
        speaker_id = int_or_none(args[1] if len(args) > 1 else None)
        portrait = int_or_none(args[2] if len(args) > 2 else None)
        text = text_from_args(args, 3)
        speaker_name = None
        speaker_role = None
        system_message = None
        system_message_id = None
        if speaker_id is None:
            speaker_role = "unknown"
        elif speaker_id == -1:
            speaker_role = "narrator"
        elif speaker_id == -2:
            speaker_role = "system"
            system_message_id = int_or_none(args[3] if len(args) > 3 else None)
            if system_message_id is not None:
                system_message = ctx.system_messages.get(system_message_id)
        elif speaker_id == 0:
            speaker_role = "player_or_pov"
        else:
            speaker_name = actor_names.get(speaker_id)
            speaker_role = "actor" if speaker_name else "unresolved_actor"
        return "dialogue", {
            **base,
            "speaker_id": speaker_id,
            "speaker_name": speaker_name,
            "speaker_role": speaker_role,
            "portrait": portrait,
            "text": text,
            "system_message_id": system_message_id,
            "system_message": system_message,
        }

    if op == "choose":
        speaker_id = int_or_none(args[1] if len(args) > 1 else None)
        portrait = int_or_none(args[2] if len(args) > 2 else None)
        prompt = args[3] if len(args) > 3 else ""
        options_text = args[4] if len(args) > 4 else ""
        options = [part for part in options_text.split("|") if part]
        return "choice", {
            **base,
            "speaker_id": speaker_id,
            "speaker_name": actor_names.get(speaker_id) if speaker_id and speaker_id > 0 else None,
            "portrait": portrait,
            "prompt": prompt,
            "options_text": options_text,
            "options": options,
        }

    if op == "if":
        expression = args[1] if len(args) > 1 else ""
        return "condition", {
            **base,
            "condition": parse_condition(expression),
        }

    if op == "trigger":
        flag_id = int_or_none(args[1] if len(args) > 1 else None)
        return "event_flag_set", {**base, "event_id": flag_id, "raw_args": args[1:]}

    if op == "item":
        item_id = int_or_none(args[1] if len(args) > 1 else None)
        quantity = int_or_none(args[2] if len(args) > 2 else None)
        one_time_flags = []
        for guard in guards:
            for clause in parse_condition(guard)["clauses"]:
                if (
                    clause.get("kind") == "event_flag"
                    and clause.get("negated")
                    and any(
                        later["op"] == "trigger"
                        and int_or_none(later["args"][1] if len(later["args"]) > 1 else None)
                        == clause["id"]
                        for later in commands[index + 1 :]
                    )
                ):
                    one_time_flags.append(clause["id"])
        return "item", {
            **base,
            "item_id": item_id,
            "item": item_record(ctx, item_id),
            "quantity": quantity,
            "direction": "grant" if quantity is not None and quantity > 0 else "remove",
            "one_time_event_flags": sorted(set(one_time_flags)),
            "context": context_text,
        }

    if op == "money":
        delta = int_or_none(args[1] if len(args) > 1 else None)
        return "money", {
            **base,
            "delta": delta,
            "direction": "gain" if delta is not None and delta >= 0 else "spend",
            "context": context_text,
        }

    if op == "scene":
        values = [int_or_none(value) for value in args[1:5]]
        target = values[0]
        return "transition", {
            **base,
            "target_scene": target,
            "x": values[1],
            "y": values[2],
            "mode": values[3],
            "context": context_text,
        }

    if op == "map":
        values = [int_or_none(value) for value in args[1:5]]
        return "map_tile_change", {
            **base,
            "layer": values[0],
            "x": values[1],
            "y": values[2],
            "tile": values[3],
        }

    if op == "shop":
        shop_mode = int_or_none(args[1] if len(args) > 1 else None)
        if shop_mode == 1:
            return "shop", {
                **base,
                "action": "close",
                "kind": None,
                "stock": [],
                "context": context_text,
            }
        kind = int_or_none(args[2] if len(args) > 2 else None)
        stock = []
        for value in args[3:]:
            item_id = int_or_none(value)
            stock.append(
                {
                    "id": item_id,
                    "item": item_record(ctx, item_id),
                }
            )
        return "shop", {
            **base,
            "action": "open",
            "kind": kind,
            "stock": stock,
            "context": context_text,
        }

    if op == "state":
        hp = int_or_none(args[1] if len(args) > 1 else None)
        mp = int_or_none(args[2] if len(args) > 2 else None)
        full_restore = hp == -1 and mp == -1
        cost = negative_money_near(commands, index) if full_restore else None
        return "heal", {
            **base,
            "hp": hp,
            "mp": mp,
            "full_restore": full_restore,
            "cost": cost,
            "category": classify_heal(scene, origin, commands, cost)
            if full_restore
            else "state_change",
            "context": context_text,
        }

    if op == "magic":
        learn_flag = int_or_none(args[1] if len(args) > 1 else None)
        character_id = int_or_none(args[2] if len(args) > 2 else None)
        skill_id = int_or_none(args[3] if len(args) > 3 else None)
        return "skill", {
            **base,
            "learn_flag": learn_flag,
            "character_id": character_id,
            "character_name": fighter_name(ctx, character_id),
            "skill_id": skill_id,
            "skill": item_record(ctx, skill_id),
            "context": context_text,
        }

    if op == "fight":
        mode = int_or_none(args[1] if len(args) > 1 else None)
        x = int_or_none(args[2] if len(args) > 2 else None)
        battle_background = int_or_none(args[3] if len(args) > 3 else None)
        enemy_count = int_or_none(args[4] if len(args) > 4 else None)
        enemy_values = args[5:] if enemy_count is None else args[5 : 5 + enemy_count]
        enemies = []
        for value in enemy_values:
            enemy_id = int_or_none(value)
            enemies.append(
                {
                    "id": enemy_id,
                    "name": fighter_name(ctx, enemy_id),
                }
            )
        dialogue = text_from_args(args, 5 + (enemy_count or 0))
        dialogue_lines = [
            line.rstrip("&").strip()
            for line in dialogue.split("@")
            if line.rstrip("&").strip()
        ]
        return "fight", {
            **base,
            "mode": mode,
            "x": x,
            "battle_background": battle_background,
            "enemy_count": enemy_count,
            "enemies": enemies,
            "dialogue": dialogue or None,
            "dialogue_lines": dialogue_lines,
            "context": context_text,
        }

    if op == "psound":
        track = args[1] if len(args) > 1 else None
        mode = int_or_none(args[2] if len(args) > 2 else None)
        return "music", {
            **base,
            "track": track,
            "mode": mode,
            "loop": mode == -1,
            "one_shot": mode == 1,
        }

    if op in {"prepay", "payment"}:
        values = [int_or_none(value) for value in args[1:]]
        return "payment", {
            **base,
            "op": op,
            "values": values,
            "external_sms_gate": True,
        }

    if op == "amission":
        mission_id = int_or_none(args[1] if len(args) > 1 else None)
        return "mission", {
            **base,
            "action": "add_or_update",
            "mission_id": mission_id,
            "text": text_from_args(args, 2),
        }

    if op == "smission":
        mission_id = int_or_none(args[1] if len(args) > 1 else None)
        state = int_or_none(args[2] if len(args) > 2 else None)
        return "mission", {
            **base,
            "action": "set_state",
            "mission_id": mission_id,
            "state": state,
        }

    if op == "equip":
        character_id = int_or_none(args[1] if len(args) > 1 else None)
        item_id = int_or_none(args[2] if len(args) > 2 else None)
        mode = int_or_none(args[3] if len(args) > 3 else 1)
        return "equipment", {
            **base,
            "character_id": character_id,
            "character_name": fighter_name(ctx, character_id),
            "item_id": item_id,
            "item": item_record(ctx, item_id),
            "mode": mode,
            "action": "remove" if mode == 0 else "equip",
        }

    if op == "random":
        bound = int_or_none(args[1] if len(args) > 1 else None)
        return "random_roll", {**base, "upper_bound_exclusive": bound}

    if op == "black":
        duration = int_or_none(args[1] if len(args) > 1 else None)
        return "caption", {
            **base,
            "duration": duration,
            "text": text_from_args(args, 2),
        }

    if op == "image":
        return "image", {
            **base,
            "asset": args[1] if len(args) > 1 else None,
            "x": int_or_none(args[2] if len(args) > 2 else None),
            "y": int_or_none(args[3] if len(args) > 3 else None),
        }

    if op in {"aplayer", "dplayer", "fplayer", "jplayer"}:
        return "party", {
            **base,
            "action": op,
            "character_id": int_or_none(args[1] if len(args) > 1 else None),
        }

    if op == "asave":
        return "save", {**base, "action": "open_save"}

    if op == "ssound":
        return "sound", {**base, "action": "stop"}

    if op in {"halt", "backward", "reset"}:
        return "flow", {**base, "action": op}

    return None, None


def annotate_scene(
    ctx: ExtractionContext,
    scene: dict[str, Any],
    actor_names: dict[int, str],
) -> None:
    action_groups: dict[str, list[dict[str, Any]]] = defaultdict(list)
    checked_flags: set[int] = set()
    set_flags: set[int] = set()
    checked_items: set[int] = set()
    transition_targets: set[int] = set()
    total_commands = 0

    for origin, commands in source_commands(scene):
        annotated: list[dict[str, Any]] = []
        stack: list[str] = []
        for index, command in enumerate(commands):
            guards = list(stack)
            action_type, action = make_action(
                ctx,
                scene,
                actor_names,
                origin,
                commands,
                command,
                index,
                guards,
            )
            if command["op"] == "if":
                for guard in guards:
                    for clause in parse_condition(guard)["clauses"]:
                        if clause.get("kind") == "event_flag":
                            checked_flags.add(clause["id"])
                        elif clause.get("kind") == "item":
                            checked_items.add(clause["id"])
                expression = command["args"][1] if len(command["args"]) > 1 else ""
                stack.append(expression)
            elif command["op"] == "end":
                if not stack:
                    raise SceneParseError(
                        f"scene {scene['scene']} {origin_ref(origin)} "
                        f"command {index}: unmatched end"
                    )
                stack.pop()

            if command["op"] == "trigger":
                flag_id = int_or_none(
                    command["args"][1] if len(command["args"]) > 1 else None
                )
                if flag_id is not None:
                    set_flags.add(flag_id)
            if action_type == "transition" and action:
                target = action.get("target_scene")
                if target is not None:
                    transition_targets.add(target)
            if action_type and action:
                action_groups[action_type].append(action)

            annotated.append(
                {
                    "index": index,
                    "raw": command["raw"],
                    "op": command["op"],
                    "args": command["args"],
                    "guards": guards,
                    "action_type": action_type,
                }
            )
            total_commands += 1
        if stack:
            raise SceneParseError(
                f"scene {scene['scene']} {origin_ref(origin)}: unclosed if {stack!r}"
            )
        if origin["kind"] == "entry":
            scene["script"] = {
                "source_ref": "entry",
                "commands": annotated,
            }
        elif origin["kind"] == "hotspot":
            hotspot = scene["hotspots"][origin["index"]]
            hotspot["source_ref"] = f"hotspot:{origin['index']}"
            hotspot["commands"] = annotated
        else:
            sprite = scene["sprites"][origin["index"]]
            sprite["source_ref"] = f"sprite:{origin['index']}"
            sprite["commands"] = annotated

    scene["actions"] = dict(action_groups)
    scene["flags"] = {
        "checked_event_ids": sorted(checked_flags),
        "set_event_ids": sorted(set_flags),
        "checked_item_ids": sorted(checked_items),
    }
    scene["transition_targets"] = sorted(transition_targets)
    scene["command_count"] = total_commands
    scene["name"] = next(
        (
            text_from_args(action["args"], 1)
            for action in scene["script"]["commands"]
            if action["op"] == "info"
        ),
        None,
    )
    scene["entry_labels"] = [
        text_from_args(action["args"], 1)
        for action in scene["script"]["commands"]
        if action["op"] == "info"
    ]
    scene["shops"] = scene["actions"].get("shop", [])
    scene["heals"] = scene["actions"].get("heal", [])
    scene["fights"] = scene["actions"].get("fight", [])
    scene["transitions"] = scene["actions"].get("transition", [])
    scene["music_cues"] = scene["actions"].get("music", [])


def build_maps(scenes: list[dict[str, Any]]) -> list[dict[str, Any]]:
    grouped: dict[int, list[dict[str, Any]]] = defaultdict(list)
    for scene in scenes:
        grouped[scene["map"]].append(scene)
    result = []
    for map_id in sorted(grouped):
        items = grouped[map_id]
        scene_ids = [scene["scene"] for scene in items]
        names = []
        for scene in items:
            if scene["name"] and scene["name"] not in names:
                names.append(scene["name"])
        shops = [
            event
            for scene in items
            for event in scene["actions"].get("shop", [])
        ]
        heals = [
            event
            for scene in items
            for event in scene["actions"].get("heal", [])
            if event.get("full_restore")
        ]
        fights = [
            event
            for scene in items
            for event in scene["actions"].get("fight", [])
        ]
        music = [
            event
            for scene in items
            for event in scene["actions"].get("music", [])
        ]
        result.append(
            {
                "map": map_id,
                "scene_ids": scene_ids,
                "scene_names": names,
                "save_enabled_scenes": [
                    scene["scene"] for scene in items if scene["save_allowed"]
                ],
                "random_encounter_scenes": [
                    scene["scene"] for scene in items if scene.get("random_encounter")
                ],
                "shop_scene_ids": sorted(
                    {
                        scene["scene"]
                        for scene in items
                        for event in scene["actions"].get("shop", [])
                    }
                ),
                "full_restore_scene_ids": sorted(
                    {
                        scene["scene"]
                        for scene in items
                        for event in scene["actions"].get("heal", [])
                        if event.get("full_restore")
                    }
                ),
                "fight_scene_ids": sorted(
                    {
                        scene["scene"]
                        for scene in items
                        for event in scene["actions"].get("fight", [])
                    }
                ),
                "music_tracks": sorted(
                    {
                        event["track"]
                        for event in music
                        if event.get("track") is not None
                    }
                ),
                "counts": {
                    "scenes": len(items),
                    "commands": sum(scene["command_count"] for scene in items),
                    "shop_opens": sum(
                        1 for event in shops if event.get("action") == "open"
                    ),
                    "shop_closes": sum(
                        1 for event in shops if event.get("action") == "close"
                    ),
                    "full_restores": len(heals),
                    "fights": len(fights),
                    "item_actions": sum(
                        len(scene["actions"].get("item", [])) for scene in items
                    ),
                    "event_flags_set": sum(
                        len(scene["actions"].get("event_flag_set", []))
                        for scene in items
                    ),
                    "transitions": sum(
                        len(scene["actions"].get("transition", []))
                        for scene in items
                    ),
                    "music_cues": len(music),
                },
            }
        )
    return result


def parse_audit_mapping(path: Path) -> list[dict[str, Any]]:
    if not path.exists():
        return []
    result: list[dict[str, Any]] = []
    pattern = re.compile(
        r"^\|\s*`([^`]+)`\s*\|\s*([^|]+?)\s*\|\s*(\d+)\s*\|\s*"
        r"([^|]+?)\s*\|\s*([^|]+?)\s*\|\s*$"
    )
    for line in path.read_text(encoding="utf-8").splitlines():
        match = pattern.match(line)
        if not match:
            continue
        result.append(
            {
                "current_room": match.group(1).strip(),
                "area": match.group(2).strip(),
                "source_map": int(match.group(3)),
                "original_scene_meaning": match.group(4).strip(),
                "current_reinterpretation": match.group(5).strip(),
            }
        )
    return result


LANDMARK_WARNINGS = [
    {
        "current_room": "catacomb-sanctum",
        "landmark": "Ice apostle story encounter",
        "actual_scenes": [31],
        "actual_map": 31,
        "warning": (
            "The current room reuses source map 19 (storeroom). "
            "The ice-apostle fight is scene 31 on map 31, not map 19."
        ),
    },
    {
        "current_room": "clock-sanctum",
        "landmark": "Fire apostle story encounter",
        "actual_scenes": [38],
        "actual_map": 38,
        "warning": (
            "The current room reuses source map 12 (basement entrance). "
            "The fire-apostle fight is scene 38 on map 38."
        ),
    },
    {
        "current_room": "gallery-sanctum",
        "landmark": "William / ghost-apostle story encounter",
        "actual_scenes": [55],
        "actual_map": 55,
        "warning": (
            "The current room reuses source map 26 (secret library room). "
            "The William encounter is scene 55 on map 55."
        ),
    },
    {
        "current_room": "library-observatory",
        "landmark": "Asura joins the party",
        "actual_scenes": [92],
        "actual_map": 66,
        "warning": (
            "The current room reuses source map 30 (underground-floor variant). "
            "Asura joins in scene 92 on map 66 before the Dracula fight."
        ),
    },
    {
        "current_room": "throne-hall",
        "landmark": "Dracula confrontation",
        "actual_scenes": [92, 124],
        "actual_map": 66,
        "warning": (
            "The current room reuses source map 4 (new-quest / rear graveyard). "
            "Dracula's story fights are scene 92 and scene 124 on map 66."
        ),
    },
    {
        "current_room": "gate-hall",
        "landmark": "Intro / training battle",
        "actual_scenes": [122],
        "actual_map": 7,
        "warning": (
            "This mapping is not a safe-room equivalence: map 7 also contains "
            "scene 122, which runs the intro continuation and a battle."
        ),
    },
]


def action_source_label(event: dict[str, Any]) -> str:
    source = event.get("source", {})
    kind = source.get("kind")
    if kind == "entry":
        return "entry"
    if kind == "hotspot":
        return "hotspot " + ",".join(f"{x},{y}" for x, y in source.get("coords", []))
    if kind == "sprite":
        name = source.get("name")
        suffix = f" {name}" if name else ""
        return f"sprite {source.get('id')}{suffix}"
    return str(kind)


def action_ref(event: dict[str, Any]) -> str:
    return str(event.get("command_ref", ""))


def build_integration(
    scenes: list[dict[str, Any]],
    maps: list[dict[str, Any]],
    mapping: list[dict[str, Any]],
) -> dict[str, Any]:
    scenes_by_map: dict[int, list[dict[str, Any]]] = defaultdict(list)
    for scene in scenes:
        scenes_by_map[scene["map"]].append(scene)
    map_by_id = {entry["map"]: entry for entry in maps}
    warnings_by_room = {warning["current_room"]: warning for warning in LANDMARK_WARNINGS}

    mapped = []
    for row in mapping:
        source_map = row["source_map"]
        source_scenes = scenes_by_map.get(source_map, [])
        source_fights = [
            (scene["scene"], enemy["id"], enemy["name"])
            for scene in source_scenes
            for event in scene["actions"].get("fight", [])
            for enemy in event.get("enemies", [])
        ]
        warning = warnings_by_room.get(row["current_room"])
        mapped.append(
            {
                **row,
                "source_scene_ids": [scene["scene"] for scene in source_scenes],
                "source_scene_names": [
                    scene["name"] for scene in source_scenes if scene["name"]
                ],
                "source_shop_scene_ids": map_by_id.get(source_map, {}).get(
                    "shop_scene_ids", []
                ),
                "source_full_restore_scene_ids": map_by_id.get(source_map, {}).get(
                    "full_restore_scene_ids", []
                ),
                "source_fight_scene_ids": map_by_id.get(source_map, {}).get(
                    "fight_scene_ids", []
                ),
                "source_fights": source_fights,
                "landmark_warning": warning,
            }
        )

    current_source_maps = {row["source_map"] for row in mapping}
    scripted_maps = {entry["map"] for entry in maps}
    return {
        "documentation": AUDIT_FILE.relative_to(ROOT).as_posix(),
        "mapping": mapped,
        "current_source_maps": sorted(current_source_maps),
        "scripted_source_maps": sorted(scripted_maps),
        "scripted_source_maps_not_reused": sorted(scripted_maps - current_source_maps),
        "landmark_warnings": LANDMARK_WARNINGS,
    }


def count_actions(scenes: list[dict[str, Any]], action_type: str) -> int:
    return sum(len(scene["actions"].get(action_type, [])) for scene in scenes)


def build_reachability(
    scenes: list[dict[str, Any]],
    event_file: dict[str, Any],
) -> dict[str, Any]:
    scene_ids = {scene["scene"] for scene in scenes}
    graph: dict[int, set[int]] = defaultdict(set)
    for scene in scenes:
        for action in scene["actions"].get("transition", []):
            target = action.get("target_scene")
            if target in scene_ids:
                graph[scene["scene"]].add(target)

    roots = {1}
    for event in event_file["nonempty"]:
        for command in event["commands"]:
            if command["op"] == "scene":
                target = int_or_none(
                    command["args"][1] if len(command["args"]) > 1 else None
                )
                if target in scene_ids:
                    roots.add(target)

    seen: set[int] = set()
    queue = deque(sorted(roots))
    while queue:
        current = queue.popleft()
        if current in seen:
            continue
        seen.add(current)
        queue.extend(sorted(graph[current] - seen))

    unreachable = sorted(scene_ids - seen)
    return {
        "roots": sorted(roots),
        "reachable_scene_ids": sorted(seen),
        "unreachable_scene_ids": unreachable,
    }


def build_summary(
    scenes: list[dict[str, Any]],
    maps: list[dict[str, Any]],
    ctx: ExtractionContext,
    event_file: dict[str, Any],
) -> dict[str, Any]:
    all_commands = [
        command
        for scene in scenes
        for _, commands in source_commands(scene)
        for command in commands
    ]
    all_actions = [
        action
        for scene in scenes
        for actions in scene["actions"].values()
        for action in actions
    ]
    command_counts = Counter(command["op"] for command in all_commands)
    action_counts = Counter(
        action_type
        for scene in scenes
        for action_type, actions in scene["actions"].items()
        for _ in actions
    )
    music_cues = [
        action
        for scene in scenes
        for action in scene["actions"].get("music", [])
        if action.get("track")
    ]
    fight_actions = [
        action
        for scene in scenes
        for action in scene["actions"].get("fight", [])
    ]
    item_actions = [
        action
        for scene in scenes
        for action in scene["actions"].get("item", [])
    ]
    money_actions = [
        action
        for scene in scenes
        for action in scene["actions"].get("money", [])
    ]
    transition_actions = [
        action
        for scene in scenes
        for action in scene["actions"].get("transition", [])
    ]
    heal_actions = [
        action
        for scene in scenes
        for action in scene["actions"].get("heal", [])
        if action.get("full_restore")
    ]
    shop_actions = [
        action
        for scene in scenes
        for action in scene["actions"].get("shop", [])
    ]
    checked_flags = sorted(
        {
            event_id
            for scene in scenes
            for event_id in scene["flags"]["checked_event_ids"]
        }
    )
    set_flags = sorted(
        {
            event_id
            for scene in scenes
            for event_id in scene["flags"]["set_event_ids"]
        }
    )
    checked_items = sorted(
        {
            event_id
            for scene in scenes
            for event_id in scene["flags"]["checked_item_ids"]
        }
    )
    used_item_ids = sorted(
        {
            action["item_id"]
            for action in item_actions
            if action.get("item_id") is not None
        }
        | {
            item["id"]
            for action in shop_actions
            for item in action.get("stock", [])
            if item.get("id") is not None
        }
    )
    used_fighter_ids = sorted(
        {
            enemy["id"]
            for action in fight_actions
            for enemy in action.get("enemies", [])
            if enemy.get("id") is not None
        }
        | {
            record["enemy_id"]
            for scene in scenes
            for record in (scene.get("random_encounter") or {}).get("records", [])
        }
    )
    mission_ids = sorted(
        {
            action.get("mission_id")
            for scene in scenes
            for action in scene["actions"].get("mission", [])
            if action.get("mission_id") is not None
        }
    )
    transition_targets = {
        action.get("target_scene")
        for action in transition_actions
        if action.get("target_scene") is not None
    }
    missing_targets = sorted(transition_targets - {scene["scene"] for scene in scenes})
    reachability = build_reachability(scenes, event_file)
    unresolved_system_messages = sorted(
        {
            action["system_message_id"]
            for scene in scenes
            for action in scene["actions"].get("dialogue", [])
            if action.get("system_message_id") is not None
            and action.get("system_message") is None
        }
    )
    placeholder_item_ids = sorted(
        item_id
        for item_id in used_item_ids
        if item_id in ctx.items
        and (
            ctx.items[item_id].get("name") in (None, "新物品")
            or ctx.items[item_id].get("description") in (None, "无说明")
        )
    )
    unresolved_fighter_ids = sorted(
        fighter_id
        for fighter_id in used_fighter_ids
        if fighter_id not in ctx.fighters or not ctx.fighters[fighter_id].get("name")
    )
    shop_opens = [action for action in shop_actions if action.get("action") == "open"]
    shop_closes = [action for action in shop_actions if action.get("action") == "close"]
    scenes_with_shops = sorted(
        {
            scene["scene"]
            for scene in scenes
            if scene["actions"].get("shop")
        }
    )
    scenes_with_full_restores = sorted(
        {
            scene["scene"]
            for scene in scenes
            if any(
                action.get("full_restore")
                for action in scene["actions"].get("heal", [])
            )
        }
    )
    scenes_with_fights = sorted(
        {
            scene["scene"]
            for scene in scenes
            if scene["actions"].get("fight")
        }
    )
    tracks = sorted({action["track"] for action in music_cues})
    item_names = sorted(
        {
            action["item"].get("name")
            for action in item_actions
            if action.get("item") and action["item"].get("name")
        }
    )
    return {
        "scene_count": len(scenes),
        "scene_ids": [scene["scene"] for scene in scenes],
        "source_map_count": len(maps),
        "hotspot_count": sum(len(scene["hotspots"]) for scene in scenes),
        "sprite_count": sum(len(scene["sprites"]) for scene in scenes),
        "save_enabled_scene_count": sum(1 for scene in scenes if scene["save_allowed"]),
        "command_count": len(all_commands),
        "command_counts": dict(sorted(command_counts.items())),
        "action_counts": dict(sorted(action_counts.items())),
        "message_count": len(
            [action for scene in scenes for action in scene["actions"].get("message", [])]
        ),
        "dialogue_count": len(
            [action for scene in scenes for action in scene["actions"].get("dialogue", [])]
        ),
        "choice_count": len(
            [action for scene in scenes for action in scene["actions"].get("choice", [])]
        ),
        "shop_open_count": len(shop_opens),
        "shop_close_count": len(shop_closes),
        "shop_scene_count": len(scenes_with_shops),
        "shop_scene_ids": scenes_with_shops,
        "full_restore_count": len(heal_actions),
        "full_restore_scene_count": len(scenes_with_full_restores),
        "full_restore_scene_ids": scenes_with_full_restores,
        "fight_count": len(fight_actions),
        "fight_scene_count": len(scenes_with_fights),
        "fight_scene_ids": scenes_with_fights,
        "fight_enemy_ids": sorted(
            {
                enemy["id"]
                for action in fight_actions
                for enemy in action.get("enemies", [])
                if enemy.get("id") is not None
            }
        ),
        "fight_enemy_names": sorted(
            {
                enemy["name"]
                for action in fight_actions
                for enemy in action.get("enemies", [])
                if enemy.get("name")
            }
        ),
        "item_action_count": len(item_actions),
        "item_grant_count": sum(
            1 for action in item_actions if action.get("direction") == "grant"
        ),
        "item_remove_count": sum(
            1 for action in item_actions if action.get("direction") == "remove"
        ),
        "distinct_item_action_ids": sorted(
            {
                action["item_id"]
                for action in item_actions
                if action.get("item_id") is not None
            }
        ),
        "item_names_touched": item_names,
        "money_action_count": len(money_actions),
        "money_gain_count": sum(
            1 for action in money_actions if action.get("direction") == "gain"
        ),
        "money_spend_count": sum(
            1 for action in money_actions if action.get("direction") == "spend"
        ),
        "event_flags_checked": checked_flags,
        "event_flags_set": set_flags,
        "checked_item_ids": checked_items,
        "mission_ids": mission_ids,
        "transition_count": len(transition_actions),
        "distinct_transition_target_count": len(transition_targets),
        "transition_targets": sorted(transition_targets),
        "transition_targets_missing": missing_targets,
        "reachability_roots": reachability["roots"],
        "reachable_scene_count": len(reachability["reachable_scene_ids"]),
        "reachable_scene_ids": reachability["reachable_scene_ids"],
        "unreachable_scene_count": len(reachability["unreachable_scene_ids"]),
        "unreachable_scene_ids": reachability["unreachable_scene_ids"],
        "map_tile_change_count": count_actions(scenes, "map_tile_change"),
        "music_cue_count": len(music_cues),
        "music_track_count": len(tracks),
        "music_tracks": tracks,
        "random_encounter_scene_count": sum(
            1 for scene in scenes if scene.get("random_encounter")
        ),
        "random_encounter_fighter_ids": sorted(
            {
                record["enemy_id"]
                for scene in scenes
                for record in (scene.get("random_encounter") or {}).get("records", [])
            }
        ),
        "payment_action_count": count_actions(scenes, "payment"),
        "magic_action_count": count_actions(scenes, "skill"),
        "mission_action_count": count_actions(scenes, "mission"),
        "condition_count": count_actions(scenes, "condition"),
        "event_bin_count": event_file["count"],
        "event_bin_nonempty_ids": [
            event["id"] for event in event_file["nonempty"]
        ],
        "used_item_ids": used_item_ids,
        "used_fighter_ids": used_fighter_ids,
        "unresolved": {
            "item_ids_not_in_item_bin": sorted(
                item_id for item_id in used_item_ids if item_id not in ctx.items
            ),
            "placeholder_item_ids": placeholder_item_ids,
            "fighter_ids_not_named": unresolved_fighter_ids,
            "transition_targets_missing": missing_targets,
            "system_message_ids_missing": unresolved_system_messages,
            "event_flags_without_event_bin_labels": checked_flags + set_flags,
            "payment_runtime_semantics": (
                "prepay/payment are carrier/SMS pre-payment commands. "
                "The config prompt table is decoded, but the exact carrier "
                "state-machine behavior remains external to scene scripts."
            ),
            "mission_name_table": (
                "Mission ids/states are preserved, but mission display names "
                "are not present in event.bin or the scene files."
            ),
        },
    }


def md_escape(value: Any, limit: int | None = None) -> str:
    text = "" if value is None else str(value)
    text = text.replace("\n", " ").replace("\r", " ").replace("|", "\\|")
    if limit is not None and len(text) > limit:
        text = text[: limit - 1] + "…"
    return text


def md_cell(value: Any, limit: int | None = 120) -> str:
    return md_escape(value, limit)


def scene_label(scene: dict[str, Any]) -> str:
    name = scene["name"] or "(unnamed)"
    return f"{scene['scene']} {name} (map {scene['map']})"


def format_items(items: list[dict[str, Any]], limit: int = 160) -> str:
    values = []
    for entry in items:
        item = entry.get("item") or {}
        item_id = entry.get("id")
        name = item.get("name") or "unresolved"
        values.append(f"{item_id}:{name}")
    text = ", ".join(values)
    return md_cell(text, limit)


def format_enemies(enemies: list[dict[str, Any]]) -> str:
    return ", ".join(
        f"{entry.get('id')}:{entry.get('name') or 'unresolved'}"
        for entry in enemies
    )


def source_scene_ids_for_map(maps: list[dict[str, Any]], map_id: int) -> list[int]:
    for entry in maps:
        if entry["map"] == map_id:
            return entry["scene_ids"]
    return []


def summarize_scene_actions(scene: dict[str, Any], key: str) -> list[dict[str, Any]]:
    return scene["actions"].get(key, [])


def build_report(
    scenes: list[dict[str, Any]],
    maps: list[dict[str, Any]],
    summary: dict[str, Any],
    integration: dict[str, Any],
    ctx: ExtractionContext,
) -> str:
    lines: list[str] = []

    def add(value: str = "") -> None:
        lines.append(value)

    def table(
        headers: list[str],
        rows: Iterable[list[Any]],
        limit: int = 120,
    ) -> None:
        add("| " + " | ".join(headers) + " |")
        add("|" + "|".join("---" for _ in headers) + "|")
        for row in rows:
            add("| " + " | ".join(md_cell(value, limit) for value in row) + " |")

    add("# Original scene event extraction")
    add()
    add(
        "This report is generated from the original `.sce` files. The JSON "
        "companion contains every normalized command, source location, guard, "
        "dialogue, service, flag, item, fight, transition and music cue."
    )
    add()
    add("## Method")
    add()
    add(
        "- Followed `decompiled/aj.java` and `decompiled/ab.java`: each scene "
        "has a style byte, map byte, an optional random-encounter table, a "
        "save-allowed byte, a hotspot command string, an entry command string, "
        "and a binary sprite table with one command string per actor."
    )
    add(
        "- Recovered authoritative names from `original/property.bin` (fighters), "
        "`original/item.bin` (items, equipment and magic), and decrypted "
        "`original/cfg.bin` (system/payment prompts)."
    )
    add(
        "- Preserved raw commands and numeric IDs. No current-room equivalence "
        "is assumed; original scene/map IDs remain the source of truth."
    )
    add(
        "- `prepay` / `payment` are marked as external SMS/carrier gates. Their "
        "prompt text is decoded, but the carrier payment state machine is not "
        "reconstructed as ordinary in-game currency."
    )
    add()
    add("## Corpus")
    add()
    table(
        ["Metric", "Value"],
        [
            ["Scenes", summary["scene_count"]],
            ["Unique scene maps", summary["source_map_count"]],
            ["Entry/hotspot/sprite command count", summary["command_count"]],
            ["Tile hotspots", summary["hotspot_count"]],
            ["Sprite actors", summary["sprite_count"]],
            ["Save-enabled scenes", summary["save_enabled_scene_count"]],
            ["Shops opened", summary["shop_open_count"]],
            ["Shop close/sell commands", summary["shop_close_count"]],
            ["Full restores (`state -1 -1`)", summary["full_restore_count"]],
            ["Fight triggers", summary["fight_count"]],
            ["Fight scenes", summary["fight_scene_count"]],
            ["Item commands", summary["item_action_count"]],
            ["Money commands", summary["money_action_count"]],
            ["Music cues", summary["music_cue_count"]],
            ["Distinct music tracks used", summary["music_track_count"]],
            ["Scenes with random encounter tables", summary["random_encounter_scene_count"]],
            ["Scene transitions", summary["transition_count"]],
            ["Unique transition targets", summary["distinct_transition_target_count"]],
            ["Event flags set by `trigger`", len(summary["event_flags_set"])],
            ["Event flags checked", len(summary["event_flags_checked"])],
            ["Mission IDs touched", len(summary["mission_ids"])],
            ["`event.bin` records", summary["event_bin_count"]],
            ["Non-empty `event.bin` records", len(summary["event_bin_nonempty_ids"])],
        ],
    )
    add()
    add(
        f"Command count is the sum of all three command-bearing layers. "
        f"The source has `{summary['dialogue_count']}` `say` lines and "
        f"`{summary['message_count']}` `info` messages; the JSON retains them "
        f"with their source and guard conditions."
    )
    add()
    story_boss_markers = (
        "使徒",
        "威廉",
        "德古拉",
        "公爵",
        "骑士",
        "恶魔天使",
    )
    story_boss_scene_ids = sorted(
        {
            scene["scene"]
            for scene in scenes
            for action in scene["actions"].get("fight", [])
            if any(
                marker in (enemy.get("name") or "")
                for enemy in action.get("enemies", [])
                for marker in story_boss_markers
            )
        }
        | {113}
    )
    one_time_grants = [
        (scene, event)
        for scene in scenes
        for event in scene["actions"].get("item", [])
        if event.get("direction") == "grant"
        and any("!event[" in guard for guard in event.get("guards", []))
    ]
    treasure_scene_ids = sorted(
        {scene["scene"] for scene, _ in one_time_grants} | {25, 113}
    )

    def scene_ids_text(ids: Iterable[int]) -> str:
        return ", ".join(str(value) for value in sorted(set(ids)))

    def map_ids_for_scenes(ids: Iterable[int]) -> str:
        by_id = {scene["scene"]: scene for scene in scenes}
        return scene_ids_text(
            by_id[scene_id]["map"] for scene_id in ids if scene_id in by_id
        )

    add("## Priority landmarks")
    add()
    add(
        "Rows below summarize what to restore or review first. Full evidence "
        "and every instance remain in the later sections and in the JSON."
    )
    add()
    table(
        ["Priority", "Scenes", "Source maps", "What is there"],
        [
            [
                "Main-story gates / keys",
                scene_ids_text([4, 7, 8, 25, 38, 51, 113]),
                map_ids_for_scenes([4, 7, 8, 25, 38, 51, 113]),
                "Cross slot, iron-key gate, memory-hut fork, alchemy-book "
                "reveal, fire-apostle/final portal, final prayer gate, "
                "final-weapon ultimate chest gate",
            ],
            [
                "Boss encounters",
                scene_ids_text(story_boss_scene_ids),
                map_ids_for_scenes(story_boss_scene_ids),
                "Ice/fire/ghost apostles, William, Dracula phases, demon "
                "angel, dark duke, black dragon knight, repeatable DraLered",
            ],
            [
                "Shops",
                scene_ids_text(summary["shop_scene_ids"]),
                map_ids_for_scenes(summary["shop_scene_ids"]),
                f"{summary['shop_open_count']} opens and "
                f"{summary['shop_close_count']} close/sell commands",
            ],
            [
                "Prayer / lottery",
                "39, 51",
                "39, 51",
                "God-stone prayer with four reward groups; 100/1000/10000 "
                "gold prayer lottery",
            ],
            [
                "Save / full heal",
                scene_ids_text(
                    [2, 31, 32, 50, 53, 55, 92, 104, 105, 106, 107, 124]
                ),
                map_ids_for_scenes(
                    [2, 31, 32, 50, 53, 55, 92, 104, 105, 106, 107, 124]
                ),
                "95 save-enabled scenes; explicit paid heals 50/150/300 gold; "
                "map-50 safe hubs; story heals retained as post-fight actions",
            ],
            [
                "Treasure / one-time rewards",
                scene_ids_text(treasure_scene_ids),
                map_ids_for_scenes(treasure_scene_ids),
                f"{len(one_time_grants)} guarded one-time grants plus ultimate "
                "chests in scene 113",
            ],
            [
                "Original-graph orphans",
                scene_ids_text(summary["unreachable_scene_ids"]),
                map_ids_for_scenes(summary["unreachable_scene_ids"]),
                "No inbound `scene` transition from scene 1 or event 0",
            ],
            [
                "Missing from current route",
                f"{len(integration['scripted_source_maps_not_reused'])} source maps",
                scene_ids_text(integration["scripted_source_maps_not_reused"]),
                "Current Godot route reuses only "
                f"{len(integration['current_source_maps'])} of "
                f"{len(integration['scripted_source_maps'])} source maps",
            ],
        ],
        limit=260,
    )
    add()
    add("## Main-story gates and key checks")
    add()
    add(
        "These are progression blockers found directly in command blocks. "
        "`halt` means the route stops unless the condition is satisfied."
    )
    add()
    table(
        ["Scene", "Map", "Gate", "Condition", "Effect"],
        [
            [
                4,
                4,
                "Dracula tomb cross slot",
                "`!event[66]` + `item[38,1]`",
                "Consume 十字架, open the tomb stairs, trigger event 66; "
                "without it the game reports a cross-shaped recess",
            ],
            [
                7,
                7,
                "Tower route iron-key gate",
                "`!event[38]`",
                "Dialogue says the iron key is required, then `halt`; "
                "scene 5 is reachable only after event 38",
            ],
            [
                25,
                25,
                "Alchemy-book shelf reveal",
                "`item[39,1]`",
                "Consume 炼金之书, trigger event 80 and reveal the final-weapon "
                "recipe; the same entry grants 木门钥匙 and 1000 gold",
            ],
            [
                8,
                8,
                "Memory-hut variant fork",
                "`event[73]` / `!event[55]`",
                "event 73 -> scene 107; before event 55 -> scene 50; otherwise "
                "scene 105",
            ],
            [
                38,
                38,
                "Fire-apostle / final-portal gate",
                "`!event[55]`",
                "Fight 炎魔使徒; winning sets event 55 and transfers to scene "
                "105",
            ],
            [
                51,
                51,
                "Final prayer gate",
                "`!event[113]`",
                "Dialogue then battle scene 126 (恶魔天使); winning triggers "
                "event 113",
            ],
            [
                113,
                74,
                "Ultimate chest gate",
                "`!event[98]`",
                "`halt` with “必须合成最终武器才能开启终极宝箱”; the two "
                "chests grant 箜之星晨剑 and 所罗门之杖",
            ],
        ],
        limit=260,
    )
    add()
    add("## Scene inventory")
    add()
    add(
        "`cmds` is the reconciled count across entry, hotspot and sprite "
        "command lists. `S` means the scene's save-allowed byte is set."
    )
    add()
    scene_rows = []
    for scene in scenes:
        scene_rows.append(
            [
                scene["scene"],
                scene["map"],
                scene["style"],
                scene["name"] or "",
                scene["command_count"],
                len(scene["hotspots"]),
                len(scene["sprites"]),
                "yes" if scene["save_allowed"] else "",
                len(scene["actions"].get("shop", [])),
                len(
                    [
                        event
                        for event in scene["actions"].get("heal", [])
                        if event.get("full_restore")
                    ]
                ),
                len(scene["actions"].get("fight", [])),
                ", ".join(
                    sorted(
                        {
                            event["track"]
                            for event in scene["actions"].get("music", [])
                            if event.get("track")
                        }
                    )
                ),
            ]
        )
    table(
        ["Scene", "Map", "Style", "Name", "Cmds", "Hots", "Sprites", "S", "Shop", "Heal", "Fight", "Music"],
        scene_rows,
    )
    add()
    add("## Shops")
    add()
    shop_rows = []
    for scene in scenes:
        for event in scene["actions"].get("shop", []):
            if event.get("action") == "open":
                shop_rows.append(
                    [
                        scene["scene"],
                        scene["map"],
                        action_source_label(event),
                        event.get("kind"),
                        len(event.get("stock", [])),
                        format_items(event.get("stock", []), 240),
                        md_cell(event.get("context"), 140),
                    ]
                )
    table(
        ["Scene", "Map", "Source", "Kind", "Stock", "Stock IDs/names", "Context"],
        shop_rows,
    )
    add()
    add(
        "`shop 1` commands are retained as close/sell-screen actions in the "
        "JSON. Their scene/source locations are recorded even when there is "
        "no stock list."
    )
    add()
    add("## Healing and rest points")
    add()
    add(
        "Every full restore is listed. `paid_service` requires a negative "
        "in-game money command in the same source command block; `safe_hub` "
        "means the map-50 memory-hut variants. Story heals are not silently "
        "converted into shop services."
    )
    add()
    heal_rows = []
    for scene in scenes:
        for event in scene["actions"].get("heal", []):
            if not event.get("full_restore"):
                continue
            heal_rows.append(
                [
                    scene["scene"],
                    scene["map"],
                    action_source_label(event),
                    event.get("category"),
                    event.get("cost") if event.get("cost") is not None else "",
                    md_cell(event.get("context"), 180),
                    ", ".join(event.get("guards", [])),
                ]
            )
    table(
        ["Scene", "Map", "Source", "Category", "Gold cost", "Context", "Guards"],
        heal_rows,
    )
    add()
    add("## Prayer, lottery, and save services")
    add()
    add(
        "`祈祷室` and `神秘小屋` are not ordinary shops. The first consumes a "
        "god stone for a random relic set; the second is a paid prayer "
        "lottery. Both autosave in at least one branch. Paid heal NPCs also "
        "offer save and teleport, so they are listed here rather than treated "
        "as free rest points."
    )
    add()
    table(
        ["Scene", "Map", "Service", "Cost", "Effects", "Save"],
        [
            [
                39,
                39,
                "祈祷室 / god-stone prayer",
                "神石 item 18, bought through external payment "
                "(`payment 0 2 12`), not ordinary gold",
                "Consume one 神石, then one fixed group: "
                "[88,80,72], [88,81,71], [88,41,89], [88,52,89]; "
                "shop stock 10 items",
                "`asave` after prayer; paid stone also saves",
            ],
            [
                51,
                51,
                "神秘小屋 / prayer lottery",
                "100 / 1000 / 10000 gold tiers",
                "Coin and item prize pools, plus one-time story blessings "
                "(events 102-104); shop stock 8 top-tier items",
                "Autosave branches (25 save actions)",
            ],
            [
                31,
                31,
                "Paid heal + save + teleport",
                "50 gold",
                "Full restore (`state -1 -1`), save, or teleport to scene 8",
                "Explicit `asave` option",
            ],
            [
                32,
                32,
                "Paid heal + save + teleport",
                "150 gold",
                "Full restore, save, or teleport to scene 104",
                "Explicit `asave` option",
            ],
            [
                53,
                53,
                "Paid heal + save + teleport",
                "300 gold",
                "Full restore, save, or teleport to scene 106",
                "Explicit `asave` option",
            ],
            [
                "50, 104-107",
                50,
                "忆之小屋 safe hubs",
                "0 gold",
                "Repeated full restore, shops, party/skill services",
                "Save-enabled; explicit `asave` actions present",
            ],
            [
                2,
                2,
                "小精灵 free heal",
                "0 gold",
                "Full restore on choice 1",
                "Scene is save-enabled",
            ],
        ],
        limit=260,
    )
    add()
    add("## Fight triggers")
    add()
    add(
        "Fighter IDs are resolved from `property.bin`; no fight ID is guessed "
        "from a numeric range. The `fight` grammar is "
        "`fight mode x battleBackground enemyCount enemyIds... [dialogue]`."
    )
    add()
    fight_rows = []
    for scene in scenes:
        for event in scene["actions"].get("fight", []):
            first_dialogue = (
                event.get("dialogue_lines", [""])[0]
                if event.get("dialogue_lines")
                else event.get("context", "")
            )
            fight_rows.append(
                [
                    scene["scene"],
                    scene["map"],
                    action_source_label(event),
                    event.get("mode"),
                    event.get("battle_background"),
                    format_enemies(event.get("enemies", [])),
                    md_cell(first_dialogue, 180),
                    ", ".join(event.get("guards", [])),
                ]
            )
    table(
        ["Scene", "Map", "Source", "Mode", "BG", "Enemies", "First dialogue/context", "Guards"],
        fight_rows,
    )
    add()
    add(
        "The five repeated scene-113 fight commands are retained: they are "
        "five separate actor areas for the repeatable DraLered challenge, not "
        "one deduplicated encounter."
    )
    add()
    add("### Story-boss subset")
    add()
    table(
        ["Scene", "Map", "Boss", "Guard", "Role"],
        [
            [31, 31, "冰魔使徒 (20)", "`!event[36]`", "Ice apostle"],
            [38, 38, "炎魔使徒 (31)", "`!event[55]`", "Fire apostle"],
            [
                55,
                55,
                "幽灵使徒 (42) + 威廉 (41)",
                "`!event[73]`",
                "William / ghost apostle",
            ],
            [
                92,
                66,
                "魔王德古拉 (56/57, then 65/66)",
                "`!event[101]` / `event[101]`",
                "Dracula fake-body phases",
            ],
            [
                124,
                66,
                "魔王德古拉 (60, then 61/62)",
                "none",
                "Final Dracula phases",
            ],
            [126, 63, "恶魔天使 (70)", "none", "Final prayer gate"],
            [114, 74, "黑暗公爵 (47)", "`!event[89]`", "Optional guardian"],
            [115, 74, "黑龙骑士 (48)", "`!event[90]`", "Optional guardian"],
            [113, 74, "德拉雷德 (64)", "none", "Repeatable challenge, 5 areas"],
        ],
    )
    add()
    add("## Music cues")
    add()
    add(
        "All `psound` cues are listed by map. `-1` is a looping cue; `1` is "
        "a one-shot cue in the original player. The source scripts use 14 "
        "distinct track names, although the asset directory contains 17 MIDI "
        "files."
    )
    add()
    music_by_map: dict[int, list[str]] = defaultdict(list)
    for scene in scenes:
        for event in scene["actions"].get("music", []):
            track = event.get("track")
            if not track:
                continue
            mode = event.get("mode")
            mode_label = "loop" if mode == -1 else "one-shot" if mode == 1 else str(mode)
            music_by_map[scene["map"]].append(
                f"{scene['scene']}:{track}({mode_label})"
            )
    table(
        ["Map", "Scenes and cues"],
        [
            [map_id, ", ".join(music_by_map[map_id])]
            for map_id in sorted(music_by_map)
        ],
    )
    add()
    add("## Item and money events")
    add()
    add(
        f"`item` has {summary['item_grant_count']} grant commands, "
        f"{summary['item_remove_count']} remove commands and "
        f"{len(summary['distinct_item_action_ids'])} distinct item IDs. "
        f"`money` has {summary['money_gain_count']} gain commands and "
        f"{summary['money_spend_count']} spend/loss commands. "
        "Positive/negative values are preserved; `item -9` is not converted "
        "into an assumed stack rule."
    )
    add()
    add(
        "The item table resolves every ID that appears in a scene command or "
        "shop stock. `one_time_event_flags` in the JSON marks a grant that is "
        "guarded by `!event[N]` and followed by `trigger N` in the same "
        "command block; this is an inference from guard structure, not a "
        "replacement for the raw command pair."
    )
    add()
    item_scene_rows = []
    for scene in scenes:
        item_events = scene["actions"].get("item", [])
        money_events = scene["actions"].get("money", [])
        if not item_events and not money_events:
            continue
        grants = [
            event
            for event in item_events
            if event.get("direction") == "grant"
        ]
        removes = [
            event
            for event in item_events
            if event.get("direction") == "remove"
        ]
        one_time = [
            event
            for event in item_events
            if event.get("one_time_event_flags")
        ]
        item_scene_rows.append(
            [
                scene["scene"],
                scene["map"],
                len(grants),
                len(removes),
                len(one_time),
                md_cell(
                    ", ".join(
                        f"{event['item_id']}:{(event.get('item') or {}).get('name') or 'unresolved'}"
                        f"x{event.get('quantity')}"
                        for event in grants
                    ),
                    180,
                ),
                md_cell(
                    ", ".join(
                        f"{event.get('delta'):+d}"
                        for event in money_events
                        if event.get("delta") is not None
                    ),
                    100,
                ),
            ]
        )
    table(
        ["Scene", "Map", "Item +", "Item -", "Guarded grants", "Grants", "Money deltas"],
        item_scene_rows,
    )
    add()
    add("## Treasure chests and one-time rewards")
    add()
    add(
        "This table lists grants explicitly guarded by `!event[...]`, which "
        "is the strongest direct evidence of a one-time chest/reward. It does "
        "not include ordinary purchases or repeatable lottery results. The "
        "ultimate chests in scene 113 are gated by event 98 and are called "
        "out after the table."
    )
    add()
    table(
        ["Scene", "Map", "Item", "Source", "Guards", "Context"],
        [
            [
                scene["scene"],
                scene["map"],
                f"{event['item_id']}:{event['item']['name']}",
                action_source_label(event),
                ", ".join(event.get("guards", [])),
                md_cell(event.get("context"), 120),
            ]
            for scene, event in one_time_grants
        ],
        limit=160,
    )
    add()
    add(
        "Scene 113 / map 74 holds two ultimate chests. Before event 98 both "
        "actors `halt` with “必须合成最终武器才能开启终极宝箱”. After the "
        "final weapon is synthesized, they grant `42:箜之星晨剑` and "
        "`53:所罗门之杖` and trigger events 99-101. Scene 4 consumes "
        "`38:十字架` to open the Dracula tomb; scene 25 consumes "
        "`39:炼金之书` to reveal the final-weapon recipe and grants "
        "`20:木门钥匙` plus 1000 gold."
    )
    add()
    add("## Flags, missions, and services")
    add()
    add(
        f"`trigger` sets {len(summary['event_flags_set'])} distinct event IDs; "
        f"`if event[...]` checks {len(summary['event_flags_checked'])} distinct "
        "event IDs. `event.bin` contains 301 records but only event 0 has "
        "commands, so gameplay flag names are not available from that table."
    )
    add()
    add(
        f"Mission commands touch {len(summary['mission_ids'])} IDs "
        f"(`{', '.join(str(value) for value in summary['mission_ids'])}`). "
        "Mission display names are not present in the source tables."
    )
    add()
    add(
        f"External payment commands: {summary['payment_action_count']}. "
        "They follow `prepay N` with `payment mode amount service`, then test "
        "`pay=0/1`. The decoded config prompts are available in the JSON and "
        "refer to SMS/carrier charges, not ordinary gold."
    )
    add()
    add("## Map grouping")
    add()
    table(
        ["Map", "Scenes", "Names", "Shops", "Full restores", "Fights", "Music"],
        [
            [
                entry["map"],
                ", ".join(str(value) for value in entry["scene_ids"]),
                ", ".join(entry["scene_names"]),
                ", ".join(str(value) for value in entry["shop_scene_ids"]),
                ", ".join(str(value) for value in entry["full_restore_scene_ids"]),
                ", ".join(str(value) for value in entry["fight_scene_ids"]),
                ", ".join(entry["music_tracks"]),
            ]
            for entry in maps
        ],
    )
    add()
    add("## Unreachable scenes and route gaps")
    add()
    route_roots = ", ".join(str(value) for value in summary["reachability_roots"])
    add(
        f"Graph reachability starts from scene 1 plus every `scene` command in "
        "a non-empty `event.bin` record "
        f"(roots: {route_roots}). It follows "
        "every parsed `scene` transition without testing guard feasibility, "
        "so it is an upper bound on story reachability. Scenes with no "
        "inbound edge are graph orphans, not proof that the original binary "
        "could never load them by another mechanism."
    )
    add()
    scene_by_id = {scene["scene"]: scene for scene in scenes}
    inbound_counts = Counter(
        target
        for scene in scenes
        for target in scene["transition_targets"]
    )
    table(
        ["Scene", "Map", "Name", "Inbound", "Outgoing", "Interpretation"],
        [
            [
                scene_by_id[scene_id]["scene"],
                scene_by_id[scene_id]["map"],
                scene_by_id[scene_id]["name"],
                inbound_counts[scene_id],
                ", ".join(
                    str(value)
                    for value in sorted(scene_by_id[scene_id]["transition_targets"])
                ),
                "No parsed scene points here; likely alternate/removed entry",
            ]
            for scene_id in summary["unreachable_scene_ids"]
        ],
    )
    add()
    missing_maps = integration["scripted_source_maps_not_reused"]
    add(
        f"Separately, the current Godot route reuses "
        f"{len(integration['current_source_maps'])} of "
        f"{len(integration['scripted_source_maps'])} scripted source maps. "
        f"The {len(missing_maps)} source maps absent from the current mapping "
        f"are: `{', '.join(str(value) for value in missing_maps)}`. Absence "
        "from the current route does not mean the original map is unreachable."
    )
    add()
    add("## Integration with the current Godot route")
    add()
    add(
        "The current route is a curated re-theme. The following table comes "
        "from `godot/docs/CONTENT_AUDIT.md`; source scene/map data should be "
        "used when restoring behavior, not assumed from the current room name."
    )
    add()
    integration_rows = []
    for row in integration["mapping"]:
        warning = row.get("landmark_warning")
        integration_rows.append(
            [
                f"`{row['current_room']}`",
                row["area"],
                row["source_map"],
                row["original_scene_meaning"],
                row["current_reinterpretation"],
                ", ".join(str(value) for value in row["source_scene_ids"]),
                "WARNING" if warning else "",
            ]
        )
    table(
        ["Current room", "Area", "Source map", "Original scene meaning", "Current reinterpretation", "Source scenes", "Note"],
        integration_rows,
    )
    add()
    add("### Landmark mismatches")
    add()
    for warning in integration["landmark_warnings"]:
        add(
            f"- **{warning['current_room']}**: {warning['warning']} "
            f"Actual scene(s): {', '.join(str(value) for value in warning['actual_scenes'])} "
            f"on map {warning['actual_map']}."
        )
    add()
    add(
        "The source scripts use "
        f"{len(integration['scripted_source_maps'])} maps, while the current "
        f"audit maps only {len(integration['current_source_maps'])} source maps "
        "into current rooms. "
        f"{len(integration['scripted_source_maps_not_reused'])} scripted source "
        "maps are therefore absent from the current-room mapping."
    )
    add()
    add("## Unresolved or deliberately not inferred")
    add()
    add(
        "- Item IDs used by scenes/shops are all present and named in "
        "`item.bin`; placeholders in the full item table were not used by "
        "scene commands."
    )
    add(
        "- Fighter IDs used by fixed fights and random-encounter tables are "
        "all present in `property.bin`."
    )
    add(
        "- Event-flag names are unavailable because only `event.bin` event 0 "
        "has data. Flag IDs are still exact and guarded actions are retained."
    )
    add(
        "- Mission states are preserved but there is no authoritative mission "
        "name table in the inspected source."
    )
    add(
        "- `prepay`/`payment` carrier behavior and the meaning of `verify` "
        "are external to scene scripts; raw values and decoded prompts are "
        "preserved."
    )
    add(
        "- `say -1` is narration; `say 0` is the player/POV speaker. The "
        "speaker's exact current character is not inferred where the script "
        "does not name it."
    )
    add(
        "- Sprite binary fields are retained as `binary_fields` but are not "
        "given speculative gameplay names."
    )
    add()
    add("## Recommended restoration order")
    add()
    add(
        "1. Implement the original scene/map graph independently of the "
        "current room names, using the JSON `scene_ids`, `transition_targets` "
        "and guards."
    )
    add(
        "2. Restore the map-50 memory-hut variants as safe hubs with their "
        "shops and full restores, then map-39/51 prayer and lottery services."
    )
    add(
        "3. Restore the story fights in scene 31 (ice apostle), scene 38 "
        "(fire apostle), scene 55 (William/ghost apostle), scene 92 and 124 "
        "(Dracula phases), scene 113 (repeatable DraLered gate), scene 114/115 "
        "(dark duke / black dragon knight), and scene 126 (demon-angel gate)."
    )
    add(
        "4. Restore the original item/key/flag chains before adding more "
        "rooms; the source scripts contain many one-time guarded rewards and "
        "key-gated doors."
    )
    add(
        "5. Treat map-7 scene 122 as an intro/training battle, not merely a "
        "safe hub, and keep the current-room reuses explicitly documented."
    )
    add()
    add("## Source files")
    add()
    add(
        "Machine-readable output: `reference/scene-events.json` (tracked). "
        f"Extractor: `scripts/extract_scene_events.py`."
    )
    add()
    return "\n".join(lines)


def build_output(
    scenes: list[dict[str, Any]],
    maps: list[dict[str, Any]],
    ctx: ExtractionContext,
    event_file: dict[str, Any],
    summary: dict[str, Any],
    integration: dict[str, Any],
) -> dict[str, Any]:
    return {
        "schema_version": SCHEMA_VERSION,
        "source": {
            "scene_directory": SCENE_DIR.relative_to(ROOT).as_posix(),
            "scene_count": len(scenes),
            "parser_reference": [
                "decompiled/aj.java",
                "decompiled/ab.java",
                "decompiled/f.java",
                "decompiled/l.java",
            ],
        },
        "tables": {
            "fighters": {
                str(key): value
                for key, value in sorted(ctx.fighters.items())
            },
            "items": {
                str(key): value
                for key, value in sorted(ctx.items.items())
            },
            "system_messages": {
                str(key): value
                for key, value in sorted(ctx.system_messages.items())
            },
            "event_bin": {
                "count": event_file["count"],
                "nonempty": event_file["nonempty"],
            },
        },
        "summary": summary,
        "maps": maps,
        "integration": integration,
        "scenes": scenes,
    }


def validate(
    scenes: list[dict[str, Any]],
    maps: list[dict[str, Any]],
    summary: dict[str, Any],
    ctx: ExtractionContext,
) -> None:
    scene_ids = [scene["scene"] for scene in scenes]
    if len(scene_ids) != 111:
        raise AssertionError(f"expected 111 scenes, got {len(scene_ids)}")
    if len(set(scene_ids)) != len(scene_ids):
        raise AssertionError("duplicate scene ids")
    expected = sorted(
        int(path.stem) for path in SCENE_DIR.glob("*.sce")
    )
    if scene_ids != expected:
        raise AssertionError(
            f"scene id mismatch: parsed={scene_ids}, files={expected}"
        )
    reachable = set(summary["reachable_scene_ids"])
    unreachable = set(summary["unreachable_scene_ids"])
    if reachable & unreachable:
        raise AssertionError("reachability sets overlap")
    if sorted(reachable | unreachable) != scene_ids:
        raise AssertionError("reachability sets do not cover all scenes")
    for scene in scenes:
        if scene["scene"] != int(Path(scene["file"]).stem):
            raise AssertionError(f"scene {scene['scene']}: file id mismatch")
        if scene["command_count"] != sum(
            len(commands) for _, commands in source_commands(scene)
        ):
            raise AssertionError(f"scene {scene['scene']}: command count mismatch")
        for target in scene["transition_targets"]:
            if target not in set(scene_ids):
                raise AssertionError(
                    f"scene {scene['scene']}: missing transition target {target}"
                )
        for event in scene["actions"].get("fight", []):
            for enemy in event.get("enemies", []):
                if enemy.get("id") is not None and enemy["id"] not in ctx.fighters:
                    raise AssertionError(
                        f"scene {scene['scene']}: missing fighter {enemy['id']}"
                    )
        for event in scene["actions"].get("item", []):
            item_id = event.get("item_id")
            if item_id is not None and item_id not in ctx.items:
                raise AssertionError(
                    f"scene {scene['scene']}: missing item {item_id}"
                )
        for event in scene["actions"].get("shop", []):
            for stock in event.get("stock", []):
                item_id = stock.get("id")
                if item_id is not None and item_id not in ctx.items:
                    raise AssertionError(
                        f"scene {scene['scene']}: missing shop item {item_id}"
                    )
    if sum(entry["counts"]["commands"] for entry in maps) != summary["command_count"]:
        raise AssertionError("map command totals do not reconcile")
    if len(maps) != summary["source_map_count"]:
        raise AssertionError("map count does not reconcile")
    if summary["shop_open_count"] + summary["shop_close_count"] != count_actions(
        scenes, "shop"
    ):
        raise AssertionError("shop totals do not reconcile")
    if summary["fight_count"] != count_actions(scenes, "fight"):
        raise AssertionError("fight totals do not reconcile")
    if summary["full_restore_count"] != len(
        [
            event
            for scene in scenes
            for event in scene["actions"].get("heal", [])
            if event.get("full_restore")
        ]
    ):
        raise AssertionError("heal totals do not reconcile")
    if summary["music_cue_count"] != len(
        [
            event
            for scene in scenes
            for event in scene["actions"].get("music", [])
            if event.get("track")
        ]
    ):
        raise AssertionError("music totals do not reconcile")


def main() -> None:
    scene_paths = sorted(SCENE_DIR.glob("*.sce"), key=lambda path: int(path.stem))
    scenes = [read_scene(path) for path in scene_paths]
    fighter_table = load_property(PROPERTY_BIN)
    item_table = load_items(ITEM_BIN)
    event_file = load_event_file(EVENT_BIN)
    system_messages = load_config_messages(CFG_BIN)
    ctx = ExtractionContext(
        fighters=fighter_table,
        items=item_table,
        system_messages=system_messages,
    )

    actor_names = build_actor_names(scenes)
    for scene in scenes:
        annotate_scene(ctx, scene, actor_names[scene["scene"]])

    maps = build_maps(scenes)
    summary = build_summary(scenes, maps, ctx, event_file)
    integration = build_integration(
        scenes,
        maps,
        parse_audit_mapping(AUDIT_FILE),
    )
    validate(scenes, maps, summary, ctx)

    output = build_output(
        scenes,
        maps,
        ctx,
        event_file,
        summary,
        integration,
    )
    report = build_report(scenes, maps, summary, integration, ctx)
    JSON_OUT.parent.mkdir(parents=True, exist_ok=True)
    REPORT_OUT.parent.mkdir(parents=True, exist_ok=True)
    JSON_OUT.write_text(
        json.dumps(output, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    REPORT_OUT.write_text(report + "\n", encoding="utf-8")
    print(
        f"wrote {JSON_OUT.relative_to(ROOT)} and {REPORT_OUT.relative_to(ROOT)}: "
        f"{summary['scene_count']} scenes, {summary['command_count']} commands, "
        f"{summary['shop_open_count']} shop opens, {summary['fight_count']} fights, "
        f"{summary['full_restore_count']} full restores, "
        f"{summary['music_cue_count']} music cues"
    )


if __name__ == "__main__":
    main()
