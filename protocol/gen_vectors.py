#!/usr/bin/env python3
"""Canonical wire-protocol encoder + test-vector generator.

This script is the single source of truth for the byte layout of every packet
sent between the iOS controller and the Godot host. The GDScript encoder/decoder
in host/net/ MUST match this exactly.

Run it to regenerate protocol/vectors.json:

    python3 protocol/gen_vectors.py

All multi-byte integers are big-endian.
"""

from __future__ import annotations

import json
import struct
from pathlib import Path

PACKET_TYPE_JOIN = 0x00
PACKET_TYPE_MOTION = 0x01
PACKET_TYPE_EVENT = 0x02

EVENT_RECENTER = 0
EVENT_PAUSE = 1
EVENT_RESUME = 2
EVENT_HIT = 3
EVENT_BOMB = 4

PROTOCOL_VERSION = 1
MOTION_PACKET_SIZE = 20
EVENT_PACKET_SIZE = 3


def encode_join(payload: dict) -> bytes:
    body = json.dumps(payload, separators=(",", ":")).encode("utf-8")
    return bytes([PACKET_TYPE_JOIN]) + body


def encode_motion(
    player_slot: int,
    sequence: int,
    dx: float,
    dy: float,
    buttons: int = 0,
    blade_angle: float = 0.0,
) -> bytes:
    dx_fp = int(round(dx * 1000))
    dy_fp = int(round(dy * 1000))
    angle_fp = int(round(blade_angle * 1000))
    angle_fp = max(-32768, min(32767, angle_fp))
    reserved = struct.pack(">h3s", angle_fp, b"\x00\x00\x00")
    return struct.pack(
        ">BBIiiB5s",
        PACKET_TYPE_MOTION,
        player_slot & 0xFF,
        sequence & 0xFFFFFFFF,
        dx_fp,
        dy_fp,
        buttons & 0xFF,
        reserved,
    )


def decode_motion(buf: bytes) -> dict:
    assert len(buf) == MOTION_PACKET_SIZE, f"MOTION must be {MOTION_PACKET_SIZE} bytes, got {len(buf)}"
    pkt, slot, seq, dx_fp, dy_fp, btns, reserved = struct.unpack(">BBIiiB5s", buf)
    angle_fp = struct.unpack(">h", reserved[:2])[0]
    return {
        "packetType": pkt,
        "playerSlot": slot,
        "sequence": seq,
        "dx": dx_fp / 1000.0,
        "dy": dy_fp / 1000.0,
        "buttons": btns,
        "bladeAngle": angle_fp / 1000.0,
    }


def encode_event(player_slot: int, event_code: int) -> bytes:
    return struct.pack(
        ">BBB",
        PACKET_TYPE_EVENT,
        player_slot & 0xFF,
        event_code & 0xFF,
    )


def decode_event(buf: bytes) -> dict:
    assert len(buf) == EVENT_PACKET_SIZE, f"EVENT must be {EVENT_PACKET_SIZE} bytes, got {len(buf)}"
    pkt, slot, code = struct.unpack(">BBB", buf)
    return {"packetType": pkt, "playerSlot": slot, "eventCode": code}


def hex_split(b: bytes, width: int = 4) -> str:
    return " ".join(b[i : i + width].hex() for i in range(0, len(b), width))


def build_motion_vectors() -> list[dict]:
    examples = [
        ("rest", 1, 0, 0.0, 0.0, 0),
        ("typical_swipe", 1, 1, 0.123, -0.456, 0),
        ("negative_dx_dy", 2, 42, -0.5, -0.5, 0),
        ("trigger_pressed", 1, 7, 0.0, 0.0, 0b00000001),
        ("all_buttons", 4, 100, 0.001, -0.002, 0b00001111),
        ("large_sequence", 3, 0xFFFFFFFF, 0.0, 0.0, 0),
        ("max_positive_delta", 1, 1, 2147483.647, 2147483.647, 0),
        ("max_negative_delta", 1, 1, -2147483.648, -2147483.648, 0),
        ("blade_angle", 1, 3, 0.0, 0.0, 0, 1.047),
    ]
    out = []
    for example in examples:
        name, slot, seq, dx, dy, btns = example[:6]
        angle = example[6] if len(example) > 6 else 0.0
        pkt = encode_motion(slot, seq, dx, dy, btns, angle)
        out.append(
            {
                "name": name,
                "inputs": {
                    "playerSlot": slot,
                    "sequence": seq,
                    "dx": dx,
                    "dy": dy,
                    "buttons": btns,
                    "bladeAngle": angle,
                },
                "hex": pkt.hex(),
                "hex_grouped": hex_split(pkt),
                "decoded": decode_motion(pkt),
                "size_bytes": len(pkt),
            }
        )
    return out


