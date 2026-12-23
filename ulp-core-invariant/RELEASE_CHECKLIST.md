# Release Checklist

- [ ] `cabal test ulp-core-tests` passes
- [ ] Golden traces and reports updated if hashing changed
- [ ] `cabal run ulp-core -- verify tests/golden/traces/minimal.ndjson` passes
- [ ] `ulp-core export examples/demo_export_layout /tmp/ulp-export.tar.gz` verifies
- [ ] Version bumped in `ulp-core-invariant/ulp-core-invariant.cabal`
- [ ] Docs reviewed and updated
- [ ] Tag created and pushed
