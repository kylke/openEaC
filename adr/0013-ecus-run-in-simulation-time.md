---
status: accepted, amends ADR-0008 (its Time decision); built in steps (so far: the protocol, the CAN driver and the Black-box Tests), until which ECU Applications run as ADR-0008 says unless started with `--step`
---

# ECU Applications run in simulation time, one step at a time

ECU Applications run with `-icount shift=auto,sleep=on` (ADR-0008): each ECU's clock tries to keep up with the computer's. On a slow or busy computer this goes wrong: Frames are lost, tasks get too few instructions per millisecond, and no two runs are the same. The Black-box Tests also take as long as the time they simulate.

**Simulation time** is one clock for a whole Simulation: the ECUs and everything around them. It moves on only when every ECU has finished its **step**, so a slow computer makes the run slower, never different. The goals, in this order: repeatable runs, faster tests, no lost Frames with several ECUs, and tools that use SIL Kit's virtual time.

The Network Simulator's side is its adr/0007.

## Decisions

- **The step protocol.** The program that drives an ECU tells it "here are your Frames, run until time T"; the ECU answers "done, here are mine". This repository owns the protocol (`spec/step-protocol.md`), as it does the Bus Channel's, and nothing in it depends on the Network Simulator: whoever speaks it owns the clock. That is the Network Simulator today, and can be SIL Kit's shared clock without it (#135).
- **The ECU stops its own clock.** At the end of a step, the Target's simulated CAN driver reads the next message from a pipe on the host, through Arm semihosting. The emulator is stopped until that read returns, and its clock with it. This works on an unmodified QEMU. A timer interrupt ends the step, so a step ends a few µs late, and later still when the ECU has interrupts disabled; the ECU reports the time at which it really stopped, and the next step ends at its own T.
- **Frames travel in the step messages**, all buses of an ECU in one exchange, and not on the Bus Channel's socket: bytes on the socket are sometimes not there yet when the step ends. Each Frame keeps the time at which the ECU sent it.
- **One build.** The same ELF runs in simulation time or as today; how it is started decides.
- **A fixed CPU speed**: `-icount shift=N,sleep=off`, not `shift=auto`, which follows the computer's speed. N is 5 on `mps2-an386`, about 31 million instructions per second.
- **The idle task keeps running.** Letting it wait for an interrupt (`wfi`) makes runs faster, but then QEMU moves the clock itself, and on a busy computer some steps ended up to 3 µs off.
- **No timeout.** An ECU that waits for its next step waits for ever, so a breakpoint anywhere stops everything and loses nothing. The driving program can end, and another can take over.
- **The step size belongs to the driving program**: the protocol only says "run until T".
- **Today's way goes later.** Simulation time comes next to it, becomes the default once the Black-box Tests run on it, and then the Bus Channel's socket and `shift=auto,sleep=on` are removed.

Module Tests do not change: they have no bus (ADR-0010) and are already deterministic.

## Considered Options

- **A QEMU plugin that controls the clock**: needs no code in the ECU and stops exactly at T. But Fedora's QEMU is built without plugins, so the dev container and every Host Run would need a QEMU of their own.
- **QEMU's debugger or monitor interface** (gdb stub, QMP `stop`/`cont`): neither stops at a given emulated time.
- **Frames on the Bus Channel's socket, only the clock in the step messages**: the driver would change less, but Frames would arrive in a different step from one run to the next.
- **`-icount shift=N,align=on`** alone: each ECU stays consistent with itself, but ECUs are not kept in step with each other, and the run is not repeatable.
- **Renode**: has synchronized time built in, but would be a second emulator, with a Target of its own.

## Consequences

- The prototype (kylke/openEaC_netSim#35) ran the real Door this way, unchanged but for its CAN driver, and repeated every step to the clock tick on an overloaded computer. Its report has the figures.
- A Frame from one ECU reaches another one step later at the earliest.
- Running faster than real time depends on the computer, the number of ECUs and the step size: small steps cost the most.
- The simulated CAN driver grows a second way to exchange Frames until the first is removed.
- A Target needs an emulator with semihosting that can read a host pipe.
