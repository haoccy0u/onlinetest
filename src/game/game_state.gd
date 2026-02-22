extends RefCounted
class_name JoustGameState
const Commands = preload("res://src/game/commands.gd")

const ORTHO_DIRS: Array[Vector2i] = [
	Vector2i.LEFT,
	Vector2i.RIGHT,
	Vector2i.UP,
	Vector2i.DOWN,
]

var mode: int = JoustRules.Mode.STANDARD
var board_size: Vector2i = JoustRules.BOARD_SIZE_STANDARD
var board: Array = []

var current_player: int = JoustRules.PLAYER_1
var turn_number: int = 1
var winner: int = 0

var resources: Dictionary = {}
var units: Dictionary = {}
var _next_unit_id: int = 1

var logs: Array[String] = []
var _undo_stack: Array[Dictionary] = []
var command_history: Array[Dictionary] = []
var _next_command_seq: int = 1


func _init() -> void:
	reset_standard_game()


func reset_standard_game() -> void:
	mode = JoustRules.Mode.STANDARD
	board_size = JoustRules.BOARD_SIZE_STANDARD
	current_player = JoustRules.PLAYER_1
	turn_number = 1
	winner = 0
	resources = {
		JoustRules.PLAYER_1: JoustRules.STARTING_RESOURCE_STANDARD,
		JoustRules.PLAYER_2: JoustRules.STARTING_RESOURCE_STANDARD,
	}
	units.clear()
	_next_unit_id = 1
	logs.clear()
	_undo_stack.clear()
	command_history.clear()
	_next_command_seq = 1
	_create_empty_board()
	_spawn_standard_starting_units()
	_push_log("Standard game started.")


func _create_empty_board() -> void:
	board.clear()
	for y in board_size.y:
		var row: Array = []
		for x in board_size.x:
			row.append({
				"destroyed": false,
				"block_hp": 0,
				"unit_id": null,
			})
		board.append(row)


func _spawn_standard_starting_units() -> void:
	# Requested opening:
	# P1 commander (1,1), soldiers (2,1) and (1,2).
	# P2 is point-symmetric around center (4,4): (x, y) -> (8 - x, 8 - y).
	_add_unit(JoustRules.UnitType.COMMANDER, JoustRules.PLAYER_1, Vector2i(1, 1), false, true)
	_add_unit(JoustRules.UnitType.SOLDIER, JoustRules.PLAYER_1, Vector2i(2, 1), false, true)
	_add_unit(JoustRules.UnitType.SOLDIER, JoustRules.PLAYER_1, Vector2i(1, 2), false, true)

	_add_unit(JoustRules.UnitType.COMMANDER, JoustRules.PLAYER_2, Vector2i(7, 7), false, true)
	_add_unit(JoustRules.UnitType.SOLDIER, JoustRules.PLAYER_2, Vector2i(6, 7), false, true)
	_add_unit(JoustRules.UnitType.SOLDIER, JoustRules.PLAYER_2, Vector2i(7, 6), false, true)


func get_player_name(player_id: int) -> String:
	return "P%d" % player_id


func get_current_resource() -> int:
	return int(resources.get(current_player, 0))


func in_bounds(pos: Vector2i) -> bool:
	return pos.x >= 0 and pos.y >= 0 and pos.x < board_size.x and pos.y < board_size.y


func get_tile(pos: Vector2i) -> Dictionary:
	return board[pos.y][pos.x]


func get_unit(unit_id: int) -> Dictionary:
	return units.get(unit_id, {})


func get_unit_at(pos: Vector2i) -> Dictionary:
	if not in_bounds(pos):
		return {}
	var tile := get_tile(pos)
	var unit_id = tile.get("unit_id")
	if unit_id == null:
		return {}
	return units.get(unit_id, {})


func get_recruitable_units_for_mode() -> Array[int]:
	if mode == JoustRules.Mode.STANDARD:
		return [
			JoustRules.UnitType.SOLDIER,
			JoustRules.UnitType.SHIELDMAN,
			JoustRules.UnitType.KNIGHT,
			JoustRules.UnitType.ARCHER,
		]
	return []


func execute_local_command(command: Dictionary) -> Dictionary:
	return execute_command(command, {
		"record_undo": true,
		"record_history": true,
		"source": "local",
	})


func apply_remote_command(command: Dictionary) -> Dictionary:
	return execute_command(command, {
		"record_undo": false,
		"record_history": true,
		"source": "remote",
	})


