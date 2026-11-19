# SPDX-License-Identifier: Apache-2.0
add_library(exs_scenario STATIC src/Scenario.c)
add_library(exs::scenario ALIAS exs_scenario)
target_include_directories(exs_scenario PUBLIC include)
target_link_libraries(exs_scenario PUBLIC exs::target_runtime PRIVATE exs::strict_warnings)
