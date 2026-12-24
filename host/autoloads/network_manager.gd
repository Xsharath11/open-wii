extends Node

signal pin_changed(new_pin: String)
signal player_joined_ack(slot: int, endpoint_key: String)
signal player_input_received(slot: int)
signal player_event_received(slot: int, event_code: int)

var _socket := PacketPeerUDP.new()
var _bound_port: int = PacketTypes.DEFAULT_HOST_PORT
var _bonjour_pid: int = -1
var _current_pin: String = ""

func _ready() -> void:
	var env := OS.get_environment("WII_HOST_PORT")
	if env != "":
		_bound_port = int(env)
	var err := _socket.bind(_bound_port)
	if err != OK:
		push_error("NetworkManager: failed to bind UDP port %d (err=%d)" % [_bound_port, err])
	else:
		print("NetworkManager: listening on UDP %d" % _bound_port)
	if AppState.session_id == "":
		AppState.session_id = _generate_session_id()
	AppState.screen_changed.connect(_on_screen_changed)
	SessionManager.player_joined.connect(_on_roster_changed)
	SessionManager.player_left.connect(_on_roster_changed)
	# Sync initial state: if the app boots into MENU or LOBBY, advertising must be live.
	_on_screen_changed(AppState.current, AppState.current)

func _exit_tree() -> void:
	stop_advertising()

func port() -> int:
	return _bound_port

func current_pin() -> String:
	return _current_pin

func start_advertising() -> void:
	if _bonjour_pid != -1:
		return
	if _current_pin == "":
		var env_pin := OS.get_environment("WII_HOST_PIN")
		_current_pin = env_pin if env_pin != "" else _generate_pin()
		pin_changed.emit(_current_pin)
	var args: PackedStringArray = [
		"-R",
		"Wii Host",
		PacketTypes.BONJOUR_SERVICE_TYPE,
		"local",
		str(_bound_port),
		"pin=%s" % _current_pin,
		"players=%d/%d" % [SessionManager.player_count(), SessionManager.MAX_PLAYERS],
	]
	_bonjour_pid = OS.create_process("/usr/bin/dns-sd", args)
	print("NetworkManager: advertising %s PIN=%s players=%d/%d on port %d" % [
		PacketTypes.BONJOUR_SERVICE_TYPE,
		_current_pin,
		SessionManager.player_count(),
		SessionManager.MAX_PLAYERS,
		_bound_port,
	])

func stop_advertising() -> void:
	if _bonjour_pid == -1:
		return
	OS.kill(_bonjour_pid)
	_bonjour_pid = -1
	print("NetworkManager: stopped Bonjour advertising")

func _on_screen_changed(new_screen: int, _old_screen: int) -> void:
	match new_screen:
		AppState.Screen.MENU, AppState.Screen.LOBBY:
			if _bonjour_pid == -1:
				start_advertising()
		AppState.Screen.INGAME:
			stop_advertising()

func _on_roster_changed(_slot: int = 0) -> void:
	if AppState.is_joinable() and _bonjour_pid != -1:
		stop_advertising()
		start_advertising()

func _process(_delta: float) -> void:
	while _socket.get_available_packet_count() > 0:
		var bytes := _socket.get_packet()
		var ip := _socket.get_packet_ip()
		var port := _socket.get_packet_port()
		var endpoint_key := _endpoint_key(ip, port)
		_dispatch(bytes, endpoint_key)

func _dispatch(bytes: PackedByteArray, endpoint_key: String) -> void:
	if bytes.is_empty():
		return
	match PacketDecoder.packet_type(bytes):
		PacketTypes.PACKET_TYPE_JOIN:
			_handle_join(bytes, endpoint_key)
		PacketTypes.PACKET_TYPE_MOTION:
			_handle_motion(bytes, endpoint_key)
		PacketTypes.PACKET_TYPE_EVENT:
			_handle_event(bytes, endpoint_key)
		_:
			pass

