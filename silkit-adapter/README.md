<!-- SPDX-License-Identifier: Apache-2.0 -->
# SIL Kit Adapter

`silkit-adapter` joins one openEaC ECU Application to the CAN buses and the clock of [SIL Kit](https://github.com/vectorgrp/sil-kit), without the Network Simulator (netsim).

```
Door ── step protocol ── silkit-adapter ──┐
                                          ├── SIL Kit's buses and clock
                           other tools ───┘
```

Why it is a program of its own: [ADR 0014](../adr/0014-an-adapter-joins-ecus-to-sil-kit.md). It lives here for now, and will move to its own repository.

## What you need

- Linux and Rust 1.95 or newer.
- SIL Kit 5: unpack a [release](https://github.com/vectorgrp/sil-kit/releases). The adapter is built without it, and loads its `lib/libSilKit.so` when it starts.
- A built ECU Application, such as the Door.

```bash
cargo install --locked --path silkit-adapter
```

## Running the Door

From the root of this repository, with SIL Kit in `~/SilKit`:

```bash
~/SilKit/bin/sil-kit-registry &
```

```bash
~/SilKit/bin/sil-kit-system-controller Door Bcm &
```

```bash
silkit-adapter --manifest testbed/apps/door/door.ecu.json --bus Body=CAN1 --library ~/SilKit/lib/libSilKit.so
```

- The **registry** is how programs find each other.
- The **system controller** starts them all together: give it the name of every program that takes part, here the Door and a tool named `Bcm`.
- The **adapter** starts the ECU, shows its console, and ends it. Run one adapter for each ECU. `door.ecu.json` is for a build in the dev container, `door.host.ecu.json` for a Host Run.

The other tool uses the same registry, the CAN network `CAN1` and SIL Kit's virtual time. The clock starts when all are there; if it has not after 1 s, a note says what is missing.

| Option | |
|---|---|
| `--manifest FILE` | The ECU's [ECU Manifest](https://github.com/kylke/openEaC_netSim/blob/main/spec/ecu-manifest.md), of which the adapter reads the name, the command, the buses and the pipes. It checks only these; netsim checks the whole format. |
| `--bus BUS=NAME` | A bus's name on SIL Kit, when it is another. Repeat it for several. All the ECU's buses are joined. |
| `--registry URI` | Default `silkit://localhost:8500`. |
| `--name NAME` | The ECU's name on SIL Kit. Default: the manifest's. |
| `--step-size MS` | The size of a Step, from 0.1 to 1000. Default 1. |
| `--library FILE` | `libSilKit.so`. Default: the one in the system's library folders. |

The console goes to stdout, the adapter's notes to stderr.

## The clock

The ECU runs one Step at a time, each when SIL Kit grants it. A Frame reaches the other side in the first Step that begins after it was sent: with Steps of the same size, the one after. Frames of several programs are given to the ECU in the order of the time sent, then of the buses in the manifest, then of the ids (11-bit ids first). So two runs are the same, if the other tools do the same each time.

| The run ends | Exit status |
|---|---|
| with Ctrl-C, or when another tool stops it: it ends for everybody | 0 |
| because the ECU ended or a tool crashed, or it could not begin: a note says why | 1 |
| before it began, for a mistake on the command line | 2 |

An ECU that resets itself goes on, with a note.

## Limits

- **Rest of Bus and Trace:** none. netsim can join the same buses for them, as one more tool.
- **Tools without SIL Kit's virtual time** are not supported: the run does not wait for them.
- **Classic CAN data Frames only.** Others, and those with an id out of range, are dropped; the first one is noted.
- **An ECU that already runs** cannot be joined. To debug one, use netsim's `--attach`.
- **Killing the adapter with `SIGKILL`** leaves its ECU standing still: end that with `SIGKILL` too.

## Developing

One loop (`main.rs`) reads one queue of events. SIL Kit's calls (`silkit.rs`, `api.rs`) and the ECU's messages (`ecu.rs`, `step.rs`) only put events in it.

In `silkit-adapter/`:

```bash
SILKIT_DIR=~/SilKit cargo test
```

The tests run the adapter on the real SIL Kit, with a small C program as the other tool (`cc` and Python are needed), and in one test with SIL Kit's own `SilKitDemoCanReader`. Without `SILKIT_DIR` they are skipped, as are the two with the Door when it is not built. `SILKIT_ADAPTER_REQUIRE_ALL=1` makes a skipped test fail, as in CI (`.github/workflows/silkit-adapter.yml`).

netsim has code for the same jobs. A change here may be needed there too: [MAINTAIN.md](../MAINTAIN.md#changing-the-sil-kit-adapter-or-its-counterpart-in-netsim) says which files belong together.
