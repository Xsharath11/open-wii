# AGENTS.md — conventions for code sessions in open-wii

This file is the source of truth for stack, conventions, and the wire protocol. Read this before editing anything.

## Stack (locked, do not change without HLD update)

| Layer | Choice | Why |
|---|---|---|
| Controller app | iOS native, Swift 5.9+, SwiftUI for pairing/settings, UIKit-free otherwise | Per HLD §1.3 |
| Motion capture | Core Motion (`CMMotionManager.deviceMotion`), fused attitude + rotationRate | Per HLD §2.2 |
| Controller networking | `Network.framework` (`NWConnection` UDP, `NWBrowser`/`NWListener` Bonjour) | Per HLD §2.3, §2.4 |
| Host engine | Godot 4.x, **GDScript only** | Per HLD §1.3 + user decision |
| Host networking | Godot's `PacketPeerUDP` (NOT High-Level Multiplayer API — we want raw asymmetric input streaming, not peer-symmetric game state sync) | Per HLD §1.3 |
| Discovery | Bonjour/mDNS, `_wiimote-host._udp` | Per HLD §1.3 |
| Physics | Godot 2D (`RigidBody2D`, `Area2D`) | Per HLD §1.3 |
| Split screen | `SubViewport` + `SubViewportContainer` per player, one `Camera2D` each | Per HLD §1.3 |

Out of scope for v1: Android controller, WebRTC signaling server.

## Repo layout

```
host/       Godot project (see "Godot conventions" below)
ios/        Xcode project (Phase 2)
protocol/   Wire spec docs + canonical test vectors
tools/      Dev helpers (fake controller for testing host without iOS)
```

## Wire protocol (canonical, byte-level)

All multi-byte integers are **big-endian** on the wire.

### Discovery
- Host advertises `_wiimote-host._udp` on local network.
- TXT record: `pin=XXXX` (4-digit), `players=N/4`.
- iOS needs `NSLocalNetworkUsageDescription` + `NSBonjourServices` in `Info.plist` (otherwise `NWBrowser` silently returns nothing — see HLD §2.3).

### JOIN handshake (JSON over UDP, reliable via retry)

Controller → Host:
```json
{ "type": "JOIN", "deviceName": "...", "pin": "4821", "protocolVersion": 1 }
```

Host → Controller:
```json
{ "type": "JOIN_ACK", "playerSlot": 2, "sessionId": "a1b2c3", "tickHz": 60 }
```

Controller retries every 250ms, up to 3x, until `JOIN_ACK` or timeout.

### MOTION packet (binary, 20 bytes, 60Hz, unreliable, fire-and-forget)

| Offset | Bytes | Field | Type | Notes |
|---|---|---|---|---|
| 0 | 1 | packetType | uint8 | `0x01` = MOTION |
| 1 | 1 | playerSlot | uint8 | See security note below — **NOT trusted from packet body** |
| 2 | 4 | sequence | uint32 | Monotonic; host drops stale (`seq <= last_seq`) |
| 6 | 4 | dx | int32 | Fixed-point ×1000 (i.e. real dx of 0.123 → 123) |
| 10 | 4 | dy | int32 | Fixed-point ×1000, sign convention: dy = -motion.rotationRate.x |
| 14 | 1 | buttons | uint8 | Bitmask (bit 0 = trigger, etc) |
| 15 | 5 | reserved | — | Zero on send, ignored on receive |

Fixed-point ints (not floats) keep the packet compact and dodge cross-platform float endianness ambiguity.

### EVENT packet (binary, 3 bytes, reliable-ish, rare)

| Offset | Bytes | Field | Notes |
|---|---|---|---|
| 0 | 1 | packetType | `0x02` = EVENT |
| 1 | 1 | playerSlot | Same caveat — trust endpoint, not body |
| 2 | 1 | eventCode | 0 = recenter, 1 = pause, 2 = resume |

Idempotent handling by sequence/event idempotency — tolerable to occasionally duplicate-and-ignore; no full reliable-delivery machinery.

### Security invariants (DO NOT BREAK)

1. **`playerSlot` is derived from the sender's UDP endpoint (`ip:port`), bound once at JOIN. Never trust the `playerSlot` byte in the packet body.** A malformed or spoofed packet must not be able to write into another player's input state. (HLD §3.2)
2. **Recentering is entirely host-side.** The controller never held an absolute reference in relative/"air mouse" mode, so there's nothing to reset on the phone — host snaps `pointer_pos` back to `viewport_center` on receiving EVENT(0). (HLD §2.2, §3.2)
3. **Stale packets dropped by sequence number** — only the newest state matters, no need for reliable delivery on MOTION.

## Top-level app state machine (host)

```
[MainMenu] → (game selected) → [Lobby]
[Lobby] → (min players joined + Start pressed) → [InGame]
[InGame] → (round ends / host presses Back) → [Lobby]
[Lobby] → (back) → [MainMenu]
```

`AppState` is an autoload; `NetworkManager` only accepts new JOINs while `AppState.current` ∈ {MENU, LOBBY}. Joins mid-game are rejected.

## Godot conventions

- **GDScript only.** No C# scripts.
- **Typed GDScript everywhere.** Function signatures have return types (`-> void`, `-> int`, `-> PackedByteArray`). Variables have type hints.
- **snake_case** for files, functions, variables. **PascalCase** for class names and autoload node names.
- **Autoloads** (registered in `project.godot` → `autoload` section, in this order):
  - `AppState` — top-level screen machine (MENU/LOBBY/INGAME)
  - `NetworkManager` — UDP socket, Bonjour advertise, packet dispatch
  - `SessionManager` — player slots, per-player `PlayerInputState`
  - `GameRegistry` — available games catalog
- **`class_name X`** on every non-trivial script so other scripts can use `X.new()` instead of `preload(...)`. **Exception: autoload scripts do not need `class_name`** — their autoload name is already a global identifier, and declaring `class_name` here causes a parse error ("hides an autoload singleton").
- **No comments** unless they explain something not obvious from the code (HLD reference, security invariant, etc). Do NOT narrate what code does.
- **Wire protocol code lives in `host/net/`** and is reused — never reimplement byte packing inline elsewhere.

## Test commands

```bash
# Regenerate canonical protocol test vectors
python3 protocol/gen_vectors.py

# Run fake controller to drive a cursor in the host
python3 tools/fake_controller.py

# Override host port (must match what NetworkManager binds)
WII_HOST_PORT=43111 python3 tools/fake_controller.py
```

## Things explicitly out of scope for v1

- Android controller app (Kotlin) — protocol is designed so it can be added without host changes.
- WebRTC / off-LAN play / signaling server.
- Host on Windows/Android — `dns-sd` shell-out is macOS-only; a different mDNS mechanism will be needed. (HLD §8 open risk)
- Visual polish / asset pipeline for the fruit-ninja game itself. (HLD §8 open)
