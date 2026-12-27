# openEaC

A test and integration environment that builds the EasyXMen OS and BSW modules for emulated hardware, so ECUs can be run and tested on a developer laptop.

## Sources

**Upstream**:
The EasyXMen code and documentation repositories, used read-only at a pinned revision; Modules hold Upstream Copies of the parts they use.
_Avoid_: vendor code, XMen tree, core

**Upstream Copy**:
The Upstream files a Module holds, copied at its pinned revision by a tool and never edited by hand.
_Avoid_: vendored code, fork, snapshot

**Override**:
A project-owned file that shadows an Upstream file of the same name in a Module, for a reason the Module documents.
_Avoid_: patch, fork

**Module**:
One Upstream OS or BSW module (Os, Det, Com…) packaged in this project as a single folder: the Upstream sources and documentation it uses (its Upstream Copy), its Module Generator, its Module Tests and its build file. Config Source built-ins belong to Domains, not to Modules.
_Avoid_: component, package, plugin, BSW (when the folder is meant)

**Library Module**:
A Module without a Module Generator (a library such as Bfx, or shared headers such as Common): it needs no Config, so one build serves every Application.
_Avoid_: lib, utility module

**Feature Table**:
The part of a Module's documentation that says, for each AUTOSAR configuration parameter of the Module, whether it is declared in the Config Source, derived, set by a Policy, or not supported yet.
_Avoid_: parameter list, mapping table

**Port**:
The upstream, processor-architecture-specific part of the OS (context switch, interrupt entry, MPU), e.g. the Cortex-M port.
_Avoid_: HAL, arch layer

**MCU Layer**:
The board/chip-specific part of the OS adaptation (interrupt controller, system timer) that the Port relies on; for emulated boards it is owned by this project.
_Avoid_: BSP, board support

## Running

**Test Bed**:
The emulated project that builds Applications from Modules on Targets and runs their tests: the Module Tests of every Module, and the ECU Applications with their Black-box Tests.
_Avoid_: PoC, demo, example project

**Target**:
A specific emulated (or, later, physical) board with its CPU and memory map that an Application is built for, e.g. QEMU `mps2-an386`.
_Avoid_: platform, machine, board (when the build variant is meant); a build-system target is always called a "CMake target"

**Target Services**:
The small interface every Target implements so that Applications never touch board registers: writing to the console, and ending the run with a status (how a Module Test reports pass or fail).
_Avoid_: HAL, BSP, runtime

**Simulated Controller**:
A CAN driver of an emulated Target that plays a CAN controller, since the emulator has none; its bus is a Bus Channel or, in Simulation time, played by the Clock Side.
_Avoid_: virtual CAN, fake driver

**Application**:
A concrete program built on top of the OS for one Target, made of its own tasks plus its own Config.
_Avoid_: example, demo, project

**Module Test**:
A white-box test of one Module: an Application whose checks run inside the ELF, with only the Modules it needs and no bus; it lives in its Module.
_Avoid_: Scenario, unit test

**Stand-in**:
Test code that takes the place of a Module next to the one a Module Test checks, defining the functions the checked Module calls; that Module is configured but not built.
_Avoid_: mock, stub, fake

**Module Test Library**:
The on-target functions Module Tests use to check behaviour and report one pass or fail verdict.
_Avoid_: Scenario Library, test framework, helpers

**ECU Application**:
An Application that implements one ECU of a Network Description and contains no test code; its buses leave the emulator through Bus Channels or, in Simulation time, the Step protocol.
_Avoid_: firmware, ECU image

**Black-box Test**:
A host-side test that runs an ECU Application in the emulator and checks only what it sends on its buses and console, in simulation time.
_Avoid_: system test, HIL test

**Network Simulator**:
The Bus Side tool in its own repository that plays the Rest of Bus around one or more ECU Applications from the network model and shows the Frames on the bus (the Trace).
_Avoid_: network simulation tool, rest-bus tool, CANoe

**Dev Container**:
The container image holding every tool the project needs (compilers, emulator, build tools), in which commands run for a reference result: a test result counts when it ran there.
_Avoid_: toolchain image, build box

**Host Run**:
A build and test run of the Test Bed with the tools installed on the host instead of in the Dev Container; best effort, never the reference: a missing tool skips the tests that need it, and a tool version that differs from the Dev Container's is reported.
_Avoid_: native build, local build

## Configuration

**Config Source**:
The project-owned, human-written description of one Application's objects (tasks, Signals, Frames, DIDs…), in domain terms rather than per-module AUTOSAR parameters; the input from which its Config is produced.
_Avoid_: config model, config code, ARXML, ECUC

**Built-in**:
A function a Domain gives the Config Source (such as `task`, `frame` or `implements`); each call declares Objects.
_Avoid_: keyword, API, macro

**Object**:
One thing a Built-in declares (a task, an alarm, a Frame…), of one kind, remembered with the place in the Config Source that declared it.
_Avoid_: element, container (the AUTOSAR word), entry

**Domain**:
A group of related Config Source built-ins (e.g. OS: tasks and alarms; Communication: buses, ECUs, Frames, Signals) and the Rules between the objects they declare, independent of any Module; several Module Generators may read the same Domain.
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
The part of a Module that the Config Generator runs to produce that Module's share of a Config: its Rules, derived values and templates.
_Avoid_: plugin, config folder

