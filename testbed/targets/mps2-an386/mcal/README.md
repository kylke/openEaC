# mps2-an386 drivers (MCAL)

Drivers of the `mps2-an386` Target for Modules whose hardware layer Upstream does not ship.

## CAN: `CanSim`

A simulated CAN controller behind the AUTOSAR CAN Driver API (`include/Can.h`), compiled with the CanIf Module of each ECU Application (`modules/CanIf/CanIf.cmake`). One controller, `CAN0` in the Target Description (`target.star`): id 0, transmit object 0 (HTH), receive object 1 (HRH, accepts every frame; CanIf filters in software). Classic CAN, up to 8 bytes.

`src/CanSim.c` is the controller and the ECU side of its bus, which is outside the emulator (adr/0008). Module Tests have no bus (adr/0010): they never link this driver. The test `cansim-driver` (`tests/driver/`) runs it on the Target, the test playing the OS, CanIf, the interrupts and the clock side: the hellos, the controller states `Can_SetControllerMode` and `Can_Write` accept, its queue (below), confirmations in the order written, and the frames received.

The Os Config installs the driver's interrupts as category-2 ISRs in every ECU Application with CanIf (never in a Module Test), from `target.star`, both at priority 3:
- `Can_StepInterrupt()`, of CMSDK TIMER0 (`target(step_timer_irq, step_timer_isr_priority)`), ends a Step and receives the frames of the next.
- `Can_CAN0_TxInterrupt()` (`can_controller(tx_irq, isr_priority)`) sends the queued frames and confirms them. Its number is that of UART1, which nothing else uses: the driver sets it pending itself. There is no Rx interrupt.

## Simulation time

An ECU Application runs in Simulation time (adr/0013), one Step at a time. The protocol is `spec/step-protocol.md` (version 1); its records are `src/CanSim_Step.c`, pure code, which the test `cansim-step` (`tests/step/`) checks against the spec's test vectors, read from the spec at build time (`tests/step/vectors.py`). The test `door-step` (`tests/step/door.py`) runs the Door from a small Python clock side, `tools/clock_side.py`, without the Network Simulator. What this Target adds:

- **Pipes.** `<build>/apps/<app>/<app>.step.in` (to the ECU) and `.step.out`. The script creates them if missing and holds a lock on `.step.in` while the emulator runs, so a second ECU on the same pipes is refused. `eac_target_ecu_emulator()` in `target.cmake` puts their path on the emulator's command line (`-semihosting-config ...,arg=step=<pipes>`), where `Can_Init` finds it. Without it, `Can_Init` ends the run with a message on the console.
- **Standing still.** The driver reads `.step.in` with Arm semihosting (`runtime/include/Target_Host.h`): the emulator, and its clock, stop until bytes come.
- **End of a Step.** TIMER0 counts down to it. Its interrupt comes a little late: usually 10 µs, about 55 µs at most in the Door, more when the ECU has interrupts disabled for longer. A Step may be longer than the timer's 171 s.
- **CPU speed.** `-icount shift=5,sleep=off`: 32 ns an instruction, whatever the computer does. The OS's idle task must keep running: with `wfi` in it, runs were no longer repeatable (adr/0013).
- **Receiving.** The step timer's interrupt gives CanIf the frames of a Step, about 60 µs each in the Door. When another interrupt waits, it lets it run before the next frame: a batch may take longer than an OS tick, and the OS would lose ticks.
- **Time.** The ECU's clock, in `time_us` and in the hellos and dones, is CMSDK TIMER1 (25 MHz, free-running, started by the MCU Layer), extended to 64 bits by the driver. TIMER1 wraps every 171 s, so the driver also starts timer 1 of the CMSDK dual timer at 25 MHz / 256 (free-running, no interrupt), which wraps every 12.2 h: read alongside, it tells how many times TIMER1 wrapped since the last reading.
- **Queue.** 8 frames: the Tx interrupt writes them to `.step.out` as they come, and those still waiting when a Step ends go out in it. `Can_Write` returns `CAN_BUSY` when all 8 wait. When the controller leaves STARTED, the frames waiting are dropped, unconfirmed.
- **From the host.** The generated `<app>-run` script names the paths of its build. A dev container build's names the container's (`/work/...`, its QEMU): a clock side on the host starts it through `tools/dev` (for example `tools/dev testbed/build/mps2-an386/apps/door/door-run` from the repository root), and finds the pipes at the matching host path. A Host Run's (adr/0011) names the host's and runs directly (`testbed/build/host-mps2-an386/apps/door/door-run`).
- **Debugging.** `<app>-debug` starts the same ECU paused, with gdb: a clock side must drive it (`netsim ... --attach`), and may be started before or after. A breakpoint stops the whole Simulation, and loses nothing. Its time is not exactly that of a run without gdb: each stop and step may move it, usually by less than 0.1 ms, by a millisecond or more on a busy computer (`eac_target_debug_emulator()` in `target.cmake`). An ECU that no clock side drives any more stands still and does not answer gdb: press Ctrl-C twice to leave it. Without a terminal, give gdb its commands as arguments, and without the Network Simulator, let `tools/clock_side.py` drive the ECU; the test `door-gdb` (`tests/step/gdb.py`) does both.
- **Leftovers.** An ECU whose clock side was killed stands still until another takes over or someone ends it. While it stands still, QEMU does not see Ctrl-C or `SIGTERM`: use `SIGKILL`, or send `SIGTERM` and then a hello request, which wakes it.
- **Console.** Something must read the ECU's console as long as it runs. If the clock side also read the console through a pipe and was killed, the ECU waits for ever at its next console output, and the clock side that takes over gets no answer. To take an ECU over, start it with its console in a file or on a terminal.
