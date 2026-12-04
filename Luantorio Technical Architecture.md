# Luantorio: Technical Architecture & AI Coding Specification

Luantorio uses the internal mod ID `luantorio` for saved worlds, registered items, and Lua APIs.

`luantorio` is a performance-oriented industrial and logistics modification for the Luanti engine (formerly Minetest). Instead of relying on lag-inducing per-node timers or physical item entities for transport, the mod uses mathematical time-delta simulations, virtualized array pipelines, and passive multiblock data structures.

---

## 1. Core Coding Standards & Conventions

When generating or modifying code for `luantorio`, all AI assistants and developers must adhere to the following strict rules:

* **Engine Namespace:** Always use the `core` namespace (e.g., `core.register_node`, `core.get_meta`) instead of the legacy `minetest` alias.


* **Language Policy:** All Lua code, variable names, in-line comments, and UI strings must be written strictly in **English**.
* **Localization:** All user-facing strings (node descriptions, `infotext`, chat messages, formspec labels) must be wrapped in the translator function `local S = core.get_translator("luantorio")`.


* **JSON Serialization Safety:** Luanti's `core.write_json()` converts empty Lua tables `{}` into JSON `null`, which `core.parse_json()` subsequently reads back as `nil`. Always initialize or sanitize tables after JSON deserialization (e.g., `line.queue = line.queue or {}`).


* **Unloaded Chunks (`ignore`):** Calling `core.get_node(pos)` on an unloaded mapblock returns `{name = "ignore", param1 = 0, param2 = 0}`. All spatial queries and item transfers must gracefully fail or pause without crashing when encountering `"ignore"`.


* **Position Hashing:** When tracking 3D coordinates in lookup sets or BFS visited tables, always encode coordinates using `core.hash_node_position(pos)`.



---

## 2. Module Architecture & Load Order

The mod is initialized via `init.lua`, which executes modules in a strict dependency order:

| Load Order | File Name | Responsibility |
| --- | --- | --- |
| **1** | `api_storage.lua` | Universal item insertion/extraction API and Multiblock Cache BFS networking. |
| **2** | `api_conveyor.lua` | Virtual pipeline topology builder, `mod_storage` persistence, salvage pools, and `globalstep` simulation. |
| **3** | `cache.lua` | Single-item bulk storage node (`luantorio:cache`) with multiblock scaling and custom click UX. |
| **4** | `strongbox.lua` | Multi-slot general inventory chest (`luantorio:strongbox`). |
| **5** | `conveyor.lua` | Conveyor node registration (`luantorio:conveyor`), jammed detached inventory UI, and cosmetic 3D item entity. |

---

## 3. Storage System & Universal API (`api_storage.lua`)

Storage containers are completely **passive**. They do not run `node_timer` or `abm` callbacks. State changes occur exclusively through player interaction or calls to the `luantorio.storage` API.

### Universal Storage API Methods

* `luantorio.storage.insert(pos, item_name, count)` -> `leftover_count (int)`
Attempts to insert `count` of `item_name` into the node at `pos`. Supports `luantorio:cache`, `luantorio:strongbox`, and `luantorio:conveyor`. Returns the number of items that could not fit.
* `luantorio.storage.extract(pos, item_name, count)` -> `taken_count (int)`
Extracts up to `count` of a specific `item_name` from `pos`. Returns the actual amount extracted.
* `luantorio.storage.extract_any(pos, max_count)` -> `item_name (string|nil), taken_count (int)`
Blindly extracts up to `max_count` of the first available item found in `pos`. Used by auto-pulling conveyor tails.

### Multiblock Cache Network (`luantorio:cache`)

