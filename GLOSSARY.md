# EasyXMen Sim

A test and integration environment that builds the EasyXMen OS (and later BSW modules) for emulated hardware, so it can be run and tested on a developer laptop.

## Sources

**Upstream**:
The EasyXMen code and documentation repositories, consumed read-only at a pinned revision.
_Avoid_: vendor code, XMen tree, core

**Port**:
The upstream, processor-architecture-specific part of the OS (context switch, interrupt entry, MPU), e.g. the Cortex-M port.
_Avoid_: HAL, arch layer

**MCU Layer**:
The board/chip-specific part of the OS adaptation (interrupt controller, system timer) that the Port relies on; for emulated boards it is owned by this project.
_Avoid_: BSP, board support

## Running

**Target**:
A specific emulated (or, later, physical) board with its CPU and memory map that an Application is built for, e.g. QEMU `mps2-an386`.
_Avoid_: platform, machine, board (when the build variant is meant)

**Application**:
A concrete program built on top of the OS for one Target, made of its own tasks plus its own Config.
_Avoid_: example, demo, project

**Scenario**:
An Application whose purpose is to check behaviour automatically and report pass or fail.
_Avoid_: test case, test app

## Configuration

**Config**:
The set of files that describe one Application's OS (and later BSW) objects: tasks, counters, alarms, events, resources and feature switches.
_Avoid_: cfg, generated files, settings

**Config Contract**:
The file names, symbols and semantics that a Config must provide for the Upstream code to build and behave correctly; the interface a future Config Generator must honour.
_Avoid_: config API, config format

**Stub Config**:
A hand-written Config that honours the Config Contract, standing in until the Config Generator exists.
_Avoid_: fake config, dummy config

**Config Generator**:
The future project-owned tool that produces a Config from a model description (e.g. ARXML).
_Avoid_: configurator (that word refers to iSoft's ORIENTAIS tool)

## Integration

**Integration Glue**:
Project-owned files that Upstream expects to exist but that belong to neither a Config nor a Target, such as the OS memory-mapping and tracing headers.
_Avoid_: shims, stubs (a Stub Config is a different thing)
