---
status: accepted; amended: the Black-box Tests are Rust (#51), so starlark-pyo3 and pytest are no longer tools of a Host Run
---

# Host Runs are best effort; the dev container stays the reference

Every command ran in the dev container (`tools/dev`, rootless Podman), and its Containerfile said not to install the tools on the host. Some machines have no Podman: a cloud machine, or a developer's laptop where installing the tools is easier than running containers. They should still be able to build and run the tests.

## Decisions

- **Host Run.** The Test Bed also builds and tests with the tools installed on the host: the `host-*` presets (`host-mps2-an386`, `host-module-tests`, `host-blackbox`), plain `cmake` without `tools/dev`, setting `EAC_HOST_RUN`. Any Linux host with the tools, WSL 2 included.
- **The dev container stays the reference.** A test result counts when it ran in the dev container; a Host Run never replaces that run before a merge. Its tools are not pinned and may differ.
- **Own build folders.** A Host Run builds into `testbed/build/host-mps2-an386` and the Config Generator into `build/host-generator` (both from the repository's root), with the host's cargo cache. A build folder holds absolute paths (`/work/...` in the container), and a generator built in the container may not run on the host's C library: the two never share a folder.
- **Missing tools.** A missing build tool (Arm GCC, Ninja, cargo, Python) stops the configure with the list of what is missing. A missing test tool skips the tests that need it, naming the tool: QEMU (Module Tests, Black-box Tests), clang-format (`c-formatted`). The Black-box Tests need nothing more: they are Rust, built with cargo. In the dev container a missing tool stays an error.
- **Versions.** The configure of a Host Run prints the version of Arm GCC, QEMU and clang-format and warns for each that differs from the dev container's. The dev container's versions are the Containerfile's ARGs: the ones it pins (`XPACK_GCC_VERSION`, `CLANG_FORMAT_VERSION`) and the one Fedora chooses (`QEMU_VERSION`), which the test `dev-container-versions`, run in the container only, keeps true.
- **clang-format is pinned exactly.** Another version formats differently, and `c-formatted` would fail correct code. The container installs `CLANG_FORMAT_VERSION` from PyPI (LLVM's binary, packaged for pip) instead of Fedora's, a host installs the same with `pip install clang-format==<version>`, and `tools/check-format` refuses any other version. A Host Run with another version skips `c-formatted`.

## Consequences

- Tests can run where Podman cannot, including the cloud machines Claude works on.
- A Host Run that passes says little about versions it does not have: a difference shows as a warning, not as a failure.
- Each tool the Test Bed runs is found through `cmake/Tools.cmake` (`eac_find_tool`, `eac_add_test(NEEDS ...)`), so a new one is skipped in a Host Run the same way.

## Considered Options

- **Only the dev container**: one environment, but no tests where Podman is missing.
- **A switch on `tools/dev`** (run on the host instead of in Podman): every documented command stays the same, but host and container builds would share `build/mps2-an386`, whose cache and scripts hold the paths of whichever configured it.
- **Host Runs as a second reference, with pinned host tools**: a second install path to keep in step with the Containerfile, for machines that can usually run the container anyway.
- **clang-format from the distribution, compared by major version**: no pin to keep, but Fedora's version moves with each image rebuild, and minor versions can format differently too.
- **An install script for the host tools**: the same second install path; the README lists the tools instead.
