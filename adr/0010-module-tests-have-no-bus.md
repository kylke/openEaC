---
status: accepted, amends ADR-0007 and ADR-0008; since ADR-0013, the step protocol takes the place of the Bus Channel, and the Clock Side that of the Bus Side
---

# Module Tests have no bus; integration is black box

ADR-0008 kept two kinds of Application with CAN: Scenarios, whose bus stayed inside the ELF (the Scenario code read what the ECU sent and injected frames), and ECU Applications, whose bus is a Bus Channel. The CAN driver had two bus sides, picked per Application, and `com-smoke` checked through the whole stack (Com, PduR, CanIf, driver) what the Black-box Tests of `door` check again from outside. Tests now come in two levels, with one CAN path.

## Decisions

- **Module Tests (white box).** Each Module carries its own proof: on-target Applications in `modules/<Name>/tests/<test>/`, whose checks run inside the ELF (Module Test Library) and which pass when the run exits 0. A Module Test builds only the Module it tests, plus the Modules it depends on (Os, Det where needed) and the Integration Glue; the test code **stands in for the Modules around it** (`eac_add_application(STANDS_IN_FOR ...)`: still configured, so their Config headers exist, but their sources are not built and the test defines their functions), and CanIf's test plays the CAN driver (`CAN_DRIVER`). It has no bus. Module Tests that depend on the Target (Os: Port and MCU Layer) run on each Target.
- **Integration is black box.** Everything that needs the whole stack on a bus is a Black-box Test of an ECU Application (ADR-0008): frames on its Bus Channels, timed in ECU time, and its console. What only the ECU knows, it prints.
- **One bus side.** The Target's CAN driver always talks to a Bus Channel and is linked only into ECU Applications (`EAC_CAN_SOURCES` of `eac::target_can`); the in-ELF bus side and its API (`CanSim.h`) are gone. The program at the other end of a Bus Channel is its **Bus Side**.
- **Exact timing stays white box.** A Black-box Test checks that a Receiver timeout happens and repeats; the cycle it happens in is checked by the Com Module Test, whose time is main-function cycles.

## Consequences

- The CAN path that Black-box Tests exercise is the one the Network Simulator will use: nothing tested only through a path no one else takes.
- No check is made twice: a Module Test checks its Module's behaviour (packing, periods, timeouts, routing, ids and lengths, Det reports), a Black-box Test checks the ECU on its bus.
- Module Generators require their neighbours (Com needs PduR, PduR needs Com and CanIf, CanIf needs PduR), so a Module Test of one of them configures all three and stands in for the other two, even one nothing calls (CanIf in Com's test).

## Considered Options

- **Keep Scenarios with an in-ELF bus** (ADR-0008): deterministic and able to see internals, but a second CAN path that only tests use, and checks repeated by the Black-box Tests.
- **Only Black-box Tests**: one level, but loses determinism and the view of OS and BSW internals (Det reports, exact cycles), and a Module's proof would depend on an ECU Application.
- **Module Tests with stubs as separate libraries**: a stand-in library per neighbour, shared between tests; more files for no gain while each test checks a different interface.
