# SPDX-License-Identifier: Apache-2.0
# Crc Module Generator: every routine on, with the classic look-up tables.

def _routines():
    return generate("Crc")["Crc_Cfg.h"][1]["routines"]

def test_every_autosar_routine_is_on_in_autosar_order():
    assert_eq([r["name"] for r in _routines()], ["8", "8H2F", "16", "16ARC", "32", "32P4", "64"])

def test_routines_use_the_256_entry_tables():
    for r in _routines():
        assert_eq(r["method"]["mode"], "CRC_TABLE")
        assert_eq(r["method"]["table_size"], "CRC_TABLE_SIZE_256")

def test_one_file():
    assert_eq(generate("Crc").keys(), ["Crc_Cfg.h"])
