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
var is_bomb: bool = false

func _ready() -> void:
	continuous_cd = RigidBody2D.CCD_MODE_CAST_SHAPE

func configure(
	start: Vector2,
	launch: Vector2,
	size: float,
	gravity: float = 1.0,
	bomb: bool = false
) -> void:
	position = start
	radius = size
	gravity_scale = gravity
	is_bomb = bomb
	if is_bomb:
		fruit_color = Color(0.12, 0.12, 0.14)
	else:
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
	if is_bomb:
		draw_arc(Vector2.ZERO, radius * 0.72, 0.0, TAU, 22, Color(0.85, 0.2, 0.18), 3.0)
		draw_circle(Vector2(0, -radius * 0.12), radius * 0.18, Color(0.35, 0.08, 0.08))
		draw_line(Vector2(0, -radius * 0.55), Vector2(radius * 0.25, -radius * 0.95), Color(0.95, 0.55, 0.15), 2.5)
	else:
		draw_circle(Vector2(-radius * 0.28, -radius * 0.28), radius * 0.22, Color(1, 1, 1, 0.28))
