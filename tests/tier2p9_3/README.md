# Task 09.3 implementation and verification

The LV Industrial Sawmill increases the usable yield of Logs and Planks. Its three output ports route product, Sawdust and Bark separately. The Electric Crusher provides complete wood recycling and makes Mulch from Sawdust, Bark and foliage.

## Recipes and registration

Sawdust (`luantorio:sawdust`), Bark (`luantorio:bark`) and Mulch (`luantorio:mulch`) each stack to 99. The Circular Saw Blade (`luantorio:circular_saw_blade`) is made only in the Electric Constructor from two `default:steel_ingot` for 320 FE. This is 6.4 seconds of nominal work and completes on the seventh full-power one-second callback. It is installed when crafting the controller.

| Definition | Exact cost and duration | Product | Sawdust | Bark |
| --- | --- | --- | ---: | ---: |
| `log_sawing`, 1 `group:tree` | 180 FE, 3 s | 6 corresponding Planks | 1 | 1 |
| `plank_sawing`, 1 `group:wood` | 120 FE, 2 s | 6 `default:stick` | 1 | — |

The two base definitions resolve to ten standard input routes. The Log mappings are `default:tree` → `default:wood`, `default:jungletree` → `default:junglewood`, `default:pine_tree` → `default:pine_wood`, `default:acacia_tree` → `default:acacia_wood` and `default:aspen_tree` → `default:aspen_wood`. Each of these five Planks maps to the Plank recipe. The server fixture processed all ten routes and automatically resolved `saw_woods:cedar` to six `saw_woods:cedarwood`.

| Crusher input | Output | FE | Nominal time |
| --- | --- | ---: | ---: |
| 1 `group:tree` | 90 Sawdust | 720 | 12 s |
| 1 `group:wood` | 14 Sawdust | 180 | 3 s |
| 1 `group:stick` | 2 Sawdust | 60 | 1 s |
| 1 Sawdust | 1 Mulch | 60 | 1 s |
| 1 Bark | 2 Mulch | 60 | 1 s |
| 1 `group:leaves` | 1 Mulch | 60 | 1 s |

The foliage rule covered all five standard species. The installed Pine Needles are already in `leaves`. A guarded exact fallback covers Pine Needles if a compatible game leaves that group out. The Crusher continues to consume 60 FE/s, accept 120 FE/s and hold 2000 FE.

## Recycling economy

The fixture checked actual ordinary craft recipes for 45 exact item routes. It used the least wooden value among installed normal crafts, divided by the produced stack count, and checked byproducts and reversible shaping. Base values are 90 per Log, 14 per Planks and 2 per Stick. The calculations use `P` for Planks and `S` for Sticks.

| Item or installed product family | Ordinary craft | Upper bound | Actual Sawdust | FE |
| --- | --- | ---: | ---: | ---: |
| `default:pick_wood` | (3P + 2S) / 1 | 46 | 40 | 360 |
| `default:axe_wood` | (3P + 2S) / 1 | 46 | 40 | 360 |
| `default:shovel_wood` | (1P + 2S) / 1 | 18 | 16 | 180 |
| `default:sword_wood` | (2P + 1S) / 1 | 30 | 26 | 240 |
| `farming:hoe_wood` | (2P + 2S) / 1 | 32 | 28 | 240 |
| `default:ladder_wood` | 7S / 5 | 2 | 2 | 60 |
| `default:fence_<species>` | (4P + 2S) / 4 | 15 | 6 | 120 |
| `default:fence_rail_<species>` | 4P / 16 | 3 | 2 | 60 |
| `doors:gate_<species>_closed` | (2P + 4S) / 1 | 36 | 24 | 240 |
| `default:sign_wall_wood` | (6P + 1S) / 3 | 28 | 4 | 60 |
| `stairs:slab_<species>` | 3P / 6 | 7 | 6 | 120 |
| `stairs:stair_<species>` | 6P / 8 | 10 | 8 | 120 |
| `stairs:stair_inner_<species>` | 6P / 7 | 12 | 8 | 120 |
| `stairs:stair_outer_<species>` | 4P / 6 | 9 | 8 | 120 |
| `doors:door_wood` | 6P / 1 | 84 | 60 | 600 |
| `doors:trapdoor` | 6P / 2 | 42 | 24 | 240 |
| `default:chest` | 8P / 1 | 112 | 90 | 720 |

