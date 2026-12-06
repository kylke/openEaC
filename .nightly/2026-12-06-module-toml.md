# Nightly 2026-12-06 (second run)

Task (d): recently changed code with no tests.

- ce11ea9 (#86) taught `modules/modules.cmake` to read `depends` and `uses` names in
  single quotes (TOML literal strings), with no test. The parsing moved, unchanged,
  into `eac_module_toml_list()` (`modules/module_toml.cmake`), which `eac_module()`
  calls; the new test `cmake-module-toml` (`cmake -P`, like `cmake-shell-quoting`)
  checks double, single and mixed quotes, an empty list, a missing key, a key that
  only starts with `depends`, and that an indented or multi-line list is refused.
  With the regex of before #86, the test fails on `depends = ['Common', 'Det']`.

## Host Run

- Before: 32/34 passed, ctest 15.7 s, workflow 120 s (first build, incl. the Config
  Generator's cargo build).
- After: 33/35 passed, ctest 14.0 s, workflow 18 s (clean testbed build, Config
  Generator already built).
- Failing, environment only: `upstream-copies-up-to-date`, `c-formatted`: atomgit.com
  refused the XMen/docs submodule clone (HTTP 418), "XMen/ has no commit a226845".
- Skipped: none by ctest; `dev-container-versions` exists only in the dev container.
- Versions: QEMU 8.2.2 (Ubuntu, /usr/bin; Containerfile 10.2; again no 10.2 build in
  /usr/local/bin), Arm GCC xPack 15.2.1-1.1 (preinstalled at /opt/arm-none-eabi-gcc,
  matches `XPACK_GCC_VERSION`; archive checksum not re-verifiable), clang-format
  22.1.8, CMake 3.28.3.

## Noticed, not fixed

- `eac_module_toml_list()` takes every quoted name on the line, so a trailing TOML
  comment with a quoted word (`uses = ["Com"]  # was "CanIf"`) adds `CanIf` to what
  CMake links, while the Config Generator reads only `Com`. Fix: match names only
  up to the first `]`, with a case in `cmake-module-toml`. Safe to automate.
- `tools/check-deliveries`' single-quote change (b318b30, #85) has no test; the repo
  has no form for testing its Python tools yet.
- Every Rule lists `autosar: -` in `eac-config rules`: none cites a requirement yet
  (adr/0012 makes `autosar` optional).
- The environment's setup script still does not install QEMU 10.2.2.
- PR #88 (the first nightly run of today) is still open.
