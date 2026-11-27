# SPDX-License-Identifier: Apache-2.0
"""The ECU Manifests netsim runs the ECU Applications with (README, Network
Simulator) are written by hand: they must still say what the Applications are."""
import os

import pytest

from conftest import DOOR_BUSES, SIM_DIR
from netsim import load_manifest

APP = os.path.join(SIM_DIR, "apps", "door")


@pytest.mark.parametrize("manifest,build", [("door.ecu.json", "mps2-an386"), ("door.host.ecu.json", "host-mps2-an386")])
def test_the_door_manifests_match_the_door(manifest, build, door_network):
    m = load_manifest(os.path.join(APP, manifest))
    m.check(door_network)
    built = os.path.realpath(os.path.join(SIM_DIR, "build", build, "apps", "door"))
    assert (m.application, m.ecu) == ("door", "Door")
    assert os.path.realpath(m.network_file) == os.path.realpath(os.path.join(SIM_DIR, "networks", "door-supplier", "door.star"))
    assert m.network_value == "DOOR"
    assert {c.bus: c.controller for c in m.channels} == DOOR_BUSES
    for c in m.channels:
        assert os.path.realpath(c.socket) == os.path.join(built, f"door.can{c.controller}.sock")
    assert os.path.realpath(os.path.join(m.directory, m.command[-1])) == os.path.join(built, "door-run")
