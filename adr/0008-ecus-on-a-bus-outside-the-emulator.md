---
status: accepted, amends ADR-0005 and ADR-0007; its network model is extended by ADR-0009; its Scenarios are replaced by Module Tests (ADR-0010); the Network Simulator now exists, in its own repository, and the Black-box Tests use it; it names an ECU under test by an ECU Manifest, written by hand; the Network Simulator moved to Rust, and the Black-box Tests are Rust integration tests on its library (#51); its Bus Channels, their record format and its Time decision are superseded by ADR-0013 (simulation time): an ECU Application's buses leave the emulator through the step protocol only, and `spec/bus-channel.md` is gone
---

# ECUs talk to a bus outside the emulator, through Bus Channels

The aim is to build an ECU, not only a Scenario: an ELF holding the OS, the BSW, the Config and the application code, and nothing that tests it. A separate Network Simulator (its own repository, later) will run several such ELFs, simulate the other ECUs of the network and the bus between them, and later bridge to a real bus (CAN, then Ethernet). This project must make that possible now.

So there are two kinds of Application:

- an **ECU Application** implements one ECU of a Network Description and contains no test code. Each CAN controller it uses is a **Bus Channel**: a byte stream the emulator exposes to the host;
- a **Scenario** (ADR-0007) keeps its bus inside the ELF: the Scenario code is the far end of the CAN driver, on the same emulated clock. Scenarios stay: they are deterministic, fast, and see what a black box hides (OS scheduling, Det reports).

ECU Applications are tested by **Black-box Tests** on the host (`testbed/blackbox/`: Rust integration tests, on the Network Simulator's library `netsim-core`; pytest until the Network Simulator moved to Rust): they start the emulator, connect to its Bus Channels and console, play the **Rest of Bus** (the other ECUs, from the Network Description) and check what the ECU sends. They started with a harness of their own, the seed of the Network Simulator; it moved to the Simulator's repository, and the Black-box Tests now use the Network Simulator, whose repository is the submodule `tools/netsim`, pinned at a commit.

## Decisions

- **The Network Description is a plain Starlark value.** `domains/communication/network.star` defines `network`, `bus`, `frame` and `signal` in pure Starlark: no natives, no type annotations, checks reported with `fail()`. A Network Description is a value (`BODY = network(...)`, Signals nested in their Frame) that any Starlark engine can load and read as dicts and lists, with no JSON or DBC export. The Config Generator is one reader: the Communication Domain's `implements(network, ecu, buses)` declares the network's objects, so Module Generators see the same objects as before. This amends ADR-0005, where every built-in records its object through `declare`.
- **Bus Channel on a UART.** On `mps2-an386`, CAN controller `id` N is CMSDK UART N+1 (UART0 is the console), exposed by QEMU as the socket chardev `canN`. The CAN driver stays as simple as possible so that work goes into the layers above it.
- **Record format**, the contract with every bus-side tool, documented in `spec/bus-channel.md` (it was first in the Target's `mcal/README.md`): COBS-framed records starting with a type byte. The first record the ECU sends on each Bus Channel is `hello` (`protocol_version`, `controller_id`); a tool refuses a version it does not know. A CAN frame record holds `can_id: u32 LE`, `flags` (extended, remote), `length` in bytes (so CAN FD fits later) and the data; frames the ECU sends also carry the ECU's time in µs, from a free-running timer of the Target, so periods can be checked in ECU time.
- **Interrupt-driven driver.** Reception and transmission run in the UART interrupts: `Can_Write` queues a record in a Tx ring (`CAN_BUSY` when full) and the frame is confirmed once its last byte is handed to the UART; received records are delivered to CanIf. The OS owns the vector table, so these are category-2 OS ISRs: the Target Description gives each `can_controller` its interrupts and priority, and the Os Module Generator derives the ISRs of the controllers the Application `implements`. Acknowledgement, arbitration and bus-off belong to the bus side and may come as new record types.
- **One driver, two far ends.** The Target's CAN driver keeps one controller implementation behind `Can.h`; the build picks its far end per Application: the Scenario interface (`CanSim.h`) for Scenarios, the Bus Channel for ECU Applications.
- **Time.** Scenarios keep `-icount shift=4,sleep=off` (emulated time, deterministic). ECU Applications run with `-icount shift=auto,sleep=on`: time still follows executed instructions, so ticks cannot pile up, but it keeps up with the host clock while idle, since their peers live on the host and, later, on a real bus.
- **No generated ECU manifest.** How to run an ECU follows from its Target's conventions (controller N ↔ chardev `canN`, console on the first serial port) and its Config Source (`implements`), documented in the Target README. The Network Simulator names an ECU under test by an ECU Manifest, a format it owns (its adr/0002): each ECU Application keeps one per build written by hand next to its Config Source (`apps/<app>/<app>.ecu.json`, `<app>.host.ecu.json` for a Host Run), repeating `implements` and the Target's socket names. Neither the Config Generator nor a Module Generator writes it: a Module Generator writes only its own Module's Config.
- **Bus Channels are CAN only.** Ethernet will use the emulated controller (LAN9118) through QEMU's network back ends, not this record format.

## Considered Options

- **Delete the Scenarios, test only as black boxes**: one way of testing, but loses determinism and visibility of OS and BSW internals.
- **Network built-ins that register objects through the generator's natives** (as in ADR-0005): every other tool would have to reimplement `declare` and `error`, with the caller's file and line, on its own Starlark engine.
- **Export the Network Description as JSON or DBC**: easy for other tools to read, but a second format to keep in step with the Starlark one.
- **Poll the UART from `Can_MainFunction_Read`**: no OS ISR needed, but the throughput depends on how fast QEMU refills a one-byte receive register.
- **Tunnel CAN over the LAN9118 Ethernet controller** (IEEE 1722 ACF-CAN): a standard format, but a larger driver first, and it shares the one NIC with the Ethernet stack to come.
- **A CAN controller model in QEMU** (QEMU `can-bus`, SocketCAN bridge): closest to hardware, but a QEMU fork or out-of-tree device for a Cortex-M board.
- **Renode** (FlexCAN models, CAN hub, synchronized multi-node time): strongest for deterministic multi-ECU runs; kept as an option for the Network Simulator, not needed to define the ECU side.
