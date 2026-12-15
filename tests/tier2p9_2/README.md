# Task 09.2 implementation and verification

The Electric Crusher now produces crushed ore for the LV Industrial Sieve. The Sieve retains the double-metal yield and adds an independently routed Gravel byproduct. It also separates Dirt into Clay Lumps and Gravel. Cobblestone still crushes into Gravel, and Gravel into Sand.

## Material and production changes

| Metal | Ore and lump namespace | Previous Crusher output | Current Crusher output | Crusher FE |
| --- | --- | --- | --- | ---: |
| Iron | `default` | 2 Iron Dust | 1 `luantorio:crushed_iron_ore` | 180 |
| Copper | `default` | 2 Copper Dust | 1 `luantorio:crushed_copper_ore` | 180 |
| Tin | `default` | 2 Tin Dust | 1 `luantorio:crushed_tin_ore` | 180 |
| Gold | `default` | 2 Gold Dust | 1 `luantorio:crushed_gold_ore` | 240 |
| Silver | `luantorio` | 2 Silver Dust | 1 `luantorio:crushed_silver_ore` | 240 |
| Lead | `luantorio` | 2 Lead Dust | 1 `luantorio:crushed_lead_ore` | 180 |
| Zinc | `luantorio` | 2 Zinc Dust | 1 `luantorio:crushed_zinc_ore` | 180 |

The existing metallic input IDs are `<namespace>:stone_with_<metal>` and `<namespace>:<metal>_lump`. All 14 routes take one item. The audit found no additional metallic input route in Luantorio. Coal, Sulfur and Saltpeter retain their original routes and costs. The Crusher still works at 60 FE/s, accepts 120 FE/s and holds 2000 FE.

| Existing Crusher input | Output | FE | Nominal time |
| --- | --- | ---: | ---: |
| 1 `default:stone` | 1 `default:cobble` | 120 | 2 s |
| 1 `default:cobble` | 1 `default:gravel` | 120 | 2 s |
| 1 `default:gravel` | 1 `default:sand` | 120 | 2 s |

| Sieving recipe ID | Input | Primary output | Secondary output | FE |
| --- | --- | --- | --- | ---: |
| `iron_ore_sieving` | 1 Crushed Iron Ore | 2 `luantorio:iron_dust` | 1 Gravel | 120 |
| `copper_ore_sieving` | 1 Crushed Copper Ore | 2 `luantorio:copper_dust` | 1 Gravel | 120 |
| `tin_ore_sieving` | 1 Crushed Tin Ore | 2 `luantorio:tin_dust` | 1 Gravel | 120 |
| `gold_ore_sieving` | 1 Crushed Gold Ore | 2 `luantorio:gold_dust` | 1 Gravel | 120 |
| `silver_ore_sieving` | 1 Crushed Silver Ore | 2 `luantorio:silver_dust` | 1 Gravel | 120 |
| `lead_ore_sieving` | 1 Crushed Lead Ore | 2 `luantorio:lead_dust` | 1 Gravel | 120 |
| `zinc_ore_sieving` | 1 Crushed Zinc Ore | 2 `luantorio:zinc_dust` | 1 Gravel | 120 |
| `dirt_sieving` | 1 `default:dirt` | 1 `default:clay_lump` | 1 Gravel | 120 |

Gravel is `default:gravel`. Each base recipe takes three full-power work callbacks. Existing ore and dust smelting, alloys, Bronze crafting and Brass Blend recipes retain their old item identities and costs. Crushed ore has its own identity and neither smelts nor substitutes for dust or ingots in the default recipes.

## Construction and progression

| Constructor recipe ID | Input | Output | FE | Nominal time at 50 FE/s |
| --- | --- | --- | ---: | ---: |
| `iron_mesh` | 2 vanilla Iron Ingots (`default:steel_ingot`) | 1 `luantorio:iron_mesh` | 200 | 4 s |
| `bronze_bushing` | 1 vanilla Bronze Ingot (`default:bronze_ingot`) | 2 `luantorio:bronze_bushing` | 160 | 3.2 s |

The two components are Constructor-exclusive. The 160 FE Bronze Bushing job can finish in four one-second callbacks. The controller recipe follows the Bronze amendment.

| Left | Center | Right |
| --- | --- | --- |
| Iron Plate | Iron Mesh | Iron Plate |
| Induction Coil | Industrial Casing | Iron Gear |
| Bronze Bushing | LV Copper Cable | Bronze Bushing |

