# Multiblock modeling

[Architecture index](README.md)

## 18. Multiblock Modeling Toolkit

Use the [repository modeling skill](../../.agents/skills/luantorio-multiblock-modeler/SKILL.md) and this Toolkit for new formed models. Preserve controller-relative axes, all four orientations, approved gameplay footprints and exact construction identities. Review actual exported previews before integration.

Task 07.1 provides a development-only model pipeline. The authoritative gameplay structures remain in Lua. The toolkit produces static OBJ, PNG, and Lua presentation data for the existing formed-variant API. A runtime copy of the mod contains everything needed to operate a plant with an empty executable search path.

### Model sources and processing

Each model has a version 1 `manifest.json` and a trusted `model.py` implementing `build_model(context)`. The manifest identifies the construction pattern, original node alternatives, port faces and resources, visual names, atlas layout, and export settings. The model describes industrial forms and may supply reviewed collision and selection overrides. `pattern.py` locates the controller, parses physical cells, reserved air and ignored positions, and validates the same limits and outward port rules as the Lua API. `manifest.py` validates the JSON and produces the expected runtime definition used for the integration comparison.

`geometry.py`, `primitives.py` and `industrial_parts.py` provide face-corner geometry, transforms, boxes, bevels, cylinders, tubes, frusta, pipes, panels, and small industrial parts. The splitter clips each face against intersected node cells, checks surface area and matches UV and normal samples across shared boundaries. Its seams preserve deliberate UV and hard-normal boundaries between source faces. Geometry in nonphysical cells fails validation. Designs can use a master mesh, explicitly positioned cell pieces, or both. Numerical tolerances and the stable OBJ unit-scale, X reflection and winding conversion are documented in the developer guide.

`materials.py` and `texture_atlas.py` provide deterministic pixel-art surfaces with region padding and half-texel UV insets. `collision.py` partitions small primitive hints and applies reviewed manual and hybrid overrides. Selection data is generated separately. `export.py` emits stable visual assets, optional mesh reuse and formed-variant declarations. It gives the Coal Power Plant its original array rows alongside the declarative mapping. `validation.py` inspects existing OBJ, PNG, and Lua outputs and reports advisory complexity budgets. A Luanti fixture exports `get_definition()`, all four rotated positions and directions, and actual registered visual fields. The toolkit rejects a mismatch when validating against that export.

`pipeline.py`, `install.py` and `cli.py` stage, validate, and install deterministic outputs. A per-machine inventory under `.modeler/` holds paths, checksums, visual data and geometry statistics. Installation checks ownership across models and refuses unsafe destinations or unknown existing assets. An atomic replacement applies to an individual file. The installer uses a lock and attempts to roll back earlier replacements on failure. `build --check` compares an independently rebuilt staging set without writing into the mod. `preview.py` reassembles actual OBJ assets and samples their atlas pixels with a software depth buffer. Orthographic and isometric PNGs have independent overlay options for bounds, ports and nodes. Client lighting, smoke, and sounds are verified separately from offline previews. [Developer guide and complete example](../../tools/README-modeler.md)

### Reference migration and results

The migration captured checksums for 29 pre-toolkit assets. The 24 plant OBJs, three PNGs and the turbine audio are byte-identical to that baseline. The three PNGs also match the saved pixel hashes. The Lua data file is the only changed legacy asset. It has a toolkit header and a generated `formed_variants` field alongside the original numeric array. Existing plant runtime code continues using its original compatible rows. Exports from Luanti's registered definitions before and after the migration compared byte for byte, including the node IDs, drops, rotations, mesh and texture bindings, boxes and light values.

The reference plant has 24 cells, 24 unique meshes, 24 formed mappings and an additional active controller. Its 2,460 triangles average 102.5 per cell, peak at 246 in a single cell, and use 16 materials. The three textures occupy 8,285 encoded bytes. The runtime has 55 collision and 55 selection boxes. The off-center service fixture has four cells, six variant mappings, four unique meshes and 396 triangles. Its two casing choices restore their own original nodes. The fixture uses a nonzero port visual rotation, one reserved air cell, one ignored cell, and independent reviewed selection and collision boxes. The controller's collision box count triggers an advisory warning. The fixture registers only in its disposable test mod.

