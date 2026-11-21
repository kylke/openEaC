# SPDX-License-Identifier: Apache-2.0
"""Black-box test harness (adr/0008): runs ECU Applications in an emulator, talks
to their Bus Channels and console, and plays the Rest of Bus from a network (a
Network Description, or a Network Extension of it).

Kept free of anything specific to this repository: it is the seed of the network
simulation tool and will move to its own repository.
"""
from .channel import BusChannel, Frame, PROTOCOL_VERSION
from .codec import decode, encode, physical, raw
from .ecu import Ecu
from .network import Network, load_network
from .rest_of_bus import RestOfBus

__all__ = ["BusChannel", "Ecu", "Frame", "Network", "PROTOCOL_VERSION", "RestOfBus", "decode", "encode", "load_network", "physical", "raw"]
