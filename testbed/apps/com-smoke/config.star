# SPDX-License-Identifier: Apache-2.0
# Config Source of the com-smoke Scenario: the Door ECU of the body network, as
# its supplier extends it, on the Target's simulated CAN bus. generated/config/
# is generated from this file.

load("../../networks/door-supplier/door.star", "DOOR")

implements(network = DOOR, ecu = "Door", buses = {"Body": "CAN0"})

communication(main_period_ms = 10)
receive(
    signal = "LockRequest",
    notify = "ComSmoke_LockRequestReceived",
    timeout_notify = "ComSmoke_LockRequestLost",
    on_timeout = "init",
)

# Communication main functions run in TaskCom, every 10 ms.
os(error_hook = True, shutdown_hook = True, tick_us = 1000)
task(name = "TaskCom", priority = 2)
alarm(name = "AlarmCom", activate = "TaskCom")
task(name = "TaskInit", priority = 1, autostart = True)

# A development error from any module fails the Scenario.
development(error_detection = True)
error_hook(function = "ComSmoke_DetError", reports = ["development", "runtime"])
