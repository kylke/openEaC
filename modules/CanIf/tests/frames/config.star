# SPDX-License-Identifier: Apache-2.0
# Config Source of the canif-frames Module Test: CanIf alone, the test standing in
# for PduR above it and for the CAN driver below it (driver/Can.h).
# generated/config/ is generated from this file.

load("network.star", "NETWORK")

implements(network = NETWORK, ecu = "Unit", buses = {"Bus": "CAN0"})
communication(main_period_ms = 10)

# Any OS error fails the Module Test (ErrorHook in test.c).
os(error_hook = True)
task(name = "TaskMain", priority = 1, autostart = True)

# Det reports go to the test: it expects some, any other fails it.
development(error_detection = True)
error_hook(function = "CanIfFrames_DetError", reports = ["development", "runtime"])
