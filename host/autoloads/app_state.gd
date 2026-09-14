extends Node

enum Screen { MENU, LOBBY, INGAME }

signal screen_changed(new_screen: int, old_screen: int)

var current: int = Screen.MENU
var selected_game_id: String = ""
var session_id: String = ""

func change_screen(new_screen: int) -> void:
	if new_screen == current:
		return
	var old := current
	current = new_screen
	screen_changed.emit(new_screen, old)

func is_joinable() -> bool:
	return current == Screen.MENU or current == Screen.LOBBY

func screen_name(s: int) -> String:
	match s:
		Screen.MENU: return "MENU"
		Screen.LOBBY: return "LOBBY"
		Screen.INGAME: return "INGAME"
	return "UNKNOWN"
