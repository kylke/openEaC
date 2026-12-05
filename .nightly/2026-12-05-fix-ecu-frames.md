# Nightly 2026-12-05 (Saturday, Berlin): FIX mode, ecu_frames without an ECU

## Mode

Saturday is the architecture review, but the review for today was already
written about an hour earlier (PR #65, `.nightly/reviews/2026-12-05-architecture.md`).
A second review the same day would repeat it, so this run falls back to FIX mode.
One open nightly PR (#65), under the limit of 2.

## Task picked: (f), finding 5 of the 2026-12-05 review ("safe to automate")

- (a) Nothing to fix: on `main` (4830b81) 31/33 pass. The other two,
  `upstream-copies-up-to-date` and `c-formatted`, fail only because this run does
  not initialize `XMen/`.
- (b), (c) The commits of the last 7 days (the Rust Black-box Tests, cansim-driver,
  mcal README) had already brought the docs into line. A search for the Python-era
  names (pytest, conftest, starlark-pyo3, test_bus_channel) finds only historical
  mentions, which are correct. `eac-config`'s usage matches `main.rs` and the docs.
- (d), (e) No recently changed code was missing tests, and I found no provable bug.

PduR's `ecu_frames` returned None when the Application implements no ECU, so
each of its readers repeated the same fallback (`frames.tx if frames else []`,
7 lines in Com, CanIf and PduR). It now returns
`struct(ecu = None, tx = [], rx = [], controllers = [])`, and its readers use it
as it is. Com's check for "at least one sent and one received Frame" now tests
`frames.ecu != None`.

New test `test_without_an_ecu_every_layer_gets_no_frames` (PduR's
`test_generate.star`): with no `implements`, Com and CanIf generate with no Frames.
Before this, no test covered the no-ECU path in Com or CanIf. It fails if
`ecu_frames` returns None again (checked by reverting the return line).

## Results

| | Before (main, clean build dir) | After (incremental) |
|---|---|---|
| Workflow, wall clock | 1 m 53 s | 12.5 s |
| ctest total | 13.25 s | 12.22 s |
| blackbox | 7.60 s | 7.03 s |
| generator label (12 tests) | 2.83 s | 2.85 s |
| Result | 31/33 | 31/33 |

In both runs the same two tests fail, for the environment reason above. No test
was skipped. Every `config-*-up-to-date` test passes, so the generated Configs
are unchanged.

Tool versions: Arm GCC xPack 15.2.1-1.1 and clang-format 22.1.8 match the
Containerfile. QEMU 8.2.2 differs (Containerfile 10.2). Others: CMake 3.28.3,
Rust 1.97.0.

## Noticed, not fixed

- Finding 4 of today's review (index the Signals by PDU in `ecu_frames` and the
  Communication `_check`) is still open. It is safe to automate once a
  large-network timing exists to show the gain.
- The proposal to skip the `XMen/` tests in a Host Run is in #61 (the owner's call).
