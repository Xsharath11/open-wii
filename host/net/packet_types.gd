class_name PacketTypes
extends RefCounted

const PACKET_TYPE_JOIN: int = 0x00
const PACKET_TYPE_MOTION: int = 0x01
const PACKET_TYPE_EVENT: int = 0x02

const EVENT_RECENTER: int = 0
const EVENT_PAUSE: int = 1
const EVENT_RESUME: int = 2
const EVENT_HIT: int = 3
const EVENT_BOMB: int = 4

const MOTION_PACKET_SIZE: int = 20
const EVENT_PACKET_SIZE: int = 3
const FIXED_POINT_SCALE: int = 1000

const TICK_HZ: int = 60

const DEFAULT_HOST_PORT: int = 43110
const BONJOUR_SERVICE_TYPE: String = "_wiimote-host._udp"
const STALE_TIMEOUT_MS: int = 1000
const BUTTON_TRIGGER: int = 0x01
