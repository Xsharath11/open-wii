# Open Wii — Concepts and low-level design

Companion to **Open Wii — Follow-along tutorial**. Each section is a **Cxx** idea. **Used in** points at tutorial steps **Txx**. Read this when a tutorial checkpoint fails, or when you want the *why* behind a byte.

This is not a rewrite of the original HLD. It describes **what the repo actually does** at the 1-player + haptics milestone, including places the HLD was refined (knife kinematics, blade angle in reserved bytes, host→phone EVENT).

---

## Map: tutorial step → concepts

| Tutorial | Concepts |
|---|---|
| T00 Mental model | C01, C12, C20 |
| T01 Skeleton | C01, C25 |
| T02 Python protocol | C03, C04, C05, C06, C07, C08, C09, C25 |
| T03 Godot autoloads | C16, C24 |
| T04 GDScript codec | C03–C08, C25 |
| T05 UDP bind | C02, C14, C24 |
| T06 Slots + cursor | C12, C13, C20 |
| T07 JOIN | C09, C10, C12 |
| T08 Bonjour | C11 |
| T09 Fake controller | C02, C07, C10, C20 |
| T10 AppState | C16 |
| T11 Info.plist | C11, C17 |
| T12 Swift codec | C04–C09, C25 |
| T13 Browse TXT | C11 |
| T14 ControllerLink | C02, C10, C14, C15 |
| T15 Knife motion | C17, C18, C19 |
| T16 Fruit Ninja | C20, C21, C22 |
| T17 Bombs/combos | C22 |
| T18 Haptics | C14, C23 |

---

## C01 — Two processes, one authority

**Used in:** T00, T01.

A Wii is not “the remote running the game.” The console owns the world; the remote is a sensor. Open Wii copies that split:

- **Controller process** (iOS): IMU → compact packets → haptic motor.
- **Host process** (Godot): LAN, players, physics, pixels.

Consequences you will feel while building:

1. You can replace the phone with `tools/fake_controller.py` and the host does not care.
2. You can add Android later **without** changing Fruit Ninja, as long as packets match `gen_vectors.py`.
3. If the phone computed `pointer_pos` and sent x/y in screen pixels, every phone resolution and every dropped datagram would desync the TV.

Authority for game-relevant state stays on the host. That is the whole architecture.

---

## C02 — Why UDP, and why 60 Hz

**Used in:** T05, T09, T14.

TCP gives you a reliable ordered byte stream. That sounds friendly. For a 60 Hz pointer it is the wrong contract:

- A lost MOTION packet is already **stale** by the next one. Retransmitting it is worse than dropping it.
- TCP head-of-line blocking: one lost packet delays every packet behind it. The cursor would hitch.

UDP is a datagram: you send 20 bytes, the network delivers 20 bytes or nothing. No connection handshake at the transport layer (you still JOIN at the *application* layer — C09).

**Rate:** Core Motion can run at 100 Hz (T15). The host physics tick and the TV are ~60 Hz. Sending 100 UDP packets/s wastes radio and still looks like 60. `ControllerLink` samples IMU continuously but **emits** on a 60 Hz timer (`tickHz` from JOIN_ACK). Latest sample wins; intermediate IMU samples only improve the filter (C19).

Bandwidth sanity check: 20 bytes × 60 Hz × 4 players ≈ 4.8 KB/s plus UDP/IP headers. Trivial on LAN. The hard part is **latency and jitter**, not throughput.

---

## C03 — The first byte is a discriminator

**Used in:** T02, T04, T12.

All three packet families share one UDP port. The receiver looks at `bytes[0]`:

```
0x00  JOIN family (variable length JSON)
0x01  MOTION     (length must be 20)
0x02  EVENT      (length must be 3)
```

This is a tagged union on the wire. You do **not** start MOTION with `{` because:

- JSON at 60 Hz is larger, slower to parse in GDScript, and easy to desync field names across languages.
- A binary length check (`== 20`) rejects garbage in one comparison.

JOIN stays JSON because it is rare, needs strings (device name, PIN, session id), and you already have a JSON parser on both sides.

