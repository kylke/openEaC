# openEaC: ECU as Code

openEaC builds the software of small CAN ECUs that are not safety relevant, and is made to take
them from idea to running code fast.

- **AUTOSAR code, modern tools.** The ECU runs the [EasyXMen](https://github.com/EasyXMen/EasyXMen)
  AUTOSAR OS and BSW. Their static code is taken unchanged from EasyXMen; openEaC writes the
  generated part, the Config of each Module. No AUTOSAR authoring tool is involved: a Config
  Generator (Rust) reads text files, CMake builds, and the tests run on an emulated board (QEMU) on
  an ordinary Linux laptop.
- **Configuration is code.** An ECU is described in Starlark, a small dialect of Python: plain
  files that are diffed, reviewed and versioned like the rest of the code. An AI assistant can
  change them quickly, and the Rules and the tests say right away whether the change holds.
- **One model, from the network to the ECU.** In a classic AUTOSAR flow, the OEM's inputs (its
  vehicle network, as DBC, LDF or ARXML files) and the ECU's own configuration are separate files
  in separate formats, joined by import steps. Here they are one Starlark model: the OEM's Network
  Description, the Network Extension of each supplier and the ECU's Config Source. The Config
  Generator checks that model against the Rules of the Domains and Modules, AUTOSAR's constraints
  among them, and generates the Configs from it directly.
- **Planned:** reading the files OEMs deliver networks in (DBC, LDF, ARXML) into this model.

The words with a capital (Module, Config, Domain, ...) are defined in [GLOSSARY.md](GLOSSARY.md).

## Quick start

You need Linux, `git` and rootless `podman`. Everything else runs in a container.

```
git clone --recurse-submodules https://github.com/kylke/openEaC.git
cd openEaC/testbed
../tools/dev cmake --workflow --preset mps2-an386
```

This builds everything and runs every test. The first run also builds the dev image (Fedora, QEMU,
Arm GNU toolchain, Rust). Expected near the end of the output: `100% tests passed`.

- **Cloned without `--recurse-submodules`?** Run `git submodule update --init`.
- **On Windows**, use WSL 2. Install podman inside the WSL distribution, clone inside the WSL file
  system (for example `~/src`, not under `/mnt/c`, where builds are slow and the named pipes that
  drive an ECU Application do not work), and run `tools/dev` from a WSL shell.
- **Without podman**, see [Host Run](#without-podman-host-run).

After a build, still in `testbed/`:

```
../tools/dev ctest --preset module-tests -R os-full                    # one test
../tools/dev cmake --build --preset mps2-an386 --target run-os-full    # one Module Test, its console on the terminal
```

[CLAUDE.md](CLAUDE.md) lists the other commands (debug with gdb, regenerate a Config) and says what
each test proves.

## The example ECU: the Door

`testbed/apps/door/` is an ECU Application: a door ECU that talks to a body controller (the Bcm) over
CAN. Its Config Source is `config.star`, its code `src/Door.c`, and its network comes from
`testbed/networks/`. `testbed/apps/door-release/` is the same ECU with the Config it would ship with,
without development error detection. To see the Door on the bus, use the **Network Simulator**,
`netsim` ([openEaC_netSim](https://github.com/kylke/openEaC_netSim), here as the submodule
`tools/netsim`). It
starts the Door, plays the rest of the vehicle around it and prints every Frame, decoded.

netsim runs on the host, not in the container. Install it with cargo (Rust 1.95+), then run it, both
from the repository's root and with the Test Bed built:

```
cargo install --locked --path tools/netsim/rust/netsim
netsim rest-of-bus --manifest testbed/apps/door/door.ecu.json --duration 10
```

This runs 10 s of simulation time, and prints the same Trace every time. `door.ecu.json` is the
Door's **ECU Manifest**: which ECU it is, its network and how to start it. It starts the container
build; `door.host.ecu.json` starts a Host Run's.

netsim also has a GUI, and can save and replay a Simulation: see
[its documentation](https://github.com/kylke/openEaC_netSim#documentation). The Black-box Tests do
not need netsim installed: they build its library from the submodule.

## Without podman: Host Run

The Test Bed also builds and tests with the tools installed on the host (Linux or WSL 2). This is
best effort: only a run in the container counts as the reference
([adr/0011](adr/0011-host-runs-are-best-effort.md)). The versions of the container are the `ARG`s of
`tools/container/Containerfile`. Install:

| Tool | Version | Needed for |
|------|---------|------------|
| Arm GNU toolchain (`arm-none-eabi-gcc`) | `XPACK_GCC_VERSION`: unpack that [xPack release](https://github.com/xpack-dev-tools/arm-none-eabi-gcc-xpack/releases) and add its `bin/` to `PATH` | building (required) |
| CMake, Ninja, Python | CMake 3.25+, Python 3.11+ | building (required) |
| Rust (`cargo`) | 1.95+ | building (required): the Config Generator and the Black-box Tests |
| `qemu-system-arm` (Fedora: `qemu-system-arm-core`) | `QEMU_VERSION` | the tests that run on the Target |
| `rustfmt` | the one of the Rust above | the tests `generator-formatted` and `blackbox-formatted` |
| `clang-format` | exactly `CLANG_FORMAT_VERSION`: `pip install clang-format==<version>` | the test `c-formatted` |

```
cd openEaC/testbed
cmake --workflow --preset host-mps2-an386     # also host-module-tests, host-blackbox
```

A missing build tool stops the configure. A missing test tool only skips the tests that need it, and
ctest gives the reason. The configure warns about each version that differs from the container's;
another version of clang-format skips `c-formatted`, because it formats differently. The build goes to
`testbed/build/host-mps2-an386` and the Config Generator to `build/host-generator`, apart from the
container's.

## Layout

| Path | What |
|------|------|
| `generator/` | Config Generator (Rust): validates the Config Source against the Rules and generates the Config |
| `domains/` | Config Source built-ins and their Rules: `target`, `os`, `development`, `communication` |
| `modules/` | One folder per Module (`Os`, `Det`, `Com`, `PduR`, `CanIf`, `Crc`, and the Library Modules `Common`, `Arti`, `IStdLib`, `Bfx`, `E2E`): copies of the Upstream code and docs, Module Generator, Module Tests. A configured Module's `README.md` says which AUTOSAR features it supports |
| `testbed/` | Test Bed, the CMake project: ECU Applications (`apps/`), networks (`networks/`), Targets (`targets/`), Black-box Tests (`blackbox/`) |
| `spec/` | The step protocol, with which netsim or the SIL Kit Adapter drives an ECU Application |
| `silkit-adapter/` | The SIL Kit Adapter: joins an ECU Application to [SIL Kit](https://github.com/vectorgrp/sil-kit)'s buses without netsim ([README](silkit-adapter/README.md)) |
| `tools/` | The dev container (`tools/dev`), helper scripts, and netsim (submodule) |
| `XMen/`, `docs/` | Upstream EasyXMen code and docs (submodules), the source of the Modules' copies |

## More

- [MAINTAIN.md](MAINTAIN.md): how to add a Module, a Domain, a Target or an ECU Application, and how to update a tool.
- [CLAUDE.md](CLAUDE.md): all commands, every test, and the architecture in detail; written for AI assistants, useful to people too.
- [GLOSSARY.md](GLOSSARY.md): the vocabulary.
- [adr/](adr/): the decisions, and why.

## License

Project code: Apache-2.0 (`LICENSE`). Upstream code and docs, including their copies in
`modules/*/impl/`, `modules/*/docs/` and `modules/*/overrides/`: LGPL-2.1 with exception (see `XMen/`).
