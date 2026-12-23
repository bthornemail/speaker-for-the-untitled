# Installation

## Prerequisites

- GHC 9.4+ recommended
- Cabal 3.8+ recommended

If you are behind a proxy, set `http_proxy` and `https_proxy` before running
`cabal update`.

## Build

```
cabal update
cabal build
```

## Test

```
cabal test ulp-core-tests
```

## Run

```
cabal run ulp-core -- verify tests/golden/traces/minimal.ndjson
```
