"""Versioned JSON, normalized construction patterns and export declarations."""

from copy import deepcopy
import json
import math
import re
from dataclasses import dataclass
from pathlib import Path, PurePosixPath

from . import ModelError
from .pattern import FACES, ROLES, parse, rotate

IDENT = re.compile(r"[a-zA-Z0-9_][a-zA-Z0-9_-]*\Z")
NODE = re.compile(r"[a-zA-Z0-9_]+:[a-zA-Z0-9_]+\Z")
ASSET = re.compile(r"[a-zA-Z0-9_]+\Z")


def require(ok, field, message):
    if not ok:
        raise ModelError(f"{field}: {message}")


def mapping(value, field):
    require(isinstance(value, dict), field, "expected an object")
    return value


def fields(data, keys, field):
    invalid = data.keys() - set(keys.split())
    require(not invalid, field, f"unknown fields {', '.join(sorted(invalid))}")


def text(value, field, pattern=IDENT):
    require(isinstance(value, str) and pattern.fullmatch(value), field, "invalid or missing identifier")
    return value


def integer(value, low, high, field):
    require(type(value) is int and low <= value <= high, field, f"expected integer from {low} to {high}")
    return value


def flag(value, field):
    require(type(value) is bool, field, "expected true or false")
    return value


def sequence(value, field):
    require(isinstance(value, list), field, "expected an array")
    return value


def numbers(value, size, field):
    require(isinstance(value, (list, tuple)) and len(value) == size
            and all(type(n) in (float, int) and math.isfinite(n) for n in value), field,
            f"expected {size} finite numbers")
    return tuple(value)


def coordinate(value, field):
    point = numbers(value, 3, field)
    return tuple(integer(n, -15, 15, field) for n in point)


def relative_path(value, field):
    require(isinstance(value, str) and value, field, "expected a relative path")
    path = PurePosixPath(value)
    require(path.parts and not path.is_absolute() and path.as_posix() == value and all(re.fullmatch(r"[a-zA-Z0-9_.-]+", part) and part not in {".", ".."}
            for part in path.parts), field, "unsafe output path")
    return value


def read_json(path):
    def pairs(items):
        data = {}
        for key, value in items:
            require(key not in data, str(path), f"duplicate JSON key {key!r}")
            data[key] = value
        return data

    def constant(value):
        raise ModelError(f"{path}: nonfinite JSON value {value}")

    try:
        return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=pairs, parse_constant=constant)
    except (OSError, UnicodeError, json.JSONDecodeError) as error:
        raise ModelError(f"{path}: {error}") from error


def normalize_rules(value):
    supplied = mapping(value, "symbols")
    result = {}
    for symbol, raw in supplied.items():
        field = f"symbols.{symbol}"
        # The thermal structures already use '#' for refractory casing in Lua.
        require(symbol == "#" or (len(symbol) == 1 and symbol.isascii() and symbol.isalnum() and symbol != "C"),
                field, "expected '#' or one nonreserved ASCII alphanumeric symbol")
        rule = mapping(raw, field)
        role = rule.get("role")
        require(isinstance(role, str) and role in ROLES, field + ".role", "unsupported member role")
        allowed = "node nodes role"
        if role != "casing":
            allowed += " port_id face"
            if role.startswith("item_"):
                allowed += " inventory"
            elif role.startswith("fluid_"):
                allowed += " tank_id max_transfer"
            else:
                allowed += " tier"
        fields(rule, allowed, field)
        require(("nodes" in rule) != ("node" in rule), field, "specify node or nodes")
        nodes = sequence(rule["nodes"], field + ".nodes") if "nodes" in rule else [rule["node"]]
        nodes = [text(node, field + ".node", NODE) for node in nodes]
        require(nodes and len(nodes) == len(set(nodes)), field, "empty or duplicate node alternatives")
        require(role == "casing" or len(nodes) == 1, field, "ports require a single construction node")
        entry = {"role": role, "nodes": nodes}
        if role != "casing":
            entry["port_id"] = text(rule.get("port_id"), field + ".port_id")
            face = rule.get("face")
            require(isinstance(face, str) and face in FACES, field + ".face", "expected a horizontal face")
            entry["face"] = face
            if role.startswith("item_"):
                entry["inventory"] = text(rule.get("inventory"), field + ".inventory")
            elif role.startswith("fluid_"):
                entry["tank_id"] = text(rule.get("tank_id"), field + ".tank_id")
                if "max_transfer" in rule:
                    entry["max_transfer"] = integer(rule["max_transfer"], 1, 4, field + ".max_transfer")
            else:
                entry["tier"] = integer(rule.get("tier"), 1, 255, field + ".tier")
        result[symbol] = entry
    return result


