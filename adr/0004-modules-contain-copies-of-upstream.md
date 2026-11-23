---
status: accepted, supersedes ADR-0001
---

# Modules contain copies of Upstream

Each Module (`modules/<Name>/`) is self-contained: it holds a copy of the Upstream sources and documentation it uses (`impl/`, `docs/`), so a Module can be moved, reviewed or reused without the Upstream submodules, and the Config Generator can later move to its own repository. This replaces ADR-0001's rule of compiling Upstream in place from the submodules, but keeps its intent that every deviation from Upstream is visible:

- the gathering script (`tools/gather-upstream`) is the only writer of the copies, from the paths and the Upstream revision listed in the Module's `module.toml`;
- copies are never edited by hand; a check fails when they differ from that revision; the script changes one thing on the way, the manual's image links, so they point at the copied images (`docs/images/`) instead of the manual's Sphinx tree;
- deviating from Upstream is still only possible through a shadowed file in the Module's `overrides/`, recorded with its reason;
- the `XMen/` and `docs/` submodules stay, pinned, as the script's only source.

## Consequences

- Upstream's LGPL-2.1 files now sit inside our tree (in `impl/`, `docs/` and `overrides/` of each Module); project-owned files stay Apache-2.0.
- An Upstream bump is a large but mechanical diff: update the submodule, rerun the script.
- A Module we write ourselves (no `[upstream]` section in `module.toml`) keeps its own code in `impl/`. Drivers are not Modules: they belong to the Target (ADR-0007).