func execute_command(command: Dictionary, options: Dictionary = {}) -> Dictionary:
	var normalized: Dictionary = Commands.normalize(command)
	if normalized.is_empty():
		return _fail("Invalid command.")

	var record_undo: bool = bool(options.get("record_undo", false))
	var record_history: bool = bool(options.get("record_history", true))
	var source: String = String(options.get("source", "unknown"))
	var action_type: String = Commands.get_type(normalized)

	if action_type == Commands.ACTION_RECRUIT:
		return try_recruit(
			int(normalized["unit_type"]),
			Commands.get_pos(normalized, "pos"),
			record_undo,
			record_history,
			source
		)
	if action_type == Commands.ACTION_MOVE:
		return try_move_unit(
			int(normalized["unit_id"]),
			Commands.get_pos(normalized, "target_pos"),
			record_undo,
			record_history,
			source
		)
	if action_type == Commands.ACTION_ATTACK:
		return try_attack_with_unit(
			int(normalized["unit_id"]),
			Commands.get_pos(normalized, "target_pos"),
			record_undo,
			record_history,
			source
		)
	if action_type == Commands.ACTION_END_TURN:
		return end_turn(record_history, source)

	return _fail("Unknown command.")


func _add_unit(unit_type: int, owner: int, pos: Vector2i, is_sleeping: bool, is_active: bool) -> int:
	var stats := JoustRules.get_unit_stats(unit_type)
	var unit_id := _next_unit_id
	_next_unit_id += 1
	var unit := {
		"id": unit_id,
		"type": unit_type,
		"owner": owner,
		"hp": int(stats.get("hp", 1)),
		"atk": int(stats.get("atk", 1)),
		"def": int(stats.get("def", 0)),
		"mov": int(stats.get("mov", 1)),
		"cost": int(stats.get("cost", 0)),
		"is_active": is_active,
		"is_sleeping": is_sleeping,
		"position": pos,
	}
	units[unit_id] = unit
	get_tile(pos)["unit_id"] = unit_id
	return unit_id


func _remove_unit(unit_id: int, create_block: bool) -> void:
	var unit: Dictionary = units.get(unit_id, {})
	if unit.is_empty():
		return
	var pos: Vector2i = unit["position"]
	var tile := get_tile(pos)
	tile["unit_id"] = null
	if create_block:
		tile["block_hp"] = 1
	units.erase(unit_id)


func _other_player(player_id: int) -> int:
	if player_id == JoustRules.PLAYER_1:
		return JoustRules.PLAYER_2
	return JoustRules.PLAYER_1


func _pos_key(pos: Vector2i) -> String:
	return "%d,%d" % [pos.x, pos.y]


func _set_contains(set_dict: Dictionary, pos: Vector2i) -> bool:
	return set_dict.has(_pos_key(pos))


func _set_add(set_dict: Dictionary, pos: Vector2i) -> void:
	set_dict[_pos_key(pos)] = pos


func _is_unit_selectable(unit: Dictionary) -> bool:
	return not unit.is_empty() and unit["owner"] == current_player and unit["is_active"] and not unit["is_sleeping"]


func try_recruit(
	unit_type: int,
	pos: Vector2i,
	record_undo: bool = true,
	record_history: bool = true,
	history_source: String = "legacy_local"
) -> Dictionary:
	if winner != 0:
		return _fail("Game is over.")
	if not in_bounds(pos):
		return _fail("Invalid tile.")

	var recruitable := get_recruitable_units_for_mode()
	if unit_type not in recruitable:
		return _fail("Unit is not recruitable in this mode.")

	var cost: int = int(JoustRules.get_unit_stats(unit_type).get("cost", 0))
	var player_resource: int = int(resources.get(current_player, 0))
	if player_resource < cost:
		return _fail("Not enough resource.")

	var tile := get_tile(pos)
	if tile["destroyed"]:
		return _fail("Cannot summon on destroyed tile.")
	if int(tile["block_hp"]) > 0:
		return _fail("Cannot summon on a block tile.")

	var sleeping := unit_type != JoustRules.UnitType.SOLDIER
	var active := not sleeping

	if record_undo:
		_push_undo_snapshot()

	if tile["unit_id"] == null:
		_add_unit(unit_type, current_player, pos, sleeping, active)
	else:
		var existing: Dictionary = units.get(tile["unit_id"], {})
		if existing.is_empty():
			return _fail("Unit state mismatch.")
		if existing["owner"] != current_player:
			return _fail("Replacement summon requires allied unit.")
		if existing["type"] == JoustRules.UnitType.COMMANDER:
			return _fail("Commander cannot be replaced.")
		_remove_unit(existing["id"], false)
		_add_unit(unit_type, current_player, pos, false, true)

	resources[current_player] = player_resource - cost
	_push_log("%s summoned %s at (%d,%d)." % [
		get_player_name(current_player),
		JoustRules.get_unit_name(unit_type),
		pos.x,
		pos.y,
	])
	if record_history:
		_append_command_history(Commands.make_recruit(unit_type, pos), history_source)
	return _ok("Summon complete.")


