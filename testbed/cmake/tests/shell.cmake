# SPDX-License-Identifier: Apache-2.0
# cmake -P: eac_shell_join() quotes for sh only the arguments that need it, so
# the <app>-run and <app>-debug scripts work from a path with a space, and stay
# as they were for every other path.
include("${CMAKE_CURRENT_LIST_DIR}/../Shell.cmake")

function(expect args expected)
    eac_shell_join(got ${args})
    if(NOT got STREQUAL expected)
        message(FATAL_ERROR "eac_shell_join(${args}):\n  got      [${got}]\n  expected [${expected}]")
    endif()
endfunction()

expect("qemu;-M;mps2-an386;-icount;shift=5,sleep=off" "qemu -M mps2-an386 -icount shift=5,sleep=off")
expect("/usr/bin/qemu-system-arm;-semihosting-config;enable=on,target=native,arg=step=/a/b.step"
    "/usr/bin/qemu-system-arm -semihosting-config enable=on,target=native,arg=step=/a/b.step")
expect("-semihosting-config;enable=on,arg=step=/tmp/space dir/b/door.step" "-semihosting-config 'enable=on,arg=step=/tmp/space dir/b/door.step'")
expect("it's;$HOME;a\"b" "'it'\\''s' '$HOME' 'a\"b'")
message(STATUS "eac_shell_join: ok")
