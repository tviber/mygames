#!/usr/bin/env python3
"""Build a reversible, byte-checked SC3 data transplant for the supplied SC2 ROM.

Read both local ROMs directly. Never use the old prototype's invented affixes,
stats, prices, or skill names as source data. No ROM or SRAM is overwritten.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import struct
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SC2_SHA = 'eddcaaf0709ffe0228bbf9b74547fca83dac39bea8b68799ff3335912ca6746b'
SC3_SHA = 'faacf52d72af812774b7db0ef21b108b1a57b4f09ae74a0d0c8c1000ceb614b0'
SC2_WEAPONS, SC2_ITEMS, SC2_STRIDE = 0x499D98, 0x495F18, 0x50
SC3_WEAPONS, SC3_ITEMS = 0xBC1E9C, 0xBBCA9C
RESOURCE_SKILLS_MANIFEST = ROOT / 'analysis/sc3_resource_skills_hook.json'
RESOURCE_SKILLS_LIVE = ROOT / 'analysis/sc3_resource_skills_live.json'
RESOURCE_SKILLS_MANIFEST_SHA = '19e8a0498ebeaa09d8b87020b8768ca946508ea3971fbab002389c11bf54d895'
RESOURCE_SKILLS_BLOB_SHA = '20b95e3ac5d97a005698ce155793117c6024f59efd519e433e0ebe16127a50b0'
EXCLUSIVE_SKILLS_MANIFEST = ROOT / 'analysis/sc3_exclusive_skills_hook.json'
EXCLUSIVE_SKILLS_ISOLATED = ROOT / 'analysis/sc3_exclusive_skills_isolated.json'
EXCLUSIVE_SKILLS_LIVE = ROOT / 'analysis/sc3_exclusive_skills_live.json'
EXCLUSIVE_SKILLS_MANIFEST_SHA = '7f552f977654e25a2f9d8c2f617a523dad1c6643f0853f0a2e70f2c9b2c63e31'
EXCLUSIVE_SKILLS_BLOB_SHA = 'c6eda3da30742b2aca621f65cf473a6166a5079d8c1729997de08632aa944b14'
EXCLUSIVE_SKILLS_ISOLATED_SHA = 'b3ac1105e4dddcf3facfd0bea9e40c75feb596fa56d26bca07f888c85b369333'
EXCLUSIVE_SKILLS_LIVE_SHA = 'e1dcea6f512bf57cb78a72db230b80b4a167baf6577180026a12e41126040434'
CLASSES = ['sword', 'axe', 'spear', 'knuckle', 'drill']


def local_rom(code: bytes, expected: str) -> bytes:
    for path in sorted((ROOT / 'original').iterdir()):
        if path.suffix.lower() == '.zip':
            with zipfile.ZipFile(path) as archive:
                candidates = [archive.read(n) for n in archive.namelist() if n.lower().endswith('.gba')]
        elif path.suffix.lower() == '.gba':
            candidates = [path.read_bytes()]
        else:
            continue
        for rom in candidates:
            if rom[0xAC:0xB0] != code:
                continue
            if hashlib.sha256(rom).hexdigest() != expected:
                raise ValueError(f'{code.decode()} ROM SHA256 differs: {path.name}')
            return rom
    raise FileNotFoundError(f'Missing local {code.decode()} ROM in original/')


def main() -> None:
    sc2, sc3 = local_rom(b'BSKJ', SC2_SHA), local_rom(b'B3CJ', SC3_SHA)
    # Canonical ASCII cache avoids the legacy GBK ZIP entry names being decoded
    # as UTF-8 by Godot. The supplied archives and original SRAM stay untouched.
    cache = ROOT / '.tools/sc2-original.gba'
    cache.parent.mkdir(parents=True, exist_ok=True)
    cache.write_bytes(sc2)
    spec = importlib.util.spec_from_file_location('sc3_text', ROOT / 'scripts/extract_sc3_database.py')
    decoder = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(decoder)
    writes, weapons, items, accessories, ores = [], [], [], [], []

    def write(offset: int, data: bytes, source_offset: int, kind: str, entry: int, field: str):
        before = sc2[offset:offset + len(data)]
        if before != data:
            writes.append(dict(offset=offset, before=before.hex(), after=data.hex(),
                               source_offset=source_offset, kind=kind, entry=entry, field=field))

    for index in range(200):
        target = SC2_WEAPONS + index * SC2_STRIDE
        source = SC3_WEAPONS + index * 0x58
        assert sc2[target + 0x12] == index // 40
        assert sc3[source + 0x12] == index // 40 + 2
        atk, defense, agility, durability = struct.unpack_from('<HHhH', sc3, source + 0x1C)
        original = struct.unpack_from('<HHh', sc2, target + 0x1A)
        stats = dict(atk=atk, def_=defense, agl=agility, dur=durability)
        # SC2's constructor calls08054030, which reads an unsigned BYTE at
        # record+20. +18 is a different parameter, not DUR. All200 shared
        # SC3 initial DUR values fit in that byte; reject future truncation.
        assert 1 <= durability <= 255
        for field, delta2, delta3, fmt, value in [
            ('dur', 0x20, 0x22, '<B', durability), ('atk', 0x1A, 0x1C, '<H', atk),
            ('def', 0x1C, 0x1E, '<H', defense), ('agl', 0x1E, 0x20, '<h', agility),
        ]:
            write(target + delta2, struct.pack(fmt, value), source + delta3, 'weapon', index, field)
        weapons.append(dict(sc2_id=index, sc3_id=index, weapon_class=CLASSES[index // 40],
                            source_name=decoder.decode_sc3_str(sc3[source:source + 0x10]),
                            sc2_name_hex=sc2[target:target + 0x12].hex(),
                            target_offset=target, source_offset=source, source_stats=stats,
                            original_stats=dict(dur=sc2[target + 0x20], atk=original[0], def_=original[1], agl=original[2])))

    # Preserve the original item use handlers/IDs. Match HP medicine and whetstone
    # semantics, rather than assuming IDs are interchangeable across games.
    consumable_pairs = [(i, i) for i in range(5)] + [(5, 6), (6, 7), (7, 8), (8, 9)]
    consumable_pairs += [(18, 14), (19, 15), (20, 16), (21, 19), (22, 20),
                         (23, 21), (24, 22), (31, 26), (32, 27), (41, 18)]
    for target_id, source_id in consumable_pairs:
        target, source = SC2_ITEMS + target_id * SC2_STRIDE, SC3_ITEMS + source_id * 0x54
        for field, delta, fmt in [('buy_price', 0x18, '<I'), ('sell_price', 0x1C, '<I'),
                                   ('heal_hp', 0x20, '<h'), ('restore_dur', 0x22, '<h')]:
            size = struct.calcsize(fmt)
            write(target + delta, sc3[source + delta:source + delta + size], source + delta,
                  'consumable', target_id, field)
        items.append(dict(sc2_id=target_id, sc3_id=source_id,
                          source_name=decoder.decode_sc3_str(sc3[source:source + 0x10]),
                          target_offset=target, source_offset=source,
                          heal_hp=struct.unpack_from('<h', sc3, source + 0x20)[0],
                          restore_dur=struct.unpack_from('<h', sc3, source + 0x22)[0]))

    # Each game has 15 rings, 15 bracelets, and 15 shoes. Use the real signed
    # base ATK/DEF/AGL bytes from SC3, widened to SC2's signed 16-bit fields.
    for index in range(45):
        target_id, source_id = 100 + index, 150 + index
        target, source = SC2_ITEMS + target_id * SC2_STRIDE, SC3_ITEMS + source_id * 0x54
        assert sc2[target + 0x12] == 3 and sc3[source + 0x12] == 3
        for j, field in enumerate(['atk', 'def', 'agl']):
            value = struct.unpack_from('<b', sc3, source + 0x24 + j)[0]
            write(target + 0x24 + j * 2, struct.pack('<h', value), source + 0x24 + j,
                  'accessory', target_id, field)
        # SC3 only supplies a selling price for accessories; do not invent a
        # shop buying price or change which chapter's shops offer an item.
        write(target + 0x1C, sc3[source + 0x1C:source + 0x20], source + 0x1C,
              'accessory', target_id, 'sell_price')
        accessories.append(dict(sc2_id=target_id, sc3_id=source_id,
                                source_name=decoder.decode_sc3_str(sc3[source:source + 0x10]),
                                target_offset=target, source_offset=source,
                                bonuses=list(struct.unpack_from('<bbb', sc3, source + 0x24))))

    # SC2 weapon+0x24 and SC3 weapon+0x17 refer to the same item50..89
    # by material rank across every shared class. Keep the original ore effects,
    # acquisition events and handler bytes; transplant only names and sale value.
    for index in range(40):
        item_id = 50 + index
        target, source = SC2_ITEMS + item_id * SC2_STRIDE, SC3_ITEMS + item_id * 0x54
        assert sc2[target + 0x12] == sc3[source + 0x12] == 4
        assert sc2[target + 0x14:target + 0x18] == sc3[source + 0x14:source + 0x18] == bytes(4)
        assert struct.unpack_from('<I', sc2, target + 0x18)[0] == struct.unpack_from('<I', sc3, source + 0x18)[0] == 0
        for weapon_class in range(5):
            weapon_id = weapon_class * 40 + index
            assert sc2[SC2_WEAPONS + weapon_id * SC2_STRIDE + 0x24] == item_id
            assert sc3[SC3_WEAPONS + weapon_id * 0x58 + 0x17] == item_id
        write(target + 0x1C, sc3[source + 0x1C:source + 0x20], source + 0x1C,
              'ore', item_id, 'sell_price')
        ores.append(dict(sc2_id=item_id, sc3_id=item_id, material_rank=index,
                         source_name=decoder.decode_sc3_str(sc3[source:source + 0x10]),
                         target_offset=target, source_offset=source,
                         original_sell_price=struct.unpack_from('<I', sc2, target + 0x1C)[0],
                         sell_price=struct.unpack_from('<I', sc3, source + 0x1C)[0],
                         preserved='SC2 category/icon/flags, zero buy price, material effects, inventory IDs, recipe unlock and event grants'))

    # Costs are data, but actions are executable code. Only exact semantic
    # counterparts are mapped; retain each game's own action/learning handler.
    from extract_sc3_arts import APPROVED, SC3_BASE as ART3, SC3_STRIDE as ART3_STRIDE
    skills = []
    for target_id, source_id, name, semantics, old_cost, new_cost in APPROVED:
        target = 0x49E938 + target_id * 0x40 + 0x17
        source = ART3 + source_id * ART3_STRIDE + 0x14
        assert sc2[target] == old_cost
        assert struct.unpack_from('<H', sc3, source)[0] == new_cost and 0 <= new_cost <= 255
        write(target, bytes([new_cost]), source, 'skill_cost', target_id, 'dur_cost')
        skills.append(dict(sc2_id=target_id, sc3_id=source_id, name=name,
                           semantics=semantics, source_cost=new_cost, original_cost=old_cost,
                           target_offset=target, source_offset=source,
                           preserved='SC2 action, weapon eligibility, recipe bytes, learning events'))

    # The translations use incompatible code points. Extend the font in a new
    # ROM region, preserving all original assigned mappings and glyphs, then
    # copy source names by exact glyph bits rather than assuming SJIS meanings.
    from build_sc2_font_extension import generate_extension
    font = generate_extension(sc2, sc3)
    for change in font['writes']:
        writes.append({**change, 'entry': -1})
    font_names = {kind: {record['sc3_id']: record for record in records}
                  for kind, records in font['names'].items()}
    for kind, records, font_kind in [('weapon', weapons, 'weapons'), ('consumable', items, 'items'),
                                     ('accessory', accessories, 'items'), ('ore', ores, 'items'),
                                     ('skill_cost', skills, 'arts')]:
        for record in records:
            source_id, target_id = record['sc3_id'], record['sc2_id']
            name = font_names[font_kind][source_id]
            assert not name['truncated'] and name['nul_terminated']
            encoded = bytes.fromhex(name['encoded_hex'])
            target = (SC2_WEAPONS + target_id * SC2_STRIDE if kind == 'weapon' else
                      0x49E938 + target_id * 0x40 if kind == 'skill_cost' else SC2_ITEMS + target_id * SC2_STRIDE)
            write(target, encoded, name['source_offset'], kind, target_id, 'name_glyphs')
            record['sc3_name_encoded_hex'] = encoded.hex()

    # SC3 art42/43 have no counterparts in SC2's dispatcher. Install both as a
    # single audited replacement for the earlier HP-only candidate.
    resource_skills = json.loads(RESOURCE_SKILLS_MANIFEST.read_text(encoding='utf-8'))
    resource_skills_raw = RESOURCE_SKILLS_MANIFEST.read_bytes()
    resource_live_raw = RESOURCE_SKILLS_LIVE.read_bytes()
    resource_live = json.loads(resource_live_raw)
    assert hashlib.sha256(resource_skills_raw).hexdigest() == RESOURCE_SKILLS_MANIFEST_SHA
    assert resource_skills['base_sha256'] == SC2_SHA
    assert resource_skills['append_base'] == font['append_base'] + font['append_bytes']
    assert hashlib.sha256(bytes.fromhex(resource_skills['append_hex'])).hexdigest() == RESOURCE_SKILLS_BLOB_SHA == resource_skills['append_sha256']
    assert resource_skills['source_sc3_ids'] == [42, 43] and resource_skills['target_sc2_ids'] == [28, 29]
    assert resource_live['result'] == 'PASS' and resource_live['candidate_manifest_sha256'] == RESOURCE_SKILLS_MANIFEST_SHA
    assert resource_live['candidate_blob_sha256'] == RESOURCE_SKILLS_BLOB_SHA
    assert len(resource_live['dur_cases']) == 8 and len(resource_live['hp_regression_cases']) == 6
    assert all(case['result'] == 'PASS' for case in resource_live['dur_cases'] + resource_live['hp_regression_cases'])
    assert resource_live['native_art0_unchanged'] and resource_live['no_user_rom_sram_state_written']

    # SC3 art37/38 replace the two remaining blank slots and extend the same
    # native dispatcher. They are a second audited child of the resource blob;
    # overlapping parent writes are collapsed below into original->final writes.
    exclusive_skills_raw = EXCLUSIVE_SKILLS_MANIFEST.read_bytes()
    exclusive_isolated_raw = EXCLUSIVE_SKILLS_ISOLATED.read_bytes()
    exclusive_live_raw = EXCLUSIVE_SKILLS_LIVE.read_bytes()
    exclusive_skills = json.loads(exclusive_skills_raw)
    exclusive_isolated = json.loads(exclusive_isolated_raw)
    exclusive_live = json.loads(exclusive_live_raw)
    assert hashlib.sha256(exclusive_skills_raw).hexdigest() == EXCLUSIVE_SKILLS_MANIFEST_SHA
    assert hashlib.sha256(exclusive_isolated_raw).hexdigest() == EXCLUSIVE_SKILLS_ISOLATED_SHA
    assert hashlib.sha256(exclusive_live_raw).hexdigest() == EXCLUSIVE_SKILLS_LIVE_SHA
    assert exclusive_skills['base_sha256'] == SC2_SHA
    assert exclusive_skills['source_sc3_ids'] == [37, 38] and exclusive_skills['target_sc2_ids'] == [26, 27]
    assert exclusive_skills['append_base'] == resource_skills['append_base'] + resource_skills['append_bytes']
    assert hashlib.sha256(bytes.fromhex(exclusive_skills['append_hex'])).hexdigest() == EXCLUSIVE_SKILLS_BLOB_SHA == exclusive_skills['append_sha256']
    assert exclusive_skills['verification']['parent_resource_manifest_sha256'] == RESOURCE_SKILLS_MANIFEST_SHA
    assert exclusive_isolated['result'] == 'PASS'
    assert exclusive_isolated['candidate_manifest_sha256'] == EXCLUSIVE_SKILLS_MANIFEST_SHA
    assert exclusive_isolated['candidate_blob_sha256'] == EXCLUSIVE_SKILLS_BLOB_SHA
    assert exclusive_isolated['player_isolation'] and exclusive_isolated['expiry_clears_actor_state']
    assert exclusive_live['result'] == 'PASS'
    assert exclusive_live['candidate_manifest_sha256'] == EXCLUSIVE_SKILLS_MANIFEST_SHA
    assert exclusive_live['candidate_blob_sha256'] == EXCLUSIVE_SKILLS_BLOB_SHA
    assert [case['source_sc3_id'] for case in exclusive_live['cases']] == [37, 38]
    assert all(case['result'] == 'PASS' and case['native_r_select'] and case['native_b_activate'] and case['player_only']
               for case in exclusive_live['cases'])
    resource_skill_writes = []
    exclusive_offsets = {int(change['offset']) for change in exclusive_skills['writes']}
    for change in resource_skills['writes']:
        if int(change['offset']) in exclusive_offsets:
            continue
        resource_skill_writes.append({**change, 'kind': 'exclusive_skill_hook', 'field': change['name'], 'entry': -1})
    writes.extend(resource_skill_writes)
    exclusive_skill_writes = []
    for change in exclusive_skills['writes']:
        after = bytes.fromhex(change['after'])
        offset = int(change['offset'])
        exclusive_skill_writes.append({
            **change,
            'kind': 'exclusive_skill_hook',
            'field': change['name'],
            'entry': -1,
            'before': sc2[offset:offset + len(after)].hex(),
        })
    writes.extend(exclusive_skill_writes)

    # Independent patch-domain invariant: story scripts, map resources, item IDs,
    # category/handler bytes, all plot items, and action code must remain exact.
    patched = bytearray(sc2)
    append_hex = font['append_hex'] + resource_skills['append_hex'] + exclusive_skills['append_hex']
    append_bytes = font['append_bytes'] + resource_skills['append_bytes'] + exclusive_skills['append_bytes']
    patched.extend(bytes(font['append_base'] - len(sc2)))
    patched.extend(bytes.fromhex(append_hex))
    touched = set()
    for change in writes:
        offset, data = change['offset'], bytes.fromhex(change['after'])
        for at in range(offset, offset + len(data)):
            assert at not in touched, f'Overlapping patch at {at:X}'
            touched.add(at)
        assert sc2[offset:offset + len(data)].hex() == change['before']
        patched[offset:offset + len(data)] = data
    actual = {i for i, (a, b) in enumerate(zip(sc2, patched)) if a != b}
    assert actual.issubset(touched)
    assert sc2[SC2_ITEMS + 150 * SC2_STRIDE:SC2_WEAPONS] == patched[SC2_ITEMS + 150 * SC2_STRIDE:SC2_WEAPONS]
    assert len(patched) <= 0x02000000

    manifest = dict(
        schema_version=2, base_sha256=SC2_SHA, source_sha256=SC3_SHA,
        patched_sha256=hashlib.sha256(patched).hexdigest(),
        policy='Keep SC2 event, map, actor, battle, recipe-unlock and plot-item logic; transplant verified matching SC3 data fields.',
        implemented=dict(weapons=200, consumables=len(items), accessories=45, ores=len(ores), skill_cost_mappings=len(skills),
                         exclusive_skills=[
                             dict(sc3_id=37, sc2_id=26, name='防御强化', dur_cost=15,
                                  evidence='analysis/sc3_exclusive_skills_live.json',
                                  scope='real SC2 battle R/B input with isolated ordinary-weapon fixtures'),
                             dict(sc3_id=38, sc2_id=27, name='攻击强化', dur_cost=15,
                                  evidence='analysis/sc3_exclusive_skills_live.json',
                                  scope='real SC2 battle R/B input with isolated ordinary-weapon fixtures'),
                             dict(sc3_id=42, sc2_id=28, name='DUR分配', dur_cost=0,
                                  evidence='analysis/sc3_resource_skills_live.json', scope='real SC2 battle R/B input with isolated ordinary-weapon fixtures'),
                             dict(sc3_id=43, sc2_id=29, name='HP转换', dur_cost=20,
                                  evidence='analysis/sc3_resource_skills_live.json', scope='real SC2 battle R/B input with isolated ordinary-weapon fixtures')]),
        pending=['SC3 bow action code and 40 bow entries', 'SC3-exclusive enhancement material battle effects',
                 'SC3 art35/36/39/40/41 native action handlers',
                 'native natural acquisition paths for all SC3-exclusive arts',
                 'SC3 weapon art and icons; SC2 artwork remains in use'],
        writes=writes, weapons=weapons, consumables=items, accessories=accessories, ores=ores, skills=skills,
        exclusive_skills=(
            [dict(source_sc3_id=source_id, target_sc2_id=target_id,
                  manifest_sha256=RESOURCE_SKILLS_MANIFEST_SHA, blob_sha256=RESOURCE_SKILLS_BLOB_SHA,
                  live_evidence_sha256=hashlib.sha256(resource_live_raw).hexdigest(),
                  live_cases=len(resource_live['dur_cases']) + len(resource_live['hp_regression_cases']),
                  limitation=resource_skills['limits'])
             for source_id, target_id in zip(resource_skills['source_sc3_ids'], resource_skills['target_sc2_ids'])] +
            [dict(source_sc3_id=source_id, target_sc2_id=target_id,
                  manifest_sha256=EXCLUSIVE_SKILLS_MANIFEST_SHA, blob_sha256=EXCLUSIVE_SKILLS_BLOB_SHA,
                  isolated_evidence_sha256=hashlib.sha256(exclusive_isolated_raw).hexdigest(),
                  live_evidence_sha256=hashlib.sha256(exclusive_live_raw).hexdigest(),
                  live_cases=2, limitation=exclusive_skills['limits'])
             for source_id, target_id in zip(exclusive_skills['source_sc3_ids'], exclusive_skills['target_sc2_ids'])]
        ),
        changed_bytes=len(actual), protected_plot_items=True,
        append_base=font['append_base'], append_hex=append_hex, append_bytes=append_bytes,
        font_extension=dict(layout=font['layout'], validation=font['validation'],
                            original_text_usage_evidence=font['original_text_usage_evidence'],
                            new_glyph_count=len(font['new_glyphs']),
                            audit='analysis/sc2_font_extension.json', limits=font['limits']),
        exclusive_skill_append=dict(base=resource_skills['append_base'], bytes=resource_skills['append_bytes'], blob_sha256=RESOURCE_SKILLS_BLOB_SHA,
                                    manifest_sha256=RESOURCE_SKILLS_MANIFEST_SHA,
                                    live_cases=len(resource_live['dur_cases']) + len(resource_live['hp_regression_cases']),
                                    children=[dict(source_sc3_ids=exclusive_skills['source_sc3_ids'],
                                                   target_sc2_ids=exclusive_skills['target_sc2_ids'],
                                                   base=exclusive_skills['append_base'], bytes=exclusive_skills['append_bytes'],
                                                   blob_sha256=EXCLUSIVE_SKILLS_BLOB_SHA,
                                                   manifest_sha256=EXCLUSIVE_SKILLS_MANIFEST_SHA,
                                                   isolated_evidence_sha256=hashlib.sha256(exclusive_isolated_raw).hexdigest(),
                                                   live_evidence_sha256=hashlib.sha256(exclusive_live_raw).hexdigest())]),
    )
    out = ROOT / 'godot/data/sc3_patch.json'
    out.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n')
    print(f'SC3_PATCH_PASS weapons=200 consumables={len(items)} accessories=45 ores={len(ores)} skill_costs={len(skills)} writes={len(writes)} changed_bytes={len(actual)}')
    print(f'Patched SHA256: {manifest["patched_sha256"]}')


if __name__ == '__main__':
    main()
