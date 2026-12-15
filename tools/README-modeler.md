# Multiblock Modeling Toolkit

Use this offline toolkit to turn a controller-relative model into Luanti node meshes, pixel-art atlases, fixed nodeboxes, and presentation data for `luantorio.multiblock`. Luanti loads only the generated assets and Lua data. Keep machine production, inventories, fluid, FE, recipes, bindings and lifecycle callbacks in ordinary Lua.

## Setup and commands

Use Python 3.11 or later and Pillow. The reference builds used Python 3.14.10 and Pillow 13.0.0 on Linux. Installation uses the Unix file locking and replacement APIs. `luac` enables an additional syntax check. The runtime fixtures require Luanti, Minetest Game, and a local loopback port. FFmpeg is used only for the optional original turbine loop.

```bash
python -m venv /tmp/luantorio-modeler-venv
/tmp/luantorio-modeler-venv/bin/python -m pip install -r tools/requirements-modeler.txt
python -m tools.multiblock_modeler create demo_press
python -m tools.multiblock_modeler build coal_power_plant
python -m tools.multiblock_modeler build coal_power_plant --check
python -m tools.multiblock_modeler validate coal_power_plant --json
python -m tools.multiblock_modeler preview coal_power_plant --overlay ports --exploded
python -m tools.multiblock_modeler all coal_power_plant
```

These examples assume the repository is the working directory and `python` resolves to the environment with Pillow. The CLI resolves built-in model sources and the default output root from the package location. From another working directory, put the repository on `PYTHONPATH` or use the compatibility script by absolute path.

`create` writes an intentionally incomplete scaffold under `tools/machine_models/ID/`. Fill in the approved pattern, symbols, and controller, then remove the `scaffold` flag. The command refuses to overwrite an existing source directory. Use `--manifest /path/to/manifest.json` for another trusted local source and `--output /path/to/mod` for an alternate asset root. Only build or check model sources you trust. `model.py` runs as ordinary developer Python with your filesystem permissions.

`build` writes a temporary asset set and validates it before installation. `build --check` compares the expected bytes to existing files and returns a failure for missing, changed, or obsolete owned outputs. `validate` reads the installed files and inventory directly. `all` builds, validates, then renders the installed model. `--runtime-definition PATH` compares live Luanti registry data when a test export is available. Plain validation reports its scope as static. A runtime mismatch returns an error.

## Manifest schema

A schema version 1 `manifest.json` needs `id`, `namespace`, `structure_version`, `controller.node`, `layers`, `symbols`, `texture`, and `export`. Register the gameplay pattern in Lua and compare the two definitions. Lua remains authoritative.

| Field | Contract |
| --- | --- |
| `controller` | `node`, optional `symbol` equal to `C`, optional `formed_node` and `active_node`. An active node uses the active atlas. |
| `layers` | Bottom to top. Each layer lists rows front to back, with characters left to right. Exactly one `C` defines the local origin. `.` is reserved air and `_` is ignored. |
| `symbols` | A casing supplies `role` and `node` or `nodes`. Ports use one node and add unique `port_id` and outward `face`. Item ports supply `inventory`, fluid ports supply `tank_id` and optional `max_transfer`, and energy ports supply `tier`. |
| `texture` | `atlas_size` defaults to 64 and can be 32, 64, 128 or 256. `tile_size` defaults to 16. `padding` defaults to 1. Optional fields are `active_variant`, `material_order`, `front_material`, and `front_size`. |
| `export` | `format` is `obj`. Supply `asset_prefix` and a root-level `*_geometry.lua` filename. Optional `models_dir` and `textures_dir` stay within the corresponding media directories. `variants` is a list of overrides keyed by local `offset` and `base_node`, with optional `mesh`, `formed_node`, and `rotation_offset` in 0–3. Controller visual rotation offset is zero. |
| `materials` | Optional palette overrides keyed by material ID. A tile supplies `color`, `accent`, and `details`. |
| `collision` | Optional `mode` and ordered `overrides`. The default mode is `hybrid`. |
| `connector_anchors` | Optional mapping from port IDs to controller-relative contact points on their outward node-cell boundary. |
| `preview`, `geometry_budget` | Optional preview size and advisory budgets for average triangles, per-cell triangles, and box count. |

The default names are derived from the machine ID, offset, and construction alternative. Keep explicit variant names when migrating a model or editing a published structure. The Coal Power Plant manifest pins the established names and uses the legacy layout, a verified legacy OBJ header and an adoption baseline. Its module still consumes the original Lua row shape. New models receive full node IDs, media names, separate collision and selection boxes, and a `formed_variants` table ready for `register_structure`.

