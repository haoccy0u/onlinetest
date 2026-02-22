extends RefCounted
class_name JoustCommands

const ACTION_RECRUIT := "recruit"
const ACTION_MOVE := "move"
const ACTION_ATTACK := "attack"
const ACTION_END_TURN := "end_turn"


static func make_recruit(unit_type: int, pos: Vector2i) -> Dictionary:
	return {
		"type": ACTION_RECRUIT,
		"unit_type": unit_type,
		"pos": _vec_to_payload(pos),
	}


static func make_move(unit_id: int, target_pos: Vector2i) -> Dictionary:
	return {
		"type": ACTION_MOVE,
		"unit_id": unit_id,
		"target_pos": _vec_to_payload(target_pos),
	}


static func make_attack(unit_id: int, target_pos: Vector2i) -> Dictionary:
	return {
		"type": ACTION_ATTACK,
		"unit_id": unit_id,
		"target_pos": _vec_to_payload(target_pos),
	}


static func make_end_turn() -> Dictionary:
	return {
		"type": ACTION_END_TURN,
	}


static func get_type(command: Dictionary) -> String:
	return String(command.get("type", ""))


static func get_pos(command: Dictionary, key: String) -> Vector2i:
	var payload: Dictionary = command.get(key, {})
	return Vector2i(int(payload.get("x", -1)), int(payload.get("y", -1)))


static func normalize(command: Dictionary) -> Dictionary:
	var action_type: String = get_type(command)
	if action_type == ACTION_RECRUIT:
		return make_recruit(int(command.get("unit_type", -1)), get_pos(command, "pos"))
	if action_type == ACTION_MOVE:
		return make_move(int(command.get("unit_id", -1)), get_pos(command, "target_pos"))
	if action_type == ACTION_ATTACK:
		return make_attack(int(command.get("unit_id", -1)), get_pos(command, "target_pos"))
	if action_type == ACTION_END_TURN:
		return make_end_turn()
	return {}


static func _vec_to_payload(pos: Vector2i) -> Dictionary:
	return {
		"x": pos.x,
		"y": pos.y,
	}

