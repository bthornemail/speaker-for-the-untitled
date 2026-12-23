# ulp-core-invariant

Deterministic ceremonial runtime kernel for ULP traces.

## What this is

- A pure core that validates trace integrity and enforces Sabbath gating.
- A CLI for verifying, inspecting, and exporting traces.
- A small, test-backed scaffold you can extend into a full kernel.

## Quick start

```
cd ulp-core-invariant
cabal update
cabal test ulp-core-tests
```

Verify a trace:

```
cabal run ulp-core -- verify tests/golden/traces/minimal.ndjson
```

## CLI

### verify

```
ulp-core verify TRACE_FILE [--checkpoint-interval N] [--stop-on-first-error] [--output FILE] [--pretty]
```

Exit code is 0 on success, 1 on failure.

### stats

```
ulp-core stats TRACE_FILE [--pretty]
```

### tail

```
ulp-core tail TRACE_FILE --last N [--pretty]
```

### commit

```
ulp-core commit TRACE_FILE [--at-seq N] [--output FILE]
```

### export

```
ulp-core export PORTAL_DIR OUTPUT_FILE [--portal-id ID] [--no-compress] [--no-diagrams] [--no-perceptron] [--notes TEXT] [--tag TAG]
```

## Report schema (verify)

The verify command returns JSON:

- `valid` (bool)
- `events_processed` (int)
- `first_error` (object or null)
- `all_errors` (array)
- `mode_segments` (array)
- `violations` (array)
- `chain_head` (string or null)
- `checkpoints` (array)
- `metadata` (object)

Errors use the shape:

```
{"type":"HashMismatch","seq":42}
```

Mode segments:

```
{"start":1,"end":3,"mode":"Normal"}
```

Violations are the same shape as errors and include only Sabbath violations.

Checkpoint entries:

```
{
  "sequence": 2,
  "state_hash": "sha256:...",
  "event_count": 2,
  "mode": "Normal",
  "errors": false
}
```

## Files

- `src/ULP/Core/*`: pure kernel logic and invariants
- `src/ULP/IO/*`: trace file IO and export bundling
- `app/ulp-core.hs`: CLI
- `tests/`: unit and golden tests
- `docs/`: invariants, installation, user guide

## Notes

- Trace hashing is canonical and deterministic (see `docs/CORE_INVARIANTS.md`).
- Golden traces are generated to match the canonical hashing rules.