func get_move_targets_for_unit(unit_id: int) -> Dictionary:
	var unit: Dictionary = units.get(unit_id, {})
	if unit.is_empty():
		return {}
	if unit["type"] == JoustRules.UnitType.ARCHER:
		return _get_archer_move_targets(unit)
	return _get_standard_move_targets(unit)


func get_attack_targets_for_unit(unit_id: int) -> Dictionary:
	var unit: Dictionary = units.get(unit_id, {})
	if unit.is_empty():
		return {}
	if unit["type"] == JoustRules.UnitType.ARCHER:
		return _get_archer_attack_targets(unit)
	return _get_standard_attack_targets(unit)


func _get_standard_move_targets(unit: Dictionary) -> Dictionary:
	var result := {}
	var start: Vector2i = unit["position"]
	var owner: int = unit["owner"]
	var max_steps: int = unit["mov"]
	var queue: Array[Vector2i] = [start]
	var dist := {_pos_key(start): 0}
	var head := 0

	while head < queue.size():
		var current: Vector2i = queue[head]
		head += 1
		var current_dist: int = dist[_pos_key(current)]
		if current_dist >= max_steps:
			continue

		for dir: Vector2i in ORTHO_DIRS:
			var next: Vector2i = current + dir
			if not in_bounds(next):
				continue
			var next_key := _pos_key(next)
			if dist.has(next_key):
				continue
			var tile := get_tile(next)
			if tile["destroyed"] or int(tile["block_hp"]) > 0:
				continue

			var unit_id = tile["unit_id"]
			if unit_id == null:
				dist[next_key] = current_dist + 1
				queue.append(next)
				_set_add(result, next)
				continue

			var other: Dictionary = units.get(unit_id, {})
			if other.is_empty():
				continue
			if other["owner"] == owner:
				dist[next_key] = current_dist + 1
				queue.append(next)

	return result


func _get_standard_attack_targets(unit: Dictionary) -> Dictionary:
	var result := {}
	var start: Vector2i = unit["position"]
	var owner: int = unit["owner"]
	var max_steps: int = unit["mov"]
	var queue: Array[Vector2i] = [start]
	var dist := {_pos_key(start): 0}
	var head := 0

	while head < queue.size():
		var current: Vector2i = queue[head]
		head += 1
		var current_dist: int = dist[_pos_key(current)]
		if current_dist >= max_steps:
			continue

		for dir: Vector2i in ORTHO_DIRS:
			var next: Vector2i = current + dir
			if not in_bounds(next):
				continue
			var next_key := _pos_key(next)
			var tile := get_tile(next)
			if tile["destroyed"]:
				continue
			if int(tile["block_hp"]) > 0:
				_set_add(result, next)
				continue

			var unit_id = tile["unit_id"]
			if unit_id == null:
				if dist.has(next_key):
					continue
				dist[next_key] = current_dist + 1
				queue.append(next)
				continue

			var other: Dictionary = units.get(unit_id, {})
			if other.is_empty():
				continue
			if other["owner"] == owner:
				_set_add(result, next)
				if dist.has(next_key):
					continue
				dist[next_key] = current_dist + 1
				queue.append(next)
			else:
				_set_add(result, next)

	return result


func _get_archer_move_targets(unit: Dictionary) -> Dictionary:
	var result := {}
	var start: Vector2i = unit["position"]
	var owner: int = unit["owner"]

	for dir: Vector2i in ORTHO_DIRS:
		var cursor: Vector2i = start + dir
		while in_bounds(cursor):
			var tile := get_tile(cursor)
			if tile["destroyed"] or int(tile["block_hp"]) > 0:
				break

			var unit_id = tile["unit_id"]
			if unit_id == null:
				_set_add(result, cursor)
				cursor += dir
				continue

			var other: Dictionary = units.get(unit_id, {})
			if other.is_empty():
				break
			if other["owner"] == owner:
				cursor += dir
				continue
			break

	return result