**Rule**:
One named condition that the objects of a Config Source must meet, owned by a Domain or a Module, stating which kinds of Object it reads and, where it has one, the AUTOSAR requirement it enforces.
_Avoid_: check, validator, constraint

**Validation**:
Running every Rule a Module needs (those of the Domains, its own and those of the Modules it depends on) on an Application's objects; a Module whose Validation has not passed is never generated.
_Avoid_: checking, linting

**Generation**:
A Module Generator turning already validated objects into its share of the Config; it reports no errors about the Config Source.
_Avoid_: rendering (only the last step), build

**Config**:
The C files that describe one Application's OS and BSW objects to the Upstream code it is compiled with.
_Avoid_: cfg, settings

**Config Contract**:
The file names, symbols and semantics that a Config must provide for the Upstream code to build and behave correctly; the interface the Config Generator must honour.
_Avoid_: config API, config format

## Network

**Network Description**:
The shared description of the buses, ECUs, Frames, PDUs and Signals of a vehicle network, delivered by the OEM and never edited by anyone else; Network Extensions add to it, and every reader (Config Source, bus-side tools) sees the same result.
_Avoid_: DBC, communication matrix, network config, system extract

**OEM**:
The vehicle maker; it owns the vehicle network and delivers its Network Description.
_Avoid_: car maker, customer

**Delivery**:
One set of files an OEM hands over, with its name and a checksum of each file; it is used as delivered, and a change comes as a new Delivery.
_Avoid_: drop, release, package

**Network Language**:
The version of the network model a Network Description or Network Extension is written for; a new kind of fact makes a new Network Language.
_Avoid_: schema, format version

**Network Extension**:
A file in which one Contributor adds to a Network Description or to another Network Extension: new objects sent by its ECUs, and fields left unset on its ECUs' Senders and Receivers; it never changes a fact already set.
_Avoid_: layer, overlay, patch, ECU extract

**Contributor**:
The party that owns a Network Description or a Network Extension (the OEM, a supplier) and the ECUs it is responsible for; every fact of the network records its Contributor.
_Avoid_: layer, owner (alone), vendor

**Claim**:
A Contributor taking responsibility for an ECU of the network it extends; each ECU is claimed once in a chain of Network Extensions, and a Contributor adds to the network only through ECUs it claimed or created.
_Avoid_: assign, own (as a verb)

**ECU**:
A node of the network, owned by one Contributor; an Application implements at most one ECU, and several Applications may implement the same ECU.
_Avoid_: node, controller, Application (when the network role is meant)

**Sender**, **Receiver**:
An ECU's end of a PDU or Signal; facts that belong to one ECU (such as a Receiver's timeout) sit on its Sender or Receiver, not on the Signal.
_Avoid_: port (that word is the OS Port), node

**Frame**:
What one ECU puts on a bus: its identifier and length, carrying one or more PDUs (exactly one in Network Language 1).
_Avoid_: message, L-PDU

**PDU**:
A unit the communication stack sends or receives, with its transmission mode (periodic, on change, mixed), placed in a Frame; it carries Signals, or opaque bytes (diagnostics, calibration).
_Avoid_: I-PDU, message, Frame (when the PDU is meant)

**Signal**:
A named value packed at a fixed position in a PDU, with an optional conversion to a physical value, read or written by an Application.
_Avoid_: ComSignal, ISignal

**Conversion**:
The rule that turns a Signal's raw value into its physical value: linear (factor, offset, unit) or a table of named values.
_Avoid_: CompuMethod, scaling, encoding

**Bus Channel**:
The byte stream through which an emulated CAN controller's Frames leave the emulator (on `mps2-an386`, a UART exposed as a socket).
_Avoid_: virtual bus, tunnel, CAN socket

**Bus Side**:
The program at the other end of a Bus Channel (the Network Simulator, run by hand or by the Black-box Tests).
_Avoid_: far end, peer

**Rest of Bus**:
The other ECUs of a Network Description, simulated by the Bus Side of a Bus Channel or by the Clock Side.
_Avoid_: residual bus, restbus, peer

**ECU time**:
The ECU's own clock, carried by each Frame it sends (`time_us`); the only time in which its periods and timeouts are judged.
_Avoid_: timestamp, arrival time, host time

**Simulation time**:
The one clock shared by the ECUs of a Simulation and everything around them, which moves on only when every ECU has finished its Step.
_Avoid_: virtual time, bus time, lockstep

**Step**:
The stretch of Simulation time an ECU runs before it stops, hands over the Frames it sent and waits for the next one.
_Avoid_: tick, cycle, slice

**Step protocol**:
The messages between an ECU and the program that drives its Simulation time: Frames in and "run until", "done" and Frames out.
_Avoid_: lockstep protocol, sync protocol

**Clock Side**:
The program at the other end of the Step protocol, which decides when the ECU may run and plays the bus.
_Avoid_: master, coordinator, stepper

**Trace**:
The Frames seen on a Bus Channel in order, both those the ECU under test sends and those the Rest of Bus sends, each decoded into its Signals.
_Avoid_: log, dump, capture

## Integration

**Integration Glue**:
Project-owned files that Upstream expects to exist but that belong to neither a Config nor a Target, such as the OS memory-mapping and tracing headers.
_Avoid_: shims, stubs
