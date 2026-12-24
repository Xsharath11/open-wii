extends Control

const ROUND_SECONDS: float = 60.0

@onready var _split: Control = $Split
@onready var _timer_label: Label = $HUD/TopBar/TimerLabel
@onready var _end_panel: PanelContainer = $HUD/EndPanel
@onready var _end_label: Label = $HUD/EndPanel/Margin/VBox/EndLabel

var _views: Array = []
var _remaining: float = 0.0
var _running: bool = false

func _ready() -> void:
	$HUD/TopBar/BackButton.pressed.connect(go_to_lobby)
	$HUD/EndPanel/Margin/VBox/LobbyButton.pressed.connect(go_to_lobby)
	_end_panel.visible = false
	set_process(false)

func begin_round() -> void:
	teardown()
	var game := GameRegistry.selected_module()
	if game == null:
		go_to_lobby()
		return
	var scene: PackedScene = game.get_player_scene()
	if scene == null:
		go_to_lobby()
		return
	_views = _split.call("mount", scene, SessionManager.get_all_slots())
	_remaining = ROUND_SECONDS
	_running = true
	_end_panel.visible = false
	_timer_label.text = _format_time(_remaining)
	set_process(true)
	for view in _views:
		if view.has_method("start_round"):
			view.call("start_round")

func teardown() -> void:
	_running = false
	set_process(false)
	for view in _views:
		if is_instance_valid(view) and view.has_method("stop_round"):
			view.call("stop_round")
	_views.clear()
	_split.call("clear_players")
	_end_panel.visible = false

func _process(delta: float) -> void:
	if not _running:
		return
	_remaining = maxf(_remaining - delta, 0.0)
	_timer_label.text = _format_time(_remaining)
	if _remaining <= 0.0:
		_finish_round()

func _finish_round() -> void:
	_running = false
	set_process(false)
	for view in _views:
		if is_instance_valid(view) and view.has_method("stop_round"):
			view.call("stop_round")
	var lines: PackedStringArray = ["Time's up"]
	for view in _views:
		if not is_instance_valid(view):
			continue
		var slot := int(view.get("slot"))
		var score := int(view.get("score"))
		lines.append("Player %d — %d" % [slot, score])
	_end_label.text = "\n".join(lines)
	_end_panel.visible = true

func go_to_lobby() -> void:
	teardown()
	AppState.change_screen(AppState.Screen.LOBBY)

func _format_time(seconds: float) -> String:
	var total := int(ceil(seconds))
	var mins := total / 60
	var secs := total % 60
	return "%d:%02d" % [mins, secs]
