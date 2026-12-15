# Energy

[Architecture index](README.md)

## 7. LV and MV Electricity

LV (Tier 1) and MV (Tier 2) share the [Universal Energy API](../../api_energy.lua). Grids connect orthogonal, same-tier neighbors whose faces agree. A device's tier governs compatibility. One FE is the same amount of energy in either tier. Cables and ports hold zero FE. Cable throughput is determined by the connected equipment.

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
