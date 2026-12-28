# E2E Module

EasyXMen's E2E Library (`impl/BSWCode/Libraries/E2E`, AUTOSAR 4.9): end-to-end protection of data against corruption, loss, repetition and mix-up, with the Upstream reference manual in `docs/`. `impl/` and `docs/` are copies written by `tools/gather-upstream E2E`; never edit them.

- Config Source built-ins: none. The library has no Config: an Application gives each profile's function its own configuration structure.
- Depends on Common and Crc. Crc has a Config, so E2E is built per Application like it (`modules/modules.cmake`). The project provides `MemMap.h` through `eac::integration`.
- No Application uses it yet, and Com does not call it: an Application that needs it calls `E2E_P<xx>Protect` and `E2E_P<xx>Check` itself.
- Profiles 1, 2, 4, 5, 6, 7, 8, 11, 22 and 44, and 4m, 7m, 8m and 44m for methods; the state machine (`E2E_SMCheck`).

## Deviations of Upstream from AUTOSAR

- **Profile 2 with `SyncCounterInit = 0`**: when more messages are lost than allowed, `E2E_P02Check` does not set the status to `E2E_P02STATUS_WRONGSEQUENCE` but leaves the one of the check before, `E2E_P02STATUS_OK` for instance. The receiver cannot see the loss. Profile 1 does it right. Use `SyncCounterInit` of 1 or more with Profile 2.

## Overrides

None.

## Module Tests

`tests/profiles/` (`e2e-profiles`, adr/0010): the library alone with Crc, without an OS. For each profile, the first two messages compared with known ones, worked out with another implementation (the test's header says which); every single-bit change and another Data ID refused; a repeated message, a lost one, several lost ones and none reported as such; counters that start over. The Source ID, message type and result of the profiles for methods, and the state machine.
