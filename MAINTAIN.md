<!-- SPDX-License-Identifier: Apache-2.0 -->
# Maintaining openEaC

How to grow this repository without breaking what it promises. Vocabulary is in `GLOSSARY.md`, decisions are in `adr/`, and commands and layout are in `CLAUDE.md`. This file gives the order of the work and the definition of done for each kind of change.

The rules that hold for every change:

- Upstream is read-only (`adr/0004`). Never edit `XMen/`, `docs/`, `modules/*/impl/` or `modules/*/docs/`. To change Upstream behaviour, use an Override, the Integration Glue or the Config.
- The Config Generator knows no Domain and no Module (`adr/0005`). If adding a Module seems to need a change in `generator/src/`, it is a new native or a fix, never Module knowledge.
- Follow AUTOSAR's features, not its parameters one by one (`adr/0006`).
- Validation comes before Generation (`adr/0012`): every constraint is a Rule with a test that makes it fail.
- Generated Configs are committed and never edited by hand.
- Done means the full `../tools/dev cmake --workflow --preset mps2-an386` in `testbed/` passes, and so does `mps2-an386-o2`, the tests on the Target built optimised. A Host Run is not the reference.

## Adding an AUTOSAR Module

### 0. Decide before writing code

- **Which Module, and why now?** Prefer the next one an ECU Application needs, and add Modules in dependency order. A Module nothing uses can only be tested by its Module Test.
- **Library Module or configured Module?** A Library Module (Bfx, E2E, IStdLib) has no Config and no `generator/`. It is built once and shared, or once per Application when it depends on a configured Module (E2E on Crc). A configured Module has a Module Generator and is built once per Application. A library with a Config is a configured Module too (Crc: its Config chooses the routines).
- **Which Domain owns its Config Source?** Most Modules read an existing Domain:
  - `development` for Det-like reporting.
  - `communication` for the COM stack.
  - `os` for the kernel.
  - `target` for hardware.

  Add a Domain only when the Module brings a new kind of thing to declare, and add a Module-specific built-in only when no Domain fits. A built-in describes the ECU and is never named after the Module.
- **Read the Upstream code first.** Upstream ships no example Config, so the Config Contract is what the `.c` files actually read. Write it down as you learn it (step 5).

### 1. Copy Upstream

1. Create `modules/<Name>/module.toml`:
   ```toml
   # SPDX-License-Identifier: Apache-2.0
   [module]
   name = "<Name>"
   depends = ["Common", ...]      # always built and linked with it; one line only (CMake reads it)
   uses = [...]                   # linked only when the Application has them; one line only

   [upstream]
   code_revision = "<XMen/ commit>"   # the same revision as the other Modules, unless there is a reason
   code = ["BSWCode/<Name>"]
   docs_revision = "<docs/ commit>"
   docs = "<Name>"                   # its folder in the Module Reference Manual
   ```
   Names are letters, digits and underscores in quotes. CMake refuses any other form.
2. `../tools/dev python3 ../tools/gather-upstream <Name>` writes `impl/` and `docs/`. Commit them as they come.
3. `upstream-copies-up-to-date` now guards the copy.

### 2. Build it

1. Write `modules/<Name>/<Name>.cmake` with `eac_module(<Name> SOURCES impl/... INCLUDES impl/... LINK eac::integration)`. `modules.cmake` finds every `modules/*/` folder, so there is nothing to register.
2. Add its Integration Glue to `testbed/integration/include/`: `<Name>_MemMap.h` and `SchM_<Name>.h` (exclusive areas through the OS, as `SchM_CanIf.h` does), plus any project header Upstream expects.
3. If an Upstream header must be replaced, put the copy in `overrides/include/` and give the reason in the README's "Overrides" section. This is a last resort.
4. Upstream code builds with warnings shown but never as errors (`EAC_MODULE_UPSTREAM_OPTIONS`). Project code is strict.

### 3. Write the Module Generator (configured Modules only)

In `modules/<Name>/generator/`:

- `module.star`: `generator(reads = [...], generate = ...)`. It reads only the kinds it names, writes only `generated/config/<Name>/` and returns `{file: (template, context)}`. It never writes project files such as ECU Manifests.
- `templates/*.j2`: the `<Name>_Cfg.h/.c` and any other files the Config Contract needs. Templates follow the Upstream MemMap patterns they plug into.
- `rules.star`: the Module's own Rules, such as its limits and the names it reserves (`Det/no-det-names`). A constraint between objects of a Domain belongs in that Domain's `rules.star`. Errors go through `error(obj, msg)` so that they point at the Config Source line.
- Read defaults through the Domain's settings accessor (`development_policy`, `communication_settings`, `os_settings`); never repeat a default.
- To use another Module's derived data, `load("@<Module>", ...)`, which must be in `depends` (as Com and CanIf load PduR's `ecu_frames`).
- Remember starlark-rust's shift: compute powers of two by multiplication.

