# SPDX-License-Identifier: Apache-2.0
#
# Black-box Tests (adr/0008): pytest runs the ECU Applications through their
# <app>-run scripts and talks to their Bus Channels and console. harness/ is the
# seed of the Network Simulator; tests/ are this repository's tests.
add_test(NAME blackbox
    COMMAND Python3::Interpreter -m pytest -p no:cacheprovider -q "${CMAKE_CURRENT_SOURCE_DIR}/tests")
set_tests_properties(blackbox PROPERTIES
    LABELS "blackbox;${EAC_TARGET}"
    TIMEOUT 120
    ENVIRONMENT "EAC_TESTBED_DIR=${PROJECT_SOURCE_DIR};EAC_APPS_DIR=${PROJECT_BINARY_DIR}/apps;PYTHONDONTWRITEBYTECODE=1")
