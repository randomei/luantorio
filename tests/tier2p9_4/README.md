# Tier 2 Task 09.4 implementation and verification

## Manual transition for existing worlds

1. On the previous mod version, disable each formed Advanced Alloy Furnace and Coke Oven. Recover input and output items and drain any Creosote you want to keep through the oven's outlet.
2. Unform each structure with the Factory Wrench before updating the mod.
3. After updating, form the structures again with the Factory Wrench. Rebuild from ordinary construction blocks if necessary.

This development update uses the specification's manual transition. It does not convert old formed instances or guarantee retention of unfinished work, stored FE or the instance ID across the transition. Normal save and restart recovery was tested on newly formed structures.

## Advanced Alloy Furnace

The unformed controller retains `luantorio:alloy_furnace_controller`. The new idle mesh `luantorio:alloy_furnace_controller_formed` and the existing working ID `luantorio:alloy_furnace_controller_active` share the controller mesh and boxes. Eleven other hidden members complete the model. The same 3×2×2 pattern accepts seven Refractory Casings, two ordinary Item Input Ports, one ordinary Item Output Port and one ordinary LV Energy Port. At rotation zero, A and B face left at `(-1,0,0)` and `(-1,0,1)`, the casting output faces right at `(1,0,0)`, and the LV cabinet faces back at `(1,0,1)`. The shared multiblock API rotates the positions and transfer faces together.

The model was built with `$luantorio-multiblock-modeler` in Redesign mode. The [manifest](../../tools/machine_models/alloy_furnace/manifest.json) and [model source](../../tools/machine_models/alloy_furnace/model.py) generate the [runtime mappings and nodeboxes](../../alloy_furnace_geometry.lua), [mesh and atlas inventory](../../.modeler/alloy_furnace.json), 12 OBJ files and two atlases. The Toolkit now accepts `#` as a manifest symbol, matching the runtime declaration. The [Furnace implementation](../../alloy_furnace.lua) uses the existing formed variants API. Damage and unforming restore the recorded construction nodes and orientations when the occupied volumes are clear.

| Generated asset metric | Measured result |
| --- | ---: |
| Physical cells, formed mappings and meshes | 12 each |
| Triangles, total | 1,916 |
| Triangles, average per cell | 159.7 |
| Triangles, largest cell | 458 |
| Selection and collision boxes | 25 selection, 91 collision |
| OBJ files, encoded total | 105,916 bytes |
| Atlases | 64×64 each |
| Idle and active atlas sizes | 3,116 and 3,127 bytes |

The model exceeds the advisory 1,800-triangle target by 116 triangles. The center front and center rear exceed the 300-triangle cell advisory. Both contain clipped sections of the circular crucible and three copper windings. The center front also holds the inspection window and controls. The refinement removed concealed faces and simplified the rear fan grille. The collision, selection, cell bounds and runtime declaration passed validation.

The active controller lights the inspection window and indicator and keeps light level 5. The existing smelter loop and spark cadence follow live work. Sparks originate at the rotated window. The model uses the existing controller-only active swap and introduces no periodic visual updates or persistent entities.

| Visual review | Assessment |
| --- | --- |
| Silhouette | 4/5. The capped crucible and exposed copper rings identify the induction furnace from the front and sides. |
| Functional expression | 4/5. An open blue feed and recessed ochre feed lead to the crucible, while the casting tray leads out. |
| Proportions | 4/5. The two-block height balances the upper chamber and low support frame. |
| Visual unity | 4/5. Continuous rails and refractory panels join the feed, chamber and casting area. |
| Style consistency | 4/5. Restrained panels and pixel density match the Industrial Sieve and Sawmill. |
| Readability | 4/5. The controller window, both feeds, the tray and the rear copper LV connector have distinct shapes and colors. |

The visual review scored 24/30. [Front](../../screenshots/thermal-machines/offline/front.png) · [Rear](../../screenshots/thermal-machines/offline/rear.png) · [Left](../../screenshots/thermal-machines/offline/left.png) · [Right](../../screenshots/thermal-machines/offline/right.png) · [Isometric idle](../../screenshots/thermal-machines/offline/isometric.png) · [Active](../../screenshots/thermal-machines/offline/active.png) · [Ports](../../screenshots/thermal-machines/offline/ports.png) · [Cell boundaries](../../screenshots/thermal-machines/offline/cells.png) · [Collision](../../screenshots/thermal-machines/offline/collisions.png) · [Selection](../../screenshots/thermal-machines/offline/selection.png) · [Rotation 0](../../screenshots/thermal-machines/offline/rotation_0.png) · [Rotation 1](../../screenshots/thermal-machines/offline/rotation_1.png) · [Rotation 2](../../screenshots/thermal-machines/offline/rotation_2.png) · [Rotation 3](../../screenshots/thermal-machines/offline/rotation_3.png).

