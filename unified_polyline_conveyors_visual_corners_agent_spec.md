# Luantorio: Unified Polyline Conveyors & Visual Corner Nodes — AI Agent Specification

This document provides complete, self-contained implementation instructions for upgrading `luantorio`'s virtual conveyor pipeline (`api_conveyor.lua`, `conveyor.lua`, and `api_storage.lua`) so that contiguous conveyor belts placed at 90-degree horizontal corners form a **single unified polyline pipeline**, visually swap corner nodes to left/right curved variants, and guide `luantorio:visual_item` entities smoothly around bends.

---

## 1. Global Coding Standards & Engine Constraints

* **Engine Namespace:** Always use `core.*` (never `minetest.*`).
* **Language Policy:** All Lua code, identifiers, comments, node descriptions, `infotext`, chat messages, and formspec labels must be strictly in **English**.
* **Localization:** Wrap user-facing strings in `local S = core.get_translator("luantorio")`.
* **JSON Serialization Safety (`mod_storage`):** Luanti serializes empty Lua tables `{}` as JSON `null`, which `core.parse_json()` returns as `nil`. Always sanitize loaded tables (`line.queue = line.queue or {}`, `line.nodes = line.nodes or {}`).
* **Node State Swapping:** Use `core.swap_node(pos, {name = ..., param2 = ...})` when changing a conveyor node between straight, left-corner, and right-corner variants so `line_id` metadata is preserved without triggering `after_place_node` or `after_dig_node` recursion.
* **Conveyor Flow Convention:** `luantorio` conveyors use inverted `facedir` so belts flow **away** from the placing player:
  ```lua
  local function get_flow_dir(node)
      return vector.multiply(core.facedir_to_dir(node.param2), -1)
  end
  ```
  All three conveyor node variants (`luantorio:conveyor`, `luantorio:conveyor_turn_left`, `luantorio:conveyor_turn_right`) share this exact `get_flow_dir(node)` rule—their `param2` always encodes their **outgoing** direction.

---

## 2. Node Variants & Visual Corner Geometry (`conveyor.lua`)

### Conveyor Group & Variants
Register three node definitions sharing the group `luantorio_conveyor = 1` (plus `{cracky = 3, oddly_breakable_by_hand = 1}`):

1. **`luantorio:conveyor`** (Straight Belt — craftable/placeable item):
   * `description = S("Conveyor Belt")`
   * `paramtype2 = "facedir"`
   * Top texture: animated scrolling straight belt (`luantorio_conveyor_top_animated.png`, `vertical_frames`).
2. **`luantorio:conveyor_turn_left`** (90° Counter-Clockwise / Left Turn — `not_in_creative_inventory = 1`, `drop = "luantorio:conveyor"`):
   * Placed automatically via `core.swap_node` when the incoming belt enters from the **right** relative to the node's outgoing `flow_dir` (i.e., the belt turns **left**).
   * Top texture: animated curved belt turning left (`luantorio_conveyor_turn_left_animated.png`, `vertical_frames`).
3. **`luantorio:conveyor_turn_right`** (90° Clockwise / Right Turn — `not_in_creative_inventory = 1`, `drop = "luantorio:conveyor"`):
   * Placed automatically via `core.swap_node` when the incoming belt enters from the **left** relative to the node's outgoing `flow_dir` (i.e., the belt turns **right**).
   * Top texture: animated curved belt turning right (`luantorio_conveyor_turn_right_animated.png`, `vertical_frames`).

### Helper Check
Define `luantorio.conveyor.is_conveyor(node_name)` returning `true` if `node_name` is `"luantorio:conveyor"`, `"luantorio:conveyor_turn_left"`, or `"luantorio:conveyor_turn_right"` (or has `core.get_item_group(node_name, "luantorio_conveyor") > 0`). Use this helper everywhere instead of checking `node.name == "luantorio:conveyor"`.

