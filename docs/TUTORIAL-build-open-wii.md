# Open Wii — Follow-along tutorial

**How far this goes:** one iPhone as a Wii-style knife, a Godot host on your Mac, Fruit Ninja for a single player, with haptics when you slice fruit or hit a bomb.

**How to use this:** treat each **Txx** section like a YouTube chapter. Pause after the checkpoint. When a concept feels thin, jump to the matching **Cxx** section in the companion document *Open Wii — Concepts and low-level design*. Those IDs are the same in both docs.

**Repo this describes:** `open-wii` as it exists after the 1-player + haptics loop. You can rebuild it from a blank folder, or walk the existing files in order.

---

## How the two documents fit together

| You are… | Open |
|---|---|
| Building, typing, running | This tutorial (**T00–T18**) |
| Asking *why* a byte exists, or *how* a packet is formed | Concepts (**C01–C25**) |

Every tutorial step lists **Concepts** at the top. Every concept lists **Used in**.

---

## What you will have built

```
iPhone (Swift)                         Mac (Godot 4, GDScript)
─────────────────                      ────────────────────────
PairingService  ──Bonjour browse──▶    dns-sd advertises _wiimote-host._udp
ControllerLink  ──UDP JOIN────────▶    NetworkManager binds port 43110
MotionEngine    ──60 Hz MOTION────▶    SessionManager slot 1, integrate cursor
HapticFeedback  ◀─EVENT HIT/BOMB──    Fruit Ninja player_view slice/bomb
```

A fake Python controller can drive the host before the iPhone exists. That is deliberate: prove the pipe first.

---

## Prerequisites (install once)

