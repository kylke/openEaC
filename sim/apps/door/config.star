# SPDX-License-Identifier: Apache-2.0
# Config Source of the Door ECU Application: the Door ECU of the body network, its
# CAN bus a Bus Channel of the Target. generated/config/ is generated from this file.

load("../../networks/body.star", "BODY")

implements(network = BODY, ecu = "Door", buses = {"Body": "CAN0"})

communication(main_period_ms = 10)
receive(
    signal = "LockRequest",
    notify = "Door_LockRequestReceived",
    timeout_ms = 200,
    timeout_notify = "Door_LockRequestLost",
    on_timeout = "init",
)

# Communication main functions and the door logic run in TaskCom, every 10 ms.
os(error_hook = True, shutdown_hook = True, tick_us = 1000)
task(name = "TaskCom", priority = 2)
alarm(name = "AlarmCom", activate = "TaskCom")
task(name = "TaskInit", priority = 1, autostart = True)

# Errors reported to Det are written to the console.
development(error_detection = True)
error_hook(function = "Door_DetError", reports = ["development", "runtime"])
