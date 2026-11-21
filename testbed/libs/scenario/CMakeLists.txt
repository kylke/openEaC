# SPDX-License-Identifier: Apache-2.0
add_library(eac_scenario STATIC src/Scenario.c)
add_library(eac::scenario ALIAS eac_scenario)
target_include_directories(eac_scenario PUBLIC include)
target_link_libraries(eac_scenario PUBLIC eac::target_runtime PRIVATE eac::strict_warnings)
