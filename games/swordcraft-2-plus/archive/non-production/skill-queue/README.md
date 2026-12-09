# Archived skill-queue prototype

The scene and panel in this directory save an ordered list of SC3 skills, but
SC2's native battle dispatcher never reads that list. Keeping the panel in the
production project made an unimplemented feature look playable.

Production now exposes only weapon-bound skills that have a verified native
action mapping. The save-state parser remains at
`godot/scripts/faithful/sc3_skill_queue.gd` so existing companion data can be
validated and loaded without silently discarding it.

Re-enable this UI only after the battle path consumes the queue, enforces
acquisition and weapon eligibility, clears temporary state at battle end and
save load, and passes live in-battle regression.