### Determining Corner Orientation (`compute_visual_variant`)
For each node at index `i` in the ordered path `nodes[1 .. length]` (from `tail_pos` at index `1` to `head_pos` at index `length`):
* `out_dir = get_flow_dir(node)` (points from `nodes[i]` toward `nodes[i+1]`, or `target_pos` for `i == length`).
* If `i == 1` (the tail node): there is no upstream belt feeding into it; always use `"luantorio:conveyor"` (straight).
* If `i > 1`: let `in_dir = vector.subtract(nodes[i], nodes[i - 1])` (the direction items travel *into* `nodes[i]`).
  * Compute the horizontal 2D cross-product `cross = in_dir.x * out_dir.z - in_dir.z * out_dir.x`:
    * `cross == 0`: straight (`"luantorio:conveyor"`).
    * `cross > 0` (in Luanti right-handed coordinates where `+X` is East and `+Z` is North): `in_dir` turned **left** (CCW) into `out_dir` -> swap to `"luantorio:conveyor_turn_left"`.
    * `cross < 0`: `in_dir` turned **right** (CW) into `out_dir` -> swap to `"luantorio:conveyor_turn_right"`.
  * *Verification note for implementer:* Verify sign against Luanti's `core.facedir_to_dir` (`param2 = 0` -> `+Z` North, `1` -> `+X` East, `2` -> `-Z` South, `3` -> `-X` West):
    * Traveling North (`in_dir = {0, 0, 1}`) and turning West (`out_dir = {-1, 0, 0}`, which is to the player's left when facing North): `cross = 0 * 0 - 1 * (-1) = +1 > 0` -> `turn_left`.
    * Traveling North (`in_dir = {0, 0, 1}`) and turning East (`out_dir = {1, 0, 0}`, to the player's right): `cross = 0 * 0 - 1 * 1 = -1 < 0` -> `turn_right`.
* Only call `core.swap_node(pos, {name = target_name, param2 = node.param2})` if `node.name ~= target_name`.

---

## 3. Unified Polyline Topology (`api_conveyor.lua`)

### Pipeline Data Structure
Upgrade `luantorio.conveyor.lines[line_id]` to store the ordered list of node positions `nodes` (from `tail_pos` at index `1` to `head_pos` at index `length`):

```lua
luantorio.conveyor.lines[line_id] = {
    tail_pos = {x, y, z},        -- nodes[1]
    head_pos = {x, y, z},        -- nodes[length]
    source_pos = {x, y, z},      -- Block behind nodes[1]
    target_pos = {x, y, z},      -- Block in front of nodes[length]
    nodes = {                    -- Ordered array of positions [1 .. length]
        {x, y, z},
        ...
    },
    length = int,                -- #nodes
    last_pull_time = int,        -- Microsecond timestamp
    jammed = boolean,
    queue = {                    -- Max size == length (1 item per block)
        {
            name = "itemstring",
            count = 1,
            ready_time = int,    -- Absolute microsecond arrival time at target_pos
            spawn_time = int,    -- Microsecond timestamp when item entered the line
            start_index = int,   -- Node index (1 .. length) where item was inserted
        },
        ...
    }
}
```

### Polyline Tracing Algorithm (`rebuild_line_at(start_pos)`)
1. **Validate Start Node:** Verify `luantorio.conveyor.is_conveyor(core.get_node(start_pos).name)`.
2. **Trace Forward to `head_pos`:**
   * Initialize `visited = {[core.hash_node_position(start_pos)] = true}` and `current = vector.new(start_pos)`.
   * Loop:
     * `local flow_dir = get_flow_dir(core.get_node(current))`
     * `local next_pos = vector.add(current, flow_dir)`
     * `local next_node = core.get_node(next_pos)`
     * If `luantorio.conveyor.is_conveyor(next_node.name)`:
       * **Prevent Head-On Collisions:** Check that `next_node` does **not** point directly back into `current` (`not vector.equals(vector.add(next_pos, get_flow_dir(next_node)), current)`).
       * **Loop Guard:** Check `not visited[core.hash_node_position(next_pos)]`.
       * Advance `current = next_pos`, mark visited, update `head_pos = current`.
     * Else: break.
   * Compute `target_pos = vector.add(head_pos, get_flow_dir(core.get_node(head_pos)))`.
3. **Trace Backward to `tail_pos` (Handling Junctions Deterministically):**
   * Initialize `b_visited = {[core.hash_node_position(head_pos)] = true}`, `reverse_nodes = {vector.new(head_pos)}`, `current = vector.new(head_pos)`.
   * Loop:
     * Check the 4 horizontal neighbors (`+X, -X, +Z, -Z`) of `current` for any conveyor node `nnode` whose `vector.add(npos, get_flow_dir(nnode))` equals `current` and is not in `b_visited`.
     * **T-Junction / Side-Merge Rule:** If multiple horizontal conveyors point into `current`:
       * Prefer the one coming from directly behind `current` (`vector.subtract(current, get_flow_dir(core.get_node(current)))`), so the main straight trunk remains a single continuous polyline while perpendicular side-belts terminate at `current` and side-load into it via `insert_at`!
       * If no straight-behind feeder exists (e.g., two side belts meeting at a T-junction), pick one deterministically (lowest `core.hash_node_position(npos)`), leaving the other as a separate side-loading line.
     * Advance `current = chosen_prev_pos`, mark in `b_visited`, and `table.insert(reverse_nodes, current)`.
   * Reverse `reverse_nodes` into `nodes` so `nodes[1] == tail_pos` and `nodes[length] == head_pos`.
   * Compute `source_pos = vector.subtract(tail_pos, get_flow_dir(core.get_node(tail_pos)))`.
4. **Update Visual Corner Variants & Metadata:**
   * Iterate `i = 1, #nodes`:
     * Swap node to `compute_visual_variant(nodes, i)` if needed.
     * Collect `old_id = meta:get_string("line_id")` into `old_line_ids[old_id] = true` (including when `old_id == line_id`).
     * Set `meta:set_string("line_id", line_id)` and `meta:set_int("line_index", i)`.
5. **Reclaim Items from Salvage Pools / Merged Lines:**
   * Claim items from `luantorio.conveyor.salvage_pools[old_id]` or `luantorio.conveyor.lines[old_id].queue` up to `length`, dropping any excess via `core.add_item(start_pos, ...)` (identical to existing salvage logic).
   * Ensure every reclaimed item has `start_index = 1` and `spawn_time = now` rebased cleanly.
6. **Notify Side-Loading Neighbors:**
   * Any adjacent conveyor pointing into `nodes[2 .. length]` that was *not* included in `nodes` (a perpendicular side-loader) should have its `target_pos` verified; since `target_pos` is already `nodes[i]`, it will automatically call `luantorio.conveyor.insert_at(nodes[i], ...)` when pushing.

### Neighbor Update Rule (`update_adjacent(pos)`)
Update `update_adjacent(pos)` so breaking or placing any node checks all 6 orthogonal neighbors:
* If `luantorio.conveyor.is_conveyor(node.name)`:
  * Rebuild if `vector.equals(vector.add(npos, flow_dir), pos)` (conveyor was outputting into `pos`) **OR** `vector.equals(vector.subtract(npos, flow_dir), pos)` (conveyor was pulling from `pos`).
  * Also trigger rebuild if `pos` was a conveyor that turned into `npos` (when digging a corner node, `pos` is now `"air"`, so checking if `npos` is any adjacent conveyor whose `line_id` no longer exists in `luantorio.conveyor.lines` guarantees downstream segments always rebuild and straighten their former corner!).

---

## 4. Segmented 3D Visual Item Movement (`luantorio:visual_item`)

Because a polyline conveyor changes direction at corners, a single constant `ent:set_velocity()` call would make the visual 3D item fly straight off the belt at the first turn. Instead, drive `luantorio:visual_item` along the polyline's `nodes` path segment-by-segment.

### Entity Design (`conveyor.lua`)
Update `luantorio:visual_item` to track its `line_id` and `queue_item` (or path waypoints):

* **Waypoint-Based Client-Smooth Motion:**
  * When `spawn_visual_item(line, item_name, start_index, spawn_time_us)` spawns an entity:
    * Build a lightweight array of world waypoints along `line.nodes` starting at `start_index` through `#line.nodes`, plus the exit edge `vector.add(line.head_pos, vector.multiply(head_flow_dir, 0.5))`:
      * Entry point of `nodes[start_index]`: `vector.subtract(nodes[start_index], vector.multiply(dir_at_start, 0.35))` at `y = pos.y - 0.25`.
      * Center of every subsequent corner/node `nodes[k]` (`k = start_index + 1 .. #line.nodes`) at `y = pos.y - 0.25`.
      * Exit edge of `head_pos` at `y = pos.y - 0.25`.
    * Store `self.waypoints`, `self.wp_index = 1`, and `self.speed = 1000000 / TICK_US` (`4.0` blocks/sec) on the LuaEntity table directly (no JSON bloat needed beyond `{item = item_name}` in `staticdata`, since `static_save = false`).
  * In `on_step(self, dtime)`:
    * Advance along `self.waypoints` at `self.speed`:
      * Compute `target = self.waypoints[self.wp_index + 1]`. If `not target`, call `self.object:remove()` and return.
      * Compute vector `diff = vector.subtract(target, curr_pos)` and `dist = vector.length(diff)`.
      * Set velocity `vector.multiply(vector.normalize(diff), self.speed)` so client interpolation remains silky-smooth between server steps.
      * If `dist <= self.speed * dtime` (reached waypoint within this step): snap `self.object:set_pos(target)` and increment `self.wp_index = self.wp_index + 1`. If `self.wp_index >= #self.waypoints`, call `self.object:remove()`.

### Side-Loading Insertion (`luantorio.conveyor.insert_at(pos, item_name, count)`)
* Look up `line_id = meta:get_string("line_id")` and `start_index = meta:get_int("line_index")` (clamped to `1 .. line.length`).
* Check `#line.queue < line.length and not line.jammed` (allow perpendicular belts to push into `pos` without being blocked by the main line's `last_pull_time` cooldown, while still respecting the 1-item-per-block capacity).
* `local remaining_steps = line.length - start_index + 1`
* `local transit_time_us = remaining_steps * TICK_US`
* Insert into `line.queue` with `ready_time = current_time + transit_time_us`, `start_index = start_index`, `spawn_time = current_time`.
* Call `luantorio.conveyor.spawn_visual_item(line, item_name, start_index, current_time)`.

---

## 5. Required Texture Assets

Add two 16×64 (4-frame vertical spritesheet) animated textures to `textures/`:
* `luantorio_conveyor_turn_left_animated.png` — Animated belt curving 90° counter-clockwise (from back/bottom edge to left edge).
* `luantorio_conveyor_turn_right_animated.png` — Animated belt curving 90° clockwise (from back/bottom edge to right edge).

---

## 6. Acceptance Criteria

1. **Unified Polyline & Length:** Place 3 conveyors North, turn East for 4 conveyors, and turn South for 3 conveyors between two `luantorio:cache` nodes. Right-clicking any segment reports a single unified `Total Length: 10`, and total transit time is `10 * 0.25s = 2.5s`.
2. **Automatic Corner Visuals:** The two corner nodes automatically swap to `luantorio:conveyor_turn_right` (or `_turn_left` when turning counter-clockwise). Digging the downstream leg automatically reverts the corner node back to a straight `luantorio:conveyor`.
3. **Smooth 3D Item Cornering:** Items spawned on the belt follow the polyline centerlines and make crisp 90° turns at every corner without flying off the belt or clipping through adjacent blocks.
4. **Corner Break & Salvage:** Digging a corner node in the middle of a full polyline splits the line into two straight polylines, preserves items in both halves up to their new lengths, drops the 1 item from the broken corner on the ground, and leaves zero ghost lines in `mod_storage`.
5. **T-Junction Side-Loading:** Running a secondary conveyor perpendicularly into the side of an existing polyline keeps the main polyline intact and feeds items onto the middle segment (`line_index > 1`), which then travel the remaining distance to `head_pos`.