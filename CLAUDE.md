# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

easyxmen-sim builds the EasyXMen AUTOSAR OS for emulated hardware (QEMU) so it runs and is tested on a laptop. Vocabulary lives in `GLOSSARY.md` (Upstream, Target, Application, Scenario, Config, Config Contract, Stub Config, MCU Layer, Integration Glue); decisions in `adr/`.

`XMen/` and `docs/` are **Upstream**: read-only git submodules (`adr/0001`). Every change lands in this project's own tree; when an Upstream file truly blocks you, shadow it under `overrides/` and record it in `overrides/README.md`.

## Commands

All tools (Arm GCC, QEMU, CMake, gdb, clang-format) run in the dev container through `tools/dev`; it builds the image on first use and rebuilds when `tools/container/Containerfile` changes.

```
tools/dev cmake --workflow --preset os-smoke     # configure + build + run the os-smoke Scenario
tools/dev cmake --workflow --preset mps2-an386   # every Scenario on the Target
tools/dev cmake --build --preset mps2-an386      # build only
tools/dev ctest --preset os-smoke                # one Scenario (after a build)
tools/dev cmake --build --preset mps2-an386 --target run-os-smoke   # run, console on terminal
tools/dev build/mps2-an386/apps/os-smoke/os-smoke-debug             # QEMU paused + gdb attached
tools/dev                                        # shell in the container
```

A Scenario passes when QEMU exits 0 (semihosting exit from `Scenario_Finish()`); ctest times out hangs after 10 s.

## Architecture

A build directory is one **Target**; every directory under `apps/` is an **Application** built for it.

- `targets/<target>/target.cmake` defines what an Application needs from the board: `exs::target_os` (Upstream Port include dirs + `EXS_OS_SOURCES`/`EXS_OS_OWN_SOURCES` properties listing Port and MCU Layer sources), `exs::target_runtime` (startup, linker script, `Target.h`: console + exit) and `EXS_TARGET_EMULATOR`. CPU flags are set there with `add_compile_options`.
- `cmake/upstream/XMen.cmake`: `xmen_add_os()` compiles the Upstream kernel, Port, MCU Layer and the Application's Config into **one OS library per Application**, because the Config is compiled into the kernel.
- `cmake/Exs.cmake`: `exs_add_application()` wires an Application: Config dir, OS library, ELF, `run-<name>`, `<name>-debug`, and a ctest when `SCENARIO` is given. Warning policy lives here: project code `-Werror`, Upstream warnings shown only.
- `apps/<name>/config/` is the Application's Config, laid out as the future Config Generator's output (`adr/0002`) and replaced as a whole. `integration/include/` holds the Integration Glue; `libs/scenario/` the on-target check helpers.

## Config Contract gotchas

Learned by building against the kernel; none is documented upstream:

- The Cortex-M Port requires `ENABLE_CLONE_TECH TRUE`, which makes `Os_SCB_FA_Inf` an array of `Os_SCBType`, while `Os_TCB`, `Os_CCB`, `Os_ACB`, `Os_ECB` stay arrays of pointers.
- `SYNC_POINTS_MAX` must be ≥ 4: StartOS uses sync points 0..3 and panics otherwise.
- Every core needs an idle task in the Config: lowest priority (0), autostart in all modes, never terminates; its id goes in `Os_TASK_IDLE_Inf`. Task ids order: extended tasks, then basic tasks, idle last (`Os_TaskIdRange`).
- Alarm actions are Config-generated callbacks (`Os_AlarmCfg[].AlarmCallback`), and ISR bodies are Config-generated wrappers using `OS_HAL_ISR2_PROLOGUE/EPILOGUE`, installed through `Os_IntInstall`.
- `Os_Core_CfgData.h` is for Port sources only; including it from `Os_CfgData.h` creates an include cycle through `Os_Arch_Irq.h`.
- Application modes are bit masks (`OSDEFAULTAPPMODE` = 0x1). Interrupt priorities are logical: 1 lowest, higher more urgent.
- Initialize Config tables with designated initializers (`.Field = ...`): Upstream structs have `#if`-dependent fields.

## Code style

Format C with `tools/dev clang-format -i <file>` (`.clang-format` links to Upstream's). Use AUTOSAR types (`uint8`, `boolean`, `Std_ReturnType`) and `u`-suffixed literals; project files carry an `SPDX-License-Identifier: Apache-2.0` header and skip Upstream's MemMap/PRQA ceremony, except Config and MCU Layer code, which follow the Upstream patterns they plug into.
