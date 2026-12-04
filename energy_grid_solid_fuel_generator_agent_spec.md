# Luantorio: Virtual Energy Grid & Tier 1 Solid-Fuel Generator — AI Agent Specification

This document provides complete, self-contained implementation instructions for an AI coding agent to build the virtual energy network (`luantorio.energy`), LV copper cables (`luantorio:cable_lv`), and the Tier 1 Solid-Fuel Generator (`luantorio:solid_generator`) for the Luanti mod `luantorio`.

---

## 1. Global Coding Standards & Engine Constraints

Follow these rules strictly across all created and modified files:

*   **Engine Namespace:** Always use `core.*` (never the legacy `minetest.*` alias).
*   **Language Policy:** All Lua code, identifiers, comments, node descriptions, `infotext`, chat messages, and formspec labels must be strictly in **English**.
*   **Localization:** Wrap all user-facing strings in `local S = core.get_translator("luantorio")`.
*   **JSON Serialization Safety (`mod_storage`):** Luanti's `core.write_json()` serializes empty Lua tables `{}` as JSON `null`, which `core.parse_json()` returns as `nil`. Always sanitize nested tables immediately after loading from `mod_storage` (e.g., `grid.generators = grid.generators or {}`).
*   **Unloaded Chunks (`ignore`):** `core.get_node(pos)` returns `{name = "ignore", param1 = 0, param2 = 0}` for unloaded mapblocks. Never crash or delete a node from a grid when encountering `"ignore"` during a tick; simply skip it until its chunk is loaded.
*   **Position Hashing:** Use `core.hash_node_position(pos)` for all `visited` lookup sets in BFS algorithms.
*   **Node State Swapping:** Use `core.swap_node(pos, {name = ..., param2 = node.param2})` when toggling active/idle states so metadata and inventories remain intact without firing `on_construct` / `on_destruct`.
*   **Protection Compliance:** Check `core.is_protected(pos, player_name)` (and call `core.record_protection_violation(pos, player_name)`) in `can_dig` and `allow_metadata_inventory_*` callbacks.

---

## 2. Module Load Order (`init.lua`)

Update `init.lua` to load the new modules in this exact dependency order:

| Load Order | File Name | Responsibility |
| :--- | :--- | :--- |
| **1** | `api_storage.lua` | Universal storage API (update `insert` for generator fuel auto-loading) |
| **2** | `api_conveyor.lua` | Virtual conveyor pipelines (unchanged) |
| **3** | `api_energy.lua` | **[NEW]** Energy node registry, BFS grid topology, `mod_storage`, `globalstep` balancer |
| **4** | `cache.lua` | Multiblock Cache (unchanged) |
| **5** | `strongbox.lua` | Strongbox chest (unchanged) |
| **6** | `conveyor.lua` | Conveyor belt node (unchanged) |
| **7** | `cable.lua` | **[NEW]** Tier 1 LV Copper Cable (`luantorio:cable_lv`) |
| **8** | `solid_generator.lua` | **[NEW]** Tier 1 Solid-Fuel Generator (`luantorio:solid_generator` + `_active`) |

---

## 3. Core Energy Grid API (`api_energy.lua`)

### Architecture Overview
*   **Energy Unit:** `FE` (Factory Energy), stored and transferred strictly as **integers**. Rates are defined in `FE/s`.
*   **Buffer Decoupling:**
    *   **Cables** are completely passive (no timers, no energy buffers).
    *   **Generators and Consumers** run their own `core.get_node_timer(pos)` and manage a local buffer in `meta:get_int("energy")`. Timers stop when idle.
    *   **Grid Core (`api_energy.lua`)** knows nothing about fuel or recipes. On each `globalstep`, it transfers integer `FE` between loaded generator buffers, consumer buffers, and storage (battery) buffers within each virtual grid.
*   **Tier Isolation:** Adjacent energy nodes of the same `tier` form a single connected component via 6-way orthogonal BFS, ensuring every node belongs to at most one `grid_id`.