`PacketDecoder.packet_type()` is literally `return bytes[0]`. Everything else is a `match`.

---

## C04 — Big-endian (network byte order)

**Used in:** T02, T04, T12.

A 32-bit integer `0x0000007B` (123) occupies four bytes. Two conventions:

| Order | Bytes on the wire |
|---|---|
| Big-endian (this project) | `00 00 00 7B` |
| Little-endian (x86/Apple Silicon CPUs) | `7B 00 00 00` |

Internet protocols historically use big-endian (“network byte order”). We follow that so Python `struct.pack(">i")`, Godot `StreamPeerBuffer.big_endian = true`, and Swift `value.bigEndian` all agree.

If Swift appends native `Int32` without swapping, Godot will read a huge or tiny dx. Symptom: cursor explodes to the corner on a tiny tilt.

**Rule:** never put a host-endian integer on the wire. Never put an IEEE-754 float on the wire either — see C05.

---

## C05 — Fixed-point, not float

**Used in:** T02, T04, T12.

MOTION stores dx/dy as `int32(round(real * 1000))`.

Example: real dx = `0.123` → `123` → bytes `00 00 00 7B`.

Decode: `123 / 1000.0 = 0.123`.

Why not `float32`?

1. Float endianness and denormals are a cross-language footgun.
2. You do not need 23 bits of mantissa for a pointer delta.
3. The value is exact in the test vectors — `vectors.json` can say `"dx": 0.123` and the hex is stable.

Scale 1000 ⇒ resolution 0.001 (in whatever units `MotionEngine` emits after sensitivity). Range of int32 is about ±2.1e6 in those units, which is far beyond a sane swipe (`max_positive_delta` in the vectors is a boundary test, not gameplay).

`bladeAngle` uses the same scale in an **int16** (±32.767 rad), plenty for `atan2`.

---

## C06 — How a packet is formed (three languages, one layout)

**Used in:** T02, T04, T12.

Python (`protocol/gen_vectors.py`):

```text
struct.pack(">BBIiiB5s", type, slot, seq, dx_fp, dy_fp, buttons, reserved5)
```

Format string decoded:

| Char | Meaning |
|---|---|
| `>` | big-endian |
| `B` | uint8 |
| `I` | uint32 |
| `i` | int32 |
| `5s` | 5 raw bytes (we stuff int16 angle + 3 zeros into this) |

Godot:

```text
StreamPeerBuffer, big_endian = true
put_u8, put_u8, put_u32, put_32, put_32, put_u8, put_16, put_u8 × 3
```

Swift: `Data.append` of single bytes, plus:

```swift
var big = value.bigEndian
withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
```

**Canonical rule (from `protocol/README.md`):** change Python first, run `gen_vectors.py`, then make GDScript and Swift match `vectors.json`. Three implementations is **C25**.

---

## C07 — MOTION walkthrough (hex on the table)

**Used in:** T02, T09, T12.

Take `typical_swipe` from `vectors.json`:

Inputs: slot=1, seq=1, dx=0.123, dy=−0.456, buttons=0, bladeAngle=0.

Fixed-point: dx_fp = 123 = `0x7B`. dy_fp = round(−0.456×1000) = −456 = `0xFFFFFE38` in 32-bit two’s complement.

Grouped hex (4-byte clumps as the generator prints):

```
01 01 00000001  0000007b  fffffe38  00 00000000
│  │  └── seq   └── dx     └── dy    │  └── reserved (angle 0 + pad)
│  └── playerSlot (cosmetic on host)
└── MOTION
```

**Exercise:** decode `negative_dx_dy` in the JSON without looking at `"decoded"`. If you cannot, you are not ready to write `PacketDecoder`.

Host path after UDP receive (`network_manager.gd`):

1. `packet_type` → MOTION
2. `slot = SessionManager.get_slot_for_endpoint(ip:port)` — **ignore body slot**
3. `decode_motion` → sequence, dx, dy, buttons, blade_angle
4. if `sequence <= last_sequence`: return (C13)
5. write fields into `PlayerInputState`
6. game reads `pointer_pos` later (C20)

The phone **does** fill `playerSlot` in the body so a packet dump is human-readable. Trusting it would be a cheat/grief bug (C12).

