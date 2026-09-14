#!/usr/bin/env python3
"""Fake iPhone controller — drives the Godot host from the terminal.

Lets us validate the full wire protocol and integration loop without an iOS
build. Sends JOIN, waits for ACK, then streams synthetic MOTION packets at 60Hz.

Usage:
    python3 tools/fake_controller.py [--host 127.0.0.1] [--port 43110] [--pin 1234]
    python3 tools/fake_controller.py --pattern still --recenter-every 5

Patterns:
    circular  (default) — cursor traces a circle in the player's viewport.
                          Best for visualizing "is the cursor moving?"
    sweep               — horizontal oscillation. Best for latency probing.
    still               — dx=dy=0. Best for dead-zone / drift tests.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import socket
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "protocol"))
from gen_vectors import (  # noqa: E402  (import after sys.path tweak)
    EVENT_RECENTER,
    PACKET_TYPE_JOIN,
    encode_event,
    encode_join,
    encode_motion,
)

DEFAULT_PORT = 43110
TICK_HZ = 60
TICK_DT = 1.0 / TICK_HZ


def synth(pattern: str, t: float, viewport: tuple[int, int]) -> tuple[float, float]:
    if pattern == "still":
        return 0.0, 0.0
    if pattern == "sweep":
        freq = 0.5
        amplitude = 200.0
        return amplitude * math.cos(2 * math.pi * freq * t), 0.0
    if pattern == "circular":
        w = 2 * math.pi * 0.5
        r = 200.0
        return -r * w * math.sin(w * t), r * w * math.cos(w * t)
    return 0.0, 0.0


def wait_for_ack(sock: socket.socket, timeout: float) -> dict | None:
    sock.settimeout(timeout)
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            data, addr = sock.recvfrom(4096)
        except socket.timeout:
            continue
        if not data or data[0] != PACKET_TYPE_JOIN:
            continue
        try:
            msg = json.loads(data[1:].decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            continue
        if isinstance(msg, dict) and msg.get("type") == "JOIN_ACK":
            msg["_addr"] = addr
            return msg
    return None


def main() -> int:
    ap = argparse.ArgumentParser(
        description="Fake iPhone controller — drives the Godot host from the terminal.",
        epilog=(
            "Patterns:\n"
            "  circular  (default) — cursor traces a circle in the player's viewport.\n"
            "  sweep               — horizontal oscillation. Best for latency probing.\n"
            "  still               — dx=dy=0. Best for dead-zone / drift tests."
        ),
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    ap.add_argument("--host", default="127.0.0.1", help="Host IP (default 127.0.0.1)")
    ap.add_argument(
        "--port",
        type=int,
        default=None,
        help="Host UDP port (env WII_HOST_PORT or default 43110)",
    )
    ap.add_argument("--pin", default=None, help="Session PIN (prompts if not given)")
    ap.add_argument("--device", default="Fake Controller", help="deviceName in JOIN")
    ap.add_argument(
        "--pattern",
        choices=["circular", "sweep", "still"],
        default="circular",
        help="Motion pattern (default: circular)",
    )
    ap.add_argument(
        "--recenter-every",
        type=float,
        default=0.0,
        help="Send EVENT recenter every N seconds (0 = never)",
    )
    ap.add_argument(
        "--max-seconds",
        type=float,
        default=0.0,
        help="Stop after N seconds (0 = run until Ctrl-C)",
    )
    args = ap.parse_args()

    port = args.port or int(os.environ.get("WII_HOST_PORT", DEFAULT_PORT))
    pin = args.pin or input("Enter host PIN: ").strip()

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)

    join_payload = {
        "type": "JOIN",
        "deviceName": args.device,
        "pin": pin,
        "protocolVersion": 1,
    }
    sock.sendto(encode_join(join_payload), (args.host, port))
    print(f"[+] JOIN sent to {args.host}:{port} (device='{args.device}', pin={pin})")

    ack = wait_for_ack(sock, timeout=2.0)
    if ack is None:
        print("[-] no JOIN_ACK in 2s — bad PIN, host not in MENU/LOBBY, or wrong port.")
        return 1
    slot = ack["playerSlot"]
    tick_hz = ack.get("tickHz", TICK_HZ)
    print(
        f"[+] JOIN_ACK from {ack['_addr']}: slot={slot} tickHz={tick_hz} "
        f"sessionId={ack.get('sessionId')}"
    )

    sock.settimeout(0.0)
    seq = 0
    start = time.monotonic()
    last_recenter = start
    try:
        while True:
            loop_start = time.monotonic()
            t = loop_start - start
            dx, dy = synth(args.pattern, t, (0, 0))
            seq += 1
            pkt = encode_motion(slot, seq, dx, dy, 0)
            sock.sendto(pkt, (args.host, port))

            if args.recenter_every > 0 and (loop_start - last_recenter) >= args.recenter_every:
                sock.sendto(encode_event(slot, EVENT_RECENTER), (args.host, port))
                last_recenter = loop_start
                print(f"  [t={t:6.1f}s] EVENT recenter sent")

            if seq % tick_hz == 0:
                print(f"  [t={t:6.1f}s] sent {seq:5d} packets  (latest dx={dx:+.3f} dy={dy:+.3f})")

            if args.max_seconds > 0 and t >= args.max_seconds:
                print(f"[!] reached --max-seconds={args.max_seconds}, stopping")
                break

            elapsed = time.monotonic() - loop_start
            sleep_for = TICK_DT - elapsed
            if sleep_for > 0:
                time.sleep(sleep_for)
    except KeyboardInterrupt:
        print(f"\n[!] stopped after {seq} packets")

    return 0


if __name__ == "__main__":
    sys.exit(main())
