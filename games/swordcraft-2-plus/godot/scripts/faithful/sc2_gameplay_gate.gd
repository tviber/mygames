class_name Sc2GameplayGate
extends RefCounted

## Positive allowlist for the free-field script wait observed in independent
## manual and input-replay states. The host additionally validates ROM SHA,
## inventory root/CRC and pauses the core before committing a transaction.
## It deliberately permits only free field; title, dialogue, battle and the
## native equipment menu are not inferred from a nonzero/absent battle pointer.
const GROUPS_ADDRESS := 0x03006480
const GROUP_SIZE := 0x10c
const GROUPS_SIZE := GROUP_SIZE * 2
const FIRST_TASK := 0x2c
const TASK_SIZE := 0x1c


static func inspect(core: RefCounted, host_paused: bool) -> Dictionary:
	if core == null or not host_paused:
		return {"ok": false, "reason": "请返回游戏后重试。", "guards": []}
	var groups: PackedByteArray = core.read_memory(GROUPS_ADDRESS, GROUPS_SIZE)
	return inspect_groups(groups)


static func inspect_groups(groups: PackedByteArray) -> Dictionary:
	if groups.size() != GROUPS_SIZE:
		return {"ok": false, "reason": "暂时无法确认游戏状态。", "guards": []}
	# 080247FC uses group[0] as its active-task bitmask. Group0 task0 in the
	# observed free-field state is type8/opcode0001; the dispatcher takes the
	# wait branch080248E2. All other active-task combinations remain blocked.
	if groups[0] != 1 or groups[GROUP_SIZE] != 0:
		return {"ok": false, "reason": "进入自由移动后再试。", "guards": []}
	if groups[FIRST_TASK] != 8 or groups.decode_u16(FIRST_TASK + 2) != 1:
		return {"ok": false, "reason": "进入自由移动后再试。", "guards": []}
	return {
		"ok": true,
		"reason": "可以锻造。",
		"kind": "verified_free_field_wait",
		# Same-byte compare guards join the native inventory writes in one CAS
		# transaction. They ensure the gate was not invalidated before commit.
		"guards": [{"address": GROUPS_ADDRESS, "before": groups.duplicate(), "after": groups.duplicate()}],
	}
