# Speaker for the Untitled

This repository is a working notebook for two intertwined threads:

1) "Speaker for the Untitled" charter and related doctrine drafts.
2) A "Lattice" runtime/EDSL concept with POSIX-oriented transport sketches.

Most content lives in Markdown with embedded code prototypes. There is no build system yet.

## What's here

- `Untitled.md`: core EDSL overview (artifacts, dual lattices, compilation idea).
- `Untitled 1.md`: monolithic POSIX Haskell runtime prototype.
- `Untitled 3.md`: proposed module layout with Types/EDSL/Transport/Runtime.
- `Untitled 3b.md`: operations guide and patch notes.
- `Untitled 31.md` and `Untitled 33.md`: Portal Lattice architecture/spec drafts.
- `Untitled 50.md`: Speaker for the Untitled Charter.
- `ulp-core-invariant/`: Deterministic kernel implementation scaffold (Haskell).

## Status

Drafts and experiments. Code blocks are exploratory and may not compile as-is.

## Working conventions

- Treat the numbered `Untitled *.md` files as evolving notes.
- When promoting prototypes to real code, extract them into proper source files
  rather than expanding the embedded blocks in place.
- If you add a new major draft, update this README with a pointer.
