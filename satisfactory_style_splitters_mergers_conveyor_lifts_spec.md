# Luantorio: Splitters, Mergers & Vertical Conveyor Lifts (Satisfactory-Style) — AI Agent Specification

This document provides complete, self-contained implementation instructions for an AI coding agent to add **Conveyor Splitters** (`luantorio:splitter`), **Conveyor Mergers** (`luantorio:merger`), and **Vertical Conveyor Lifts** (`luantorio:conveyor_lift`) to `luantorio`, modeled directly on **Satisfactory** logistics mechanics and integrated with `luantorio`'s virtual pipeline, smart placement, and Wrench systems.

---

## 1. Global Coding Standards & Engine Constraints

Follow these rules strictly across all created and modified files:

* **Engine Namespace:** Always use `core.*` (never the legacy `minetest.*` alias).
* **Language Policy:** All Lua code, identifiers, comments, node descriptions, `infotext`, chat messages, and formspec labels must be strictly in **English**.
* **Localization:** Wrap all user-facing strings in `local S = core.get_translator("luantorio")`.
* **JSON Serialization Safety (`mod_storage`):** Luanti serializes empty Lua tables `{}` as JSON `null`, which `core.parse_json()` returns as `nil`. Always sanitize nested tables after loading from `mod_storage`.
* **Unloaded Chunks (`ignore`):** `core.get_node(pos)` returns `{name = "ignore", param1 = 0, param2 = 0}` for unloaded mapblocks. Pause/skip transfers cleanly without crashing or deleting data.
* **Node State Swapping:** Use `core.swap_node(pos, {name = ..., param2 = ...})` when updating lift shaft/cap visuals or rotating blocks so metadata is preserved.
* **Protection Compliance:** Enforce `core.is_protected(pos, player_name)` (and `core.record_protection_violation`) in `on_place`, `can_dig`, and Wrench callbacks.

---

## 2. Module Load Order (`init.lua`)

Load the new logistics modules after `conveyor.lua` and `wrench.lua`:

* `api_storage.lua` -> `api_conveyor.lua` -> `api_energy.lua` -> `api_recipes.lua` -> `cache.lua` -> `strongbox.lua` -> `conveyor.lua` -> `wrench.lua` -> `splitter_merger.lua` (**NEW**) -> `conveyor_lift.lua` (**NEW**) -> `cable.lua` -> `solid_generator.lua` -> `electric_crusher.lua` -> `electric_smelter.lua`.

---

## 3. Prerequisite API Extension: Directional `from_pos` in `api_storage.lua`

To enforce strict directional ports (e.g., Splitter only accepts from its Back input; Merger tracks which of its 3 inputs delivered an item for true 1:1:1 round-robin fairness), extend `luantorio.storage.insert` with an optional 4th argument `from_pos`:

```lua
function luantorio.storage.insert(pos, item_name, count, from_pos)
```

* **Backward Compatibility:** All existing callers that omit `from_pos` continue to work unchanged.
* **Conveyor Push Update (`api_conveyor.lua`):** In `globalstep` Phase 1 (PUSH), pass `line.head_pos` as `from_pos`:
  ```lua
  local leftover = luantorio.storage.insert(line.target_pos, first_item.name, 1, line.head_pos)
  ```
* **Machine Auto-Push Update:** Machines pushing from `pos` pass `pos` as `from_pos`.

