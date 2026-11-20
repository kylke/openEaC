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

The contract with every tool on the bus side of an ECU Application (Black-box Tests, the network simulation tool). Protocol version 1.

**Conventions.** CAN controller `id` N is CMSDK UART N+1; UART0 is the console. The emulator serves UART N+1 on the Unix socket `<build>/apps/<app>/<app>.canN.sock` (chardev `canN`) and waits for a client on every channel before it starts the CPU (`exs_target_ecu_emulator()` in `target.cmake`; `run-<app>` uses it). Emulated time runs with `-icount shift=auto,sleep=on`: it keeps up with the host clock while the ECU is idle.

**Records.** Each direction is a stream of records. A record is COBS-encoded and followed by one `0x00` byte, so a reader can resynchronize on any `0x00`. Integers are little endian. A record starts with its type:

| Type | Name | Direction | Fields after the type |
|---|---|---|---|
| `0x00` | hello | ECU → bus | `protocol_version: u8` (1), `controller_id: u8` |
| `0x01` | frame | both | `can_id: u32`, `flags: u8`, `length: u8` (bytes, 0 to 8), `time_us: u32`, then `length` data bytes |

- **hello** is the first record the ECU sends on each Bus Channel, when CanIf initializes the driver (`Can_Init`). A tool refuses a `protocol_version` it does not know.
- **frame**: `can_id` without flag bits (11 or 29 bits); `flags` bit 0 = extended id, bit 1 = remote frame. `length` is in bytes, not a DLC, so CAN FD can come without a new layout.
- **time_us** is the ECU's time when it handed the frame to the driver (`Can_Write`), in µs since `Can_Init`, from CMSDK TIMER1 (25 MHz, free-running, started by the MCU Layer). It is extended in software at each frame sent, so it skips the 171 s periods in which the ECU sends nothing. In frames sent to the ECU, it is ignored (send 0).
- The ECU confirms a frame to CanIf (`CanIf_TxConfirmation`) once the last byte of its record is handed to the UART. It holds 8 records; `Can_Write` returns `CAN_BUSY` when they are all waiting. Stopping the controller drops the frames not yet started.
- The ECU drops received records that do not decode, frames longer than 8 bytes, remote frames and unknown types; frames received while the controller is not started are dropped too (no CanIf indication).
- Acknowledgement, arbitration, bus-off and error frames belong to the bus side; they can come as new record types and a new protocol version.