func _get_archer_attack_targets(unit: Dictionary) -> Dictionary:
	var result := {}
	var start: Vector2i = unit["position"]
	var owner: int = unit["owner"]

	for dir: Vector2i in ORTHO_DIRS:
		var cursor: Vector2i = start + dir
		while in_bounds(cursor):
			var tile := get_tile(cursor)
			if tile["destroyed"]:
				break
			if int(tile["block_hp"]) > 0:
				_set_add(result, cursor)
				break

			var unit_id = tile["unit_id"]
			if unit_id == null:
				cursor += dir
				continue

			var other: Dictionary = units.get(unit_id, {})
			if other.is_empty():
				break
			if other["owner"] == owner:
				_set_add(result, cursor)
				cursor += dir
				continue
			_set_add(result, cursor)
			break

	return result


func try_move_unit(
	unit_id: int,
	target_pos: Vector2i,
	record_undo: bool = true,
	record_history: bool = true,
	history_source: String = "legacy_local"
) -> Dictionary:
	if winner != 0:
		return _fail("Game is over.")
	if not in_bounds(target_pos):
		return _fail("Invalid tile.")

	var unit: Dictionary = units.get(unit_id, {})
	if not _is_unit_selectable(unit):
		return _fail("Unit cannot act.")
	if target_pos == unit["position"]:
		return _fail("Choose another tile.")

	var move_targets := get_move_targets_for_unit(unit_id)
	if not _set_contains(move_targets, target_pos):
		return _fail("Move target is not reachable.")

	if record_undo:
		_push_undo_snapshot()

	var old_pos: Vector2i = unit["position"]
	get_tile(old_pos)["unit_id"] = null
	get_tile(target_pos)["unit_id"] = unit_id
	unit["position"] = target_pos
	unit["is_active"] = false
	unit["is_sleeping"] = false

	_push_log("%s moved %s to (%d,%d)." % [
		get_player_name(current_player),
		JoustRules.get_unit_name(unit["type"]),
		target_pos.x,
		target_pos.y,
	])
	if record_history:
		_append_command_history(Commands.make_move(unit_id, target_pos), history_source)
	return _ok("Move complete.")


func try_attack_with_unit(
	unit_id: int,
	target_pos: Vector2i,
	record_undo: bool = true,
	record_history: bool = true,
	history_source: String = "legacy_local"
) -> Dictionary:
	if winner != 0:
		return _fail("Game is over.")
	if not in_bounds(target_pos):
		return _fail("Invalid target.")

	var attacker: Dictionary = units.get(unit_id, {})
	if not _is_unit_selectable(attacker):
		return _fail("Unit cannot act.")

	var attack_targets := get_attack_targets_for_unit(unit_id)
	if not _set_contains(attack_targets, target_pos):
		return _fail("Target out of range.")

	if record_undo:
		_push_undo_snapshot()

	var tile := get_tile(target_pos)
	var attacker_name := JoustRules.get_unit_name(attacker["type"])

	if int(tile["block_hp"]) > 0:
		var block_damage: int = attacker["atk"]
		if block_damage > 0:
			tile["block_hp"] = max(0, int(tile["block_hp"]) - block_damage)
		attacker["is_active"] = false
		_push_log("%s %s hit block at (%d,%d) for %d." % [
			get_player_name(current_player),
			attacker_name,
			target_pos.x,
			target_pos.y,
			block_damage,
		])
		if int(tile["block_hp"]) == 0:
			_push_log("Block at (%d,%d) was destroyed." % [target_pos.x, target_pos.y])
		if record_history:
			_append_command_history(Commands.make_attack(unit_id, target_pos), history_source)
		return _ok("Attack complete.")

	var defender_id = tile["unit_id"]
	if defender_id == null:
		return _fail("No valid target.")
	var defender: Dictionary = units.get(defender_id, {})
	if defender.is_empty():
		return _fail("No valid target.")

	var raw_damage: int = attacker["atk"]
	var damage: int = raw_damage
	if attacker["type"] != JoustRules.UnitType.ARCHER:
		damage = max(0, raw_damage - int(defender["def"]))

	defender["hp"] = max(0, int(defender["hp"]) - damage)
	attacker["is_active"] = false
	_push_log("%s %s attacked %s at (%d,%d) for %d." % [
		get_player_name(current_player),
		attacker_name,
		JoustRules.get_unit_name(defender["type"]),
		target_pos.x,
		target_pos.y,
		damage,
	])

	if int(defender["hp"]) <= 0:
		var defender_owner: int = int(defender["owner"])
		var defender_was_commander := int(defender["type"]) == JoustRules.UnitType.COMMANDER
		_remove_unit(defender_id, true)
		_push_log("%s was defeated at (%d,%d)." % [JoustRules.get_unit_name(defender["type"]), target_pos.x, target_pos.y])

		if defender_was_commander:
			winner = _other_player(defender_owner)
			_push_log("%s wins by Commander defeat." % get_player_name(winner))
		else:
			var is_enemy_kill: bool = defender_owner != int(attacker["owner"])
			if mode == JoustRules.Mode.STANDARD and is_enemy_kill and int(attacker["type"]) != JoustRules.UnitType.COMMANDER:
				attacker["hp"] = int(attacker["hp"]) + 1
				attacker["atk"] = int(attacker["atk"]) + 1
				_push_log("%s leveled up (+1 HP, +1 ATK)." % attacker_name)
	elif damage == 0:
		_push_log("No damage dealt.")

	if record_history:
		_append_command_history(Commands.make_attack(unit_id, target_pos), history_source)
	return _ok("Attack complete.")


