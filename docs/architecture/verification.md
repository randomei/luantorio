# Historical integration verification

[Architecture index](README.md)

See [unified station service and queue verification](../../tests/tier2p10/railway_integration/README.md) for current railway results and [Station T1](../../tests/tier2p10/railway_station_t1/README.md) for the original station fixture.

## 16. Verification

The original cache and conveyor checks used Luanti 5.17.0. They covered stack preservation, the 100-cache boundary, automated transfer and rebuilding across an initially unloaded mapblock after restart.

Disposable Minetest Game worlds on Luanti 5.18.1 verified the generator-to-smelter power path, corner conveyor transfers into connected caches, preservation of customized stacks in Strongboxes, Brass and Warfare recipes, turret shot events, and Mobs Redo health bar heights. A separate 5.18.1 test verified manual and powered Iron Gear production, the Russian item name, and all nine equipment recipes that use Iron Gears.

Forge tests on Luanti 5.18.1 verified the vanilla crafting recipe, all nine migrated components, a powered Constructor, conveyor exclusion, fuel replacement and resumption, output backpressure, protection, wrench rotation, and catch-up after reactivation and restart. Server tests used two viewer sessions to verify independent scrolling. Client tests verified selection, shift-clicking, and scrolling during production. [Forge model](../../screenshots/forge-model.jpg), [English interface](../../screenshots/forge-interface-en.jpg), [Russian interface](../../screenshots/forge-interface-ru.jpg).

Constructor UI tests on Luanti 5.18.1 upgraded a saved node with 65 FE of unfinished work. Server tests verified independent viewer scroll positions, safe switching, partial power, output blockage, conveyor transfers, Warfare production, and mapblock catch-up. Client tests verified selection, scrolling, shift-clicking, and moving an item held across progress updates. [English Constructor interface](../../screenshots/constructor-interface-en.jpg), [Russian Constructor interface](../../screenshots/constructor-interface-ru.jpg).

Tier 2 tests on Luanti 5.18.1 compared the 31 renamed vanilla registrations with their original properties and crafting recipes and checked existing world inventory and tool wear. Tests verified every new Constructor batch and FE cost, refractory production in both furnaces, LV-powered starter production, automated Steel Shaft transfer, and Tier 2 work resuming after restart. A separate minimal game verified startup without the optional vanilla modules. The client verified the expanded catalog, scrolling during work, and recipe selection. [English Tier 2 catalog](../../screenshots/tier2-catalog-en.jpg), [Russian Tier 2 catalog](../../screenshots/tier2-catalog-ru.jpg).

Multiblock tests on Luanti 5.18.1 used temporary processors and generators in disposable worlds. Tests verified seven recipes, invalid definitions, all four orientations, overlap rejection, protection checks on required air, damage and manual repair, stale binding rejection, independent construction views, and maintenance access. Live belts transferred between Strongboxes and the item ports while preserving customized stacks. A live LV grid verified input and output buffers on controllers, correct facing, suspension of transfers after damage and unforming, and reconnection after repair.

The recovery tests simulated an unavailable member, deactivated actual mapblocks, and confirmed one-time capped catch-up using stored items and energy. After a server restart, formed, damaged, and manually released structures kept their correct states and resources. The existing Tier 2 suite passed again, including live Furnace, Forge, LV-powered Smelter and Constructor operation, and saved Constructor progress after restart. Both language catalogs passed validation, and all Lua files passed syntax checks. [Construction blocks](../../screenshots/multiblock-blocks.jpg), [English construction interface](../../screenshots/multiblock-construction-en.jpg), [Russian construction interface](../../screenshots/multiblock-construction-ru.jpg).

Fluid tests on Luanti 5.18.1 covered all eight device recipes, fluid filters, stale references, capacity, horizontal and vertical connections, mixed-fluid quarantine and repair, proportional split loss, and final-pipe removal. Live tests passed for equal and weighted allocation, incompatible producers, direct automation budgets, tank pipeline snapshots, endpoint transfer through a simulated unavailable intermediate pipe, top-only LV, Water Pump production and fluid discharge, Fluid Pump energy, valve control and reversal, and shared multiblock input and output limits.

