# CLAUDE.md

## What this is

EasyXMen (iSoft's AUTOSAR OS and BSW) packaged as **Modules**, configured as code by a generic **Config Generator**, and proven in a **Test Bed** that runs on emulated hardware (QEMU). Vocabulary lives in `GLOSSARY.md`; decisions in `adr/` (start with 0002 to 0010).

```
generator/   Config Generator (Rust): knows no Domain and no Module
domains/     Config Source built-ins and the rules between declared objects (Starlark)
modules/     one folder per Module, with its Module Tests; modules.cmake declares them all
testbed/     Test Bed: the CMake project, ECU Applications, Targets, Module Test Library, Black-box Tests
spec/        protocols with tools outside this repository (Bus Channel)
tools/       dev container, tools/dev, tools/gather-upstream, tools/check-deliveries, tools/check-format, netsim/ (submodule)
XMen/ docs/  Upstream submodules: only read by tools/gather-upstream
```

The **Network Simulator** (`netsim`, Python) is its own repository; work on it in its own clone, next to this one (`../openEaC_networkSimulator`). `tools/netsim` is the copy the Black-box Tests use: a submodule pinned at a commit, never edited. To use a newer netsim, push it, then `git -C tools/netsim fetch && git -C tools/netsim checkout <commit>` and commit the submodule.

netsim reads files here and never edits them: it evaluates `domains/communication/network.star` and the networks of `testbed/networks/` by path, keeps a verbatim copy of `spec/bus-channel.md` (its tests fail when the two differ), pins `starlark-pyo3` at the Containerfile's `STARLARK_PYO3_VERSION` (its tests check it; this repository owns the version), and its end-to-end tests run the built Door through `tools/dev`. A change to any of these changes its contract: run its tests (`uv run pytest` in its clone; it finds this repository at `../openEaC` or through `OPENEAC_DIR`).

## Commands

All tools (Arm GCC, QEMU, CMake, gdb, clang-format, Rust, Python) run in the dev container through `tools/dev`, in the container directory matching the current one; it builds the image on first use and rebuilds when `tools/container/Containerfile` changes. The CMake project is `testbed/`:

```
cd testbed
../tools/dev cmake --workflow --preset mps2-an386    # every test on the Target
../tools/dev cmake --workflow --preset module-tests  # configure + build + run the Module Tests (os-full, os-minimal, det-reports, com-signals, pdur-routing, canif-frames, crc-check-values)
../tools/dev cmake --workflow --preset blackbox      # Black-box Tests of the ECU Applications (pytest)
../tools/dev cmake --build --preset mps2-an386       # build only
../tools/dev ctest --preset module-tests -R os-full  # one Module Test (after a build)
../tools/dev cmake --build --preset mps2-an386 --target run-os-full       # run, console on terminal
../tools/dev cmake --build --preset mps2-an386 --target run-door          # ECU Application: waits for a client on build/mps2-an386/apps/door/door.can0.sock
../tools/dev cmake --build --preset mps2-an386 --target config-os-full    # regenerate its generated/config/
../tools/dev build/mps2-an386/modules/Os/full/os-full-debug               # QEMU paused + gdb attached
../tools/dev python3 ../tools/gather-upstream <Module>                    # refresh a Module's Upstream copies
```

Tests (`ctest --preset mps2-an386`): Module Tests (label `module-test`) pass when QEMU exits 0 (semihosting exit from `ModuleTest_Finish()`), hangs time out after 10 s; `config-<app>-up-to-date` fails when a committed Config no longer matches its Config Source; `domain-*-tests` and `generator-<Module>-tests` run the Starlark `tests/*.star` of the Domains and Module Generators (`generator-<Module>-alone-tests` its `tests/alone/*.star`, without the Modules it `uses`); `generator-unit-tests` the Config Generator's Rust tests (`cargo test`); `upstream-copies-up-to-date` fails when a Module's copy of Upstream was edited; `network-deliveries-up-to-date` when an OEM Delivery was edited; `c-formatted` when a project C file is not formatted (`tools/check-format`); `blackbox` runs pytest on `testbed/blackbox/tests` with netsim from `tools/netsim`: ECU Applications started through their `<app>-run` script, seen only through their Bus Channels and console, with timing checked in ECU time (`time_us` of each frame).

## Architecture

- **Config Generator** (`generator/src/`, built by the `eac-config` target of every build into `build/generator/debug/eac-config`): `engine.rs` runs every `domains/*/domain.star`, then the Target Description and the Config Source, then `_check(objects)` of each Domain and `generate(objects)` of each Module Generator; `render.rs` renders the requested templates into `<app>/generated/config/<Module>/` (owned as a whole: write or `--check`). Errors are located at the Config Source line, or at the file of the current role when no Config Source call is on the stack (inside `_check` or `generate`). Natives for Starlark: `declare`, `error`, `hex`, `is_c_identifier`, `modules`, `module_test` (the Application is a Module Test: `--module-test`, passed by `eac_add_application(MODULE_TEST)`), `source_role` (and the `struct` built-in); tests also get `check`, `generate`, `set_module_test`, `assert_eq`, `assert_fails`. Never put Domain or Module knowledge here (`adr/0005`).
- **Domain** (`domains/<name>/domain.star`): public functions are Config Source built-ins and call `declare(kind, ...)`; `_check(objects)` holds rules between objects; `settings.star` (development, communication, os) holds the defaults of its settings built-in and the accessor Module Generators read them with (`development_policy`, `communication_settings`, `os_settings`), so each default is written once. Errors go through `error(obj, msg)` so they point at the Config Source line. Exception: `domains/communication/network.star` is pure Starlark (no natives, no type annotations, `fail()` for errors) so any tool can read the network model: a Network Description defines a value (`BODY = network(language = 1, contributor = "oem", ...)`), each Network Extension a new one from it (`DOOR = extend(BODY, contributor = "door-supplier", ecus = ["Door"], ...)`, which only adds or fills unset fields), and `implements(network = DOOR, ...)` declares the last one (`adr/0008`, `adr/0009`).
- **Module** (`modules/<Name>/`): `module.toml` (`depends`; `uses`: Modules linked only when the Application has them, e.g. PduR uses Com and CanIf; both written on one line, the only form CMake reads; Upstream paths and revisions), `impl/` and `docs/` (Upstream copies, written only by `tools/gather-upstream`, never edited: `adr/0004`), `overrides/include/` (shadowed Upstream headers, with the reason in the Module README), `generator/` (`module.star` with `generate(objects)`, `templates/*.j2`, `tests/`), `<Name>.cmake` (declaration via `eac_module()`), `tests/<test>/` (Module Tests, adr/0010: `eac_add_application(<module>-<test> ... MODULE_TEST)` with a `config.star` and `test.c`, registered by `eac_add_module_tests()`; the test code stands in for the neighbouring Modules, `STANDS_IN_FOR`, which stay configured but are not built, and CanIf's test plays the CAN driver, `CAN_DRIVER`; no bus). A Module with a generator is built once per Application; one without is built once and shared. Domains and Module Generators can `load("//domains/<path>.star", ...)` (a Domain under `_` names, or they become built-ins: adr/0005); a Module Generator can also `load("@<Module>", ...)` from its `depends`: the Frames an ECU sends and receives, and their ids, come from PduR's `ecu_frames`, used by Com and CanIf.
- **Test Bed** (`testbed/`): `cmake/Eac.cmake` holds the Application helper `eac_add_application(... MODULES ... CONFIG_SOURCE config.star)`, for Module Tests (`MODULE_TEST`) and ECU Applications; every directory under `apps/` is an ECU Application without test code whose buses are Bus Channels (`door`; adr/0008); `networks/` the networks Applications `load()`: one directory per Contributor, each file defining exactly one public network value (`BODY`, `DOOR`: netsim finds it by that rule), the OEM's Delivery (`oem/`, with `delivery.toml`, never edited: `network-deliveries-up-to-date` runs `tools/check-deliveries`) and each Network Extension (`door-supplier/`); `targets/<target>/` holds `target.cmake` (CPU flags, `eac::target_os` naming the Port and the MCU Layer, `eac::target_can` the CAN driver, runtime, emulator), `target.star` (Target Description) and `mcal/` (drivers: on `mps2-an386` the simulated CAN controller `CanSim`, always on a Bus Channel: UART1 served on a socket, protocol in `spec/bus-channel.md`; linked only into ECU Applications); `integration/include/` the Integration Glue (also `Can_GeneralTypes.h`, for every CAN driver); `libs/module-test/` the Module Test Library (on-target checks); `blackbox/` the Black-box Tests (`tests/`, pytest), which play the Rest of Bus with the Network Simulator.
- Generated Configs are committed. Never edit `generated/config/`: change the Config Source, a Domain, a Module Generator or a template, then regenerate.

Each Module's `README.md` holds its Config Contract notes and, for every Module with a Module Generator (the OS too), the AUTOSAR feature table: how each SWS chapter 10 parameter is declared, derived, set by a Policy, or not supported yet (`adr/0006`, e.g. `modules/Det/README.md`). The Config Source follows AUTOSAR's features, never its parameters one by one.

## Code style

Format C with `tools/dev clang-format -i <file>`, or all project C files with `tools/dev python3 tools/check-format --fix` (`.clang-format` is a copy of Upstream's, checked and recopied by `tools/check-format`) and Rust with `tools/dev cargo fmt` in `generator/` (`rustfmt.toml`). Starlark in this repository runs on starlark-rust, where a shift whose result falls between 2^31 and 2^32 comes out negative (`1 << 31 == -2147483648`): compute powers of two by multiplication. Use AUTOSAR types (`uint8`, `boolean`, `Std_ReturnType`) and `u`-suffixed literals; project files carry an `SPDX-License-Identifier: Apache-2.0` header and skip Upstream's MemMap/PRQA ceremony, except Config templates and MCU Layer code, which follow the Upstream patterns they plug into.