The five family suffixes are `wood`, `junglewood`, `pine_wood`, `acacia_wood` and `aspen_wood`. No approved target needed a reduction. The audited variants include obtainable inner and outer stairs. Hidden door halves, open variants, metal tools, locked and industrial chests, and customized ItemStacks are excluded. The bounded recipes apply to the installed Minetest Game crafts. Addons with different wood crafting costs need their own balance audit.

The reverse craft returns one Planks from two Slabs and three Planks from four Stairs. With their forward crafts, both restore exactly the starting amount. Ordinary crafting converts a Log to 56 Sawdust worth of Planks, or a Planks item to 8 Sawdust worth of Sticks. Industrial sawing followed by crushing produces 85 Sawdust and one Bark per Log, or 87 Mulch total, below the direct route's 90. Sawing then crushing one Planks produces 13 Sawdust, below the direct route's 14. The audit found no reverse organic-to-wood crafts.

## Recipe API and saved work

- `register_crushing(input, {output, energy, input_count, priority, allow_worn_input})` retains the exact recipe signature and defaults to one input and 180 FE. `recipes.crushing` is a selector-keyed source snapshot. `get_crushing(name)` returns a concrete recipe snapshot.
- `register_sawing({id, label, input, input_count, energy, priority, outputs})` requires `product` and accepts optional `sawdust` and `bark` roles, fixed ItemStacks, or declarative craft-result outputs. `get_sawing(id)` and the ordered `sawing` array return source snapshots. `get_sawing_by_input(name)` returns the concrete recipe snapshot.
- Register in normal mod initialization before Luantorio's `register_on_mods_loaded` callback. This is the finalization boundary. Late definitions raise an explicit error. Exact items take precedence over group candidates. A single group selector matches a positive rating. The highest priority wins, and an equal-priority tie excludes the item and logs the conflicting definitions. Source order is retained for the catalog. The two live machines use input-key lookups.
- The craft-result resolver accepts a registered tree input whose one-item ordinary craft returns exactly four plain items in the configured group, with no residual or replacement. The industrial output uses the declared count if it fits. The fixture covered a new conventional species, an exact override, higher priority, ties, zero ratings, missing crafts, nonwood output, replacements, invalid outputs, insufficient output stack limit and unusual ordinary yields.
- The Sawmill signature covers concrete input, count, role-specific complete outputs and cost. The Crusher preserves the historical plain single-input key and includes wear for approved worn tools. The restart fixture seeded a legacy Cobblestone key and a partially processed worn Wooden Pickaxe, then restarted the server. Both compatible work records survived. The worn tool then completed via catch-up. A fixture Log's changed ordinary output cleared only its incompatible Sawmill work without refund or item loss.

## Construction and operation

The `industrial_sawmill` v1 model uses 18 physical cells in `SSS/SSS/SSS` below `ICP/SSD/SEB`, front to back. It requires 12 Industrial Casings, one controller, one item input, three item outputs and one LV energy input. The controller recipe has one additional casing.

| Left | Center | Right |
| --- | --- | --- |
| Iron Plate | Circular Saw Blade | Iron Plate |
| Iron Gear | Industrial Casing | Induction Coil |
| Bronze Bushing | LV Copper Cable | Bronze Bushing |

| Port | Offset | External face | Resource |
| --- | --- | --- | --- |
| `input` | `(-1,0,0)` | Left | `src` |
| `product` | `(1,0,0)` | Right | `dst_product` |
| `sawdust` | `(1,0,1)` | Right | `dst_sawdust` |
| `bark` | `(1,0,2)` | Right | `dst_bark` |
| `power` | `(0,0,2)` | Rear | 4000 FE |

