---
status: accepted
---

# Config Sources offer AUTOSAR's features, not its parameters

Every Module must deliver what its AUTOSAR specification (the SWS, chapter 10 "Configuration specification") lets an integrator configure, but the Config Source must not copy the ECUC parameters one by one: that would bring back ARXML's per-module view that ADR-0002 left behind.

So each AUTOSAR container and parameter of a Module is handled in one of four ways, recorded in a feature table in the Module's `README.md`:

- **declared**: a Domain built-in in system terms covers it (e.g. `DetErrorHook` and `DetReportRuntimeErrorCallout` become one `error_hook(function, reports)` per function);
- **derived**: the Module Generator computes it from other declarations or from the Modules the Application uses (e.g. `DetForwardToDlt` is on when the Application has a Dlt Module);
- **policy**: a project-wide setting of the Development Domain that every Module Generator reads (e.g. `<Module>VersionInfoApi`, `<Module>DevErrorDetect`);
- **not supported yet**: left at the specification's "absent" value until an Application needs it, with the reason.

The table also lists features Upstream adds beyond the specification and where Upstream deviates from it, since the Config Contract follows Upstream.

## Considered Options

- **Mirror the ECUC parameters as built-ins** (`det_general(version_info_api=...)`): complete by construction, but per module, and one fact (a Pdu, a policy) would be repeated in every module that uses it.
- **Only what Applications need so far**: smallest, but gives no way to tell which AUTOSAR features a Module is still missing.