---

## C08 — Reserved bytes and overlaying bladeAngle

**Used in:** T02, T04.

The original HLD reserved 5 bytes at offset 15 “zero on send, ignored on receive.” The implementation reused the first two as `int16` milliradians of blade angle, leaving 3 zeros.

That is a compatible overlay: an old decoder that skipped 5 bytes still works; a new decoder reads `get_16()` then ignores 3. Always keep total length 20 so `assert(bytes.size() == 20)` stays a valid firewall.

When you add a field later, prefer reserved overlay over changing size. Size changes require a `protocolVersion` bump on JOIN (C09).

---

## C09 — JSON JOIN on the same socket

**Used in:** T02, T07, T12.

JOIN is not a second port and not TCP. Same `PacketPeerUDP` / `NWConnection`.

On the wire:

```
[0x00] + '{"type":"JOIN","deviceName":"...","pin":"4821","protocolVersion":1}'
```

`encode_join` uses compact JSON (`separators=(",", ":")` in Python). Godot `JSON.stringify` may emit spaces; `JSON.parse_string` does not care. Swift builds JSON manually with encoded strings so device names with quotes stay valid.

JOIN_ACK is the **same packet type 0x00** with `"type":"JOIN_ACK"`. The discriminator inside JSON is the `type` field; the discriminator outside is still `0x00`. A MOTION parser must not JSON-parse these, and a JOIN parser must ignore `0x01`.

`protocolVersion: 1` is a trapdoor: a v2 host can reject v1 phones without guessing from packet length.

---

## C10 — Reliability without TCP

**Used in:** T07, T09, T14.

UDP will drop JOIN. You still need JOIN_ACK before streaming.

Pattern: **application-level retry**.

- Phone sends JOIN up to 4 times, 250 ms apart (AGENTS.md: initial + 3 retries).
- Host is idempotent: same `endpoint_key` → same slot (`assign_slot`).
- Host **resets `last_sequence` to 0** on re-JOIN because the phone restarts seq at 1. Otherwise seq 1 looks stale against leftover 5000.

This is at-least-once send, at-most-one slot. Duplicate JOIN_ACKs are fine; the phone ignores them once `phase == .streaming`.

MOTION is **not** retried. EVENT recenter is “reliable-ish”: send once, duplicate recenter is harmless (idempotent snap to center). HIT/BOMB duplicates might double-click the Taptic Engine; that is acceptable.

There is no ACK for MOTION. There is no NAK for bad PIN (C07 tutorial). Silence + timeout is the protocol.

---

## C11 — Bonjour / mDNS and silent iOS failure

**Used in:** T08, T11, T13.

mDNS: devices multicast DNS-like records on `224.0.0.251:5353`. A service type `_wiimote-host._udp` means “UDP service named wiimote-host.” The `_udp` vs `_tcp` suffix is **part of the name**. They do not interoperate.

**Host publish (macOS):** `dns-sd -R <name> <type> local <port> key=value ...`

TXT keys in this project: `pin=XXXX`, `players=N/4`. When roster changes, Godot kills and restarts `dns-sd` so TXT updates (mDNS TXT is not edited in place with this shell-out approach).

**Why `OS.create_process`:** `dns-sd -R` is a long-lived advertiser. `OS.execute` waits for exit → freeze.

**iOS browse:** `NWBrowser`. Two descriptors:

| Descriptor | Name | TXT (`pin`) |
|---|---|---|
| `.bonjour` | yes | **no** |
| `.bonjourWithTXTRecord` | yes | yes |

Without TXT you type the PIN by hand or JOIN with `"----"` and fail.

**Info.plist:**

- `NSLocalNetworkUsageDescription` — system dialog
- `NSBonjourServices` = `["_wiimote-host._udp"]`

Apple will **not** deliver browse results without the Bonjour services array. No error. Empty list. Pair this with Local Network permission denied and you get the same symptom — check both.

**Multiple advertisers:** every `dns-sd -R` is a host. A leftover “Wii Host Test” with PIN 4821 will steal JOINs from the Godot PIN. `dns-sd -B _wiimote-host._udp` is your truth.