The obtainable controller is `luantorio:sawmill_controller`. Its working appearances are `luantorio:sawmill_controller_formed` and `luantorio:sawmill_controller_active`, and 17 other formed members retain their original drop identities. The fresh fixture used installed raw-metal cooking, executed Forge batches, crafted LV infrastructure and vanilla Bronze, and made Bronze Bushings, the Circular Saw Blade and the Induction Coil in the Constructor before crafting and forming the Sawmill.

The controller owns four independent one-slot inventories, FE and work. A valid formed Sawmill accepts at most 60 FE per half-second power cycle. Each nominal one-second callback spends at most 60 FE. Partial supply advances actual work. Required output blockage stops work before FE is spent. The inactive Bark role during Plank sawing stays visible and extractable. An existing Bark stack is left untouched by the production transaction. Shared batch commits roll back input, affected outputs and FE metadata after a failed write.

Catch-up uses elapsed game time up to 86400 seconds and the local input, available required output capacity, stored FE and compatible work. It excludes historical transfers and visual effects. The fixture obtained these balances.

| Catch-up case | Batches | Primary added | Sawdust added | Bark added | FE left | Work left |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Full-energy Logs | 16 | 96 Planks | 16 | 16 | 1120 | 0 |
| Full-energy Planks with full Bark | 16 | 96 Sticks | 16 | 0 | 2080 | 0 |
| Bark has room for three items | 3 | 18 Planks | 3 | 3 | 3460 | 0 |
| Primary only fits five Planks | 0 | 0 | 0 | 0 | 4000 | 60 |
| One-second interval | 0 | 0 | 0 | 0 | 3940 | 60 |
| Only 241 stored FE | 1 | 6 Planks | 1 | 1 | 0 | 61 |
| Only two Logs | 2 | 12 Planks | 2 | 2 | 3640 | 0 |
| Disabled | 0 | 0 | 0 | 0 | 4000 | 0 |

## Verification on Luanti 5.18.1

```bash
LUANTI_TEST_DEFINITION=/tmp/sawmill-definition.json LUANTI_TEST_AUDIT=/tmp/sawmill-audit.json bash tests/tier2p9_3/run.sh core
bash tests/tier2p9_3/run.sh live
bash tests/tier2p9_3/run.sh restart
python -m tools.multiblock_modeler validate industrial_sawmill --runtime-definition /tmp/sawmill-definition.json
python -m tools.multiblock_modeler build industrial_sawmill --check
python -m unittest discover -s tests/modeler -v
python tests/tier2p9_3/capture.py /tmp/new-sawmill-capture
```

The client capture requires Xvfb, Pillow and python-xlib. `LUANTI_TEST_XVFB` may point to a particular executable. All three server suites used disposable Minetest Game worlds on loopback. Lua syntax, both translated catalogs and the generated PNG dimensions were checked.

The core suite covered all four formations, binding identity and directions, protection, invalid members, six write faults, partial power, cancellation, input replacement, suspended and damaged work, independent outputs and the optional Bark list. The line fixture supplied the 4000 FE buffer in 67 separate deliveries capped at 60 FE, including the final 40 FE, and rejected a powered MV grid. Idle, disabled and output-blocked cases kept their eligible stored FE. A Coal Power Plant fed a separate Sawmill through an MV–LV Transformer and operated all three batches.

### Performance and live integration

The ordinary Minetest Game fixture reported 890 examined items, four Crusher group definitions and 91 resolved Crusher routes in 1140 μs. Its two Sawing definitions resolved ten routes in 2957 μs. A core run with the additional compatibility addon examined 905 items. It resolved 104 Crusher routes with six groups in 1398 μs and 17 Sawing routes with four group definitions in 4541 μs. The same run observed a mean 471.8 μs over 25 manually driven work callbacks including engine validation, and 1208.8 μs across eight controlled catch-up resumes. The fixture explicitly blocked ordinary craft and wood-group queries during live callbacks.

