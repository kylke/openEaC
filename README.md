# easyxmen-sim

Run and test the [EasyXMen](https://atomgit.com/easyxmen/XMen) AUTOSAR OS on an emulated
board (QEMU), on a normal Linux laptop.

## Quick start

Needs `git` and `podman` (or `CONTAINER_ENGINE=docker`). Everything else runs in a container.

```
git clone --recurse-submodules <this repo>
cd easyxmen-sim
tools/dev cmake --workflow --preset os-smoke
```

The first run builds the dev image (Fedora, QEMU, xPack Arm GNU toolchain).
Expected end of output: `100% tests passed`.

## Layout

| Path | What |
|------|------|
| `XMen/`, `docs/` | Upstream EasyXMen code and docs (read-only submodules) |
| `targets/mps2-an386/` | QEMU MPS2 AN386 board (Cortex-M4): MCU Layer, startup, linker script |
| `apps/os-smoke/` | First Scenario: tasks, events, alarm; with its Stub Config |
| `integration/` | Headers Upstream expects that belong to no Config or Target |
| `libs/scenario/` | On-target checks and pass/fail exit |
| `cmake/`, `CMakePresets.json` | Build |
| `tools/` | Dev container and wrapper |
| `overrides/` | Shadowed Upstream files (none) |
| `GLOSSARY.md`, `adr/` | Vocabulary and decisions |

## License

Project code: Apache-2.0 (`LICENSE`). Upstream and `overrides/`: LGPL-2.1 with exception (see `XMen/`).