---

## C12 — Trust the UDP endpoint, not playerSlot

**Used in:** T00, T06, T07.

At JOIN the host stores:

```
_endpoint_to_slot["192.168.1.14:54123"] = 1
```

Every later MOTION/EVENT:

```
slot = get_slot_for_endpoint(get_packet_ip() + ":" + get_packet_port())
if slot == 0: ignore
```

The body still contains `playerSlot` so dumps are readable. A modified phone sending `playerSlot=2` cannot move player 2 unless it also spoofs player 2’s **source port**, which LAN NAT/stack makes awkward and is out of v1 threat model anyway. The invariant is still: **never write `players[body.slot]`**.

NAT note: phones on the same LAN usually have distinct `ip:port`. If two JOINs somehow share a key, they share a slot — that is also why IPv6 parsing must not collapse addresses (C15).

---

## C13 — Sequence numbers and stale drops

**Used in:** T06, T09.

UDP can reorder. Wi-Fi will.

Each MOTION carries a monotonic `uint32` sequence (`&+= 1` in Swift, wraps). Host:

```
if decoded.sequence <= state.last_sequence:
    return
last_sequence = decoded.sequence
```

Only the newest pointer rate matters. Applying seq 50 after seq 51 would yank the cursor backward.

Equality is dropped too: duplicates.

Re-JOIN must zero `last_sequence` (C10) or the new stream dies until seq surpasses the old value (or wraps — wrapping is ignored in v1; a 60 Hz uint32 wraps in ~2 years).

---

## C14 — Unconnected UDP vs connected UDP (reply path)

**Used in:** T05, T14, T18.

**Godot `PacketPeerUDP`:** one socket, `bind(43110)`, `get_packet()` tells you the peer. To reply: `set_dest_address(ip, port)` then `put_packet`. That destination sticks until you set another. Fine because we send ACKs and haptics rarely, and we always set dest from the stored endpoint.

**iOS `NWConnection` UDP:** *connected* datagram mode — the stack remembers the peer. `receiveMessage` only yields packets from that peer (approximately). That is why haptics work: host sends EVENT to the phone’s **source port**, which is the NWConnection’s local port.

If you built the phone with a raw unbound UDP socket instead, you would have to send JOIN from a fixed port and listen on it. `NWConnection` hides that.

HIT/BOMB therefore reuse `_send_to_endpoint` — same helper as JOIN_ACK.

---

## C15 — The IPv6 colon bug

**Used in:** T14.

Endpoint keys are strings `"ip:port"`. IPv4: `192.168.1.5:43110` — one colon. IPv6: `fe80::1:43110` — many colons. `split(":")` and taking `parts[-1]` as port can work; taking `parts[0]` as IP **cannot**.

This repo:

- Phone: force IPv4 on the connection (`NWProtocolIP.Options.version = .v4`) so Godot sees v4.
- Host: `_parse_endpoint_key` uses `rfind(":")` — everything before the last colon is IP.

If JOIN_ACK never arrives on the phone but Godot logs JOIN_ACK, dump `get_packet_ip()`. If it contains `:`, you hit this.

---

## C16 — Godot autoloads vs class_name

**Used in:** T03, T10.

Autoloads become **global names**. `NetworkManager.send_player_event` works from `player_view.gd` because of `project.godot`:

```
[autoload]
AppState="*res://autoloads/app_state.gd"
NetworkManager="*res://autoloads/network_manager.gd"
...
```

Order matters: `NetworkManager._ready` connects to `AppState.screen_changed`.

If `app_state.gd` also says `class_name AppState`, the parser errors: the class name hides the singleton.

Conversely, `PacketEncoder` is **not** an autoload. It needs `class_name PacketEncoder` so other scripts can call `PacketEncoder.encode_event(...)` without `preload`.

Typed GDScript (`-> void`, `var slot: int`) is a project convention so mismatches fail at parse time, not at 60 Hz.

---

## C17 — Core Motion fusion and reference frames

**Used in:** T11, T14, T15.