| Measured fixture | Result |
| --- | --- |
| Isolated Sawmill from stored FE | Six Log batches in 18.030 s, approximately 20 batches/minute |
| T1 Log Cache to Pine Planks | 18 Planks in 17.921 s including startup |
| T2 Log Cache to Acacia Planks | 18 Planks in 17.011 s including startup |
| T2 Planks to Sticks with a full Bark slot | 18 Sticks in 12.155 s including startup |
| T2 complete wood recycling | One Log into 90 delivered Sawdust in 31.584 s including startup and conveyor drainage |

Several Sawmills ran concurrently. Each Log line sent Sawdust and Bark to separate Strongboxes. Another line combined Sawdust and Bark through a Merger and produced nine Mulch from three Logs while separately collecting 18 Planks. An ordinary organic line turned Sawdust, Bark and Pine Needles into 11 Mulch. A concurrent ore Crusher and Sieve line produced four Iron Dust and two Gravel. The reported timings are one set of disposable-world measurements.

### Formed model and client

The repository `luantorio-multiblock-modeler` skill was applied in **Create** mode. The [manifest](../../tools/machine_models/industrial_sawmill/manifest.json) records the approved footprint and port contacts. The [model source](../../tools/machine_models/industrial_sawmill/model.py) uses shared primitives and industrial parts. The [media generator](../../tools/machine_models/industrial_sawmill/media.py) makes the original 32×32 pixel art, the particle, and the synthesized mono circular-saw loop.

```bash
python -m tools.multiblock_modeler all industrial_sawmill
python tools/machine_models/industrial_sawmill/media.py
```

The [asset inventory](../../.modeler/industrial_sawmill.json) records 18 physical mappings, one active controller variant, 18 meshes, 1690 triangles, a 93.9 average and a 471 maximum per cell, 84 collision boxes and 58 selection boxes. The two atlases are 64×64. The controller cell's blade, guard, shaft and panel exceed the advisory 300-triangle limit. Simplifying hidden upper teeth and the hub reduced that cell from 567 to 471 triangles. Staged and installed technical validation and the comparison with the actual Lua registry passed.

| Criterion | Score | Observed in the actual mesh exports |
| --- | ---: | --- |
| Silhouette | 4/5 | A broad horizontal roller bed sits below a clearly visible circular blade and guard. |
| Functional expression | 4/5 | The rollers lead through the blade, and separate ochre and rust-colored chutes identify the two scrap paths. |
| Proportions | 4/5 | The disk fits visibly above the deck, and the low foundation leaves space around the three belts. |
| Visual unity | 4/5 | Shared green rails and steel supports join the deck and drive to the base. |
| Style consistency | 4/5 | Pixel-art steel, hazard markings and the rear Copper contact match Luantorio's industrial materials. |
| Readability | 4/5 | The front console, rear plug, rollers and parallel output lips stay distinct across rotations. |

The score was **24/30**. The [isometric](../../screenshots/industrial-sawmill/offline/isometric.png), [front](../../screenshots/industrial-sawmill/offline/front.png), [rear](../../screenshots/industrial-sawmill/offline/rear.png), [right](../../screenshots/industrial-sawmill/offline/right.png), [top](../../screenshots/industrial-sawmill/offline/top.png), [collision](../../screenshots/industrial-sawmill/offline/collisions.png), [selection](../../screenshots/industrial-sawmill/offline/selection.png), [port](../../screenshots/industrial-sawmill/offline/ports.png), [active](../../screenshots/industrial-sawmill/offline/active.png) and four rotation views were inspected as offline exports.

The native client verified that the three output stacks shift-click independently, the input rejects Sand, and restoration waits until a player leaves the space that would become solid. It rendered all four rotations and a live Sawdust and Bark production line. The English and Russian interfaces showed the resolved recipe and the conditional Bark label.

