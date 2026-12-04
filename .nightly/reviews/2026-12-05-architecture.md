# Architecture review 2026-12-05 (Saturday, Berlin)

Scope: the code this repository owns: the Config Generator (`generator/src/`), the
Domains (`domains/`), the Module Generators and their templates
(`modules/*/generator/`), the CMake helpers (`testbed/cmake/`, `modules/modules.cmake`)
and the Black-box Test harness (`testbed/blackbox/`). Upstream, `generated/config/`,
netsim's contract and `tools/netsim` were read only.

Host: Host Run (adr/0011), 4 vCPU container. Arm GCC xPack 15.2.1-1.1 and
clang-format 22.1.8 as in the Containerfile; QEMU 8.2.2 (the container has 10.2);
CMake 3.28.3, Rust 1.97.0, Python 3.13.18. All timings below are on that host,
wall clock, medians of the runs given.

## Baseline (main at 4830b81)

`cmake --workflow --preset host-mps2-an386` from an empty build directory:
1 m 26 s; ctest 11.56 s, 31/33 passed. `upstream-copies-up-to-date` and
`c-formatted` fail because this run does not initialize `XMen/` (as before).

| Test | s | | Test | s |
|---|---|---|---|---|
| blackbox | 7.28 | | config-com-signals-up-to-date | 0.20 |
| domain-communication-tests | 0.67 | | config-canif-frames-up-to-date | 0.20 |
| generator-Com-tests | 0.44 | | generator-unit-tests | 0.19 |
| generator-Os-tests | 0.41 | | generator-PduR-tests | 0.19 |
| com-signals | 0.30 | | generator-CanIf-tests | 0.12 |
| config-door-up-to-date | 0.24 | | (every other test) | ≤ 0.09 |
| config-pdur-routing-up-to-date | 0.21 | | | |

Labels: blackbox 7.28 s, generator 2.37 s, config 1.09 s, module-test 0.53 s.
The Starlark work (generator + config labels, 3.5 s) is the second largest share
after the Black-box Tests.

## Findings, ranked by value / effort

### 1. Config Source loads re-evaluated `domains/` files on every `load()` (done in this run)

- Location: `generator/src/engine.rs`, `UserLoader::load`.
- Problem: a Network Description loads the network model by its path
  (`load("../../../domains/communication/network.star", ...)`). The Config Source
  loader evaluated every such load afresh, and the Module Generators' own
  `load("//domains/communication/network.star")` (Com's `signal_bits`) evaluated
  it a third time. For the Door: `body.star` and `door.star` each, plus Com.
- Evidence: evaluating `network.star` once costs ~31 ms in the debug
  `eac-config` the build uses (a test file loading it: 77 ms; an empty one:
  46 ms). adr/0005 already says the Config Generator "evaluates each such file once".
- Change: a Config Source (or Network Description) loading a `.star` file under
  `domains/` gets the module Domains and Module Generators get, from the same
  cache. Network model files are pure Starlark (no natives), so the result is the
  same. New unit test
  `a_config_source_loading_a_file_of_domains_gets_the_one_evaluated_module`
  (fails without the change).
- Measured, `eac-config generate ... door/config.star --check`, 3 rounds of 5 runs,
  median of the round medians: **248.4 ms before, 191.2 ms after (−23 %)**.
  ctest `config-door-up-to-date` 0.24 → 0.19 s; config label 1.09 → 1.03 s.
- Effort S, risk low. Safe to automate: yes (implemented).

### 2. The Config Generator runs as a debug build: 10× to 40× slower Starlark

- Location: `modules/modules.cmake` (`EAC_CONFIG_GENERATOR` is
  `<target-dir>/debug/eac-config`), every `config-*` and `generator-*`/`domain-*` test.
- Evidence (same host, same sources):

  | Run | debug | release |
  |---|---|---|
  | Door Config `--check` (3 × 5 runs, median) | 191 ms | 20 ms |
  | `domain-communication-tests` file (5 runs) | 679 ms | 16 ms |

  The generator and config labels together are ~3.4 s of the 11.1 s suite; with
  an optimized starlark crate they would be well under 0.5 s.
- Proposed change: optimize the dependencies only, keeping the generator's own code
  debuggable: `[profile.dev.package."*"] opt-level = 2` (or `starlark` alone) in
  `generator/Cargo.toml`. Caveat: the Black-box Tests share the cargo tree and
  compile `starlark` too (testbed/blackbox/CMakeLists.txt). Different profile
  settings mean `starlark` is compiled twice, so the same setting should go into
  `testbed/blackbox/Cargo.toml`. Measure the cold build first: it is the price,
  paid once per build tree (see "Cold build" below).
- Effort S to M (the measuring), risk low (no dependency change). Safe to automate:
  no. It changes the build of both cargo projects and the cold build time, which
  the owner should weigh.

### 3. Black-box Tests are 62 % of the suite and run one Door at a time

- Location: `testbed/blackbox/tests/common/mod.rs` (`ONE_DOOR` mutex),
  `testbed/cmake/Eac.cmake` (`<app>-run`, sockets at
  `<build>/apps/<name>/<name>.canN.sock`).
- Evidence: `blackbox` 7.28 s of 11.56 s. Its 9 tests start a Door each,
  serialized by the mutex because every Door opens the same socket path.
  Two tests also sleep in host time (500 ms, 200 ms).
- Proposed change: let a test choose where its Door's Bus Channels go (e.g. the
  emulator wrapper taking a socket directory from the environment, the default
  unchanged), then drop the mutex so cargo runs the tests in parallel.
  Bound: about the longest test plus QEMU start, around 2 s here.
