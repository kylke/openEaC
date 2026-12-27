# SPDX-License-Identifier: Apache-2.0
# Crc Module Generator (adr/0005): the EasyXMen CRC library's share of an
# Application's Config, Crc_Cfg.h. See ../README.md for how each AUTOSAR
# parameter maps to the Config Source.
#
# Reads no Domain yet: every CRC routine is on, computed with Upstream's
# 256-entry look-up tables. The linker drops the routines and tables an
# Application does not call (--gc-sections on mps2-an386).

FILES = ["Crc_Cfg.h"]

# The CRC routines, in the order of AUTOSAR's CrcGeneral parameters. name: the
# infix of Upstream's switches (CRC<name>_ALGORITHM, CRC<name>_MODE,
# CRC<name>_TABLE_SIZE), also that of Crc_CalculateCRC<name>.
ROUTINES = ["8", "8H2F", "16", "16ARC", "32", "32P4", "64"]

# How every routine computes: its CRC<name>_MODE and CRC<name>_TABLE_SIZE.
METHOD = struct(mode = "CRC_TABLE", table_size = "CRC_TABLE_SIZE_256")

def _generate(objects):
    context = struct(routines = [struct(name = name, method = METHOD) for name in ROUTINES])
    return {f: (f + ".j2", context) for f in FILES}

generator(reads = [], generate = _generate)