Raw gyro is ω in rad/s, drifting. Accelerometer is noisy gravity + motion. **Device motion** is Apple’s fusion: attitude, `rotationRate` (bias-corrected), `gravity`, `userAcceleration`.

Reference frame `.xArbitraryCorrectedZVertical`:

- Z is along gravity (vertical)
- X is arbitrary at start, slowly corrected
- This is “phone in the world,” not “phone in itself only”

`NSMotionUsageDescription` is required for the permission string. IMU itself is not a TCC prompt on all iOS versions the same way location is, but the key documents intent and is in this project’s plist.

**Threading:** updates run on `OpenWii.MotionEngine` `OperationQueue`. Encoding happens on `OpenWii.ControllerLink` queue at 60 Hz. UIKit haptics run on the main actor. Crossing queues uses a lock for the latest sample, not `MainActor` for every IMU tick (that would jitter the send loop).

100 Hz in / 60 Hz out: see C02.

---

## C18 — Knife kinematics (v = ω × r)

**Used in:** T15.

Early prototype used air-mouse: `dx = yaw`, `dy = pitch` from rotationRate. That feels like a laser pointer. Fruit Ninja wants a **blade**.

Hold: right hand, screen facing left, **bottom long edge** is the cutting edge.

Model:

1. Phone body axes: X out the long sides, Y along the long edge, Z out the screen (Core Motion’s device frame).
2. Gravity `g` tells which way is down in device frame.
3. Blade normal `bladeN = (±1, 0, 0)` with sign from `g.x` so the edge toward the floor stays the blade if you roll the phone slightly.
4. Blade tangent `bladeT = (0, 1, 0)` along the long edge.
5. Pick a point on that edge, `r = bladeN * 0.038 + bladeT * 0.07` (meters, a rough iPhone half-width / half-length).
6. Rigid body: velocity of that point is **ω × r** (`simd_cross`).
7. TV plane: `up = normalize(-g)`, `forward` = long edge projected orthogonal to up, `right = up × forward`.
8. Pointer rates: `dx = −dot(v, right)`, `dy = −dot(v, up)`.

Signs were flipped empirically so a swing toward the right side of the TV moves the cursor right. If you rebuild from scratch, expect to negate **one** axis once you have the fake-dot test (T09/T15).

`bladeAngle = atan2(dot(bladeT, right), …)` is packed for a future knife sprite. The 1P game currently draws a **dot**, not a knife mesh — angle is on the wire anyway (C08).

This is **not** IMU position tracking. You cannot double-integrate acceleration on a phone and get a stable world position. ω × r uses **rotation** about a lever arm, which gyros are good at.

---

## C19 — Dead zone, EMA, flick boost, sensitivity

**Used in:** T15.

After projection you have noisy dxRaw/dyRaw.

**EMA:** `filtered += (raw - filtered) * 0.45` — one-pole low-pass. Higher smoothing = laggier, less shake.

**Dead zone:** if magnitude of filtered velocity `< 0.016` m/s equivalent, scale = 0 (hold still). Between 1× and 2× dead zone, scale ramps 0→1 so you do not cliff.

**Flick boost:** `1 + min(magnitude * 0.4 * 4, 0.5)` — extra gain on fast cuts so slices register without cranking sensitivity for idle shake.

**Sensitivity 10000:** converts the physical units into “pixels per second-ish” once the host multiplies by `delta` (C20). Tune here, not in Godot, so fake controller and phone share host integration.

---

## C20 — Host-side integration

**Used in:** T00, T06, T09, T16.

Phone sends a **rate** (after sensitivity, conceptually pixels/second). Host owns position:

```
pointer_pos.x = clamp(pointer_pos.x + dx * delta, 0, viewport_width)
```

`delta` is the game frame dt. If a packet is lost, dx stays at the last value for a frame or two — the cursor coasts. If the phone sends zeros when still (dead zone), the cursor stops.

**Recenter** does not tell the IMU to zero. There is no absolute heading in this mode. EVENT 0 sets `pointer_pos = viewport_center`.

Viewport size is set from the SubViewport (`set_viewport_size`) so each player’s clamp matches their pane. In 1P the pane is full window.

---

## C21 — SubViewport and a private World2D

