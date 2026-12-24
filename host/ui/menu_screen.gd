extends Control

@onready var _game_list: VBoxContainer = $Center/Panel/VBox/GameList

func _ready() -> void:
	_rebuild()
	SessionManager.player_joined.connect(_on_roster_changed)
	SessionManager.player_left.connect(_on_roster_changed)

func _on_roster_changed(_slot: int = 0) -> void:
	_rebuild()

func _rebuild() -> void:
	for child in _game_list.get_children():
		child.queue_free()
	for game_script in GameRegistry.all_games():
		var button := Button.new()
		button.text = str(game_script.get_display_name())
		button.custom_minimum_size = Vector2(320, 56)
		var id := str(game_script.get_id())
		button.pressed.connect(_on_game_pressed.bind(id))
		_game_list.add_child(button)

func _on_game_pressed(game_id: String) -> void:
	AppState.selected_game_id = game_id
	AppState.change_screen(AppState.Screen.LOBBY)
