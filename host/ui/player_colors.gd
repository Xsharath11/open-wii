class_name PlayerColors
extends RefCounted

const COLORS: Array[Color] = [
	Color(0.95, 0.30, 0.30),
	Color(0.30, 0.65, 0.95),
	Color(0.40, 0.85, 0.40),
	Color(0.95, 0.85, 0.30),
]

static func for_slot(slot: int) -> Color:
	if COLORS.is_empty():
		return Color.WHITE
	return COLORS[clampi(slot - 1, 0, COLORS.size() - 1)]