* **Capacity & Scaling:** A single Cache holds `luantorio.CACHE_CAPACITY = 5000` items of a single type. Placing Caches adjacent to one another (6-way orthogonal connection) merges them into a unified network up to `luantorio.MAX_NETWORK_SIZE = 100` blocks (500,000 items max).
* **Oversized components:** When more than 100 Caches are physically connected, each Cache operates on its local contents until the component is split into groups of 100 or fewer. The size check includes existing unloaded mapblocks.
* **Connected fronts:** Adjacent Caches with matching orientation and storage membership share a continuous front panel. Hidden node variants preserve facedir and existing metadata and drop the standard Cache when dug.
* **BFS Discovery (`get_cache_network(start_pos, forced_item)`):** Uses Breadth-First Search to find all connected `luantorio:cache` nodes that are either empty or contain the matching `item_name`. Returns `network (table of pos)`, `network_item (string)`, `total_items (int)`, and `total_capacity (int)`.
* **Sequential Distribution (`set_cache_network(network, item_name, new_total)`):** Distributes `new_total` across the `network` array sequentially (filling node 1 to 5000 before putting items into node 2). Updates the `infotext` of all connected nodes simultaneously to display `Cache: <item_name> (<new_total>/<total_capacity>)`.



### Node Interaction & Mining Protection (`cache.lua` & `strongbox.lua`)

* **Immovable Full Storage (`can_dig`):** Neither `luantorio:cache` nor `luantorio:strongbox` can be dug if they contain items. For Caches, `can_dig` checks if the specific node's local `item_count > 0` (since sequential filling leaves trailing nodes empty, empty expansion nodes can be safely mined). For Strongboxes, it checks `not inv:is_empty("main")`.
* **Tool Requirement:** `can_dig` requires the player to wield a tool whose `get_tool_capabilities().groupcaps.cracky` is defined (e.g., a pickaxe), preventing accidental breakage by hand.


* **Intent Check (`on_punch` in `cache.lua`):** In Luanti, holding Left-Click to mine a block triggers `on_punch` repeatedly before `on_dig`. To prevent the Cache from spamming the player's inventory with extracted items while they are trying to mine it with a pickaxe, `on_punch` checks `wielded:get_tool_capabilities().groupcaps.cracky`. If true, item extraction is aborted.


* **Cache UX Controls:**
* *Left-Click (without pickaxe):* Withdraws up to 1 full stack, prioritizing the player's active hotbar slot (`get_wield_index()`).
* *Sneak + Left-Click (without pickaxe):* Withdraws as many stacks as the player's inventory can hold.
* *Right-Click:* Deposits the wielded stack into the Cache network.
* *Double Right-Click (< 1,000,000 µs via `core.get_us_time()`):* Sweeps the player's entire `"main"` inventory and deposits all stacks matching the Cache's current item type.
* Cache deposits and automated Strongbox pulls accept stacks with zero wear and empty metadata. Worn or customized stacks remain in their original slots.


* **Strongbox Specs:** Uses `paramtype2 = "facedir"`, features an `8x4` (32-slot) `"main"` inventory list, and supports shift-clicking via `listring`.


* **Conveyor Alerting:** Both storage nodes must call `luantorio.conveyor.update_adjacent(pos)` inside `after_place_node` and `after_dig_node` to keep adjacent pipelines updated.

---

## 4. Virtual Conveyor Pipeline System (`api_conveyor.lua` & `conveyor.lua`)

Each virtual pipeline stores an ordered path of conveyor nodes in `core.get_mod_storage()`. A path can include straight segments and horizontal 90-degree turns.

### Orientation & Topology (`rebuild_line_at(start_pos)`)

* **Flow Direction (`get_flow_dir`):** By default, Luanti's `paramtype2 = "facedir"` points the "back" vector away from the player upon placement. To make belts flow *away* from the placing player (matching the visual scroll animation), the flow vector is inverted:


```lua
local function get_flow_dir(node)
    return vector.multiply(core.facedir_to_dir(node.param2), -1)
end

```


