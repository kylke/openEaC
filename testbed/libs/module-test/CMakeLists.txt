# SPDX-License-Identifier: Apache-2.0
add_library(eac_module_test STATIC src/ModuleTest.c)
add_library(eac::module_test ALIAS eac_module_test)
target_include_directories(eac_module_test PUBLIC include)
target_link_libraries(eac_module_test PUBLIC eac::target_runtime PRIVATE eac::strict_warnings)

# The library's own test: a failed Module Test ends with exit status 1.
add_subdirectory(tests)
