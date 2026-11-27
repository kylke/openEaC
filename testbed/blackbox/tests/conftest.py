# SPDX-License-Identifier: Apache-2.0
"""Black-box Tests of this repository's ECU Applications, played by the Network
Simulator (netsim, the tools/netsim submodule). ctest (blackbox/CMakeLists.txt) sets
EAC_TESTBED_DIR (the testbed/ sources) and EAC_APPS_DIR (the built Applications)."""
import os
import sys

import pytest

NETSIM_SRC = os.path.join(os.path.dirname(__file__), "..", "..", "..", "tools", "netsim", "src")
if not os.path.isdir(os.path.join(NETSIM_SRC, "netsim")):
    sys.exit(f"Network Simulator not found in {os.path.normpath(NETSIM_SRC)}: run git submodule update --init tools/netsim")
sys.path.insert(0, NETSIM_SRC)

from netsim import Ecu, RestOfBus, load_network  # noqa: E402

# apps/door/config.star: buses = {"Body": "CAN0"}; CAN0 is id 0 in target.star. The
# Door's hand-written ECU Manifests repeat it (test_manifests.py).
DOOR_BUSES = {"Body": 0}

SIM_DIR = os.environ.get("EAC_TESTBED_DIR", os.path.join(os.path.dirname(__file__), "..", ".."))
APPS_DIR = os.environ.get("EAC_APPS_DIR", os.path.join(SIM_DIR, "build", "mps2-an386", "apps"))


@pytest.fixture(scope="session")
def body():
    """The OEM's Network Description."""
    return load_network(os.path.join(SIM_DIR, "networks", "oem", "body.star"), "BODY")


@pytest.fixture(scope="session")
def door_network():
    """The body network as the Door's supplier extends it: what the Door implements."""
    return load_network(os.path.join(SIM_DIR, "networks", "door-supplier", "door.star"), "DOOR")


def ecu_application(name, buses):
    """An ECU Application of this repository; buses: bus name -> CAN controller id
    (its implements(buses), through the Target Description)."""
    directory = os.path.join(APPS_DIR, name)
    return Ecu(
        os.path.join(directory, f"{name}-run"),
        channels={bus: os.path.join(directory, f"{name}.can{controller}.sock") for bus, controller in buses.items()},
    )


@pytest.fixture
def door():
    with ecu_application("door", DOOR_BUSES) as ecu:
        yield ecu


@pytest.fixture
def bcm(door_network, door):
    """The Bcm, the rest of the body network around the Door."""
    rest = RestOfBus(door_network, "Door", door.channels).start()
    yield rest
    rest.stop()
