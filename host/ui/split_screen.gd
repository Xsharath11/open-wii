class_name SplitScreen
extends Control

func clear_players() -> void:
	for child in get_children():
		child.queue_free()

func mount(player_scene: PackedScene, slots: Array) -> Array[Node]:
	clear_players()
	var views: Array[Node] = []
	var sorted: Array = slots.duplicate()
	sorted.sort()
	var root := _make_layout(sorted.size())
	add_child(root)
	for i in range(sorted.size()):
		var slot := int(sorted[i])
		var container := SubViewportContainer.new()
		container.stretch = true
		container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		container.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var viewport := SubViewport.new()
		viewport.world_2d = World2D.new()
		viewport.size = Vector2i(640, 360)
		viewport.transparent_bg = false
		viewport.handle_input_locally = false
		viewport.audio_listener_enable_2d = false
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var view: Node = player_scene.instantiate()
		viewport.add_child(view)
		container.add_child(viewport)
		_place_container(root, container, i, sorted.size())
		if view.has_method("setup"):
			view.call("setup", slot)
		views.append(view)
	return views

func _make_layout(count: int) -> Control:
	if count <= 1:
		var single := Control.new()
		single.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		single.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		single.size_flags_vertical = Control.SIZE_EXPAND_FILL
		return single
	if count == 2:
		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.add_theme_constant_override("separation", 4)
		return row
	if count == 3:
		var column := VBoxContainer.new()
		column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		column.add_theme_constant_override("separation", 4)
		var top := HBoxContainer.new()
		top.size_flags_vertical = Control.SIZE_EXPAND_FILL
		top.add_theme_constant_override("separation", 4)
		column.add_child(top)
		return column
	var grid := GridContainer.new()
	grid.columns = 2
	grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	return grid

func _place_container(root: Control, container: Control, index: int, count: int) -> void:
	if count <= 1:
		container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		root.add_child(container)
		return
	if count == 3 and index == 2:
		container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		container.size_flags_vertical = Control.SIZE_EXPAND_FILL
		root.add_child(container)
		return
	if count == 3:
		var top := root.get_child(0)
		top.add_child(container)
		return
	root.add_child(container)