Bucket tests passed for river-water normalization, full-inventory rejection, confirmation before disposal, and stale submissions. Restart tests restored virtual Water and Creosote volumes, verified controller tanks after unforming, and verified one-time machine-local catch-up constrained by actual tank contents and output space. A minimal game without the optional Bucket or Minetest Game modules booted successfully.

The scale fixture built 3-, 100- and 1024-pipe segments, rejected placement of a 1025th pipe without consuming it, and recovered from an externally oversized component. It built 11,367 pipes across 13 idle segments. On this run, topology reconstruction and serialization took about 2 ms for 3 pipes, 8 ms for 100 and 12–23 ms for 1024, depending on how many other segments were already present. The timings are local measurements, including topology serialization. The scheduler iterates endpoints and keeps the integrity audit bounded separately.

The Luanti client rendered the device models and network gauge and displayed the Fluid Tank labels in both languages. [Fluid devices](../../screenshots/fluid-devices.jpg), [Brass Pipe network](../../screenshots/fluid-network-en.jpg), [English Fluid Tank](../../screenshots/fluid-tank-en.jpg), [Russian Fluid Tank](../../screenshots/fluid-tank-ru.jpg).

Coke Oven tests on Luanti 5.18.1 verified the controller recipe, malformed coking recipes, all four orientations, required chamber air, protection, port orientation and binding, live 12-second batches, both output limits, cancellation and progress resets, disable and repair, retrieval, confirmed Creosote disposal and stale player sessions. An injected partial Creosote write restored all three resource balances and stopped processing. The effects fixture verified one loop while active, bounded roof smoke and cleanup on disable or damage. Furnace, Forge and Solid-Fuel Generator tests burned Coal Coke successfully, including a measured 1200 FE in the generator.

Two live ovens used the same Coal cache, Coke cache and passive Fluid Tank and delivered two Coke and 2 L Creosote in about 13.7 seconds including transfer time. Restart tests with controlled elapsed times verified up to 35 fluid-limited batches, exactly two batches with three seconds of retained partial progress, preservation of disabled and full-output states, and a single reconciliation on recovery. Existing fluid routing and restart tests passed, including pump FE, valves, tanks, buckets and shared fluid budgets. Item regressions passed for the Constructor interface and Warfare recipes, Crusher, Smelter, Tier 2 components, lift reversal by wrench, splitter and merger. Lua syntax and both catalogs passed validation.

[Working Coke Oven](../../screenshots/coke-oven.jpg), [English construction](../../screenshots/coke-construction-en.jpg), [Russian construction](../../screenshots/coke-construction-ru.jpg), [English production](../../screenshots/coke-production-en.jpg), [Russian production](../../screenshots/coke-production-ru.jpg).

Advanced Alloy Furnace tests on Luanti 5.18.1 passed all 18 ingredient-form combinations, exact batch FE, one-to-one smelting of all seven metal dusts, the unchanged vanilla Bronze and Brass Blend recipes, all four orientations, and the controller craft. The tests verified fixed port roles, incompatible and customized stack rejection, 25 FE partial progress, signature replacement, both progress and energy retention while blocked or disabled, and rollback of both ingredients, output and FE when an output write failed. A test source delivered exactly 80 FE per half-second grid tick and stopped charging at 4000 FE. An extension recipe made four 20 FE batches in one 80 FE work tick.

The live Coke-to-Steel fixture fed both furnace inputs by conveyor and delivered four Steel Ingots to a Strongbox in about 25.3 seconds including Coke Oven production and transport. Two Solid-Fuel Generators supplied the LV grid. A second fixture used the furnace's first Steel to produce a Shaft and Impeller in the Electric Constructor and verified the existing crafting recipes for both LV pumps. Restart tests with controlled elapsed times verified four Steel batches plus 160 FE of partial work, one batch plus 100 FE when recovering prior work, and one output-limited batch with 3040 FE remaining. Disabled catch-up left the entire buffer intact. Existing Constructor, Crusher, Smelter, Warfare recipes, lift reversal, splitter and merger checks passed.

