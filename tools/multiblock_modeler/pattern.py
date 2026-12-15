"""The Luantorio multiblock pattern and its controller-relative coordinates."""

from collections import Counter
from dataclasses import dataclass

from . import ModelError

FACES = {"front": (0, 0, -1), "back": (0, 0, 1), "left": (-1, 0, 0), "right": (1, 0, 0)}
ROLES = {"casing", "item_input", "item_output", "fluid_input", "fluid_output", "energy_input", "energy_output"}
LIMITS = {"item": 8, "fluid": 8, "energy_input": 1, "energy_output": 1}


def add(first, second):
    return tuple(a + b for a, b in zip(first, second))


def rotate(point, quarter_turns):
    """Luanti horizontal facedir. At rotation 1 local +Z becomes world +X."""
    x, y, z = point
    return ((x, y, z), (z, y, -x), (-x, y, -z), (-z, y, x))[quarter_turns % 4]


@dataclass(frozen=True)
class Cell:
    offset: tuple
    symbol: str
    role: str
    nodes: tuple = ()
    port: dict | None = None

    @property
    def bounds(self):
        return tuple(v - .5 for v in self.offset) + tuple(v + .5 for v in self.offset)

    @property
    def direction(self):
        return FACES[self.port["face"]] if self.port else None


@dataclass
class Pattern:
    size: tuple
    origin: tuple
    members: dict
    air: tuple
    ignored: tuple

    @property
    def checked(self):
        return len(self.members) + len(self.air)

    @property
    def quantities(self):
        return Counter(cell.nodes for cell in self.members.values())

    def oriented(self, rotation):
        return {rotate(offset, rotation): (cell, rotate(cell.direction, rotation) if cell.port else None)
                for offset, cell in self.members.items()}


def parse(layers, controller, symbols):
    if not isinstance(layers, list) or not 1 <= len(layers) <= 16:
        raise ModelError("layers needs 1 to 16 layers")
    if not isinstance(layers[0], list) or not 1 <= len(layers[0]) <= 16:
        raise ModelError("layers[0] needs 1 to 16 rows")
    first = layers[0][0]
    if not isinstance(first, str) or not 1 <= len(first) <= 16:
        raise ModelError("layers[0][0] needs 1 to 16 symbols")
    width, height, depth = len(first), len(layers), len(layers[0])
    positions, controllers = {}, []
    for y, layer in enumerate(layers):
        if not isinstance(layer, list) or len(layer) != depth:
            raise ModelError(f"layers[{y}] has inconsistent depth")
        for z, row in enumerate(layer):
            if not isinstance(row, str) or len(row) != width:
                raise ModelError(f"layers[{y}][{z}] has inconsistent width")
            for x, symbol in enumerate(row):
                point = (x, y, z)
                if symbol == "C":
                    controllers.append(point)
                if symbol not in "C._" and symbol not in symbols:
                    raise ModelError(f"layers[{y}][{z}][{x}] has unknown symbol {symbol!r}")
                positions[point] = symbol
    if len(controllers) != 1:
        raise ModelError("layers requires exactly one C controller")
    origin = controllers[0]
    members, air, ignored = {}, [], []
    port_ids, counts = set(), Counter()
    for point, symbol in positions.items():
        local = tuple(a - b for a, b in zip(point, origin))
        if symbol in "._":
            (air if symbol == "." else ignored).append(local)
            continue
        if symbol == "C":
            members[local] = Cell(local, symbol, "controller", (controller,))
            continue
        rule = symbols[symbol]
        role, nodes = rule["role"], rule["nodes"]
        port = {key: value for key, value in rule.items() if key not in {"role", "nodes"}} if role != "casing" else None
        if port:
            if port["port_id"] in port_ids:
                raise ModelError(f"duplicate port_id {port['port_id']!r} at {local}")
            port_ids.add(port["port_id"])
            category = role if role.startswith("energy_") else role.split("_")[0]
            counts[category] += 1
            if counts[category] > LIMITS[category]:
                raise ModelError(f"layers exceeds the {category} port limit")
            if positions.get(add(point, FACES[port["face"]]), "_") not in "._":
                raise ModelError(f"port {port['port_id']!r} at {local} points into an occupied member")
        members[local] = Cell(local, symbol, role, tuple(nodes), port)
    if len(members) + len(air) > 512:
        raise ModelError("layers exceeds 512 checked positions")
    return Pattern((width, height, depth), origin, members, tuple(air), tuple(ignored))
