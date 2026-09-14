class_name GameModule
extends Node

static func get_id() -> String:
	return ""

static func get_display_name() -> String:
	return ""

static func get_thumbnail() -> Texture2D:
	return null

static func get_min_players() -> int:
	return 1

static func get_max_players() -> int:
	return 4

static func get_player_scene() -> PackedScene:
	return null

func on_round_start(player_slots: Array) -> void:
	pass

func on_round_end() -> void:
	pass
