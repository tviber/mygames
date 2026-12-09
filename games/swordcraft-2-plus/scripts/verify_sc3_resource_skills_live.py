#!/usr/bin/env python3
"""Verify uninstalled art42/43 candidate with real SC2 battle/input and RAM fixtures.

Needs a matched first-battle ROM/state reached through normal play. Only ordinary
weapon fixtures and marked negative-test conditions are written in the isolated
core. Original state, ROM and SRAM files are read only. No PC injection is used.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import struct
import tempfile
from pathlib import Path

from probe_sc2_battle_state import BattleProbe, ROOT
from verify_sc3_hp_conversion_live import ACTOR, INPUT_STEPS, apply_candidate, fixture_write, replay, save_image


def compact(probe):
    result = probe.sample()
    return {'frame':probe.frame, 'lifecycle':result.get('lifecycle'), 'stage':result['battle_stage_u16'],
            'actor':result['actor'], 'break_mode':probe.read(0x030018be,1)[0]}


def run_dur(rom, state, core, spec, screenshots=None):
    with tempfile.TemporaryDirectory(prefix='sc3-resource-live-') as directory:
        probe=BattleProbe(core,Path(directory))
        try:
            probe.read_results(rom,4,1); probe.restore(state)
            original=probe.sample()
            assert original['context']=='0x03000000' and original['lifecycle']==2
            assert original['battle_stage_u16']==5 and original['actor']['flags']=='0x00000000'
            assert original['actor']['command_slot']==0
            assert any(t['type']==3 and t['opcode']=='0x0101' for t in original['active_script_tasks'])
            edits=[]
            for slot,(wid,dur,maximum) in enumerate(zip(spec['ids'],spec['dur'],spec['maximum'])):
                edits.extend([(ACTOR+0xb4+24*slot,wid,'<H'),(ACTOR+0xb8+24*slot,dur,'<I'),
                              (ACTOR+0xbc+24*slot,maximum,'<I'),(ACTOR+0xc8+24*slot,28 if slot==spec.get('selected',0) else 255,'<B')])
            edits.extend([(ACTOR+0x106,28,'<H'),(ACTOR+0x117,spec.get('selected',0),'<B')])
            for a,v,f in edits:fixture_write(probe,a,v,f)
            rows=[compact(probe)]; checkpoints={}; abort_edits=[]
            for buttons,frames in [(0,1),(1<<11,1),(0,2),(1,2),(0,114)]:
                probe.buttons=buttons
                for _ in range(frames):
                    if probe.frame==7 and spec.get('abort_before_effect'):
                        # A protected break context is changed only in this negative
                        # fixture, immediately before the checked native update.
                        fixture_write(probe,0x030018be,2,'<B')
                        abort_edits.append({'frame':7,'address':'0x030018be','value':2})
                    probe.core.retro_run();probe.frame+=1
                    rows.append(compact(probe))
                    if probe.frame in (7,8):checkpoints[probe.frame]=probe.serialize()
                    if screenshots and probe.frame in (4,7,8,75,91):
                        save_image(probe,screenshots/f"{spec['name']}-frame{probe.frame:03d}.png")
            actors=[r['actor'] for r in rows]
            assert actors[4]['command_slot']==1, 'Native R did not select28'
            if spec.get('reject'):
                assert all([w['dur'] for w in a['weapons']]==spec['dur'] for a in actors[:10])
                assert all(not int(a['flags'],16)&0x8000 for a in actors[:10])
            elif spec.get('abort_before_effect'):
                assert [w['dur'] for w in actors[8]['weapons']]==spec['dur']
                assert not int(actors[8]['flags'],16)&0x8000
            else:
                # Deliberately keep both resource changes in one phase2 update.
                assert [w['dur'] for w in actors[7]['weapons']]==spec['dur']
                assert [w['dur'] for w in actors[8]['weapons']]==spec['expected']
                assert int(actors[8]['flags'],16)&0x20000000 and rows[8]['break_mode']==5
                assert any(a['selected_weapon']!=spec.get('selected',0) for a in actors[9:])
                assert any(a['flags']=='0x00000000' and a['command_slot']==0 for a in actors[9:])
                assert all([w['dur'] for w in a['weapons']]==spec['expected'] for a in actors[8:])
            restore_checks=[]
            if not spec.get('reject') and not spec.get('abort_before_effect'):
                for frame,data in checkpoints.items():
                    probe.restore(data);probe.buttons=0
                    # After/before-effect reload must equal the recorded uninterrupted
                    # original runtime, proving there is no host-side unsaved timer.
                    restored=[]
                    for offset in range(1,33):
                        probe.core.retro_run()
                        actual=compact(probe)
                        expected=rows[frame+offset]
                        assert actual['actor']==expected['actor']
                        assert actual['break_mode']==expected['break_mode']
                        restored.append(actual['actor'])
                    restore_checks.append({'checkpoint_frame':frame,'frames_compared':32,'result':'PASS',
                                           'state_sha256':hashlib.sha256(data).hexdigest()})
            transitions=[];last=None
            for row in rows:
                key=(row['actor']['phase'],row['actor']['flags'],row['actor']['selected_weapon'],row['actor']['command_slot'],
                     tuple(w['dur'] for w in row['actor']['weapons']),row['break_mode'])
                if key!=last:transitions.append(row);last=key
            return {'case':spec['name'],'result':'PASS','fixture_spec':spec,
                    'fixture_edits':[{'address':hex(a),'value':v,'format':f} for a,v,f in edits],
                    'negative_condition_edits':abort_edits,'transitions':transitions,'save_restore':restore_checks}
        finally:probe.close()


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--rom',type=Path,required=True)
    p.add_argument('--state',type=Path,required=True)
    p.add_argument('--candidate',type=Path,default=ROOT/'analysis/sc3_resource_skills_hook.json')
    p.add_argument('--out',type=Path,default=ROOT/'analysis/sc3_resource_skills_live.json')
    p.add_argument('--screenshots',type=Path,default=ROOT/'analysis/sc3_resource_skills_live')
    args=p.parse_args();args.screenshots.mkdir(parents=True,exist_ok=True)
    candidate_bytes=args.candidate.read_bytes();manifest=json.loads(candidate_bytes)
    original_rom=args.rom.read_bytes();state=args.state.read_bytes()
    rom=apply_candidate(original_rom,manifest);core=ROOT/'godot/native/bin/mgba_libretro.dylib'
    specs=[
      {'name':'three_weapons','ids':[0,1,2],'dur':[10101,3000,4000],'maximum':[20000]*3,'expected':[0,8100,9100]},
      {'name':'two_weapons_clamp','ids':[0,1,255],'dur':[10101,19000,0],'maximum':[20000,20000,0],'expected':[0,20000,0]},
      {'name':'two_weapons_rounding','ids':[0,1,255],'dur':[150,9000,0],'maximum':[10000,10000,0],'expected':[0,9200,0]},
      {'name':'selected_slot1','selected':1,'ids':[0,1,2],'dur':[3000,10101,4000],'maximum':[20000]*3,'expected':[8100,0,9100]},
      {'name':'one_weapon_rejected','ids':[0,255,255],'dur':[10000,0,0],'maximum':[20000,0,0],'reject':True},
      {'name':'zero_dur_rejected','ids':[0,1,2],'dur':[0,3000,4000],'maximum':[20000]*3,'reject':True},
      {'name':'event_weapon_rejected','ids':[205,1,2],'dur':[10000,3000,4000],'maximum':[20000]*3,'reject':True},
      {'name':'protected_update_aborts','ids':[0,1,2],'dur':[10101,3000,4000],'maximum':[20000]*3,'abort_before_effect':True},
    ]
    cases=[run_dur(rom,state,core,s,args.screenshots if s['name']=='three_weapons' else None) for s in specs]
    # Same HP cases and original-art neutral regression on the combined blob.
    hp_cases=[]
    for name,hp,dur,weapon in [('hp40_once',20,10000,0),('clamp',99,10000,0),('full_hp',108,10000,0),
                              ('exact_cost_rejected',20,2000,0),('insufficient_dur',20,1999,0),('event_hammer_rejected',20,10000,205)]:
        case=replay(rom,state,core,name,hp,dur,weapon)
        rows=[s['actor'] for s in case['samples']]
        assert rows[4]['command_slot']==1
        if name in ('hp40_once','clamp'):
            assert rows[7]['hp']==min(108,hp+108*40//100)
            assert all(a['weapons'][0]['dur']==dur-2000 for a in rows[5:])
            assert rows[9]['flags']=='0x00000000'
        else:
            assert all(a['weapons'][0]['dur']==dur for a in rows)
            assert all(not int(a['flags'],16)&0x8000 for a in rows)
        hp_cases.append({'case':name,'result':'PASS'})
    baseline=replay(original_rom,state,core,'original_art0',art=0)
    neutral=replay(rom,state,core,'candidate_art0',art=0)
    assert [r['actor'] for r in baseline['samples']]==[r['actor'] for r in neutral['samples']]
    result={'result':'PASS','candidate_manifest_sha256':hashlib.sha256(candidate_bytes).hexdigest(),
            'candidate_blob_sha256':manifest['append_sha256'],'append_base':manifest['append_base'],'append_bytes':manifest['append_bytes'],
            'original_rom_sha256':hashlib.sha256(original_rom).hexdigest(),'candidate_rom_sha256':hashlib.sha256(rom).hexdigest(),
            'state_sha256':hashlib.sha256(state).hexdigest(),'core_sha256':hashlib.sha256(core.read_bytes()).hexdigest(),
            'method':'Normal R/B input in real first-battle runtime, isolated documented ordinary weapon fixtures; no CPU injection',
            'fixture_limit':'Original playtest first battle carries event hammer205. Ordinary weapons/arts/DUR for this test were placed in isolated battle actor RAM, not naturally acquired.',
            'input_steps_libretro':[(0,1),(1<<11,1),(0,2),(1,2),(0,114)],
            'dur_cases':cases,'hp_regression_cases':hp_cases,'native_art0_unchanged':True,
            'no_user_rom_sram_state_written':True,'production_patch_modified':False,
            'runtime_adaptation':'SC3 phase1 transfer is delayed one active update into phase2, making transfer and original break atomic; protects against native 1DUR safeguards and save-state replay duplication.'}
    args.out.write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
    print(f'SC3_RESOURCE_LIVE_PASS dur_cases={len(cases)} hp_cases={len(hp_cases)} native_R_B=true break_switch=true save_reload_once=true original_art0_unchanged=true')
if __name__=='__main__':main()
