# SPDX-License-Identifier: Apache-2.0
# Config Source of the det-reports Module Test: Det alone, no OS.
# generated/config/ is generated from this file: edit here, then build the config-det-reports target.

development(version_info_apis = True, halt = "DetReports_Halt")

# Called in this order for every development error; DetReports_All also sees
# runtime errors and transient faults.
error_hook(function = "DetReports_All")
error_hook(function = "DetReports_DevelopmentOnly", reports = ["development"])
