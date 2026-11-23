# SPDX-License-Identifier: Apache-2.0
# PduR Module Generator without the Modules it routes between (its uses).

def test_pdur_needs_com_and_canif():
    assert_fails(lambda: generate("PduR"), "PduR routes between Com and CanIf: the Application needs the Com Module")

def test_the_error_names_the_file_run():
    # Inside generate() no Config Source call is on the stack: the file, no line.
    assert_fails(lambda: generate("PduR"), "test_alone.star: PduR routes between")
