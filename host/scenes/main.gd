extends Node

@onready var status_label: Label = $CanvasLayer/StatusLabel
@onready var debug_overlay: Control = $CanvasLayer/DebugOverlay

const SLOT_COLORS := [
	Color(0.95, 0.30, 0.30),
	Color(0.30, 0.65, 0.95),
	Color(0.40, 0.85, 0.40),
	Color(0.95, 0.85, 0.30),
]

func _ready() -> void:
	AppState.screen_changed.connect(_on_app_state_changed)
	SessionManager.player_joined.connect(_on_session_changed)
	SessionManager.player_left.connect(_on_session_changed)
	SessionManager.player_input_updated.connect(_on_input_updated)
	NetworkManager.pin_changed.connect(_on_pin_changed)
	_refresh()

func _process(_delta: float) -> void:
	if Input.is_action_just_pressed("debug_menu"):
		AppState.change_screen(AppState.Screen.MENU)
	elif Input.is_action_just_pressed("debug_lobby"):
		AppState.change_screen(AppState.Screen.LOBBY)
	elif Input.is_action_just_pressed("debug_ingame"):
		AppState.change_screen(AppState.Screen.INGAME)
	_refresh()

func _on_app_state_changed(_new: int, _old: int) -> void:
	_refresh()

func _on_session_changed(_slot: int = 0) -> void:
	_refresh()

func _on_input_updated(_slot: int) -> void:
	_refresh()

func _on_pin_changed(_pin: String) -> void:
	_refresh()

func _refresh() -> void:
	var lines: PackedStringArray = []
	lines.append("Open Wii Host")
	lines.append("Port: %d (override via WII_HOST_PORT)" % NetworkManager.port())
	lines.append("PIN: %s" % NetworkManager.current_pin())
	lines.append("Screen: %s" % AppState.screen_name(AppState.current))
	lines.append("Players: %d / %d" % [SessionManager.player_count(), SessionManager.MAX_PLAYERS])
	if SessionManager.player_count() > 0:
		lines.append("")
		lines.append("Per-player state:")
		var now := Time.get_ticks_msec()
		for slot in SessionManager.get_all_slots():
			var state: PlayerInputState = SessionManager.get_state(slot)
			var stale := " STALE" if state.is_stale(now, PacketTypes.STALE_TIMEOUT_MS) else ""
			lines.append("  P%d  seq=%-6d  btns=0x%02x  pos=%s%s" % [
				slot, state.last_sequence, state.buttons, state.pointer_pos, stale,
			])
	status_label.text = "\n".join(lines)
	if debug_overlay:
		debug_overlay.queue_redraw()