A node is one modeling unit. The front is −Z at rotation 0, right is +X, and up is +Y. Rotation 1 maps local +Z to world +X. An occupied node centered at `(x,y,z)` extends 0.5 units along each axis. A port may face an unoccupied cell, air or ignored space. A port facing another occupied member is invalid. The parser enforces the runtime's 16 cells per axis, 512 checked positions, and port counts. Construction quantities for alternative casings are grouped by their allowed alternatives.

## A complete small model

Save this as `tools/machine_models/demo_press/manifest.json` if you want to try the workflow. The example draws a two-node service unit without registering a gameplay machine.

```json
{
  "schema_version": 1,
  "id": "demo_press",
  "namespace": "luantorio",
  "structure_version": 1,
  "controller": {"node": "luantorio:demo_press_controller"},
  "layers": [["CB"]],
  "symbols": {"B": {"role": "casing", "node": "luantorio:industrial_casing"}},
  "texture": {"atlas_size": 64},
  "export": {
    "format": "obj",
    "asset_prefix": "luantorio_demo_press",
    "lua_file": "demo_press_geometry.lua"
  }
}
```

Save the source beside it as `model.py`.

```python
from tools.multiblock_modeler.industrial_parts import control_panel
from tools.multiblock_modeler.primitives import box, cylinder

def build_model(context):
    model = context.new_model()
    model.group = "frame"
    box(model, (-.44, -.5, -.36, 1.44, -.28, .36), "dark_steel")
    model.group = "drive"
    cylinder(model, 0, -.2, 1.25, (.01, 0), .25, "steel",
             end="brass", smooth=True)
    control_panel(model, (0, .04, -.27), .38, .32, .06)
    return model
```

Run `python -m tools.multiblock_modeler all demo_press --output /tmp/demo-press-assets`. The built-in draft stays a development artifact until you register a matching production controller and pattern yourself. For a tested version with a port, alternatives, a reserved air cell and an ignored cell, see the independent fixture under `tests/modeler/fixtures/service_module/`.

## Geometry and materials

Use `Model.face()` for polygons with one UV and optional normal per corner. Assign `model.group` for diagnostic names. Separate face-corner attributes keep distinct hard normals and UV seams. Use `translated`, `rotated`, `scaled`, and `combine` to compose parts. Use `model.explicit_cell(offset, local_model)` when a part is easier to draw relative to its node. Explicit cell geometry goes through the same bounds and material checks.

The primitive library includes `box`, `beveled_box`, `panel`, `cylinder`, and `pipe`. `cylinder` supports tapered radius, capped ends, hollow tubes, and hard or smooth side normals. `pipe` supports straight and rounded elbow paths. Cylinders use the two non-axis coordinates in cyclic order for their center. The industrial library supplies flanges, reinforcement bands, bolt heads, riveted and control panels, ventilation grilles, ribbed housings, platforms, supports, status indicators, electrical and fluid connectors, and an open item chute. Use `collision=False` on minor details where a surrounding support already supplies the collision surface.

Surface winding points outward by the cross product of adjacent edges. The splitter keeps convex polygons and ear-clips concave ones. Each candidate node clips the source polygon against six planes, interpolating position, UV and smooth normal with the same edge parameter. The solid side of an exactly coplanar face owns that surface, with a fallback to the sole permitted cell for an exterior sheet. The splitter emits the surviving triangles without adding cut caps. A separate cap can be modeled explicitly. It rejects positive-area placement in air, ignored cells or outside the physical footprint. It checks source area after partitioning and checks matching boundary samples within each continuous source polygon.

Plane and degeneracy comparisons use `1e-8`, seam attributes and area comparisons use `1e-7` with relative adjustment for area, and connector contact uses 0.002 nodes. OBJ positions and UVs use five-decimal rounding and at most five significant digits. The readback tolerance for those quantized results is 0.00002. This format matches the pre-migration plant's OBJ precision. OBJ mesh nodes use one OBJ unit per Luanti node. Export recenters each piece, applies the inverse visual rotation, reflects X for Luanti's OBJ loader, and reverses winding. Readback inverts that transform. [Luanti 5.18.1 Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md)

The palette includes steel, dark steel, iron, brass, copper, electrum, refractory, insulation, glass, panel, both indicator states, and combustion. Use material-local UVs between 0 and 1. The generator assigns each material a deterministic RGB atlas region and samples within texel centers. A padding border repeats edge pixels. Set explicit `material_order` when you need stable UV regions while adding materials. Idle and active atlas regions line up exactly. The Coal Power Plant uses its original unpadded layout and texture pixels.

## Collision, review and previews