### Node Registry Contract
```lua
luantorio = luantorio or {}
luantorio.energy = {}
luantorio.energy.nodes = {}      -- Registered specs keyed by node_name
luantorio.energy.grids = {}      -- Active virtual grids keyed by grid_id
luantorio.energy.next_id = 1     -- Monotonic counter persisted in mod_storage

-- Registration signature:
-- luantorio.energy.register_node(node_name, {
--     role = "cable" | "generator" | "consumer" | "storage",
--     tier = 1,                  -- 1 = LV, 2 = MV, 3 = HV
--     capacity = 5000,           -- Internal buffer capacity in FE (0 for cables)
--     max_input = 0,             -- Max FE/s accepted from the grid
--     max_output = 80,           -- Max FE/s supplied to the grid
--     on_energy_received = function(pos, amount) end, -- Optional wake-up hook for consumers
--     on_energy_drawn = function(pos, amount) end,    -- Optional wake-up hook for generators
-- })
```

### Grid Data Structure
Persisted in `core.get_mod_storage()` under keys `"energy_grids"` (JSON) and `"energy_next_id"` (int):

```lua
luantorio.energy.grids[grid_id] = {
    id = "grid_1",
    tier = 1,
    generators = { {x = 0, y = 0, z = 0}, ... },
    consumers  = { {x = 0, y = 0, z = 0}, ... },
    storages   = { {x = 0, y = 0, z = 0}, ... },
    cable_count = 0,
    last_supply = 0,        -- FE/s offered during last tick
    last_demand = 0,        -- FE/s requested during last tick
    satisfaction = 1.0,     -- 0.0 .. 1.0
    total_stored = 0,       -- Sum of FE in loaded storages
    total_storage_cap = 0,  -- Sum of capacity of loaded storages
}
```
On mod load, iterate over all loaded grids and sanitize `grid.generators`, `grid.consumers`, and `grid.storages` with `or {}`.

### Topology Functions
1.  **`luantorio.energy.rebuild_grid_at(start_pos, external_visited)`**:
    *   Verify `node.name` at `start_pos` exists in `luantorio.energy.nodes`. Return `nil` otherwise.
    *   Run a 6-way orthogonal BFS from `start_pos`, traversing only nodes registered in `luantorio.energy.nodes` with matching `spec.tier`.
    *   Collect all previously assigned `old_id = meta:get_string("energy_grid_id")` encountered during traversal and delete `luantorio.energy.grids[old_id] = nil` (prevents ghost grids).
    *   Generate a fresh `grid_id = "grid_" .. luantorio.energy.next_id`, increment `next_id`, and populate `generators`, `consumers`, `storages`, and `cable_count`.
    *   Write `meta:set_string("energy_grid_id", grid_id)` to every node in the component.
    *   If `external_visited` is provided, mark all traversed position hashes in it.
    *   Save to `mod_storage` and return `grid_id`.
2.  **`luantorio.energy.on_node_placed(pos)`**:
    *   Calls `luantorio.energy.rebuild_grid_at(pos)`.
3.  **`luantorio.energy.on_node_removed(pos, oldmetadata)`**:
    *   Read `old_id = oldmetadata.energy_grid_id or (oldmetadata.fields and oldmetadata.fields.energy_grid_id)`.
    *   If `old_id` is non-empty, delete `luantorio.energy.grids[old_id] = nil`.
    *   Initialize `local rebuilt_visited = {}`. Iterate over the 6 orthogonal neighbors of `pos`. For each neighbor whose `node.name` is in `luantorio.energy.nodes` and whose hash is not in `rebuilt_visited`, call `luantorio.energy.rebuild_grid_at(npos, rebuilt_visited)`. This cleanly splits disconnected sub-grids without redundant BFS passes.
    *   Save to `mod_storage`.

### Globalstep Balancing Algorithm (`core.register_globalstep`)
Run at `TICK_SEC = 0.5` (2 ticks per second). Convert rates to integer FE per tick via `math.floor(rate * TICK_SEC)`.

