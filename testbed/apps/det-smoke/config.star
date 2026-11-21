# SPDX-License-Identifier: Apache-2.0
# Config Source of the det-smoke Scenario: Det alone, no OS.
# generated/config/ is generated from this file: edit here, then build the config-det-smoke target.

development(version_info_apis = True, halt = "DetSmoke_Halt")

# Called in this order for every development error; DetSmoke_All also sees
# runtime errors and transient faults.
error_hook(function = "DetSmoke_All")
error_hook(function = "DetSmoke_DevelopmentOnly", reports = ["development"])