The 3×2×2 pattern reads `SSS/SSS` from front to back on the lower layer and `ICD/SEW` on the upper layer. It uses seven Industrial Casings in addition to the casing in the controller recipe. The obtainable node is `luantorio:sieve_controller`. The formed and working controllers are `luantorio:sieve_controller_formed` and `luantorio:sieve_controller_active`. The other 11 hidden visual registrations keep their original casing and port drops.

| Logical port | Coordinate from controller | External face | Resource |
| --- | --- | --- | --- |
| `input` | `(-1,0,0)` | Left | `src` |
| `product` | `(1,0,0)` | Right | `dst_product` |
| `gravel` | `(1,0,1)` | Right | `dst_gravel` |
| `power` | `(0,0,1)` | Back | LV FE |

The fresh-world fixture began with the actual ore drops and cooking recipes, executed Forge batches, resolved the Generator, Constructor, casing, port and LV cable crafts, crafted 9 Bronze from 8 Copper and 1 Tin, executed the two new Constructor recipes, and validated the controller craft and formation. It then used Copper and Zinc dust from the Sieve in the unchanged Brass Blend craft and cooking recipe. This exercises the progression without hand-mining resource deposits in a survival playthrough.

## Registry, FE and migration

`luantorio.recipes.register_sieving({id, label, input, input_count, output, byproduct, energy})` validates exact registered identities, unique ID and input, slot-sized integral quantities, two valid ItemStacks and positive integer FE. Item string, table and ItemStack representations are accepted for both outputs. `get_sieving(id)`, `get_sieving_by_input(name)` and the ordered `sieving` catalog return independent snapshots. Each matching plain input selects its own recipe. Output stacks retain their metadata when a recipe assigns it. Custom output stacks remain manually recoverable under existing storage rules.

Only the controller holds resources. A valid formed Sieve accepts up to 40 FE per 0.5-second grid cycle and holds 2000 FE. A one-second work callback spends at most 40 FE, including any remainder carried into an immediately eligible next batch. It can charge while idle, disabled or blocked. Both outputs must have room before any work is purchased. The shared batch commit verifies writes and rolls back input, both output stacks and affected metadata on failure. Work compatibility includes the ID, exact input, count, both complete outputs and cost. Cancellation and incompatible input or recipe changes discard spent work.

Catch-up uses elapsed game time with a one-day ceiling. It uses its own stored inventory and energy snapshots, without replaying transfers or effects. For each recipe, the available batch count is the minimum of complete input batches and complete batches that fit in each of the two output slots. Energy spend is limited to stored FE, elapsed seconds × 40 and that batch count × cost less compatible saved work.

The Crusher validates its saved input, cost and output key before live or catch-up work. Old direct-dust work is incompatible and is cleared. Existing finished dust, ore, unspent FE, node variants, orientation and transport data remain available. Once the output slot accepts crushed ore, processing starts using the new signature. The restart fixture wrote the prior save fields and dust output directly, shut down the Luanti server and reopened the same fixture world with the new recipes.

## Verification on Luanti 5.18.1

```bash
LUANTI_TEST_DEFINITION=/tmp/sieve-definition.json bash tests/tier2p9_2/run.sh core
bash tests/tier2p9_2/run.sh live
bash tests/tier2p9_2/run.sh restart
python -m tools.multiblock_modeler validate industrial_sieve --runtime-definition /tmp/sieve-definition.json
python -m tools.multiblock_modeler build industrial_sieve --check
python -m unittest discover -s tests/modeler -v
python tests/tier2p9_2/capture.py /tmp/new-sieve-capture
```

The client capture requires Xvfb, Pillow and python-xlib. `LUANTI_TEST_XVFB` may point to a specific Xvfb executable, and `LUANTI_TEST_PORT` selects the local test port. Server fixtures use independent disposable singlenode worlds. Lua syntax and both PO catalogs were checked.

### Server checks

- The core suite passed all 14 metallic routes, single-yield cooking, all eight initial Sieve recipes, invalid or ambiguous recipes, read-only snapshots and a 13 FE extension using a customized secondary output. It checked the configured budget even when a timer callback reported a longer interval.
- All four orientations formed. The fixture checked physical count, hidden mesh drops, selection boxes, wrong orientation and protection, input face filtering, damage, repair and resource retention through manual unforming.
- Primary capacity for only one dust and a full Gravel slot each blocked production. Different products remained separate, removing Gravel woke the timer and removing input cleared incompatible work. Five injected write failures, including a partial-product write and a late progress write, stopped the machine and restored both outputs, input, FE and progress.
- The five specified catch-up cases produced the balances below. Time-limited, disabled, unformed, damaged and repeated reconciliation cases also passed. A normal restart preserved compatible Sieve FE and work. The Crusher restart cases cleared old metal work before catch-up, kept a completed five-dust stack, preserved nonmetallic progress, retained the attached belt and accepted new crushed-ore work after migration.

