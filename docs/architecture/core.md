# Core conventions and load order

[Architecture index](README.md)

Luantorio is an industrial and logistics mod. It uses the internal mod ID `luantorio` for saved worlds, registered items, and Lua APIs. Conveyor belts and lifts move items through virtual queues. Their visible items are cosmetic entities.

Minetest Game supplies ingredients and the stone used for ore generation. The TNT mod supplies the gunpowder item. Luantorio Warfare is installed and enabled as a separate mod. See the [Warfare README](../../addons/luantorio_warfare/README.md).

---

## 1. Core Coding Standards & Conventions

* Use the `core` namespace and the engine API for the installed Luanti version. The current reference is the [Luanti 5.18.1 Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md).
* Write Lua identifiers, comments, and source strings in English. Wrap user-facing strings with `core.get_translator("luantorio")` or `core.get_translator("luantorio_warfare")`. Each mod ships English and Russian `.po` catalogs in its own `locale/` directory.
* Restore required tables when reading mod storage. `core.write_json()` encodes empty tables as JSON `null`, so a missing queue can be initialized with `line.queue = line.queue or {}`.
* Treat `ignore` as unavailable map data. Topology discovery can call `core.load_area(pos)` to read existing mapblocks. Transfer calls leave items at their source when the destination is unavailable.
* Use `core.hash_node_position(pos)` for position indexes and traversal sets.

---

## 2. Module Architecture & Load Order

The modules load from [init.lua](../../init.lua) in this order. Files grouped in a row are listed in load order.

| Load Order | Entry points | Responsibility |
| --- | --- | --- |
| 1 | `api_storage.lua`, `api_transport.lua`, `api_conveyor.lua` | Item storage, transport tier registry, queue scheduling and belt topology. |
| 2 | `api_energy.lua`, `api_recipes.lua` | Energy distribution, machine recipe registries and base processing. |
| 3 | `vanilla_overrides.lua`, `ores.lua`, `components.lua`, `wood_processing.lua` | Vanilla Iron naming, ores, components and woodworking recipes. |
| 4 | `cache.lua`, `strongbox.lua`, `conveyor.lua` | Bulk caches, strongboxes, belt nodes and transport visuals. |
| 5 | `api_machine_ui.lua`, `api_energy_ui.lua`, `forge.lua` | Shared industrial interfaces and the solid-fuel Forge. |
| 6 | `api_multiblock.lua`, `api_fluids.lua`, `api_fluid_containers.lua`, `fermentation_recipes.lua`, `api_fluid_network.lua`, `api_fluid_transfer.lua`, `api_fluid_ui.lua` | Multiblock lifecycle and formed visuals, fluid registry, transport and interfaces. |
| 7 | `api_multiblock_ui.lua`, `multiblock_casings.lua`, `multiblock_ports.lua`, `fluid_pipe.lua`, `fluid_tank_gauge.lua`, `fluid_devices.lua` | Construction interfaces, casings, port adapters, pipes, tanks and pumps. |
| 8 | `wrench.lua`, `splitter_merger.lua`, `conveyor_lift.lua`, `cable.lua`, `solid_generator.lua` | Wrench, junctions, lifts, cables and early power generation. |
| 9 | `api_batch.lua`, `api_machines.lua`, `electric_crusher.lua`, `electric_smelter.lua`, `constructor.lua`, `fluid_filler.lua` | Processing transactions and single-block machine definitions. |
| 10 | `coke_oven_ui.lua`, `coke_oven.lua`, `alloy_furnace_ui.lua`, `alloy_furnace.lua` | Coking, alloy production and their interfaces. |
| 11 | `api_single_input_multiblock.lua`, `industrial_sieve_ui.lua`, `industrial_sieve.lua`, `industrial_sawmill.lua`, `fermenter.lua` | Shared processing for the Sieve, Sawmill and Fermenter. |
| 12 | `transformer_ui.lua`, `transformer.lua`, `coal_power_plant_ui.lua`, `coal_power_plant.lua` | MV generation, step-down transformation and interfaces. |
| 13 | `api_mv_processor.lua`, `assembler.lua` | Shared MV processing and the Assembler. |
| 14 | `api_drills.lua`, `api_chargeable.lua`, `api_tool_fuel.lua`, `drills.lua`, `drills_view.lua`, `drills_ui.lua` | Tool state, charging contract, drilling and its interfaces. |
| 15 | `api_trees.lua`, `chainsaws.lua`, `chainsaw_ui.lua`, `charging_station.lua` | Tree detection, portable saws and the LV Charging Station. |
| 16 | `advanced_metallurgy.lua`, `refractory_furnace.lua` | Advanced ores, powder metallurgy and refractory processing. |
| 17 | `api_maploading.lua`, `api_mining.lua`, `quarry_regions.lua`, `quarry.lua`, `quarry_ui.lua`, `quarry_visuals.lua` | Bounded autonomous mining, Quarry controls and filtered item routing. |
| 18 | `api_railway.lua`, `biofuel_rolling_stock.lua`, `coal_rolling_stock.lua`, `locomotive.lua`, `minecart.lua` | Track and shared route compilation, local parking and hand pushes, railway ownership, movement contacts, fuel integration, geometry and passengers. The railway API loads slot serialization, guarded inventory exchange, native passenger attachments, local exit checks and minecart services. The Railway API loads the shared station registry and Station T1/T2 nodes from `railway_stations.lua`, `railway_station_t1.lua` and `railway_station_ui.lua` after the guarded player inventory adapter. Station T2 registers a guarded intake endpoint with the already-loaded fluid network and allocator. The Railway API loads the timetable registry and editor from `railway_timetables.lua` and `railway_timetable_ui.lua` after the station registry. The shared railway scheduler processes route jobs and reconnects before movement, then verifies FIFO station claims. The station pass calls the timetable window check before fuel or freight work. The freight pass commits guarded pairs and independently services buffers. Timetable departures and projection updates follow. Load both locomotive definitions before registering their shared items and interactions, then register the minecarts. The Factory Wrench resolves commissioning and station rotation handlers at interaction time. |
| 19 | `filter_splitter.lua`, `agriculture.lua`, `crafts.lua` | Agriculture API and provider adapters, fertilizer and soil, ordinary equipment and material recipes. |

---
