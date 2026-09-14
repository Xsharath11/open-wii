extends Node

var _games: Array = []

func _ready() -> void:
	_games = [
		preload("res://games/fruit_ninja/fruit_ninja_module.gd"),
	]

func all_games() -> Array:
	return _games.duplicate()

func available_games() -> Array:
	var count := SessionManager.player_count()
	return _games.filter(func(g): return count >= g.get_min_players())

func find_by_id(id: String):
	for g in _games:
		if g.get_id() == id:
			return g
	return null