- Effort M, risk medium: it touches the `<app>-run` script, which the ECU
  Manifests and netsim use, so check it against netsim's contract. Safe to automate: no.

### 4. `ecu_frames` and the Communication `_check` scan every Signal for every Frame

- Location: `modules/PduR/generator/module.star` (`received()`, called twice per
  Frame, plus `with_signals()`); `domains/communication/domain.star` `_check`
  (`receives = [s for s in signals.values() if s.pdu == f.pdu ...]`).
- Problem: O(Frames × Signals) per Application, three times in `ecu_frames` and
  once in `_check`. Not measurable on the Door (a handful of Frames), but an
  OEM's body network has hundreds of Frames and thousands of Signals: ~10^6
  steps in a debug Starlark interpreter, run by Com, CanIf and PduR each (PduR's
  `ecu_frames` is evaluated once, but called by all three generators).
- Proposed change: index the Signals by PDU once (`by_pdu = {}` built in one pass)
  and look them up per Frame. Ids and order are unchanged.
- Effort S, risk low: the ids are checked by `test_ecu_frames_gives_every_layer_its_ids`
  and the `config-*-up-to-date` tests. Safe to automate: yes. Worth doing once a
  bigger network arrives. Add a synthetic large-network timing first, so the gain
  can be shown.

### 5. Every reader of `ecu_frames` repeats the "no ECU" fallback

- Location: Com (2 lines), CanIf (3), PduR (2):
  `tx = frames.tx if frames else []`, etc.
- Problem: `ecu_frames` returns None when the Application implements no ECU, so
  every reader re-derives empty lists. A fourth communication Module
  will copy it again.
- Proposed change: return `struct(ecu = None, tx = [], rx = [], controllers = [])`
  instead of None; Com's `if frames and ...` becomes `if frames.ecu != None and ...`.
  Update the docstring.
- Effort S, risk low (covered by the Module Generators' tests and the alone tests).
  Safe to automate: yes.

### 6. BSW development switches are derived and printed by hand in each Module

- Location: CanIf, Com, PduR `generate()` (`dev_error_detect = policy.error_detection,
  version_info_api = policy.version_info_apis`), Det (version info only); 7 template
  lines `{{ "STD_ON" if x else "STD_OFF" }}`.
- Problem: `domains/development/domain.star` says the policies will be read "by
  every BSW Module Generator". Each new Module copies the same two fields and
  template lines.
- Proposed change: a `bsw_switches(objects)` accessor next to `development_policy`
  in `domains/development/settings.star` returning `struct(dev_error_detect,
  version_info_api)`, and a `std_on` filter in `render.rs` (generic formatting,
  like `ljust`; no Domain knowledge).
- Effort S, risk low. Safe to automate: yes for the accessor; the filter changes the
  generator's template API, so leave it to the owner.

### 7. The Domains repeat the "called more than once" and "already declared" rules

- Location: `domains/{communication,development,os,target}/domain.star`: five
  singleton checks, four hand-written "seen" dictionaries for duplicate names.
- Problem: the same rule is written five times with small differences in order
  (target checks the values first, then the count; the others the reverse) and
  in wording.
- Proposed change: a `//domains/_rules.star` (no built-ins) with `at_most_once(objects,
  kind, call)` and `unique(obj, name, seen, what)`, loaded under `_` names.
- Effort S to M, risk low, but error messages must stay byte-identical (the
  `domain-*-tests` assert them). Safe to automate: only if every message stays the same.

### 8. Powers of two computed by hand in three places

- Location: Com `_mask`, Os `_events` (masks), network.star (netsim's contract,
  not to be touched).
- Problem: the starlark-rust shift workaround (CLAUDE.md) is written twice in the
  Module Generators, each with its own comment.
- Proposed change: one helper in shared Starlark (e.g. `domains/_rules.star` of
  finding 7, or a native `pow2()` next to `hex()` in `engine.rs`, generic).
- Effort S, value low. Safe to automate: yes.

### 9. Declared objects are converted to Starlark values once per call

- Location: `engine.rs` `call_with_objects` → `objects_value`: for each of the
  4 Domains' `_check` and each of the Module Generators' `generate`, every object
  goes JSON → Starlark again on a fresh heap.
- Evidence: a complexity argument only: O((Domains + Modules) × objects). With
  finding 2 done it is negligible; without it, it grows with the network as
  finding 4 does.
- Proposed change: build the objects once into a frozen module after the Config
  Source and pass the frozen value. Effort M, risk medium (heap lifetimes, the
  `unsafe` already there). Not safe to automate. Low priority.

### 10. Host Runs without `XMen/` report two failures that are not failures

- Already in the reports of 2026-12-04; repeated only because it still costs
  every nightly run its "all green". `upstream-copies-up-to-date` and
  `c-formatted` could skip (adr/0011 style) when `XMen/` is not initialized.
  This changes adr/0011's behaviour: the owner's decision. Not safe to automate.

## Cold build

The price of finding 2: cold `cargo build --locked` of eac-config alone, into an
empty target directory, 4 vCPU, once each: **debug 40.8 s, release 75.1 s**
(+34 s, paid once per build tree; incremental builds of the generator's own code
stay fast with `opt-level` set for the dependencies only). Against it, every
configure-and-test cycle saves about 3 s of Starlark, and every `config-<app>`
regeneration about 170 ms.

## Not reviewed this time

Templates line by line (only their shared patterns), `tools/*` scripts, the
Target code (`runtime/`, `mcu/`, `mcal/`): candidates for the next review.
