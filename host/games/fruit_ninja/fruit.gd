class_name Fruit
extends RigidBody2D

const FRUIT_COLORS: Array[Color] = [
	Color(0.92, 0.22, 0.28),
	Color(0.98, 0.55, 0.18),
	Color(0.95, 0.82, 0.22),
	Color(0.35, 0.78, 0.32),
	Color(0.72, 0.28, 0.72),
]

var radius: float = 28.0
var fruit_color: Color = Color.WHITE
var sliced: bool = false

func _ready() -> void:
	continuous_cd = RigidBody2D.CCD_MODE_CAST_SHAPE

func configure(start: Vector2, launch: Vector2, size: float, gravity: float = 1.0) -> void:
	position = start
	radius = size
	gravity_scale = gravity
	fruit_color = FRUIT_COLORS[randi() % FRUIT_COLORS.size()]
	linear_velocity = launch
	angular_velocity = randf_range(-5.5, 5.5)
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = radius
	shape.shape = circle
	add_child(shape)
	queue_redraw()

func _draw() -> void:
	draw_circle(Vector2.ZERO, radius, fruit_color)
	draw_circle(Vector2(-radius * 0.28, -radius * 0.28), radius * 0.22, Color(1, 1, 1, 0.28))