For each `grid` in `luantorio.energy.grids`:
1.  **Collect Supply (`generators`):**
    *   Skip if `core.get_node(pos).name == "ignore"` or not registered as `"generator"`.
    *   `energy = meta:get_int("energy")`.
    *   `offer = math.min(energy, math.floor(spec.max_output * TICK_SEC))`.
    *   If `offer > 0`, add `{pos, meta, spec, energy, offer}` to `active_gens` and sum `total_supply`.
2.  **Collect Demand (`consumers`):**
    *   Skip if `"ignore"` or not registered as `"consumer"`.
    *   `free = math.max(0, spec.capacity - energy)`.
    *   `want = math.min(free, math.floor(spec.max_input * TICK_SEC))`.
    *   If `want > 0`, add `{pos, meta, spec, energy, want}` to `active_cons` and sum `total_demand`.
3.  **Collect Storage State (`storages`):**
    *   Skip if `"ignore"` or not registered as `"storage"`.
    *   Compute `can_absorb = math.min(spec.capacity - energy, math.floor(spec.max_input * TICK_SEC))` and `can_provide = math.min(energy, math.floor(spec.max_output * TICK_SEC))`.
    *   Accumulate `total_stored` and `total_storage_cap`.
4.  **Balance Energy:**
    *   **Case A — Surplus or Exact Match (`total_supply >= total_demand`):**
        *   `satisfaction = 1.0`.
        *   Give every consumer 100% of its `want`.
        *   Distribute `surplus = total_supply - total_demand` into `storages` up to `can_absorb`.
        *   Compute `total_drawn = total_demand + total_stored_added`. Deduct `total_drawn` proportionally from `active_gens` based on their `offer` (distribute integer division remainder 1 FE at a time so no FE is lost).
    *   **Case B — Deficit (`total_supply < total_demand`):**
        *   `deficit = total_demand - total_supply`.
        *   Draw `from_batteries = math.min(deficit, total_battery_provide)` proportionally from `storages` based on `can_provide`.
        *   Deduct 100% of `offer` from all `active_gens`.
        *   `available = total_supply + from_batteries`.
        *   `satisfaction = (total_demand > 0) and (available / total_demand) or 1.0`.
        *   Distribute `available` proportionally to `active_cons` (`math.floor(want * satisfaction)` + 1 FE remainder distribution).
5.  **Apply Metadata & Fire Hooks:**
    *   Update `meta:set_int("energy", ...)` for all modified nodes.
    *   Call `spec.on_energy_received(pos, added)` for consumers that received `added > 0`.
    *   Call `spec.on_energy_drawn(pos, drawn)` for generators that supplied `drawn > 0`.
    *   Update grid diagnostics: `grid.last_supply = math.floor(total_supply / TICK_SEC)`, `grid.last_demand = math.floor(total_demand / TICK_SEC)`, `grid.satisfaction = satisfaction`, `grid.total_stored`, `grid.total_storage_cap`.

---

## 4. LV Copper Cable (`cable.lua`)

*   **Node Name:** `luantorio:cable_lv`
*   **Description:** `S("LV Copper Cable")`
*   **Visuals & Nodebox:**
    *   `drawtype = "nodebox"`, `paramtype = "light"`
    *   `tiles = {"luantorio_cable_lv.png"}` (placeholder texture required at `textures/luantorio_cable_lv.png`)
    *   `groups = {cracky = 3, oddly_breakable_by_hand = 1, luantorio_energy_lv = 1, luantorio_cable = 1}`
    *   `connects_to = {"group:luantorio_energy_lv"}`
    *   `node_box` with `type = "connected"`:
        *   `fixed = {-0.125, -0.125, -0.125, 0.125, 0.125, 0.125}`
        *   `connect_top = {-0.125, 0.125, -0.125, 0.125, 0.5, 0.125}`
        *   `connect_bottom = {-0.125, -0.5, -0.125, 0.125, -0.125, 0.125}`
        *   `connect_front = {-0.125, -0.125, -0.5, 0.125, 0.125, -0.125}`
        *   `connect_back = {-0.125, -0.125, 0.125, 0.125, 0.125, 0.5}`
        *   `connect_left = {-0.5, -0.125, -0.125, -0.125, 0.125, 0.125}`
        *   `connect_right = {0.125, -0.125, -0.125, 0.5, 0.125, 0.125}`