### 4. Test it

| Test | Where | Proves |
|---|---|---|
| Generator tests | `generator/tests/*.star`, with `a_target()` from `modules/generator_tests.star` | the context each declaration produces, and every Rule made to fail by an `assert_fails` (`--covers` fails otherwise) |
| Alone tests (if it `uses` other Modules) | `generator/tests/alone/*.star` | that it generates without the Modules it only `uses` |
| Module Test (`adr/0010`) | `tests/<test>/`: `CMakeLists.txt` with `eac_add_application(<name>-<test> ... MODULE_TEST)`, `config.star`, `test.c`, committed `generated/` | the Upstream code with this Config, on the Target, without a bus. The test code stands in for neighbouring Modules (`STANDS_IN_FOR`) |
| Domain tests (if a Domain changed) | `domains/<domain>/tests/*.star` | new built-ins and Rules, and errors at the right Config Source line |

Generate the Module Test's Config with `--target config-<name>-<test>` and commit it. `config-<name>-<test>-up-to-date` keeps it in step. Module Tests are found by `eac_add_module_tests()`, so there is nothing to register.

### 5. Document it

- `modules/<Name>/README.md`, in the shape of `modules/Det/README.md`:
  - What it is, its built-ins, its `depends` and `uses`, and what the Application must call itself (no EcuM yet).
  - **AUTOSAR features (`adr/0006`)**: every SWS chapter 10 container and parameter of the AUTOSAR release the other READMEs name, marked `declared`, `derived`, `policy` or `not supported yet` (with why). Add a second table for Upstream features beyond AUTOSAR.
  - **Config Contract notes**: what the Upstream code needs from the Config.
  - **Module Tests**: what each one proves.
  - **Deviations of Upstream from AUTOSAR**: kept as they are; say which ones the tests rely on.
  - **Overrides**: each one and its reason, or "None".
- `CLAUDE.md`: the Module Test name in the `module-tests` command comment, and any new test kind in the test list.
- `README.md`: the Module in the `modules/` row.
- `GLOSSARY.md`: only new domain terms, never implementation details.

### 6. Use it

Add the Module to an ECU Application (`testbed/apps/*`) when it changes what the ECU does on the bus. Then extend the Black-box Tests (`testbed/blackbox/tests/`) to observe the change from outside, through the buses and the console, in simulation time (`run_until`: never `sleep`).

### Definition of done for a new Module

- [ ] `module.toml`, `impl/` and `docs/` written by `gather-upstream`, with no hand edits
- [ ] `<Name>.cmake` and the Integration Glue headers
- [ ] Module Generator, templates and Rules (configured Modules)
- [ ] Generator tests covering every Rule (`--covers` passes), and alone tests if it `uses` Modules
- [ ] At least one Module Test with its committed Config
- [ ] README with the feature table, Config Contract, Deviations and Overrides
- [ ] CLAUDE.md and README.md updated
- [ ] The full `mps2-an386` workflow passes in the dev container

## Other changes

### A new Domain

`domains/<name>/domain.star` contains only `declare()` calls in public functions. Add `rules.star` for Rules, `settings.star` if it has a settings built-in with defaults, and `tests/` with a location test (errors at the Config Source line). A helper the Domain doesn't export starts with `_`. `domain-<name>-tests` is added by itself.

### A new Target

`testbed/targets/<target>/` holds:
- `target.cmake`: CPU flags, `eac::target_platform` (`Platform_Types.h`), `eac::target_os` (Port and MCU Layer), `eac::target_can` (CAN driver), runtime and emulator (`eac_target_ecu_emulator()`: how an ECU Application is started, one Step at a time; `eac_target_debug_emulator()`: the same for a run under gdb).
- `target.star`: the Target Description, with the `step_timer_irq` its CAN driver needs (Simulation time). C code gets its numbers from there, not a copy of them: on `mps2-an386` through `Target_Numbers.h`, which `target.cmake` writes.
- `mcal/`: drivers.
- `tests/`: tests of the Target's own code.

Add `CMakePresets.json` presets (one optimised, as `mps2-an386-o2`), and add `tools/container/Containerfile` ARGs for any new tool. Every Module Test must pass on it.

### A new ECU Application

Create `testbed/apps/<app>/` with its Config Source, ECU Manifests (`<app>.ecu.json`, `<app>.host.ecu.json`) and the network it `implements()`. Add Black-box Tests under `testbed/blackbox/tests/`. If it is a new ECU, the network needs a Network Extension from its Contributor (`testbed/networks/<contributor>/`). The OEM's Delivery is never edited.

### Updating Upstream

1. Move `XMen/` and `docs/` to the new commit.
2. Change `code_revision` and `docs_revision` in every `module.toml`.
3. Run `gather-upstream --all`.
4. Re-read the Config Contract of each Module whose diff touches it.
5. Regenerate every Config.
6. Update the Deviations and the feature tables.

Do it as one change, so that every Module stays on the same Upstream revision.

