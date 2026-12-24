class_name SliceReticle
extends Node2D

var color: Color = Color.WHITE
var slicing: bool = false

func _draw() -> void:
	var fill := Color(color, 0.9 if slicing else 0.55)
	draw_circle(Vector2.ZERO, 16.0, fill)
	draw_arc(Vector2.ZERO, 18.0, 0.0, TAU, 28, Color.WHITE, 2.0)
