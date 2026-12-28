# Bfx Module

EasyXMen's Bfx Library (`impl/BSWCode/Libraries/Bfx`, AUTOSAR 4.2.2): bit field operations on unsigned integers, with the Upstream reference manual in `docs/`. `impl/` and `docs/` are copies written by `tools/gather-upstream Bfx`; never edit them.

- A Library Module: no Config, built once and shared.
- Depends on Common. The project provides `MemMap.h` through `eac::integration`.
- No Application uses it yet. Every build compiles it, so that an Upstream update that breaks it is seen, but it has no Module Test.

## Overrides

None.
