---
status: accepted; the Stub Configs it mentions are gone: every Config is generated (ADR-0003, ADR-0005)
---

# We own the Config Contract

Upstream code expects generated configuration (`Os_Cfg.h`, `Os_*_CfgData.h`, config tables, …) normally produced by iSoft's closed-source ORIENTAIS configurator. We do not depend on that tool: Configs will be produced by our own Config Generator, and until it exists each Application carries a hand-written Stub Config. The Config Contract is defined by what Upstream `#include`s and references, so Stub Configs use exactly those file names and symbols and live in one per-Application `config/` directory that a generator can replace wholesale. Permanent integration glue that is not per-Application (`Os_Arti.h`, `Ioc.h` stub, `Os_MemMap.h` for now) is kept outside Config.
