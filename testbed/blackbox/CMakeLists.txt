# SPDX-License-Identifier: Apache-2.0
#
# Black-box Tests (adr/0008): pytest runs the ECU Applications through their
# <app>-run scripts and talks to their Bus Channels and console through the
# Network Simulator (netsim, the tools/netsim submodule).
eac_find_python_modules(EAC_BLACKBOX_PYTHON "pytest and starlark-pyo3" pytest starlark
    NEEDED_BY "the Black-box Tests")
if(EAC_BLACKBOX_PYTHON)
    eac_program_version(starlark_version "${Python3_EXECUTABLE}"
        "-c;import importlib.metadata as m\nprint(m.version('starlark-pyo3'))" "([0-9][0-9.]*)")
    eac_container_version(container_starlark STARLARK_PYO3_VERSION)
    eac_tool_version("starlark-pyo3" "${starlark_version}" "${container_starlark}")
endif()
eac_add_test(NAME blackbox NEEDS ${EAC_TARGET_EMULATOR_TOOL} EAC_BLACKBOX_PYTHON
    COMMAND Python3::Interpreter -m pytest -p no:cacheprovider -q "${CMAKE_CURRENT_SOURCE_DIR}/tests")
set_tests_properties(blackbox PROPERTIES
    LABELS "blackbox;${EAC_TARGET}"
    TIMEOUT 120
    ENVIRONMENT "EAC_TESTBED_DIR=${PROJECT_SOURCE_DIR};EAC_APPS_DIR=${PROJECT_BINARY_DIR}/apps;PYTHONDONTWRITEBYTECODE=1")
