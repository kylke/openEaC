# Nightly 2026-12-04 (fifth run, Friday): FIX mode

Task (b): a code comment that contradicts code changed in the last 7 days. The
header of `testbed/targets/mps2-an386/mcal/CanSim/tests/driver/test.c` (added in
`69add05`) said stopping the controller drops "the one on its way out". It does
not: `CanSim_ChannelFlush` (`CanSim.c`) keeps that record and clears its
`confirm`, so it finishes sending, unconfirmed. Only the frames that have not
started going out are dropped, as `spec/bus-channel.md` section 7 says. The
comment now says so. Raised as "noticed, not done" by the earlier run today
(PRs #62 and #63, which touch only `mcal/README.md` and their report).

## Host Run (host-mps2-an386)

| | Before (clean build dir) | After (incremental) |
|---|---|---|
| Workflow, wall clock | 1 m 59 s | 12.6 s |
| ctest total | 12.31 s | 12.19 s |
| Result | 31/33 passed | 31/33 passed |

Slowest tests (before): blackbox 7.04 s, cansim-channel 0.43 s, com-signals
0.31 s, config-door-up-to-date 0.28 s, config-canif-frames-up-to-date 0.24 s,
config-pdur-routing-up-to-date 0.24 s.

Failed both times, environment only: `upstream-copies-up-to-date` and
`c-formatted` stop with "XMen/ has no commit ...": this run does not initialize
the `XMen/` submodule (as the nightly prompt asks). The changed file was checked
with `clang-format --dry-run --Werror` instead: formatted. No test was skipped.

Tool versions differing from the Containerfile: QEMU 8.2.2 (container 10.2).
Same: Arm GCC xPack 15.2.1-1.1, clang-format 22.1.8. Also: CMake 3.28.3,
Rust 1.97.0, Python 3.13.18.

## Noticed, not done

- Two open nightly PRs (#62, #63) make the same change to `mcal/README.md`:
  one of them can be closed.
- As before: in a Host Run without `XMen/`, `upstream-copies-up-to-date` and
  `c-formatted` fail rather than skip. Making them skip would change adr/0011's
  behaviour: a proposal for the owner.
