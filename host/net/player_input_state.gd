class_name PlayerInputState
extends RefCounted

var slot: int = 0
var dx: float = 0.0
var dy: float = 0.0
var pointer_pos: Vector2 = Vector2.ZERO
var viewport_size: Vector2 = Vector2.ZERO
var viewport_center: Vector2 = Vector2.ZERO
var buttons: int = 0
var blade_angle: float = 0.0
var last_sequence: int = 0
var last_received_at: int = 0

func _init(slot_: int = 0) -> void:
	slot = slot_

func set_viewport_size(size: Vector2) -> void:
	viewport_size = size
	viewport_center = size * 0.5
	if pointer_pos == Vector2.ZERO or pointer_pos == viewport_center:
		pointer_pos = viewport_center

func integrate(delta: float) -> void:
	if viewport_size == Vector2.ZERO:
		return
	pointer_pos.x = clampf(pointer_pos.x + dx * delta, 0.0, viewport_size.x)
	pointer_pos.y = clampf(pointer_pos.y + dy * delta, 0.0, viewport_size.y)

func recenter() -> void:
	pointer_pos = viewport_center

func is_stale(now_ms: int, timeout_ms: int) -> bool:
	if last_received_at == 0:
		return false
	return now_ms - last_received_at > timeout_ms
