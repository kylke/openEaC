# mps2-an386 drivers (MCAL)

Drivers of the `mps2-an386` Target for Modules whose hardware layer Upstream does not ship.

## CAN: `CanSim`

A simulated CAN controller behind the AUTOSAR CAN Driver API (`include/Can.h`), compiled with the CanIf Module of each Application (`modules/CanIf/CanIf.cmake`). One controller, `CAN0` in the Target Description (`target.star`): id 0, transmit object 0 (HTH), receive object 1 (HRH, accepts every frame; CanIf filters in software). Classic CAN, up to 8 bytes.

`src/CanSim.c` is the controller; the far end of its bus depends on the kind of Application (adr/0008), and the build picks it (`EXS_CAN_SOURCES_<KIND>` of `exs::target_can`):

| Application | Far end | Source |
|---|---|---|
| Scenario | the Scenario code, inside the ELF: `CanSim_TakeTx`, `CanSim_Inject` (`include/CanSim.h`) | `src/CanSim_Scenario.c` |
| ECU Application | a **Bus Channel**: CMSDK UART1, out of the emulator | `src/CanSim_Channel.c` |

The Os Config installs the controller's interrupts (`can_controller(rx_irq, tx_irq, isr_priority)` in `target.star`: UART1 Rx and Tx, priority 3) as category-2 ISRs calling `Can_CAN0_RxInterrupt()` and `Can_CAN0_TxInterrupt()`. Only the Bus Channel enables them.

## Bus Channel

The protocol is `spec/bus-channel.md` (version 1); `src/CanSim_Channel.c` implements its ECU side. What this Target adds:

- **UART.** CAN controller `id` N is CMSDK UART N+1 (UART0 is the console). `exs_target_ecu_emulator()` in `target.cmake` serves it as the QEMU chardev `canN` on the socket `<build>/apps/<app>/<app>.canN.sock`, with `server=on,wait=on`; only `can0` is wired, since the Target has one controller. Emulated time runs with `-icount shift=auto,sleep=on`: it keeps up with the host clock while the ECU is idle.
- **Interrupts.** The UART's Rx and Tx interrupts are the controller's (`target.star`); the Rx interrupt decodes the records, the Tx interrupt sends the queued records one byte at a time.
- **Time.** `time_us` comes from CMSDK TIMER1 (25 MHz, free-running, started by the MCU Layer). Its 32 bits wrap every 171 s; the driver extends it at each frame sent, so frames sent more than 171 s apart lose the wraps in between.
- **Queue.** 8 records waiting to go out; `Can_Write` returns `CAN_BUSY` when they are all waiting.
