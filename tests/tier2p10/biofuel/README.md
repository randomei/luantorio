# Tier 2 Task 10.1 verification

Luanti 5.18.1 ran the biofuel tests in disposable Minetest Game worlds. The live world and its inventory were left untouched. The original task specification was `Tier2p10.1.md`, absent from this checkout. [Technical architecture](../../../docs/architecture/fluids.md#28-ethanol-production-and-portable-fuel) · [Luanti Lua API at 5.18.1](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md)

## Production and compatibility

| Feedstock per batch | Amount | Work | Outputs |
| --- | ---: | ---: | --- |
| Wheat / Apple | 4 / 6 | 400 FE | 2 L Ethanol and 1 Mulch |
| Corn / Potato / Beetroot / Grapes | 3 / 5 / 4 / 5 | 400 FE | 2 L Ethanol and 1 Mulch |
| Barley / Oat / Rye / Rice | 4 each | 400 FE | 2 L Ethanol and 1 Mulch |
| Sugar | 3 | 320 FE | 2 L Ethanol |

Each batch also consumes 4 L Water. The first two feedstocks are available with standard Minetest Game. The other recipes are registered when their exact items exist. Farming Redo release 2026-11-25 at commit `4838bb6eb7c480215b1694661a8295d2ca7c8084` registered all eleven rows. Settings disabling grain, rice and part of the corn content left seven rows in the test. [Farming Redo release](https://content.luanti.org/packages/TenPlus1/farming/releases/39959/)

The Fermenter uses separate 50 L Water and Ethanol tanks, one ingredient and one residue slot, a 4000 FE buffer, 80 FE/s LV intake, 40 FE/s processing and independent 4 L/s fluid ports. The Filler uses 50 L, 2000 FE, 80 FE/s top LV input and 40 FE/s processing at 10 FE per liter. It fills at the rear or drains at the front according to its mode. Left and right remain item input and output in either mode.

The new item IDs are `luantorio:empty_fuel_canister`, `luantorio:ethanol_canister` and `luantorio:bucket_ethanol`. The latter two carry 5 L and 10 L. The empty canister costs two Iron Plates and 160 FE in the Constructor. Water and River Water buckets convert to the existing Water fluid at 10 L. The optional Redo conversion uses its actual `farming:bottle_ethanol` and `vessels:glass_bottle` at 1 L per bottle.

Verified fertile Redo crops use the native check for water, soil and light. The hoe and Hoe Bomb preserved partially fertile soil in the server fixture. The adapter accelerates audited single-cell Wheat, Cotton, Corn, Potato, Beetroot, Barley, Oat, Rye and Rice when registered. Wheat and Cotton were tested via seeds and Potato and Beetroot via direct planting. Trellis, stake and third-party growth paths retain ordinary growth. Bonemeal release 2026-12-12 at commit `bb9e1033721bff4cc9ce8255ab39a9fabd19c35b` advanced Wheat four stages without debiting fertility or leaving the shortened timer pending. [Bonemeal release](https://content.luanti.org/packages/TenPlus1/bonemeal/releases/40152/)

## Tool migration

Schema 2 T2 tools store `drill_ethanol` or `chainsaw_ethanol` and the corresponding `*_auto_refuel` flag. The tank holds 4000 integer units. Each ordinary canister contributes 2000 units and comes back empty. The drill and chainsaw cost 10 units per successful wood or drill cut and 1 unit per Whole Tree foliage block. The held-stack checks keep refueling tied to the exact player slot. Existing version 1 T2 stacks retain their ID and selected mode, plus the drill's head type and exact remaining durability. The saved FE retires and their first Ethanol balance is zero. T1 still uses coal. Existing T3 electric tools and LV Charging Stations retain their registrations and charge. Their survival recipes are deferred.

## Factory and balance

The recorded factory fixture harvested eight Logs and 24 Leaves using a T2 Whole Tree saw. Its externally supplied 5 L canister contained 2000 units and the cut spent 104. Eight Logs and eight Leaves fed the existing organic line. It made 48 Planks, 32 Mulch and six Organic Fertilizers, formed all three soil types, and harvested 75 Wheat in the recorded run through the standard crop callbacks. The mulched plot depleted and was replenished.

The biofuel section took 114 controlled grid seconds. A real LV Water Pump and Brass Pipes supplied 40 L Water. The Fermenter consumed 40 Wheat and produced 20 L Ethanol and 10 Mulch. An intermediate tank and pipes fed the Filler. A Cache fed empty containers over T2 conveyor and a T1 conveyor carried the full containers to a Strongbox. Two canisters were filled, used, returned and filled again. Net electricity was 400 FE pumping, 4000 FE fermentation and 200 FE filling. The 8000 produced fuel units reached two drills. Each successful stone cut spent 10, leaving 7980 units combined. The saw's remaining 1896 units were accounted for separately. The test exercised real machine, inventory, grid and mining callbacks on a controlled clock. The actor in this fixture used a detached inventory.

The 10 L Wheat route needs 20 Wheat, 20 L Water and 2300 FE with the LV pump, and produces five Mulch. A full tool supports 400 drill or wood cuts, or 26 trees of ten Logs and 50 Leaves each with 100 units left. Mining durability and demand for fuel remain separate.

Farming Redo's native craft uses eight Corn and one glass bottle for 1 L. Its stock furnace fuel lasts 80 seconds and returns the glass bottle. The existing Solid-Fuel Generator delivered 3200 FE from one bottle at 40 FE/s in the fixture, and returned the glass. The industrial Corn route needs three Corn, four Water and 400 FE per 2 L. Pumping and filling both one-liter bottles bring this to 460 FE per 2 L. This offers substantial renewable LV generation when Redo is installed. A closed fill/drain cycle conserves both liquid and containers, consumes 20 FE per liter, and produces no energy. Any adjustment to the existing Redo fuel economy needs a separate balance decision. [Tested Farming Redo release containing item_recipes.lua](https://content.luanti.org/packages/TenPlus1/farming/releases/39959/)

## Verification and captures

- Server fixtures exercise all Fermenter and Fluid Filler orientations, blocked outputs, partial work, exact batch and canister outputs, Water and River Water, invalid or ambiguous container registrations, injected Fermenter and Filler tank-write rollback, bounded Fermenter catch-up, tank balances, documented legacy registration, stale refueling and full inventory behavior. Restart fixtures preserve invested work and complete using saved inputs, liquids and FE.
- The Standard Farming progression graph has 758 edges and 762 when Warfare is loaded. All 20 original milestones are reachable. The graph also checks production of the Fermenter, Filler and full canister, T2 refueling, T3 deferral and first Assembler construction without Assembler-exclusive output.
- Existing dedicated-server fixtures checked the Transformer, Coal Power Plant, Assembler, conveyors, Sieve, Sawmill, thermal factory, forestry, powder metallurgy, the Quarry factory and Standard Farming. The native drill fixture passed T1 and T2 crafting, area patterns, direct fault and protection cases, head replacement, legacy station use and restart. English and Russian biofuel client fixtures clicked Refuel and Auto-refuel, confirmed the exact gain and canister return, and verified the saved toggle.
- The model toolkit validated the installed files against the actual Luanti registration across all four orientations. The 12 formed cells have 12 unique meshes and 1176 triangles. Offline views included front, rear, top, port, selection and collision previews. The client also displayed the installed formed model without requiring the toolkit.
- Ten controlled samples per group measured paired Fermenter and Filler tick batches. Medians were 0.426 ms for one pair, 3.458 ms for ten and 7.792 ms for twenty. The 20-pair worst sample was 13.859 ms and peak sampled Lua heap was 11,419 KiB. The eight-Log tree detection measured a 0.207 ms median and 0.654 ms maximum over twenty samples. Actual manual refueling measured 0.063 ms median and 0.080 ms maximum across four transactions. These numbers measure callbacks in a local fixture.
- Third-party protection providers, arbitrary Farming Redo extensions and crash recovery between independently saved mapblocks and player inventories were outside the tested environments. The T2 combustion media were generated locally. Gameplay audio duration and mix were not verified in the client.

Native Luanti screenshots from the test worlds show the [factory and formed meshes](../../../screenshots/biofuel/factory.png), [Fermenter in English](../../../screenshots/biofuel/fermenter.png), [Fluid Filler in Russian](../../../screenshots/biofuel/filler-ru.png), [healthy Farming Redo crop on fertile soil](../../../screenshots/biofuel/farming-redo-ru.png), [first-person T2 drill and fuel HUD](../../../screenshots/biofuel/tool.png) and maintenance after refueling in [English](../../../screenshots/biofuel/refuel.png) and [Russian](../../../screenshots/biofuel/refuel-ru.png).

```bash
bash tests/tier2p10/biofuel/run.sh core
bash tests/tier2p10/biofuel/run.sh restart
bash tests/tier2p10/biofuel/run.sh factory
bash tests/tier2p10/biofuel/run.sh scale
LUANTI_TEST_REDO=/path/to/farming bash tests/tier2p10/biofuel/run.sh redo-disabled
LUANTI_TEST_REDO=/path/to/farming LUANTI_TEST_BONEMEAL=/path/to/bonemeal bash tests/tier2p10/biofuel/run.sh redo
```
