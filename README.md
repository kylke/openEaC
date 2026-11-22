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
| `modules/` | One folder per Module (`Os`, `Det`, `Com`, `PduR`, `CanIf`, `Common`, `Arti`, libraries): Upstream copies, docs, Module Generator, CMake, Module Tests (`tests/`) |
| `testbed/` | Test Bed: the CMake project, ECU Applications (`apps/`), networks (`networks/`: the OEM's Network Description (its Delivery) and the Contributors' Network Extensions), Targets (`targets/`), the Module Test Library, Black-box Tests (`blackbox/`) |
| `spec/` | Protocols with tools outside this repository: the Bus Channel (`bus-channel.md`) |
| `tools/` | Dev container, `tools/dev`, `tools/gather-upstream`, `tools/check-deliveries` |
| `XMen/`, `docs/` | Upstream EasyXMen code and docs (submodules), the source of the Modules' copies |
| `GLOSSARY.md`, `adr/` | Vocabulary and decisions |

## Network Simulator

The Network Simulator (`netsim`) is in its own repository, next to this one. It is the Bus Side of the Bus Channels: it plays the Rest of Bus around an ECU Application running here and prints the Trace. For example, around the Door, once the Test Bed is built:

```
netsim rest-of-bus --network testbed/networks/door-supplier/door.star --ecu Door \
    --channel Body=testbed/build/mps2-an386/apps/door/door.can0.sock
```

then, from this repository's root, start the Door in the dev container: `tools/dev testbed/build/mps2-an386/apps/door/door-run`. The Door waits for netsim to connect before it starts. Run netsim on the host, not inside the container.

## License

Project code: Apache-2.0 (`LICENSE`). Upstream code and docs, including their copies in
`modules/*/impl/`, `modules/*/docs/` and `modules/*/overrides/`: LGPL-2.1 with exception (see `XMen/`).
