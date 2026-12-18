# Fluids, containers and Ethanol

[Architecture index](README.md)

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

#### Railway Station T2 intake

The station supplies an allocator-only view with whole-liter free capacity and an Ethanol filter. The shared allocator retains the source and station limits. A guarded endpoint callback checks the live pipe face, segment ID and revision, station placement ID and revision, both balances and owner protection. Other code accesses the station through its railway record and owner controls.

A train's stop policy gates only automatic locomotive transfers. The station may still accept whole liters while a train waits for minimum dwell or after a timeout. Locomotive refueling shares the railway checkpoint, preserves fractional fuel at 400 units/L and runs alongside either cargo phase. A closed visit cannot consume a later delivery.

The railway checkpoints a prepared intake before the pipe debits. The pipe checkpoints the debit with a receipt and holds transfers and topology changes that would destroy its evidence. The railway credits the same intent once, then the fluid checkpoint marks the receipt finished. Successful completion retires the intent and releases the hold. Startup holds finished receipts until the validated railway records identify which intents still require settlement. A confirmed rejected debit leaves the source unchanged. An observed debit with an uncredited destination can be settled from the receipt after restart. An ambiguous save latches a recovery hold. An unresolved intent blocks further consumption or teardown of that station buffer. StorageRef readback verifies the value visible to Lua. Engine saves of node metadata, player inventories and ModStorage remain separate.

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

The Fluid Tank shows its approximate fill on all four sides using eight filled levels and the registered fluid color. Empty tanks show unlit gauges. A single temporary overlay per filled tank updates after storage commits and is rebuilt from the stored volume when a mapblock activates. The tank form shows exact liters. [In-world Fluid Tank gauges](../../screenshots/fluid-tank-gauge.jpg).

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

## 28. Ethanol production and portable fuel

The Universal Fluid API registers `ethanol` as an integer-liter fluid. Brass Pipes, tanks, pumps and valves use their ordinary shared scheduler and conservation rules. Ethanol Buckets and Ethanol Canisters are sealed inventory items. Task 10.1 specification (`Tier2p10.1.md`, absent from this checkout)

### Fermenter

The Fermenter uses the shared single-input multiblock processor and twelve position-specific formed meshes. With the controller cell `C` on the lower layer facing the player, its two front-to-back rows are `ICO/WEP` on the lower layer and `SSS/SSS` above. `S` is Industrial Casing, `I` and `O` are the left item input and right residue output, `W` is the left Water input, `E` is the rear LV input, and `P` is the right Ethanol output. The controller owns a 4000 FE buffer, two one-slot inventories and two independent 50 L tanks. It accepts 80 FE/s and spends at most 40 FE per live one-second callback. Both fluid ports have independent 4 L/s limits and validate live bindings. A ready batch reserves all ingredients and full space for both outputs. Completion commits both tank changes, source and residue stacks and work in one guarded transaction. Catch-up spends only locally saved resources and uses the existing 86400-second eligible cap. The work state is bound to the exact recipe signature.

`luantorio.recipes.register_fermenting(def)` declares a unique ID, label, one exact registered input, integer input quantity, Water input, Ethanol output, FE cost and optional plain inventory byproduct. `get_fermenting(id)`, `get_fermenting_for_input(name)` and the read-only `fermenting` catalog return separate snapshots. Recipe lookups are exact. Available feedstocks and their counts are listed in the [verification report](../../tests/tier2p10/biofuel/README.md).

### Containers and Fluid Filler

`luantorio.fluid_containers.register(def)` associates an exact empty item, filled item and registered fluid with an integer capacity, plus optional supported directions. `get(id)`, `inspect(stack)` and `filling_result(stack, fluid_id)` resolve the registered definitions. Exact names, wear, metadata and available total volume govern exchange. A manual exchange checks access and interact privilege, plans a destination for the returned container and commits the exact tank and inventory updates together. The existing Water Bucket is 10 L, River Water is a 10 L drain-only input into a tank, Ethanol Buckets are 10 L and Ethanol Canisters are 5 L. Farming Redo's verified glass bottle path uses one liter. The Constructor makes Empty Fuel Canisters from two Iron Plates at 160 FE each. Inspect and open ordinary tanks for manual container transfers.

The single-block Fluid Filler owns one input slot, one output slot, a 50 L tank and 2000 FE. Its left face accepts items, the right face outputs items and the top accepts up to 80 FE/s of LV. Fill mode accepts fluid at the rear and produces full containers. Drain mode only emits fluid at the front and returns empty containers. At most 40 FE is spent per live callback, at 10 FE/L. The machine reserves room for the entire container and output stack. Mode changes preserve stored resources and reset incompatible work. The interface exposes the fluid gauge, mode, work, FE, remaining capacity and tank access.

### Portable fuel and saved tools

The tool-specific cut and charging contracts are in [Handheld tools](tools.md).

T2 tools use schema 2 with a 4000-unit tank. One liter represents 400 units. Each ordinary canister supplies 2000 units and returns its empty counterpart. Maintenance supports manual refill and an automatic refill setting. Automatic refill uses ordinary full canisters from the main inventory and runs only as needed for a cut. Both modes check the exact held tool and reserve return space. Each successful drill or wood cut spends 10 units. Whole Tree foliage spends one. Whole Tree checks the complete tree and eligible fuel before the first block's delay and rechecks before completing the cut. Drills may stop when the available budget covers only part of the selected area.

Existing version 1 T2 tools load with the same identity, mode, head and remaining durability, plus an initially empty Ethanol tank. The old FE balance is retired. Migration applies to the actual ItemStack on interaction. The T3 IDs and LV Charging Station remain for existing worlds, including their inventories, fill levels and electrical contracts. Tier 3 will provide new survival access. [Biofuel verification, migration and balance](../../tests/tier2p10/biofuel/README.md)
