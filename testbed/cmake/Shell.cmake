# SPDX-License-Identifier: Apache-2.0
#
# eac_shell_join(<out> <arg>...): the arguments as one sh command line. An
# argument made only of characters sh leaves alone is written as it is; any
# other (a path with a space, say) is single-quoted. The scripts that
# eac_add_application() writes use it.

function(eac_shell_join out)
    set(words "")
    foreach(arg IN LISTS ARGN)
        if(arg MATCHES "^[A-Za-z0-9_./=:,+@%-]+$")
            list(APPEND words "${arg}")
        else()
            string(REPLACE "'" "'\\''" arg "${arg}")
            list(APPEND words "'${arg}'")
        endif()
    endforeach()
    list(JOIN words " " joined)
    set(${out} "${joined}" PARENT_SCOPE)
endfunction()
