# SPDX-License-Identifier: Apache-2.0
load("network.star", "NETWORK")

implements(network = NETWORK, ecu = "Unit", buses = {"Bus": "CAN0"})
communication(main_period_ms = 10)

os(error_hook = True)
task(name = "TaskMain", priority = 1, autostart = True)

development(error_detection = True)
error_hook(function = "ComWidths_DetError", reports = ["development", "runtime"])
