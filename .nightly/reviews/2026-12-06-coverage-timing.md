# Coverage and timing 2026-12-06 (Sunday, Berlin)

Main at f57e4a3. Host Run (adr/0011), 4 vCPU container. Two nightly PRs open (#65, #66),
under the limit of 2.

## Tool versions

| Tool | This host | Containerfile |
|---|---|---|
| Arm GCC (xPack) | 15.2.1-1.1 | 15.2.1-1.1 |
| clang-format | 22.1.8 | 22.1.8 |
| QEMU | **8.2.2** | 10.2 |
| CMake | 3.28.3 | - |
| Rust / cargo | 1.97.0 | - |

These match the runs of 2026-12-05, so their timings can be compared.
`cargo llvm-cov` is not installed.

## Timing

### The suite (ctest `host-mps2-an386`)

- First `cmake --workflow --preset host-mps2-an386` of this session (cold cargo tree,
  empty testbed build directory): 137.7 s wall clock, ctest 15.89 s, 31/33 passed.
- ctest alone, 3 runs: 14.22 / 13.84 / 14.26 s, **median 14.22 s**.
- `upstream-copies-up-to-date` and `c-formatted` fail in every run because `XMen/`
  is not initialized ("XMen/ has no commit a226845..."). No test was skipped.

Ten slowest tests (baseline run, s): blackbox 7.67, cansim-channel 1.01,
generator-Com-tests 1.00, domain-communication-tests 0.88, generator-Os-tests 0.62,
generator-PduR-tests 0.55, com-signals 0.37, config-door-up-to-date 0.31,
config-canif-frames-up-to-date 0.30, generator-unit-tests 0.27 (and
config-com-signals-up-to-date 0.27). The `generator-unit-tests` time is the whole
`cargo test` of eac-config (27 tests after this run's additions, 0.09 s inside cargo).
The `blackbox` time is its `cargo test` (9 tests, serialized on one Door).

### The fixed measurements (3 runs each, median)

| Measurement | Runs | Median |
|---|---|---|
| `eac-config generate` Door `--check` (debug build) | 0.417 / 0.312 / 0.343 s | 0.343 s |
| same, 3 rounds of 5 runs (method of 2026-12-05) | 320 / 323 / 305 ms | **320 ms** |
| configure + build `host-mps2-an386`, empty testbed build dir, warm cargo tree | 4.31 / 4.35 / 4.27 s | 4.31 s |
| `ctest --preset host-module-tests` | 0.69 / 0.71 / 0.65 s | 0.69 s |
| `ctest --preset host-blackbox` | 7.19 / 7.13 / 7.21 s | 7.19 s |

The configure-and-build time leaves out the cargo builds (the cargo tree lives in
`build/host-generator`, outside the testbed's build directory). Next runs should time
it the same way, and record the cold workflow separately as above.

### Regression: Validation made the Starlark work 20 % to 45 % slower

Against 2026-12-05 (same tool versions): ctest total 11.56 / 13.25 s then, 14.22 s now;
generator-Com-tests 0.44 → 1.00 s, generator-PduR-tests 0.19 → 0.55 s,
generator-Os-tests 0.41 → 0.62 s, domain-communication-tests 0.67 → 0.88 s.

To rule out the host, both commits measured now, on this host, same script
(3 rounds of 5 runs, median of the round medians), debug eac-config of each commit:

| | 4830b81 (2026-12-05) | f57e4a3 (main) | |
|---|---|---|---|
| Door Config `--check` | 269 ms | 320 ms | **+19 %** |
| Com's generator tests (`eac-config test`) | 468 ms | 667 ms | **+43 %** |

Between them: dd25a62 "Validation before Generation, through declared Rules
(adr/0012)" and c5c7789. Probable cause (a complexity argument, not profiled):
`Engine::run_stage` calls `call_with_objects` once per Rule, and each call makes a fresh
heap and converts the objects of the kinds it reads to Starlark again. There are 48
Rules now, where there were 4 Domain `_check`s and one call per generator. In the
tests, every `generate()` validates first, so each test pays for every Rule again.
Rules that call PduR's `ecu_frames` also recompute it each time.

Proposal (not done: `generator/src/engine.rs` is changed by open PR #65): run every
Rule of a stage in one heap and one evaluator, with the objects converted once per
kind (finding 9 of the 2026-12-05 review). Measure with the script above. Effort M,
risk low to medium (the `unsafe` heap handling in `call_with_objects`). Finding 2 of
that review (optimize the dependencies of the debug build) would hide this cost
too: Starlark there runs 10× to 40× faster.

## Coverage

### Config Generator (`generator/src/`)

No coverage tool. `cargo llvm-cov` could run on a host where it is installed
(`cargo install cargo-llvm-cov` plus `rustup component add llvm-tools`, then
`cargo llvm-cov --locked` in `generator/`), without changes to the project.

What the 23 tests on main reach:
- `engine.rs`: 18 tests: locations, the Validation stages, the reads of Rules, loads,
  `hex`, `generator()` once, `parse_files`. Not tested in Rust:
  `is_c_identifier`, `module_test`/`set_module_test` and `source_role` (reached only
  through the Domains' and Module Generators' Starlark tests).
- `render.rs`: 4 tests: `check`, `write`, the `sources` header and strict undefined.
  **Not tested before this run:** the `ljust` and `name_width` filters (the Os
  templates align their names with them) and `template_value` (64-bit, negative,
  float, null, nested values).
- `main.rs`: **no test before this run.** In particular `test --covers`: the gate
  that makes every Rule have a test that makes it fail (adr/0012), used by every
  `domain-*-tests` and `generator-*-tests`.

### Domains and Module Generators (Starlark)

Every one of the 48 Rules (`eac-config rules`) is made to fail by some test: the
`--covers` gate enforces it. The gaps are elsewhere: derived values and defaults
that no test asserts. The full map is below.

### Modules: supported features nothing tests (README feature tables)

| Feature | Where it is set | Gap |
|---|---|---|
| Com and CanIf DevErrorDetect / VersionInfoApi | `Com/generator/module.star:220-221`, `CanIf/generator/module.star:49-50` | no generator test asserts them; no `*_GetVersionInfo` of CanIf, Com or PduR is called (CanIf: open PR #75) |
| Os task `stack_size` → `stack_words` | `Os/generator/module.star:71` | not asserted (open PR #74 adds it) |
| Os StartupHook, ErrorHook | `Os/generator/module.star:147-153` | `ctx.hooks` not asserted (PR #74); os-full only logs the StartupHook |
| OsStatus EXTENDED, UseGetServiceId, UseParameterAccess | `Os/generator/templates/Os_Cfg.h.j2:45,83-84` | no Module Test provokes a service error |
| OsTaskActivation = 1 | `Os/generator/templates/Os_Task_Cfg.c.j2:23` | `E_OS_LIMIT` never checked |
| CanIfTxPduTruncation = TRUE | `CanIf/generator/templates/CanIf_PBcfg.c.j2:38` | no test sends a PDU longer than its Frame |
| ComTxModeTimeOffset = 0 | `Com/generator/templates/Com_PBcfg.c.j2:217` | the cycle of the first transmission is never checked |
| MIXED transmission, alarm `set_event`, `DET_FORWARD_TO_DLT` true | Com, Os, Det generators | generator tests only, no behaviour |

Defaults nothing asserts: `communication(main_period_ms = 10)`, `os(tick_us = 1000)`,
`development(error_detection = True)`, and network.star's `bitrate = 500000`
(netsim's contract: test it, never change it).

### Target code (`testbed/targets/mps2-an386/`)

| Code | Reached by |
|---|---|
| `mcal/CanSim/src/CanSim_Channel.c` | cansim-channel (spec test vectors), cansim-driver, blackbox |
| `mcal/CanSim/src/CanSim.c`: states, `Can_Write`, Tx queue, Tx interrupt | cansim-driver |
| `CanSim.c`: Rx interrupt, `CanSim_Receive`, hello | blackbox only (a Door receiving) |
| `CanSim.c`: `Can_GetControllerErrorState`, `Rx/TxErrorCounter` | nothing (fixed-value stubs) |
| `runtime/` (startup, console, exit) | every Module Test and target test |
| `mcu/` (`Os_Mcu_Core.c`, `Os_Mcu_Timer.c`) | os-full, os-minimal, every Module Test with the OS, blackbox (ECU time) |

## The most important gaps

1. **`eac-config test --covers` had no test** (`generator/src/main.rs`). It guards
   every Rule's test. *Done in this run.*
2. **The template filters and values had no test** (`render.rs` `ljust`,
   `name_width`, `template_value`). *Done in this run.*
3. **The Validation regression above.** Not a coverage gap, but the most valuable
   finding of this run.
4. Com's DevErrorDetect and VersionInfoApi: no generator assertion, no behaviour
   (Com's tests are in open PR #71, so left alone tonight).
5. OsStatus EXTENDED and OsTaskActivation: a Module Test calling `ActivateTask`
   twice on a running basic task should get `E_OS_LIMIT`, and the ErrorHook should see it.
6. CanIfTxPduTruncation: a canif-frames step sending a PDU longer than its Frame.
7. ComTxModeTimeOffset 0: com-signals could check that the first periodic frame
   goes out in the first main function.
8. The defaults above, one `assert_eq` each in the Domain tests.
9. `is_c_identifier` in Rust: a table test next to `hex_*` in `engine.rs`
   (after PR #65 lands).
10. The CanSim Rx path on the Target, without netsim: cansim-driver could feed
    records through `Can_CAN0_RxInterrupt` with a mocked UART, as it already does for Tx.

## Found while writing the tests

`assert_fails` counts a Rule as tested when its message appears anywhere in the
Failure's text, and that text is `<location>: <message> [<rule>]`. So
`assert_fails(f, "config.star")` or `assert_fails(f, "[os/")` makes every Rule failing in
`f` count as tested, though the docstring says "a Rule whose error contains it". It is
not a bug against a written contract, so it is not changed here. Proposal: match the
message part only (`f.message.contains(...)`) in `engine.rs` `assert_fails`, with a
test. Effort S. Not safe to automate (it could turn some of today's `--covers` runs
red, and engine.rs is in PR #65).

## Tests added in this run

- `generator/src/render.rs`: `templates_align_names_and_get_every_json_value`. It
  records that booleans print as `True` (Jinja), which is why templates spell out
  `STD_ON`.
- `generator/src/main.rs`: `covers_passes_when_the_test_files_together_make_every_rule_fail`,
  `covers_names_every_rule_no_test_makes_fail`,
  `covers_counts_only_the_rules_whose_error_is_asserted`,
  `covers_refuses_an_owner_with_no_rule`.

After: `cargo test` 27 passed (23 before), clippy `-D warnings` and `cargo fmt --check`
clean. Host Run 31/33 as before (the same two XMen tests), ctest 14.55 s.
