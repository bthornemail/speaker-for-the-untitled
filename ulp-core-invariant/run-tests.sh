#!/bin/sh
set -e

echo "=== Running ULP Core Invariant Test Suite ==="

cabal build all
cabal test ulp-core-tests --test-show-details=streaming

echo "=== Tests completed ==="
