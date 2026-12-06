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

expect("qemu;-M;mps2-an386;-icount;shift=auto,sleep=on" "qemu -M mps2-an386 -icount shift=auto,sleep=on")
expect("/usr/bin/qemu-system-arm;-chardev;socket,id=can0,path=/a/b.can0.sock,server=on,wait=on"
    "/usr/bin/qemu-system-arm -chardev socket,id=can0,path=/a/b.can0.sock,server=on,wait=on")
expect("-chardev;socket,id=can0,path=/tmp/space dir/b/door.can0.sock" "-chardev 'socket,id=can0,path=/tmp/space dir/b/door.can0.sock'")
expect("it's;$HOME;a\"b" "'it'\\''s' '$HOME' 'a\"b'")
message(STATUS "eac_shell_join: ok")
