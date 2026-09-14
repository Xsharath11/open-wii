# Protocol — canonical wire spec

This directory is the single source of truth for the byte layout of packets on the wire between the iOS controller and the Godot host.

## Files

| File | Purpose |
|---|---|
| `gen_vectors.py` | Canonical Python encoder + test-vector generator. Defines the byte layout exactly. |
| `vectors.json` | Generated canonical test vectors — bytes + decoded values for every example packet. |

## Rules

1. **The GDScript encoder/decoder in `host/net/` MUST match `gen_vectors.py` exactly.** When you change the wire format, change the Python first, regenerate vectors, then update the GDScript to match.
2. **All multi-byte integers are big-endian.**
3. **The `playerSlot` byte in any packet body is NOT trusted by the host.** The host binds a sender's `ip:port` to a slot once at JOIN and uses that mapping thereafter. (See `AGENTS.md` → "Security invariants".)

## Regenerating vectors

```bash
python3 protocol/gen_vectors.py
```

Output is written to `protocol/vectors.json` and a summary is printed to stdout.
