---
status: accepted, amended by ADR-0005 (built-ins and Module logic move out of the generator) and ADR-0006 (no escape hatch: a parameter the domain model does not cover is "not supported yet")
---

# Config as code: Starlark Config Source, Rust Config Generator

Each Application's Config is generated from a Config Source written in Starlark (`apps/<name>/config.star`, loading a shared Network Description and the Target Description), evaluated by a project-owned Rust Config Generator that validates it and emits the C files of the Config Contract. We do not use ARXML, the ECUC model or AUTOSAR parameter names: the Config Source speaks in domain terms (tasks, Frames, Signals, DIDs), and the Config Generator derives the per-module tables and assigns every handle id (by name, in a stable order). Generated Configs are committed, and a check fails the build when they drift from their Config Source.

## Considered Options

- **Rust code as the Config Source**: type-checked in the editor, but every config author needs a Rust toolchain and a compile step.
- **Python, Lua**: familiar, but scripts can read files, the clock or the network, so the same Config Source would not be guaranteed to produce byte-identical Configs.
- **Rhai, Nickel, Pkl, CUE**: less familiar syntax or weak Rust embedding/editor support.
- **ARXML with an AUTOSAR-style generator**: the closed iSoft tool's approach; heavy, and it would expose per-module AUTOSAR parameters instead of a domain model.

Starlark was picked because it is hermetic by design (deterministic output, no I/O), has Python syntax, embeds natively in Rust and supports `load()` for sharing a Network Description.

## Consequences

- Parameters the domain model does not cover are set through an escape hatch keyed by the Config Contract's C field names; frequent use of it shows what to add to the domain model next.
- Type errors in a Config Source surface when the Config Generator runs, so it must report them with the Config Source file and line.