[Original working Advanced Alloy Furnace](../../screenshots/alloy-furnace.jpg), [English construction](../../screenshots/alloy-construction-en.jpg), [Russian construction](../../screenshots/alloy-construction-ru.jpg), [English Bronze production](../../screenshots/alloy-production-en.jpg), [Russian Bronze production](../../screenshots/alloy-production-ru.jpg).

Tier 2 Task 09.4 compared the two machines' production and structure declarations with the baseline, exercised their new formed variants in all four rotations and restarted a disposable world containing newly formed working machines. The client verified the new models, port connections and collision-safe restoration. [Verification report](../../tests/tier2p9_4/README.md), [Thermal machines alongside the Industrial Sieve](../../screenshots/thermal-machines/industrial-thermal-machines-comparison.png).

### Tier 2 Task 06

The original specification was `Tier2p6.md`, absent from this checkout.

Tier 2 Task 06 verification used Luanti 5.18.1 and separate disposable Minetest Game worlds. The [fixture runner](../../tests/tier2p6/run.sh) exposes `lv`, `shared-owner`, `fault`, `transformer`, `restart`, and `scale` suites. Lua and shell syntax checks and both PO catalogs passed validation.

The real `MCL` structure produced these measured cycle results:

| Spec example | MV intake (FE) | LV output (FE) | Final buffer (FE) |
| --- | ---: | ---: | ---: |
| A. Initially empty | 160 | 0 | 160 |
| B. Simultaneous transfer | 160 | 160 | 1000 |
| C. Initially full | 0 | 160 | 7840 |
| D. Partial free capacity | 50 | 160 | 7840 |
| E. Limited stored energy | 160 | 40 | 160 |
| F. Partial external power | 35 | 120 | 915 |
| G. Disabled | 0 | 0 | 5600 |
| H. Input disconnected | 0 | 160 | 840 |
| I. Output disconnected | 160 | 0 | 1160 |
| J. Structural damage | 0 | 0 | 1000 |

The gameplay fixture checked the three crafts, the existing LV port recipe, structure declarations, all four horizontal rotations, tier separation, six cable faces, and visual updates for incorrect and repaired ports. It verified an MV output on a separate fixture controller. Two parallel transformers transferred 320 FE per cycle per network while keeping their individual balances. Disabling or damaging one left the other operational. Competing MV consumers received 40 FE each per cycle and the transformer received 80 FE from a 160 FE supply. A conventional LV generator and the transformer then each supplied 80 FE to the shared LV load. Reverse transfer was zero.

The shared-owner suite also verified that full and empty parallel buffers respect both cycle boundaries regardless of which grid is visited first, and that a changed binding cancels its pending allocation. An injected late metadata write failure restored the exact source and destination balances. Notification callbacks ran on the next successful cycle. The maintenance test exercised confirmation, amount changes, unforming with stored FE, and permission to dismantle an empty released structure.

Actual block deactivation suspended a transformer and stopped both directions. Activation resumed transfers with conserved FE. Restart preserved an instance's orientation, disabled state, and 4087 FE while its source and sink balances stayed at 530 and 500 FE until re-enable. A saved 47-cable LV line transferred while its intermediate blocks were unloaded. A rebuild loaded those blocks on demand. A simulated unavailable intermediate during a rebuild blocked transfers, retained known members, and recovered when map data became readable. A copy of a pre-MV world restored its legacy grid and added membership indexing without altering equipment energy, inventories, or work metadata.

The LV allocation and battery tests passed. The Advanced Alloy Furnace maintained its LV intake and passed its 18 recipe combinations and saved-work recovery checks. Reused fixtures also passed the live Coke-to-Steel line, Forge and generator fuel handling, Coke Oven operation, fluid devices and restart recovery, the Constructor and Warfare recipes, Crusher, Smelter, lift reversal, and splitter and merger routing.

