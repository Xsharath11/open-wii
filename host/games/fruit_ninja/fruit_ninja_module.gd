class_name FruitNinjaModule
extends GameModule

const PLAYER_VIEW := preload("res://games/fruit_ninja/player_view.tscn")

static func get_id() -> String:
	return "fruit_ninja"

static func get_display_name() -> String:
	return "Fruit Ninja"

static func get_min_players() -> int:
	return 1

static func get_max_players() -> int:
	return 4

static func get_player_scene() -> PackedScene:
	return PLAYER_VIEW