- macOS (Bonjour publish uses `/usr/bin/dns-sd`)
- [Godot 4.x](https://godotengine.org/download) (this project was built on 4.6)
- Xcode 15+ and an iPhone on the same Wi-Fi (Simulator has no useful IMU and weak haptics)
- Python 3.11+ (`python3` on the Mac is enough; no pip packages)
- Optional: `dns-sd` already ships with macOS

**Checkpoint T-prep.** In Terminal:

```bash
python3 --version
which dns-sd
# Godot: open the app once so `open -a Godot` works
```

Concepts: **C01**, **C11**.

---

## T00 — Mental model (watch this chapter first)

Do not start by drawing fruit. Start by deciding **who owns state**.

| Fact | Owner |
|---|---|
| Gyroscope / gravity | Phone (`MotionEngine`) |
| Latest dx, dy, sequence | Phone sends; host stores |
| Absolute cursor position | **Host only** (`PlayerInputState.pointer_pos`) |
| Which player is which | Host, from UDP `ip:port` at JOIN — **not** from the byte in the packet |
| Recenter | Host snaps cursor to viewport center |
| Haptics | Phone motor; host *tells* the phone when to fire |

The phone is a dumb sensor + haptic actuator. The host is the game.

If you reverse that (let the phone track an absolute cursor), every phone and the TV will disagree after one dropped packet.

Concepts: **C01**, **C12**, **C20**.

**Pause.** Say out loud: “deltas on the wire, integration on the host.” Then continue.

---

## T01 — Repo skeleton

**Goal.** Folders that match the three runtimes.

**Concepts:** **C01**, **C25**.

```
open-wii/
├── protocol/     # source of truth for bytes (Python)
├── host/         # Godot project
├── ios/          # Xcode app
├── tools/        # fake_controller.py
├── docs/         # these notes
└── AGENTS.md     # conventions while coding
```

Create the empty folders. Do **not** invent a packet format in three languages yet. One language first: Python.

**Checkpoint.** `ls` shows those directories.

---

## T02 — Canonical protocol in Python (do this before Godot)

**Goal.** A script that can print hex for every packet. GDScript and Swift must match this later. If they disagree, Python wins.

**Concepts:** **C03**, **C04**, **C05**, **C06**, **C07**, **C08**, **C09**, **C25**.

**File:** `protocol/gen_vectors.py`

### 2.1 Packet types (first byte)

Every datagram starts with one byte so the receiver can branch without JSON-parsing MOTION (that would be too slow and too fat at 60 Hz).

| Byte | Meaning |
|---|---|
| `0x00` | JOIN / JOIN_ACK (JSON body after the first byte) |
| `0x01` | MOTION (exactly 20 bytes) |
| `0x02` | EVENT (exactly 3 bytes) |

### 2.2 MOTION layout (big-endian)

```
Offset  Size  Field
0       1     packetType = 0x01
1       1     playerSlot     ← written, but host must not trust it
2       4     sequence       uint32
6       4     dx             int32, real value × 1000
10      4     dy             int32, real value × 1000
14      1     buttons        bitmask
15      2     bladeAngle     int16, radians × 1000 (lives in "reserved")
17      3     reserved zeros
```

Total = 20. Walk a real example in **C07**.

### 2.3 What you type (core of the encoder)

```python
import struct

def encode_motion(player_slot, sequence, dx, dy, buttons=0, blade_angle=0.0):
    dx_fp = int(round(dx * 1000))
    dy_fp = int(round(dy * 1000))
    angle_fp = max(-32768, min(32767, int(round(blade_angle * 1000))))
    reserved = struct.pack(">h3s", angle_fp, b"\x00\x00\x00")
    return struct.pack(
        ">BBIiiB5s",
        0x01,
        player_slot & 0xFF,
        sequence & 0xFFFFFFFF,
        dx_fp,
        dy_fp,
        buttons & 0xFF,
        reserved,
    )
```

`>` means big-endian. `i` is signed 32-bit. See **C04** and **C06**.

JOIN is different: `bytes([0x00]) + json.dumps(...).encode()`. EVENT is `struct.pack(">BBB", 0x02, slot, code)`.

Event codes you need by the end of this tutorial:

| Code | Name | Direction |
|---|---|---|
| 0 | RECENTER | phone → host |
| 1 | PAUSE | reserved |
| 2 | RESUME | reserved |
| 3 | HIT | host → phone (haptic) |
| 4 | BOMB | host → phone (haptic) |

### 2.4 Generate vectors

```bash
python3 protocol/gen_vectors.py
```

You should see hex lines and a new `protocol/vectors.json`. Keep that file. When you write GDScript/Swift, decode the `typical_swipe` vector by hand once (**C07**) so the layout is in your fingers, not only in a comment.

**Checkpoint T02.** `typical_swipe` decodes to dx ≈ 0.123, dy ≈ −0.456. If not, your scale or endianness is wrong — stop here.

---

## T03 — Godot project and autoloads

**Goal.** A Godot 4 project whose singletons exist before any scene.

**Concepts:** **C16**, **C24**.

1. Godot → New Project → folder `host/`. Renderer: Forward Plus or Compatibility is fine for 2D.
2. Create scripts (empty classes first):

| Autoload name | Path | Role |
|---|---|---|
| `AppState` | `autoloads/app_state.gd` | MENU / LOBBY / INGAME |
| `NetworkManager` | `autoloads/network_manager.gd` | UDP + Bonjour |
| `SessionManager` | `autoloads/session_manager.gd` | slots 1–4 |
| `GameRegistry` | `autoloads/game_registry.gd` | catalog of games |

3. Project Settings → Autoload → add them **in that order**. `NetworkManager` may read `AppState` in `_ready()`, so AppState must be first.

**Godot trap (**C16**):** autoload scripts must **not** declare `class_name AppState`. That name is already a singleton. Non-autoload scripts (`PacketEncoder`, `PacketTypes`, `PlayerInputState`) **should** use `class_name` so you never `preload` them.

**Checkpoint T03.** F5 runs a blank Main scene without errors. Output says nothing yet; that is OK.

---

## T04 — PacketTypes, encoder, decoder (GDScript)

**Goal.** `host/net/` is a clone of `gen_vectors.py`, not a reinterpretation.

**Concepts:** **C03–C08**, **C25**.

Files:

- `host/net/packet_types.gd` — constants
- `host/net/packet_encoder.gd` — `StreamPeerBuffer`, `big_endian = true`
- `host/net/packet_decoder.gd` — skip type+slot, read sequence/dx/dy

Copy the field order from T02. Decode MOTION by **not** trusting `playerSlot`: still read or skip that byte so offsets stay aligned, then throw the value away at the NetworkManager layer.

**Checkpoint T04.** In a tiny debug script (or Godot REPL if you use one), encode then decode `dx=0.123`. You must get `0.123` back. Off-by-one in `get_u8()` shows up as gigantic dx values.

---

## T05 — Bind UDP and poll

**Goal.** Host listens on `43110`.

**Concepts:** **C02**, **C14**, **C24**.

In `NetworkManager._ready()`:

```gdscript
_socket.bind(43110)   # or int(OS.get_environment("WII_HOST_PORT"))
```

In `_process`:

```gdscript
while _socket.get_available_packet_count() > 0:
    var bytes := _socket.get_packet()
    var ip := _socket.get_packet_ip()
    var port := _socket.get_packet_port()
    var endpoint_key := "%s:%d" % [ip, port]
    _dispatch(bytes, endpoint_key)
```

Godot’s High-Level Multiplayer API is the wrong tool (**C24**). You want a firehose of input, not synchronized game state.

**Checkpoint T05.** Run the host. Console: `NetworkManager: listening on UDP 43110`. From another terminal:

```bash
python3 -c "import socket; s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.sendto(b'hello',('127.0.0.1',43110))"
```

The host should see a packet (even if it ignores unknown types). If bind fails, something else owns 43110 — kill leftover `dns-sd` or Godot instances.

---

## T06 — SessionManager and PlayerInputState

**Goal.** Slot assignment and cursor math, still with no game.

**Concepts:** **C12**, **C13**, **C20**.

`SessionManager.assign_slot(endpoint_key)`:

- If this `ip:port` already has a slot, return it (reconnect / JOIN retry).
- Else take the next free slot 1–4.
- Store `_endpoint_to_slot[endpoint_key] = slot`.

`PlayerInputState`:

- `dx`, `dy` — latest packet
- `pointer_pos` — integrated on the host
- `last_sequence` — drop `seq <= last_sequence`
- `integrate(delta)`: `pointer_pos += Vector2(dx, dy) * delta`, clamp to viewport
- `recenter()`: `pointer_pos = viewport_center`

**Checkpoint T06.** Unit-test in your head: two packets, seq 1 then seq 1 again. Second packet discarded (**C13**).

---

## T07 — JOIN handshake + PIN

**Goal.** A controller cannot stream until the host has bound its endpoint.

**Concepts:** **C09**, **C10**, **C12**.

Controller → host (JSON after `0x00`):

```json
{"type":"JOIN","deviceName":"Alex's iPhone","pin":"4821","protocolVersion":1}
```

Host checks:

1. `AppState` is MENU or LOBBY (not INGAME)
2. JSON type is JOIN
3. PIN matches the advertised PIN
4. A slot is free

Then **bind endpoint → slot**, reset `last_sequence` to 0 (retries restart seq at 1), and send JOIN_ACK the same way (prefix `0x00` + JSON):

```json
{"type":"JOIN_ACK","playerSlot":1,"sessionId":"a1b2c3","tickHz":60}
```

PIN mismatch: **send nothing**. The phone retries, then times out. That is simpler than a JOIN_NAK, and it avoids helping a neighbor brute-force.

**Checkpoint T07.** You can postpone the phone. Use T09’s fake controller. Host log: `JOIN_ACK slot=1 → 127.0.0.1:xxxxx`.

---

## T08 — Bonjour advertising (macOS)

**Goal.** The phone can find the host without typing an IP.

**Concepts:** **C11**.

Godot cannot publish mDNS itself in v1. Shell out:

```gdscript
OS.create_process("/usr/bin/dns-sd", [
    "-R", "Wii Host", "_wiimote-host._udp", "local",
    str(port),
    "pin=%s" % pin,
    "players=%d/4" % count,
])
```

Use `create_process`, never `OS.execute` — `dns-sd -R` never exits; `execute` would freeze the game.

Advertise on MENU and LOBBY. **Stop** on INGAME so nobody joins mid-round.

**Checkpoint T08.** While the host is on the menu:

```bash
dns-sd -B _wiimote-host._udp
```

You should see `Wii Host`. Then:

```bash
dns-sd -L "Wii Host" _wiimote-host._udp
```

TXT should include `pin=` and `players=`.

**Trap:** a leftover `dns-sd -R "Wii Host Test"` from an earlier experiment will show a second PIN. Kill extras with Activity Monitor or `kill`. The phone will happily JOIN the wrong advertiser.

---

## T09 — Fake controller (prove the pipe)

**Goal.** Move a cursor on the host with the keyboard, no iPhone.

**Concepts:** **C02**, **C07**, **C10**, **C20**.

**File:** `tools/fake_controller.py` — import `encode_join` / `encode_motion` from `protocol/gen_vectors.py` so you cannot drift.

Loop:

1. Send JOIN every 250 ms until you get JOIN_ACK (or 4 tries)
2. Every 1/60 s send MOTION with WASD deltas
3. Optional: R sends EVENT recenter

```bash
python3 tools/fake_controller.py
# or
WII_HOST_PORT=43111 python3 tools/fake_controller.py
```

**Checkpoint T09.** Host debug overlay (or a ColorRect following `pointer_pos`) moves. This is the “latency probe” from the original HLD. Do not start Fruit Ninja until this feels like an air mouse.

---

## T10 — AppState, menu, lobby, in-game

**Goal.** Screens that match the host state machine.

**Concepts:** **C16**.

```
[MainMenu] → game selected → [Lobby]
[Lobby] → Start (min players) → [InGame]
[InGame] → Back / round end → [Lobby]
```

`AppState.is_joinable()` is true only for MENU and LOBBY. `NetworkManager` rejects JOIN otherwise.

Lobby shows PIN (from `NetworkManager.current_pin()`) in huge type. You will read that PIN on the phone.

**Checkpoint T10.** PIN on the lobby matches `dns-sd -L` TXT. Start is disabled at 0 players; enabled at 1.

---

## T11 — iOS project and Info.plist (the silent-failure chapter)

**Goal.** An app that is *allowed* to see Bonjour.

**Concepts:** **C11**, **C17**.

New Xcode iOS App, SwiftUI, bundle whatever you like. Minimum iOS 17 is fine.

`Info.plist` **must** contain:

```xml
<key>NSLocalNetworkUsageDescription</key>
<string>Open Wii uses your local network to discover the game host and stream motion data over LAN.</string>
<key>NSMotionUsageDescription</key>
<string>Open Wii reads the gyroscope to translate phone tilts into motion deltas for the game host.</string>
<key>NSBonjourServices</key>
<array>
    <string>_wiimote-host._udp</string>
</array>
```

If `NSBonjourServices` is missing or says `_tcp` instead of `_udp`, `NWBrowser` returns **zero hosts and no error**. You will waste an evening. This is **C11**.

On first launch, iOS will show “Local Network” permission. Accept it.

**Checkpoint T11.** App launches on a physical iPhone. Settings → Privacy → Local Network lists Open Wii.

---

## T12 — Swift PacketCodec

**Goal.** Byte-identical MOTION/EVENT/JOIN to Python.

**Concepts:** **C04–C09**, **C25**.

`PacketCodec.encodeMotion` appends big-endian `UInt32` / `Int32` / `Int16` the same way `struct.pack(">BBIiiB5s")` does. JOIN: `Data([0x00]) + utf8 JSON`. EVENT: three bytes.

Do not use `Float` on the wire.

**Checkpoint T12.** Encode the T02 `typical_swipe` inputs in Swift (unit test or a `print` of `.hex`). The hex must equal `vectors.json`. If it differs at bytes 6–13, endianness or Int vs UInt is wrong.

---

## T13 — PairingService: browse with TXT

**Goal.** A host list that shows the real PIN.

**Concepts:** **C11**.

```swift
NWBrowser(
    for: .bonjourWithTXTRecord(type: "_wiimote-host._udp", domain: nil),
    using: params
)
```

`.bonjour` (without TXT) discovers the name but **not** `pin=` / `players=`. The UI would show `----` and JOIN would fail.

Parse TXT `pin` and `players` (`N/4`). Show them in a SwiftUI list. User taps a host, then Connect.

**Checkpoint T13.** Phone list shows `Wii Host` and the same PIN as the Godot lobby. If PIN is empty, you used the wrong browser descriptor.

---

## T14 — ControllerLink: JOIN retries and 60 Hz send

**Goal.** Connected UDP from phone to host, then a motion timer.

**Concepts:** **C02**, **C10**, **C14**, **C15**.

Implementation notes that match this repo:

1. `NWConnection` to the Bonjour endpoint, **UDP**, force **IPv4** (`NWProtocolIP.Options.version = .v4`). Mixed IPv6 endpoint strings break Godot’s `"ip:port"` split if you split on every colon (**C15**). Host-side parse uses `rfind(":")`.
2. On `.ready`, start `receiveMessage` loop **and keep it running after JOIN_ACK**. Haptics later depend on this.
3. Send JOIN, retry every 250 ms, 4 sends total, then fail.
4. On JOIN_ACK: store `playerSlot`, start a `DispatchSourceTimer` at `tickHz` (60). Each tick: increment sequence, pack latest dx/dy, `send`.
5. Motion samples arrive on a background queue into a lock (`OSAllocatedUnfairLock`). The timer only reads the latest sample — **decouple 100 Hz IMU from 60 Hz UDP** (**C17**).

**Checkpoint T14.** After Connect, Godot prints JOIN_ACK. Phone UI can still be debug (slot, seq). Fake motion of zeros is OK; you should see packets in host logs if you print them.

---

## T15 — MotionEngine: knife, not air-mouse yaw

**Goal.** dx/dy that feel like a blade tip, not like tilting a laser pointer.

**Concepts:** **C17**, **C18**, **C19**.

Hold (right-handed): screen faces left, **bottom long edge is the blade**, toward the floor.

Core Motion:

- `startDeviceMotionUpdates(using: .xArbitraryCorrectedZVertical)` — fused gravity + gyro (**C17**)
- 100 Hz on a private `OperationQueue`

Knife model (see **C18** for the derivation):

1. Blade normal from `sign(gravity.x)` along phone X
2. Point on the blade `r`
3. Linear velocity `v = ω × r`
4. Build a TV-plane basis (`up` from −gravity, `forward` along the long edge, `right` = up × forward)
5. `dx = −dot(v, right)`, `dy = −dot(v, up)`
6. EMA smoothing, dead zone, flick boost, then × sensitivity (~10000)

`onSample` writes into `ControllerLink.noteMotion`. Do not hop to the main thread for every sample.

**Checkpoint T15.** Host cursor (or a dot) moves when you swing the bottom edge, not when you only twist the phone in place like a Wiimote IR pointer. Recenter button sends EVENT 0; cursor jumps to center. If left/right is inverted, you are at the `dx = −dot` sign — flip one sign, not both.

---

## T16 — Fruit Ninja, one player

**Goal.** A round you can actually play.

**Concepts:** **C20**, **C21**, **C22**.

Pieces:

1. `GameModule` + `GameRegistry` so later games are one extra file
2. `SplitScreen.mount(scene, slots)` — even for **one** slot, use a `SubViewport` with its own `World2D` (**C21**). Multiplayer later is the same function with more slots; you are not testing that yet
3. `player_view.gd`:
   - each frame: `state.integrate(delta)`, put reticle at `pointer_pos`
   - spawn fruit on a timer with gravity, apex near the top of the viewport
   - **always-on slice**: if `|pos − prev| / delta >= MIN_SLICE_SPEED`, test the segment against fruit radii
   - short trail (visual only; collision is prev→current, not the whole ribbon)

Round timer lives on `in_game_screen.gd` (60 s). Play again remounts.

**Checkpoint T16.** One phone, one full-screen viewport, fruit you can cut. Ignore 2–4 player layout.

---

## T17 — Bombs, combos, play again

**Goal.** A match that has failure and streak, still 1P.

**Concepts:** **C22**.

- ~16% of spawns are bombs (`is_bomb`)
- Slice fruit: combo++ if within 0.85 s, score += combo
- Slice bomb: combo = 0, score − 10, red flash
- End panel: score + Play again + Lobby

Keep the on-screen knife graphic **off**. A colored dot + short trail is enough. A 3D knife sprite fighting the blade-angle packet is a polish trap.

**Checkpoint T17.** You can bomb yourself, combo three fruit, finish a minute, play again without reconnecting the phone.

---

## T18 — Haptics (host talks back)

**Goal.** The phone is no longer send-only.

**Concepts:** **C14**, **C23**.

1. On fruit slice, host: `NetworkManager.send_player_event(slot, EVENT_HIT)`
2. On bomb: `EVENT_BOMB`
3. `get_endpoint_for_slot` → `set_dest_address` → 3-byte EVENT
4. Phone `handleDatagram` in `.streaming` decodes EVENT
5. `UIImpactFeedbackGenerator(.medium)` on HIT, `UINotificationFeedbackGenerator(.error)` on BOMB
6. Replace the debug dx/dy screen with a full-screen player color, Recenter, Disconnect

Rebuild the iOS app. Restart Godot (script changes). Play on device.

**Checkpoint T18.** Slice → tap in the hand. Bomb → error buzz. Recenter still works. Disconnect returns to the host list.

This is the end of the follow-along. Multiplayer split-screen, dropouts, and audio are later chapters — not this document.

---

## Suggested “episode” pacing

If you rebuild this like a course:

| Episode | Steps | You ship |
|---|---|---|
| 1 | T00–T02 | hex packets on stdout |
| 2 | T03–T09 | fake controller moves a dot |
| 3 | T10–T14 | phone JOINs, zeros stream |
| 4 | T15 | knife tracking |
| 5 | T16–T18 | playable 1P + haptics |

---

## Bugs you will hit (and which concept explains them)

| Symptom | Likely cause | Concept |
|---|---|---|
| Browser finds nothing | Missing `NSBonjourServices` or `_tcp` vs `_udp` | C11 |
| Hosts found, PIN `----` | `NWBrowser` without `.bonjourWithTXTRecord` | C11 |
| JOIN never ACKs | Wrong PIN, leftover `dns-sd`, or not MENU/LOBBY | C10, C11 |
| ACK sent, phone ignores it | IPv6 `ip:port` split wrong | C15 |
| Cursor jumps to another player | Trusted `playerSlot` byte | C12 |
| Cursor teleports / stutters | Applying stale seq, or integrating on the phone | C13, C20 |
| Huge dx values | Little-endian buffer or skipped a byte | C04, C07 |
| Haptics never fire | Receive loop stopped after JOIN_ACK | C23 |
| Godot parse error “hides an autoload” | `class_name` on an autoload script | C16 |

---

## Files map (when you are reading the real repo)

| Step | Look at |
|---|---|
| T02 | `protocol/gen_vectors.py`, `protocol/vectors.json` |
| T04 | `host/net/packet_*.gd` |
| T05–T08 | `host/autoloads/network_manager.gd` |
| T06 | `host/autoloads/session_manager.gd`, `host/net/player_input_state.gd` |
| T09 | `tools/fake_controller.py` |
| T10 | `host/autoloads/app_state.gd`, `host/ui/*_screen.gd` |
| T11 | `ios/OpenWiiController/Info.plist` |
| T12 | `ios/OpenWiiController/PacketCodec.swift` |
| T13 | `PairingService.swift` |
| T14 | `ControllerLink.swift` |
| T15 | `MotionEngine.swift` |
| T16–T17 | `host/games/fruit_ninja/player_view.gd`, `split_screen.gd` |
| T18 | `HapticFeedback.swift`, `send_player_event` in `network_manager.gd` |
