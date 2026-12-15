# Luantorio Technical Architecture

Luantorio is an industrial and logistics mod. It uses the internal mod ID `luantorio` for saved worlds, registered items, and Lua APIs. Conveyor belts and lifts move items through virtual queues. Their visible items are cosmetic entities.

Minetest Game supplies ingredients and the stone used for ore generation. The TNT mod supplies the gunpowder item. Luantorio Warfare is installed and enabled as a separate mod. See the [Warfare README](addons/luantorio_warfare/README.md).

---

## 1. Core Coding Standards & Conventions

* Use the `core` namespace and the engine API for the installed Luanti version. The current reference is the [Luanti 5.18.1 Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md).
* Write Lua identifiers, comments, and source strings in English. Wrap user-facing strings with `core.get_translator("luantorio")` or `core.get_translator("luantorio_warfare")`. Each mod ships English and Russian `.po` catalogs in its own `locale/` directory.
* Restore required tables when reading mod storage. `core.write_json()` encodes empty tables as JSON `null`, so a missing queue can be initialized with `line.queue = line.queue or {}`.
* Treat `ignore` as unavailable map data. Topology discovery can call `core.load_area(pos)` to read existing mapblocks. Transfer calls leave items at their source when the destination is unavailable.
* Use `core.hash_node_position(pos)` for position indexes and traversal sets.

---

## 2. Module Architecture & Load Order

The modules load from [init.lua](init.lua) in this order. Files grouped in a row are listed in load order.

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
| 17 | `api_maploading.lua`, `api_mining.lua`, `quarry_regions.lua`, `quarry.lua`, `quarry_ui.lua`, `quarry_visuals.lua`, `filter_splitter.lua` | Bounded autonomous mining, Quarry controls and filtered item routing. |
| 18 | `agriculture.lua`, `crafts.lua` | Agriculture API and provider adapters, fertilizer and soil, ordinary equipment and material recipes. |

---

## 3. Storage System & Universal API (`api_storage.lua`)

Caches and strongboxes are passive. Their inventories change through player interaction or calls to `luantorio.storage`.

### Universal Storage API Methods

* `luantorio.storage.insert(pos, item_name, count, source_pos)` returns the leftover count. It routes items to caches, strongboxes, belts, lifts, the generator's fuel slot, electric machine inputs, or custom handlers in `luantorio.logistics.inserters`. Splitters, mergers, and the Basic Turret use those handlers. Pass the optional `source_pos` during automation so the receiving block can validate its input face.
* `luantorio.storage.extract(pos, item_name, count)` returns the count extracted from a cache or strongbox.
* `luantorio.storage.extract_any(pos, max_count, target_pos)` returns the item name and extracted count, or `nil, 0` on failure. Belt tails and lift entrances use it to pull from caches, strongboxes, and electric machine outputs. Pass the optional `target_pos` for the output face check.
* Cache deposits and automated pulls from Strongboxes and machine outputs accept stacks with zero wear and empty metadata. Preserve those checks when carrying stacks through the name-and-count APIs.

### Multiblock Cache Network (`luantorio:cache`)

* A cache holds 5,000 items of one type. Orthogonally adjacent caches can form a network of up to 100 blocks with a capacity of 500,000 items.
* When more than 100 caches are physically connected, each cache operates on its local contents until the component is split into groups of 100 or fewer. The size check includes existing unloaded mapblocks.
* Adjacent caches with matching orientation and compatible contents share a continuous front panel. Hidden variants encode a four-edge connection mask, preserve facedir and metadata, and drop the standard Cache. The separate `luantorio:cache_icon` entity shows the locally stored item on the front and is recreated on mapblock activation.
* `get_cache_network(start_pos, forced_item)` uses breadth-first search to find the connected caches that are empty or hold the matching item. It returns the member positions, item name, total count, and total capacity. Member positions are sorted by hash.
* `set_cache_network(network, item_name, new_total)` fills each member up to its capacity in order and updates the network infotext with the item and total.

### Node Interaction & Mining Protection (`cache.lua` & `strongbox.lua`)

* Digging a cache or strongbox requires permission, empty local storage, and a tool with the `cracky` capability. A cache can be dug if its local count is zero while other members still hold items.
* Left-click a cache with an empty hand or a tool without `cracky` to withdraw up to one stack, prioritizing the selected hotbar slot. Hold Sneak to withdraw as much as the inventory can hold. A tool with `cracky` uses the click for digging.
* Right-click a cache to deposit the wielded stack. Right-click the same cache twice within one second to deposit matching items from the entire player inventory.
* A strongbox has an 8×4 `main` inventory and supports shift-clicking via `listring`.
* Both storage nodes call `luantorio.conveyor.update_adjacent(pos)` after placement and removal.

---

## 4. Tiered virtual conveyor pipelines

The common Transportation API lives under `luantorio.conveyor`. It serves ordered belt paths and lift columns. Electrical energy tiers are independent of these speeds. Both transportation tiers are passive.

| Property | T1 | T2 |
| --- | ---: | ---: |
| Speed | 4 blocks/s | 8 blocks/s |
| Travel interval per block | 250000 μs | 125000 μs |
| Nominal throughput | 4 items/s | 8 items/s |
| Capacity | 1 item per block | 1 item per block |

| API | Contract |
| --- | --- |
| `register_tier({id, speed, capacity_per_node})` | Registers a unique numeric tier ID and derives the interval from speed. The scheduler supports integer speeds up to 8 with an exact microsecond interval and one item of capacity per node. |
| `get_tier(id)` | Returns a copy of the definition including `interval_us`. |
| `get_node_tier(name)` and `get_node_kind(name)` | Return the declared tier ID and physical family for every supported straight, corner or lift variant. |
| `are_compatible(a, b)` | Accepts two equal, registered tier IDs for direct transportation. |
| `register_machine_ports(name, {inputs, outputs})` | Declares local input and output faces on a universal device. |
| `get_machine_face_dir(node, face)` and `get_neighbor_role(neighbor, pos, tier)` | Resolve world directions and classify neighbors. Omit `tier` to use the transport type at `pos`. |
| `rebuild_line_at(pos)` and `update_adjacent(pos)` | Reconcile affected paths and refresh their physical variants and endpoints. |
| `insert_at(pos, item_name, count, source_pos)` | Offers one item to a belt segment and returns the remainder. Automation supplies its physical source for direction and tier checks. |

### Orientation, connection and recovery

Belt flow is the inverse of `core.facedir_to_dir(node.param2)`. Each path retains one tier, its ordered members, and its position-to-line and segment indices. Feeder candidates are limited to that tier before applying the existing straight priority and perpendicular hash tie-break. Additional feeders can side-load at the segment index. The head and tail validate actual participants and directions before transferring. Head-on pairs and closed loops can jam.

Automatic placement tries to pair an adjacent source and a distinct target. It ranks compatible belt ends ahead of eligible machine ports, then storage. Aligned ends and the pointed node influence candidates within a priority. The fallback uses the player's facing, and Sneak forces that fallback. Only a compatible open upstream head may bend after placement succeeds. Protected members require authorization.

A T1 belt may sit alongside T2 without merging, presenting a connected corner or accepting direct transfer. A belt addresses only a matching lift tier. A mismatch at the exit keeps the item in the original queue and pauses admission. Replacing the endpoint with a compatible one permits the queued item to continue. Storage devices, machines and logistics junctions remain independent universal owners between tiers.

Wrench left-click reverses a homogeneous belt path and validates every member and its protection before changing it. Right-click rotates an individual belt. Rebuilds inspect affected old paths, including unloaded mapblocks that can be loaded on demand, and retain known ownership when required map data is unavailable. Rebuilt paths accept reclaimed items only from the same tier up to the surviving capacity. Excess items drop at the break through ordinary item salvage. Unknown explicit saved tiers cannot process or merge as T1.

### Scheduling and persistence

Belts, junctions and lifts use the same nominal 50 ms scheduler. It calls each subsystem once per pass and skips excess whole passes after a delay. A belt's travel time is the number of remaining physical blocks times its tier interval. A lift uses its full height from entry to exit. Belt queues are ordered by ready time, so a farther downstream side-load can reach the exit first.

T2 keeps independent admission and output deadlines. Tail extraction, side-loading, lift delivery, Splitter and Merger output, and direct insertion all share the destination's admission deadline. The source retains its item until the destination accepts it. The scheduler processes output before tail extraction, so a full one-block line can refill in the same pass. T2 computes each item's ready time from its logical admission slot. An event less than one slot late keeps its phase. An expired slot or a blocked output starts a new phase, and one pass admits and delivers at most one item per line. T1 retains the prior tail cooldown and ready-queue output behavior.

`conveyor_lines` stores tier, source and destination, ordered positions, queue entries and jam state. Each entry retains name, count, segment index and timing. T2 records save the checkpoint clock and next eligible deadlines so remaining travel and phase can be rebased on restart without granting offline transfer credit. Existing saves without a tier resolve to T1. Older `flow_dir` records still expand into ordered positions, and T1 retains its previous startup rebasing policy. Dirty queues checkpoint every five seconds and at shutdown. Topology changes checkpoint immediately. Luanti persists map data and ModStorage separately, so a crash can still interrupt a transfer between owners.

### Visuals and jam recovery

Running belt information reports tier, speed, nominal throughput and travel, length and occupancy. Jammed belts reuse an extraction-only detached inventory and display the blockage reason where known. Recovery sessions are bound to the current queue owner and require the existing access checks. Extraction debits the corresponding authoritative queue entries and leaves remaining entry timestamps intact.

The same `luantorio:visual_item` entity traces both tiers at their declared speed. It is transient, nonphysical and non-authoritative. The system retires outdated entities when their queue entry is recovered or delivered, when a route is rebuilt, or when an invalid endpoint is detected. T2 reuses the established straight and corner geometry with amber guard rails, reinforced trim and a distinct 32-pixel tread.

## 5. Logistics junctions and lifts

- Splitters accept items from the back and try the left, forward and right in round-robin order. They skip blocked outputs and hold zero items. A rejected route leaves the item with its source.
- Mergers hold one item per input face. The front output draws from the left, back and right inputs in round-robin order at up to four items per second. Occupied slots and the rotation index remain under `merger_latches`. Both tiers can feed or receive from a universal junction.
- A lift needs at least two blocks and carries one item per member. The bottom and top ports face independently. The active entry and exit roles depend on travel direction. Wrench left-click reverses a homogeneous column, and right-click rotates an endpoint. T2 has reinforced guide rails and a separate downward shaft appearance.
- Normal placement rejects a lift block above or below a different-tier lift. If external changes create a mixed column, its affected queues remain owned and its entry and exit are disabled. Once the column is repaired or split into homogeneous sections, valid sections reclaim only matching-tier items. Excess items use the same salvage as belts.
- Lift queues are stored under `conveyor_lifts`, with direction, homogeneous tier and endpoint positions. The common scheduler, rebase rules, access checks and extraction-only recovery apply to both lift tiers. Rebuilds refresh belts at both endpoint elevations.

### T2 crafting

Four Conveyor T1, one Gearbox and one Bearing produce four Conveyor T2. Two Conveyor Lift T1, one Electric Motor and one Gearbox produce two Conveyor Lift T2. Crafting uses the ordinary grid and provides the only upgrade path.

```text
Conveyor T2    Conveyor Lift T2
B G B          L M L
B R B          . G .
```

`B` is Conveyor T1, `L` is Conveyor Lift T1, `G` is Gearbox, `R` is Bearing and `M` is Electric Motor.

See the [Tier 2 Task 09 verification report](tests/tier2p9/README.md) for controlled timing, real throughput, comparative performance, save recovery and client screenshots.

---

## 6. Starter Resources and Construction

* Lead, silver, zinc, saltpeter, and sulfur generate in newly explored Minetest Game stone. Their ores and lumps yield two dusts in the Electric Crusher. Tin recipes use Minetest Game's tin.
* Zinc dust and copper dust craft two Brass Blend. Each blend smelts into one Brass Ingot in a furnace or Electric Smelter.
* When the TNT mod is enabled, one each of Coal Dust, Saltpeter Dust, and Sulfur Dust craft five Gun Powder. This replaces Minetest Game's coal lump and gravel recipe.
* The Tier 0 Forge makes basic components with solid fuel. The Forge itself uses only Minetest Game materials. Its parts let players craft their first Solid-Fuel Generator, LV cables, and Tier 1 Electric Constructor at the crafting grid.
* The Electric Constructor retains the same basic component recipes and supports Constructor-exclusive recipes, including Warfare ammunition parts.
* The wrench, belt, lift, and Solid-Fuel Generator each use one Iron Gear per craft. The Crusher and Constructor use two. Splitters and mergers each use one Iron Gear and one Tin Gear. Belt and lift recipes yield four and two blocks per craft respectively. Warfare's Basic Turret uses one Iron Gear.

## 7. LV and MV Electricity

LV (Tier 1) and MV (Tier 2) share the [Universal Energy API](api_energy.lua). Grids connect orthogonal, same-tier neighbors whose faces agree. A device's tier governs compatibility. One FE is the same amount of energy in either tier. Cables and ports hold zero FE. Cable throughput is determined by the connected equipment.

| API call | Contract |
| --- | --- |
| `register_node(name, spec)` | Registers a static participant with `role` (`cable`, `generator`, `consumer`, or `storage`), `tier`, buffer `capacity` in FE, and `max_input` and `max_output` in FE/s. `face` optionally restricts the connection to one direction. |
| `register_endpoint(name, resolve)` | Registers a dynamic participant. The resolver returns the same specification, or `nil` for inactive bindings. It may add `storage_pos`, `owner_id` and `binding_id`. The latter two identify the resource owner and the current binding independently. The optional verification argument is shared within one allocation pass. |
| `register_after_cycle(callback)` | Invokes a listener after resource writes, statistics and notifications. Use it for inspection and effects driven by current transfers. |

The optional `on_energy_received(pos, amount)` and `on_energy_drawn(pos, amount)` callbacks keep their existing signatures. `pos` identifies the owner and `amount` is the transferred integer FE. Callbacks can wake work or report activity after the scheduler has accounted for the transfer.

| Block or structure | Registration | Recipe or layout |
| --- | --- | --- |
| LV Copper Cable | `luantorio:cable_lv` | Existing copper recipe. |
| MV Electrum Cable | `luantorio:cable_mv` | Electrum Wire, Insulating Substrate, Electrum Wire across one row makes four. |
| MV Energy Port | `luantorio:energy_port_mv` | Electrum Wire, Reinforced Casing, Electrum Wire across one row makes one. |
| MV-LV Transformer Controller | `luantorio:transformer_mv_lv_controller` | Top row Electrum Wire, Reinforced Casing, Electrum Wire. Middle row Induction Coil, industrial Steel Ingot, Induction Coil. Bottom row Insulating Substrate, empty, Insulating Substrate. |
| MV-LV Step-Down Transformer | `transformer_mv_lv`, version 1 | One MV port, one controller, one LV port in the fixed 3×1×1 `MCL` pattern. |

### Membership and persistence

Each participant is identified by its physical node position. A multiblock port joins the grid at its own position and resolves its balance at the controller. A controller shared by two ports never joins or merges their electrical topology. `energy.on_node_placed(pos)` discovers the connected component. `energy.on_node_removed(pos, oldmetadata)` refreshes survivors. Machines with dynamic connections use `energy.refresh_endpoint(pos, previous_id)` or batch `energy.refresh_endpoints(changes)`. Entries in a batch can include the port's `tier` and outward `direction`.

The existing `energy_grids`, `energy_next_id`, and node `energy_grid_id` keys remain in use. Rebuilt records add a `members` list of cable and device positions to the existing per-role lists. Older records work with their saved endpoint lists and gain the membership index on their next rebuild. Equipment and controller balances stay in node metadata. Intermediate cables can remain unloaded while confirmed membership is used. A rebuild reads existing mapblocks on demand. A component with unavailable previously known members keeps its record, pauses transfer and retries. The grid registry and map metadata are saved independently by Luanti, so arbitrary crashes may require topology recovery.

### Allocation and statistics

Each 0.5-second cycle snapshots all eligible owners using their starting balances and capacities. Input and output have separate reservations. Source budgets use starting stored FE and destination budgets use starting free space. On the next cycle, new deposits become available for discharge and newly released capacity becomes available for intake. Existing proportional allocation and integer remainder handling apply to both tiers. Storage absorbs excess supply and covers shortfalls.

The scheduler revalidates physical membership, node identity, port bindings, connection faces and actual balances before writing. A failed validation cancels the affected grid allocation for that cycle. Successful reservations settle together with one net write per changed owner. Failed writes trigger a best-effort rollback. An owner that cannot be restored is quarantined for the current server run and logged with its position. Notifications run after resource writes and receive the controller position for multiblock buffers.

Right-click a cable while holding a matching cable to extend the line. An empty hand or a different item opens the grid inspector. `energy.get_grid(pos)` returns the live read-only grid record. `energy.get_transfer_rate(pos)` returns signed actual FE/s from the latest completed cycle at a physical participant. `energy.report_generation(pos, amount)` reports actual integer FE produced for the next measurement sample. The optional third argument holds that production rate over a duration in whole grid ticks. `energy.clear_generation(pos)` clears pending samples for a stopped generator. Grid inspection lists generation reported by participating machines, available supply, actual allocation, satisfaction, storage, and transformer input/output counts separately. Storage totals cover the grid's storage-role buffers. Transformer balances appear on their controllers.

The Solid-Fuel Generator accepts registered fuel through its top, back, left, and right faces. It produces 40 FE/s while burning, holds 5,000 FE, and supplies up to 80 FE/s from its buffer. A new burn starts when fuel is available and the buffer has room. Fuel already burning runs to completion.

### Transformer operation

The MV port `mv_input` faces outward on the left and the LV port `lv_output` faces outward on the right, relative to the controller front. The Factory Wrench forms, validates, repairs, and releases the rotated structure. The controller owns one 8000 FE buffer. MV input and LV output each allow 320 FE/s (160 FE per cycle). Conversion is 100% efficient, and the transformer consumes zero FE at idle. A full buffer can supply 25 seconds at full rate. Parallel transformers keep independent balances and compete in the same allocation as other equipment.

Disabling preserves FE and valid grid membership while pausing both transfer directions. A missing required block invalidates both ports and needs manual repair. Unavailable mapblocks suspend both sides until the structure can be verified again. The active indicator reflects completed transfers. The transformer uses the shared scheduler for live transfers. Catch-up spends only each machine's own stored resources.

The operating form displays both grids, actual and maximum rates, status, buffer, transfer direction and efficiency. Authorized maintenance is available in all structural states. Disposal requires explicit confirmation of the current balance and rechecks the placement, structure generation, state and enabled configuration. Discarded FE is recorded in the server log. The controller can be dismantled after it has been released and emptied. Drain it normally by removing MV supply and keeping connected LV demand.

### Integration examples

The following registrations illustrate an extension and its future MV equipment. Place and dig hooks keep the topology current. A generator adds only locally produced FE to its own buffer. A consumer spends FE from its buffer when doing work.

```lua
local energy = luantorio.energy
local function equipment(name, description, spec, tile)
    core.register_node(name, {
        description = description,
        tiles = {tile},
        after_place_node = function(pos) energy.on_node_placed(pos) end,
        after_dig_node = function(pos, _, oldmeta) energy.on_node_removed(pos, oldmeta) end,
    })
    energy.register_node(name, spec)
end

equipment("example:mv_conductor", "Example MV Conductor",
    {role = "cable", tier = 2, capacity = 0, max_input = 0, max_output = 0}, "example_cable.png")
equipment("example:mv_consumer", "Example MV Consumer",
    {role = "consumer", tier = 2, capacity = 4000, max_input = 160, max_output = 0}, "example_consumer.png")
equipment("example:mv_generator", "Example MV Generator",
    {role = "generator", tier = 2, capacity = 8000, max_input = 0, max_output = 320}, "example_generator.png")
```

The example below registers one MV input and one MV output on a single controller. Both use the same registered MV port item. A single-port generator can use only the output symbol with a corresponding pattern and intake limit of zero. The production transformer uses an LV port and Tier 1 on the output instead.

```lua
local mb = luantorio.multiblock
core.register_node("example:controller", {
    description = "Example Dual-Port Controller", tiles = {"example_controller.png"}, paramtype2 = "facedir",
})
mb.register_structure({
    id = "example_mv_buffer", version = 1, description = "Example MV Buffer",
    controller = "example:controller", layers = {{"ICX"}},
    symbols = {
        I = {node = "luantorio:energy_port_mv", role = "energy_input", port_id = "inlet", tier = 2, face = "left"},
        X = {node = "luantorio:energy_port_mv", role = "energy_output", port_id = "outlet", tier = 2, face = "right"},
    },
    energy = {capacity = 8000, max_input = 320, max_output = 320},
})

local function read_buffer(port_pos)
    local port = mb.get_energy_port(port_pos, {})
    if port then
        return port.controller, core.get_meta(port.controller):get_int("energy"), port.energy.capacity
    end
end
```

For a controller with 7950 of 8000 FE and 320 FE/s in both directions, the cycle reserves up to 50 FE of input and 160 FE of output. This illustrative calculation applies the two independent budgets. Only the scheduler commits the result after allocations and live identity checks.

```lua
local starting_fe, capacity = 7950, 8000
local input_offer, output_demand = 160, 160
local received = math.min(input_offer, capacity - starting_fe, 160)
local drawn = math.min(output_demand, starting_fe, 160)
local final_fe = starting_fe + received - drawn -- 7840 FE
```

