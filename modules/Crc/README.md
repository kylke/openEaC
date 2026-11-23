# Crc Module

EasyXMen's CRC Library (`impl/BSWCode/Libraries/Crc`, AUTOSAR 4.9) with the Upstream reference manual in `docs/`. `impl/` and `docs/` are copies written by `tools/gather-upstream Crc`; never edit them.

- Config Source built-ins: none yet. The Module Generator reads no Domain (see below).
- Depends on Common. The project provides `Crc_MemMap.h` through `eac::integration`.
- Not a Library Module although AUTOSAR calls it a library: its Config chooses the routines, so it is built per Application. E2E depends on it, so E2E must be built per Application too before an Application can use it (a shared Module only depends on shared Modules).

## AUTOSAR features (adr/0006)

Against AUTOSAR R25-11 `AUTOSAR_CP_SWS_CRCLibrary`, chapter 10.

| AUTOSAR container / parameter | Here | How |
|---|---|---|
| `CrcGeneral/Crc8Mode`, `Crc8H2FMode`, `Crc16Mode`, `Crc16ARCMode`, `Crc32Mode`, `Crc32P4Mode`, `Crc64Mode`: whether the routine is there | derived | always there. The linker drops the routines and tables an Application does not call (`--gc-sections` on `mps2-an386`) |
| The same parameters: the method (`..._TABLE`, `..._RUNTIME`, `..._HARDWARE`) | not supported yet | always the look-up table, Upstream's fastest. A choice between ROM and speed waits for an Application that needs it; hardware stays out (see below) |

Upstream features beyond R25-11:

| Upstream feature | Here | How |
|---|---|---|
| Nibble look-up tables (`CRC<x>_TABLE_SIZE` = 16 entries) | not supported yet | always the 256-entry tables; the generator knows the value (`METHODS` in `generator/module.star`) |
| `Crc_GetVersionInfo` | always there | not switched by `development(version_info_apis = ...)`: Upstream has no switch |

## Config Contract notes

Learned from `Crc.h` and `Crc.c`; Upstream ships no example Config. The Module Generator encodes them:

- The Config is one file, `Crc_Cfg.h`, which also includes `Std_Types.h` (`Crc.h` includes nothing else).
- Per routine `<x>` (`8`, `8H2F`, `16`, `16ARC`, `32`, `32P4`, `64`): `CRC<x>_ALGORITHM` (`STD_ON`/`STD_OFF`), `CRC<x>_MODE` (one of `CRC_TABLE`, `CRC_RUNTIME`, `CRC_HARDWARE`) and, for a table, `CRC<x>_TABLE_SIZE` (`CRC_TABLE_SIZE_256` or `CRC_TABLE_SIZE_16`). The Config defines these five values too.
- The method values only need to be distinct: `Crc.c` compares `CRC<x>_MODE` with them only for a routine that is on. The Config also keeps them above 0, so a missing `CRC<x>_MODE`, which `#if` reads as 0, matches none of them.
- Hardware is not usable: `Crc.c` calls `Crc_CalculateCRC<x>ByHardware` without a prototype anywhere in Upstream, and drops its result, so the routine returns a value that ignores the data.

## Module Tests

`tests/check-values/` (`crc-check-values`, adr/0010): Crc alone, without an OS. Every routine against the check values of the SWS (chapter 7: `"123456789"` and the example data of each routine's table, also computed by a host reference model); data split over three calls, each starting from the previous result; `Crc_GetVersionInfo`.

## Overrides

None.
