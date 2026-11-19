# SPDX-License-Identifier: Apache-2.0
# Common Module: AUTOSAR common headers. Platform_Types.h comes from the Target (exs::target_platform).
exs_module(Common INCLUDES impl/BSWCode/CommonInclude LINK exs::target_platform)