## Coke Oven

The [Oven implementation](../../coke_oven.lua) uses the modeler skill's Repair scope. The 3×3×3 refractory shell, reserved air cell and both controller appearances are preserved. Three partial formed mappings add `luantorio:coke_oven_formed_coal_input` on the left, `luantorio:coke_oven_formed_coke_output` on the right and `luantorio:coke_oven_formed_creosote_output` at the rear. Each is a full cube with the same collision and selection as its universal construction port. The other members use their ordinary construction visuals throughout operation.

The [texture generator](../../tools/generate_coke_oven_ports.py) copies the original connector pixels onto the 32×32 Refractory Casing texture. The casing meets the adjacent refractory blocks, and the original item and brass fluid connectors stay recognizable. Ordinary universal ports retain their Industrial Casing textures. The shared lifecycle restores their exact node names and orientations after release. Both changes use the existing item, energy and fluid adapters.

## Gameplay contract and tests

The pre-change registry export and current export matched byte for byte. They cover both construction crafts and layouts, port offsets and roles, controller inventories, energy and tank definitions, catch-up limits, registered recipes and ordinary node tiles and boxes. SHA-256 checks also matched all pre-existing model, texture and sound files. The baseline was captured from the pre-change mod in a disposable world.

| Recipe | Inputs | Outputs | Live work |
| --- | --- | --- | --- |
| Steel | 4 Iron and 1 Coal Coke | 4 Steel Ingots | 960 FE over 12 s at full power |
| Brass | 1 Copper and 1 Zinc | 2 Brass Ingots | 320 FE over 4 s |
| Electrum | 1 Gold and 1 Silver | 2 Electrum Ingots | 480 FE over 6 s |
| Solder | 1 Tin and 1 Lead | 2 Solder Ingots | 320 FE over 4 s |
| Bronze | 8 Copper and 1 Tin | 9 vanilla Bronze Ingots | 1,440 FE over 18 s |
| Coking | 1 Coal Lump | 1 Coal Coke and 1 L Creosote | 12 s, 0 FE |

The Furnace retains its 4,000 FE buffer, 160 FE/s LV input and 80 FE/s working limit. The Coke Oven retains its 50 L Creosote tank and 4 L/s outlet. Coal Coke burns for 30 seconds. The Bronze grid recipe and Brass Blend route remain available.

- **Asset checks.** Runtime comparison and deterministic regeneration passed in staging and against the installed assets. The three Coke Oven face textures matched the generator. All 19 Modeling Toolkit unit tests passed.
- **Lifecycle on Luanti 5.18.1.** Formation, visual mappings, transfer faces, selection and collision, active controller swaps, suspension and resumption, damage, repair and restoration passed in all four rotations. The registered load callback restored an intentionally unavailable member and preserved a replacement node and a newer binding. Unbound visual nodes could not transfer resources. Formation averaged 1.31 ms for the Furnace and 0.69 ms for the Oven across four rotations on the test machine. This measures the formation call, with all construction blocks already placed.
- **Save and restart.** Newly formed working machines retained their active appearances, controller and binding identities, stored items, partial work, FE and Creosote over a normal shutdown and restart.
- **Logistics.** Separate T1 and T2 lines took Coal from caches, conveyed Coke and Iron to the Furnace, and delivered four Steel Ingots to output caches. Two solid-fuel generators supplied each rear LV port. The passive Brass Pipe runs delivered one liter to each Fluid Tank. Including fixture startup, T1 took 25.98 s and T2 took 25.07 s. A separate check drained 12 L of Creosote and verified the port's 2 L limit per half-second cycle. The Furnace rejected a powered MV cable on its LV face. A Coal Power Plant supplied another Steel batch through an MV–LV Transformer and the formed LV port.
- **Production suites.** The existing Furnace and Oven suites passed all 18 alloy ingredient combinations, partial FE, exact batches, both output limits, rollback, controls, maintenance, effects, and local catch-up and restart. The independent two-oven test delivered both Coke and Creosote to shared destinations. The existing Coal-to-Steel fixture delivered four Steel Ingots to its Strongbox in 25.41 s.
- **Other regressions.** The MV–LV Transformer, Coal Power Plant lifecycle and automation, MV Assembler production, T2 conveyor machine interfaces, Industrial Sieve and Industrial Sawmill suites passed. Unrelated shared runtime APIs and their generated assets were left intact.

