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

# How a routine computes: Upstream's methods, the values of CRC<name>_MODE and
# CRC<name>_TABLE_SIZE. "hardware" is left out: Upstream calls
# Crc_CalculateCRC<name>ByHardware without a prototype and drops its result.
METHODS = {
    "table": struct(mode = "CRC_TABLE", table_size = "CRC_TABLE_SIZE_256"),
    "nibble_table": struct(mode = "CRC_TABLE", table_size = "CRC_TABLE_SIZE_16"),
    "runtime": struct(mode = "CRC_RUNTIME", table_size = None),
}

def _generate(objects):
    routines = [
        struct(name = name, method = METHODS["table"])
        for name in ROUTINES
    ]
    return {f: (f + ".j2", struct(routines = routines)) for f in FILES}

generator(reads = [], generate = _generate)
