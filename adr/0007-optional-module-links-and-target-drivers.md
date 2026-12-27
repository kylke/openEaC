---
status: accepted, amended by ADR-0010 (a driver has one bus side: the Bus Channel) and ADR-0013 (now the step protocol); amended: `Can_GeneralTypes.h` is Integration Glue, shared by every CAN driver (a Module Test's `CAN_DRIVER` needs it without the Target's driver)
---

# Optional Module links, and drivers from the Target

The communication stack calls in both directions: Com calls PduR to transmit, PduR calls Com and CanIf through its Config, CanIf calls PduR and the CAN driver, and the driver calls CanIf back. PduR cannot `depend` on Com and CanIf, or every Application with PduR would get both (and later LdCom, CanTp, Dcm...).

So a Module's `module.toml` may list `uses = [...]` besides `depends`: a used Module is linked with this one only when the Application has it, and the Module Generator learns which ones are there through `modules()`. PduR uses Com and CanIf; Com and CanIf depend on PduR. Cycles between the per-Application libraries are left to the linker.

Drivers (MCAL) belong to the Target, not to a Module: Upstream ships none, and they depend on the board. A Target provides each one as a CMake target (`eac::target_can`: `Can.h`, `Can_GeneralTypes.h`, sources in `EAC_CAN_SOURCES`), like the Port and MCU Layer of `eac::target_os`, and the Target Description names what Configs refer to (`can_controller`). A driver that includes a Module's callback headers is compiled into that Module's library, per Application (`eac_module_CanIf_setup`). On emulated Targets the driver simulates the bus, and its far end is the Scenario, or a Bus Channel out of the emulator for an ECU Application (ADR-0008).

## Considered Options

- **PduR depends on Com and CanIf**: simple, but forces both on every Application with PduR.
- **Each Config declares the other Modules' prototypes itself** (no include across Modules): no link relation needed, but a signature mismatch would only show at run time.
- **A CAN driver Module**: there is no Upstream driver to package; the driver's facts (controllers, hardware objects) are the board's.