### Updating a tool

Change the ARG in `tools/container/Containerfile`: `QEMU_VERSION`, `XPACK_GCC_VERSION` with its `XPACK_GCC_SHA256`, or `CLANG_FORMAT_VERSION`. `dev-container-versions` and the Host Run warnings follow. A clang-format update reformats files: run `check-format --fix` in the same change.

### Updating netsim

Push netsim first, then `git -C tools/netsim fetch && git -C tools/netsim checkout <commit>` and commit the submodule. A change to the contract between the repositories goes to openEaC first; netsim then copies it. The contract is:
- `spec/step-protocol.md`
- `domains/communication/network.star`
- `testbed/networks/`
- the `starlark` version in `generator/Cargo.lock`
- the ECU Manifests

The SIL Kit Adapter (`silkit-adapter/`) reads the first and the last too: a change to either changes it as well (next section).

### Changing the SIL Kit Adapter, or its counterpart in netsim

Both programs run an ECU and join SIL Kit, and each has its own code for it, so that neither needs the other (`adr/0014`). **Whoever changes one of these parts looks at the other in the same piece of work**, and says in the pull request what was found there, also when nothing had to change:

| What | Adapter (`silkit-adapter/src/`) | netsim (`rust/`) | How alike |
|---|---|---|---|
| SIL Kit's functions and structs | `api.rs` | `netsim-silkit/src/api.rs` | a copy, but for names in texts and comments |
| The step protocol's records | `step.rs` | `netsim-core/src/step.rs` | the same rules, written twice |
| The step pipes: whole writes, the lock | `ecu.rs` | `netsim-core/src/step.rs` | the same rules, written twice |
| Reading an ECU Manifest | `ecu.rs` | `netsim-core/src/manifest.rs` | the adapter checks only what it reads |
| Starting and stopping the ECU | `ecu.rs` | `netsim-core/src/ecu.rs`, `sys.rs` | the same behaviour, but see below |
| Which Frames from SIL Kit are taken | `silkit.rs` | `netsim-silkit/src/lib.rs`, `netsim-core/src/simulation/run/outside.rs` | the same rules, written twice |
| SIL Kit's clock, and lost programs | `silkit.rs`, `main.rs` | `netsim-silkit/src/clock.rs` | the same behaviour, built differently |
| The order of the Frames in a Step | `main.rs` | `netsim-core/src/simulation/run/clock.rs` | the same for Frames from SIL Kit; netsim adds its own ECUs and the Rest of Bus |

This finds a difference between the two `api.rs`; only names, texts and comments may differ:

```
diff <(rustfmt --edition 2021 --emit stdout --config-path silkit-adapter < tools/netsim/rust/netsim-silkit/src/api.rs) silkit-adapter/src/api.rs
```

These differences are meant:

- The ECU does not inherit SIL Kit's connections: the adapter starts it before it joins; netsim, which starts several after joining, closes them for each command.
- netsim also has the Rest of Bus, the Trace, real-time speed and `--attach`. They do not come to the adapter by themselves (`adr/0014`).

What a change needs:

- **The step protocol** (`spec/step-protocol.md`): the spec and its test vectors first, then the CAN driver (`CanSim`), `tools/clock_side.py` and the adapter in the same change, then netsim with its copy of the spec. The tests of the driver, the adapter and netsim read the vectors.
- **The ECU Manifest's format** is netsim's (its `spec/ecu-manifest.md`): netsim first, then the adapter and the ECU Applications' manifests. The adapter refuses a format it does not know.
- **Another SIL Kit version:** the version and checksum in both CI workflows (`.github/workflows/silkit-adapter.yml` here, `tests.yml` in netsim). For a new major version also compare both `api.rs` with SIL Kit's `silkit/capi/*.h`.
- **A bug in one:** a test there that fails without the fix, then try the same in the other, with the same kind of test. That is how the ECU that lost its `SIGTERM` was found in both.

Done means: the adapter's tests pass with `SILKIT_ADAPTER_REQUIRE_ALL=1`, netsim's with `NETSIM_REQUIRE_SILKIT=1` and `NETSIM_REQUIRE_OPENEAC=1`, and `tools/netsim` names the netsim that has its part.

Should the copies become a burden, share `api.rs` first, as a small crate of its own: it is the only real copy, and knows neither openEaC nor netsim. When the adapter moves to its own repository, this section moves with it.

## Keeping it healthy

- **Every Rule has a failing test.** `--covers` enforces it. Also test the value right at each limit, which must be accepted.
- **Tests that name a Config Source line** (`test_x.star:41:`) break when lines move. Put location tests at the top of their file, or in their own file, and add new tests below them.
- **One PR per change.** No file shared with another open PR, so that each can be merged alone.
- **ADRs** are for decisions that are hard to reverse, surprising, and a real trade-off. Add one when a new Module forces such a choice, for example the first Module that needs a new kind of driver.
