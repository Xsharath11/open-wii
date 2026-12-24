extends Node

@onready var _menu: Control = $MenuScreen
@onready var _lobby: Control = $LobbyScreen
@onready var _ingame: Control = $InGameScreen

func _ready() -> void:
	AppState.screen_changed.connect(_on_screen_changed)
	_apply_screen(AppState.current)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and AppState.current == AppState.Screen.INGAME:
		_ingame.go_to_lobby()
		get_viewport().set_input_as_handled()

func _on_screen_changed(new_screen: int, old_screen: int) -> void:
	if old_screen == AppState.Screen.INGAME:
		_ingame.teardown()
	_apply_screen(new_screen)
	if new_screen == AppState.Screen.INGAME:
		_ingame.begin_round()

func _apply_screen(screen: int) -> void:
	_menu.visible = screen == AppState.Screen.MENU
	_lobby.visible = screen == AppState.Screen.LOBBY
	_ingame.visible = screen == AppState.Screen.INGAME