def build_event_vectors() -> list[dict]:
    examples = [
        ("recenter", 1, EVENT_RECENTER),
        ("pause", 2, EVENT_PAUSE),
        ("resume", 2, EVENT_RESUME),
        ("hit", 1, EVENT_HIT),
        ("bomb", 1, EVENT_BOMB),
    ]
    out = []
    for name, slot, code in examples:
        pkt = encode_event(slot, code)
        out.append(
            {
                "name": name,
                "inputs": {"playerSlot": slot, "eventCode": code},
                "hex": pkt.hex(),
                "hex_grouped": hex_split(pkt),
                "decoded": decode_event(pkt),
                "size_bytes": len(pkt),
            }
        )
    return out


def build_handshake_examples() -> dict:
    join_payload = {"type": "JOIN", "deviceName": "Alex's iPhone", "pin": "4821", "protocolVersion": PROTOCOL_VERSION}
    ack_payload = {"type": "JOIN_ACK", "playerSlot": 2, "sessionId": "a1b2c3", "tickHz": 60}
    join_bytes = encode_join(join_payload)
    return {
        "JOIN_payload": join_payload,
        "JOIN_ACK_payload": ack_payload,
        "JOIN_on_wire": {
            "first_byte": f"0x{join_bytes[0]:02x} ({join_bytes[0]} = PACKET_TYPE_JOIN)",
            "json_body": join_bytes[1:].decode("utf-8"),
            "hex": join_bytes.hex(),
            "size_bytes": len(join_bytes),
        },
    }


def build_invariants() -> dict:
    return {
        "byte_order": "big-endian",
        "MOTION_PACKET_SIZE": MOTION_PACKET_SIZE,
        "EVENT_PACKET_SIZE": EVENT_PACKET_SIZE,
        "fixed_point_scale": 1000,
        "fixed_point_type": "int32 signed",
        "PROTOCOL_VERSION": PROTOCOL_VERSION,
        "security_note": (
            "playerSlot is bound to sender endpoint at JOIN, never trusted from packet body"
        ),
    }


def build_stale_sequence_rule() -> dict:
    return {
        "description": "Host drops a packet if its sequence <= state.last_sequence",
        "example": {
            "received_seq": 10,
            "last_seq": 10,
            "verdict": "drop",
        },
        "example_passes": {
            "received_seq": 11,
            "last_seq": 10,
            "verdict": "apply",
        },
    }


def main() -> None:
    vectors = {
        "version": PROTOCOL_VERSION,
        "constants": {
            "PACKET_TYPE_JOIN": PACKET_TYPE_JOIN,
            "PACKET_TYPE_MOTION": PACKET_TYPE_MOTION,
            "PACKET_TYPE_EVENT": PACKET_TYPE_EVENT,
            "EVENT_RECENTER": EVENT_RECENTER,
            "EVENT_PAUSE": EVENT_PAUSE,
            "EVENT_RESUME": EVENT_RESUME,
            "EVENT_HIT": EVENT_HIT,
            "EVENT_BOMB": EVENT_BOMB,
        },
        "invariants": build_invariants(),
        "motion": build_motion_vectors(),
        "event": build_event_vectors(),
        "handshake": build_handshake_examples(),
        "stale_sequence": build_stale_sequence_rule(),
    }

    out_path = Path(__file__).resolve().parent / "vectors.json"
    out_path.write_text(json.dumps(vectors, indent=2) + "\n")

    print(f"Wrote {len(vectors['motion'])} motion + {len(vectors['event'])} event vectors to {out_path}")
    print()
    print("=== MOTION examples (hex layout: type|slot|seq(4)|dx(4)|dy(4)|btns|reserved(5)) ===")
    for ex in vectors["motion"]:
        print(f"  {ex['name']:<22} {ex['hex_grouped']}  -> dx={ex['decoded']['dx']:>10} dy={ex['decoded']['dy']:>10}")
    print()
    print("=== EVENT examples (hex layout: type|slot|code) ===")
    for ex in vectors["event"]:
        print(f"  {ex['name']:<22} {ex['hex_grouped']}")


if __name__ == "__main__":
    main()