| Catch-up case | Batches | Primary added | Gravel added | FE left | Work left |
| --- | ---: | ---: | ---: | ---: | ---: |
| Energy-limited Iron | 16 | 32 Iron Dust | 16 | 0 | 80 |
| Secondary limited to three Gravel | 3 | 6 Iron Dust | 3 | 1640 | 0 |
| Primary limited to three dust capacity | 1 | 2 Iron Dust | 1 | 1880 | 0 |
| 80 FE invested with a full Gravel slot | 0 | 0 | 0 | 2000 | 80 |
| Ten Dirt | 10 | 10 Clay Lumps | 10 | 800 | 0 |
| Two-second interval with ten Dirt | 0 | 0 | 0 | 1920 | 80 |

### Formed model

The repository-local `luantorio-multiblock-modeler` skill was applied in **Create** mode. The [manifest](../../tools/machine_models/industrial_sieve/manifest.json) records the approved pattern and connector faces. The [model](../../tools/machine_models/industrial_sieve/model.py) uses the Toolkit's shared geometry and industrial parts. The [media script](../../tools/machine_models/industrial_sieve/media.py) generates the original pixel assets and synthesized mechanical loop.

```bash
python -m tools.multiblock_modeler all industrial_sieve
python tools/machine_models/industrial_sieve/media.py
```

Staged export, installed validation, deterministic build check and a comparison with the actual Lua registry all passed. The [asset inventory](../../.modeler/industrial_sieve.json) records 12 physical mappings, one active controller variant, 12 meshes, 1676 triangles, a 139.7 average and a 295 maximum per cell, 77 collision boxes and 23 selection boxes. The two 64×64 atlases share the same UV layout. All cells and outward connector anchors passed static checks without budget warnings.

| Criterion | Score | Observed in the exported previews |
| --- | ---: | --- |
| Silhouette | 4/5 | Low case, raised hopper and inclined deck read separately in isometric and side views. |
| Functional expression | 4/5 | The hopper leads to the woven deck with a fine-material pan below and a distinct coarse chute at the end. |
| Proportions | 4/5 | The broad screen rests above the low base on smaller supports and leaves the side outlets open. |
| Visual unity | 4/5 | The chassis, supports, drive and outlets share continuous mounts and paired steel trim. |
| Style consistency | 4/5 | Pixel-art steel and the copper LV contact match the existing casing and port language. |
| Readability | 4/5 | Teal and ochre outputs, side intake, rear plug and front active light remain distinct under rotation. |

The score was **24/30**. The first export review led to a woven atlas material and simpler spring geometry. The [isometric](../../screenshots/industrial-sieve/offline/isometric.png), [front](../../screenshots/industrial-sieve/offline/front.png), [rear](../../screenshots/industrial-sieve/offline/rear.png), [left](../../screenshots/industrial-sieve/offline/left.png), [top](../../screenshots/industrial-sieve/offline/top.png), [collision](../../screenshots/industrial-sieve/offline/collisions.png), [selection](../../screenshots/industrial-sieve/offline/selection.png), [ports](../../screenshots/industrial-sieve/offline/ports.png), [active](../../screenshots/industrial-sieve/offline/active.png) and all four rotation previews were reviewed.

### Changed files

