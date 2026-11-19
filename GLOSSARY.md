# EasyXMen Sim

A test and integration environment that builds the EasyXMen OS (and later BSW modules) for emulated hardware, so it can be run and tested on a developer laptop.

## Sources

**Upstream**:
The EasyXMen code and documentation repositories, used read-only at a pinned revision; Modules hold copies of the parts they use.
_Avoid_: vendor code, XMen tree, core

**Module**:
One Upstream OS or BSW module (Os, Det, Com…) packaged in this project as a single folder: the Upstream sources and documentation it uses, its Config Source built-ins, its templates and its build file.
_Avoid_: component, package, plugin, BSW (when the folder is meant)

**Port**:
The upstream, processor-architecture-specific part of the OS (context switch, interrupt entry, MPU), e.g. the Cortex-M port.
_Avoid_: HAL, arch layer

**MCU Layer**:
The board/chip-specific part of the OS adaptation (interrupt controller, system timer) that the Port relies on; for emulated boards it is owned by this project.
_Avoid_: BSP, board support

## Running

**Test Bed**:
The emulated project that builds Applications from Modules on Targets: ECU Applications, and Scenarios that prove the Modules work in a real integration.
_Avoid_: PoC, demo, example project

**Target**:
A specific emulated (or, later, physical) board with its CPU and memory map that an Application is built for, e.g. QEMU `mps2-an386`.
_Avoid_: platform, machine, board (when the build variant is meant)

**Application**:
A concrete program built on top of the OS for one Target, made of its own tasks plus its own Config.
_Avoid_: example, demo, project

**Scenario**:
An Application whose purpose is to check behaviour automatically and report pass or fail; its checks run inside the ELF.
_Avoid_: test case, test app

**ECU Application**:
An Application that implements one ECU of a Network Description and contains no test code; its buses leave the emulator through Bus Channels.
_Avoid_: firmware, ECU image, sim

**Black-box Test**:
A host-side test that runs an ECU Application in the emulator and checks only what it sends on its Bus Channels and console.
_Avoid_: system test, HIL test

## Configuration

**Config Source**:
The project-owned, human-written description of one Application's objects (tasks, Signals, Frames, DIDs…), in domain terms rather than per-module AUTOSAR parameters; the input from which its Config is produced.
_Avoid_: config model, config code, ARXML, ECUC

**Domain**:
A group of related Config Source built-ins (e.g. OS: tasks and alarms; Communication: buses, ECUs, Frames, Signals) and the rules between the objects they declare, independent of any Module; several Module Generators may read the same Domain.
_Avoid_: module (when the built-ins are meant), layer, plugin

**Policy**:
A project-wide Config Source setting that every Module Generator applies to its own Module (e.g. whether BSW modules detect development errors), instead of one parameter per module.
_Avoid_: global config, general settings

**Target Description**:
The facts a Target contributes to every Config built for it (cores, timer frequency, interrupt sources, controllers), so a Config Source names them instead of hard-coding them.
_Avoid_: board config, BSP config

**Config Generator**:
The project-owned tool that turns a Config Source into a Config; it reads no ARXML.
_Avoid_: configurator (that word refers to iSoft's ORIENTAIS tool), AUTOSAR generator

**Module Generator**:
The part of a Module that the Config Generator runs to produce that Module's share of a Config: its checks, derived values and templates.
_Avoid_: plugin, config folder

**Config**:
The C files that describe one Application's OS and BSW objects to the Upstream code it is compiled with.
_Avoid_: cfg, settings

**Config Contract**:
The file names, symbols and semantics that a Config must provide for the Upstream code to build and behave correctly; the interface the Config Generator must honour.
_Avoid_: config API, config format

**Stub Config**:
A hand-written Config that honours the Config Contract, used where the Config Generator does not yet produce one.
_Avoid_: fake config, dummy config

## Network

**Network Description**:
The shared description of the buses, Frames, Signals and ECUs of a vehicle network, including which ECU transmits each Frame; every Application's Config Source loads it for its communication part, and bus-side tools read the same description.
_Avoid_: DBC, communication matrix, network config

**ECU**:
A node of the Network Description; an Application implements at most one ECU, and several Applications may implement the same ECU.
_Avoid_: node, controller, Application (when the network role is meant)

**Frame**:
A message on a bus, with its identifier, length and transmitting ECU, carrying Signals.
_Avoid_: PDU, I-PDU, L-PDU, message

**Signal**:
A named value packed at a fixed position in a Frame, read or written by an Application.
_Avoid_: ComSignal, ISignal

**Bus Channel**:
The byte stream through which an emulated CAN controller's Frames leave the emulator (on `mps2-an386`, a UART exposed as a socket).
_Avoid_: virtual bus, tunnel, CAN socket

**Rest of Bus**:
The other ECUs of a Network Description, simulated on the bus side of a Bus Channel.
_Avoid_: residual bus, restbus, peer

## Integration

**Integration Glue**:
Project-owned files that Upstream expects to exist but that belong to neither a Config nor a Target, such as the OS memory-mapping and tracing headers.
_Avoid_: shims, stubs (a Stub Config is a different thing)
