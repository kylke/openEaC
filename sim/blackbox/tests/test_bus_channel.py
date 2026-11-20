# SPDX-License-Identifier: Apache-2.0
"""The harness follows the Bus Channel protocol: the test vectors of
spec/bus-channel.md, read from the document itself so they cannot drift apart."""
import os
import re

import pytest

from harness.channel import Frame, cobs_decode, cobs_encode, frame_record, parse_record

SPEC = os.path.join(os.path.dirname(__file__), "..", "..", "..", "spec", "bus-channel.md")


def _rows(columns):
    """Rows of the tables with this many columns whose cells after the first are in backticks."""
    with open(SPEC) as f:
        text = f.read()
    pattern = r"^\| ([^|`]+) \|" + r" `([^`]*)` \|" * (columns - 1) + "$"
    rows = re.findall(pattern, text, re.MULTILINE)
    assert rows, f"no {columns}-column test vector in {SPEC}"
    return rows


def _bytes(cell):
    return bytes.fromhex(cell)


VALID = _rows(4)
DROPPED = [(name, wire) for name, wire in re.findall(r"^\| ([^|`]+) \| [^|]+ \| `([0-9a-f ]+)` \|$", open(SPEC).read(), re.MULTILINE)]


def _fields(cell):
    fields = dict(item.split("=", 1) for item in cell.split())
    if fields["type"] == "hello":
        return ("hello", int(fields["version"]), int(fields["controller"]))
    return Frame(int(fields["can_id"], 0), bytes.fromhex(fields["data"]), int(fields["time_us"], 0), fields["extended"] == "1")


def test_the_spec_has_vectors():
    assert len(VALID) >= 5
    assert len(DROPPED) >= 6


@pytest.mark.parametrize("name,fields,record,wire", VALID, ids=[row[0] for row in VALID])
def test_valid_vector(name, fields, record, wire):
    expected = _fields(fields)
    record, wire = _bytes(record), _bytes(wire)
    assert cobs_encode(record) == wire
    assert cobs_decode(wire[:-1]) == record
    assert parse_record(record) == expected
    if isinstance(expected, Frame):
        assert frame_record(expected.can_id, expected.data, expected.extended, expected.time_us) == record


@pytest.mark.parametrize("name,wire", DROPPED, ids=[row[0] for row in DROPPED])
def test_dropped_vector(name, wire):
    wire = _bytes(wire)
    assert wire.endswith(b"\0") and b"\0" not in wire[:-1]
    try:
        record = cobs_decode(wire[:-1])
    except ValueError:
        return
    assert parse_record(record) is None
