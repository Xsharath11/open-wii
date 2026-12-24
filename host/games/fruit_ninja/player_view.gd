extends Node2D

const FruitScene := preload("res://games/fruit_ninja/fruit.gd")
const Colors := preload("res://ui/player_colors.gd")

const MAX_FRUIT: int = 10
const SLICE_RADIUS_SCALE: float = 1.05
const MIN_SLICE_SPEED: float = 380.0
const TRAIL_SECONDS: float = 0.12
const SPAWN_INTERVAL := Vector2(0.5, 1.05)
const GRAVITY_PX: float = 980.0
const BOMB_CHANCE: float = 0.16
const BOMB_PENALTY: int = 10
const COMBO_WINDOW: float = 0.85

var slot: int = 0
var score: int = 0
var combo: int = 0
var round_active: bool = false

@onready var _camera: Camera2D = $Camera2D
@onready var _fruits: Node2D = $Fruits
@onready var _trail: Line2D = $Trail
@onready var _reticle: Node2D = $Reticle
@onready var _score_label: Label = $HUD/ScoreLabel
@onready var _combo_label: Label = $HUD/ComboLabel
@onready var _flash: ColorRect = $HUD/Flash
@onready var _name_label: Label = $HUD/NameLabel
@onready var _spawn_timer: Timer = $SpawnTimer

var _prev_pos: Vector2 = Vector2.ZERO
var _has_prev: bool = false
var _trail_points: Array[Vector2] = []
var _trail_times: Array[float] = []
var _last_hit_at: float = -10.0

func _ready() -> void:
	_spawn_timer.timeout.connect(_on_spawn_timeout)
	set_process(true)
	set_physics_process(true)

func setup(player_slot: int) -> void:
	slot = player_slot
	_name_label.text = "Player %d" % slot
	_name_label.add_theme_color_override("font_color", Colors.for_slot(slot))
	_reticle.set("color", Colors.for_slot(slot))
	_trail.width = 8.0
	_trail.default_color = Color(Colors.for_slot(slot), 0.8)
	_sync_viewport_size()
	_update_hud()

func start_round() -> void:
	score = 0
	combo = 0
	round_active = true
	_last_hit_at = -10.0
	_has_prev = false
	_clear_world()
	_update_hud()
	_sync_viewport_size()
	_spawn_timer.start(_next_spawn_wait())

func stop_round() -> void:
	round_active = false
	_spawn_timer.stop()
	_has_prev = false
	_clear_world()
	_reticle.queue_redraw()

func _process(delta: float) -> void:
	_sync_viewport_size()
	var state := SessionManager.get_state(slot)
	if state == null:
		return
	state.integrate(delta)
	_reticle.position = state.pointer_pos
	_reticle.queue_redraw()
	_camera.position = state.viewport_size * 0.5
	_update_slash_trail(state.pointer_pos, round_active)
	if round_active:
		_try_slice(state.pointer_pos, delta)
		if combo >= 2 and _now() - _last_hit_at > COMBO_WINDOW:
			_combo_label.text = ""
	_prev_pos = state.pointer_pos
	_has_prev = true

func _physics_process(_delta: float) -> void:
	_cull_fallen_fruit()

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

func _update_slash_trail(pos: Vector2, active: bool) -> void:
	var now := _now()
	if not active:
		_trail_points.clear()
		_trail_times.clear()
		_trail.clear_points()
		return
	if _trail_points.is_empty() or _trail_points[_trail_points.size() - 1].distance_to(pos) >= 2.0:
		_trail_points.append(pos)
		_trail_times.append(now)
	while _trail_points.size() > 1 and now - _trail_times[0] > TRAIL_SECONDS:
		_trail_points.remove_at(0)
		_trail_times.remove_at(0)
	_trail.clear_points()
	for point in _trail_points:
		_trail.add_point(point)

func _try_slice(pos: Vector2, delta: float) -> void:
	if not _has_prev or delta <= 0.0001:
		return
	if _prev_pos.distance_to(pos) / delta < MIN_SLICE_SPEED:
		return
	var segments: Array = [[_prev_pos, pos]]
	for fruit in _fruits.get_children():
		if fruit.get("sliced") == null:
			continue
		if bool(fruit.sliced):
			continue
		if _polyline_hits(fruit.position, float(fruit.radius) * SLICE_RADIUS_SCALE, segments):
			_slice_fruit(fruit)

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
	var pos: Vector2 = fruit.position
	var radius := float(fruit.get("radius"))
	var color := fruit.get("fruit_color") as Color
	var bomb := bool(fruit.get("is_bomb"))
	fruit.queue_free()
	if bomb:
		combo = 0
		score = maxi(score - BOMB_PENALTY, 0)
		_spawn_popup(pos, "-%d" % BOMB_PENALTY, Color(1.0, 0.35, 0.28))
		_flash_bomb()
		NetworkManager.send_player_event(slot, PacketTypes.EVENT_BOMB)
	else:
		var now := _now()
		if now - _last_hit_at <= COMBO_WINDOW:
			combo += 1
		else:
			combo = 1
		_last_hit_at = now
		score += combo
		var label := "+%d" % combo
		if combo >= 3:
			label = "x%d  %s" % [combo, label]
		_spawn_popup(pos, label, Color(1.0, 0.92, 0.4) if combo >= 3 else Color(0.95, 0.95, 0.95))
		_spawn_debris(pos, color, radius)
		NetworkManager.send_player_event(slot, PacketTypes.EVENT_HIT)
	_update_hud()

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
	var is_bomb := randf() < BOMB_CHANCE
	var radius := randf_range(24.0, 34.0) if is_bomb else randf_range(22.0, 36.0)
	var gravity := randf_range(0.78, 1.02)
	var toss: Array = _random_toss(size, radius, gravity)
	_fruits.add_child(fruit)
	fruit.configure(toss[0], toss[1], radius, gravity, is_bomb)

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

func _update_hud() -> void:
	_score_label.text = "Score  %d" % score
	if combo >= 2 and round_active:
		_combo_label.text = "Combo x%d" % combo
	else:
		_combo_label.text = ""

func _clear_world() -> void:
	_trail_points.clear()
	_trail_times.clear()
	_trail.clear_points()
	for child in _fruits.get_children():
		child.queue_free()

func _spawn_popup(origin: Vector2, text: String, color: Color) -> void:
	var label := Label.new()
	label.text = text
	label.position = origin + Vector2(-24, -36)
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_color", color)
	$HUD.add_child(label)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y - 48.0, 0.55)
	tween.tween_property(label, "modulate:a", 0.0, 0.55)
	tween.chain().tween_callback(label.queue_free)

func _flash_bomb() -> void:
	_flash.visible = true
	_flash.modulate.a = 1.0
	var tween := create_tween()
	tween.tween_property(_flash, "modulate:a", 0.0, 0.28)
	tween.tween_callback(func() -> void: _flash.visible = false)
