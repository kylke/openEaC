# openEaC: ECU as Code

openEaC builds the software of small CAN ECUs that are not safety relevant, and takes them from idea
to running code fast.

- **AUTOSAR code, modern tools.** The ECU runs the AUTOSAR OS and BSW of
  [EasyXMen](https://github.com/EasyXMen/EasyXMen), unchanged. No AUTOSAR authoring tool is needed:
  a Config Generator writes the Config, CMake builds, and the tests run on an emulated board (QEMU).
- **Configuration is code.** An ECU is described in Starlark, a small dialect of Python. People and
  AI assistants can change it quickly, and the Rules and tests say right away whether it holds.
- **One model, from the network to the ECU.** The OEM's network, each supplier's extension of it and
  the ECU's own configuration are one Starlark model, checked as a whole.
- **Planned:** reading the files OEMs deliver networks in (DBC, LDF, ARXML).

The words with a capital (Module, Config, Domain, ...) are defined in [GLOSSARY.md](GLOSSARY.md).

## Quick start

You need Linux, `git` and rootless `podman`. Everything else runs in a container.

```bash
git clone --recurse-submodules https://github.com/kylke/openEaC.git
cd openEaC/testbed
../tools/dev cmake --workflow --preset mps2-an386
```

This builds everything, the dev image too on the first run, and runs every test. Expected near the
end of the output: `100% tests passed`.

- **Cloned without `--recurse-submodules`?** Run `git submodule update --init`.
- **On Windows**, use WSL 2, with podman and the clone inside it (not under `/mnt/c`: the named pipes
  that drive an ECU Application do not work there).
- **Without podman**, see [Host Run](#without-podman-host-run).

To run one test, after a build and still in `testbed/`:

```bash
../tools/dev ctest --preset module-tests -R os-full
```

## The example ECU: the Door

`testbed/apps/door/` is a door ECU that talks to a body controller over CAN: its Config Source is
`config.star`, its code `src/Door.c`. An ECU Application runs in simulation time and needs a program
that drives its clock and its buses. There are two:

| | Use it to |
|---|---|
| **Network Simulator** (`netsim`) | play the rest of the vehicle and see every Frame decoded, on the command line or in a GUI |
| **SIL Kit Adapter** | connect the ECU to other tools that support Vector's [SIL Kit](https://github.com/vectorgrp/sil-kit), without netsim |

### With netsim

netsim has [its own repository](https://github.com/kylke/openEaC_netSim), here as the submodule
`tools/netsim`. It runs on the host (Rust 1.95+). From the repository's root:

```bash
cargo install --locked --path tools/netsim/rust/netsim
netsim rest-of-bus --manifest testbed/apps/door/door.ecu.json --duration 10
```

This runs 10 s of simulation time, and prints the same Trace every time. `door.ecu.json`, the Door's
ECU Manifest, starts the container build; `door.host.ecu.json` starts a Host Run's.

### With SIL Kit

`silkit-adapter` joins one ECU to the CAN buses and the clock of SIL Kit. It also runs on the host,
and needs SIL Kit 5. [Its README](silkit-adapter/README.md) shows how to install it and run the Door.

## Debugging with gdb

Each application and Module Test has a `<name>-debug` script, which starts it paused in QEMU with gdb
attached. After a build, in `testbed/`:

```bash
../tools/dev build/mps2-an386/modules/Os/full/os-full-debug
```

Arguments go to gdb, so scripts and AI assistants can debug without a terminal:

```bash
../tools/dev build/mps2-an386/modules/Os/full/os-full-debug -batch -ex 'break ModuleTest_Finish' -ex continue -ex backtrace
```

An ECU Application such as the Door also needs its clock driven while you debug it: "Debugging" in
[CLAUDE.md](CLAUDE.md) shows how.

## Without podman: Host Run

The Test Bed also builds with the tools of the host (Linux or WSL 2). This is best effort: only a run
in the container is the reference ([ADR 0011](adr/0011-host-runs-are-best-effort.md)). Install the
versions that `tools/container/Containerfile` names in its `ARG`s:

| Tool | Version | Without it |
|------|---------|------------|
| Arm GNU toolchain (`arm-none-eabi-gcc`) | `XPACK_GCC_VERSION`, an [xPack release](https://github.com/xpack-dev-tools/arm-none-eabi-gcc-xpack/releases) with its `bin/` in `PATH` | no build |
| CMake, Ninja, Python, Rust | CMake 3.25+, Python 3.11+, Rust 1.95+ | no build |
| `qemu-system-arm` | `QEMU_VERSION` | no tests on the Target |
| `rustfmt`, `clang-format` | Rust's own; exactly `CLANG_FORMAT_VERSION`, from pip | no format tests |

```bash
cd openEaC/testbed
cmake --workflow --preset host-mps2-an386
```

Tests whose tool is missing are skipped, with the reason. Another version of a tool gives a warning.

## Layout

| Path | What |
|------|------|
| `generator/` | Config Generator (Rust): checks the Config Source and generates the Config |
| `domains/` | What a Config Source can declare, and the Rules for it |
| `modules/` | One folder per Module, with its generator and tests. Its `README.md` says which AUTOSAR features it supports |
| `testbed/` | The CMake project: ECU Applications, networks, Targets, Black-box Tests |
| `spec/` | The step protocol, with which netsim or the SIL Kit Adapter drives an ECU Application |
| `silkit-adapter/` | The SIL Kit Adapter (Rust) |
| `tools/` | The dev container (`tools/dev`), helper scripts, and netsim (submodule) |
| `XMen/`, `docs/` | EasyXMen's code and docs (submodules), from which the Modules are copied |

## More

- [MAINTAIN.md](MAINTAIN.md): how to add a Module, a Domain, a Target or an ECU Application, and how to update a tool.
- [CLAUDE.md](CLAUDE.md): all commands, every test, and the architecture; written for AI assistants, useful to people too.
- [GLOSSARY.md](GLOSSARY.md): the vocabulary.
- [adr/](adr/): the decisions, and why.

## License

Project code: Apache-2.0 (`LICENSE`). Upstream code and docs, including their copies in
`modules/*/impl/`, `modules/*/docs/` and `modules/*/overrides/`: LGPL-2.1 with exception (see `XMen/`).