* **Path membership:** At each junction the straight feeder has priority. If all feeders are perpendicular, the lowest position hash wins. Other feeders terminate at the junction and side-load at its `line_index`.
* **Automatic placement:** A new belt connects adjacent open heads, open tails, machine ports, and storage. It can bend an open head after successful placement. A connected head keeps its direction. Holding Sneak uses the inverted cardinal look direction and skips retroactive bending.
* **Machine ports:** Register local faces through `luantorio.conveyor.register_machine_ports(name, {inputs = ..., outputs = ...})`. Placement resolves faces against the machine's facedir. The Crusher and Smelter take automated input from the left and push output to the right, as viewed from the front.
* **Factory Wrench:** Left-click reverses an entire conveyor path. Right-click rotates one belt or registered machine. A line reversal checks protection on every belt before it changes the path.
* **Endpoints:** The tail pulls from the block behind its outgoing direction. The head pushes to the block in its own outgoing direction. Head-on pairs stop at the collision, and closed loops stop at their deterministic tail.
* **Visual variants:** Rebuilds assign `line_id` and `line_index` and swap connected bends to their left or right variant. All variants retain their outgoing facedir and drop the standard belt.
* **Neighbor changes:** Topology rebuilds process affected paths together, including the former members of a split line and existing mapblocks loaded from disk.

### Pipeline Data Structure

Stored in `luantorio.conveyor.lines[line_id]` (where `line_id = "line_" .. core.pos_to_string(tail_pos)`):

```lua
{
    tail_pos = {x, y, z},
    head_pos = {x, y, z},
    source_pos = {x, y, z},
    target_pos = {x, y, z},
    nodes = { {x = 0, y = 0, z = 0}, ... },  -- Ordered tail to head
    length = int,          -- Number of conveyor blocks in this line
    last_pull_time = int,  -- Microsecond timestamp of last pull
    jammed = boolean,      -- True if target_pos is full or invalid
    queue = {              -- Max size == line.length (1 item per block)
        [1] = { name = "itemstring", count = 1, ready_time = int, spawn_time = int, start_index = int },
        ...
    }
}

```

The runtime position index maps node hashes to line IDs and segment indices. It is rebuilt from saved line positions and updated during topology changes.

### Microsecond Simulation (`core.register_globalstep`)

The globalstep runs every `0.05` seconds using `core.get_us_time()` for microsecond precision. `TICK_US` is set to `250000` (0.25s per block, or 4 blocks/sec).

Changed queues are checkpointed every five seconds and at shutdown. Topology changes checkpoint immediately. The engine persists map data and mod storage separately.

1. **Zero Buffering Rule:** Queue capacity is strictly `line.length` (1 single item per block). `insert()` and `extract_any()` only ever transfer `count = 1` into the pipeline.
2. **Phase 1 — PUSH (Executed First):** Checks `line.queue[1]`. If `current_time >= first_item.ready_time`, it calls `luantorio.storage.insert(line.target_pos, first_item.name, 1)`.
* If `leftover == 0`: Removes item from `queue`, sets `line.jammed = false`.
* If `leftover > 0`: Target is full, missing, or unloaded (`ignore`). Item remains at index 1, sets `line.jammed = true`.


3. **Phase 2 — PULL (Executed Second):** Runs only if `#line.queue < line.length` AND `not line.jammed`.
* **Cooldown Enforcement:** Checks `if current_time >= (line.last_pull_time + TICK_US)`. This prevents burst-pulling on fast globalsteps and ensures a uniform 1-block physical gap between items.
* Calls `luantorio.storage.extract_any(line.source_pos, 1)`. On success, updates `last_pull_time`, pushes the item to `line.queue` with `ready_time = current_time + (line.length * TICK_US)`, and spawns the visual entity.



Side-loads use `line_index` to compute remaining travel time in blocks. They share the line's queue capacity and jam state. A side-loaded item can arrive before an item farther upstream.

### Line Splitting and Salvage

When a belt is dug, the topology rebuild assigns the former queue to surviving paths up to their capacity. It rebases reclaimed items to the new tail and drops excess items at the break. Replaced line IDs are cleared from mod storage in the same rebuild.

### Jammed UI & Detached Inventories

