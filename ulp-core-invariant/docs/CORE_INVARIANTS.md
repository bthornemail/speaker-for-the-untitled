# Core Invariants

These are enforced by the kernel and verified by `ulp-core verify`.

1. Trace is append-only and ordered by sequence.
2. Each event hash is computed from canonical bytes.
3. Event chains must be continuous and link to the prior hash.
4. Sabbath gates attestations between suspend/resume events.
5. Verification is deterministic and replayable.

## Canonical Event Bytes

The event hash is computed from the following ordered fields:

- version (word64 big-endian)
- sequence (word64 big-endian)
- time (UTF-8)
- type (UTF-8)
- actor (UTF-8)
- payload_b64 (raw base64 text bytes)
- prev_hash (base64, no padding)

Any change to these bytes changes the event hash.
