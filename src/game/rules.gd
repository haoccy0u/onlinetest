extends RefCounted
class_name JoustRules

enum Mode {
	STANDARD,
	ANNIHILATION,
}

enum UnitType {
	COMMANDER,
	KNIGHT,
	ARCHER,
	SOLDIER,
	SHIELDMAN,
	MAGE,
}

const PLAYER_1: int = 1
const PLAYER_2: int = 2

const BOARD_SIZE_STANDARD := Vector2i(9, 9)

const STARTING_RESOURCE_STANDARD: int = 5

const UNIT_STATS := {
	UnitType.COMMANDER: {
		"name": "Commander",
		"hp": 15,
		"atk": 1,
		"def": 0,
		"mov": 1,
		"cost": -1,
		"short": "CMD",
	},
	UnitType.KNIGHT: {
		"name": "Knight",
		"hp": 6,
		"atk": 3,
		"def": 0,
		"mov": 2,
		"cost": 3,
		"short": "KNT",
	},
	UnitType.ARCHER: {
		"name": "Archer",
		"hp": 4,
		"atk": 2,
		"def": 0,
		"mov": 999,
		"cost": 2,
		"short": "ARC",
	},
	UnitType.SOLDIER: {
		"name": "Soldier",
		"hp": 2,
		"atk": 1,
		"def": 0,
		"mov": 1,
		"cost": 1,
		"short": "SOL",
	},
	UnitType.SHIELDMAN: {
		"name": "Shieldman",
		"hp": 4,
		"atk": 1,
		"def": 2,
		"mov": 1,
		"cost": 2,
		"short": "SHD",
	},
	UnitType.MAGE: {
		"name": "Mage",
		"hp": 1,
		"atk": 10,
		"def": 0,
		"mov": 1,
		"cost": 5,
		"short": "MAG",
	},
}

static func get_unit_stats(unit_type: int) -> Dictionary:
	return UNIT_STATS.get(unit_type, {})

static func get_unit_name(unit_type: int) -> String:
	return get_unit_stats(unit_type).get("name", "Unknown")

static func get_unit_short(unit_type: int) -> String:
	return get_unit_stats(unit_type).get("short", "UNK")

