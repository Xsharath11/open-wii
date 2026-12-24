extends Node2D

const FruitScene := preload("res://games/fruit_ninja/fruit.gd")
const Colors := preload("res://ui/player_colors.gd")

const MAX_FRUIT: int = 10
const MIN_SLICE_MOVE: float = 2.0
const SLICE_RADIUS_SCALE: float = 1.08
const TRAIL_SECONDS: float = 0.16
const HIT_SECONDS: float = 0.09
const MAX_BLADE_LENGTH: float = 160.0
const MIN_SLICE_SPEED: float = 520.0
const SPAWN_INTERVAL := Vector2(0.5, 1.05)
const GRAVITY_PX: float = 980.0

var slot: int = 0
var score: int = 0
var round_active: bool = false

@onready var _camera: Camera2D = $Camera2D
@onready var _fruits: Node2D = $Fruits
@onready var _trail: Line2D = $Trail
@onready var _reticle: Node2D = $Reticle
@onready var _score_label: Label = $HUD/ScoreLabel
@onready var _name_label: Label = $HUD/NameLabel
@onready var _spawn_timer: Timer = $SpawnTimer

var _trail_points: Array[Vector2] = []
var _trail_times: Array[float] = []
var _was_slicing: bool = false

func _ready() -> void:
	_spawn_timer.timeout.connect(_on_spawn_timeout)
	set_process(true)
	set_physics_process(true)

func setup(player_slot: int) -> void:
	slot = player_slot
	_name_label.text = "Player %d" % slot
	_name_label.add_theme_color_override("font_color", Colors.for_slot(slot))
	_reticle.set("color", Colors.for_slot(slot))
	_trail.default_color = Color(Colors.for_slot(slot), 0.85)
	_sync_viewport_size()
	_update_score_label()

func start_round() -> void:
	score = 0
	round_active = true
	_clear_trail()
	_update_score_label()
	_sync_viewport_size()
	_spawn_timer.start(_next_spawn_wait())

func stop_round() -> void:
	round_active = false
	_spawn_timer.stop()
	_clear_trail()
	_was_slicing = false
	_reticle.set("slicing", false)
	_reticle.queue_redraw()

func _process(delta: float) -> void:
	_sync_viewport_size()
	var state := SessionManager.get_state(slot)
	if state == null:
		return
	state.integrate(delta)
	var slicing := round_active and (state.buttons & PacketTypes.BUTTON_TRIGGER) != 0
	_reticle.position = state.pointer_pos
	_reticle.set("slicing", slicing)
	_reticle.queue_redraw()
	_camera.position = state.viewport_size * 0.5
	_update_trail(state.pointer_pos, slicing, delta)

func _physics_process(_delta: float) -> void:
	_cull_fallen_fruit()
	if not round_active:
		return
	var state := SessionManager.get_state(slot)
	if state == null:
		return
	if (state.buttons & PacketTypes.BUTTON_TRIGGER) == 0:
		return
	_try_slice()

func _sync_viewport_size() -> void:
	var viewport := get_viewport()
	if viewport == null:
		return
	var size := Vector2(viewport.size)
	if size.x <= 1.0 or size.y <= 1.0:
		return
	var state := SessionManager.get_state(slot)
	if state != null:
		state.set_viewport_size(size)
	_camera.position = size * 0.5

func _now() -> float:
	return Time.get_ticks_msec() * 0.001

func _clear_trail() -> void:
	_trail_points.clear()
	_trail_times.clear()
	_trail.clear_points()

func _update_trail(pointer_pos: Vector2, slicing: bool, _delta: float) -> void:
	if not slicing:
		_clear_trail()
		_was_slicing = false
		return
	var now := _now()
	if not _was_slicing or _trail_points.is_empty():
		_clear_trail()
		_trail_points.append(pointer_pos)
		_trail_times.append(now)
		_was_slicing = true
	else:
		var last: Vector2 = _trail_points[_trail_points.size() - 1]
		if last.distance_to(pointer_pos) >= MIN_SLICE_MOVE:
			_trail_points.append(pointer_pos)
			_trail_times.append(now)
	_prune_trail(now)
	_trail.clear_points()
	for point in _trail_points:
		_trail.add_point(point)

func _prune_trail(now: float) -> void:
	while _trail_points.size() > 1 and now - _trail_times[0] > TRAIL_SECONDS:
		_trail_points.remove_at(0)
		_trail_times.remove_at(0)
	while _trail_length() > MAX_BLADE_LENGTH and _trail_points.size() > 2:
		_trail_points.remove_at(0)
		_trail_times.remove_at(0)

func _trail_length() -> float:
	var total := 0.0
	for i in range(1, _trail_points.size()):
		total += _trail_points[i].distance_to(_trail_points[i - 1])
	return total

func _try_slice() -> void:
	var segments: Array = _hit_segments(_now())
	if segments.is_empty():
		return
	for fruit in _fruits.get_children():
		if fruit.get("sliced") == null:
			continue
		if bool(fruit.sliced):
			continue
		if _polyline_hits(fruit.position, float(fruit.radius) * SLICE_RADIUS_SCALE, segments):
			_slice_fruit(fruit)