* Right-clicking a running conveyor sends a chat message showing `line.length`.


* Right-clicking a **jammed** conveyor (`line.jammed == true`) opens a dynamic Formspec bound to a detached inventory (`"luantorio_line_" .. line_id`) created via `core.create_detached_inventory`.


* **Visual Stack Grouping (`sync_ui`):** Even though `line.queue` stores items individually (`count = 1`), `sync_ui` aggregates identical items into full stacks (`stack_max`) for the UI so a 100-block conveyor does not create 100 individual slots. Formspec height scales dynamically with row count.
* **Extraction Only:** `allow_put` and `allow_move` return `0`. When a player takes items (`on_take`), the callback recalculates the remaining items in the detached inventory and rebuilds `line.queue` while preserving the original `ready_time` timestamps of surviving items. Because Phase 2 (Pull) is blocked while `line.jammed == true`, taking items from the UI will not cause infinite auto-refilling from the source Cache.

### Cosmetic 3D Entities (`luantorio:visual_item`)

* Registered via `core.register_entity` with `visual = "wielditem"`, `visual_size = {x = 0.35, y = 0.35, z = 0.35}`, `physical = false`, `pointable = false`, and `static_save = false` (never saved to mapblocks, preventing bloat).


* Visuals start just inside the entry edge, travel at four blocks per second through the centers of the remaining blocks, and disappear at the exit edge. At each bend they change velocity to follow the next segment. Rebuilding the line retires visuals on the old path.

---

## 5. Logistics Junctions and Lifts

* **Splitters** accept items from the back and try the left, forward, and right outputs in round-robin order. They skip blocked outputs and hold zero items.
* **Mergers** hold one item per input face. The output draws from the left, back, and right inputs in round-robin order at up to four items per second. Occupied input slots and the rotation index survive world reloads.
* **Lifts** transport items at four blocks per second once the column has at least two blocks. Their bottom and top ports face independently. Left-click any lift block with the Factory Wrench to reverse travel, or right-click an end to rotate that port.
* Lift queues persist across reloads. When a column splits, surviving sections with two or more blocks reclaim items up to capacity and excess items drop at the break.

## 6. Starter Resources and Construction

* Lead and silver generate in new `default:stone` mapblocks below their configured depths. Their ores and lumps yield two dusts in the Crusher. Tin recipes use Minetest Game's tin.
* Basic components have manual crafts and more efficient Constructor recipes. All starter equipment can be crafted from manually obtainable components, so the first Constructor can be built by hand.
* The Constructor stores its selected recipe ID in node metadata. It accepts the selected ingredient through its left port, consumes the recipe's item count and energy, and passes finished parts to its right port.

## 7. Integration Rules for New Machines & Systems

When implementing new active blocks (e.g., Rock Crusher, Furnaces, Generators), follow these integration patterns:

1. **Storage API Registration:** Add the new node's name (`"luantorio:machine_name"`) to `luantorio.storage.insert` (to accept input items into its input inventory/meta) and `luantorio.storage.extract_any` (to allow conveyors to pull from its output inventory/meta).
2. **Push Capability:** Active machines should push finished products directly to their output face (or adjacent conveyor/storage) at the end of a work cycle using `luantorio.storage.insert(output_pos, item_name, count)`.
3. **Topology Hooks:** All machines must call `luantorio.conveyor.update_adjacent(pos)` in both `after_place_node` and `after_dig_node`.
4. **Dismantling Rules:** Mirror the `can_dig` behavior of `strongbox.lua`—disallow digging if input/output inventories are non-empty, and require a `cracky` capable tool.
5. **Offline Catch-up Architecture (Planned):** For machines operating in unloaded mapblocks, register a LoadingBlockModifier via `core.register_lbm` with `run_at_every_load = true`. Use the `dtime_s` parameter (elapsed in-game seconds since mapblock deactivation) in the LBM `action` callback to mathematically compute completed recipes and fuel consumption upon chunk reload.


