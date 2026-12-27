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

## Quick start

Needs `git` and rootless `podman`. Everything else runs in a container. The Black-box Tests need the Network Simulator, the `tools/netsim` submodule ([openEaC_netSim](https://github.com/kylke/openEaC_netSim)). A clone made before the submodule was added gets it with `git submodule update --init tools/netsim`.
On Windows, use WSL: install podman inside the WSL distribution, clone inside the WSL file system (for example `~/src`, not under `/mnt/c`: Unix sockets, which the Bus Channels are, do not work on the Windows drive, and builds there are slow), and run `tools/dev` from a WSL shell.

```
git clone --recurse-submodules https://github.com/kylke/openEaC.git
cd openEaC/testbed
../tools/dev cmake --workflow --preset mps2-an386
```

The first run builds the dev image (Fedora, QEMU, xPack Arm GNU toolchain, Rust), the Config
Generator and the Black-box Tests. Expected end of output: `100% tests passed`.

### Without Podman: Host Run

The Test Bed also builds and tests with the tools installed on the host (Linux or WSL 2), without the container: best effort, since only a run in the container counts as the reference ([adr/0011](adr/0011-host-runs-are-best-effort.md)). Install:

| Tool | Version in the container | Needed for |
|------|--------------------------|------------|
| Arm GNU toolchain `arm-none-eabi-gcc` | `XPACK_GCC_VERSION` in `tools/container/Containerfile`: unpack the same [xPack release](https://github.com/xpack-dev-tools/arm-none-eabi-gcc-xpack/releases) and add its `bin/` to `PATH` | building (required) |
| CMake 3.25+, Ninja, Python 3.11+ | any recent | building (required) |
| Rust 1.95+ (`cargo`) | Fedora's | building (required): the Config Generator and the Black-box Tests |
| `qemu-system-arm` (Debian/Ubuntu: `qemu-system-arm`, Fedora: `qemu-system-arm-core`) | `QEMU_VERSION` | Module Tests, Black-box Tests |
| `clang-format`, exactly `CLANG_FORMAT_VERSION`: `pip install clang-format==<version>` | the same (pinned) | `c-formatted` |

```
cd openEaC/testbed
cmake --workflow --preset host-mps2-an386     # also host-module-tests, host-blackbox
```

A missing build tool stops the configure. A missing test tool skips the tests that need it (ctest lists them as skipped, with the reason), and the configure warns for each version that differs from the container's; `c-formatted` is skipped with another clang-format version, which formats differently (`tools/check-format` refuses it too). The build goes to `testbed/build/host-mps2-an386` (the Config Generator to `build/host-generator`, at the repository's root), apart from the container's, and its `<app>-run` scripts run directly on the host.

## Layout

| Path | What |
|------|------|
| `generator/` | Config Generator (Rust): runs the Domains, validates the Config Source against the Rules of the Domains and Modules, runs the Module Generators and renders the Config |
| `domains/` | Config Source built-ins and their Rules: `target`, `os`, `development`, `communication` |
| `modules/` | One folder per Module (`Os`, `Det`, `Com`, `PduR`, `CanIf`, `Crc`, and Library Modules such as `Common`, `Arti`, `IStdLib`, `Bfx`, `E2E`): Upstream copies, docs, Module Generator with its Rules, CMake, Module Tests (`tests/`) |
| `testbed/` | Test Bed: the CMake project, ECU Applications (`apps/`), networks (`networks/`: the OEM's Network Description (its Delivery) and the Contributors' Network Extensions), Targets (`targets/`), the Module Test Library, Black-box Tests (`blackbox/`) |
| `spec/` | Protocols with tools outside this repository: the Bus Channel (`bus-channel.md`) and the step protocol (`step-protocol.md`) |
| `tools/` | Dev container, `tools/dev`, `tools/gather-upstream`, `tools/check-deliveries`, `tools/check-format`, the Network Simulator (`netsim/`, submodule) |
| `XMen/`, `docs/` | Upstream EasyXMen code and docs (submodules), the source of the Modules' copies |
| `GLOSSARY.md`, `adr/` | Vocabulary and decisions |

## Network Simulator

The Network Simulator (`netsim`) is in its own repository; the Black-box Tests use it as the `tools/netsim` submodule. It runs ECU Applications built here, one Step at a time through the step protocol (or, in host time, as the Bus Side of their Bus Channels), plays the Rest of Bus around them and prints the Trace. It is written in Rust and runs on the host: install it from the submodule with cargo (Rust 1.95+), or take a release binary of netsim; its README has the details. The Black-box Tests do not need it installed: they build its library, `netsim-core`, themselves.

netsim names an ECU under test by its **ECU Manifest** (netsim's `spec/ecu-manifest.md`): the ECU it plays, its network, the command that starts it, which socket is on which bus, and how it runs in simulation time (`step`). Each ECU Application keeps them by hand next to its Config Source: `testbed/apps/door/door.ecu.json` for the container build, `door.host.ecu.json` for a Host Run. A new ECU Application needs its own, and a change to its `implements(buses)` or its Target's controllers needs them updated. For example, around the Door, once the Test Bed is built, from this repository's root:

```
cargo install --locked --path tools/netsim/rust/netsim                         # netsim on your PATH (once, and after moving tools/netsim)
netsim rest-of-bus --manifest testbed/apps/door/door.ecu.json                 # starts the Door in simulation time, plays the Bcm, prints the Trace
netsim rest-of-bus --manifest testbed/apps/door/door.ecu.json --duration 10   # the same for 10 s of simulation time: the same Trace every time
netsim rest-of-bus --manifest testbed/apps/door/door.ecu.json --attach --host-time   # the Door is already running, in host time (e.g. door-debug)
```

netsim starts the Door itself, through `tools/dev` for the container build. `--save door.sim.json` also saves the Simulation, which `netsim run door.sim.json` replays. Run netsim on the host, not inside the container. In host time (`--host-time`) it uses the socket's host path, which a Unix socket limits to 107 bytes: keep the checkout path short enough for `<checkout>/testbed/build/mps2-an386/apps/<app>/<app>.can<N>.sock`.

`netsim gui` serves a GUI on `127.0.0.1`: add ECUs under test by their manifests, start and stop the Simulation, watch its Trace and each ECU's console. netsim embeds the GUI's front end when it is compiled, and a clone does not hold it built: build it on the host, with Node 22 or later (the dev container has no Node), before installing netsim (a release binary holds it already):

```
(cd tools/netsim/gui && npm ci --ignore-scripts && npm run build)
cargo install --locked --path tools/netsim/rust/netsim
netsim gui --manifest testbed/apps/door/door.ecu.json
```

Moving `tools/netsim` to a newer commit needs both again. Without the front end, `netsim gui` serves a page that says how to build it.

## License

Project code: Apache-2.0 (`LICENSE`). Upstream code and docs, including their copies in
`modules/*/impl/`, `modules/*/docs/` and `modules/*/overrides/`: LGPL-2.1 with exception (see `XMen/`).