### Shared Directional Basis Helper
Reuse the player-facing horizontal basis from `node.param2` (`local flow_dir = vector.multiply(core.facedir_to_dir(node.param2), -1)` so the block's **Front / Forward** points *away* from the placing player, matching conveyors):

* `forward = flow_dir` (direction items exit a Splitter's center output or a Merger's output)
* `back    = vector.multiply(flow_dir, -1)` (direction items enter a Splitter's input or a Merger's center input)
* `right   = {x =  flow_dir.z, y = 0, z = -flow_dir.x}`
* `left    = {x = -flow_dir.z, y = 0, z =  flow_dir.x}`

---

## 4. Conveyor Splitter (`luantorio:splitter` in `splitter_merger.lua`)

### Satisfactory Behavior
* **Ports:** 1 Input (`back`), 3 Outputs (`left`, `forward`, `right`).
* **Strict Round-Robin with Overflow Skipping:**
  * Cycles through outputs in fixed order: `1 = left`, `2 = forward`, `3 = right`.
  * Maintains `rr_index` (`1..3`) in `NodeMetaRef` (`meta:get_int("rr_index")`, default `1`).
  * When an item arrives via `luantorio.storage.insert(pos, item_name, count, from_pos)`:
    1. **Input Validation:** If `from_pos` is provided, verify `vector.equals(from_pos, vector.add(pos, back))`. Reject (`return count`) if pushed from any output face.
    2. **Routing Attempt:** Starting at `rr_index`, try up to 3 output directions (`idx`, `(idx % 3) + 1`, `((idx + 1) % 3) + 1`):
       * Compute `out_pos = vector.add(pos, out_dir)`.
       * Call `local leftover = luantorio.storage.insert(out_pos, item_name, 1, pos)`.
       * If `leftover == 0`: advance `meta:set_int("rr_index", (tried_idx % 3) + 1)` and return `count - 1`.
    3. **Backpressure:** If all 3 outputs fail (disconnected, full, or unloaded `"ignore"`), return `count` without modifying `rr_index`. The incoming belt jams cleanly.
* **Zero Internal Buffering:** The Splitter holds 0 items internally; routing is instantaneous on push.

### Smart Placement & Port Registration
* Register with `luantorio.conveyor.register_machine_ports("luantorio:splitter", { inputs = {back = true}, outputs = {left = true, front = true, right = true} })` (verify basis alignment with `api_conveyor.lua` so the incoming belt snaps into `back` and outgoing belts snap away from `left`, `forward`, `right`).
* `after_place_node` / `after_dig_node`: Call `luantorio.conveyor.update_adjacent(pos)`.
* `can_dig`: Require a `cracky`-capable tool and `core.is_protected` check.
* `luantorio:wrench` RMB: Rotates `param2` 90° CW via `core.swap_node` and calls `luantorio.conveyor.update_adjacent(pos)`.

---

## 5. Conveyor Merger (`luantorio:merger` in `splitter_merger.lua`)

### Satisfactory Behavior
* **Ports:** 3 Inputs (`left`, `back`, `right`), 1 Output (`forward`).
* **True 1:1:1 Round-Robin Fairness (Anti-Starvation):**
  * Relying solely on `insert()` order from `conveyor.lines` would bias whichever belt appears first in Lua's hash table.
  * Instead, the Merger uses a **3-slot single-item latch** (1 slot per input side: `slot 1 = left`, `slot 2 = back`, `slot 3 = right`, max 1 item per slot) managed in a lightweight `luantorio.logistics.mergers[pos_hash]` table (persisted in `mod_storage` on dirty flush):
    1. **Receiving (`luantorio.storage.insert(pos, item_name, count, from_pos)`):**
       * Determine which input side `from_pos` matches (`left` -> `1`, `back` -> `2`, `right` -> `3`). Reject (`return count`) if `from_pos` is the `forward` output face.
       * If `latch[side] == nil`, store `latch[side] = item_name`, mark dirty, and return `count - 1`.
       * If `latch[side] ~= nil`, return `count` (that specific input belt experiences backpressure while the other 2 input belts remain unblocked!).
    2. **Outputting (in `globalstep`, every `0.05s`, respecting `TICK_US = 250000` cooldown per merger):**
       * Starting from `merger.rr_index` (`1..3`), check up to 3 input latches in order.
       * For the first non-empty `latch[tried_idx]`:
         * Compute `out_pos = vector.add(pos, forward)`.
         * Call `local leftover = luantorio.storage.insert(out_pos, latch[tried_idx], 1, pos)`.
         * If `leftover == 0`: clear `latch[tried_idx] = nil`, set `merger.rr_index = (tried_idx % 3) + 1`, update `merger.last_push_time = current_time`, and break.
         * If `leftover > 0`: output is blocked/full; leave item in latch and stop this tick.
* **Dismantling (`after_dig_node`):** Drop any items currently held in the 3 latches (max 3 items) via `core.add_item(pos, item_name .. " 1")`, remove from `luantorio.logistics.mergers`, and call `luantorio.conveyor.update_adjacent(pos)`.

### Smart Placement & Port Registration
* Register with `luantorio.conveyor.register_machine_ports("luantorio:merger", { inputs = {left = true, back = true, right = true}, outputs = {front = true} })`.
* `after_place_node` / `after_dig_node`: Call `luantorio.conveyor.update_adjacent(pos)`.
* `luantorio:wrench` RMB: Rotates `param2` 90° CW and calls `luantorio.conveyor.update_adjacent(pos)`.

---

## 6. Vertical Conveyor Lift (`conveyor_lift.lua`)

### Satisfactory Behavior
A Conveyor Lift transports items vertically (either **Up** or **Down**) between two horizontal ports at different `Y` levels, at the exact same speed as horizontal belts (`TICK_US = 250000`, 4 blocks/sec, 1 item per vertical block).

### Node Variants (Group `luantorio_conveyor_lift = 1`)
Register 4 nodebox variants (only `luantorio:conveyor_lift` is in creative inventory; others have `not_in_creative_inventory = 1`, `drop = "luantorio:conveyor_lift"`):

1. **`luantorio:conveyor_lift`** (Base/Bottom Port or Single-Block Lift):
   * `paramtype2 = "facedir"` encodes the **horizontal port direction** at this end.
   * Nodebox: vertical shaft housing + horizontal port opening on one side.
2. **`luantorio:conveyor_lift_shaft`** (Middle vertical segments between bottom and top):
   * Nodebox: vertical enclosed/glass-front elevator column (`{-0.375, -0.5, -0.375, 0.375, 0.5, 0.375}`) with animated vertical arrows (`vertical_frames`).
3. **`luantorio:conveyor_lift_top`** (Top Port):
   * `paramtype2 = "facedir"` encodes the **independent horizontal port direction** at the top end! (Allows Satisfactory-style 90° or 180° turns between bottom and top ports).

### Lift Direction (Up vs Down)
* Stored in the virtual lift structure `lift.direction = 1` (**Up**: Bottom = Input, Top = Output) or `-1` (**Down**: Top = Input, Bottom = Output).
* **Default on Placement:**
  * If placed on top of an existing lift block -> extends the lift **Up** (`direction = 1`).
  * If placed underneath an existing lift block -> extends the lift **Down** (`direction = -1`).
  * If placed adjacent to a horizontal conveyor/machine: if an adjacent belt/machine **outputs** into `pos`, `pos` becomes the **Input** end; if an adjacent belt/machine **accepts input** from `pos`, `pos` becomes the **Output** end.
* **Wrench Controls (`luantorio:wrench`):**
  * **Left-Click (`on_use`)** on any block of the lift: Flips `lift.direction` between **Up (`+1`)** and **Down (`-1`)**, swaps `source_pos` / `target_pos`, and sends chat feedback `S("Conveyor Lift direction: Up")` / `S("Conveyor Lift direction: Down")`.
  * **Right-Click (`on_place`)** on the **Bottom** or **Top** port block: Rotates **only that port's** horizontal `param2` 90° CW via `core.swap_node`, allowing independent input/output orientation, then rebuilds the lift and calls `luantorio.conveyor.update_adjacent(pos)`.

### Virtual Lift Pipeline (`luantorio.lifts`)
Mirrors `api_conveyor.lua` for zero-lag simulation and unloaded chunk safety:

```lua
luantorio.lifts.lines[lift_id] = {
    bottom_pos = {x, y, z},
    top_pos = {x, y, z},
    height = int,             -- (top_pos.y - bottom_pos.y + 1), minimum 2 for active vertical transfer
    direction = 1 | -1,       -- 1 = Up, -1 = Down
    entry_pos = {x, y, z},    -- bottom_pos (if Up) or top_pos (if Down)
    exit_pos = {x, y, z},     -- top_pos (if Up) or bottom_pos (if Down)
    source_pos = {x, y, z},   -- Horizontal block feeding entry_pos
    target_pos = {x, y, z},   -- Horizontal block receiving from exit_pos
    last_pull_time = int,
    jammed = boolean,
    queue = {                 -- Max size == height (1 item per vertical block)
        { name = "itemstring", count = 1, ready_time = int },
        ...
    }
}
```

* **Topology Rebuild (`luantorio.lifts.rebuild_at(start_pos)`):**
  * Traces straight up (`+Y`) and straight down (`-Y`) through contiguous `luantorio_conveyor_lift` nodes to find `bottom_pos` and `top_pos`.
  * Swaps node visuals via `core.swap_node`: `bottom_pos` -> `luantorio:conveyor_lift`, middle nodes -> `luantorio:conveyor_lift_shaft`, `top_pos` (when `height >= 2`) -> `luantorio:conveyor_lift_top`, preserving each port's `param2`.
  * Preserves queued items via `salvage_pools` on split/dig, dropping excess items via `core.add_item`.
* **Simulation (`globalstep`, `0.05s`):**
  * **Phase 1 — PUSH:** If `current_time >= queue[1].ready_time`, call `luantorio.storage.insert(lift.target_pos, item.name, 1, lift.exit_pos)`.
  * **Phase 2 — PULL:** If `#queue < height and not jammed and current_time >= last_pull_time + TICK_US`, call `luantorio.storage.extract_any(lift.source_pos, 1)`.
  * **Direct Push Acceptance (`luantorio.storage.insert`):** If a horizontal conveyor or machine pushes into `lift.entry_pos` from `lift.source_pos`, accept 1 item directly into `lift.queue` (if `#queue < height and not jammed`) and spawn the vertical 3D visual item.
* **3D Visual Item Movement:**
  * Spawn `luantorio:visual_item` at `entry_pos` with vertical velocity `{x = 0, y = lift.direction * (1000000 / TICK_US), z = 0}` and `lifespan = (height * TICK_US) / 1000000`.
* **Jammed UI:** Right-clicking a jammed lift opens the same stack-grouped detached inventory UI as horizontal conveyors.

---

## 7. Required Texture Assets

Add placeholder 16×16 (and 16×64 animated) PNG files in `textures/`:

* `luantorio_splitter_top.png`, `luantorio_splitter_side.png`, `luantorio_splitter_input.png`, `luantorio_splitter_output.png`
* `luantorio_merger_top.png`, `luantorio_merger_side.png`, `luantorio_merger_input.png`, `luantorio_merger_output.png`
* `luantorio_lift_shaft_animated.png` (16×64, 4-frame vertical arrows), `luantorio_lift_port.png`, `luantorio_lift_cap.png`

---

## 8. Acceptance Criteria

1. **Splitter Round-Robin & Overflow:** Feed 1 full belt into `luantorio:splitter` connected to 3 caches (Left, Center, Right). Items must distribute evenly 1:1:1. Fill the Left cache completely — the Splitter must automatically redirect all items 1:1 between Center and Right without jamming the input belt.
2. **Merger 1:1:1 Fairness:** Feed 3 belts with different items (Coal, Iron, Copper) into `luantorio:merger` outputting to 1 belt. Output must strictly alternate `Coal -> Iron -> Copper -> Coal...` with no belt starving another.
3. **Vertical Lift Up/Down & Independent Ports:** Build a 5-block tall `luantorio:conveyor_lift` from a lower Cache to an upper Cache. Rotate the top port 90° with `luantorio:wrench` (RMB) so it exits perpendicular to the bottom input. Items must travel up in `5 * 0.25s = 1.25s` with smooth vertical 3D visuals. Left-clicking with `luantorio:wrench` reverses the lift to move items downward.
4. **Directional Protection:** Pushing items into a Splitter's output face or a Merger's output face must be rejected cleanly.
5. **World Reload & Salvage:** Reloading the world preserves all Merger latches and Lift queues without `nil` JSON errors; digging a Lift block salvages or drops queued items with zero ghost lifts left in `mod_storage`.