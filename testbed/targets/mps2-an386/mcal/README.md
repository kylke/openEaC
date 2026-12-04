# mps2-an386 drivers (MCAL)

Drivers of the `mps2-an386` Target for Modules whose hardware layer Upstream does not ship.

## CAN: `CanSim`

A simulated CAN controller behind the AUTOSAR CAN Driver API (`include/Can.h`), compiled with the CanIf Module of each ECU Application (`modules/CanIf/CanIf.cmake`). One controller, `CAN0` in the Target Description (`target.star`): id 0, transmit object 0 (HTH), receive object 1 (HRH, accepts every frame; CanIf filters in software). Classic CAN, up to 8 bytes.

`src/CanSim.c` is the controller and the ECU side of its bus, a **Bus Channel** on CMSDK UART1, out of the emulator (adr/0008). Module Tests have no bus (adr/0010): they never link this driver. The test `cansim-driver` (`tests/driver/`) runs it on the Target with no bus side, the test playing the OS, CanIf and the UART's Tx interrupt: the controller states `Can_SetControllerMode` and `Can_Write` accept, its queue (below) and confirmations in the order written.

The Os Config installs the controller's interrupts (`can_controller(rx_irq, tx_irq, isr_priority)` in `target.star`: UART1 Rx and Tx, priority 3) as category-2 ISRs calling `Can_CAN0_RxInterrupt()` and `Can_CAN0_TxInterrupt()` in every ECU Application with CanIf (never in a Module Test); the driver enables them in `Can_Init`.

## Bus Channel

The protocol is `spec/bus-channel.md` (version 2). Its ECU side is `src/CanSim_Channel.c`, pure code (COBS, the records sent, the records received byte by byte), which `src/CanSim.c` puts on the UART. The test `cansim-channel` (`tests/`) runs it on the Target against the spec's test vectors, read from the spec at build time (`tests/vectors.py`). What this Target adds:

- **UART.** CAN controller `id` N is CMSDK UART N+1 (UART0 is the console). `eac_target_ecu_emulator()` in `target.cmake` serves it as the QEMU chardev `canN` on the socket `<build>/apps/<app>/<app>.canN.sock`, with `server=on,wait=on`; only `can0` is wired, since the Target has one controller (configuring fails when `target.star` declares more). Emulated time runs with `-icount shift=auto,sleep=on`: it keeps up with the host clock while the ECU is idle.
- **Interrupts.** The UART's Rx and Tx interrupts are the controller's (`target.star`); the Rx interrupt decodes the records, the Tx interrupt sends the queued records one byte at a time.
- **Time.** `time_us` comes from CMSDK TIMER1 (25 MHz, free-running, started by the MCU Layer), extended to 64 bits by the driver at each frame sent. TIMER1 wraps every 171 s, so the driver also starts timer 1 of the CMSDK dual timer at 25 MHz / 256 (free-running, no interrupt), which wraps every 12.2 h: read alongside, it tells how many times TIMER1 wrapped since the last frame. Frames sent up to 12.2 h apart keep exact times.
- **Queue.** 8 records waiting to go out, the hello `Can_Init` sends among them; `Can_Write` returns `CAN_BUSY` when they are all waiting. A hello request finding them all waiting is dropped. When the controller leaves STARTED, the frames waiting are dropped, unconfirmed; the one on its way out is still sent, also unconfirmed, and hellos stay (spec section 7).
- **From the host.** The generated `<app>-run` script names the paths of its build. A dev container build's names the container's (`/work/...`, its QEMU): a Bus Side on the host starts it through `tools/dev` (for example `tools/dev testbed/build/mps2-an386/apps/door/door-run` from the repository root), and finds the socket at the matching host path. A Host Run's (adr/0011) names the host's and runs directly (`testbed/build/host-mps2-an386/apps/door/door-run`).