def collision_config(value, pattern):
    config = mapping(value, "collision")
    fields(config, "mode overrides", "collision")
    mode = config.get("mode", "hybrid")
    require(mode in ("auto", "manual", "hybrid"), "collision.mode", "expected auto, manual or hybrid")
    overrides = sequence(config.get("overrides", []), "collision.overrides")
    require(mode != "auto" or not overrides, "collision.overrides", "auto mode does not accept overrides")
    for index, entry in enumerate(overrides):
        field = f"collision.overrides[{index}]"
        entry = mapping(entry, field)
        fields(entry, "offset operation collision selection index", field)
        p = coordinate(entry.get("offset"), field + ".offset")
        require(p in pattern.members, field + ".offset", "expected a physical cell")
        operation = entry.get("operation", "replace")
        require(operation in ("replace", "add", "remove", "adjust"), field, "unknown override operation")
        require("collision" in entry or "selection" in entry, field, "specify collision or selection")
        if operation in ("remove", "adjust"):
            integer(entry.get("index"), 0, 100000, field + ".index")
        for key in ("collision", "selection"):
            if key not in entry:
                continue
            boxes = sequence(entry[key], field + "." + key)
            require(operation != "remove" or len(boxes) == 0, field, "remove takes an empty array")
            require(operation != "adjust" or len(boxes) == 1, field, "adjust takes one box")
            for box in boxes:
                coords = numbers(box, 6, field + "." + key)
                require(all(-.5 <= n <= .5 for n in coords)
                        and all(b > a for a, b in zip(coords, coords[3:])), field, "invalid local nodebox")


@dataclass
class Manifest:
    path: Path
    raw: dict
    pattern: object
    symbols: dict
    variants: list
    anchors: dict

    @property
    def id(self):
        return self.raw["id"]

    @property
    def prefix(self):
        return self.raw["export"]["asset_prefix"]

    @property
    def report_path(self):
        return f".modeler/{self.id}.json"

    def asset_path(self, category, suffix, extension):
        directory = self.raw["export"].get(category + "_dir", category)
        return f"{directory}/{self.prefix}_{suffix}.{extension}"

    def runtime_definition(self):
        return {
            "id": self.id, "version": self.raw["structure_version"], "controller": self.raw["controller"]["node"],
            "layers": deepcopy(self.raw["layers"]), "symbols": deepcopy(self.symbols),
            "variants": [{key: deepcopy(entry[key]) for key in ("offset", "base_node", "formed_node", "rotation_offset", "active_node")
                          if key in entry} for entry in self.variants],
            "orientations": [[{"offset": list(where), **({"direction": list(direction)} if direction else {})}
                              for where, (_, direction) in self.pattern.oriented(rotation).items()]
                             for rotation in range(4)],
        }


def variants_for(raw, pattern):
    inputs = {}
    for index, item in enumerate(sequence(raw.get("variants", []), "variants")):
        field = f"variants[{index}]"
        item = mapping(item, field)
        fields(item, "offset base_node formed_node mesh rotation_offset", field)
        p = coordinate(item.get("offset"), field + ".offset")
        base = text(item.get("base_node"), field + ".base_node", NODE)
        require(p in pattern.members and base in pattern.members[p].nodes, field, "offset and node must match a member")
        require((p, base) not in inputs, field, "duplicate visual mapping")
        if "formed_node" in item:
            text(item["formed_node"], field + ".formed_node", NODE)
        if "mesh" in item:
            text(item["mesh"], field + ".mesh", ASSET)
        inputs[p, base] = item
    result, names = [], set()
    for offset, cell in pattern.members.items():
        coords = "_".join(f"m{-n}" if n < 0 else str(n) for n in offset)
        for index, base in enumerate(cell.nodes):
            item = inputs.get((offset, base), {})
            structure_id = raw["id"].replace("-", "_")
            default = f"{raw['namespace']}:{structure_id}_formed_{coords}"
            if len(cell.nodes) > 1:
                default += f"_{index + 1}"
            controller = raw["controller"] if cell.role == "controller" else {}
            formed = item.get("formed_node", controller.get("formed_node", default))
            require(not (controller.get("formed_node") and item.get("formed_node")
                         and controller["formed_node"] != formed), f"variants {offset}", "contradictory controller name")
            active = controller.get("active_node")
            rotation = integer(item.get("rotation_offset", 0), 0, 3, f"variants {offset}.rotation_offset")
            require(not controller or rotation == 0, f"variants {offset}", "controller rotation offset must be zero")
            for name in (formed, active) if active else (formed,):
                require(NODE.fullmatch(name) and name.startswith(raw["namespace"] + ":") and name not in names
                        and all(name not in member.nodes for member in pattern.members.values()),
                        f"variants {offset}", f"invalid, duplicate or construction node used as visual: {name}")
                names.add(name)
            entry = {"offset": list(offset), "base_node": base, "formed_node": formed,
                     "mesh": item.get("mesh", formed.split(":")[1]), "rotation_offset": rotation}
            if active:
                entry["active_node"] = active
            result.append(entry)
    return result