The Coal Power Plant exposes its controller buffer via one MV output and reports actual live generation there. The MV Assembler accepts up to 320 FE/s through its rear MV input and invests up to 160 FE/s in production from an 8000 FE buffer.

## 8. Electric Machines and Recipe APIs

| Machine | Work (FE/s) | Maximum intake (FE/s) | Buffer (FE) |
| --- | ---: | ---: | ---: |
| Electric Crusher | 60 | 120 | 2,000 |
| Electric Smelter | 50 | 100 | 2,000 |
| Electric Constructor | 50 | 100 | 2,000 |

* [api_machines.lua](api_machines.lua) registers idle and active variants, inventories, timers, energy callbacks, and ports. The left face feeds the single `src` slot and the right face serves the single `dst` slot, as viewed from the machine front. Machines push through that output face and allow automation to pull from it. Dismantling requires empty slots, permission, and a tool with the `cracky` capability.
* Active processing and output retries use a one-second timer. Partial power advances work in FE. Completed batches consume inputs and put the result in `dst`. A downstream jam allows processing to continue while `dst` has room for a full batch. The generator and each electric machine have their own positional working sound.
* `luantorio.recipes.register_crushing(input, {output = ..., energy = ...})` and `register_smelting(input, {output = ..., energy = ...})` register item-based recipes. The Crusher makes crushed ore from metallic ore or lumps. The Industrial Sieve converts each crushed ore into two existing dusts and one Gravel. Stone → Cobblestone, Cobblestone → Gravel and Gravel → Sand each cost 120 FE. The Smelter prefers registered electric recipes and falls back to furnace cooking recipes at 40 FE per cook second, rounded down with an 80 FE minimum.
* `luantorio.recipes.register_constructing({id = ..., label = ..., input = ..., input_count = ..., output = ..., energy = ...})` adds a selectable Constructor recipe. Use a unique, stable ID and positive integer input count and energy. The Constructor saves the selection as `recipe_id` in node metadata and accepts only its ingredient. `components.lua` registers the starter components and Warfare adds ammunition parts through the same API.
* The generator and electric machines already register loading block modifiers with `run_at_every_load = true`. On activation, the generator credits elapsed burn time and can consume additional fuel with simple decrements. Electric machines simulate work using stored energy and local inventories. The regular timers resume automated transfers and sounds. [Luanti loading block modifiers](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md#loading-block-modifier-definition)
* For new electric processors, use `luantorio.machines.register(def)` to inherit storage routing, ports, topology hooks, and catch-up. Custom receiving blocks can register faces and a `luantorio.logistics.inserters` handler. Pass the sending position to `luantorio.storage.insert` and call `luantorio.conveyor.update_adjacent(pos)` when the block's ports appear, move, or disappear.

### Shared Forge and Constructor interface

* The Forge and Electric Constructor use the same three-column recipe sidebar, selection highlight, tooltips, graphical preview, progress indicator, status, and inventory layout. The Constructor catalog follows registration order and includes addon recipes. [api_machine_ui.lua](api_machine_ui.lua)
* The Constructor preview displays FE per batch. Its power panel shows the stored FE and configured capacity, and its work bar reads the FE invested in the current batch. The Forge supplies the fuel slot, burn gauge, and recipe duration in the same layout.
* Each viewer has an independent scroll position. The form refreshes in place when display values change. Reopening brings the selected recipe into view.
* Constructor recipe changes are allowed with compatible input and zero valid unfinished work. Finished items can remain in `dst`. Clicking the selected recipe preserves its progress. Mapblock activation clears the old dropdown form while keeping the saved recipe ID, inventories, and work state.

### Unified Inventory recipe guide

When Unified Inventory is enabled, Luantorio registers its machine recipes after resolving group inputs and before the guide indexes ingredient uses. Recipes come from the live catalogs, including Constructor recipes supplied by addons. The guide shows item counts, concrete alternatives in slot order, solid byproducts, and liquid amounts in the machine label. Fermenter recipes with only liquid output appear under their ingredient's uses. Fluid Filler entries use the registered container definitions. Ordinary crafting and cooking entries are indexed by Unified Inventory itself. [Unified Inventory craft API](https://github.com/minetest-mods/unified_inventory/blob/master/doc/mod_api.txt) · [Luantorio adapter](unified_inventory.lua)

## 9. Luantorio Warfare

* The addon uses the internal ID `luantorio_warfare` and depends on Luantorio and Minetest Game's TNT mod. Its Constructor recipes produce four Bullet Casings from one Brass Ingot for 120 FE and four Bullet Tips from one Lead Ingot for 100 FE. One casing, one tip, and one Gun Powder craft one Turret Ammo. The Basic Turret grid is in the [Warfare README](addons/luantorio_warfare/README.md).
* The Basic Turret accepts ammo by hand or from any horizontal face. A loaded turret checks for the nearest visible, untamed and unowned monster in its 12-node range, subject to area protection. A shot consumes one round and applies four base fleshy damage. The turret fires at most once per second and plays a positional rifle shot while showing a temporary tracer.
* Mob health bars update every 0.25 seconds for supported monsters, animals, or NPCs within 24 nodes of a player. They read Mobs Redo's health when available and otherwise use engine HP. Attachment height accounts for collision and selection boxes, mesh scaling, and measured mesh heights for Tree Monsters and Obsidian Flans. The bars are recreated as needed.

## 10. Forge

Craft the Forge with three Iron Ingots across the top of the grid, a Furnace between two Cobblestone in the middle row, and three Cobblestone across the bottom.

| Output | Ingredient | Yield | Time |
| --- | --- | ---: | ---: |
| Iron Plate | 1 Iron Ingot | 1 | 3 s |
| Iron Rod | 1 Iron Ingot | 2 | 3 s |
| Iron Screw | 1 Iron Rod | 4 | 2 s |
| Iron Gear | 4 Iron Ingots | 2 | 4 s |
| Copper Wire | 1 Copper Ingot | 2 | 2 s |
| Tin Plate | 2 Tin Ingots | 1 | 3 s |
| Tin Gear | 4 Tin Ingots | 2 | 4 s |
| Lead Plate | 2 Lead Ingots | 1 | 3 s |
| Silver Wire | 1 Silver Ingot | 2 | 2 s |

* Register new Forge recipes with `luantorio.recipes.register_forging({id = ..., label = ..., input = ..., input_count = ..., output = ..., time = ...})`. IDs are unique and stable. The input and result each fit in one slot. `get_forging(id)` looks up a recipe and `recipes.forging` enumerates recipes in registration order. Recipes for finished gear, alloy blends, and gunpowder remain available in the crafting grid.
* `src`, `fuel`, and `dst` each hold one stack. Players load the selected ingredient and solid fuel and collect the output by hand. The Forge exposes no conveyor ports, energy connection, or universal storage access. Area protection applies to inventories, recipe changes, and Factory Wrench rotation. Dismantling requires empty slots and a `cracky` tool.
* The timer ignites fuel only when a full batch can run. It uses engine fuel durations and keeps fuel replacements in the fuel slot when the entire remainder fits. Burning continues through a blockage or empty input. Work pauses during a fuel shortage and clears when the source becomes insufficient or invalid. A completed batch consumes ingredients and produces its full result in the same callback.
* Node metadata stores the selected ID, partial work, remaining and total burn time, and the last game-time checkpoint. A loading block modifier resumes from that checkpoint using available fuel, ingredients, and output space. Each callback limits the number of fuel and production steps, and the timer continues any remaining catch-up on later ticks. Time while the server is stopped is outside the in-game simulation.
* The Forge uses the shared right-click interface. Its recipe changes require an empty `src` slot and no partial work. Finished items can remain in `dst`.
* The idle and active nodes share one mesh and preserve facedir and metadata when swapping. Burning adds ember textures, light, quiet fire sounds, and occasional sparks. Hammer sounds accompany work. Effects are short-lived so they expire when timers stop or the mapblock unloads.
* Shift-click sends ingredients from the player inventory to `src` and returns stacks from any Forge slot to the player. Place fuel in its slot by hand.

## 11. Tier 2 materials and components

### Vanilla Iron display names

Vanilla items keep their original registered IDs, recipes, and saved stacks. Luantorio changes descriptions after the optional vanilla modules have registered their items. Existing Luantorio recipes still use `default:steel_ingot` for Iron. Industrial recipes use the separate `luantorio:steel_ingot`. [vanilla_overrides.lua](vanilla_overrides.lua)

| English display name | Registered vanilla IDs |
| --- | --- |
| Iron Axe | `default:axe_steel` |
| Iron Ladder | `default:ladder_steel` |
| Iron Pickaxe | `default:pick_steel` |
| Iron Shovel | `default:shovel_steel` |
| Iron Sign | `default:sign_wall_steel` |
| Iron Ingot | `default:steel_ingot` |
| Iron Block | `default:steelblock` |
| Iron Sword | `default:sword_steel` |
| Iron Hoe | `farming:hoe_steel` |
| Iron Door | `doors:door_steel`, `doors:door_steel_a`, `doors:door_steel_b`, `doors:door_steel_c`, `doors:door_steel_d` |
| Iron Trapdoor | `doors:trapdoor_steel`, `doors:trapdoor_steel_open` |
| Flint and Iron | `fire:flint_and_steel` |
| Iron Block Slab | `stairs:slab_steelblock` |
| Inner Iron Block Stair | `stairs:stair_inner_steelblock` |
| Outer Iron Block Stair | `stairs:stair_outer_steelblock` |
| Iron Block Stair | `stairs:stair_steelblock` |
| Empty Heavy Iron Bottle | `vessels:steel_bottle` |
| Iron Bars | `xpanes:bar`, `xpanes:bar_flat` |
| Iron Bar Door | `xpanes:door_steel_bar`, `xpanes:door_steel_bar_a`, `xpanes:door_steel_bar_b`, `xpanes:door_steel_bar_c`, `xpanes:door_steel_bar_d` |
| Iron Bar Trapdoor | `xpanes:trapdoor_steel_bar`, `xpanes:trapdoor_steel_bar_open` |

### Registered materials and production

| Material | ID | Role or production |
| --- | --- | --- |
| Steel Ingot | `luantorio:steel_ingot` | Heavy machinery and structural parts. Produced in the Advanced Alloy Furnace. |
| Electrum Ingot | `luantorio:electrum_ingot` | MV equipment and electronics. Produced in the Advanced Alloy Furnace. |
| Solder Ingot | `luantorio:solder_ingot` | Electrical assembly. Produced in the Advanced Alloy Furnace. |
| Coal Coke | `luantorio:coal_coke` | Metallurgical feedstock made in the Coke Oven. Burns for 30 seconds as solid fuel. |
| Refractory Mix | `luantorio:refractory_mix` | 2 Clay Lumps and 1 Sand make 3 Mix in the shapeless crafting grid recipe. |
| Refractory Brick | `luantorio:refractory_brick` | 1 Mix makes 1 Brick in a Furnace in 4 s, or in the Electric Smelter for 160 FE through the cooking fallback. |

Brass supplies fluid pipes, valves, pumps, and fittings. Its existing dust-blend recipe and Warfare uses continue to apply. Copper supplies LV conductors and windings. Tin and lead feed Solder production. Silver and gold feed Electrum production. The industrial components have 32×32 inventory icons and English and Russian names.

### Constructor production

These recipes use the existing Constructor registry and appear in its scrollable catalog. The components in this table are Constructor-exclusive. Forge recipes remain for starter components.

| Component ID | Input per batch | Yield | Energy per batch |
| --- | --- | ---: | ---: |
| `luantorio:stamped_refractory_casing` | 2 Refractory Mix | 1 | 200 FE |
| `luantorio:induction_coil` | 2 Copper Ingots | 1 | 240 FE |
| `luantorio:iron_mesh` | 2 Iron Ingots | 1 | 200 FE |
| `luantorio:bronze_bushing` | 1 Bronze Ingot | 2 | 160 FE |
| `luantorio:reinforced_plate` | 2 Steel Ingots | 1 | 320 FE |
| `luantorio:steel_shaft` | 1 Steel Ingot | 2 | 200 FE |
| `luantorio:steel_gear` | 2 Steel Ingots | 2 | 320 FE |
| `luantorio:brass_bushing` | 1 Brass Ingot | 2 | 160 FE |
| `luantorio:brass_tube` | 1 Brass Ingot | 2 | 160 FE |
| `luantorio:electrum_wire` | 1 Electrum Ingot | 4 | 240 FE |
| `luantorio:solder_wire` | 1 Solder Ingot | 4 | 120 FE |
| `luantorio:insulating_substrate` | 1 Refractory Brick | 2 | 160 FE |
| `luantorio:steel_impeller` | 1 Steel Ingot | 1 | 240 FE |

### Metallurgy and assembly

The Advanced Alloy Furnace makes these alloys. See the dedicated furnace section for input alternatives, energy costs and Bronze.

| Alloy | Input | Yield |
| --- | --- | ---: |
| Steel Ingot | 4 Iron Ingots and 1 Coal Coke | 4 |
| Brass Ingot | 1 Copper Ingot and 1 Zinc Ingot | 2 |
| Electrum Ingot | 1 Gold Ingot and 1 Silver Ingot | 2 |
| Solder Ingot | 1 Tin Ingot and 1 Lead Ingot | 2 |

The MV Assembler makes nine advanced components from Constructor components and intermediate assemblies. It also makes Diamond-Coated Drill Heads and three advanced metallurgy components. [Component recipes](#20-mv-assembler) · [Drill recipes and behavior](#21-handheld-mining-drills-and-lv-charging)

* The Coke Oven uses Iron, refractory parts and available Constructor components to produce Coal Coke and Creosote. The LV Advanced Alloy Furnace is buildable before the first industrial alloys and adds a Brass route using either ingots or dust.
* The Coal Power Plant and MV Assembler use available Constructor components for construction. The plant supplies MV electricity for assembly.
* Conveyor T2 uses a Gearbox and Bearing. Conveyor Lift T2 uses an Electric Motor and Gearbox. Tier 3 power belongs to a later stage. [Tier 2 Task 01 specification](Tier2p1.md)

## 12. Universal multiblock API v1

The controller is the authoritative node for inventories, production progress, FE, and fluid tanks. Casings and ports store only binding information. Luantorio registers four universal casings and six ports for items, LV, MV, and fluids. Subsequent machine mods register controllers and declare patterns using these blocks or their own registered nodes.

### Pattern registration and coordinates

A definition supplies a unique `id`, a positive integer `version`, a translated `description`, a `controller` node name, `layers`, and `symbols`. Optional fields include `active_controller`, `controller_variants`, `energy` with integer `capacity`, `max_input` and `max_output`, `max_catch_up` in seconds, and `callbacks`. Register the controller and definition during mod loading. Port node registrations and their resource adapters must exist by the end of startup.

Layers run bottom to top along +Y. Rows run from the front toward the back (+Z at rotation 0). Characters run left to right (+X). The single required `C` anchors the pattern at the controller, wherever it occurs. `.` requires actual air and reserves the position. `_` is ignored. Every other character maps to a role. A casing accepts a `node` or a list of alternative `nodes`. A port has one node, a unique `port_id`, and a local external `face`. Item, fluid, and energy roles respectively specify `inventory`, `tank_id`, and `tier`.

The construction screen shows each layer from the structure's front, with the nearest row at the bottom and the rear row at the top. Port arrows follow that view. Numbered buttons select a layer. The screen remembers each player's selection per controller until they disconnect.

Dimensions are limited to 16 per axis and 512 checked cells. One controller supports up to eight item ports, eight fluid ports, one energy input, and one energy output. The energy ports can have different tiers and share the controller's capacity. Horizontal facedirs 0–3 rotate both the offsets and external faces around the controller. A physical port's front must face the specified direction. A port face cannot point into a required occupied cell.

### Public API

Functions are on `luantorio.multiblock`. A position is a Luanti node vector. For `form`, `unform`, and `rotate`, pass an initiating ObjectRef or player name to enforce area protection. Server code may omit the player for a trusted operation. Functions returning a definition, member, or instance provide a snapshot copy.

| Call | Return and effect |
| --- | --- |
| `register_structure(def)` | Registers a definition at startup. Malformed patterns raise a Lua error. Validation reports unavailable registered nodes or adapter roles. |
| `get_definition(id)` | Definition snapshot or `nil`. |
| `validate(pos, options?)` | Report with `valid`, `damaged`, `required_nodes`, `matched_nodes`, `errors`, `members`, and, when available, `structure` and `rotation`. Options are `player` for protection checks, `load` to read existing mapblocks, and `bindings` to verify existing ownership and metadata. No structural changes. |
| `form(pos, player?)` | `ok, code, report?`. Explicit formation or repair can read existing mapblocks. A successful call persists the reservation and assigns a new binding generation. |
| `unform(pos, player?)` | `ok, code`. Releases the controller and its whole footprint, including unloaded members. Retains controller resources. |
| `invalidate(pos, reason?)` | Boolean indicating a state change. Stops production and port activity and preserves reservations. |
| `refresh(pos)` | Current state after rechecking loaded data. May persist a transition and invoke lifecycle callbacks. |
| `get_instance(pos)` | Snapshot of the reserved instance at a checked position, with id, controller position, definition, version, rotation, generation, state, owner, and reason. |
| `get_controller(pos)` | `controller_pos, instance` when the controller and member bindings can be resolved. Air cells do not resolve as members. Use `get_port` for live routing. |
| `get_state(pos)` | `unformed`, `formed`, `invalid`, `suspended`, or `nil` for an unrelated or unavailable position. |
| `get_members(pos)`, `get_ports(pos)` | Pattern snapshots for a reserved instance, or empty lists. Ports in this list can be inactive. |
| `get_port(pos)` | Live port snapshot or `nil`. Includes `controller`, `instance_id`, `generation`, `role`, `port_id`, `pos`, and rotated `direction`. Includes the relevant inventory, tank, or energy configuration. |
| `get_energy_port(pos, verification?)` | Energy port snapshot with its controller placement ID and enabled state. Pass a fresh verification table per operation or reuse it during one batch for a single integrity check per structure. |
| `is_operational(pos)` | Boolean after a full structural recheck. Call before committing a production batch. |
| `set_active(pos, active)` | Boolean. Swaps the working controller variant where configured while retaining metadata and rotation. |
| `notify_node_changed(pos)` | Revalidates the owning structure after external edits. Call after applying edits that bypass normal node callbacks. |
| `register_endpoint_adapter(name, adapter)` | Registers a port node with its supported `roles`, optional `tier`, and optional `refresh(pos, previous_grid_id)` callback. |
| `insert_stack(pos, stack, source)`, `extract_stack(pos, count, target, name?, plain_only?)` | Direct ItemStack routing. Returns the remainder or extracted stack. Source or target must be immediately outside the declared face. |
| `rotate_offset(offset, rotation)`, `rotate_face(face, rotation)` | Map a controller-local offset or face to world coordinates. |

Lookups and routine transfers use loaded data. In normal logs, formation and unforming return `formed`, `already_formed`, or `unformed` when successful. Reports can include `missing_node`, `wrong_node`, `wrong_orientation`, `blocked_space`, `already_claimed`, `protected`, `unloaded`, `invalid_controller`, `invalid_definition`, `unsupported_version`, and `binding_mismatch`. Lifecycle operations can also return `callback_failed` or `busy`. Diagnostic entries include position, layer, expected node, and, where available, found node and expected face.

### Lifecycle, protection and persistence

- **Unformed.** The controller exists with a placement identity. The wrench's right-click action validates the full footprint and the initiating player's access, including required air. Formation assigns a persistent instance ID and writes bindings. An occupied reservation blocks formation even if its owner is currently damaged or unloaded.
- **Formed.** The controller and ports can operate while their bindings and map data are available. Removing a member or filling required air invalidates the structure through node callbacks. Administrative tools that bypass callbacks should call `notify_node_changed`. The round-robin fallback checks up to four instances per quarter second, so latency depends on the number of registered structures and server step time.
- **Invalid.** Timers and port transfers stop, with inventories, FE and progress retained. Repair the pattern and right-click the controller with the wrench to rebind it. Repair advances the generation and resets the time baseline. Definition version changes require unforming and rebuilding.
- **Suspended.** Unavailable data or an inactive controller mapblock pauses operation. Ownership remains reserved. Automatic recovery verifies loaded nodes and bindings, accounts eligible time, then resumes. Explicit formation can load existing map data. Neither routine routing nor recovery generates terrain.
- **Manual unforming.** Sneak plus wrench right-click checks protection across the saved footprint and releases it. Loaded member bindings clear immediately. Recovery clears orphaned bindings as their mapblocks activate. A controller can be dismantled with a suitable tool after item inventories, FE and progress have been recovered. Machines with additional resource stores supply a `can_dismantle` check.

ModStorage holds `multiblock_next_id` and the JSON object `multiblock_structures`, keyed by instance ID. Records persist the controller position and placement UID, definition and version, owner, rotation, generation, state, reason, and complete checked-position footprint. Controller metadata mirrors the identity and state. Member metadata stores instance and controller references, role, port ID, and binding generation. Restart rebuilds the position index and treats previously formed records as suspended until live data is checked. LBMs assist recovery. Future custom casing nodes can opt into that cleanup with group `luantorio_multiblock_member = 1`.

Right-click a construction controller without the wrench to see the layer preview, expected items, orientation, installed counts, required air, and error locations. Wrench right-click reports formation or repair status. On a bound port, it reports the controller and port role. It rotates an unbound port. The construction view can rotate an unformed controller. Maintenance exposes authorized inventory retrieval and machine-supplied cancellation and recovery controls. Forms track each viewer independently and validate controller placement identity and permissions on submission. A formed controller may provide a separate machine UI.

### Lifecycle callbacks and offline processing

Each callback receives the controller position first. `on_form(pos, "formed")` runs after binding. `on_invalidate(pos, reason)`, `on_suspend(pos)`, and `on_unform(pos)` run after transfers and production have been disabled. `on_resume(pos, reason)` receives `"repaired"` after manual repair and `"reloaded"` after automatic recovery. Start the machine's node timer from `on_form` and `on_resume` as needed. Lifecycle callbacks run before the deferred network refresh. A failing activation or processing callback disables the structure.

`on_catch_up(pos, seconds, context)` runs after automatic verification and before endpoints and regular timers activate. `seconds` is capped by `max_catch_up` (default 86,400, highest supported 604,800). The context contains `elapsed`, `skipped`, and `generation`. The accounted timestamp advances before the callback to avoid reusing the interval during the same saved history. An invalid or manually unformed structure accrues no eligible time, and a missing or backwards timestamp yields no catch-up. The machine must use its recorded recipe and progress, consume real local inputs and stored energy or fuel, respect output capacity, and retain any unfinished work correctly. Network supply, deliveries and power cannot be reconstructed historically. Luanti saves map data and ModStorage separately, so a crash can lose or replay persisted work across a partial save.

Optional hooks include `accept_item(pos, port, stack)`, `on_inventory_changed(pos, list)`, `on_energy_received(pos, amount)`, `on_energy_drawn(pos, amount)`, `open_ui(pos, player)`, `can_dismantle(pos, player)`, `describe_resources(pos, player)`, `cancel_work(pos, player)`, and `recover_resources(pos, player)`. The last three may return translated maintenance text. Keep callbacks bounded and let the framework manage structure transitions.

### Logistics and crafting

Item ports route to the named controller inventory. A machine may use distinct input lists and accept different items at each port. Direct ItemStack transfers preserve wear and metadata. The existing conveyor and storage name/count path transfers plain stacks and leaves customized output stacks in the controller. Automatic transfers keep the existing logistics protection behavior.

LV and MV ports use one outward face for cable adjacency and resolve FE at the controller. The pattern declares each port's tier, role and relative face. The controller configuration supplies the shared capacity and the transfer limit for each role. Formation, repair, suspension, invalidation, and unforming refresh both affected networks when two ports are present. Single-block devices continue to use their static endpoint definitions.

| Output | Ingredients and shaped arrangement |
| --- | --- |
| 1 Refractory Bricks (`luantorio:refractory_bricks`) | Four Refractory Brick items in a square. |
| 1 Refractory Casing (`luantorio:refractory_casing`) | Iron Ingot, Stamped Refractory Casing, Iron Ingot in one row. |
| 2 Industrial Casings (`luantorio:industrial_casing`) | Iron Gear centered in a cross of four Iron Ingots. Iron uses `default:steel_ingot`. |
| 2 Reinforced Casings (`luantorio:reinforced_casing`) | Two Reinforced Plates above two industrial Steel Ingots (`luantorio:steel_ingot`). |
| 1 Item Input Port (`luantorio:item_input_port`) | Iron Gear left of Industrial Casing. |
| 1 Item Output Port (`luantorio:item_output_port`) | Industrial Casing left of Iron Gear. |
| 1 LV Energy Port (`luantorio:energy_port_lv`) | Industrial Casing left of LV Copper Cable. |
| 1 MV Energy Port (`luantorio:energy_port_mv`) | Reinforced Casing between two Electrum Wires. |

Fluid input and output ports each use one Industrial Casing and one Brass Tube in distinct layouts. The fluid scheduler resolves a live binding for the facing endpoint and uses the controller's `tank_id` and role. See the fluid infrastructure section for examples. Industrial Glass and Ventilated Casing can be registered as future casing nodes.

### Example controller registration

This example shows a hypothetical assembler controller. Register the node and pattern as part of the future machine mod. Implement processing and resource recovery in that mod. For production, call the same resource-bounded routine from the node timer and catch-up callback, and recheck structural eligibility before any live batch commits.

```lua
local mb = luantorio.multiblock
local S = core.get_translator("example")
local controller = "example:assembler_controller"

core.register_node(controller, {
    description = S("Example Assembler Controller"),
    tiles = {"luantorio_industrial_casing.png"},
    paramtype2 = "facedir",
    groups = {cracky = 2},
    on_construct = function(pos)
        local inv = core.get_meta(pos):get_inventory()
        inv:set_size("src", 4)
        inv:set_size("dst", 4)
    end,
    on_timer = function(pos)
        -- Implement a bounded live batch and return true to continue.
        return false
    end,
})

local function start(pos)
    core.get_node_timer(pos):start(1)
end

mb.register_structure({
    id = "example:assembler",
    version = 1,
    description = S("Example Assembler"),
    controller = controller,
    layers = {{"ICO", "#.E"}},
    symbols = {
        ["#"] = {role = "casing", node = "luantorio:industrial_casing"},
        I = {role = "item_input", node = "luantorio:item_input_port",
            port_id = "feed", inventory = "src", face = "left"},
        O = {role = "item_output", node = "luantorio:item_output_port",
            port_id = "product", inventory = "dst", face = "right"},
        E = {role = "energy_input", node = "luantorio:energy_port_lv",
            port_id = "power", tier = 1, face = "back"},
    },
    energy = {capacity = 1000, max_input = 40, max_output = 0},
    max_catch_up = 3600,
    callbacks = {
        on_form = start,
        on_resume = start,
        on_catch_up = function(pos, seconds, context)
            -- Implement bounded production using persisted local inputs and FE.
        end,
    },
})
```

### Formed member variants

A structure may declare `formed_variants`, a list of position-specific visual mappings. Each entry supplies `offset` relative to the controller, `base_node` from that position's allowed construction nodes, and a unique registered `formed_node`. An optional `rotation_offset` in 0–3 is added modulo four to the structure facedir for the visual. Ports keep their declared outward face independently of the visual facedir. A controller entry uses the construction controller as its base with zero rotation adjustment and may supply `active_node` for `set_active(pos, true)`. A formed controller declaration replaces the previous `active_controller` and `controller_variants` mechanism for that controller. Existing structures continue to use their old declarations and appearances.

Casings, controllers, item and fluid input and output ports, and LV and MV energy ports can all be mapped. Register every visual node with `paramtype2 = "facedir"`. Give each occupied cell an appropriate selection and collision box. Use a distinct hidden node registration for each mapping, including alternatives at the same offset. Registrations can share the same mesh asset. The API inherits construction tool and capability groups, rejects normal placement and independent rotation, supplies the construction item drop, and wires controller processing and inventory callbacks to the visual controller. `mb.base_node(name)` returns the construction node name or the input name for an ordinary node. Storage and conveyor routing, fluid and energy adapters, the wrench and cable visuals still resolve live ports. Canonicalizing a name conveys no transfer permission.

For example, this structure has a controller and one visually transformed casing. A controller and a port can use the same declaration format when their roles are declared in the pattern.

```lua
local mb = luantorio.multiblock
local controller = "example:visual_controller"
local base = "luantorio:industrial_casing"
local visual = "example:formed_service_bay"
core.register_node(controller, {
    description = "Service Bay Controller",
    tiles = {"luantorio_industrial_casing.png"},
    groups = {cracky = 2},
    paramtype2 = "facedir",
})
local low = {type = "fixed", fixed = {-0.5, -0.5, -0.5, 0.5, -0.15, 0.5}}
core.register_node(visual, {
    drawtype = "nodebox",
    node_box = low,
    collision_box = low,
    selection_box = low,
    tiles = {"luantorio_industrial_casing.png"},
    paramtype = "light",
    paramtype2 = "facedir",
})
mb.register_structure({
    id = "example_service_bay", version = 1, description = "Service Bay",
    controller = controller,
    layers = {{"BC"}},
    symbols = {B = {role = "casing", node = base}},
    formed_variants = {
        {offset = vector.new(-1, 0, 0), base_node = base, formed_node = visual},
    },
})
```

Formation reserves the footprint and assigns stopped bindings before any appearance swaps. Each swap keeps metadata, records the original node and param2, and writes a token with the controller position, placement UID, instance, generation, definition, version and rotation. Validation pairs that token with the existing controller or member binding at the declared offset. A fresh structure requires construction nodes. A suspended instance may reconcile a mixture of matching formed nodes and original nodes with intact bindings. Both the preflight and final checks run before activation. A failed swap keeps endpoints stopped and attempts guarded restoration of already changed cells. Only the controller changes between idle and active during ordinary production.

Damage stops the machine and all ports before restoration. Its footprint remains reserved until released or repaired. Unforming releases the reservation and retains the controller's resources. Restoration checks a surviving node's declaration, identity, binding, rotation and current owner before restoring its exact original node and param2. It leaves missing or replacement nodes in place. Luanti's rotated collision boxes and the bounds of nearby physical objects are used to reject expansions that would trap them. The object search has a 16-node origin margin, which covers standard players and mobs. Mods with physical AABBs extending beyond that margin should keep their objects outside the construction footprint during release. Collision-blocked cells use a fair retry queue of up to eight checks per quarter second. Unloaded cells wait for mapblock activation.

The saved member token and underlying binding are the durable restoration record, including for a released structure whose mapblock was unavailable. The load-time recovery uses them to restore an orphaned variant, and the same checks prevent replacing a newer binding. A formed node without consistent recovery data remains nonfunctional and logs its location for inspection. Luanti saves nodes and ModStorage separately. If a partial write lost the binding or a construction block, recovery may require repair or administrator inspection. It cannot safely infer missing provenance or recreate construction materials. See the [Luanti 5.18.1 Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md).

The MV Assembler uses the same per-cell mapping. Its active controller reuses the idle mesh with a lit panel and task light. Its work and resources remain at the controller, and its connectors share the declared outward faces.

## 13. Universal fluid infrastructure v1

The fluid registry starts with `water` (Water, also used for vanilla river water) and `creosote` (Creosote). Creosote works in industrial storage without a world liquid or bucket. The Coke Oven produces Creosote from Coal. Volumes are integers measured in liters.

### Storage, rates and devices

A pipe segment owns its fluid in one virtual record. An independent tank or machine buffer owns its fluid in node metadata. A multiblock controller owns its tanks. Pipe nodes, valves, and proxy ports carry topology or binding data. Each segment and each independent tank contains one fluid at a time.

| Device | Capacity | Maximum input or output | Operation |
| --- | ---: | --- | --- |
| Brass Pipe | 2 L per pipe | 4 L/s in each direction per segment | Up to 1024 mutually connected pipes, 2048 L total |
| Fluid Tank | 200 L | 2 L/s per direction | Rear input, front output, passive |
| LV Water Pump | 10 L Water | 2 L/s production, 2 L/s output | Rear world intake, front output, top LV, 10 FE/L produced |
| LV Fluid Pump | No fluid buffer | 4 L/s transfer | Rear to front, top LV, 5 FE/L transferred |
| Check Valve | No fluid buffer | 2 L/s transfer | Rear to front, passive |
| Fluid Valve | No fluid buffer | 2 L/s when open | Rear to front, passive, right-click to toggle |
| Fluid Input Port and Fluid Output Port | Controller-owned | 4 L/s per port | One external face and a named controller tank |
| Vanilla water bucket | 10 L | Manual | Both vanilla water bucket types empty into Water storage. Filling returns ordinary Water. |

Each pump has a 1000 FE buffer, a maximum intake of 40 FE/s, and a working limit of 20 FE/s. Pumps pay only for successful production or transfer. The Water Pump requires a directly adjacent ordinary or river water source and preserves it. Available energy can fill the internal buffer while the output is blocked. Buffered Water can drain after the source disappears. The Fluid Pump idles when both faces lead to the same segment. Valves and tanks separate segments in every operating state.

### Public Lua APIs

Storage functions are on `luantorio.fluids`. Node positions are Luanti vectors, IDs are stable strings, and amounts are integer liters. Read-only calls return copies.

| Call | Contract |
| --- | --- |
| `register_fluid(def)`, `get_fluid(id)` | Register or look up a fluid with `id`, translated `description`, `color`, `icon`, and optional `world_sources`. Duplicate IDs are rejected. |
| `register_storage(node_name, {tanks = {...}})` | Registers tank IDs with `capacity`, `max_input`, `max_output`, and optional fluid ID, set, or list `filter`. Rates are in L/s. |
| `get_tanks(pos)`, `get_tank(pos, tank_id)` | Return the tank map or one snapshot, including `state`, `fluid_id`, `amount`, `capacity`, and transfer limits. |
| `get_capacity(pos, tank_id)`, `get_amount(pos, tank_id)` | Read capacity or volume. Missing tanks return 0. |
| `get_free_space(pos, tank_id, fluid_id)`, `can_insert(pos, tank_id, fluid_id, amount)`, `can_extract(pos, tank_id, fluid_id, amount)` | Check compatibility, capacity and stored volume. Throughput is applied by the actual operation. |
| `ref(pos, tank_id)`, `fluid_network.ref(pos)` | Produce a placement-identity-bound node reference or revision-bound network reference. Always resolve each request from current topology. |
| `insert(pos, tank_id, fluid_id, amount, context?)`, `insert_ref(ref, fluid_id, amount, context?)` | Return the unaccepted remainder. Invalid quantities return the supplied value and `invalid_amount`. |
| `extract(pos, tank_id, fluid_id_or_nil, amount, context?)`, `extract_ref(ref, fluid_id_or_nil, amount, context?)` | Return actual liters and fluid ID, or `0, nil`. A nil ID requests the stored fluid. |
| `transfer(source_ref, target_ref, amount, context?)` | Return actual liters transferred. Rejects stale references, wrong roles, identical owners, invalid requests and incompatible fluids. |
| `register_endpoint(node_name, def)` | Supply `faces(pos, node)` for fluid-facing directions and `requests(pos, node)` for cycle intents. Optional fields are `validate(pos, node, production)` before commit and `max_transfer` for a device-wide L/s limit. Use `fluid_transfer.touch(pos)` on creation or reorientation and `forget(pos)` on removal. Give the node the `luantorio_fluid_endpoint` group for LBM reactivation. |

Omitting `context` uses normal automated budgets and active device checks. Trusted machine callbacks may pass `{kind = "internal"}` to produce or consume in their own tanks. Internal transfers are local to one node. Manual actions pass `{kind = "manual", player = ObjectRef}` and check distance and protection. Admin operations pass `{kind = "admin", player = ObjectRef}` and require the server privilege. Player-facing code must own amount selection and verify its current UI session and device identity.

The `luantorio.fluid_network` API provides `register_pipe(name, spec)`, `get_network(pos)`, `get_network_by_id(id)`, `get_members(id)`, `get_endpoints(id)`, `get_statistics(id)`, `ref(pos)`, and `can_connect(pos, other_pos)`. `neighbor(pos, direction)` returns a live pipe reference through a compatible face. Pipe definitions supply `capacity`, `max_input`, `max_output`, optional `family` for visuals, optional `connects(pos, direction, node)`, and optional `update_visual(pos, node)`.

`preflight(pos, proposed_node)` returns `ok, reason` and may read existing mapblocks. A player placement handler checks protection at the actual build position and then preflights before consuming the item. `rebuild(pos)` can load existing data and persist topology. It returns a network snapshot when the position belongs to the result, a failure reason on rejection, and liters intentionally lost on a successful removal. `notify_node_changed(pos)` immediately blocks known affected records and queues a rebuild. `refresh_endpoint(pos)` refreshes neighboring visual connections and endpoint caches. Other lookups use loaded data. Automation that moves resources between owners should use `transfer` so both balances are checked together.

### Topology, scheduling and conservation

Six orthogonal pipe faces connect only when mutually compatible. Brass supports all six faces. Connected visuals use hidden variants for straight, corner, vertical, capped and junction geometry. Explicit discovery loads existing blocks and treats unknown positions as unavailable. Previously validated remote pipe sections can remain unobserved between rebuilds. Loaded endpoints at opposite ends can use the same persistent segment. Devices participate only while active.

Placement checks fluid compatibility and the 1024-node ceiling before committing. Expansion increases capacity. Merges count each former record once. Splits distribute each former record separately using its original capacity and the capacities represented by its surviving nodes. The removed capacity has its own share. Integer remainders go to the largest fractions, with world-position order deciding ties and the removed share last. Pipe removal discards only that assigned share. Filling a bucket, explicit fluid production or consumption, administrative changes, and confirmed disposal are the other authorized volume changes.

The scheduler runs at 0.5-second intervals. It takes source quantity and destination free-space snapshots, requests transfers from eligible endpoints, and shares direction budgets across every physical endpoint of the same network or controller tank. The allocator computes proportional fractional entitlements under source and destination constraints. A priority queue allocates single liters, debits every relevant budget, and reorders by bounded accumulated credit with deterministic rotating ties. The first grant selects a compatible fluid for an empty target. Credit is retired when an intent disappears. Source volume and free space already reserved at cycle start govern outgoing and incoming movement. Newly received fluid and released space become available next cycle. Each commit rechecks live references and is synchronous. Pump energy is debited per actual liter. When server steps are long, at most one fluid cycle runs per step. Excess whole cycles are skipped.

Pipe records are stored together in versioned ModStorage under `fluid_networks`. Pipes carry revisioned hints. Topology changes checkpoint immediately, and dirty network amounts checkpoint every five seconds and at normal shutdown. Tanks use controller or device metadata with a persistent placement identity. Startup reconstructs the position index and validates a segment before activating it. Overlaps, unknown volumes or types, missing saved members, and irreconcilable revisions block transfers until reconciled. The background audit examines up to 32 indexed positions per quarter second and Lua tools should call `notify_node_changed` after bulk edits. Detection of edits bypassing callbacks depends on map availability and the audit rotation.

To recover an externally connected incompatible or oversized component, remove the offending links and rebuild the affected positions. Very large external edits can extend beyond one bounded topology pass. Send notifications for the edited area so each affected segment can be blocked and inspected, then restore segments within the 1024-pipe limit. For a saved member missing after a crash, restore the matching pipe at that position and rebuild. For malformed or incompatible storage records, stop the server, back up the world, and recover the matching map and ModStorage backup. Luanti saves those stores independently, so a crash can lose, replay or partially save transfers. Plan offline production only from locally persisted machine resources. Historical transport is excluded. The built-in Water Pump skips uncertain offline production because its intake source history is unavailable.

### Recipes and player interactions

| Output | Ingredients |
| --- | --- |
| 4 Brass Pipe (`luantorio:brass_pipe`) | 2 Brass Tubes, 1 Iron Ingot |
| 1 Fluid Tank (`luantorio:fluid_tank`) | 1 Industrial Casing, 2 Brass Tubes, 4 Iron Ingots, 1 Glass |
| 1 LV Water Pump (`luantorio:water_pump_lv`) | 1 Industrial Casing, 1 Steel Impeller, 1 Steel Shaft, 2 Brass Tubes, 1 Induction Coil, 1 Brass Bushing, 1 LV Copper Cable |
| 1 LV Fluid Pump (`luantorio:fluid_pump_lv`) | 1 Industrial Casing, 1 Steel Impeller, 1 Steel Shaft, 3 Brass Tubes, 1 Induction Coil, 1 Brass Bushing, 1 LV Copper Cable |
| 1 Check Valve (`luantorio:check_valve`) | 1 Brass Tube, 1 Brass Bushing, 1 Iron Gear |
| 1 Fluid Valve (`luantorio:fluid_valve`) | 1 Check Valve, 1 Brass Bushing, 1 Iron Ingot |
| 1 Fluid Input Port (`luantorio:fluid_input_port`) | Brass Tube left of Industrial Casing |
| 1 Fluid Output Port (`luantorio:fluid_output_port`) | Industrial Casing left of Brass Tube |

Right-click a Brass Pipe while holding another Brass Pipe to extend the network. An empty hand or a different item opens the inspector for volume, topology and actual rates from the most recent cycle. Tank and Water Pump forms show the internal buffer and offer compatible 10 L bucket recovery when Minetest Game's Bucket mod is installed. Discarding fluid requires a second action against the same current quantity and fluid. The multiblock maintenance form exposes all registered controller tanks and the same controls. Dismantling requires a suitable tool and empty fluid buffers. The Factory Wrench rotates a standalone device by 90°, or reverses a pump or valve with sneak-right-click. An unbound port can rotate. A bound port reports its controller and role.

The Fluid Tank shows its approximate fill on all four sides using eight filled levels and the registered fluid color. Empty tanks show unlit gauges. A single temporary overlay per filled tank updates after storage commits and is rebuilt from the stored volume when a mapblock activates. The tank form shows exact liters. [In-world Fluid Tank gauges](screenshots/fluid-tank-gauge.jpg).

### Extension examples

The examples use the extension's own node names and translated descriptions. Pipe and endpoint registrations run during mod loading.

```lua
local f, n, t = luantorio.fluids, luantorio.fluid_network, luantorio.fluid_transfer
local mb = luantorio.multiblock
local S = core.get_translator("example")

f.register_fluid({
    id = "example:coolant", description = S("Coolant"),
    color = "#3D9C85", icon = "example_coolant.png",
})

local tube = "example:service_pipe"
core.register_node(tube, {
    description = S("Service Pipe"), tiles = {"example_pipe.png"},
    paramtype2 = "facedir",
    groups = {cracky = 2, luantorio_fluid_pipe = 1},
    on_construct = n.notify_node_changed, on_destruct = n.notify_node_changed,
    on_place = function(stack, player, pointed)
        if not player or pointed.type ~= "node" then return stack end
        local under = core.get_node(pointed.under)
        local buildable = core.registered_nodes[under.name].buildable_to
        local pos = buildable and pointed.under or pointed.above
        local rotation = 0
        if core.is_protected(pos, player:get_player_name()) then return stack end
        if not n.preflight(pos, {name = tube, param2 = rotation}) then return stack end
        local updated, placed = core.item_place_node(stack, player, pointed, rotation)
        if placed then n.rebuild(placed) end
        return updated
    end,
})
n.register_pipe(tube, {
    capacity = 4, max_input = 2, max_output = 2,
    connects = function(_, dir, node)
        return vector.equals(dir, f.face(node, "front")) or vector.equals(dir, f.face(node, "back"))
    end,
})

local relay = "example:coolant_relay"
core.register_node(relay, {
    description = S("Coolant Relay"), tiles = {"example_relay.png"},
    paramtype2 = "facedir",
    groups = {cracky = 2, luantorio_fluid_endpoint = 1},
    on_construct = t.touch, on_destruct = t.forget,
})
f.register_endpoint(relay, {
    faces = function(_, node) return {f.face(node, "back"), f.face(node, "front")} end,
    requests = function(pos, node)
        return {{
            source = n.neighbor(pos, f.face(node, "back")),
            target = n.neighbor(pos, f.face(node, "front")),
            limit = 1,
        }}
    end,
})

local controller = "example:controller"
core.register_node(controller, {
    description = S("Example Controller"), tiles = {"luantorio_industrial_casing.png"},
    paramtype2 = "facedir", groups = {cracky = 2},
})
f.register_storage(controller, {tanks = {
    water = {capacity = 100, max_input = 4, max_output = 0, filter = "water"},
    waste = {capacity = 50, max_input = 0, max_output = 4, filter = "example:coolant"},
}})

local own = {kind = "internal"}
local function run_local(pos, jobs)
    local batches = math.min(jobs, f.get_amount(pos, "water"),
        f.get_free_space(pos, "waste", "example:coolant"))
    if batches == 0 then return end
    -- A real recipe must also check and consume its local ingredients and stored energy.
    local used = f.extract(pos, "water", "water", batches, own)
    f.insert(pos, "waste", "example:coolant", used, own)
end

mb.register_structure({
    id = "example:cooling_machine", version = 1, description = S("Example Cooling Machine"),
    controller = controller,
    layers = {{"ICO", "###"}},
    symbols = {
        I = {node = "luantorio:fluid_input_port", role = "fluid_input",
            port_id = "feed", tank_id = "water", face = "left", max_transfer = 4},
        O = {node = "luantorio:fluid_output_port", role = "fluid_output",
            port_id = "waste", tank_id = "waste", face = "right", max_transfer = 4},
        ["#"] = {role = "casing", node = "luantorio:industrial_casing"},
    },
    max_catch_up = 3600,
    callbacks = {on_catch_up = function(pos, seconds) run_local(pos, math.floor(seconds / 10)) end},
})
```

### Implementation files

- Fluid registry and storage in `api_fluids.lua`, topology and persistence in `api_fluid_network.lua`, scheduling in `api_fluid_transfer.lua`, and forms and containers in `api_fluid_ui.lua`.
- Brass Pipe and connection variants in `fluid_pipe.lua`. Tanks, valves and pumps in `fluid_devices.lua`, with the in-world tank overlay in `fluid_tank_gauge.lua`. Fluid ports and maintenance in `multiblock_ports.lua`, `api_multiblock.lua` and `api_multiblock_ui.lua`.
- Wrench actions, crafting and lifecycle wiring in `wrench.lua`, `crafts.lua`, `init.lua` and `mod.conf`. English and Russian strings in `locale/luantorio.en.po` and `locale/luantorio.ru.po`. Persistent workspace rules in `AGENTS.md`.
- In `textures/`, the added files have the `luantorio_` prefix and the `.png` suffix. The names are `brass_pipe`, `check_valve`, `fluid_connector_input`, `fluid_connector_output`, `fluid_creosote`, `fluid_input_port`, `fluid_output_port`, `fluid_power_top`, `fluid_pump_lv`, `fluid_tank`, `fluid_valve`, `fluid_valve_closed`, `fluid_water`, and `water_pump_lv`.

## 14. Multiblock Coke Oven

The Coke Oven provides the survival route for Coal Coke and Creosote. One batch takes 12 processing seconds and consumes one Coal Lump to produce one Coal Coke and 1 L of Creosote. Production requires 0 FE and uses Coal as its sole ingredient. Continuous operation can produce five batches per minute or 300 per hour, provided both outputs can drain. A standalone oven can complete up to 50 batches from an initially empty Creosote tank.

### Controller crafting and structure

Craft `luantorio:coke_oven_controller` in the standard grid. `luantorio:coke_oven_controller_active` is the hidden working variant. Both use the same controller metadata, placement identity, inventories, tank and multiblock bindings. The active variant drops the ordinary controller.

| Row | Left | Center | Right |
| --- | --- | --- | --- |
| Top | Refractory Brick | Iron Ingot | Refractory Brick |
| Middle | Iron Gear | Refractory Casing | Iron Plate |
| Bottom | Empty | Iron Ingot | Empty |

Iron Ingot is `default:steel_ingot`. The construction and crafting recipes use existing Iron, refractory blocks and starter components. Refractory Casing uses the Constructor's Stamped Refractory Casing. Creosote drainage uses Brass Pipe and can feed a passive Fluid Tank built before industrial Steel.

The exact structure definition uses the universal multiblock API. Layers run from bottom to top and each row runs left to right, with the rows listed front to back. The controller anchors rotation at the center of the front face.

```lua
{
    id = "coke_oven",
    version = 1,
    controller = "luantorio:coke_oven_controller",
    active_controller = "luantorio:coke_oven_controller_active",
    layers = {
        {"BBB", "BBB", "BBB"},
        {"ICO", "#.#", "#F#"},
        {"BBB", "B#B", "BBB"},
    },
    symbols = {
        B = {node = "luantorio:refractory_bricks", role = "casing"},
        ["#"] = {node = "luantorio:refractory_casing", role = "casing"},
        I = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "coal_input", inventory = "src", face = "left"},
        O = {node = "luantorio:item_output_port", role = "item_output",
            port_id = "coke_output", inventory = "dst", face = "right"},
        F = {node = "luantorio:fluid_output_port", role = "fluid_output",
            port_id = "creosote_output", tank_id = "creosote", face = "back", max_transfer = 4},
    },
    max_catch_up = 86400,
}
```

The footprint reserves 26 physical blocks and one air cell, including 17 Refractory Bricks blocks, five Refractory Casings, three ports and one controller. The coal input is one node left of the controller and faces left. The coke output is one node to the right and faces right. The Creosote port is two nodes behind the controller and faces back. Rotation applies to the whole pattern and each port's external face.

The three ports use partial `formed_variants` mappings. `luantorio:coke_oven_formed_coal_input`, `luantorio:coke_oven_formed_coke_output` and `luantorio:coke_oven_formed_creosote_output` retain full-cube selection and collision and carry the original item and fluid connector pixels over Refractory Casing. Each mapping turns its connector toward its declared outward face. The shared bindings continue to resolve transfers to the original port roles and the controller's resources. Unforming restores the original universal port nodes and their saved orientations. The other oven blocks and the idle and active controller retain their existing visuals.

### Recipes and processing

`luantorio.recipes.register_coking(def)` accepts a stable, unique `id`, a translated `label`, one registered `input`, positive `input_count`, an `output` ItemStack string, `fluid_output = {fluid_id = "creosote", amount = N}`, and finite positive `time` in seconds. Quantities must fit the oven's single slots and 50 L tank. Set `allow_custom_input = true` only for a recipe that explicitly consumes stacks with wear or metadata. The registry rejects multiple recipes for the same ingredient. `get_coking(id)` and `get_coking_for_input(item_name)` return a copy or `nil`. `recipes.coking` lists recipe snapshots. Extensions register after Luantorio and their recipe items have loaded.

The approved `coal_coking` recipe selects itself from the Coal Lump in the one-slot `src` list. The one-slot `dst` list accepts completed Coke. The Creosote tank is filtered to `creosote`, has 50 L capacity, 0 L/s network input and up to 4 L/s passive output. Conveyor access routes through the declared port binding and preserves the existing plain-stack rules. Brass Pipe can take Creosote directly from the port into its shared segment budget, and a passive Fluid Tank can accept the fluid downstream.

The controller owns the enabled flag, recipe ID and signature, unfinished eligible time, both inventories and the tank. The one-second timer runs while a batch can proceed. It rechecks current structure identity and both outputs before completion. A synchronous commit verifies the exact Creosote insertion and both inventory changes, and rolls back from captured values if a write fails. The multiblock wrapper invalidates the controller when commit fails. No Coal is consumed until a complete batch commits.

A full item slot or Creosote tank preserves compatible work until room opens. Disabling, structural damage, suspension and manual unforming also preserve compatible work. Removing the required ingredient or switching to a different ingredient resets its work. A changed or removed recipe signature blocks existing unfinished work until it is cancelled. Cancellation clears progress and leaves all resource balances intact. Completed outputs can drain while production is disabled. A delayed live tick counts one processing second. Catch-up is handled separately by the multiblock API.

### Lifecycle, interface and effects

Use the Factory Wrench to form, repair or unform using the universal controls. A damaged oven needs manual repair and reactivation. The construction form is generated from the pattern. The formed oven shows its selected recipe, progress, both inventory slots, exact Creosote amount, and enable and cancel controls. Independent viewer sessions validate placement identity, structure generation and permission on actions. Both interfaces are available in English and Russian.

Maintenance can retrieve stored items, inspect progress and use confirmed Creosote disposal. To recover Creosote as a resource, repair or form the oven and drain it through its output port. Empty inventories and tank and cancel unfinished work before dismantling a released controller.

The working controller gains a small amber-lit window and light level 4. One quiet positional loop reuses the Forge heating sound while live processing is active. The oven emits one short-lived smoke particle per three live ticks from the rotated roof center. State changes stop the loop and stop spawning particles.

### Fuel and offline balance

In the installed Minetest Game configuration, Coal Lump burns for 40 seconds and Coal Coke for 30 seconds. At the existing Solid-Fuel Generator's 40 FE/s, these correspond to 1600 FE and 1200 FE per full burn. The conversion supplies Creosote and metallurgical feedstock while retaining the approved fuel duration.

On mapblock or server recovery, the validated multiblock callback receives up to 86,400 eligible seconds. It computes the minimum of elapsed work, stored ingredients, compatible item space and available Creosote capacity, then commits the batches through the same resource path as live work. Fractional time is retained only while another batch can proceed. Damaged, disabled and manually released intervals receive zero credit. Catch-up uses local resources and leaves transport and working effects to live operation. Map data and ModStorage checkpoints are separate, so a crash can still interrupt an otherwise synchronous logical batch save.

The Advanced Alloy Furnace consumes the existing `luantorio:coal_coke` item through normal item logistics. At five Coke per minute, one oven supplies the four-Iron-per-Coke Steel recipe at up to 20 Steel Ingots per minute if the furnace can keep up.

### Implementation files

The machine and its production form are implemented in `coke_oven.lua` and `coke_oven_ui.lua`. The update extends `api_recipes.lua`, `api_machine_ui.lua`, `api_fluid_ui.lua`, `api_multiblock.lua` and `api_multiblock_ui.lua`, registers the controller craft in `crafts.lua`, and loads both oven files through `init.lua`. The original front, active front and smoke textures are `textures/luantorio_coke_oven_front.png`, `textures/luantorio_coke_oven_front_active.png`, and `textures/luantorio_coke_oven_smoke.png`. Both gettext catalogs and `AGENTS.md` include the new machine.

Task 09.4 used the `$luantorio-multiblock-modeler` skill in Repair mode for these ports. `tools/generate_coke_oven_ports.py` derives the three formed face textures from the universal port textures, Industrial Casing and Refractory Casing. Run the script with `--check` to verify the installed textures.

## 15. Advanced Alloy Furnace

The Advanced Alloy Furnace produces Steel, Brass, Electrum, Solder and vanilla Bronze Ingots. The controller, its support blocks and its ports use Iron, refractory materials, LV Copper Cable and Constructor components available before industrial alloy production. Steel uses Coal Coke from the Coke Oven. Steel Shafts, Impellers and other Steel components then become available through the existing Constructor recipes.

### Controller crafting and structure

Craft `luantorio:alloy_furnace_controller` in the standard grid. The hidden `luantorio:alloy_furnace_controller_formed` and `luantorio:alloy_furnace_controller_active` share the same controller mesh, collision and selection boxes. Both drop the ordinary controller and preserve its facing, metadata, inventories, FE and bindings.

| Row | Left | Center | Right |
| --- | --- | --- | --- |
| Top | Refractory Brick | LV Copper Cable | Refractory Brick |
| Middle | Iron Plate | Refractory Casing | Iron Plate |
| Bottom | Induction Coil | Iron Gear | Induction Coil |

The 3×2×2 pattern reserves all 12 positions. The foundation and rear wall use seven Refractory Casings. The controller anchors the upper front row and has two item inputs to the left, an output to the right, and one LV port facing back.

```lua
{
    id = "alloy_furnace",
    version = 1,
    controller = "luantorio:alloy_furnace_controller",
    formed_variants = geometry.formed_variants,
    layers = {{"###", "###"}, {"ICO", "J#E"}},
    symbols = {
        ["#"] = {node = "luantorio:refractory_casing", role = "casing"},
        I = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "input_a", inventory = "src_a", face = "left"},
        J = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "input_b", inventory = "src_b", face = "left"},
        O = {node = "luantorio:item_output_port", role = "item_output",
            port_id = "output", inventory = "dst", face = "right"},
        E = {node = "luantorio:energy_port_lv", role = "energy_input",
            port_id = "power", tier = 1, face = "back"},
    },
    energy = {capacity = 4000, max_input = 160, max_output = 0},
    max_catch_up = 86400,
}
```

At rotation zero, the offsets of A, B, outlet and LV port relative to the controller are respectively `(-1,0,0)`, `(-1,0,1)`, `(1,0,0)`, and `(1,0,1)`. The multiblock API rotates member positions and external faces together. Only the LV port's outward face can charge the controller. An intact formed oven can charge while idle, disabled or blocked.

The 12 formed variants cover all physical cells, including the controller. The refractory foundation supports an induction crucible, two differently shaped loading mechanisms, a casting tray and a rear LV cabinet. The bound port faces follow the declaration independently of the models. Damage and manual release use the shared collision-safe restoration to return the recorded construction nodes and facedirs.

### Ingredient equivalence and recipes

Each input is a separate single-stack inventory. Accepted forms are interchangeable for the recipe but stay distinct ItemStacks. One ingot and one corresponding dust represent one unit of metal. All listed dusts have an existing one-to-one smelting result.

| Metal | Ingot ID | Dust ID |
| --- | --- | --- |
| Iron | `default:steel_ingot` | `luantorio:iron_dust` |
| Copper | `default:copper_ingot` | `luantorio:copper_dust` |
| Zinc | `luantorio:zinc_ingot` | `luantorio:zinc_dust` |
| Gold | `default:gold_ingot` | `luantorio:gold_dust` |
| Silver | `luantorio:silver_ingot` | `luantorio:silver_dust` |
| Tin | `default:tin_ingot` | `luantorio:tin_dust` |
| Lead | `luantorio:lead_ingot` | `luantorio:lead_dust` |

| Recipe | Input A | Input B | Full output | Batch cost | Full-power time |
| --- | --- | --- | --- | ---: | ---: |
| Steel | 4 Iron | 1 Coal Coke | 4 `luantorio:steel_ingot` | 960 FE | 12 s |
| Brass | 1 Copper | 1 Zinc | 2 `luantorio:brass_ingot` | 320 FE | 4 s |
| Electrum | 1 Gold | 1 Silver | 2 `luantorio:electrum_ingot` | 480 FE | 6 s |
| Solder | 1 Tin | 1 Lead | 2 `luantorio:solder_ingot` | 320 FE | 4 s |
| Bronze | 8 Copper | 1 Tin | 9 `default:bronze_ingot` | 1440 FE | 18 s |

Bronze uses the installed vanilla ingot recipe's 8:1 ratio and nine-ingot yield. Its cost is 160 FE per ingot, matching Brass and Solder. The vanilla crafting-grid recipe and the existing Brass Blend crafting and smelting route remain available. The four Tier 2 recipes have 14 combinations of ingredient forms. Bronze adds four.

`luantorio.recipes.register_alloying(def)` registers a recipe with a unique ID, translated label, `input_a` and `input_b` specifications, ItemStack output and positive integer `energy`. Each ingredient specification supplies a nonempty array of registered `items` and a single positive integer `count`. Every alternative must fit that count in one slot. `get_alloying(id)` returns a copy or `nil`. `recipes.alloying` enumerates display snapshots in registration order. Extensions register after their items and Luantorio have loaded. For example, the actual Brass entry is equivalent to the following definition.

```lua
luantorio.recipes.register_alloying({
    id = "brass",
    label = S("Brass Ingot"),
    input_a = {items = {"default:copper_ingot", "luantorio:copper_dust"}, count = 1},
    input_b = {items = {"luantorio:zinc_ingot", "luantorio:zinc_dust"}, count = 1},
    output = "luantorio:brass_ingot 2",
    energy = 320,
})
```

### Production, lifecycle and recovery

The controller owns `src_a`, `src_b` and `dst`, each with one slot, plus the 4000 FE buffer, recipe selection and work. The universal item adapter passes the validated port's `inventory` to `accept_item(pos, port, stack)`. The furnace matches that list against the corresponding recipe ingredient. This keeps roles fixed for manual and automated delivery. An occupied input refuses the other item form until the slot can accept it. Customized stacks require manual recovery.

A controller starts with Steel selected. The player can select another recipe after clearing unfinished work and ensuring both occupied inputs are compatible with the new recipe. Completed output stays in place. The progress key records the actual A and B identities along with a canonical signature of the recipe ID, sorted alternatives, counts, output and cost. It excludes labels. Changing ingredient form or reducing an input below the batch amount resets work. A recipe signature change requires explicit cancellation before work can resume. Cancellation and resets leave the unspent buffer and physical resources intact.

The one-second timer spends at most 80 FE from the controller buffer. For example, an eligible tick with 25 FE adds 25 FE of work and drains exactly 25 FE. In that tick an extension recipe may complete multiple small batches within the same 80 FE total. The budget stops at the last batch both inputs and the output slot can support. The commit reserves both source quantities, complete output and metadata writes, verifies every mutation, and restores the previous balances on failure. The multiblock wrapper invalidates the controller if a commit throws. Invested work pauses during output backpressure, insufficient power, disable and structural damage. A delayed live callback is limited to one tick's expenditure.

The validated `on_catch_up` callback uses the same commit path with `floor(eligible_seconds * 80)` as the time budget, capped at 86,400 seconds. New FE expenditure is the minimum of that budget, stored FE and local recipe capacity after accounting for previously invested work. Historical deliveries and output removal are excluded. For example, with 4,000 FE and enough Steel inputs and output space, catch-up produces four batches and retains 160 FE of compatible work on the fifth. With room for only four Steel Ingots, it completes one batch and leaves 3,040 FE unspent. Map data and ModStorage save independently, so a crash can still interrupt a logical commit.

Use the Factory Wrench for formation, manual repair and release. The generated construction screen shows both layers. The production screen uses the shared three-column catalog, per-viewer scroll and current recipe preview. Each ingredient icon lists all accepted forms in its tooltip. Drag items to either input or choose A or B as the destination for shift-clicking from player inventory. Shift-clicks from all three furnace slots return to the player inventory. Luanti's inventory ring sends a shift-click to one destination. The maintenance panel lets an authorized player recover items, cancel work or confirm discharge of the displayed FE from an unformed or damaged controller. Dismantling requires a released structure, empty inventories and buffer, cleared work and a suitable tool.

A working furnace switches its controller to the active atlas with an amber inspection window and status indicator. The controller keeps its light level of 5, its positional electric-smelter sound and its occasional short-lived sparks, which originate at the rotated inspection window. The light, sound and sparks follow live work. The universal LV endpoint limits charging to 160 FE/s while the machine spends up to 80 FE/s. Future MV integration should register a tier-specific physical endpoint through the same multiblock and energy APIs and keep the controller as the only resource owner.

### Implementation files

The changes add `alloy_furnace.lua`, `alloy_furnace_ui.lua`, `textures/luantorio_alloy_furnace_front.png` and `textures/luantorio_alloy_furnace_front_active.png`. They extend `api_recipes.lua`, `api_machine_ui.lua` and `api_multiblock_ui.lua` and update `crafts.lua`, `init.lua`, `locale/luantorio.en.po`, `locale/luantorio.ru.po` and `AGENTS.md`.

Task 09.4 used the `$luantorio-multiblock-modeler` skill in Redesign mode for the Furnace. The Multiblock Modeling Toolkit generates `alloy_furnace_geometry.lua`, 12 OBJ meshes, the idle and active atlases and `.modeler/alloy_furnace.json` from `tools/machine_models/alloy_furnace/manifest.json` and `model.py`. The Toolkit accepts `#` in the manifest to match the runtime casing symbol. Regenerate with `python -m tools.multiblock_modeler build alloy_furnace`.

### Manual transition to Tier 2 Task 09.4

Disable existing Alloy Furnaces and Coke Ovens, recover valuable items and drain any Creosote you want to keep. Unform each structure with the Factory Wrench on the previous version, then update and form the machines again. Rebuild from ordinary construction blocks if necessary. Automatic conversion of older formed structures is outside the supported transition. Newly formed structures resume normally after mapblock suspension and server restart.

## 16. Verification

Disposable Minetest Game worlds on Luanti 5.18.1 verified the generator-to-smelter power path, corner conveyor transfers into connected caches, preservation of customized stacks in Strongboxes, Brass and Warfare recipes, turret shot events, and Mobs Redo health bar heights. A separate 5.18.1 test verified manual and powered Iron Gear production, the Russian item name, and all nine equipment recipes that use Iron Gears.

Forge tests on Luanti 5.18.1 verified the vanilla crafting recipe, all nine migrated components, a powered Constructor, conveyor exclusion, fuel replacement and resumption, output backpressure, protection, wrench rotation, and catch-up after reactivation and restart. Server tests used two viewer sessions to verify independent scrolling. Client tests verified selection, shift-clicking, and scrolling during production. [Forge model](screenshots/forge-model.jpg), [English interface](screenshots/forge-interface-en.jpg), [Russian interface](screenshots/forge-interface-ru.jpg).

Constructor UI tests on Luanti 5.18.1 upgraded a saved node with 65 FE of unfinished work. Server tests verified independent viewer scroll positions, safe switching, partial power, output blockage, conveyor transfers, Warfare production, and mapblock catch-up. Client tests verified selection, scrolling, shift-clicking, and moving an item held across progress updates. [English Constructor interface](screenshots/constructor-interface-en.jpg), [Russian Constructor interface](screenshots/constructor-interface-ru.jpg).

Tier 2 tests on Luanti 5.18.1 compared the 31 renamed vanilla registrations with their original properties and crafting recipes and checked existing world inventory and tool wear. Tests verified every new Constructor batch and FE cost, refractory production in both furnaces, LV-powered starter production, automated Steel Shaft transfer, and Tier 2 work resuming after restart. A separate minimal game verified startup without the optional vanilla modules. The client verified the expanded catalog, scrolling during work, and recipe selection. [English Tier 2 catalog](screenshots/tier2-catalog-en.jpg), [Russian Tier 2 catalog](screenshots/tier2-catalog-ru.jpg).

Multiblock tests on Luanti 5.18.1 used temporary processors and generators in disposable worlds. Tests verified seven recipes, invalid definitions, all four orientations, overlap rejection, protection checks on required air, damage and manual repair, stale binding rejection, independent construction views, and maintenance access. Live belts transferred between Strongboxes and the item ports while preserving customized stacks. A live LV grid verified input and output buffers on controllers, correct facing, suspension of transfers after damage and unforming, and reconnection after repair.

The recovery tests simulated an unavailable member, deactivated actual mapblocks, and confirmed one-time capped catch-up using stored items and energy. After a server restart, formed, damaged, and manually released structures kept their correct states and resources. The existing Tier 2 suite passed again, including live Furnace, Forge, LV-powered Smelter and Constructor operation, and saved Constructor progress after restart. Both language catalogs passed validation, and all Lua files passed syntax checks. [Construction blocks](screenshots/multiblock-blocks.jpg), [English construction interface](screenshots/multiblock-construction-en.jpg), [Russian construction interface](screenshots/multiblock-construction-ru.jpg).

Fluid tests on Luanti 5.18.1 covered all eight device recipes, fluid filters, stale references, capacity, horizontal and vertical connections, mixed-fluid quarantine and repair, proportional split loss, and final-pipe removal. Live tests passed for equal and weighted allocation, incompatible producers, direct automation budgets, tank pipeline snapshots, endpoint transfer through a simulated unavailable intermediate pipe, top-only LV, Water Pump production and fluid discharge, Fluid Pump energy, valve control and reversal, and shared multiblock input and output limits.

Bucket tests passed for river-water normalization, full-inventory rejection, confirmation before disposal, and stale submissions. Restart tests restored virtual Water and Creosote volumes, verified controller tanks after unforming, and verified one-time machine-local catch-up constrained by actual tank contents and output space. A minimal game without the optional Bucket or Minetest Game modules booted successfully.

The scale fixture built 3-, 100- and 1024-pipe segments, rejected placement of a 1025th pipe without consuming it, and recovered from an externally oversized component. It built 11,367 pipes across 13 idle segments. On this run, topology reconstruction and serialization took about 2 ms for 3 pipes, 8 ms for 100 and 12–23 ms for 1024, depending on how many other segments were already present. The timings are local measurements, including topology serialization. The scheduler iterates endpoints and keeps the integrity audit bounded separately.

The Luanti client rendered the device models and network gauge and displayed the Fluid Tank labels in both languages. [Fluid devices](screenshots/fluid-devices.jpg), [Brass Pipe network](screenshots/fluid-network-en.jpg), [English Fluid Tank](screenshots/fluid-tank-en.jpg), [Russian Fluid Tank](screenshots/fluid-tank-ru.jpg).

Coke Oven tests on Luanti 5.18.1 verified the controller recipe, malformed coking recipes, all four orientations, required chamber air, protection, port orientation and binding, live 12-second batches, both output limits, cancellation and progress resets, disable and repair, retrieval, confirmed Creosote disposal and stale player sessions. An injected partial Creosote write restored all three resource balances and stopped processing. The effects fixture verified one loop while active, bounded roof smoke and cleanup on disable or damage. Furnace, Forge and Solid-Fuel Generator tests burned Coal Coke successfully, including a measured 1200 FE in the generator.

Two live ovens used the same Coal cache, Coke cache and passive Fluid Tank and delivered two Coke and 2 L Creosote in about 13.7 seconds including transfer time. Restart tests with controlled elapsed times verified up to 35 fluid-limited batches, exactly two batches with three seconds of retained partial progress, preservation of disabled and full-output states, and a single reconciliation on recovery. Existing fluid routing and restart tests passed, including pump FE, valves, tanks, buckets and shared fluid budgets. Item regressions passed for the Constructor interface and Warfare recipes, Crusher, Smelter, Tier 2 components, lift reversal by wrench, splitter and merger. Lua syntax and both catalogs passed validation.

[Working Coke Oven](screenshots/coke-oven.jpg), [English construction](screenshots/coke-construction-en.jpg), [Russian construction](screenshots/coke-construction-ru.jpg), [English production](screenshots/coke-production-en.jpg), [Russian production](screenshots/coke-production-ru.jpg).

Advanced Alloy Furnace tests on Luanti 5.18.1 passed all 18 ingredient-form combinations, exact batch FE, one-to-one smelting of all seven metal dusts, the unchanged vanilla Bronze and Brass Blend recipes, all four orientations, and the controller craft. The tests verified fixed port roles, incompatible and customized stack rejection, 25 FE partial progress, signature replacement, both progress and energy retention while blocked or disabled, and rollback of both ingredients, output and FE when an output write failed. A test source delivered exactly 80 FE per half-second grid tick and stopped charging at 4000 FE. An extension recipe made four 20 FE batches in one 80 FE work tick.

The live Coke-to-Steel fixture fed both furnace inputs by conveyor and delivered four Steel Ingots to a Strongbox in about 25.3 seconds including Coke Oven production and transport. Two Solid-Fuel Generators supplied the LV grid. A second fixture used the furnace's first Steel to produce a Shaft and Impeller in the Electric Constructor and verified the existing crafting recipes for both LV pumps. Restart tests with controlled elapsed times verified four Steel batches plus 160 FE of partial work, one batch plus 100 FE when recovering prior work, and one output-limited batch with 3040 FE remaining. Disabled catch-up left the entire buffer intact. Existing Constructor, Crusher, Smelter, Warfare recipes, lift reversal, splitter and merger checks passed.

[Original working Advanced Alloy Furnace](screenshots/alloy-furnace.jpg), [English construction](screenshots/alloy-construction-en.jpg), [Russian construction](screenshots/alloy-construction-ru.jpg), [English Bronze production](screenshots/alloy-production-en.jpg), [Russian Bronze production](screenshots/alloy-production-ru.jpg).

Tier 2 Task 09.4 compared the two machines' production and structure declarations with the baseline, exercised their new formed variants in all four rotations and restarted a disposable world containing newly formed working machines. The client verified the new models, port connections and collision-safe restoration. [Verification report](tests/tier2p9_4/README.md), [Thermal machines alongside the Industrial Sieve](screenshots/thermal-machines/industrial-thermal-machines-comparison.png).

### Tier 2 Task 06

The [Tier2p6](Tier2p6.md) verification used Luanti 5.18.1 and separate disposable Minetest Game worlds. The [fixture runner](tests/tier2p6/run.sh) exposes `lv`, `shared-owner`, `fault`, `transformer`, `restart`, and `scale` suites. Lua and shell syntax checks and both PO catalogs passed validation.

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
| Transformer structure | [Working transformer](screenshots/transformer.jpg) | |
| Operating view | [English](screenshots/transformer-operating-en.jpg) | [Russian](screenshots/transformer-operating-ru.jpg) |
| Construction view | [English](screenshots/transformer-construction-en.jpg) | [Russian](screenshots/transformer-construction-ru.jpg) |
| MV grid | [English](screenshots/transformer-mv-grid-en.jpg) | [Russian](screenshots/transformer-mv-grid-ru.jpg) |
| LV grid | [English](screenshots/transformer-lv-grid-en.jpg) | [Russian](screenshots/transformer-lv-grid-ru.jpg) |

Tier2p6 added `api_energy_ui.lua`, `transformer.lua`, `transformer_ui.lua`, and the gameplay fixture `tests/tier2p6/gameplay.lua`. It added five 32-pixel textures under `textures/` with the names `luantorio_cable_mv.png`, `luantorio_energy_port_mv.png`, `luantorio_transformer_front.png`, `luantorio_transformer_front_active.png`, and `luantorio_transformer_panel.png`, plus the nine screenshots above.

Tier2p6 updated `api_energy.lua`, `api_machine_ui.lua`, `api_multiblock.lua`, `api_multiblock_ui.lua`, `cable.lua`, `crafts.lua`, `init.lua`, `multiblock_ports.lua`, `solid_generator.lua`, both Luantorio PO catalogs, and `tests/tier2p6/init.lua` and `tests/tier2p6/run.sh`. The workspace rules and this architecture document record the new interfaces.

## 17. Coal Power Plant

The Coal Power Plant is the first industrial MV generator. Assemble it using existing Constructor components, early alloys and universal construction blocks. Its only obtainable new block is `luantorio:coal_power_plant_controller`. The structure ID is `coal_power_plant`, version 1. Its construction controller becomes `luantorio:coal_power_plant_controller_formed` when wrench-formed and `luantorio:coal_power_plant_controller_active` while generating.

### Controller recipe and structure

Craft one controller in the ordinary crafting grid.

| Left | Center | Right |
| --- | --- | --- |
| Reinforced Plate | Induction Coil | Reinforced Plate |
| Brass Bushing | Steel Shaft | Steel Impeller |
| Brass Tube | Stamped Refractory Casing | Brass Tube |

Each layer reads front to back. Stack the layers from foundation to upper equipment.

| Foundation | Main equipment | Upper equipment |
| --- | --- | --- |
| `SSS` | `ICT` | `BB.` |
| `SSS` | `BBT` | `BBT` |
| `SSS` | `WBE` | `H..` |

Use nine Industrial Casings (`S`), eight Refractory Casings (`B` and `H`), three Reinforced Casings (`T`), one controller (`C`), one Item Input Port (`I`), one Fluid Input Port (`W`) and one MV Energy Port (`E`). Reserve the three actual air positions marked `.`. The controller is the center of the front row of the middle layer. Its three ports follow the structure rotation.

| Port ID | Controller-local offset | Outward face | Resource |
| --- | --- | --- | --- |
| `coal_input` | `(-1, 0, 0)` | Left | `fuel` inventory |
| `water_input` | `(-1, 0, 2)` | Left | `water` tank |
| `power` | `(1, 0, 2)` | Back | MV output from shared controller FE |

The formed design has a metallic foundation, cylindrical boiler and combustion chamber, turbine and generator, decorative Brass pipes, chimney and three functional connectors. Every mesh lies inside its own node. The generated mapping in `coal_plant_geometry.lua` lists all 24 position-specific hidden nodes with the `luantorio:coal_power_plant_` prefix. The additional active controller shares the idle controller mesh, for 25 hidden registrations, 24 original OBJ files and 2,460 triangles across a formed plant. There are two 64×64 atlases, one 32×32 construction front, and one three-second turbine sound. The three textures together use about 8 KiB. There are zero permanent decorative entities and at most one generation timer per plant. The Multiblock Modeling Toolkit reproduces the meshes, UV atlases and nodeboxes from the plant manifest and Python model. The compatibility entry point remains `tools/generate_coal_plant_assets.py`. Its optional `--sound` flag reproduces the original turbine loop using FFmpeg.

### Fuel, Water and MV

The controller has one slot for ordinary Coal Lumps, a 100 L Water tank with 4 L/s automated intake, and a 16,000 FE buffer with 320 FE/s maximum MV delivery. No startup power is needed. The timer generates precisely 320 FE and consumes 1 L Water per successful one-second step. A Coal Lump supplies ten steps, or 3,200 FE. The plant loads Coal only when a step can run. When blocked or disabled it preserves the remaining loaded fuel entitlement. Stored energy delivery continues while generation is disabled and the MV port is live. An entirely full buffer supplies up to 50 seconds of 320 FE/s output.

Manual or automated Coal goes to the same slot. A compatible Brass Pipe can feed the input directly. Vanilla Water and River Water buckets both supply 10 L of normalized Water and return an empty bucket. Water can be withdrawn in batches of 10 L, returning an ordinary Water bucket. Bucket controls require Minetest Game's Bucket items. Manual exchanges require a held plain bucket, proximity, permission, and space for the result. The plant can start on one bucket and then power an LV Water Pump through an MV–LV Transformer. The pump can produce up to 2 L/s at 10 FE/L. The plant itself uses 1 L/s at full generation.

Generation captures the controller identity and all four resource balances before committing. It checks the Fluid API's exact extraction result, updates the Coal slot, FE and remaining fuel, and verifies the new state. A failed commit restores previous resource balances where possible. If restoration cannot be verified, the fault requires inspection and disables further generation. The timer executes at most one live generation step per callback. Intake, inventory changes, enablement and FE withdrawal wake eligible work without accruing blocked production time. The UI shows recent actual generation and Water use separately from delivered FE and automatic Water intake. Generation reporting uses a one-second sample in the existing half-second grid scheduler.

### Catch-up, effects and maintenance

This controller opts into the `clock = "game"` multiblock clock, so unavailable intervals use elapsed world game seconds. Catch-up is capped at 86,400 eligible game seconds. If `C` is available Coal, `R` loaded seconds, `W` liters, `E` stored FE and `T` eligible seconds, the commit runs for `N = min(T, R + 10*C, W, floor((16000-E)/320))`. It loads `ceil(max(0, N-R)/10)` new Coal, debits `N` Water and credits `320*N` FE. At most 50 steps fit in an empty buffer. Catch-up uses local stores and plays no effects. The normal timer drives the active panel, amber combustion grate, one positional loop and one short chimney puff every third successful step.

Right-click the controller for the operating or construction interface. Use the Factory Wrench to form and repair. Sneak-right-click to unform. The operating interface shows the fuel slot, remaining burn, Water, FE, rates, grid and bucket controls. Maintenance recovers unused Coal, allows confirmed disposal of remaining loaded fuel or stored FE, and opens the stored-fluid interface for bucket recovery and confirmed disposal of partial amounts. Drain FE into a compatible MV network with generation disabled if it should be retained. Dismantling requires a released structure, empty stores and zero loaded fuel. Forms track separate viewers and reject stale identities and binding generations.

### Files and verification

Code added in this task includes `api_multiblock_visuals.lua`, `coal_power_plant.lua`, `coal_power_plant_ui.lua`, `coal_plant_geometry.lua`, `tools/generate_coal_plant_assets.py`, and the two files under `tests/tier2p7/`. Existing files updated are `api_multiblock.lua`, `api_multiblock_ui.lua`, `api_fluids.lua`, `api_fluid_ui.lua`, `api_energy.lua`, `crafts.lua`, `init.lua`, both Luantorio PO catalogs, `AGENTS.md` and this architecture document. Original visuals are under `models/luantorio_coal_plant_*.obj`, `textures/luantorio_coal_plant_*.png` and `sounds/luantorio_coal_plant_turbine.ogg`. Captures are under `screenshots/coal-plant-*.jpg`.

Run `bash tests/tier2p7/run.sh lifecycle|generation|automation|restart|scale` with one suite name per invocation. Each suite uses a disposable world. Set `LUANTI_TEST_PORT` when running suites concurrently.

The numerical examples produced these final states. Each cell lists unused Coal, Water in L, stored FE and loaded fuel seconds. The tests use real node timers for live generation and the production callback for the specified catch-up inputs.

| Spec example | Live generation | Local catch-up |
| --- | --- | --- |
| A | 4 / 19 / 320 / 9 | 15 / 50 / 16000 / 0 |
| B | 0 / 0 / 3200 / 0 | 8 / 0 / 4160 / 7 |
| C | 5 / 0 / 640 / 8 | 3 / 12 / 3560 / 8 |
| D | 5 / 20 / 15700 / 4 | 9 / 97 / 15960 / 7 |
| E | 5 / 19 / 16000 / 3 | 0 / 6 / 1280 / 0 |
| F | 3 / 20 / 840 / 5 | 4 / 20 / 1000 / 5 |

- The lifecycle suite checked exact original casing alternatives and param2, all rotations, three real air cells, endpoint faces, idempotent formation, a failed mid-transformation swap, rejected stale bindings, partial appearance reconciliation, damage with stored resources and delayed collision cleanup. A real client also remained in an expanding foundation cell during damage and the casing was restored after the player moved away.
- The generation suite checked Coal filtering, Water-only storage, rollback after a short Water extraction and a late loaded-fuel write, and 160 FE per half-second into a real MV load while generation was disabled. The plant's MV port remained at zero stored FE. Two simulated viewers confirmed their own loaded-fuel and FE disposals independently, and an action from a stale formed session left stored FE intact.
- The logistics fixture loaded Coal from a Cache through a conveyor and started with one manual Water bucket and empty electrical buffers. The plant powered the existing MV–LV Transformer and LV Water Pump. A shared pipe fed two plants for a 30-second sample. The final run measured 2.00 L/s of pump production and 1.00 L/s into each plant. The plant tanks held 8 L and 1 L at the end. A stocked pipe independently demonstrated the full 4 L/s intake limit. Reported live generation peaked at 320 FE/s.
- Restart checks preserved placement UID, instance, generation, orientation, inventories and both stores. An intact construction port with a saved binding reformed on recovery. A released foundation mesh with a saved obstruction restored after its space cleared. Four additional seconds of temporary map unavailability accounted for 4 L of Water and 1,280 FE on resumption. A cloned legacy-format LV grid regained its membership index without changing equipment resource metadata.
- Previous fixtures passed for LV allocation, MV cable and transformer operation, shared-owner reservations, late energy rollback, the Alloy Furnace's 18 ingredient combinations and Bronze, Coke Oven, conventional Coal and Coal Coke fuel durations, Forge, LV generators and electric machines, Brass Pipe and fluid equipment, item routing and lifts, and Warfare's Constructor integration.

Measured on Luanti 5.18.1 in a local singlenode test world. Times are the total server-side time for each batch of plants. Formation includes binding and persistence, and release includes safe appearance restoration. These are sample times for isolated plants. They exclude player rendering and the cost of a connected 100-plant fluid and power grid.

| Plants | Form | Recheck | One live step per plant | Unform |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 1.22 ms | 0.28 ms | 0.34 ms | 1.24 ms |
| 10 | 14.39 ms | 4.38 ms | 2.41 ms | 6.53 ms |
| 100 | 198.30 ms | 24.51 ms | 33.84 ms | 169.10 ms |

A 1280×900 Luanti client rendered the boiler seams and connector boundaries in all four rotations. The client also checked collision-safe restoration after damage. English and Russian text, gauges and all four player inventory rows fit in the operating UI. Client verification covered one plant at a time. The 100-plant benchmark measured structural and generation work on the server. Targeted save faults covered partial visual persistence and temporary map unavailability. The sound asset is three seconds of mono Vorbis. The screenshot fixture ran with sound output disabled.

- World views [Before forming](screenshots/coal-plant-before.jpg), [Generating](screenshots/coal-plant-generating.jpg), [Following damage](screenshots/coal-plant-damage.jpg).
- Formed orientations [0](screenshots/coal-plant-orientation-0.jpg), [1](screenshots/coal-plant-orientation-1.jpg), [2](screenshots/coal-plant-orientation-2.jpg), [3](screenshots/coal-plant-orientation-3.jpg).
- Operating forms [English](screenshots/coal-plant-operating-en.jpg), [Русский](screenshots/coal-plant-operating-ru.jpg).
- Construction forms [English](screenshots/coal-plant-construction-en.jpg), [Русский](screenshots/coal-plant-construction-ru.jpg).

## 18. Multiblock Modeling Toolkit

Task 07.1 provides a development-only model pipeline. The authoritative gameplay structures remain in Lua. The toolkit produces static OBJ, PNG, and Lua presentation data for the existing formed-variant API. A runtime copy of the mod contains everything needed to operate a plant with an empty executable search path.

### Model sources and processing

Each model has a version 1 `manifest.json` and a trusted `model.py` implementing `build_model(context)`. The manifest identifies the construction pattern, original node alternatives, port faces and resources, visual names, atlas layout, and export settings. The model describes industrial forms and may supply reviewed collision and selection overrides. `pattern.py` locates the controller, parses physical cells, reserved air and ignored positions, and validates the same limits and outward port rules as the Lua API. `manifest.py` validates the JSON and produces the expected runtime definition used for the integration comparison.

`geometry.py`, `primitives.py` and `industrial_parts.py` provide face-corner geometry, transforms, boxes, bevels, cylinders, tubes, frusta, pipes, panels, and small industrial parts. The splitter clips each face against intersected node cells, checks surface area and matches UV and normal samples across shared boundaries. Its seams preserve deliberate UV and hard-normal boundaries between source faces. Geometry in nonphysical cells fails validation. Designs can use a master mesh, explicitly positioned cell pieces, or both. Numerical tolerances and the stable OBJ unit-scale, X reflection and winding conversion are documented in the developer guide.

`materials.py` and `texture_atlas.py` provide deterministic pixel-art surfaces with region padding and half-texel UV insets. `collision.py` partitions small primitive hints and applies reviewed manual and hybrid overrides. Selection data is generated separately. `export.py` emits stable visual assets, optional mesh reuse and formed-variant declarations. It gives the Coal Power Plant its original array rows alongside the declarative mapping. `validation.py` inspects existing OBJ, PNG, and Lua outputs and reports advisory complexity budgets. A Luanti fixture exports `get_definition()`, all four rotated positions and directions, and actual registered visual fields. The toolkit rejects a mismatch when validating against that export.

`pipeline.py`, `install.py` and `cli.py` stage, validate, and install deterministic outputs. A per-machine inventory under `.modeler/` holds paths, checksums, visual data and geometry statistics. Installation checks ownership across models and refuses unsafe destinations or unknown existing assets. An atomic replacement applies to an individual file. The installer uses a lock and attempts to roll back earlier replacements on failure. `build --check` compares an independently rebuilt staging set without writing into the mod. `preview.py` reassembles actual OBJ assets and samples their atlas pixels with a software depth buffer. Orthographic and isometric PNGs have independent overlay options for bounds, ports and nodes. Client lighting, smoke, and sounds are verified separately from offline previews. [Developer guide and complete example](tools/README-modeler.md)

### Reference migration and results

The migration captured checksums for 29 pre-toolkit assets. The 24 plant OBJs, three PNGs and the turbine audio are byte-identical to that baseline. The three PNGs also match the saved pixel hashes. The Lua data file is the only changed legacy asset. It has a toolkit header and a generated `formed_variants` field alongside the original numeric array. Existing plant runtime code continues using its original compatible rows. Exports from Luanti's registered definitions before and after the migration compared byte for byte, including the node IDs, drops, rotations, mesh and texture bindings, boxes and light values.

The reference plant has 24 cells, 24 unique meshes, 24 formed mappings and an additional active controller. Its 2,460 triangles average 102.5 per cell, peak at 246 in a single cell, and use 16 materials. The three textures occupy 8,285 encoded bytes. The runtime has 55 collision and 55 selection boxes. The off-center service fixture has four cells, six variant mappings, four unique meshes and 396 triangles. Its two casing choices restore their own original nodes. The fixture uses a nonzero port visual rotation, one reserved air cell, one ignored cell, and independent reviewed selection and collision boxes. The controller's collision box count triggers an advisory warning. The fixture registers only in its disposable test mod.

All 19 offline tests and all five Task 07 Luanti 5.18.1 suites passed. The tests cover deterministic clean builds from different source and output directories, altered-file detection, malformed manifests and exported files, invalid geometry, UV and normal interpolation, installation preflight and rollback, and preview modes. A plant saved before the migration activated with its original placement and structure IDs, generation, facedir, 9 Coal, 77 L Water, 2,760 FE and 6 loaded fuel seconds. The same save loaded in a copied mod with its tooling absent and an empty executable search path. The service fixture was formed, toggled and restored in all four orientations. The 100-plant server check measured about 204 ms for formation and 178 ms for unforming in an isolated test. These timings measure server-side batches.

In three clean local runs, the median staged build and validation took about 196 ms for the plant and 38 ms for the fixture. The corresponding 640-pixel isometric previews took about 667 ms and 146 ms. These measurements cover the offline toolkit.

The offline previews cover both models. A fresh Luanti client capture used the regenerated plant assets and shows actual mesh lighting, combustion glow, and connected external equipment. The offline renderer uses opaque atlas textures and simplified lighting. Blender's optional workflow was outside the verification, and the fresh client capture ran with audio muted. The original loop's encoded bytes still match the baseline.

- Plant [Offline isometric preview](screenshots/modeler/coal-power-plant.png), [Collision overlay](screenshots/modeler/coal-power-plant-collisions.png), [Luanti 5.18.1 capture](screenshots/modeler/coal-power-plant-luanti.jpg).
- Fixture [Port overlay](screenshots/modeler/service-module-ports.png), [Exploded preview](screenshots/modeler/service-module-exploded.png).
- Added source and reports [Toolkit package](tools/multiblock_modeler/), [Plant manifest, model, sound helper and baseline](tools/machine_models/coal_power_plant/), [Ownership inventory](.modeler/coal_power_plant.json), [Test suite and fixture](tests/modeler/), [Pillow dependency pin](tools/requirements-modeler.txt).
- Updated [Compatibility script](tools/generate_coal_plant_assets.py), [Generated legacy Lua data](coal_plant_geometry.lua), [Workspace modeling rules](AGENTS.md). The root `.gitignore` covers Python caches, generated locks, and disposable previews.

Task 07.2 can use the schema and JSON diagnostics directly. A useful workflow is to draft an approved pattern, run `all` in a temporary output root, review the geometry and selection overlays, and compare the actual Luanti registration before shipping assets.

## 19. Luantorio Multiblock Modeler Codex skill

Task 07.2 adds the repository skill
[`luantorio-multiblock-modeler`](.agents/skills/luantorio-multiblock-modeler/SKILL.md).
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
[Section 20](#20-mv-assembler).

A fresh Codex 0.174.0 app-server found one repository-scoped copy and applied
the per-run disabled setting. The local workflow checks passed on Luanti
5.18.1, including a test-only Service Module variation and deliberate
logical-face and visual-rotation mismatches. Task 07.2 preserved production
gameplay files and model assets. In one completed matched offline Codex
comparison, both results passed static validation. The skill-enabled export
used 468 triangles versus 532 in the control and used more time and reported
tokens. The [evaluation report](tests/modeler_skill/evaluation-report.md)
records the measured traces and validation limits.

## 20. MV Assembler

The MV Assembler has nine exclusive recipes for advanced mechanical and electronic components and one for the Diamond-Coated Drill Head. Advanced metallurgy adds three recipes. The Electric Constructor supplies the parts needed to craft the first controller. The Coal Power Plant supplies MV electricity. The Assembler uses neither fuel nor fluids. [Tier 2 Task 08 specification](Tier2p8.md) · [Handheld mining drills](#21-handheld-mining-drills-and-lv-charging)

### Construction and ports

Structure `assembler` version 1 occupies a fixed 3×3×2 footprint in four horizontal orientations. Each layer below is front to back and left to right. Layers are bottom to top.

```text
SSS  ICO  RR.
SSS  JRE  RR.
```

| Symbol | Construction member | Quantity |
| --- | --- | ---: |
| `S` | `luantorio:industrial_casing` | 6 |
| `R` | `luantorio:reinforced_casing` | 5 |
| `C` | `luantorio:assembler_controller` | 1 |
| `I`, `J` | `luantorio:item_input_port` | 2 |
| `O` | `luantorio:item_output_port` | 1 |
| `E` | `luantorio:energy_port_mv` | 1 |
| `.` | Reserved air | 2 |

Craft one controller with Reinforced Plate, Electrum Wire, Reinforced Plate on the top row, Steel Gear, Reinforced Casing, Steel Shaft on the middle row, and Induction Coil, Insulating Substrate, Induction Coil on the bottom row. The crafting casing is additional to the five Reinforced Casings in the footprint.

| Port ID | Controller-relative offset | External face | Resource |
| --- | --- | --- | --- |
| `input_a` | `(-1, 0, 0)` | Left | `src_a` |
| `input_b` | `(-1, 0, 1)` | Left | `src_b` |
| `output` | `(1, 0, 0)` | Right | `dst` |
| `power` | `(1, 0, 1)` | Rear | MV input |

The MV port accepts up to 160 FE per 0.5-second distribution cycle, or 320 FE/s. It charges the controller's single 8000 FE buffer while formed, including while idle, blocked or disabled. The Assembler has no energy output and spends zero FE while idle. The scheduler shares available generation with other consumers such as the MV–LV Transformer. The controller owns all three one-slot inventories, recipe selection, enable state, FE, signatures, work and timing. Bound ports validate identity and outward face before access. Bulk insertion splits offers at the registered stack limit and returns the remainder. Output extraction can take only completed items from `dst`.

### Assembly Recipe API

`luantorio.recipes.register_assembling(def)` accepts a stable unique `id`, translated `label`, `input_a` and `input_b` tables with `items` and `count`, a complete `output` ItemStack or equivalent representation, and integer `energy` per batch. Alternatives are explicit and use the same required count per ingredient role. Inputs and a complete output batch must fit one inventory slot. Costs up to the signed 32-bit metadata limit can exceed 8000 FE through incremental work. Register extensions after Luantorio and all referenced items are loaded.

`luantorio.recipes.get_assembling(id)` and `luantorio.recipes.assembling` return independent deep copies. The catalog uses registration order, including extensions present when the catalog refreshes. Work signatures cover recipe ID, sorted alternatives, counts, output item identity, count, wear and sorted metadata, cost, and the actual accepted identities of A and B. Labels and the order of alternatives are irrelevant to compatibility. Removing a required quantity or changing an actual ingredient resets work. A changed recipe signature keeps old work gated until explicit cancellation. Customized inputs are available for authorized extraction.

| Component and recipe ID | Input A | Input B | Yield | FE per batch | Full-power seconds |
| --- | --- | --- | ---: | ---: | ---: |
| `rotor` | 1 Steel Shaft | 1 Reinforced Plate | 1 | 480 | 3 |
| `stator` | 1 Reinforced Plate | 2 Induction Coils | 1 | 640 | 4 |
| `electric_motor` | 1 Rotor | 1 Stator | 1 | 1200 | 7.5 |
| `bearing` | 1 Steel Shaft | 1 Brass Bushing | 2 | 480 | 3 |
| `gearbox` | 1 Electric Motor | 2 Steel Gears | 1 | 1000 | 6.25 |
| `printed_circuit_board` | 1 Insulating Substrate | 2 Electrum Wires | 1 | 600 | 3.75 |
| `contact_module` | 1 Electrum Wire | 1 Solder Wire | 1 | 480 | 3 |
| `basic_control_circuit` | 1 Printed Circuit Board | 2 Contact Modules | 1 | 960 | 6 |
| `servo_motor` | 1 Electric Motor | 1 Basic Control Circuit | 1 | 1600 | 10 |

Each output uses the `luantorio:` namespace. The cumulative assembly costs from Constructor components are 2320 FE for an Electric Motor, 3320 FE for a Gearbox, 2520 FE for a Basic Control Circuit and 6440 FE for a Servo Motor. In a continuously supplied four-stage line the Electric Motor's theoretical eight-per-minute rate limits Gearbox output. Four Assembler controllers can draw 640 FE/s in working demand. At eight completed Gearboxes per minute the calculated assembly-work average is 442.67 FE/s, excluding buffer changes and upstream surplus production.

### Production and maintenance

The new controller starts enabled and selects Rotor. Recipes change only by player selection and require zero unfinished work and compatible occupied inputs. Inventory access checks the controller placement UID and binding generation, player distance and protection. Drag-and-drop filters are the same as conveyor filters. Shift-click can target A or B per viewer and extract from each of the three inventories. The English and Russian interfaces show the selected recipe, ingredients, output, exact progress, buffer, measured work during live assembly, nominal duration, and power limits. The shared catalog retains scroll and input destination across refreshes.

One one-second controller timer spends at most 160 FE per live callback, even after a delayed trigger. With both complete inputs and room for the full yield, it computes supported batches from actual inventory counts and output capacity. It invests the minimum of the budget, stored FE and FE needed for those batches. Work left after a completion carries into the next eligible batch. Unused budget expires. The Alloy Furnace and Assembler use the same two-input transaction, which writes and verifies both ingredient debits, full output, buffer and work. A failure attempts every rollback and invalidates the structure. An uncertain rollback sets a persistent recovery flag and requires manual inspection. This synchronous transaction does not provide crash-atomic durability across persisted map data and ModStorage.

Blockage, no electricity, disable, damage, suspension and unforming preserve compatible work. Cancelling or resetting incompatible inputs discards invested work without refund. The Universal Multiblock API stops transfers during invalidation or suspension. Damage requires explicit repair with the Factory Wrench. Maintenance shows inventories, recipe, enable state, work and stored FE. An authorized player can recover inventories, cancel work or confirm stored FE discharge after unforming or damage. Digging requires a released structure, empty inventories and FE, cleared work, and a suitable tool.

Catch-up uses at most 86400 eligible world game seconds when a valid structure resumes. It uses the same transaction with a time budget of `floor(seconds * 160)`. It consumes only persisted ingredients, compatible prior work, stored FE and actual output capacity. Historical network deliveries, extraction, replenishment and effects are excluded. Time is accounted once through the Multiblock API.

### Formed appearance and verification

The 16 member mappings use the standard Formed Mesh Variants API. The controller's hidden `luantorio:assembler_controller_formed` and `luantorio:assembler_controller_active` variants share one mesh and differ in atlas and light. The orange static manipulator and gripper sit above a work surface on a shared platform. The blue and green item feeds and the right output have belt-height guides. The rear gold connector marks the MV input. All geometry and nodeboxes fit their physical cells. Damage and unforming use the existing collision-aware restoration logic. The active atlas, task light and one positional mechanical loop follow successful live work and stop when operation pauses.

The repository Modeling Skill was used in Create mode. Sources, generated files, runtime verification details, reproducible commands, screenshot links and remaining limits are in the [Task 08 verification report](tests/tier2p8/README.md). [Model source](tools/machine_models/assembler/model.py) · [Manifest](tools/machine_models/assembler/manifest.json) · [Formed preview](screenshots/modeler/assembler.png)

## 21. Handheld mining drills and LV charging

Drill T1 uses the installed Minetest Game Diamond Pickaxe's `cracky` and Diamond Shovel's `crumbly` group capabilities and maximum digging levels. T2 divides the configured times by 1.5 and T3 divides them by 2. Minetest Game applies its usual material-level adjustment. All tiers have a four-node reach and zero engine digging and object-punch wear. The wear bar displays head condition. The tool body remains in the player's inventory at zero head durability, and generic tool repair excludes drills.

| Tool | Modes | Energy or fuel capacity | Cost per node |
| --- | --- | ---: | --- |
| `luantorio:drill_t1` | 1×1, 1×3 | — | Primary is free. Each extra node uses one coal unit. |
| `luantorio:drill_t2` | T1 modes, 2×3, 3×2 and 2×3 tunnels | 10 L Ethanol | 10 units (0.025 L) |
| `luantorio:drill_t3` (legacy) | All ordinary modes and 3×3 tunnels | 16000 FE | 20 FE |

One ordinary Coal Lump supplies 40 extra nodes. A T1 operation loads Coal from the player's main inventory only when an eligible extra node requires it. Each successful node also uses one head unit for ordinary ground and stone, two for the explicit vanilla and Luantorio ore-bearing stones, or three for hard natural material such as Obsidian. Eligible materials are explicitly listed in `drills.lua`. A crafted stonebrick, industrial machine, or unknown material can be dug as a primary if the native group capabilities and its callbacks permit it. Those nodes never expand the excavation.

### State, crafting and excavation

The Electric Crusher converts one Diamond into one `luantorio:diamond_dust` for 240 FE. The MV Assembler uses one Steel Drill Head in Input A and three Diamond Dust in Input B to make one Diamond-Coated Drill Head for 960 FE.

Each body stores a schema version, identity, selected mode, head material and remaining head units in its ItemStack metadata. T1 stores coal reserve, T2 stores integer Ethanol and its automatic refuel setting, and existing T3 stores FE. ModStorage tracks only the body identity allocator. Craft prediction validates source state before Luanti consumes ingredients. The craft callback uses the original ingredient snapshots. A new T1 starts in 1×3 mode with a 600-unit iron head and no reserve. T1 → T2 carries forward identity, head and mode and starts with an empty Ethanol tank. Ordinary movement and storage preserve the stack. Virtual item automation accepts only ordinary stacks.

Maintenance initializes a metadata-free and unworn T2 or legacy T3 as an empty body with zero head durability, no fuel or charge and 1×3 mode. The legacy charger can also initialize a plain T3 before transferring FE. An empty body needs an ordinary replacement head before mining. Existing metadata or wear must pass normal state validation.

`luantorio.drills.read(stack)` returns a validated state and the tier definition. `write(stack, state)` returns a separate stack with validated balances and derived display metadata. `pattern(pos, normal, direction, mode, tier)` returns primary-first candidate positions. The tier argument is required for tunnel modes. `replace_head(inv, list, index, expected, head_id)` requires the exact stack and an ordinary replacement in the player's main inventory. The caller authorizes the player and inventory location. [Drill state and inventory transactions](api_drills.lua)

A wrapped node punch captures the position, node name and param2, exact under/above face, wield slot and stack, and server time. For a drill completion, the wrapper checks that record and the current player, privilege, stack, range, loaded node, material capabilities, protection, and node-specific permission. It checks Luanti's effective dig time with a small allowance for event arrival jitter. Each additional node is checked independently and must take no longer to dig than the primary. Ordinary modes fall back to the primary when the face is unavailable. Even when the operation is shortened, the configured mode stays selected.

The pattern includes the target at offset (0, 0). On a wall V is world up and U points right as the player faces the wall. On a floor or ceiling V follows the dominant horizontal yaw axis, with Z chosen on an exact diagonal, and U points right. The 2×3 mode uses U offsets 0 and +1. The 3×2 mode uses V offsets −1 and 0. Other dimensions are centered. After the primary, the operation visits increasing V and then U in the selected plane. The maximum is nine candidates. Each actual excavation delegates to the original digging callback. The normal Luanti path handles drops, ore yields, overflow, callbacks, falling updates, and destruction particles. Geological area mining requires the standard digging handler and excludes nodes with custom metadata preservation.

The operation reserves the head and power cost before invoking the callback. A player-scoped guard prevents recursive mining. A failed operation restores a matching reserved stack in the player's inventories and returns coal if the debit can be reversed. If a custom callback changes the held tool, the loop stops and preserves the new stack. Mods that remove or rewrite the reserved ItemStack outside the player's inventories can prevent a safe rollback. Per-slot writes are checked synchronously and do not provide crash-atomic saving across players, maps, and mod storage.

### Tunnel mining

| Stored mode | Vertical offsets from the primary | Intended advance into the next wall |
| --- | --- | --- |
| `tunnel_horizontal` | −1, 0, +1 | One forward |
| `tunnel_up` | 0, +1, +2 | One forward and one up |
| `tunnel_down` | −2, −1, 0 | One forward and one down |

Tunnel modes are available to T2 and legacy T3. T2 extends right from horizontal offsets 0 and +1. T3 uses −1, 0 and +1. These offsets are measured in `U = world_up × forward`, with forward pointing into the wall. Each candidate is `primary + U × horizontal_offset + world_up × vertical_offset`. The current wall supplies one cross-section. The primary goes first and the other cells follow increasing vertical and then horizontal offset. The stored mode uses the existing ItemStack schema. Camera pitch aims at the next wall and never changes the pattern.

The tunnel punch requires a cardinal side face and a matching engine ray from the player's eye. The ray is four nodes long. Its bounded mapblock range must already be readable. Floor, ceiling, an ambiguous edge and a stale target reject tunnel digging. Both the primary and additional blocks must be plain geological whitelist entries with a stock digging handler. Custom permission callbacks, node metadata, liquids, protection, unavailable cells, range and hardness can block a section. Air needs neither resources nor a native dig. The preflight checks the complete section and its total durability and power. A full stone section costs six head units and 60 Ethanol units for T2, or nine head units and 180 FE for T3. The same per-block head costs apply to ore and hard material. T2 uses the existing automatic-refuel plan and requires room to return the empty 5 L canister.

Completion rechecks the face, exact tool, position, timing, resources and the saved cells. Each cut uses the existing native callback, resource debit and failure rollback. A change to a pending cell, the player or the held tool stops further cuts. Cuts already completed remain committed. The initial geometric and resource checks do not debit the player. The tunnel form has its own graphical mode selector. The existing held-tool HUD update shows the dimensions, eligible block count and total cost, with a compact colour grid beside the crosshair. The outlined tile is the primary. Green tiles are eligible, red tiles are blocked, amber tiles need resources, and dark tiles are air. The grid disappears when the target or tool is unavailable.

Each slope leaves a one-node floor step and three cells of clearance within the new section. Adjacent steps overlap by two vertical cells. Ascending requires jumping over the preserved floor step. Keep the two-cell overlap clear for a player using the normal collision box. Wider or taller vehicles and nonstandard player collision boxes may need additional transition clearance. [Tunnel mining verification](tests/tier2p10/tunnel_mining/README.md)

### Charging and maintenance

`luantorio.chargeable.register_item({name, capacity, max_input, read, write})` associates an item with validated state adapters. `inspect(stack)` returns current FE, capacity, free FE, and the per-second limit. `insert(stack, offered)` returns the accepted integer FE and a separate validated ItemStack. The caller commits both balances. Existing T3 drills accept power through the legacy LV Charging Station, including with exhausted heads. T2 drills refuel with Ethanol Canisters.

`luantorio:charging_station` is a single-block LV consumer with a 2000 FE buffer, 400 FE/s input, and one manual-only slot. The LV grid can deliver 200 FE per half-second cycle. Each live one-second timer callback transfers up to 400 FE, constrained by the stored buffer, the tool's charging limit, and its free battery space. Legacy T3 tools accept 400 FE/s and take 40 seconds to charge from empty with sufficient supply. The timer never multiplies delivery by elapsed offline time. Empty, disabled, unsupported, and full slots spend no FE. Stored FE and the inserted tool prevent dismantling until manually removed or the buffer is explicitly discharged. The station exposes no item-automation adapter.

Air right-click and sneak-right-click on a node open drill maintenance. Ordinary machine right-click still uses the node interaction. The formspec shows five ordinary grid-pattern modes, a separate tunnel selector for T2 and legacy T3, and four item-icon head choices in Iron, Steel, Carbide and Diamond-Coated order. Selecting a head icon changes the form's selection. Replace Head consumes one ordinary replacement head for that material's full durability and discards the old head. It preserves power and mode. Mode and replacement actions use a viewer token and the expected ItemStack at its original wield location. One shared 0.25-second HUD check updates selection and resource feedback while a drill is held.

The same player update drives the drill view. Luanti's built-in first-person wield swing is client-controlled, so the mod hides that layer while a drill is held and draws a steady two-handed HUD view with a six-frame auger rotation. The bit turns while the dig control is held and the drill has power and a usable head. Mining still uses native dig interactions and server-side authorization. The regular wield layer returns on switching items. A player can use `/drillview` to select the regular tool-only render, including when playing in third person. Each tier's Blender model supplies its 128×128 inventory icon and both 512×512 views. The HUD view follows the normal HUD visibility keys.

See the [Task 09.1 implementation and verification report](tests/tier2p9_1/README.md) for crafting diagrams, measured timing, and client captures.

## 22. Industrial Sieve and ore processing

The Electric Crusher converts supported Iron, Copper, Tin, Gold, Silver, Lead and Zinc ore blocks and lumps to one corresponding `luantorio:crushed_<metal>_ore`. Gold and Silver take 240 FE and the other metals take 180 FE. Rates, input identities and input quantities carry over. The Sieve supplies existing dusts for the Electric Smelter, ordinary furnace or Advanced Alloy Furnace. Direct lump smelting still yields one ingot. Coal, Sulfur and Saltpeter retain their existing crushing recipes.

Existing ore-doubling factories need a Sieve between Crusher and Smelter. Existing Crusher dust stays in its output slot and can be extracted normally. The Crusher's saved work key includes the input name, FE cost and complete output. It clears an incompatible key and invested FE before live processing or catch-up. The new recipe waits for compatible output space. Existing compatible work, unspent FE, queues and stored dust retain their identities.

### Construction and progression

The obtainable `luantorio:sieve_controller` uses this shaped grid.

| Left | Center | Right |
| --- | --- | --- |
| Iron Plate | Iron Mesh | Iron Plate |
| Induction Coil | Industrial Casing | Iron Gear |
| Bronze Bushing | LV Copper Cable | Bronze Bushing |

Primitive Copper and Tin cooking make the ingredients for the vanilla crafting recipe with eight Copper Ingots and one Tin Ingot yielding nine Bronze Ingots. The Electric Constructor makes one Iron Mesh from two Iron Ingots for 200 FE and two Bronze Bushings from one Bronze Ingot for 160 FE. Neither component is made by the Forge. The first Sieve can therefore be formed on LV before Brass, industrial Steel and MV. After sieving, the unchanged Copper Dust and Zinc Dust craft produces two Brass Blend, which cooks to Brass Ingots.

The structure ID is `industrial_sieve`, version 1. Its lower layer is `SSS/SSS` and its upper layer is `ICD/SEW`, read from front to back. Use seven Industrial Casings, one controller, one Item Input Port, two Item Output Ports and one LV Energy Port. The controller becomes `luantorio:sieve_controller_formed` when formed and `luantorio:sieve_controller_active` during live work. All 12 physical cells use formed mesh mappings, with four horizontal orientations and no required air.

| Role | Port ID | Offset | External face | Controller resource |
| --- | --- | --- | --- | --- |
| Input | `input` | `(-1,0,0)` | Left | `src` |
| Primary output | `product` | `(1,0,0)` | Right | `dst_product` |
| Secondary output | `gravel` | `(1,0,1)` | Right | `dst_gravel` |
| Power | `power` | `(0,0,1)` | Rear | 2000 FE, intake 80 FE/s |

The three item inventories each contain one slot. Both conveyor tiers reach the bound item ports. The output ports expose only their own lists. Manual input accepts supported plain stacks, and both output inventories allow manual extraction.

### Sieving Recipe API

`luantorio.recipes.register_sieving({id, label, input, input_count, output, byproduct, energy})` takes one exact registered input item and two full ItemStacks represented by item strings, ItemStack tables, or ItemStacks. Both products and the positive integer input quantity must fit in their respective slots. `energy` is a positive integer in signed 32-bit range. The registry rejects duplicate IDs and input identities. `get_sieving(id)`, `get_sieving_by_input(name)` and the registration-order `sieving` array return independent snapshots. Recipes are selected automatically from the input slot, including registered extensions. Either product can be an extension item.

| Input | Recipe ID | Primary | Secondary | Cost |
| --- | --- | --- | --- | --- |
| Crushed Iron Ore | `iron_ore_sieving` | 2 Iron Dust | 1 Gravel | 120 FE |
| Crushed Copper Ore | `copper_ore_sieving` | 2 Copper Dust | 1 Gravel | 120 FE |
| Crushed Tin Ore | `tin_ore_sieving` | 2 Tin Dust | 1 Gravel | 120 FE |
| Crushed Gold Ore | `gold_ore_sieving` | 2 Gold Dust | 1 Gravel | 120 FE |
| Crushed Silver Ore | `silver_ore_sieving` | 2 Silver Dust | 1 Gravel | 120 FE |
| Crushed Lead Ore | `lead_ore_sieving` | 2 Lead Dust | 1 Gravel | 120 FE |
| Crushed Zinc Ore | `zinc_ore_sieving` | 2 Zinc Dust | 1 Gravel | 120 FE |
| Dirt | `dirt_sieving` | 1 Clay Lump | 1 Gravel | 120 FE |

### Production and recovery

LV intake is limited to 40 FE in each half-second grid cycle. The one-second timer spends at most 40 FE per callback, including on recipes whose cost leaves budget for another eligible batch. Idle, disabled and output-blocked structures can charge while valid. The controller commits input debit, both outputs and progress through the shared inventory-batch rollback. Either output can block a complete batch before it invests FE. Compatible work survives interruption, unforming and restart. Input changes, incompatible recipe signatures and explicit cancellation clear the affected work without a refund.

Catch-up uses elapsed game time capped at 86400 seconds and the live commit path. The calculation bounds work by local FE, elapsed time, input quantity and the complete space in both slots. If either output remains blocked, compatible work is kept and no new FE is spent. The calculation uses no historical transfers, power deliveries, sounds or particles.

The model was created with the repository's `luantorio-multiblock-modeler` skill and Toolkit. The runtime uses generated Lua, OBJ meshes and atlases. It shows a tilted screen, hopper, spring supports, motor, two visibly distinct chutes and an active controller indicator. A positional mechanical loop and local dust run during live work. Original construction drops and deferred collision-safe restoration use the existing formed-variant API. See the [Task 09.2 report](tests/tier2p9_2/README.md) for reproduction commands, measured results, client images and verification limits.

## 23. Industrial Sawmill and wood recycling

The LV Sawmill preserves wood species and separates useful product, Sawdust and Bark. Ordinary one-Log crafting still yields four Planks. Sawmill Log recipes give six Planks, and Sawmill Plank recipes give six Sticks. The Electric Crusher handles complete wood recycling and converts Sawdust, Bark and Leaves to Mulch. The three organic items are ordinary 99-stack materials.

### Group Recipe API and finalization

`register_crushing(input, {output, energy, input_count, priority, allow_worn_input})` continues to support exact item IDs. Defaults are 180 FE, one input, zero priority and plain stacks. Crusher definitions are keyed by selector, so registering the same key replaces that definition during startup. The `crushing` catalog is a selector-keyed snapshot. `get_crushing(name)` returns a snapshot for a concrete item.

`register_sawing({id, label, input, input_count, energy, priority, outputs})` takes a stable unique ID and a required `outputs.product`. The two optional roles are `sawdust` and `bark`. Outputs can be fixed ItemStacks represented by strings, tables or ItemStacks, or use the declarative `{resolver = "craft_result", required_group = "wood", count = 6}` form. `get_sawing(id)` and the ordered `sawing` array return source snapshots. `get_sawing_by_input(name)` returns the concrete recipe snapshot after finalization.

Register these two families in normal mod initialization before Luantorio's `register_on_mods_loaded` finalizer. A late registration raises an error. The finalizer indexes real registered items. It matches a single `group:<name>` with a positive group rating. Exact recipes always win. Among group candidates, the highest integer priority wins. A tie at the winning priority excludes only that item and logs its conflicting definitions. Missing exact inputs, invalid concrete input counts and unsupported ordinary craft results get diagnostics at startup. The running machines use a direct lookup instead of repeating group or craft resolution.

The `craft_result` resolver checks the ordinary normal craft for one registered Log in `group:tree`. It requires four of one registered, plain output in the declared positive group, no remaining input and no craft replacements. It then uses the returned item identity and the declared industrial count. Missing or unusual recipes remain unresolved unless an addon explicitly supplies an exact definition. A compatible new species needs its usual tree and wood groups and four-plank craft. The [Luanti 5.18.1 craft-result contract](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md#crafting) describes the output and decremented-input results.

### Wood and organic crushing

| Input | Output | FE |
| --- | --- | ---: |
| `group:tree` | 90 Sawdust | 720 |
| `group:wood` | 14 Sawdust | 180 |
| `group:stick` | 2 Sawdust | 60 |
| Sawdust | 1 Mulch | 60 |
| Bark | 2 Mulch | 60 |
| `group:leaves` | 1 Mulch | 60 |

Each row takes one item. The base group rules cover all five standard Logs, Planks and foliage, including Pine Needles. Exact recipes cover five wooden tools and 40 wooden products where the corresponding optional items are present. The [recycling audit](tests/tier2p9_3/README.md#recycling-economy) lists every product family, the checked craft quantities and actual yields. Crushing an intact Log yields 90 Sawdust. Sawing then crushing produces 85 Sawdust and one Bark, or 87 Mulch. Sawing and crushing a Plank yields 13 Sawdust compared with 14 from direct crushing.

An exact wooden-tool recipe with `allow_worn_input = true` accepts a metadata-free worn tool through manual insertion and processes its real ItemStack. The saved work key includes the wear for these recipes. Replacing the tool with an incompatible stack discards invested work. Automated input retains the existing plain-stack rule. Finished outputs and unspent FE remain owned by the Crusher. Compatible historical plain one-input work uses the existing name, FE and output key without migration.

### Construction and operation

The Constructor makes one Circular Saw Blade (`luantorio:circular_saw_blade`) from two ordinary Iron Ingots for 320 FE. The controller uses Iron Plate, Circular Saw Blade, Iron Plate across the top, then Iron Gear, Industrial Casing, Induction Coil, then Bronze Bushing, LV Copper Cable, Bronze Bushing. This route uses ordinary metals, vanilla Bronze and LV Constructor components.

The `industrial_sawmill` v1 structure uses `SSS/SSS/SSS` below `ICP/SSD/SEB`, front to back. Its 18 cells contain 12 Industrial Casings, one Sawmill Controller, one Item Input Port, three Item Output Ports and one LV Energy Port. The controller has `sawmill_controller`, `sawmill_controller_formed` and `sawmill_controller_active` node IDs in the Luantorio namespace.

| Port ID | Offset | External face | Controller resource |
| --- | --- | --- | --- |
| `input` | `(-1,0,0)` | Left | `src` |
| `product` | `(1,0,0)` | Right | `dst_product` |
| `sawdust` | `(1,0,1)` | Right | `dst_sawdust` |
| `bark` | `(1,0,2)` | Right | `dst_bark` |
| `power` | `(0,0,2)` | Rear | 4000 FE, 120 FE/s intake |

Log sawing takes 180 FE and yields six matching Planks, one Sawdust and one Bark. Plank sawing takes 120 FE and yields six Sticks and one Sawdust. The Bark slot remains extractable in both cases. The single-input production code shared with the Sieve checks only required outputs and rolls back all changed stacks and FE metadata if a write fails. The controller spends at most 60 FE per live callback and may accept at most 60 FE per half-second power cycle. A resolved recipe signature includes the concrete input, input count, output roles and stacks, and FE cost. Recipe changes, incompatible input and cancellation clear invested work without refund.

Catch-up uses as much as 86400 seconds of elapsed game time and applies the same commit using persisted input, compatible work, stored FE and space in the required outputs. It excludes historical logistics, power and effects. Formed variants keep the original construction drops and use shared collision-safe restoration. See the [Task 09.3 report](tests/tier2p9_3/README.md) for audited yields, performance, saved-state checks, model regeneration and native client captures.

## 24. Handheld chainsaws and the Universal Tree API

### Manufacturing and tool state

`luantorio:chainsaw_t1`, `luantorio:chainsaw_t2` and `luantorio:chainsaw_t3` are nonstackable tools with four-node reach. Their `choppy` groupcap times come from the installed Minetest Game Diamond Axe and are divided by 1, 1.5 and 2, respectively. They have zero digging and punch wear and are excluded from generic tool repair. `luantorio:saw_chain` is a manufacturing component. The Electric Constructor makes one Saw Chain from two ordinary Iron Ingots (`default:steel_ingot`) for 320 FE.

| Tool | Craft grid from top to bottom |
| --- | --- |
| T1 | Iron Plate / Saw Chain / Iron Plate. Iron Gear / Bronze Bushing / Induction Coil. Empty / Insulating Substrate / Empty. |
| T2 | Chainsaw T1 / Steel Shaft / Reinforced Plate. |

Each ItemStack stores its schema version, identity, mode and resource balance. T2 stores integer Ethanol and its automatic refuel setting. A new tool starts in `whole_tree` mode with empty fuel. The other stable mode is `single`. A plain administrative stack initializes to zero resources at first interaction. A plain legacy T3 can also initialize when it receives electric charge. Craft prediction validates the source, and the craft callback uses the original ingredient snapshot. Upgrading T1 to T2 preserves the mode and identity and starts with an empty Ethanol tank.

Air right-click or sneak-right-click opens the graphical mode selector. Other right-clicks delegate to normal node interaction. Mode submissions require the exact recorded stack, wield list, slot and interact privilege. The handheld HUD shows the mode and resource balance only while the saw is held. The inventory, control forms and feedback are available in English and Russian. A positional cutting sound plays once after a successful primary cut.

### Cutting and power

| Tool | Primary or Single Block cut | Additional wood | Whole Tree foliage | Capacity |
| --- | ---: | ---: | ---: | ---: |
| T1 | Free | 10 fuel units | 1 fuel unit | 400 units per ordinary Coal Lump |
| T2 | 10 Ethanol units | 10 Ethanol units | 1 Ethanol unit | 4,000 units (10 L) |
| T3 (legacy) | 20 FE | 20 FE | 2 FE | 16,000 FE |

T1 accepts ordinary Coal Lumps from `main`. Preflight counts plain lumps and stored reserve. Per-node transactions consume a lump only when the reserve cannot cover the next successful cut. With no reserve or eligible coal, an otherwise authorized primary cut is free. A positive balance below the whole plan's cost blocks it. T2 uses Ethanol Canisters. Legacy T3 accepts up to 400 FE per second through the existing `luantorio.chargeable` adapter. The LV Charging Station retains its 2,000 FE buffer, 400 FE/s intake and manual-only slot. Charging takes place in its existing live timer.

Single Block uses Diamond Axe-compatible cutting times and ordinary drops. Whole Tree starts with an authorized lower-trunk cut and adds `(0.20 × extra logs + 0.025 × foliage nodes) ÷ tier speed` to the first block's base time. The tool handles held dig input through its use callback. The HUD shows cutting progress. A positional motor loop plays during the cut, and a scoped sound filter suppresses the engine's break sound for the chainsaw's own digs. A loose upper branch, marked log or ambiguous structure permits an ordinary eligible primary cut. A valid plan blocked by protection, unavailable data, limits or a positive but insufficient budget requires the player to choose Single Block for an ordinary cut. A T2 primary requires 10 Ethanol units and a legacy T3 primary requires 20 FE.

### Tree API

- `luantorio.trees.register_species(def)` declares a unique `id`, lists of exact registered `logs` and `leaves`, and optional `soil` selectors for exact nodes or `group:name`. `min_stem` accepts 2–8, `leaf_reach` 1–6, `rooting` accepts `column`, `buttressed` or `square`, and `diagonal = false` selects face-connected branches. `custom_log_dig = true` explicitly permits a wood callback that provides trustworthy ordinary results and notifications. Whole Tree foliage uses standard digging. Definitions register while mods load.
- `luantorio.trees.detect_tree(pos)` reads loaded map data and returns a status, ordered `logs` and `leaves`, counts and diagnostic metrics. A valid plan includes `root`, `species` and `ambiguous`. Each member records `pos`, `name` and `param2`. The first wood entry is the clicked primary. Detection has no resource or inventory side effects.
- `luantorio.trees.validate_plan(plan, player[, can_harvest])` rechecks node identity, provenance, metadata, protection and `can_dig` for each included member. Its optional `can_harvest(record, is_foliage)` predicate applies consumer-specific rules. `check_member(record, player)` revalidates one member for live execution. A successful validation is specific to the current world state.

Minetest Game's Apple, Jungle, Pine, Acacia and Aspen families have exact built-in registrations. A conventional addon namespace with one unclaimed `tree` group node and one `leaves` group node is paired automatically. Addons with several families, unusual soils, special root shapes or different callbacks need an explicit declaration. `luantorio:player_placed_tree_node` metadata records ordinary player placement of logs and foliage, including registered nonstandard species. The marker stores the node name. Normal replacement clears node metadata. World editors that use metadata-preserving replacements are responsible for clearing stale same-name placement records. The detector also reads Minetest Game's own placed-foliage `param2` convention. Historical unmarked log structures can still resemble trees.

### Ownership and harvest safety

A wood-only bounded traversal finds the stem and branches. A stable soil-supported column and compatible crown are required. Independent supported columns cause an ambiguous refusal. The Jungle rule admits short buttress columns around a dominant stem. Acacia allows a two-log stem because the installed schematic can omit three stem layers. Explicit square-root species can accept a complete 2×2 stem. The foliage graph visits only the selected family's foliage. A reverse pass starts from outside compatible wood and identifies shared foliage. Leaves reachable from both sides within the species reach are preserved. Distinct compatible branches are included through diagonal connectivity. Fruit nodes and attachments stay subject to their ordinary game behavior.

An accepted plan has at most 128 wooden nodes and 1,024 foliage nodes inside a Chebyshev radius of eight and a height of 32 nodes. Native buttresses may extend one node below the main root. The detector stops at 24,000 distinct node reads or 4,096 entries in any wave queue. A second foliage wave is the bounded neighbor inspection halo. The detector uses `get_node_or_nil`. Missing required boundary data stops detection without forcing mapblock loading.

The first press captures the resolved plan and checks available resources. The server checks continued dig input, aim, reach, wield slot and target while the cut advances. Release, loss of aim or a tool change cancels the cut and stops the motor. Once the timer elapses, the server stops the motor and revalidates the plan, permissions, protection and current resources. The first block, foliage, remaining wood and verified drops are processed in the same server operation, within the plan's limits. If a node callback invalidates the plan mid-harvest, earlier successful cuts and debits are retained.

Each node is revalidated and its charge reserved through the verified slot transaction before normal digging. A definitive failure refunds a reserved tool still identifiable in the player's inventory. A callback that removes or rewrites the reserved stack may make a safe refund impossible. ItemStack and map writes are separate engine operations. Stable identity and callback validation apply in live play and cannot make crash recovery atomic.

The regular engine drop calculation runs once. During exact authorized Whole Tree digs on standard nodes, a scoped `handle_node_drops` hook holds those results until removal succeeds. Foliage adds one matching item only if the ordinary list lacks it, preserving saplings and other outcomes. Exact items go into `main`. Any excess is grouped by complete ItemStack identity and dropped near the original player position. Ordinary single cuts retain the existing drop handler. Explicit custom wood callbacks retain their own ordinary delivery path. Protected and ambiguous foliage continue to follow the game's independent leaf-decay rules.

Luantorio does not depend on other forestry mods. See the [reference research](tests/tier2p9_5/research.md), [comparative measurements](tests/tier2p9_5/algorithm_comparison.md) and [implementation and verification report](tests/tier2p9_5/README.md).

## 25. Advanced and powder metallurgy

Molybdenite, Cobaltite and Wolframite scatter in `default:stone` at a lower limit of −31000 with cluster size 3. Molybdenite uses a −256 ceiling, scarcity 2744 and target of six ore nodes per cluster. Cobaltite uses −384, 4096 and five. Wolframite uses −512, 5832 and four. Molybdenite and Cobaltite inherit Gold Ore's `cracky = 2` and Wolframite inherits Diamond Ore's `cracky = 1`. Their matching ore nodes drop one lump. Each is explicitly eligible for geological excavation and costs two head units. In existing worlds, discover the minerals in newly generated underground terrain.

The Electric Crusher converts each ore block or lump into one corresponding crushed ore for 360 FE, 360 FE or 480 FE, respectively. The Industrial Sieve uses 120 FE per crushed ore to produce two Molybdenum, Cobalt or Tungsten Concentrates and one Gravel. Neither ordinary cooking nor Electric Smelter fallback provides a route from these ore blocks, lumps, crushed ores or concentrates to their metals. Cobalt Dust has a dedicated Electric Smelter recipe that produces one Cobalt Ingot for 320 FE. The Advanced Alloy Furnace turns eight industrial Steel Ingots and one Molybdenum Ingot into nine Molybdenum Steel Ingots for 2400 FE.

### Refractory Furnace

The 3×3×3 structure has 27 physical members. From bottom to top, its rows are `RRR/RRR/RRR`, `ICO/JBB/BBE`, and `BBB/BBB/BBB`, where R is Reinforced Casing and B is Refractory Casing. The controller C is front-center. I and J feed its `src_a` and `src_b` slots through the left face at local offsets (−1, 0, 0) and (−1, 0, 1). O exposes `dst` through the right face at (1, 0, 0). E is a rear MV inlet at (1, 0, 2). The layout and faces rotate together. The shaped controller recipe uses Reinforced Plates, an Induction Coil, Stamped Refractory Casings, a Reinforced Casing, Electrum Wires and the MV Assembler's Basic Control Circuit.

The controller owns three one-slot inventories, selected recipe, work, enable state and the 8000 FE buffer. It takes up to 160 FE per half-second MV cycle. The one-second timer invests at most 160 FE, including batches completed within the same callback. Complete inputs and room for the entire yield are required before spending. The shared batch transaction verifies inventory and metadata writes, rolls them back on failure, and invalidates the structure on failure. An uncertain rollback sets the recovery flag.

`luantorio.recipes.register_refractory(def)` takes a stable `id`, translated `label`, `input_a` and optional `input_b` tables with registered `items` and `count`, a complete output stack, and positive integer `energy` within the signed 32-bit limit. Costs can exceed the buffer through incremental work. `get_refractory(id)` and the `refractory` catalog return independent snapshots. Compatible work uses normalized recipe data and the actual identities of required inputs. A changed recipe signature gates invested work until cancellation. Existing unused Input B items stay visible and extractable. Insertion into unused B is rejected, and modifying that stock has no effect on work.

The graphical catalog exposes manual selection, ingredient and output counts, work, stored FE, live rate, duration, cancellation and maintenance. Disable and blockage pause spending while an intact furnace can still charge. Local catch-up uses up to 86400 eligible game seconds, compatible saved work, present ingredients, complete output space and stored FE. Historical network deliveries, extraction and effects are excluded. The stopped controller preserves compatible work until operation resumes.

| Recipe ID | Input A | Input B | Output | FE |
| --- | --- | --- | --- | ---: |
| `molybdenum_reduction` | 2 Molybdenum Concentrate | 1 Coal Coke | 2 Molybdenum Ingots | 1600 |
| `cobalt_reduction` | 2 Cobalt Concentrate | 1 Coal Coke | 2 Cobalt Dust | 1280 |
| `tungsten_reduction` | 2 Tungsten Concentrate | 1 Coal Coke | 2 Tungsten Dust | 2400 |
| `tungsten_sintering` | 1 Tungsten Dust | — | 1 Tungsten Ingot | 960 |
| `tungsten_carbide` | 2 Tungsten Dust | 1 Coal Dust | 2 Tungsten Carbide Powder | 1600 |
| `cemented_carbide` | 8 Tungsten Carbide Powder | 1 Cobalt Dust | 8 Cemented Carbide | 3200 |

### Components and formed presentation

The Electric Constructor makes Molybdenum Steel Plates, Shafts and Gears, Tungsten Rods and Wires, and Carbide Cutting Inserts. The latter consume Cemented Carbide. The MV Assembler makes Heavy-Duty Bearings with Bronze Bushings, Tungsten Heating Elements and Carbide Drill Heads. The Carbide head lasts 3600 units on all tiers and uses the existing replacement, charging, upgrade and ItemStack persistence paths.

The model has 27 formed mappings and an active controller with the same mesh and boxes. The controller swaps to its amber inspection slit and lit panel on live work and uses the existing smelter sound with a short particle near the front. Collision-aware release restores the original construction blocks and orientations. Regenerate with `python -m tools.multiblock_modeler build refractory_furnace` and `python tools/generate_metallurgy_media.py`. The report records geology counts, real balances from the factory fixture, independent export validation, and client images. [Verification and recipe details](tests/tier2p9_6/README.md)

## 26. MV Gantry Quarry and Filter Splitter

The 5×3×3 Quarry uses the layers `SSSSS/SSSSS/SSSSS`, `RRCRO/R...R/RRERR`, and `R...R/R...R/RRRRR`, bottom to top and front to back. S is Industrial Casing and R is Reinforced Casing. There are 36 physical members and nine reserved air positions. C is the front-center controller. O exposes item output to the right at local (2, 0, 0). E is MV input facing the rear at (0, 0, 2). The controller holds 16000 FE with a 320 FE/s MV intake and sixteen output slots. It invests up to 160 FE and examines up to 32 coordinates per live one-second callback.

The controller crafting grid uses Molybdenum Steel Plate / Industrial Drill Bit / Molybdenum Steel Plate, Heavy-Duty Bearing / Reinforced Casing / Gearbox, and Servo Motor / Basic Control Circuit / Servo Motor. The permanent Drill Bit is made in the MV Assembler from a Molybdenum Steel Shaft and four Carbide Cutting Inserts for 1920 FE. A vertical Iron Rod, Copper Wire, and Iron Plate craft yields four Quarry Markers.

### Area and excavation

Form the Quarry with the Factory Wrench. Put all four markers at the controller elevation, choose Link Markers in the controller, and right-click each marker with the wrench in any order. Confirm the calculated region and press Start. At rotation zero the near excavation row is local Z = −2, with a 3–9-node length extending toward negative Z. Local X begins at `-floor(width/2)` with width 3–9. Even widths extend one node farther left. Markers sit one node outside each corner. The first layer is one node below the markers. Depth runs from 1 through 32. The region, marker layout, and port faces rotate together. The boundary display expires and places no terrain.

Sessions bind the owner's name, controller UID, instance and generation, and all four selected marker UIDs. The persistent spatial index maps reserved cuboids and markers to controller identity. It blocks conflicts with installed structures and other reservations. Pause, waiting, and completed passes keep reservations. Release Area and unforming release them. The current region and excavation resources stay with the controller. A new confirmed configuration or a manual rescan resets the cursor without refunding spent work. Traversal version 1 descends world-Y layers. It visits intersecting mapblocks in Z then X order and uses alternate X directions on consecutive world-Z rows within each block. The persisted zero-based cursor determines the exact next position.

### Mining and safety

`luantorio.mining.register_material` adds vetted standard-dig nodes to the exact-name geological whitelist. `inspect` validates the node and its side effects. `prepare` evaluates the ordinary drop once and reuses a compatible saved result. `execute` rechecks the prepared target and current authorization before removing it. Soil, Sand and Gravel cost 40 FE, Stone 80 FE, ore 160 FE and Obsidian 240 FE. Air and vanilla Water, River Water and Lava of both forms are free skips. Excavation never generates items for skipped nodes. An unsupported solid stops the cursor.

The adapter uses the installed node's ordinary drop definition, synchronous removal, and the engine falling check. It evaluates adjacent attachments and panes, bounded falling columns and landing paths, and immediate liquid exposure. Compatible external callbacks can register an automated observer. Player-only callbacks are excluded from autonomous execution, and unaudited dig hooks block it. Unsupported callbacks, timers, metadata and uncertain support paths stop the Quarry. The Quarry rechecks the persisted owner's interact permission and node protection. Protection mods must supply a strict `register_authorizer` adapter for offline authorization. The preflight uses no player ObjectRef. Previously unmarked buildings made of geological blocks can resemble natural terrain. Ordinary player placement marks supported geology in node metadata. Normal falling and liquid behavior can reshape the pit after a cut.

The entire saved drop must fit the controller output before any new work. FE and invested work are separate. A 240 FE target can carry 160 FE of work into the next live callback and leave 80 FE of that callback for a subsequent target. Before removal, the controller writes a bounded interruption record. Confirmed removal credits verified output, FE and cursor writes, then clears the record. A definite failure leaves the cursor. An uncertain interruption stops the machine and quarantines the pass until the owner inspects and abandons it. Normal saves preserve the exact cursor and prepared result. Independent mapblock and ModStorage writes prevent unconditional crash atomicity.

### Autonomous loading

`luantorio.maploading` normalizes positions to 16³ mapblocks with floor division. Its request, acquire, preload and release functions manage engine transient references by placement and activation identity. Shared owners retain one engine reference. The per-Quarry budget is up to eight stationary blocks, the current excavation block and one data-only preload. The bounded manager stages activation groups serially and rolls back incomplete groups on failure. Defaults are 64 active blocks, four acquisition or preload operations per cycle, and five seconds before retry. The engine timeout and forceload settings still apply.

Existing data is read with `core.load_area`. Before requesting a transient engine reference, the manager requires resident data throughout the block and rejects ignore cells. Production also requires the exact target in an active mapblock. The Quarry never calls `emerge_area`. On ordinary restart the bounded discovery index revalidates the saved placement and resumes its live one-second timer with its saved progress. The Quarry has no catch-up handler. Waiting for energy, output space or available terrain releases the excavation lease. Pause, completion and structural failure release station leases. Activation covers only the Quarry and current excavation window. Put generators and output machinery close enough to be in those blocks or independently keep them active.

### Presentation and sorting

The stationary model uses 36 formed mappings and an active controller with the same geometry. The external frame aligns with the markers. A bridge, trolley, scaled shaft, and rotating bit follow the authoritative target. These five optional objects exist only for nearby viewers during work and have no inventory, persistence or collision. The operating panel displays marker and cursor information, power, work, leases and blockage. The boundary view uses temporary particles.

The Filter Splitter has a rear input, exact-name lists of up to sixteen entries for the left and right routes, and a forward route for unmatched items. Its crafting grid uses Iron Plates around a Basic Control Circuit, Servo Motors around an ordinary Splitter, and an Electrum Wire below. Each item matches at most one list. The authorized interface configures names and shows item icons without consuming items. The junction keeps no item inventory and enforces a single 125 ms interval across all successful transfers. A blocked chosen destination rejects the transfer. T1 and T2 retain their existing source and destination timing and queue ownership. [Verification, model previews and client screenshots](tests/tier2p9_7/README.md)

## 27. Organic fertilizers and fertile soil

The Electric Constructor converts four Mulch to one Organic Fertilizer for 120 FE at 50 FE/s. The ordinary shapeless recipe combines two Organic Fertilizer with one Saltpeter Dust for two Enriched Fertilizer. Both fertilizer items stack to 99. Only the Constructor produces Organic Fertilizer.

| Fertilizer | Apply or craft cost | Untilled / dry / wet node suffixes | Capacity | Wet growth rate |
| --- | ---: | --- | ---: | ---: |
| Mulch | 4 | `mulched_dirt`, `mulched_soil`, `mulched_soil_wet` | 16 | 1.5× |
| Organic Fertilizer | 2 | `fertilized_dirt`, `fertilized_soil`, `fertilized_soil_wet` | 32 | 2× |
| Enriched Fertilizer | 4 | `enriched_dirt`, `enriched_soil`, `enriched_soil_wet` | 64 | 3× |

The three soil recipes combine one ordinary Dirt with the listed fertilizer quantity. Untilled fertile dirt items are plain stackable nodes. Player placement initializes the full capacity. All nine placed nodes drop one ordinary Dirt and carry no fertility in their drops. Wet and dry farmland are hidden construction states. The world stores the integer balance as `luantorio:fertility` in the soil node. Missing, invalid and exhausted balances revert to the appropriate ordinary dirt or farmland without refilling. The normalizer runs on load for the nine registered nodes.

Right-click with a fertilizer to apply it to ordinary Dirt, standard dry or wet farmland, or an existing fertile equivalent. Use the same material for a refill or a stronger one for an upgrade. Existing cultivation and hydration are preserved. The transaction verifies an online player, interact privileges, protection, reach, a plain material stack at the current wield slot, quantity and the soil snapshot. A successful survival application commits the exact debit. Creative mode requires the appropriate held stack and quantity and leaves it in the inventory. Same-level full soil, downgrades and protected targets leave the stack untouched.

### Agriculture API

| Method | Contract |
| --- | --- |
| `register_soil(def)` | Load-time registry for an ID, numeric level, capacity and multiplier, a material and cost, and registered `nodes.base`, `nodes.dry` and `nodes.wet` names. Provider adapters own placement and transitions. |
| `register_crop(def)` | Records a unique ID, seed and ordered stage names. Validates the registered `next_plant` chain. The provider adapter installs callbacks for verified crops. |
| `get_fertility(pos)` | Returns a snapshot of node, state, level, amount, capacity and effective multiplier, or `nil` and a reason. |
| `get_growth_multiplier(pos)` | Returns the multiplier for valid wet supported soil, or 1. |
| `get_provider()` | Returns the selected provider identifier and a boolean indicating whether fertilization is enabled. |
| `fertilize(pos, context)` | Takes a `context.player` and its exact `context.stack`. Returns `true` and the updated wielded ItemStack after committing, or `false` and a reason. |
| `consume_fertility(pos, 1, context)` | Requires an internal one-use growth authorization and a confirmed stage transition. A caller cannot debit arbitrary nodes through this method. |

### Farming and persistence

The Standard Farming adapter uses Minetest Game's original Wheat and Cotton timers, validated stage chains and unmodified growth checks. Germination keeps the ordinary timer. After a successful callback, the adapter shortens the provider's newly sampled 166–286 second timer for an eligible wet-soil crop. It records the current stage, original interval and multiplier in `luantorio:crop_schedule` on the crop. Fertilization leaves any interval already running undisturbed. If an accelerated timer fires early and its supporting soil can no longer sustain its scheduled rate, it waits the remaining ordinary interval. Failed growth uses the provider retry interval and consumes no fertility. For an eligible shortened interval, the confirmed transition debits exactly one nutrient unit, including a callback serviced later than its deadline. Exhaustion leaves the crop intact and its next timer ordinary. Choice of fertilizer never changes crop drops.

The Standard Farming hoe and hydration integration preserves the provider's tool wear, water radius, wet/dry groups and reversion rules. Soil swaps preserve unrelated metadata, inventories, timers and relevant node parameters. The adapter updates matching geological placement marks with the new node name. Marked ordinary tilling, farmland reversion, grass and snow transitions preserve that mark. Custom infotext is preserved. Fertility presentation uses owned infotext only where no other display takes precedence. The Quarry has no entries for fertile nodes and rejects a marked ordinary replacement as placed geology.

The Farming Redo adapter verifies the Farming provider's registered functions, soil definitions and hydration ABM. It enables the same fertilizer items, craft recipes, hydration and nutrient balances with Farming Redo release 2026-11-25. Ordinary hoes and the Hoe Bomb preserve fertility when tilling. The growth adapter checks the stock native stage definitions for Wheat, Cotton, Corn, Potato, Beetroot, Barley, Oat, Rye and Rice when registered. Native germination and the first directly planted interval run at their ordinary rate. Later shortened timers delegate to the native growth checks, cap the callback at one stage and debit one nutrient after confirming that stage. Ordinary timers retain the native elapsed-time behavior. Bonemeal growth leaves fertility unchanged. Grapes on trellises, Tomatoes on stakes and other unaudited growth paths use their provider's ordinary behavior. An unsupported provider leaves valid existing fertility dormant. [Farming Redo release](https://content.luanti.org/packages/TenPlus1/farming/releases/39959/)

Agriculture adds no global step, mapblock leases, background catch-up process or permanent entities. Standard node timers persist through ordinary restart and mapblock reload. The transaction runs synchronously. An abrupt crash can persist the soil and crop mapblocks independently near their boundary, and player inventories and mapblocks are also saved separately. The [Task 10 verification](tests/tier2p10/README.md) records natural and controlled timing, native client checks and the industrial fixtures. [Luanti 5.18.1 Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md)

## 28. Ethanol production and portable fuel

The Universal Fluid API registers `ethanol` as an integer-liter fluid. Brass Pipes, tanks, pumps and valves use their ordinary shared scheduler and conservation rules. Ethanol Buckets and Ethanol Canisters are sealed inventory items. [Task 10.1 specification](Tier2p10.1.md)

### Fermenter

The Fermenter uses the shared single-input multiblock processor and twelve position-specific formed meshes. With the controller cell `C` on the lower layer facing the player, its two front-to-back rows are `ICO/WEP` on the lower layer and `SSS/SSS` above. `S` is Industrial Casing, `I` and `O` are the left item input and right residue output, `W` is the left Water input, `E` is the rear LV input, and `P` is the right Ethanol output. The controller owns a 4000 FE buffer, two one-slot inventories and two independent 50 L tanks. It accepts 80 FE/s and spends at most 40 FE per live one-second callback. Both fluid ports have independent 4 L/s limits and validate live bindings. A ready batch reserves all ingredients and full space for both outputs. Completion commits both tank changes, source and residue stacks and work in one guarded transaction. Catch-up spends only locally saved resources and uses the existing 86400-second eligible cap. The work state is bound to the exact recipe signature.

`luantorio.recipes.register_fermenting(def)` declares a unique ID, label, one exact registered input, integer input quantity, Water input, Ethanol output, FE cost and optional plain inventory byproduct. `get_fermenting(id)`, `get_fermenting_for_input(name)` and the read-only `fermenting` catalog return separate snapshots. Recipe lookups are exact. Available feedstocks and their counts are listed in the [verification report](tests/tier2p10/biofuel/README.md).

### Containers and Fluid Filler

`luantorio.fluid_containers.register(def)` associates an exact empty item, filled item and registered fluid with an integer capacity, plus optional supported directions. `get(id)`, `inspect(stack)` and `filling_result(stack, fluid_id)` resolve the registered definitions. Exact names, wear, metadata and available total volume govern exchange. A manual exchange checks access and interact privilege, plans a destination for the returned container and commits the exact tank and inventory updates together. The existing Water Bucket is 10 L, River Water is a 10 L drain-only input into a tank, Ethanol Buckets are 10 L and Ethanol Canisters are 5 L. Farming Redo's verified glass bottle path uses one liter. The Constructor makes Empty Fuel Canisters from two Iron Plates at 160 FE each. Inspect and open ordinary tanks for manual container transfers.

The single-block Fluid Filler owns one input slot, one output slot, a 50 L tank and 2000 FE. Its left face accepts items, the right face outputs items and the top accepts up to 80 FE/s of LV. Fill mode accepts fluid at the rear and produces full containers. Drain mode only emits fluid at the front and returns empty containers. At most 40 FE is spent per live callback, at 10 FE/L. The machine reserves room for the entire container and output stack. Mode changes preserve stored resources and reset incompatible work. The interface exposes the fluid gauge, mode, work, FE, remaining capacity and tank access.

### Portable fuel and saved tools

T2 tools use schema 2 with a 4000-unit tank. One liter represents 400 units. Each ordinary canister supplies 2000 units and returns its empty counterpart. Maintenance supports manual refill and an automatic refill setting. Automatic refill uses ordinary full canisters from the main inventory and runs only as needed for a cut. Both modes check the exact held tool and reserve return space. Each successful drill or wood cut spends 10 units. Whole Tree foliage spends one. Whole Tree checks the complete tree and eligible fuel before the first block's delay and rechecks before completing the cut. Drills may stop when the available budget covers only part of the selected area.

Existing version 1 T2 tools load with the same identity, mode, head and remaining durability, plus an initially empty Ethanol tank. The old FE balance is retired. Migration applies to the actual ItemStack on interaction. The T3 IDs and LV Charging Station remain for existing worlds, including their inventories, fill levels and electrical contracts. Tier 3 will provide new survival access. [Biofuel verification, migration and balance](tests/tier2p10/biofuel/README.md)
