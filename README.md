# openEaC

[EasyXMen](https://atomgit.com/easyxmen/XMen) AUTOSAR OS and BSW packaged as Modules, configured
as code (Starlark) by a generic Config Generator, and tested on an emulated board (QEMU) on a
normal Linux laptop.

## Quick start

Needs `git` and rootless `podman`. Everything else runs in a container. The Black-box Tests need the Network Simulator, the `tools/netsim` submodule, whose repository is private for now: you need read access to it. A clone made before the submodule was added gets it with `git submodule update --init tools/netsim`.
On Windows, use WSL: install podman inside the WSL distribution, clone inside the WSL file system (for example `~/src`, not under `/mnt/c`: Unix sockets, which the Bus Channels are, do not work on the Windows drive, and builds there are slow), and run `tools/dev` from a WSL shell.

```
git clone --recurse-submodules https://github.com/kylke/openEaC.git
cd openEaC/testbed
../tools/dev cmake --workflow --preset mps2-an386
```

The first run builds the dev image (Fedora, QEMU, xPack Arm GNU toolchain, Rust) and the Config
Generator. Expected end of output: `100% tests passed`.

### Without Podman: Host Run

The Test Bed also builds and tests with the tools installed on the host (Linux or WSL 2), without the container: best effort, since only a run in the container counts as the reference ([adr/0011](adr/0011-host-runs-are-best-effort.md)). Install:

| Tool | Version in the container | Needed for |
|------|--------------------------|------------|
| Arm GNU toolchain `arm-none-eabi-gcc` | `XPACK_GCC_VERSION` in `tools/container/Containerfile`: unpack the same [xPack release](https://github.com/xpack-dev-tools/arm-none-eabi-gcc-xpack/releases) and add its `bin/` to `PATH` | building (required) |
| CMake 3.25+, Ninja, Python 3.11+, cargo | any recent | building (required) |
| `qemu-system-arm` (Debian/Ubuntu: `qemu-system-arm`, Fedora: `qemu-system-arm-core`) | `QEMU_VERSION` | Module Tests, Black-box Tests |
| Python packages `pytest` and `starlark-pyo3` | `STARLARK_PYO3_VERSION` | Black-box Tests |
| `clang-format`, exactly `CLANG_FORMAT_VERSION`: `pip install clang-format==<version>` | the same (pinned) | `c-formatted` |

```
cd openEaC/testbed
cmake --workflow --preset host-mps2-an386     # also host-module-tests, host-blackbox
```

A missing build tool stops the configure. A missing test tool skips the tests that need it (ctest lists them as skipped, with the reason), and the configure warns for each version that differs from the container's; `c-formatted` is skipped with another clang-format version, which formats differently (`tools/check-format` refuses it too). The build goes to `build/host-mps2-an386` (the Config Generator to `build/host-generator`), apart from the container's, and its `<app>-run` scripts run directly on the host.

## Layout

| Path | What |
|------|------|
| `generator/` | Config Generator (Rust): runs Domains and Module Generators, renders the Config |
| `domains/` | Config Source built-ins and their rules: `target`, `os`, `development`, `communication` |
| `modules/` | One folder per Module (`Os`, `Det`, `Com`, `PduR`, `CanIf`, `Common`, `Arti`, libraries): Upstream copies, docs, Module Generator, CMake, Module Tests (`tests/`) |
| `testbed/` | Test Bed: the CMake project, ECU Applications (`apps/`), networks (`networks/`: the OEM's Network Description (its Delivery) and the Contributors' Network Extensions), Targets (`targets/`), the Module Test Library, Black-box Tests (`blackbox/`) |
| `spec/` | Protocols with tools outside this repository: the Bus Channel (`bus-channel.md`) |
| `tools/` | Dev container, `tools/dev`, `tools/gather-upstream`, `tools/check-deliveries`, `tools/check-format`, the Network Simulator (`netsim/`, submodule) |
| `XMen/`, `docs/` | Upstream EasyXMen code and docs (submodules), the source of the Modules' copies |
| `GLOSSARY.md`, `adr/` | Vocabulary and decisions |

## Network Simulator

The Network Simulator (`netsim`) is in its own repository; the Black-box Tests use it as the `tools/netsim` submodule. It is the Bus Side of the Bus Channels: it plays the Rest of Bus around an ECU Application running here and prints the Trace. It runs on the host, with [uv](https://docs.astral.sh/uv/) (Python 3.11+). For example, around the Door, once the Test Bed is built, from this repository's root:

```
uv run --project tools/netsim netsim rest-of-bus --network testbed/networks/door-supplier/door.star --ecu Door \
    --channel Body=testbed/build/mps2-an386/apps/door/door.can0.sock
```

then, also from this repository's root, start the Door in the dev container: `tools/dev testbed/build/mps2-an386/apps/door/door-run` (after a Host Run: `testbed/build/host-mps2-an386/apps/door/door-run`, with `build/host-mps2-an386` in netsim's `--channel` too). The Door waits for netsim to connect before it starts. Run netsim on the host, not inside the container. netsim uses the socket's host path, which a Unix socket limits to 107 bytes: keep the checkout path short enough for `<checkout>/testbed/build/mps2-an386/apps/<app>/<app>.can<N>.sock`.

## License

Project code: Apache-2.0 (`LICENSE`). Upstream code and docs, including their copies in
`modules/*/impl/`, `modules/*/docs/` and `modules/*/overrides/`: LGPL-2.1 with exception (see `XMen/`).