func _handle_join(bytes: PackedByteArray, endpoint_key: String) -> void:
	if not AppState.is_joinable():
		print("NetworkManager: JOIN from %s ignored (not joinable, screen=%s)" % [endpoint_key, AppState.screen_name(AppState.current)])
		return
	var decoded := PacketDecoder.decode_join(bytes)
	if decoded.payload.is_empty():
		print("NetworkManager: JOIN from %s ignored (empty JSON)" % endpoint_key)
		return
	if decoded.payload.get("type", "") != "JOIN":
		print("NetworkManager: JOIN from %s ignored (type=%s)" % [endpoint_key, str(decoded.payload.get("type", ""))])
		return
	var provided_pin: String = str(decoded.payload.get("pin", ""))
	if provided_pin != _current_pin:
		print("NetworkManager: JOIN from %s rejected (bad PIN got=%s want=%s)" % [endpoint_key, provided_pin, _current_pin])
		return
	var slot := SessionManager.assign_slot(endpoint_key)
	if slot == 0:
		print("NetworkManager: JOIN from %s rejected (no free slots)" % endpoint_key)
		return
	# A re-JOIN from the same phone starts sequence at 1. Drop the previous stream or those packets look stale.
	var joined := SessionManager.get_state(slot)
	if joined != null:
		joined.last_sequence = 0
		joined.dx = 0.0
		joined.dy = 0.0
		joined.buttons = 0
		joined.blade_angle = 0.0
	var ack := {
		"type": "JOIN_ACK",
		"playerSlot": slot,
		"sessionId": AppState.session_id if AppState.session_id != "" else _generate_session_id(),
		"tickHz": PacketTypes.TICK_HZ,
	}
	_send_to_endpoint(endpoint_key, PacketEncoder.encode_join(ack))
	print("NetworkManager: JOIN_ACK slot=%d → %s" % [slot, endpoint_key])
	player_joined_ack.emit(slot, endpoint_key)

func _handle_motion(bytes: PackedByteArray, endpoint_key: String) -> void:
	# SECURITY: trust the endpoint (bound at JOIN), never the playerSlot byte in the body.
	var slot := SessionManager.get_slot_for_endpoint(endpoint_key)
	if slot == 0:
		return
	var decoded := PacketDecoder.decode_motion(bytes)
	var state := SessionManager.get_state(slot)
	if state == null:
		return
	if decoded.sequence <= state.last_sequence:
		return
	state.dx = decoded.dx
	state.dy = decoded.dy
	state.buttons = decoded.buttons
	state.blade_angle = decoded.blade_angle
	state.last_sequence = decoded.sequence
	state.last_received_at = Time.get_ticks_msec()
	SessionManager.notify_input_updated(slot)
	player_input_received.emit(slot)

func send_player_event(slot: int, event_code: int) -> void:
	var endpoint_key := SessionManager.get_endpoint_for_slot(slot)
	if endpoint_key == "":
		return
	_send_to_endpoint(endpoint_key, PacketEncoder.encode_event(slot, event_code))

func _handle_event(bytes: PackedByteArray, endpoint_key: String) -> void:
	var slot := SessionManager.get_slot_for_endpoint(endpoint_key)
	if slot == 0:
		return
	var decoded := PacketDecoder.decode_event(bytes)
	var state := SessionManager.get_state(slot)
	if state == null:
		return
	if decoded.event_code == PacketTypes.EVENT_RECENTER:
		state.recenter()
	player_event_received.emit(slot, decoded.event_code)

func _send_to_endpoint(endpoint_key: String, payload: PackedByteArray) -> void:
	var parsed := _parse_endpoint_key(endpoint_key)
	if parsed.is_empty():
		push_error("NetworkManager: cannot reply to endpoint '%s'" % endpoint_key)
		return
	_socket.set_dest_address(str(parsed["ip"]), int(parsed["port"]))
	var err := _socket.put_packet(payload)
	if err != OK:
		push_error("NetworkManager: put_packet to %s failed (err=%d)" % [endpoint_key, err])

func _endpoint_key(ip: String, port: int) -> String:
	return "%s:%d" % [ip, port]

func _parse_endpoint_key(endpoint_key: String) -> Dictionary:
	var idx := endpoint_key.rfind(":")
	if idx <= 0 or idx >= endpoint_key.length() - 1:
		return {}
	return {
		"ip": endpoint_key.substr(0, idx),
		"port": int(endpoint_key.substr(idx + 1)),
	}

func _generate_pin() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var pin := ""
	for _i in range(4):
		pin += str(rng.randi_range(0, 9))
	return pin

func _generate_session_id() -> String:
	var chars := "abcdef0123456789"
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var id := ""
	for _i in range(6):
		id += chars[rng.randi_range(0, chars.length() - 1)]
	return id