func _hit_segments(now: float) -> Array:
	var segments: Array = []
	for i in range(1, _trail_points.size()):
		var dt := _trail_times[i] - _trail_times[i - 1]
		if dt <= 0.0001:
			continue
		if now - _trail_times[i] > HIT_SECONDS:
			continue
		var a: Vector2 = _trail_points[i - 1]
		var b: Vector2 = _trail_points[i]
		var speed := a.distance_to(b) / dt
		if speed < MIN_SLICE_SPEED:
			continue
		segments.append([a, b])
	return segments

func _polyline_hits(center: Vector2, radius: float, segments: Array) -> bool:
	for segment in segments:
		if _segment_hits(segment[0], segment[1], center, radius):
			return true
	return false

func _segment_hits(a: Vector2, b: Vector2, center: Vector2, radius: float) -> bool:
	var ab := b - a
	var denom := ab.length_squared()
	if denom < 0.0001:
		return a.distance_to(center) <= radius
	var t := clampf((center - a).dot(ab) / denom, 0.0, 1.0)
	return (a + ab * t).distance_to(center) <= radius

func _slice_fruit(fruit: Node) -> void:
	fruit.set("sliced", true)
	score += 1
	_update_score_label()
	_spawn_debris(fruit.position, fruit.get("fruit_color") as Color, float(fruit.get("radius")))
	fruit.queue_free()

func _spawn_debris(origin: Vector2, color: Color, radius: float) -> void:
	var r := radius * 0.55
	var diamond := PackedVector2Array([
		Vector2(0, -r),
		Vector2(r, 0),
		Vector2(0, r),
		Vector2(-r, 0),
	])
	for _i in range(2):
		var body := RigidBody2D.new()
		body.position = origin
		body.gravity_scale = 1.4
		body.collision_layer = 0
		body.collision_mask = 0
		body.linear_velocity = Vector2(randf_range(-260.0, 260.0), randf_range(-340.0, -40.0))
		body.angular_velocity = randf_range(-8.0, 8.0)
		var visual := Polygon2D.new()
		visual.polygon = diamond
		visual.color = color
		body.add_child(visual)
		_fruits.add_child(body)
		get_tree().create_timer(0.55).timeout.connect(body.queue_free)

func _on_spawn_timeout() -> void:
	if round_active:
		_spawn_fruit()
		_spawn_timer.start(_next_spawn_wait())

func _spawn_fruit() -> void:
	if _live_fruit_count() >= MAX_FRUIT:
		return
	var state := SessionManager.get_state(slot)
	var size := state.viewport_size if state != null else Vector2(get_viewport().size)
	if size.x <= 1.0 or size.y <= 1.0:
		return
	var fruit := FruitScene.new()
	var radius := randf_range(22.0, 36.0)
	var gravity := randf_range(0.78, 1.02)
	var toss: Array = _random_toss(size, radius, gravity)
	_fruits.add_child(fruit)
	fruit.configure(toss[0], toss[1], radius, gravity)

func _random_toss(size: Vector2, radius: float, gravity: float) -> Array:
	var g := GRAVITY_PX * gravity
	var apex_y := size.y * randf_range(0.05, 0.40)
	var kind := randi() % 100
	var start := Vector2.ZERO
	if kind < 22:
		start = Vector2(-radius - 6.0, size.y * randf_range(0.38, 0.82))
	elif kind < 44:
		start = Vector2(size.x + radius + 6.0, size.y * randf_range(0.38, 0.82))
	else:
		start = Vector2(randf_range(radius + 12.0, size.x - radius - 12.0), size.y + radius + 10.0)
	var rise := maxf(start.y - apex_y, size.y * 0.35)
	var vy := -sqrt(2.0 * g * rise)
	var flight := maxf((-vy) / g, 0.35)
	var vx: float
	if start.x < 0.0:
		vx = (size.x * randf_range(0.45, 1.05) - start.x) / (flight * randf_range(0.85, 1.35))
	elif start.x > size.x:
		vx = (size.x * randf_range(-0.05, 0.55) - start.x) / (flight * randf_range(0.85, 1.35))
	else:
		vx = randf_range(-0.85, 0.85) * size.x / (flight * 1.6)
	return [start, Vector2(vx, vy)]

func _live_fruit_count() -> int:
	var count := 0
	for child in _fruits.get_children():
		if child.get("sliced") == false:
			count += 1
	return count

func _cull_fallen_fruit() -> void:
	var size := Vector2(get_viewport().size)
	for child in _fruits.get_children():
		if child.position.y > size.y + 80.0:
			child.queue_free()

func _next_spawn_wait() -> float:
	return randf_range(SPAWN_INTERVAL.x, SPAWN_INTERVAL.y)

func _update_score_label() -> void:
	_score_label.text = "Score  %d" % score
