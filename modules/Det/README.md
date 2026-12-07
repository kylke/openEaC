# Det Module

EasyXMen's Default Error Tracer (`impl/BSWCode/Det`, AUTOSAR 4.9) with the Upstream reference manual in `docs/`. `impl/` and `docs/` are copies written by `tools/gather-upstream Det`; never edit them.

- Config Source built-ins: the `development` Domain (`development`, `error_hook`).
- Depends on Common and Arti (`Det_Arti.h` includes `Arti.h`). The project provides `Det_MemMap.h` and `SchM_Det.h` through `eac::integration`.
- No EcuM yet: the Application calls `Det_Init(&Det_Config)` and `Det_Start()` itself (see `tests/reports`).

## AUTOSAR features (adr/0006)

Against AUTOSAR R25-11 `AUTOSAR_CP_SWS_DefaultErrorTracer`, chapter 10.

| AUTOSAR container / parameter | Here | How |
|---|---|---|
| `DetGeneral/DetVersionInfoApi` | policy | `development(version_info_apis = ...)`, default off as in AUTOSAR |
| `DetNotification/DetErrorHook` (ordered list) | declared | `error_hook(function, reports)` with `"development"` in `reports`; order = declaration order |
| `DetNotification/DetReportRuntimeErrorCallout` | declared | the same `error_hook`, with `"runtime"` in `reports` |
| `DetConfigSet/DetModule`, `DetModuleId`, `DetModuleInstance/DetInstanceId` | not supported yet | They describe software components reporting through a service port; there is no RTE yet. They will come from a software-component Domain, not from a Det built-in. Without them every report passes (see below). |
| Behaviour after the hooks of a development error (implementation-specific, SWS_Det_00015) | declared | `development(halt = "f")`: `Det_EndlessLoop` calls `f()`, then loops forever |

Upstream features beyond R25-11:

| Upstream feature | Here | How |
|---|---|---|
| `Det_ReportTransientFault` and its callout table (from AUTOSAR 4.2 to 4.9) | declared | `error_hook` with `"transient"` in `reports` |
| `DET_FORWARD_TO_DLT` | derived | on when the Application uses a Dlt Module (`modules()`) |
| Recursion limits (`DET_REPORT_*_RECURSIONLIMIT`) | not supported yet | need a real exclusive area in `SchM_Det.h`; left at 0 (off) |

## Config Contract notes

Learned from `Det.c`; Upstream ships no example Config. The Module Generator encodes them:

- The Config is four files: `Det_Cfg.h` (switches, table sizes, `Det_ConfigType`, `Det_ModuleType`, `DET_PARAM_UNUSED`), `Det_Cfg.c` (`Det_Config`), `Det_Externals.h` / `Det_Externals.c` (hook prototypes, the tables `Det_GetErrorHookTable`, `Det_GetRuntimeErrorCalloutTable`, `Det_GetTransientFaultCalloutTable`, and `Det_EndlessLoop`).
- Tables are declared only when not empty: `Det.c` uses them under `DET_SIZE_OF_..._TABLE > 0U`.
- `DET_SIZE_OF_NON_BSW_MODULE_CFG 0U` turns the reporter filter off, so `Det_ConfigType` is never read; `Det_Init` still needs a non-NULL pointer.
- Hook and halt names starting with `Det_` are refused (`Det/no-det-names`): a hook named like Det's API would call Det from within Det.
- The `halt` function cannot also be an `error_hook` (`development/halt-not-a-hook`, a Rule of the `development` Domain): `Det_Externals.h` would declare it twice, as `void f(void)` and as a hook.

## Module Tests

`tests/reports/` (`det-reports`, adr/0010): Det alone, without an OS. Reports before `Det_Init` and `Det_Start` are ignored; development errors reach both hooks in order, runtime errors and transient faults only the hook that takes them; `Det_GetVersionInfo`; the `halt` function ends the run.

## Deviations of Upstream from AUTOSAR

Kept as they are (Upstream is never edited); the Module Tests rely on them:

- A report before `Det_Start` returns without effect; AUTOSAR wants `Det_ReportError` before init to stop execution (SWS_Det_00208).
- `Det_ReportError` stops execution only when every hook returns `E_OK`; a hook returning `E_NOT_OK` lets it return. AUTOSAR says it always stops (SWS_Det_00026) and that hooks always return `E_OK`.
- The report functions return the OR of the hooks' results; AUTOSAR says `Det_ReportRuntimeError` always returns `E_OK`.
- `Det_EndlessLoop` does not disable interrupts: Det knows no Target. Do it in the `halt` function if needed.

## Overrides

None.
