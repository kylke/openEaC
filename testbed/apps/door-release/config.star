# SPDX-License-Identifier: Apache-2.0
# The Door as it would ship: its Config Source, but without development error
# detection, which compiles other code in every Module. Runtime errors are still
# reported. The rest is a copy of ../door/config.star: change both.
load("../../networks/door-supplier/door.star", "DOOR")

implements(network = DOOR, ecu = "Door", buses = {"Body": "CAN0"})

communication(main_period_ms = 10)
receive(
    signal = "LockRequest",
    notify = "Door_LockRequestReceived",
    timeout_notify = "Door_LockRequestLost",
    on_timeout = "init",
)

# Communication main functions and the door logic run in TaskCom, every 10 ms.
os(error_hook = True, shutdown_hook = True, tick_us = 1000)
task(name = "TaskCom", priority = 2)
alarm(name = "AlarmCom", activate = "TaskCom")
task(name = "TaskInit", priority = 1, autostart = True)

# Errors reported to Det are written to the console.
development(error_detection = False)
error_hook(function = "Door_DetError", reports = ["runtime"])
