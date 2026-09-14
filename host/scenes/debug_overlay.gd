extends Control

const SLOT_COLORS := [
	Color(0.95, 0.30, 0.30),
	Color(0.30, 0.65, 0.95),
	Color(0.40, 0.85, 0.40),
	Color(0.95, 0.85, 0.30),
]
const RETICLE_RADIUS := 16.0

func _draw() -> void:
	var now := Time.get_ticks_msec()
	for slot in SessionManager.get_all_slots():
		var state: PlayerInputState = SessionManager.get_state(slot)
		if state == null:
			continue
		var color: Color = SLOT_COLORS[clampi(slot - 1, 0, SLOT_COLORS.size() - 1)]
		var is_stale := state.is_stale(now, PacketTypes.STALE_TIMEOUT_MS)
		var alpha := 0.35 if is_stale else 1.0
		draw_circle(state.pointer_pos, RETICLE_RADIUS, Color(color, alpha))
		draw_arc(state.pointer_pos, RETICLE_RADIUS, 0.0, TAU, 32, Color(color, alpha), 2.0)
		draw_string(
			ThemeDB.fallback_font,
			state.pointer_pos + Vector2(RETICLE_RADIUS + 6, 4),
			"P%d" % slot,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			16,
			Color(color, alpha),
		)
