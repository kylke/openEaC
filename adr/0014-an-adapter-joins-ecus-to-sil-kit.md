---
status: accepted; built in `silkit-adapter/` (#135)
---

# An adapter of its own joins an ECU Application to SIL Kit

[SIL Kit](https://github.com/vectorgrp/sil-kit) (Vector and Synopsys, MIT) is a library through which programs share simulated buses and one clock. Until now an ECU Application reaches SIL Kit's buses only through the Network Simulator, which joins them itself. Whoever has other tools for the Rest of Bus should not need the Network Simulator.

The Step protocol (ADR-0013) was made for this: whoever speaks it owns the clock. The **SIL Kit Adapter** is a second Clock Side, which follows SIL Kit's clock.

```
Door ── Step protocol ── SIL Kit Adapter ──┐
                                           ├── SIL Kit's buses and clock
      other tools, the Network Simulator ──┘
```

## Decisions

- **It does not need the Network Simulator, not even to build.** Its code starts from the Network Simulator's, cut down to one ECU, and then goes its own way. The Network Simulator keeps its own SIL Kit connection.
- **It lives here first, in `silkit-adapter/`**, with its own build, README and tests, and nothing else here depends on it. It moves to a repository of its own once the Door runs with it and the Step protocol has settled. All it needs from here is `spec/step-protocol.md`, and a built ECU Application with its ECU Manifest.
- **One adapter runs one ECU.** Each ECU then has its own name on SIL Kit, like any other tool, and the adapter stays simple.
- **It starts the ECU, shows its console and ends it.** It reads the ECU Manifest for the ECU's name, its buses, its command and its pipes. The format stays the Network Simulator's; the adapter only reads it, and not the network it names.
- **All start together.** The adapter takes part in SIL Kit's virtual time in the mode "coordinated": SIL Kit's system controller is given the names of all the programs. In the other mode each would join at another time in every run.
- **Runs are repeatable, if the other tools do the same in every run.** The Frames of others are given to the ECU in the order of the time they were sent at, then of the buses, then of the ids. One sent exactly when a Step starts waits for the next Step, because SIL Kit does not promise whether it has arrived.
- **How a run ends.** Ctrl-C, or another tool that stops the run, ends it for everybody, with status 0. A tool or an ECU that crashes ends it with status 1. An ECU that resets itself goes on, as a real one would.
- **Rust, with two libraries**: one loads the user's `libSilKit.so` at run time through SIL Kit's C API, one reads the manifest. SIL Kit is not needed to build the adapter.
- **Tested with the real SIL Kit**, at a fixed version, in a CI job of its own. It stays out of the Dev Container, as the adapter will leave this repository.

The first version has no Rest of Bus and no Trace (the Network Simulator can join the same buses for them), no pacing at real time, no CAN FD, and does not join an ECU that is already running.

## Considered Options

- **Building on the Network Simulator's libraries**: less code, but the adapter could not be built without that repository, and would follow its changes.
- **Python**: the least code to read. But SIL Kit calls the program from its own threads, and mistakes there, or in a call of its C API, show only when it runs. The Rust code for this exists and is tested.
- **C++**, SIL Kit's own language: everything would be new, and it would be a third language for programs on the host.
- **One adapter for several ECUs**: fewer programs to start, but the ECUs would share one name or need several participants in one program, and the adapter would have to run several ECUs in each Step.
- **SIL Kit inside the emulated ECU**: SIL Kit is a library for the host.

## Consequences

- Two programs speak SIL Kit and the Step protocol, so a fix in one may be needed in the other. SIL Kit promises to keep its C API's binary interface, and both check the Step protocol against the test vectors of its spec.
- A Frame reaches another program one Step after the one it was sent in, as between two ECUs in the Network Simulator, when both have Steps of the same size.
- A tool that does not follow SIL Kit's virtual time is not supported: the run does not wait for it.