func end_turn(record_history: bool = true, history_source: String = "legacy_local") -> Dictionary:
	if winner != 0:
		return _fail("Game is over.")

	current_player = _other_player(current_player)
	if current_player == JoustRules.PLAYER_1:
		turn_number += 1

	resources[current_player] = int(resources.get(current_player, 0)) + 1

	for unit in units.values():
		if unit["owner"] == current_player:
			unit["is_active"] = true
			unit["is_sleeping"] = false

	_push_log("%s turn started. +1 resource." % get_player_name(current_player))
	if record_history:
		_append_command_history(Commands.make_end_turn(), history_source)
	return _ok("Turn ended.")


func can_undo() -> bool:
	return not _undo_stack.is_empty()


func undo_last_action() -> Dictionary:
	if _undo_stack.is_empty():
		return _fail("No action to undo.")
	var snapshot: Dictionary = _undo_stack.pop_back()
	_restore_snapshot(snapshot)
	return _ok("Last action has been undone.")


func _push_undo_snapshot() -> void:
	_undo_stack.append(_capture_snapshot())
	if _undo_stack.size() > 100:
		_undo_stack = _undo_stack.slice(_undo_stack.size() - 100, _undo_stack.size())


func get_commands_since(seq_exclusive: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry: Dictionary in command_history:
		var seq: int = int(entry.get("seq", 0))
		if seq > seq_exclusive:
			result.append(entry.duplicate(true))
	return result


func export_sync_snapshot() -> Dictionary:
	var snapshot: Dictionary = _capture_snapshot()
	snapshot["latest_seq"] = _next_command_seq - 1
	return snapshot


func import_sync_snapshot(snapshot: Dictionary) -> void:
	_restore_snapshot(snapshot)


func _append_command_history(command: Dictionary, source: String) -> void:
	var entry: Dictionary = Commands.normalize(command)
	if entry.is_empty():
		return
	entry["seq"] = _next_command_seq
	entry["source"] = source
	_next_command_seq += 1
	command_history.append(entry)
	if command_history.size() > 500:
		command_history = command_history.slice(command_history.size() - 500, command_history.size())


func _capture_snapshot() -> Dictionary:
	return {
		"mode": mode,
		"board_size": board_size,
		"board": board.duplicate(true),
		"current_player": current_player,
		"turn_number": turn_number,
		"winner": winner,
		"resources": resources.duplicate(true),
		"units": units.duplicate(true),
		"next_unit_id": _next_unit_id,
		"logs": logs.duplicate(),
		"command_history": command_history.duplicate(true),
		"next_command_seq": _next_command_seq,
	}


func _restore_snapshot(snapshot: Dictionary) -> void:
	mode = int(snapshot.get("mode", JoustRules.Mode.STANDARD))
	board_size = snapshot.get("board_size", JoustRules.BOARD_SIZE_STANDARD)
	board = snapshot.get("board", []).duplicate(true)
	current_player = int(snapshot.get("current_player", JoustRules.PLAYER_1))
	turn_number = int(snapshot.get("turn_number", 1))
	winner = int(snapshot.get("winner", 0))
	resources = snapshot.get("resources", {}).duplicate(true)
	units = snapshot.get("units", {}).duplicate(true)
	_next_unit_id = int(snapshot.get("next_unit_id", 1))
	logs = snapshot.get("logs", []).duplicate()
	command_history = snapshot.get("command_history", []).duplicate(true)
	_next_command_seq = int(snapshot.get("next_command_seq", 1))


func _ok(message: String) -> Dictionary:
	return {
		"ok": true,
		"message": message,
	}


func _fail(message: String) -> Dictionary:
	return {
		"ok": false,
		"message": message,
	}


func _push_log(message: String) -> void:
	logs.append(message)
	if logs.size() > 12:
		logs = logs.slice(logs.size() - 12, logs.size())