def load(path):
    path = Path(path)
    try:
        raw = mapping(read_json(path), "manifest")
        fields(raw, "schema_version id namespace structure_version controller layers symbols texture export "
                    "collision geometry_budget materials preview connector_anchors scaffold", "manifest")
        if raw.get("scaffold"):
            raise ModelError("scaffold: choose the actual controller, layers and symbols, then remove scaffold")
        integer(raw.get("schema_version"), 1, 1, "schema_version")
        text(raw.get("id"), "id")
        text(raw.get("namespace"), "namespace", ASSET)
        integer(raw.get("structure_version"), 1, 2147483647, "structure_version")
        controller = mapping(raw.get("controller"), "controller")
        fields(controller, "node symbol formed_node active_node", "controller")
        require(controller.get("symbol", "C") == "C", "controller.symbol", "must be C")
        text(controller.get("node"), "controller.node", NODE)
        for key in ("formed_node", "active_node"):
            if key in controller:
                text(controller[key], "controller." + key, NODE)
        texture = mapping(raw.get("texture"), "texture")
        fields(texture, "atlas_size tile_size padding active_variant front_material front_size material_order", "texture")
        atlas_size = integer(texture.get("atlas_size", 64), 32, 256, "texture.atlas_size")
        require(atlas_size in {32, 64, 128, 256}, "texture.atlas_size", "use 32, 64, 128 or 256")
        tile = integer(texture.get("tile_size", 16), 4, atlas_size, "texture.tile_size")
        integer(texture.get("padding", 1), 0, (tile - 2) // 2, "texture.padding")
        require(atlas_size % tile == 0, "texture.tile_size", "must divide atlas_size")
        if "active_variant" in texture:
            flag(texture["active_variant"], "texture.active_variant")
        require("active_node" not in controller or texture.get("active_variant"), "controller.active_node",
                "requires texture.active_variant")
        if "front_material" in texture:
            text(texture["front_material"], "texture.front_material")
        if "front_size" in texture:
            integer(texture["front_size"], 8, 256, "texture.front_size")
        export = mapping(raw.get("export"), "export")
        fields(export, "format asset_prefix lua_file models_dir textures_dir legacy_layout baseline variants obj_header", "export")
        require(export.get("format") == "obj", "export.format", "expected obj")
        text(export.get("asset_prefix"), "export.asset_prefix", ASSET)
        lua = relative_path(export.get("lua_file"), "export.lua_file")
        require("/" not in lua and lua.endswith("_geometry.lua"), "export.lua_file", "expected *_geometry.lua in root")
        for category in ("models", "textures"):
            key = category + "_dir"
            if key in export:
                require(relative_path(export[key], "export." + key).split("/")[0] == category,
                        "export." + key, f"must be inside {category}")
        if "obj_header" in export:
            header = export["obj_header"]
            require(isinstance(header, str) and len(header) <= 128 and header.isascii() and header.isprintable(),
                    "export.obj_header", "use a one-line ASCII header")
        if "legacy_layout" in export:
            flag(export["legacy_layout"], "export.legacy_layout")
        if "baseline" in export:
            require(relative_path(export["baseline"], "export.baseline") == "baseline.json",
                    "export.baseline", "expected baseline.json beside the manifest")
        budget = mapping(raw.get("geometry_budget", {}), "geometry_budget")
        fields(budget, "target_triangles_per_cell warning_triangles_per_cell warning_boxes_per_cell", "geometry_budget")
        for key, value in budget.items():
            integer(value, 1, 100000, "geometry_budget." + key)
        settings = mapping(raw.get("preview", {}), "preview")
        fields(settings, "size", "preview")
        if "size" in settings:
            integer(settings["size"], 128, 1600, "preview.size")
        symbols = normalize_rules(raw.get("symbols"))
        pattern = parse(raw.get("layers"), controller["node"], symbols)
        collision_config(raw.get("collision", {}), pattern)
        anchors = {}
        ports = {cell.port["port_id"]: cell for cell in pattern.members.values() if cell.port}
        for name, value in mapping(raw.get("connector_anchors", {}), "connector_anchors").items():
            require(name in ports, f"connector_anchors.{name}", "unknown port")
            anchor = numbers(value, 3, f"connector_anchors.{name}")
            cell = ports[name]
            delta = tuple(n - c for n, c in zip(anchor, cell.offset))
            require(all(abs(n) <= .5 for n in delta)
                    and abs(sum(n * d for n, d in zip(delta, cell.direction)) - .5) <= 1e-8,
                    f"connector_anchors.{name}", "anchor must be on the outward cell boundary")
            anchors[name] = anchor
        variant_data = dict(raw, variants=export.get("variants", []))
        return Manifest(path, raw, pattern, symbols, variants_for(variant_data, pattern), anchors)
    except ModelError as error:
        raise ModelError(f"{path}: {error}") from error
