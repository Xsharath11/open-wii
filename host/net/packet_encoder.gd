class_name PacketEncoder
extends RefCounted

static func encode_join(payload: Dictionary) -> PackedByteArray:
	var body := JSON.stringify(payload).to_utf8_buffer()
	var out := PackedByteArray()
	out.append(PacketTypes.PACKET_TYPE_JOIN)
	out.append_array(body)
	return out

static func encode_motion(
	player_slot: int,
	sequence: int,
	dx: float,
	dy: float,
	buttons: int = 0,
	blade_angle: float = 0.0
) -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	buf.big_endian = true
	buf.put_u8(PacketTypes.PACKET_TYPE_MOTION)
	buf.put_u8(player_slot & 0xFF)
	buf.put_u32(sequence & 0xFFFFFFFF)
	buf.put_32(int(round(dx * float(PacketTypes.FIXED_POINT_SCALE))))
	buf.put_32(int(round(dy * float(PacketTypes.FIXED_POINT_SCALE))))
	buf.put_u8(buttons & 0xFF)
	buf.put_16(clampi(int(round(blade_angle * float(PacketTypes.FIXED_POINT_SCALE))), -32768, 32767))
	for _i in range(3):
		buf.put_u8(0)
	return buf.data_array

static func encode_event(player_slot: int, event_code: int) -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	buf.big_endian = true
	buf.put_u8(PacketTypes.PACKET_TYPE_EVENT)
	buf.put_u8(player_slot & 0xFF)
	buf.put_u8(event_code & 0xFF)
	return buf.data_array