- Recipe and progression code lives in [api_recipes.lua](../../api_recipes.lua), [ores.lua](../../ores.lua), [components.lua](../../components.lua), [crafts.lua](../../crafts.lua) and [init.lua](../../init.lua).
- Existing work-key validation and shared batch commit are in [api_machines.lua](../../api_machines.lua) and [api_batch.lua](../../api_batch.lua).
- Machine logic, UI and generated presentation are in [industrial_sieve.lua](../../industrial_sieve.lua), [industrial_sieve_ui.lua](../../industrial_sieve_ui.lua) and [industrial_sieve_geometry.lua](../../industrial_sieve_geometry.lua).
- The model sources, shared woven material, generated meshes, atlases, original item sprites, particle sprite and work audio are under `tools/`, `models/`, `textures/` and `sounds/`. The two English and Russian catalogs were extended in [locale](../../locale/).
- The [architecture](../../Luantorio%20Technical%20Architecture.md#22-industrial-sieve-and-ore-processing), [workspace notes](../../AGENTS.md), server and client fixtures and preview files document the new progression and its verification.

### Live integration and throughput

- The isolated Sieve completed eight Iron batches from 960 stored FE in **23.996 s**, or **20.00 batches/minute**. It produced 16 Iron Dust and 8 Gravel and emptied the buffer.
- The complete Ore Cache → Crusher → Sieve → Smelter → Ingot Cache fixtures each turned three Iron Ore blocks into six Iron Ingots and three Gravel. The T1 line took **30.314 s** and the T2 line **29.805 s**, including startup from Solid-Fuel Generators. The Gravel reached a separate Strongbox.
- The T2 Copper line fed its dust to the Advanced Alloy Furnace and produced eight Brass Ingots from two Copper Lumps and four Zinc Ingots. The two-stage Crusher line produced six Sand from six Cobblestone. The Dirt line resumed when Gravel extraction became available and delivered six Clay Lumps. The Clay Lumps and Sand crafted Refractory Mix.
- Charged LV idle and disabled probes reached 2000 FE in 50 half-second deliveries of at most 40 FE. A powered MV grid charged the LV Sieve by 0 FE. A Coal Power Plant and MV–LV Transformer supplied a separate Sieve that completed all three Dirt batches. Damaged structure endpoints stopped accepting transfer.
- Existing Transformer, Coal Power Plant, MV Assembler, T1/T2 isolation and machine transport fixtures passed. Reused Coke Oven and Advanced Alloy Furnace suites passed their production and recovery checks. Item regressions passed for the Constructor catalog, Warfare ammo, Crusher and Smelter, Forge, lifts, splitter, merger, and Factory Wrench. The targeted drill regression checked charging empty T2 and T3 bodies and subsequent restart recovery. All 19 Toolkit unit tests passed.

### Native client captures

The English session rendered construction and all four formed orientations, active work, ore and Dirt recipes, a full Gravel output, and independent finished stacks. The client shift-click tests loaded crushed ore, rejected Sand, and returned each product to the player independently. After a Gravel port was removed, the game deferred restoration of an occupied cell until the player moved. The Russian session rendered its localized machine title, processing, Dirt recipe, inventories, FE fields and controls.

| View | Screenshot |
| --- | --- |
| Construction and formed | [Construction](../../screenshots/industrial-sieve/industrial-sieve-construction.png) · [Formed](../../screenshots/industrial-sieve/industrial-sieve-formed.png) |
| Alternate facings | [Rotation 1](../../screenshots/industrial-sieve/industrial-sieve-rotation-1.png) · [Rotation 2](../../screenshots/industrial-sieve/industrial-sieve-rotation-2.png) · [Rotation 3](../../screenshots/industrial-sieve/industrial-sieve-rotation-3.png) |
| Active model | [Working indicator and belts](../../screenshots/industrial-sieve/industrial-sieve-active.png) |
| English UI | [Ore processing](../../screenshots/industrial-sieve/industrial-sieve-ore-processing.png) · [Dirt processing](../../screenshots/industrial-sieve/industrial-sieve-dirt-processing.png) |
| Output handling | [Dual outputs](../../screenshots/industrial-sieve/industrial-sieve-dual-output.png) · [Blocked Gravel](../../screenshots/industrial-sieve/industrial-sieve-output-blocked.png) |
| Russian UI | [Dirt processing](../../screenshots/industrial-sieve/industrial-sieve-ui-ru.png) |

### Limits and Task 10 follow-up

The pre-change Crusher fixture uses the previous serialized fields in a freshly saved disposable world. No player world was loaded or edited. Fresh progression used the real recipes and machine callbacks with fixture-provided raw ingredients. Catch-up tests controlled the elapsed game clock, and restart tests used an actual server shutdown and reload. The inventory commit protects against failed live writes with rollback. Crash-atomic durability across independent engine persistence stores has not been measured. Audio calls and the Vorbis media were checked, with sound output disabled in the screenshot client. Large-factory FPS, acoustic mixing with other machines and a long-form survival playthrough remain unmeasured.

During Task 10, measure the balance of Gravel byproduct demand and LV allocation in large mixed fleets. The isolated 20-batch/minute limit and the end-to-end startup measurements provide baselines for that work.
