extends Control

var slot: int = 0

func _ready() -> void:
	set_process(true)

func setup(player_slot: int) -> void:
	slot = player_slot
	var state := SessionManager.get_state(player_slot)
	if state != null:
		state.set_viewport_size(size)
	queue_redraw()

func _process(_delta: float) -> void:
	var state := SessionManager.get_state(slot)
	if state == null:
		return
	if state.viewport_size == Vector2.ZERO:
		state.set_viewport_size(size)
	state.integrate(_delta)
	queue_redraw()

func _draw() -> void:
	var state := SessionManager.get_state(slot)
	if state == null:
		return
	draw_string(
		ThemeDB.fallback_font,
		Vector2(16, 28),
		"Fruit Ninja — Player %d" % slot,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		18,
		Color.WHITE,
	)
	draw_circle(state.pointer_pos, 18.0, Color(0.95, 0.30, 0.30))
