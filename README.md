# open-wii

iPhone-as-Wii motion controller → Godot host, over LAN. Multi-player split-screen, Fruit Ninja as v1 game.

Full design lives in the Obsidian HLD/LLD doc (`~/obsidian-vault/Second-Brain/009 Wii Clone/wii-style-motion-app-hld-lld.md`).

## Repo layout

```
open-wii/
├── host/      Godot 4 project (GDScript). Runs on macOS/iPad/Android tablet/Windows.
├── ios/       Xcode project for the controller app (Phase 2 — scaffold placeholder for now).
├── protocol/  Wire spec + canonical test vectors (byte layouts, JSON handshake).
├── tools/     Dev helpers (fake UDP controller for host testing without an iPhone).
├── AGENTS.md  Conventions for AI/code sessions working in this repo.
└── README.md  This file.
```

## Status

- **Phase 1 (in progress):** Godot host foundation + wire protocol + fake-controller harness. End-to-end pipe validates before iOS work.
- **Phase 2:** iOS Swift controller app (Xcode project, Core Motion, Network.framework).

## Quick start (Phase 1)

```bash
# 1. Generate / regenerate canonical protocol test vectors
python3 protocol/gen_vectors.py

# 2. Open the Godot project
open -a Godot host/

# 3. Run the host (F5 in Godot, or "play" the main scene)

# 4. In a terminal, run the fake controller to drive a cursor
python3 tools/fake_controller.py
```

Override host port: `WII_HOST_PORT=43111 python3 tools/fake_controller.py` (matches `OS.create_process()` args in `host/autoloads/network_manager.gd`).

## Architecture at a glance

- **Controller** → sends 20-byte binary MOTION packets at 60Hz (deltas only, no absolute ref). JOIN as JSON, then stream.
- **Host** → binds UDP, assigns `playerSlot` from sender's endpoint at JOIN (never trusts the packet body), integrates deltas into absolute cursor per-player, runs split-screen games.
- **Discovery** → host Bonjour-advertises `_wiimote-host._udp` via `dns-sd` (macOS host); controller browses with `NWBrowser`. PIN in TXT record prevents cross-game interference.
- **Games** → pluggable via `GameModule` base class + `GameRegistry` autoload; first game is Fruit Ninja.

See `AGENTS.md` for the full wire spec and coding conventions.
