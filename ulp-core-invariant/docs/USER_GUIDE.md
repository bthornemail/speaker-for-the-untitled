# User Guide

## Verify a trace

```
ulp-core verify tests/golden/traces/minimal.ndjson
```

Exit code is 0 when valid, 1 when invalid.

## Inspect statistics

```
ulp-core stats tests/golden/traces/minimal.ndjson
```

## Tail events

```
ulp-core tail tests/golden/traces/minimal.ndjson --last 2
```

## Produce a checkpoint summary

```
ulp-core commit tests/golden/traces/minimal.ndjson
```

## Export a portal bundle

```
ulp-core export examples/demo_export_layout /tmp/ulp-export.tar.gz
```

For an uncompressed directory export:

```
ulp-core export examples/demo_export_layout /tmp/ulp-export --no-compress
```