## Luanti client evidence

Before and after captures use the Luanti 5.18.1 client. The client also exercised damage while a player occupied the restoration volume. Restoration finished when the player moved clear. Client sound was disabled during capture. Server regressions covered effect logic and cleanup. Frame rate and subjective sound quality were outside the measurements.

| Scene | Before | After |
| --- | --- | --- |
| Alloy Furnace formed and idle | [Original](../../screenshots/thermal-machines/baseline-alloy-formed.png) | [Induction furnace](../../screenshots/thermal-machines/alloy-furnace-formed-idle.png) |
| Alloy Furnace working | [Original](../../screenshots/thermal-machines/baseline-alloy-active.png) | [Window and status light](../../screenshots/thermal-machines/alloy-furnace-formed-active.png) · [Steel production](../../screenshots/thermal-machines/alloy-furnace-operating.png) |
| Coke Oven item ports | [Universal ports](../../screenshots/thermal-machines/baseline-coke-input.png) | [Refractory ports](../../screenshots/thermal-machines/coke-oven-refractory-ports.png) |
| Coke Oven rear port | [Universal port](../../screenshots/thermal-machines/baseline-coke-rear.png) | [Refractory port and Brass Pipe connection](../../screenshots/thermal-machines/coke-oven-creosote-connection.png) |

- Furnace lifecycle and connections. [Construction](../../screenshots/thermal-machines/alloy-furnace-before-formation.png) · [Both feeds](../../screenshots/thermal-machines/alloy-furnace-inputs.png) · [Casting output](../../screenshots/thermal-machines/alloy-furnace-output.png) · [Rear LV](../../screenshots/thermal-machines/alloy-furnace-rear-power.png) · [Damage](../../screenshots/thermal-machines/alloy-furnace-damaged.png) · [Released](../../screenshots/thermal-machines/alloy-furnace-unformed.png).
- Furnace rotations. [0](../../screenshots/thermal-machines/alloy-furnace-orientation-0.png) · [1](../../screenshots/thermal-machines/alloy-furnace-orientation-1.png) · [2](../../screenshots/thermal-machines/alloy-furnace-orientation-2.png) · [3](../../screenshots/thermal-machines/alloy-furnace-orientation-3.png).
- Coke Oven lifecycle. [Construction](../../screenshots/thermal-machines/coke-oven-before-formation.png) · [Working](../../screenshots/thermal-machines/coke-oven-active.png) · [Released](../../screenshots/thermal-machines/coke-oven-unformed.png).
- The Coke Oven and Alloy Furnace alongside the Industrial Sieve. [Client comparison](../../screenshots/thermal-machines/industrial-thermal-machines-comparison.png).

## Repeat the checks

Run the following from the mod root with Luanti 5.18.1, Minetest Game, Python and Pillow. Use a fresh output directory for the client capture. It also requires Xvfb and Python Xlib.

```bash
LUANTI_TEST_DEFINITION=/tmp/alloy-runtime.json bash tests/tier2p9_4/run.sh lifecycle
bash tests/tier2p9_4/run.sh logistics
bash tests/tier2p9_4/run.sh restart
python -m tools.multiblock_modeler validate alloy_furnace --runtime-definition /tmp/alloy-runtime.json
python -m tools.multiblock_modeler build alloy_furnace --check
python -m tools.multiblock_modeler all alloy_furnace --output /tmp/alloy-assets --preview-dir /tmp/alloy-previews
python -m tools.multiblock_modeler build alloy_furnace --output /tmp/alloy-assets --check
python tools/generate_coke_oven_ports.py --check
python -m unittest discover -s tests/modeler
python tests/tier2p9_4/capture.py /tmp/alloy-client-capture
```

To repeat the baseline comparison, set `LUANTI_TEST_BASELINE` to a pre-change Luantorio directory and `LUANTI_TEST_STATE` to an output file when running `run.sh baseline`. Run `run.sh lifecycle` with a different `LUANTI_TEST_STATE` file, then compare the exports. `capture.py` also accepts `LUANTI_TEST_BASELINE` to reproduce the original scenes.