*   **Callbacks:**
    *   `after_place_node`: `luantorio.energy.on_node_placed(pos)`
    *   `after_dig_node`: `luantorio.energy.on_node_removed(pos, oldmetadata)`
    *   `on_rightclick`: Send a chat message to the clicking player with grid diagnostics: `Grid ID`, `Supply (FE/s)`, `Demand (FE/s)`, `Satisfaction (%)`, and `Stored (FE / Cap)`.
*   **Energy Registration:** `role = "cable"`, `tier = 1`, `capacity = 0`, `max_input = 0`, `max_output = 0`.

---

## 5. Tier 1 Solid-Fuel Generator (`solid_generator.lua`)

A low-efficiency early-game single-block generator that burns any registered Luanti fuel item.

### Balance Constants
```lua
local GEN_RATE = 40       -- FE generated per second while burning
local MAX_ENERGY = 5000   -- Internal FE buffer
local MAX_OUTPUT = 80     -- Max FE/s pushed to the grid
```
*Design Note (Intentional Low Efficiency):* Once a fuel item starts burning, it continues burning until `burn_time` reaches 0 even if `energy == MAX_ENERGY` (excess energy is wasted as heat). A new fuel item is only consumed when `burn_time <= 0` and `energy < MAX_ENERGY`.

### Dual Node Registration
*   **Idle Node:** `luantorio:solid_generator`
    *   `paramtype2 = "facedir"`
    *   `groups = {cracky = 2, luantorio_energy_lv = 1}`
    *   Static front texture (`luantorio_solid_generator_front.png`).
*   **Active Node:** `luantorio:solid_generator_active`
    *   `paramtype2 = "facedir"`, `light_source = 8`, `drop = "luantorio:solid_generator"`
    *   `groups = {cracky = 2, luantorio_energy_lv = 1, not_in_creative_inventory = 1}`
    *   Animated front flame texture (`vertical_frames`).
*   **Energy Registration:** Register **both** `luantorio:solid_generator` and `luantorio:solid_generator_active` in `luantorio.energy.register_node` with:
    *   `role = "generator"`, `tier = 1`, `capacity = MAX_ENERGY`, `max_input = 0`, `max_output = MAX_OUTPUT`
    *   `on_energy_drawn`: Wake up the node timer (`core.get_node_timer(pos):start(1.0)`) if it is not already started and the `"fuel"` inventory is non-empty.

### Inventory, Formspec & Protection
*   Inventory list `"fuel"` with size `1`.
*   `allow_metadata_inventory_put`: Check `core.is_protected`. Only allow items where `core.get_craft_result({method = "fuel", width = 1, items = {stack}}).time > 0`.
*   `allow_metadata_inventory_take` / `allow_metadata_inventory_move`: Check `core.is_protected`.
*   **Dynamic Formspec:** Display the `"fuel"` slot, a burn progress bar (`lowpart`), an energy buffer bar (`lowpart` + `FE` text label), and the player's `"main"` inventory with `listring`.
*   **`can_dig`:** Mirror `strongbox.lua` — return `false` if protected, if `not inv:is_empty("fuel")`, or if the wielded tool lacks `toolcaps.groupcaps.cracky`.

### Timer Logic (`on_timer`, 1.0s interval)
1.  Read `energy`, `burn_time`, `burn_total` from node metadata.
2.  If `burn_time > 0`:
    *   `burn_time = math.max(0, burn_time - 1)`
    *   `energy = math.min(MAX_ENERGY, energy + GEN_RATE)`