In `auto` mode, primitive hints are split and converted to local nodeboxes. `model.collision(bounds)` and `model.selection(bounds)` provide explicit global hints. When the model supplies no selection hints for a cell, selection uses its geometry grouped by source component. Open tubes do not fill their bore with an automatic collision volume. In `manual` mode, the model starts with empty collision boxes. `hybrid` starts with automatic physical boxes and lets you adjust them. Call `model.box_override(offset, collision=[...], selection=[...])` or use manifest entries with `offset`, `collision`, and/or `selection`. The operations are `replace`, `add`, `remove`, and `adjust`. The last two take a zero-based `index`, using an empty list to remove or one replacement box to adjust. Boxes must be finite, have positive volume, and remain within their local cell. Review selection and collision individually in all orientations, especially for reachable ports and openings.

The renderer reads actual exported OBJ and PNG assets, reassembles the cells, and uses an orthographic depth buffer and nearest-neighbor atlas sampling. It renders six camera views, all four rotations, and active controls where configured. Use `--view front`, `--orientation 2` and repeat `--overlay cells|collisions|selection|ports|segments` as needed. An exploded view is available with `--exploded`. Default output is `.modeler/previews/ID/`, and `--preview-dir` overrides it. Technical wireframes overlay the scene so hidden bounds can be inspected. Lighting uses one simplified directional light and opaque textures. Luanti has its own lighting, perspective, and effects. Validate interaction and shadows in a Luanti client before relying on an offline preview for gameplay.

Reports under `.modeler/ID.json` record ownership, SHA-256 checksums, mesh and atlas mappings, statistics, and static validation. A valid installation can reuse byte-identical meshes for distinct registrations. The installer uses a project-local lock, preflights ownership and symlinks, stages swaps, and attempts rollback when installation fails. It removes an obsolete owned output only when it matches the last recorded digest. Individual replacements use atomic renames. A sudden process or filesystem failure can interrupt a multi-file install. Recover with `build --check` and the ownership inventory. A full factory's FPS and world scheduling cannot be inferred from geometry counts.

## Reference and runtime verification

```bash
python tools/generate_coal_plant_assets.py --check
python tools/generate_coal_plant_assets.py --check --sound
python -m unittest discover -s tests/modeler -v

assets=$(mktemp -d)
world=$(mktemp -d)
python -m tools.multiblock_modeler all service_module \
  --manifest tests/modeler/fixtures/service_module/manifest.json --output "$assets"
bash tests/modeler/run-runtime.sh fixture "$world" "$assets"
python -m tools.multiblock_modeler validate service_module \
  --manifest tests/modeler/fixtures/service_module/manifest.json --output "$assets" \
  --runtime-definition "$world/definition.json"

plant_world=$(mktemp -d)
bash tests/modeler/run-runtime.sh export "$plant_world"
python -m tools.multiblock_modeler validate coal_power_plant \
  --runtime-definition "$plant_world/definition.json"
```

The compatibility script still builds the original Coal Power Plant files with no arguments. Pass `--sound` to request audio reconstruction; it verifies the encoded bytes against the original before writing a missing loop. Other modeling workflows use no audio tools. Byte equality is verified for the pinned Pillow and installed FFmpeg build. Cross-version encoder bytes may differ.

For a new machine, keep its approved gameplay pattern, 3D source, collision review, and Luanti verification together. A future Task 07.2 Skill can use the schema and JSON diagnostics here to drive scaffolding, preview review, and runtime validation. Keep destructive replacement, gameplay registration, and runtime evidence as explicit developer steps.

- [Coal Power Plant source](machine_models/coal_power_plant/model.py)
- [Coal Power Plant manifest](machine_models/coal_power_plant/manifest.json)
- [Independent fixture](../tests/modeler/fixtures/service_module/)

## Repository-local Codex skill

For work on formed industrial models, invoke `$luantorio-multiblock-modeler`
from this repository or describe the modeling task for implicit discovery.
Its four modes are Create for an approved new model, Redesign for an existing
appearance, Review for read-only inspection, and Repair for a specific defect.
It uses this Toolkit for generation and validation, and asks for evidence
from real exported previews and the applicable Luanti tests.
[Skill instructions](../.agents/skills/luantorio-multiblock-modeler/SKILL.md)

The [evaluation guide](../tests/modeler_skill/README.md) provides local
workflow checks, Codex discovery and invocation cases, and instructions to
repeat a bounded comparison. Use disposable copies for all evaluations.

The [MV Assembler](machine_models/assembler/manifest.json) is a production
example from Create mode. It uses a static robotic arm, two independently
colored feed ports and an active controller with a task light. Build it
with the same Toolkit commands and use the separate media generator for its
original inventory icons and positional work sound.

```bash
python -m tools.multiblock_modeler build assembler
python -m tools.multiblock_modeler build assembler --check
python tools/machine_models/assembler/media.py
```

See the [Task 08 verification report](../tests/tier2p8/README.md) for registry
comparison, gameplay tests, previews and Luanti client captures.