**Used in:** T16.

Even with one player, Fruit Ninja instantiates:

`SubViewportContainer` → `SubViewport` (`world_2d = World2D.new()`) → `player_view`.

A private `World2D` means physics in that pane does not collide with another player’s fruit when you later mount four. Cameras and spawners are per view.

`SplitScreen.mount` already branches layout 1/2/3/4. You flush 1P first so fruit height, slice speed, and haptics are tuned against one IMU, not against split-screen bugs.

---

## C22 — Always-on slice vs button

**Used in:** T16, T17.

Wii Sports often used A/B. Early Open Wii used a hold-to-slice button (bit 0 of `buttons`). Playtesting: looking at the TV while holding a phone button fights the knife grip.

Current rule: if the reticle moved faster than `MIN_SLICE_SPEED` (380 px/s) this frame, test the **segment** `_prev_pos → pos` against each fruit circle. The visible trail is cosmetic and short (`TRAIL_SECONDS = 0.12`) so you cannot cheese a long ribbon through the whole screen.

Bombs share the same test; they subtract score and reset combo. Combo window 0.85 s is game design, not protocol.

`buttons` is still on the wire (C07) for a future game that wants a trigger.

---

## C23 — Reverse EVENT and haptics

**Used in:** T18.

Until T18 the phone never needed payloads from the host except JOIN_ACK. A common bug: `guard phase == .joining` on receive, then drop everything after connect.

Streaming receive:

```
EVENT 3 (HIT)  → UIImpactFeedbackGenerator medium
EVENT 4 (BOMB) → UINotificationFeedbackGenerator error
```

Host fires these inside `_slice_fruit` — same frame as score. UDP may drop a haptic; you will miss a tap, not desync the game. That is the correct failure mode (C02).

UIKit generators must run on the main thread; `ControllerViewModel` hops HIT/BOMB to `@MainActor`. Prepare generators when entering streaming so the first fruit is not a cold, silent tap.

Play UI (full-screen slot color) exists so you are not staring at dx/dy while swinging. Haptics are the feedback channel; the TV is the visual channel.

---

## C24 — Not Godot High-Level Multiplayer

**Used in:** T03, T05.

Godot ENet/WebRTC multiplayer syncs a tree of nodes as peers. Peers are symmetric; RPCs replicate state.

Open Wii peers are **not** symmetric: four sensors, one simulator. `PacketPeerUDP` is the low-level primitive. You implement JOIN yourself. You do not spawn a `MultiplayerSpawner`.

If you reach for `rpc()` for motion, you will fight reliability and authority (C01, C02).

---

## C25 — Three codecs, one source of truth

**Used in:** T01, T02, T04, T12.

| Language | Role |
|---|---|
| Python `gen_vectors.py` | Spec + hex fixtures |
| GDScript `host/net/` | Host encode/decode |
| Swift `PacketCodec.swift` | Phone encode/decode |

When they disagree, people argue. The repo’s rule: **Python defines the bytes.** `vectors.json` is the contract. Add a vector when you add a field (blade_angle, EVENT_HIT). Then port.

That is how you learn systems: one layout, three runtimes, a hex dump you can read on paper.

---

## End-to-end: one fruit slice

1. IMU 100 Hz → knife `v = ω × r` → filtered dx/dy (C17–C19)
2. 60 Hz timer packs MOTION 20 bytes big-endian (C04–C07)
3. UDP to `:43110` (C02)
4. Host maps `ip:port` → slot 1 (C12), drops old seq (C13)
5. `integrate(delta)` moves the dot (C20)
6. Segment hits fruit circle (C22)
7. Host sends 3-byte `02 01 03` (EVENT HIT) to the phone’s port (C14, C23)
8. Taptic Engine clicks; TV shows +1 / combo

If any step is magic, that step’s **Cxx** is the reading assignment.

---

## What this milestone explicitly is not

- 2–4 phone playtesting (layout exists; not flushed)
- Dropout / reconnect UX
- Host audio
- Absolute 6-DOF tracking
- Off-LAN / WebRTC
- Android controller

Those will get their own tutorial chapters. The concepts above still apply.