All 19 offline tests and all five Task 07 Luanti 5.18.1 suites passed. The tests cover deterministic clean builds from different source and output directories, altered-file detection, malformed manifests and exported files, invalid geometry, UV and normal interpolation, installation preflight and rollback, and preview modes. A plant saved before the migration activated with its original placement and structure IDs, generation, facedir, 9 Coal, 77 L Water, 2,760 FE and 6 loaded fuel seconds. The same save loaded in a copied mod with its tooling absent and an empty executable search path. The service fixture was formed, toggled and restored in all four orientations. The 100-plant server check measured about 204 ms for formation and 178 ms for unforming in an isolated test. These timings measure server-side batches.

In three clean local runs, the median staged build and validation took about 196 ms for the plant and 38 ms for the fixture. The corresponding 640-pixel isometric previews took about 667 ms and 146 ms. These measurements cover the offline toolkit.

The offline previews cover both models. A fresh Luanti client capture used the regenerated plant assets and shows actual mesh lighting, combustion glow, and connected external equipment. The offline renderer uses opaque atlas textures and simplified lighting. Blender's optional workflow was outside the verification, and the fresh client capture ran with audio muted. The original loop's encoded bytes still match the baseline.

- Plant [Offline isometric preview](../../screenshots/modeler/coal-power-plant.png), [Collision overlay](../../screenshots/modeler/coal-power-plant-collisions.png), [Luanti 5.18.1 capture](../../screenshots/modeler/coal-power-plant-luanti.jpg).
- Fixture [Port overlay](../../screenshots/modeler/service-module-ports.png), [Exploded preview](../../screenshots/modeler/service-module-exploded.png).
- Added source and reports [Toolkit package](../../tools/multiblock_modeler/), [Plant manifest, model, sound helper and baseline](../../tools/machine_models/coal_power_plant/), [Ownership inventory](../../.modeler/coal_power_plant.json), [Test suite and fixture](../../tests/modeler/), [Pillow dependency pin](../../tools/requirements-modeler.txt).
- Updated [Compatibility script](../../tools/generate_coal_plant_assets.py), [Generated legacy Lua data](../../coal_plant_geometry.lua), [Workspace modeling rules](../../AGENTS.md). The root `.gitignore` covers Python caches, generated locks, and disposable previews.

Task 07.2 can use the schema and JSON diagnostics directly. A useful workflow is to draft an approved pattern, run `all` in a temporary output root, review the geometry and selection overlays, and compare the actual Luanti registration before shipping assets.

### Standalone railway station models

The one-node Station T1 and T2 use the toolkit's geometry, material atlas, OBJ export and preview rendering through `python3 -m tools.generate_railway_station` with `--tier 1` or `--tier 2`. Their standalone Lua registration supplies the collision and selection boxes. The T2 atlas and inventory icon are generated from the same model, with the rear coal inlet and local +X Ethanol connector inside the one-node bounds. Run each tier with `--check` to validate and compare the installed files. [Station T2 model and native verification](../../tests/tier2p10/railway_station_t2/README.md)

## 19. Luantorio Multiblock Modeler Codex skill

Task 07.2 adds the repository skill
[`luantorio-multiblock-modeler`](../../.agents/skills/luantorio-multiblock-modeler/SKILL.md).
It can be invoked with `$luantorio-multiblock-modeler` or selected by Codex
for relevant formed-model work. The main instructions choose between Create,
Redesign, Review and Repair. Five stage-specific references cover the design
workflow, visual style, runtime integration, quality gates, and existing
Coal Power Plant and Service Module examples.

The skill establishes the approved footprint, roles and port faces before
making visual decisions. It lets the modeler choose silhouettes, proportions,
details and material use within that scope. It requires actual exported
previews, up to three artistic refinements by default, and six evidence-based
scores targeting 24/30 with every score at least 3. Technical errors block
integration, and triangle and nodebox budgets remain advisory.

Task 07.1 still handles deterministic meshes, atlases, boxes, Lua
presentation data, staged installation and checks. The existing Lua
Multiblock and Formed Variants APIs handle runtime identities, ownership,
bindings and safe restoration. Installed asset checks, registry comparison,
server testing and client interaction are separate evidence. Task 08 used
Create mode for the production example documented in
[Section 20](mv-machines.md#20-mv-assembler).

A fresh Codex 0.174.0 app-server found one repository-scoped copy and applied
the per-run disabled setting. The local workflow checks passed on Luanti
5.18.1, including a test-only Service Module variation and deliberate
logical-face and visual-rotation mismatches. Task 07.2 preserved production
gameplay files and model assets. In one completed matched offline Codex
comparison, both results passed static validation. The skill-enabled export
used 468 triangles versus 532 in the control and used more time and reported
tokens. The [evaluation report](../../tests/modeler_skill/evaluation-report.md)
records the measured traces and validation limits.