3.  If `burn_time <= 0` and `energy < MAX_ENERGY`:
    *   Inspect `inv:get_stack("fuel", 1)`.
    *   Call `local fuel, after_fuel = core.get_craft_result({method = "fuel", width = 1, items = {stack}})`.
    *   If `fuel.time > 0`:
        *   Handle `fuel.replacements` (e.g., empty bucket after lava bucket): if replacements exist and `after_fuel.items[1]` is empty, place the replacement item in `"fuel"` slot 1; if `"fuel"` still has items and cannot hold the replacement, do not consume fuel (pause).
        *   Otherwise, set `inv:set_stack("fuel", 1, after_fuel.items[1])`.
        *   Set `burn_total = math.floor(fuel.time)` and `burn_time = burn_total`.
4.  Swap node via `core.swap_node`: use `luantorio:solid_generator_active` if `burn_time > 0`, else `luantorio:solid_generator`.
5.  Update `infotext` (e.g., `Solid-Fuel Generator: Active (1450/5000 FE | +40 FE/s)` or `Idle`) and regenerate `formspec`.
6.  Return `true` if `burn_time > 0` or (`energy < MAX_ENERGY` and `"fuel"` contains valid fuel); otherwise return `false` to sleep.

### Topology & Conveyor Hooks
*   `on_metadata_inventory_put`: Start `core.get_node_timer(pos):start(1.0)`.
*   `after_place_node`: Call `luantorio.energy.on_node_placed(pos)` and `if luantorio.conveyor then luantorio.conveyor.update_adjacent(pos) end`.
*   `after_dig_node`: Call `luantorio.energy.on_node_removed(pos, oldmetadata)` and `if luantorio.conveyor then luantorio.conveyor.update_adjacent(pos) end`.

### Offline Catch-Up (`core.register_lbm`)
Register an LBM with `run_at_every_load = true` for `{"luantorio:solid_generator", "luantorio:solid_generator_active"}`:
*   In `action(pos, node, dtime_s)`, if `dtime_s > 1`, mathematically advance `burn_time` and consume additional fuel from `"fuel"` (stopping if a fuel item has `replacements` or if `energy >= MAX_ENERGY`) to credit `GEN_RATE * burned_seconds` to `energy` (clamped to `MAX_ENERGY`).
*   Update node state (`core.swap_node`), `infotext`, `formspec`, and restart the node timer if still active.

---

## 6. Storage API Integration (`api_storage.lua`)

Update `luantorio.storage.insert(pos, item_name, count)` to support conveyor auto-loading into the generator:
*   Match `node.name == "luantorio:solid_generator" or node.name == "luantorio:solid_generator_active"`.
*   Validate that `core.get_craft_result({method = "fuel", width = 1, items = {ItemStack(item_name .. " 1")}}).time > 0`. If not valid fuel, return `count` immediately (causes the conveyor to jam cleanly rather than clogging the fuel slot).
*   Insert into inventory list `"fuel"` via `inv:add_item("fuel", item_name .. " " .. count)`.
*   If `leftover:get_count() < count`, ensure `core.get_node_timer(pos):start(1.0)` is running.
*   Return `leftover:get_count()`.

---

## 7. Acceptance Criteria

Verify the following scenarios after implementation:

1.  **Grid Creation & Splitting:** Connect a `luantorio:solid_generator` to cables. Break a middle cable — the grid must split into 2 independent `grid_id` entries, and the old `grid_id` must be removed from `luantorio.energy.grids`.
2.  **Cable Visual Connectivity:** `luantorio:cable_lv` visually connects on all 6 faces to other `luantorio:cable_lv` nodes and to both `luantorio:solid_generator` and `luantorio:solid_generator_active`.
3.  **Conveyor Fuel Auto-Loading:** A conveyor line pulling coal from a `luantorio:cache` into `luantorio:solid_generator` loads coal steadily in both idle and active states, and jams cleanly if fed non-fuel items (e.g., stone).
4.  **World Reload Persistence:** Exit and rejoin the world with both empty and active energy grids — zero `nil` indexing errors from `mod_storage` JSON deserialization.
5.  **Mining Protection:** A generator with fuel in its slot cannot be dug; an empty generator can only be dug with a `cracky`-capable tool and respects area protection.