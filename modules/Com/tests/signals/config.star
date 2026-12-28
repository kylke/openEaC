# SPDX-License-Identifier: Apache-2.0
# Config Source of the com-signals Module Test: Com alone, the test standing in
# for PduR (and for CanIf, which Com never calls). generated/config/ is generated
# from this file.

load("network.star", "NETWORK")

implements(network = NETWORK, ecu = "Unit", buses = {"Bus": "CAN0"})

communication(main_period_ms = 10)
receive(
    signal = "Request",
    notify = "ComSignals_RequestReceived",
    timeout_notify = "ComSignals_RequestLost",
    on_timeout = "init",
)
receive(
    signal = "Level",
    timeout_notify = "ComSignals_LevelLost",
    on_timeout = "keep",
)

# Com main functions and the test run in TaskCom, every 10 ms.
os(error_hook = True, shutdown_hook = True, tick_us = 1000)
task(name = "TaskCom", priority = 2)
alarm(name = "AlarmCom", activate = "TaskCom")
task(name = "TaskInit", priority = 1, autostart = True)

# A development or runtime error from any module fails the Module Test.
development(error_detection = True)
error_hook(function = "ComSignals_DetError", reports = ["development", "runtime"])
