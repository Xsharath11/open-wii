class_name PacketDecoder
extends RefCounted

class DecodedMotion:
	var sequence: int = 0
	var dx: float = 0.0
	var dy: float = 0.0
	var buttons: int = 0
	var blade_angle: float = 0.0

class DecodedEvent:
	var event_code: int = 0

class DecodedJoin:
	var payload: Dictionary = {}

static func packet_type(bytes: PackedByteArray) -> int:
	if bytes.is_empty():
		return -1
	return bytes[0]

static func decode_motion(bytes: PackedByteArray) -> DecodedMotion:
	assert(bytes.size() == PacketTypes.MOTION_PACKET_SIZE, "MOTION packet must be 20 bytes")
	var buf := StreamPeerBuffer.new()
	buf.big_endian = true
	buf.data_array = bytes
	buf.get_u8()
	buf.get_u8()
	var result := DecodedMotion.new()
	result.sequence = buf.get_u32()
	result.dx = float(buf.get_32()) / float(PacketTypes.FIXED_POINT_SCALE)
	result.dy = float(buf.get_32()) / float(PacketTypes.FIXED_POINT_SCALE)
	result.buttons = buf.get_u8()
	result.blade_angle = float(buf.get_16()) / float(PacketTypes.FIXED_POINT_SCALE)
	return result

static func decode_event(bytes: PackedByteArray) -> DecodedEvent:
	assert(bytes.size() == PacketTypes.EVENT_PACKET_SIZE, "EVENT packet must be 3 bytes")
	var buf := StreamPeerBuffer.new()
	buf.big_endian = true
	buf.data_array = bytes
	buf.get_u8()
	buf.get_u8()
	var result := DecodedEvent.new()
	result.event_code = buf.get_u8()
	return result

static func decode_join(bytes: PackedByteArray) -> DecodedJoin:
	var result := DecodedJoin.new()
	var body := bytes.slice(1)
	var text := body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) == TYPE_DICTIONARY:
		result.payload = parsed
	return result
