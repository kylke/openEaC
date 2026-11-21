# openEaC

[EasyXMen](https://atomgit.com/easyxmen/XMen) AUTOSAR OS and BSW packaged as Modules, configured
as code (Starlark) by a generic Config Generator, and tested on an emulated board (QEMU) on a
normal Linux laptop.

## Quick start

Needs `git` and rootless `podman`. Everything else runs in a container.
On Windows, use WSL: install podman inside the WSL distribution and run `tools/dev` from a WSL shell.

```
git clone --recurse-submodules https://github.com/kylke/openEaC.git
cd openEaC/testbed
../tools/dev cmake --workflow --preset mps2-an386
```

The first run builds the dev image (Fedora, QEMU, xPack Arm GNU toolchain, Rust) and the Config
Generator. Expected end of output: `100% tests passed`.

## Layout

| Path | What |
|------|------|
| `generator/` | Config Generator (Rust): runs Domains and Module Generators, renders the Config |
| `domains/` | Config Source built-ins and their rules: `target`, `os`, `development`, `communication` |
| `modules/` | One folder per Module (`Os`, `Det`, `Com`, `PduR`, `CanIf`, `Common`, `Arti`, libraries): Upstream copies, docs, Module Generator, CMake |
| `testbed/` | Test Bed: the CMake project, Applications (`apps/`: Scenarios and ECU Applications), networks (`networks/`: the OEM's Network Description (its Delivery) and the Contributors' Network Extensions), Targets (`targets/`), the Scenario Library, Black-box Tests (`blackbox/`) |
| `spec/` | Protocols with tools outside this repository: the Bus Channel (`bus-channel.md`) |
| `tools/` | Dev container, `tools/dev`, `tools/gather-upstream`, `tools/check-deliveries` |
| `XMen/`, `docs/` | Upstream EasyXMen code and docs (submodules), the source of the Modules' copies |
| `GLOSSARY.md`, `adr/` | Vocabulary and decisions |

## License

Project code: Apache-2.0 (`LICENSE`). Upstream code and docs, including their copies in
`modules/*/impl/`, `modules/*/docs/` and `modules/*/overrides/`: LGPL-2.1 with exception (see `XMen/`).