| Native client view | Capture |
| --- | --- |
| Construction and formed | [Construction](../../screenshots/industrial-sawmill/industrial-sawmill-construction.png) · [Formed](../../screenshots/industrial-sawmill/industrial-sawmill-formed.png) |
| Alternate facings | [Rotation 1](../../screenshots/industrial-sawmill/industrial-sawmill-rotation-1.png) · [Rotation 2](../../screenshots/industrial-sawmill/industrial-sawmill-rotation-2.png) · [Rotation 3](../../screenshots/industrial-sawmill/industrial-sawmill-rotation-3.png) |
| Active | [Working indicator and belts](../../screenshots/industrial-sawmill/industrial-sawmill-active.png) |
| Recipe behavior | [Log processing](../../screenshots/industrial-sawmill/industrial-sawmill-log-processing.png) · [Plank processing](../../screenshots/industrial-sawmill/industrial-sawmill-plank-processing.png) · [Blocked by Bark](../../screenshots/industrial-sawmill/industrial-sawmill-bark-blocked.png) |
| Output handling | [Three outputs](../../screenshots/industrial-sawmill/industrial-sawmill-three-outputs.png) |
| Translations | [English](../../screenshots/industrial-sawmill/industrial-sawmill-ui-en.png) · [Russian](../../screenshots/industrial-sawmill/industrial-sawmill-ui-ru.png) |
| Recycling | [Worn tool in Crusher](../../screenshots/industrial-sawmill/wood-recycling-crusher.png) · [Mulch production line](../../screenshots/industrial-sawmill/mulch-production-line.png) |

### Files, regressions and limits

- Shared recipe and transaction changes are in [api_group_recipes.lua](../../api_group_recipes.lua), [api_recipes.lua](../../api_recipes.lua), [api_machines.lua](../../api_machines.lua), [api_batch.lua](../../api_batch.lua), [api_single_input_multiblock.lua](../../api_single_input_multiblock.lua) and [api_machine_ui.lua](../../api_machine_ui.lua).
- Recipes, controller and UI are in [wood_processing.lua](../../wood_processing.lua), [electric_crusher.lua](../../electric_crusher.lua), [industrial_sawmill.lua](../../industrial_sawmill.lua), [industrial_sawmill_ui.lua](../../industrial_sawmill_ui.lua), [components.lua](../../components.lua), [crafts.lua](../../crafts.lua), and [init.lua](../../init.lua). The [Sieve](../../industrial_sieve.lua) uses the same production lifecycle with its previous saved fields and recipes.
- The Toolkit generates [industrial_sawmill_geometry.lua](../../industrial_sawmill_geometry.lua), the OBJ meshes and three model textures. The four inventory icons, particle texture, work sound, translated catalogs, test fixtures and screenshots are included. Runtime and persistent rules are in the [technical architecture](../../Luantorio%20Technical%20Architecture.md#23-industrial-sawmill-and-wood-recycling) and [AGENTS.md](../../AGENTS.md).
- Existing Sieve production and restart fixtures, MV Assembler, Coal Power Plant, Transformer, T1/T2 isolation and industrial transport suites passed. Reused Coke Oven and Advanced Alloy Furnace fixtures covered fluid transfer and restart. Additional checks covered the Forge, Warfare ammo, Crusher and Smelter, Constructor, Diamond Dust, lifts, splitter, merger, wrench, and T2/T3 drill charging and restart. The 19 modeling tests passed.
- The crafting audit and compatibility assertions cover the installed Minetest Game and a controlled addon. An arbitrary third-party crafting economy and other games were outside the run. The server tested local catch-up with a controlled game clock and used actual shutdown and reload for saved state. Crash-atomic durability and long-session factory FPS were outside the run. The audio media was decoded as two seconds of mono Vorbis at 22050 Hz. The screenshot client used disabled audio, so acoustic mixing and subjective sound quality remain unmeasured.
