extends Node2D

var color: Color = Color.WHITE

func _draw() -> void:
	draw_circle(Vector2.ZERO, 14.0, Color(color, 0.85))
	draw_arc(Vector2.ZERO, 16.0, 0.0, TAU, 28, Color.WHITE, 2.0)
