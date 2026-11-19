---
status: superseded by ADR-0004
---

# Upstream is read-only

`XMen/` and `docs/` are git submodules pinned to atomgit revisions and are never edited in this project. Everything we need on top of them (Target startup, MCU Layer, Configs, glue headers) lives in our own tree. When an Upstream file genuinely blocks us, we shadow it with a same-named copy in `overrides/`, placed first on the include/source path, and record the reason in `overrides/README.md`, so every deviation is visible, can be reported upstream, and can be deleted when upstream fixes it. Patching at build time and forking were rejected because both hide deviations from Upstream and make pin updates painful.
