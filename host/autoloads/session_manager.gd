extends Node

const MAX_PLAYERS: int = 4

signal player_joined(slot: int)
signal player_left(slot: int)
signal player_input_updated(slot: int)

var _players: Dictionary = {}
var _endpoint_to_slot: Dictionary = {}
var _slots_in_use: Dictionary = {}

func player_count() -> int:
	return _players.size()

func connected_endpoints() -> Dictionary:
	return _endpoint_to_slot.duplicate()

func assign_slot(endpoint_key: String) -> int:
	if _endpoint_to_slot.has(endpoint_key):
		return _endpoint_to_slot[endpoint_key]
	var slot := _next_free_slot()
	if slot == 0:
		return 0
	var state := PlayerInputState.new(slot)
	_players[slot] = state
	_endpoint_to_slot[endpoint_key] = slot
	_slots_in_use[slot] = true
	player_joined.emit(slot)
	return slot

func release_slot(slot: int) -> void:
	if not _players.has(slot):
		return
	_players.erase(slot)
	_slots_in_use.erase(slot)
	for key in _endpoint_to_slot.keys():
		if _endpoint_to_slot[key] == slot:
			_endpoint_to_slot.erase(key)
	player_left.emit(slot)

func get_slot_for_endpoint(endpoint_key: String) -> int:
	return int(_endpoint_to_slot.get(endpoint_key, 0))

func get_endpoint_for_slot(slot: int) -> String:
	for key in _endpoint_to_slot.keys():
		if int(_endpoint_to_slot[key]) == slot:
			return str(key)
	return ""

func get_state(slot: int) -> PlayerInputState:
	return _players.get(slot)

func get_all_states() -> Array:
	return _players.values()

func get_all_slots() -> Array:
	return _players.keys()

func notify_input_updated(slot: int) -> void:
	player_input_updated.emit(slot)

func _next_free_slot() -> int:
	for slot in range(1, MAX_PLAYERS + 1):
		if not _slots_in_use.has(slot):
			return slot
	return 0
