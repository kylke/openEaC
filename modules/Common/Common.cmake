# SPDX-License-Identifier: Apache-2.0
# Common Module: AUTOSAR common headers. Platform_Types.h comes from the Target (eac::target_platform).
eac_module(Common INCLUDES impl/BSWCode/CommonInclude LINK eac::target_platform)