These are individual local timing samples from the scale fixture. Setup includes placement, formation and topology work for the newly added machines. The rebuild column measures one MV component rebuild including registry serialization. Integrity measures one structural check per installed transformer. Distribution timing includes reservations, validation, writes, statistics and callbacks before UI refresh. The LV-only sample uses an equivalent number of local source-to-sink transfers.

| Transformers | Setup (ms) | Rebuild (ms) | Integrity (ms) | Idle cycle (ms) | Active cycle (ms) | LV-only cycle (ms) | Grids / indexed positions |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 1 | 2.10 | 0.56 | 0.18 | 1.38 | 1.70 | 0.74 | 2 / 6 |
| 10 | 20.91 | 0.66 | 0.73 | 5.46 | 8.31 | 1.99 | 20 / 60 |
| 100 | 265.85 | 1.62 | 1.10 | 20.48 | 25.88 | 8.67 | 200 / 600 |

Luanti's saved map and grid storage have separate durability. Recovery can pause a grid while required map data is unavailable. The legacy LV cable uses group-based rendering, so an arm can appear beside an unbound LV port while the scheduler requires a live binding. MV arms are derived from validated topology. The transformer effect is an active face indicator.

| Luanti client screenshots | English | Russian |
| --- | --- | --- |
| Transformer structure | [Working transformer](../../screenshots/transformer.jpg) | |
| Operating view | [English](../../screenshots/transformer-operating-en.jpg) | [Russian](../../screenshots/transformer-operating-ru.jpg) |
| Construction view | [English](../../screenshots/transformer-construction-en.jpg) | [Russian](../../screenshots/transformer-construction-ru.jpg) |
| MV grid | [English](../../screenshots/transformer-mv-grid-en.jpg) | [Russian](../../screenshots/transformer-mv-grid-ru.jpg) |
| LV grid | [English](../../screenshots/transformer-lv-grid-en.jpg) | [Russian](../../screenshots/transformer-lv-grid-ru.jpg) |

Tier2p6 added `api_energy_ui.lua`, `transformer.lua`, `transformer_ui.lua`, and the gameplay fixture `tests/tier2p6/gameplay.lua`. It added five 32-pixel textures under `textures/` with the names `luantorio_cable_mv.png`, `luantorio_energy_port_mv.png`, `luantorio_transformer_front.png`, `luantorio_transformer_front_active.png`, and `luantorio_transformer_panel.png`, plus the nine screenshots above.

Tier2p6 updated `api_energy.lua`, `api_machine_ui.lua`, `api_multiblock.lua`, `api_multiblock_ui.lua`, `cable.lua`, `crafts.lua`, `init.lua`, `multiblock_ports.lua`, `solid_generator.lua`, both Luantorio PO catalogs, and `tests/tier2p6/init.lua` and `tests/tier2p6/run.sh`. The workspace rules and this architecture document record the new interfaces.

## Tier 2 Task 10.1g

The [railway core report](../../tests/tier2p10/railway_core/README.md) records the route, server and native-client results for the production API.

## Task 10.1h production locomotives

The [Biofuel Locomotive report](../../tests/tier2p10/biofuel_locomotive/README.md) and [Coal Locomotive report](../../tests/tier2p10/coal_locomotive/README.md) include reproducible asset, progression, native client, freight and checkpoint fixtures. The [Coal fuel balance](../../tests/tier2p10/coal_locomotive/fuel_balance.md) groups theoretical and measured results.

## Task 10.1h.2 Minecarts

The [Minecart T1 and T2 verification report](../../tests/tier2p10/minecarts/README.md) records the asset, server, native inventory, loaded transport and restart checks.

## Shared railway routes and hand pushing

The [railway core report](../../tests/tier2p10/railway_core/README.md#shared-tracks-and-unassigned-rolling-stock) records unassigned placement, hand pushing, speed-dependent impacts, route management and orderly restart.


## Task 10.1h.3 Passenger Minecart

The [Passenger Minecart verification report](../../tests/tier2p10/passenger_minecart/README.md) records the current asset, geometry, attachment, moving exit and offline transport tests. The earlier Railway Core passenger geometry and manual reconnect results describe the prior implementation. [Task 10.1h.3](../../Task%2010.1h.3.md)
