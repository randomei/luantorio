# Tier 2 production balance

Signed rates refer to the current registered Luanti 5.18.1 configuration. Processing occupancy is FE divided by the nominal rate before discrete timer boundaries and possible shortages. The recursive examples count all complete batches from the stated starting inputs, including leftover products. Mining, ordinary furnace fuel, item transport and construction of machine casings and ports are outside those recipe-cost figures.

| Machine | Working FE/s | Maximum intake FE/s | Buffer FE |
| --- | ---: | ---: | ---: |
| Solid-Fuel Generator | 40 generated, up to 80 exported | — | 5000 |
| Electric Smelter and Constructor | 50 each | 100 each | 2000 each |
| Electric Crusher | 60 | 120 | 2000 |
| Industrial Sieve | 40 | 80 | 2000 |
| Industrial Sawmill | 60 | 120 | 4000 |
| Advanced Alloy Furnace | 80 | 160 | 4000 |
| MV Assembler and Refractory Furnace | 160 each | 320 each | 8000 each |
| MV Gantry Quarry | up to 160 | 320 | 16000 |
| Coal Power Plant | 320 generated and up to 320 exported | — | 16000 |
| MV–LV Transformer | 320 in and 320 out, zero idle | 320 MV | 8000 |
| LV Charging Station | up to 400 into its inserted tool | 400 | 2000 |

One Coal Lump and 10 L Water supply 3200 FE during ten successful Coal Power Plant seconds. The Water Pump produces up to 2 L/s for 10 FE/L. At plant steady state one pump can supply the 1 L/s requirement, leaving 310 FE/s or 3100 FE per coal after water production. If a separate powered relay is needed it can transfer up to 4 L/s at 5 FE/L. That additional 5 FE/s at plant steady state leaves 305 FE/s. Unpowered Brass Pipe provides 4 L/s per segment, and shared network and endpoint budgets can restrict individual deliveries. A gravity-independent standalone tank's normal transfer is 2 L/s. The existing automation fixture measured 320 FE/s at the plant and 4 L/s from a stocked pipe. A 40 FE/s Solid-Fuel Generator consumes a coal lump over 40 successful burn seconds, yielding up to 1600 FE before availability and buffer limits. The generator's burn path can discard production while idle and full.

Quarry, Crusher, Sieve and Constructor demand 310 FE/s at their respective maxima. A single plant with a direct Water Pump is fully allocated at that point. A Refractory Furnace and Assembler together demand 320 FE/s before auxiliaries. Buffers cover transient peaks. Staggered batches or additional generation support sustained production. The LV Charging Station can exceed one Coal Power Plant's entire output during sustained 400 FE/s charging.

