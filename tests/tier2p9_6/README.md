# Tier 2 Task 09.6 verification

This change adds three ore nodes, 26 ordinary items, one obtainable controller, 27 hidden formed mappings and an additional active controller variant. There are 23 logical processing routes and one shaped controller craft. The Crusher separately registers the ore block and lump inputs for each of its three routes.

- `advanced_metallurgy.lua` registers geology, items and production recipes. `refractory_furnace.lua` registers the structure, controller craft and operating effects.
- `api_mv_processor.lua` holds the controller behavior shared by the MV Assembler and Refractory Furnace. `api_recipes.lua`, `api_batch.lua` and `alloy_furnace_ui.lua` support an optional Input B. Existing Assembler signatures and fields remain compatible with saved controllers. `assembler.lua` uses that shared implementation.
- `api_drills.lua`, `drills.lua` and `drills_ui.lua` add the Carbide head, geological eligibility and four-choice interface. `init.lua` loads the content. Both gettext catalogs include the additional names and labels.
- `tools/machine_models/refractory_furnace` owns the model source. The build installs its inventory, Lua geometry, textures and meshes. `tools/generate_metallurgy_media.py` draws the new item sprites and stone overlays at 32×32. [Runtime contracts](../../Luantorio%20Technical%20Architecture.md#25-advanced-and-powder-metallurgy)

## Geology

IDs in this table use the `luantorio:` namespace. The ore nodes inherit installed Minetest Game Gold Ore or Diamond Ore groups and stone sound definitions. Ordinary drops are one lump each.

| Ore suffix | Lump | Crushed ore | Concentrate | Ceiling | Scarcity | Cluster target | Crusher FE |
| --- | --- | --- | --- | ---: | ---: | ---: | ---: |
| `stone_with_molybdenite` | `molybdenite_lump` | `crushed_molybdenite` | `molybdenum_concentrate` | −256 | 2744 | 6 | 360 |
| `stone_with_cobaltite` | `cobaltite_lump` | `crushed_cobaltite` | `cobalt_concentrate` | −384 | 4096 | 5 | 360 |
| `stone_with_wolframite` | `wolframite_lump` | `crushed_wolframite` | `tungsten_concentrate` | −512 | 5832 | 4 | 480 |

Scatter uses size 3 in `default:stone` down to −31000. The Industrial Sieve uses 120 FE and yields two matching concentrates and one Gravel for each crushed ore.

Luanti 5.18.1 with Minetest Game v7 generated fresh 64³ regions with x and z from 0 to 63 and y from −768 through −705. Stone counts represent remaining ordinary Stone after generation. Parentheses are the largest face-connected cluster observed in that sample. Clusters can join deposits and may be truncated at the sample boundary.

| Seed | Remaining Stone | Molybdenite | Cobaltite | Wolframite |
| ---: | ---: | ---: | ---: | ---: |
| 9056 | 211812 | 455 (13) | 275 (7) | 86 (3) |
| 9057 | 196815 | 342 (10) | 224 (12) | 111 (5) |
| 9058 | 226875 | 508 (7) | 258 (6) | 153 (7) |
| Total | 635502 | 1305 | 757 | 350 |

The sampled ratio was about 100:58:27. A repeat of seed 9056 reproduced the counts and maximum cluster sizes. Every ore node stayed at or below its specified ceiling in three additional bands spanning −544 through −481, −416 through −353, and −288 through −225. The three seeds yielded zero new ores between −160 and −97. New minerals appear in newly generated ground in existing saves. [Ore textures in the client](../../screenshots/advanced-metallurgy/advanced-metallurgy-ores.png)

## Production and material costs

| Machine | Input A or source | Input B | Output | FE |
| --- | --- | --- | --- | ---: |
| Refractory Furnace | 2 Molybdenum Concentrate | 1 Coal Coke | 2 Molybdenum Ingots | 1600 |
| Refractory Furnace | 2 Cobalt Concentrate | 1 Coal Coke | 2 Cobalt Dust | 1280 |
| Refractory Furnace | 2 Tungsten Concentrate | 1 Coal Coke | 2 Tungsten Dust | 2400 |
| Refractory Furnace | 1 Tungsten Dust | — | 1 Tungsten Ingot | 960 |
| Refractory Furnace | 2 Tungsten Dust | 1 Coal Dust | 2 Tungsten Carbide Powder | 1600 |
| Refractory Furnace | 8 Tungsten Carbide Powder | 1 Cobalt Dust | 8 Cemented Carbide | 3200 |
| Electric Smelter | 1 Cobalt Dust | — | 1 Cobalt Ingot | 320 |
| Advanced Alloy Furnace | 8 Industrial Steel Ingots | 1 Molybdenum Ingot | 9 Molybdenum Steel Ingots | 2400 |
| Electric Constructor | 2 Molybdenum Steel Ingots | — | 1 Molybdenum Steel Plate | 480 |
| Electric Constructor | 1 Molybdenum Steel Ingot | — | 2 Molybdenum Steel Shafts | 320 |
| Electric Constructor | 2 Molybdenum Steel Ingots | — | 2 Molybdenum Steel Gears | 480 |
| Electric Constructor | 1 Tungsten Ingot | — | 2 Tungsten Rods | 480 |
| Electric Constructor | 1 Tungsten Ingot | — | 4 Tungsten Wires | 640 |
| Electric Constructor | 1 Cemented Carbide | — | 2 Carbide Cutting Inserts | 480 |
| MV Assembler | 1 Molybdenum Steel Shaft | 1 Bronze Bushing | 2 Heavy-Duty Bearings | 960 |
| MV Assembler | 2 Tungsten Wires | 1 Insulating Substrate | 1 Tungsten Heating Element | 1280 |
| MV Assembler | 1 Steel Drill Head | 3 Carbide Cutting Inserts | 1 Carbide Drill Head | 960 |

From one matching ore, the two-output metal costs are 2080 FE for Molybdenum Ingots, 1760 FE for Cobalt Dust, 2400 FE for Cobalt Ingots, 3000 FE for Tungsten Dust, 4920 FE for Tungsten Ingots and 4600 FE for Tungsten Carbide Powder. One initial eight-item Cemented Carbide batch needs four Wolframite Lumps, one Cobaltite Lump, five Coal Coke and four Coal Dust. The processing cost is 23360 FE with one Cobalt Dust left for a subsequent batch. Converting the whole batch to 16 cutting inserts spends another 3840 FE. These figures count the listed material transforms and exclude producing the carbon inputs.

## Dedicated-server verification

- The reachability audit starts from vanilla supplies and mineable ores. It gates recipe production on obtainable construction members and relevant LV and MV generation. The solver reached the furnace and all nine components from registered recipes. The furnace's Basic Control Circuit comes from the Assembler, and the furnace casing and controller ingredients are obtainable before advanced metallurgy. Counts and physical power and item routing were exercised independently in the factory fixture.
- The factory used the actual Coal Power Plant and MV grid, an MV–LV Transformer, Crusher, Sieve, Refractory Furnace, Assembler, Smelter, Alloy Furnace and Constructor. The plant shared MV with the Assembler and furnace. The transformer supplied the LV machines. Both conveyor tiers carried ingredients and output between machines and Strongboxes. The fixture used its stock ledger to feed downstream batches and advanced the real timers, energy allocator and transport scheduler on a controlled clock.
- The original factory delivered all 23 routes in 420 simulated live seconds. It generated 91200 FE, spent 39640 FE on recipes and retained 51560 FE in machine and grid participants. The furnace received at most 160 FE per allocation and stayed within 8000 FE.
- Task 10 extended this same factory to make the Industrial Drill Bit from the processed inputs. The extended run generated 94080 FE, spent 42520 FE and retained 51560 FE in 452 controlled factory seconds. [Task 10 integration](../tier2p10/README.md#integrated-factory-fixtures)
- The core fixture covered all six short production runs, output blockage, all four orientations, exact port bindings, damage, repair and unforming. Local catch-up produced 10 Molybdenum Ingots from 8000 FE, 8 Tungsten Ingots with 320 FE invested in the ninth, and 16 Cemented Carbide with 1600 FE left. Restart retained 117 FE of sintering progress and the unrelated stack in Input B. Injected failures during input, output, FE and work writes restored snapshots and invalidated the structure until repair.
- Direct checks preserved the 3600-unit Carbide head through replacement and ItemStack serialization for each tier, rejected 3601, and preserved the head while charging T2 and T3. The native drill fixture covered existing heads, drill patterns, tool crafting and upgrades, empty-body charging, replacement, manual station access, and restart. Full T2 and T3 charging took 20.043 s and 40.079 s in that client run.
- Existing suites passed for Transformer, Coal Power Plant automation, Assembler lifecycle, production, automation and restart, Conveyor machine routing and tier isolation, Sieve core and live processing, Sawmill core and live processing, thermal lifecycle and Coke-to-Steel logistics, Chainsaws and the Tree API. Warfare compatibility was exercised through the existing machine and forestry fixtures. [Fixture commands](#reproduction)

### Isolated furnace timing

One Linux x86-64 run on an Intel Core i7-11700K timed synchronous calls in a disposable local world. Formation excludes construction placement. Validation includes bindings and formed visuals. Timers include the live integrity check and work investment. These are elapsed samples for the complete groups.

| Furnaces | Formation total | One validation pass | One timer pass |
| ---: | ---: | ---: | ---: |
| 1 | 2.52 ms | 0.69 ms | 5.27 ms |
| 10 | 12.35 ms | 5.88 ms | 3.93 ms |
| 100 | 236.06 ms | 33.39 ms | 61.24 ms |

Unforming 100 units took 214.57 ms. The integrated fixture checks allocation and logistics correctness. These timing measurements cover isolated controllers and exclude connected-factory throughput, client rendering performance and a separate catch-up timing series.

## Models and visual review

The Modeling Skill create workflow produced a rectangular refractory chamber with a clamped steel door, brick insulation, copper roof heating banks, two color-coded charger trays, a low solid-material discharge and a rear MV cabinet. No extra permanent entities are registered. The amber inspection slit and brighter operator panel belong to the controller cell. Static validation, comparison against the live Luanti registry, an independent staged regeneration, and all 19 Toolkit unit tests passed.

The model has 27 meshes, 27 mappings, one active controller variant, 1724 triangles total and at most 145 triangles in a cell. It uses two 64×64 atlases and a 32×32 controller front. The exports contain 213 collision boxes and 82 selection boxes. Eleven cells exceed the advisory box count, mainly around the roof assemblies and port fittings.

The exported isometric, active, top, front, rear, both side, all four rotation and overlay renders were inspected. The rectangular door and stepped foundation give the furnace a distinct silhouette (4/5). Roof heaters, loading trays and rear cabinet express the process clearly (4/5). The low foundation and taller insulated shell read as one unit (4/5 for proportions, 4/5 for unity). The steel palette and refractory brick fit the existing industrial machines (4/5). The separate left charger colors, rear contact and amber slit identify the working interfaces (4/5 for readability). Total 24/30. [Offline preview sheet](model-previews.jpg)

## Client evidence

- [Materials](../../screenshots/advanced-metallurgy/advanced-metallurgy-materials.png) · [Construction](../../screenshots/advanced-metallurgy/refractory-furnace-construction.png) · [Idle](../../screenshots/advanced-metallurgy/refractory-furnace-formed-idle.png) · [Active](../../screenshots/advanced-metallurgy/refractory-furnace-formed-active.png)
- [Inputs](../../screenshots/advanced-metallurgy/refractory-furnace-inputs.png) · [Output](../../screenshots/advanced-metallurgy/refractory-furnace-output.png) · [MV inlet](../../screenshots/advanced-metallurgy/refractory-furnace-rear-power.png)
- [Orientation 0](../../screenshots/advanced-metallurgy/refractory-furnace-orientation-0.png) · [Orientation 1](../../screenshots/advanced-metallurgy/refractory-furnace-orientation-1.png) · [Orientation 2](../../screenshots/advanced-metallurgy/refractory-furnace-orientation-2.png) · [Orientation 3](../../screenshots/advanced-metallurgy/refractory-furnace-orientation-3.png)
- [Recipe catalog](../../screenshots/advanced-metallurgy/refractory-furnace-recipe-catalog.png) · [Single input](../../screenshots/advanced-metallurgy/refractory-furnace-single-input.png) · [Cemented Carbide](../../screenshots/advanced-metallurgy/refractory-furnace-powder-metallurgy.png)
- [Molybdenum Steel](../../screenshots/advanced-metallurgy/molybdenum-steel-recipe.png) · [Constructor](../../screenshots/advanced-metallurgy/advanced-constructor-components.png) · [Assembler](../../screenshots/advanced-metallurgy/advanced-assembler-components.png)
- [Drill maintenance](../../screenshots/advanced-metallurgy/carbide-drill-head-maintenance.png) · [T1 Molybdenite](../../screenshots/advanced-metallurgy/carbide-drill-head-mining-t1.png) · [T2 Cobaltite](../../screenshots/advanced-metallurgy/carbide-drill-head-mining-t2.png) · [T3 Wolframite](../../screenshots/advanced-metallurgy/carbide-drill-head-mining-t3.png)
- Russian client views. [Sintering](../../screenshots/advanced-metallurgy/refractory-furnace-single-input-ru.png) · [Drill maintenance](../../screenshots/advanced-metallurgy/carbide-drill-head-maintenance-ru.png)
- [Powered factory fixture](../../screenshots/advanced-metallurgy/advanced-metallurgy-production-line.png)

The three mining stages performed native digs and reached zero durability after spending two units from each head. Electric stages also spent 20 FE each. The ore texture views use a staged display. The v7 sample separately verifies natural generation. The client fixture checks English and Russian visuals and interaction with audio disabled. The headless tests cover damage and restoration. For Task 10, sampling a larger underground volume would narrow the measured Wolframite abundance before balancing ore rates.

## Reproduction

```sh
bash tests/tier2p9_6/run.sh core
bash tests/tier2p9_6/run.sh geology 9056
bash tests/tier2p9_6/run.sh geology 9057
bash tests/tier2p9_6/run.sh geology 9058
bash tests/tier2p9_6/run.sh restart
bash tests/tier2p9_6/run.sh network
bash tests/tier2p9_6/run.sh scale
python -m tools.multiblock_modeler build refractory_furnace --check
MODELER_FIXTURE_STRUCTURE=refractory_furnace bash tests/modeler/run-runtime.sh export /tmp/refractory-runtime
python -m tools.multiblock_modeler validate refractory_furnace --runtime-definition /tmp/refractory-runtime/definition.json
python -m tools.multiblock_modeler all refractory_furnace --output /tmp/refractory-build --preview-dir /tmp/refractory-previews
python tests/tier2p9_6/capture.py /tmp/refractory-client
LUANTI_CAPTURE_LANG=ru python tests/tier2p9_6/capture.py /tmp/refractory-client-ru
```

The client script uses Xvfb, Python Xlib and Pillow. Set `LUANTI_TEST_XVFB` to an alternate Xvfb binary and use a fresh output directory.