| Product | Direct route | Whole-batch cost and useful remainder |
| --- | --- | --- |
| Iron, Copper and Tin | Lump → one crushed ore at 180 FE → two dust and one Gravel at 120 FE → two ingots at 120 FE each | 540 FE per lump, plus one Gravel. Gold uses 240 + 120 + 2×160 = 680 FE. Vanilla ore cooking remains available. |
| Steel | 4 Iron + 1 Coal Coke → 4 Steel at 960 FE | 12 s Alloy Furnace, 12 s Coke Oven for the coke, and 1 L Creosote per batch. |
| Brass | 1 Copper + 1 Zinc → 2 Brass at 320 FE | 4 s Alloy Furnace. The existing Brass Blend remains available. |
| Electrum | 1 Gold + 1 Silver → 2 Electrum at 480 FE | 6 s Alloy Furnace. |
| Solder | 1 Tin + 1 Lead → 2 Solder at 320 FE | 4 s Alloy Furnace. |
| Bronze | 8 Copper + 1 Tin → 9 Bronze at 1440 FE | 18 s Alloy Furnace. The ordinary Bronze recipe remains available. |
| Basic Control Circuit | 1 Printed Circuit Board + 2 Contact Modules at 960 FE | 3840 FE including precursor recipes from ordinary metal ingots and one Refractory Brick. Leaves one Electrum, one Solder, two Solder Wire and one Insulating Substrate. |
| Electric Motor | 1 Rotor + 1 Stator at 1200 FE | 5560 FE from 8 Iron, 2 Coal Coke and 4 Copper. Leaves 3 Steel and one Steel Shaft. |
| Servo Motor | 1 Electric Motor + 1 Basic Control Circuit at 1600 FE | 11000 FE from fresh full batches on the same boundaries as above. |
| Molybdenum Steel | 8 Steel + 1 Molybdenum Ingot → 9 at 2400 FE | 6400 FE from 8 Iron, 1 Molybdenite and 3 Coal Coke. Leaves one Molybdenum Ingot, one Gravel and 2 L Creosote. |
| Tungsten Heating Element | 2 Tungsten Wire + 1 Insulating Substrate at 1280 FE | 6040 FE from one Wolframite, one Coal Coke and one Refractory Brick. Leaves one Tungsten Dust, two Tungsten Wire and one Insulating Substrate. |
| Cemented Carbide | 8 Tungsten Carbide Powder + 1 Cobalt Dust → 8 at 3200 FE | 23840 FE from four Wolframite, one Cobaltite, five Coal Coke and four raw Coal Lumps for Dust. Leaves one Cobalt Dust and five Gravel. |
| Industrial Drill Bit | 1 Molybdenum Steel Shaft + 4 Carbide Cutting Inserts at 1920 FE | 33440 FE from fresh lower-level batches above. Leaves one usable shaft, six Carbide blanks and the remaining Molybdenum Steel and ore coproducts. |
| Quarry Controller | Two Molybdenum Steel Plates, Industrial Drill Bit, Heavy-Duty Bearing, Reinforced Casing, Gearbox, two Servo Motors and one Basic Control Circuit in the ordinary grid | 68720 FE on the whole-batch route using industrial Bronze, 21600 Assembler, 8400 Constructor, 12800 Alloy Furnace and 25920 for ore and powder processing. This includes three motors and three circuits, 32 Steel with two leftover, one extra Heavy-Duty Bearing and six unused Carbide blanks. |
| Organic Fertilizer | 4 Mulch → 1 at 120 FE | 2.4 s Constructor and 240 FE to make its Mulch from four already available Sawdust. |
| Enriched Fertilizer | 2 Organic Fertilizer + 1 Saltpeter Dust → 2 by hand | 240 FE Constructor work per pair, plus the chosen Mulch and Saltpeter preparation routes. |

From one already acquired Log, direct crushing yields 90 Sawdust at 720 FE. Converting all 90 to Mulch uses 5400 FE for 6120 FE total, or 102 nominal Crusher seconds. The Sawmill alternative yields six matching planks, one Sawdust and one Bark at 180 FE. The byproducts make three Mulch while preserving the six planks. The live organic fixture used both byproducts and foliage. Planks make six sticks and one Sawdust at 120 FE in the Sawmill. Direct Crusher comparisons and ordinary craft-group bounds remain covered by the [Sawmill audit](../tier2p9_3/README.md).

| Soil | From 90 Mulch | Additional material and processing | Complete accelerated cycles, then remainder |
| --- | --- | --- | --- |
| Mulched | 22 blocks, 352 nutrients | 22 Dirt, 2 Mulch left | 2 cycles, 2 nutrients |
| Fertilized | 11 blocks, 352 nutrients | 11 Dirt, 2640 Constructor FE, 2 Mulch left | 4 cycles, 4 nutrients |
| Enriched | 5 blocks, 320 nutrients | 5 Dirt, 10 Saltpeter Dust, 2400 Constructor FE, 10 Mulch left | 9 cycles, 1 nutrient |

One fully accelerated cycle is seven stage transitions after germination. The more expensive soils buy growth speed and longer intervals between refills. Digging always yields ordinary Dirt and closes the nutrient recovery path. No approved machine rates, recipes, capacities, map generation, fuel yields or tool values changed for balance. The measured contention matches the existing resource budgets. No numerical balance adjustment is proposed from these fixtures.
