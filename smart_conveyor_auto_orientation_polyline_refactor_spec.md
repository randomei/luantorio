# Luantorio: Rail-Style Smart Conveyors, Wrench Tool & Machine Ports — AI Agent Specification

This document provides complete, self-contained instructions for an AI coding agent to **completely refactor** `luantorio`'s conveyor system (`api_conveyor.lua`, `conveyor.lua`, `api_storage.lua`), add a **Wrench tool** (`wrench.lua`), and standardize **Left-Input / Right-Output** ports for industrial machines (`electric_crusher.lua`, `electric_smelter.lua`).

---

## 1. Global Coding Standards & Engine Constraints

Follow these rules strictly across all modified and newly created files:

* **Engine Namespace:** Always use `core.*` (never the legacy `minetest.*` alias).
* **Language Policy:** All Lua code, variable names, comments, node descriptions, `infotext`, chat messages, and formspec labels must be strictly in **English**.
* **Localization:** Wrap all user-facing strings in `local S = core.get_translator("luantorio")`.
* **JSON Serialization Safety (`mod_storage`):** Luanti's `core.write_json()` converts empty Lua tables `{}` into JSON `null`, which `core.parse_json()` returns as `nil`. Always sanitize loaded structures (`line.queue = line.queue or {}`, `line.nodes = line.nodes or {}`).
* **Node State Swapping:** Use `core.swap_node(pos, {name = ..., param2 = ...})` when rotating or switching conveyor variants so `line_id` metadata is preserved without triggering `after_place_node` or `after_dig_node`.
* **Protection Compliance:** Enforce `core.is_protected(pos, player_name)` (and `core.record_protection_violation(pos, player_name)`) inside `on_place`, `can_dig`, `on_rightclick`, detached inventory callbacks, and Wrench usage.
* **Conveyor Flow Orientation Convention:** `luantorio` conveyors use inverted `facedir` so items flow **away** from the placing player:
  ```lua
  local function get_flow_dir(node)
      return vector.multiply(core.facedir_to_dir(node.param2), -1)
  end

  local function flow_dir_to_param2(dir)
      return core.dir_to_facedir(vector.multiply(dir, -1))
  end
  ```
  All conveyor variants (`luantorio:conveyor`, `luantorio:conveyor_turn_left`, `luantorio:conveyor_turn_right`) encode their **outgoing** direction in `param2` using this exact rule.

---

## 2. Module Load Order (`init.lua`)

Ensure `wrench.lua` is loaded after `api_conveyor.lua` and `conveyor.lua`:

* `api_storage.lua` -> `api_conveyor.lua` -> `api_energy.lua` -> `api_recipes.lua` -> `cache.lua` -> `strongbox.lua` -> `conveyor.lua` -> `wrench.lua` (**NEW**) -> `cable.lua` -> `solid_generator.lua` -> `electric_crusher.lua` -> `electric_smelter.lua`.

---

## 3. Machine Port Registry & Left-In / Right-Out Standard (`api_conveyor.lua` & Machines)

### Coordinate Basis for Machine Faces (Player-Facing Convention)

In Luanti's left-handed coordinate system (`+X` East, `+Y` Up, `+Z` North), when a player faces North (`+Z`) and places a `facedir` machine, `core.facedir_to_dir(node.param2)` returns the vector pointing **away** from the player (the machine's **back** face, `+Z`), while the machine's **front** face (screen) faces the player (`-Z`).

Compute the machine's local basis vectors from `local back = core.facedir_to_dir(node.param2)`:

* `back  = {x = back.x,  y = 0, z = back.z}`
* `front = {x = -back.x, y = 0, z = -back.z}`
* `right = {x = back.z,  y = 0, z = -back.x}` *(Player's right when looking at the machine's front)*
* `left  = {x = -back.z, y = 0, z = back.x}`  *(Player's left when looking at the machine's front)*
* `top   = {x = 0, y = 1,  z = 0}`
* `bottom = {x = 0, y = -1, z = 0}`

### Standard Machine Port Assignments

Register ports via `luantorio.conveyor.register_machine_ports(node_name, port_def)`:

1. **Electric Crusher (`luantorio:electric_crusher`, `luantorio:electric_crusher_active`):**
   * `inputs = {left = true}`
   * `outputs = {right = true}`
   * **Update `electric_crusher.lua`:** Auto-push finished items from `"dst"` to the **right** neighbor (`right_pos = vector.add(pos, right_dir)`) instead of the back. Update side textures so the left face shows an input port texture (`luantorio_machine_input.png`) and the right face shows an output port texture (`luantorio_machine_output.png`).
2. **Electric Smelter (`luantorio:electric_smelter`, `luantorio:electric_smelter_active`):**
   * `inputs = {left = true}`
   * `outputs = {right = true}`
   * **Update `electric_smelter.lua`:** Auto-push finished items from `"dst"` to the **right** neighbor (`right_pos = vector.add(pos, right_dir)`). Use matching left-input / right-output side textures.
3. **Solid-Fuel Generator (`luantorio:solid_generator`, `luantorio:solid_generator_active`):**
   * `inputs = {left = true, back = true, right = true, top = true}` (accepts fuel from any non-front side)
   * `outputs = {}`
4. **Passive Storages (`luantorio:cache`, `luantorio:strongbox`):**
   * Have no fixed ports; classified as `"storage"` (can act as either source or target depending on belt connection).

---

## 4. Rail-Style Smart Auto-Orientation with Retroactive Bending (`api_conveyor.lua` & `conveyor.lua`)

Instead of relying on the player's camera angle, conveyors use a **rail-like open-end connection algorithm** adapted for directed flow. Players can walk sideways, backward, or place belts in an L-shape, and existing open-ended belts will automatically bend to connect.

### Open-End & Locked-Belt Definitions

For any existing conveyor node at `npos` with outgoing vector `nflow = get_flow_dir(nnode)`:

* **Is Head Connected (`has_connected_head(npos)`):**
  Returns `true` if the block at `target = vector.add(npos, nflow)` is:
  * another conveyor whose flow does not point directly back into `npos`, OR
  * a `"storage"` node (`luantorio:cache`, `luantorio:strongbox`), OR
  * a registered machine whose face touching `npos` is an `"input"`.
  If `false`, `npos` has an **Open Head** (free output end).
* **Is Tail Connected (`has_connected_tail(npos)`):**
  Returns `true` if any of the 4 horizontal neighbors of `npos` is:
  * a conveyor pointing directly into `npos` (`vector.add(mpos, mflow) == npos`), OR
  * a `"storage"` node behind `npos` (`vector.subtract(npos, nflow)`), OR
  * a registered machine whose face touching `npos` is an `"output"`.
  If `false`, `npos` has an **Open Tail** (free input end).
* **Locked Rule:** If a conveyor has **both** a connected Head and a connected Tail, it is **locked** and must **never** be retroactively bent by newly placed adjacent belts. This protects parallel Main Bus lines from accidental interference.

### Placement Algorithm (`on_place` in `conveyor.lua`)

1. **Protection & Manual Override (`Sneak`):**
   * Check `core.is_protected(pos, player_name)`.
   * Compute `default_flow` from the player's horizontal look direction (`core.facedir_to_dir(core.dir_to_facedir(look_dir))` inverted).
   * If `placer:get_player_control().sneak` is held: skip all auto-orientation and retroactive bending; place `"luantorio:conveyor"` with `flow_dir_to_param2(default_flow)`.

2. **Scan the 4 Horizontal Neighbors of `pos` (`+X, -X, +Z, -Z`):**
   Categorize each neighbor `npos` (with offset `dir_to_neighbor = vector.subtract(npos, pos)` and `dir_from_neighbor = vector.subtract(pos, npos)`):
   * `open_heads`: adjacent conveyors with `not has_connected_head(npos)` (can retroactively bend to feed INTO `pos`).
   * `open_tails`: adjacent conveyors with `not has_connected_tail(npos)` (can receive flow FROM `pos`).
   * `machine_outputs`: adjacent machines whose face toward `pos` is an `"output"` (feed INTO `pos`).
   * `machine_inputs`: adjacent machines whose face toward `pos` is an `"input"` (receive FROM `pos`).
   * `storages`: adjacent `luantorio:cache` or `luantorio:strongbox` nodes.

3. **Resolve Connection & Retroactive Bending (Strict Priority Order):**
   Let `sources` = `open_heads` (preferred) + `machine_outputs` + `storages`.
   Let `targets` = `open_tails` (preferred) + `machine_inputs` + `storages`.

   * **Priority 1 — Bridge / Stitch (`Source -> pos -> Target`):**
     * Find a distinct pair `(src, dst)` where `src ~= dst` (preferring conveyor `open_heads`/`open_tails` and machine ports over passive `storages`).
     * Set `chosen_dir = vector.subtract(dst.pos, pos)` (points from `pos` into `dst`).
     * If `src.type == "open_head"`: **retroactively bend `src`** via `core.swap_node(src.pos, {name = src.node.name, param2 = flow_dir_to_param2(vector.subtract(pos, src.pos))})` so `src` now points directly into `pos`.
   * **Priority 2 — Extend Forward from an Open Head (`Open Head -> pos`):**
     * If `#open_heads >= 1`:
       * Pick `src = open_heads[1]` (if multiple, prefer the one already pointing into `pos`, or the one clicked via `pointed_thing.under`).
       * Compute `in_dir = vector.subtract(pos, src.pos)`.
       * **Retroactively bend `src`** to point into `pos`: `core.swap_node(src.pos, {name = src.node.name, param2 = flow_dir_to_param2(in_dir)})`.
       * Set `chosen_dir = in_dir` (new belt continues straight along the vector from `src` to `pos`, completely ignoring perpendicular camera angle!).
   * **Priority 3 — Extend Backward from an Open Tail (`pos -> Open Tail`):**
     * If `#open_tails >= 1`:
       * Pick `dst = open_tails[1]`.
       * Set `chosen_dir = vector.subtract(dst.pos, pos)` (points directly into `dst`).
   * **Priority 4 — Snap to Machine Port:**
     * If `#machine_outputs >= 1`: set `chosen_dir = vector.subtract(pos, machine_outputs[1].pos)` (pulls away from machine's right output).
     * Else if `#machine_inputs >= 1`: set `chosen_dir = vector.subtract(machine_inputs[1].pos, pos)` (pushes into machine's left input).
   * **Priority 5 — Snap to Passive Storage:**
     * If `#storages >= 1`: set `chosen_dir = vector.subtract(pos, storages[1].pos)` (defaults to pulling **out** of the storage; players can flip the line with the Wrench if needed).
   * **Priority 6 — Standalone Fallback:**
     * Set `chosen_dir = default_flow`.

4. **Place & Rebuild:**
   * Place `"luantorio:conveyor"` at `pos` with `param2 = flow_dir_to_param2(chosen_dir)`.
   * Call `luantorio.conveyor.rebuild_line_at(pos)` (which automatically merges the polyline and updates straight / `turn_left` / `turn_right` visual variants for `pos` and any retroactively bent neighbors).

---

## 5. Unified Polyline Topology & Visual Corners (`api_conveyor.lua` & `conveyor.lua`)

* **O(1) Spatial Index:** Maintain `luantorio.conveyor.node_to_line[core.hash_node_position(pos)] = line_id` in memory, rebuilt on startup and on every `rebuild_line_at` / `after_dig_node`.
* **Batched Persistence:** Mark `luantorio.conveyor.dirty = true` during ticks and flush to `mod_storage` every `5.0` seconds plus in `core.register_on_shutdown`. Rebase queued `ready_time` timestamps to `core.get_us_time()` on startup.
* **Three Conveyor Nodes (group `luantorio_conveyor = 1`):**
  * `luantorio:conveyor` (straight)
  * `luantorio:conveyor_turn_left` (`not_in_creative_inventory = 1`, `drop = "luantorio:conveyor"`)
  * `luantorio:conveyor_turn_right` (`not_in_creative_inventory = 1`, `drop = "luantorio:conveyor"`)
* **Corner Variant Calculation (`compute_visual_variant(nodes, i)`):**
  * At `i == 1` (`tail_pos`): always `"luantorio:conveyor"`.
  * At `i > 1`: `in_dir = vector.subtract(nodes[i], nodes[i - 1])`, `out_dir = get_flow_dir(core.get_node(nodes[i]))`.
  * `cross = in_dir.x * out_dir.z - in_dir.z * out_dir.x`:
    * `cross == 0` -> `"luantorio:conveyor"`
    * `cross > 0` -> `"luantorio:conveyor_turn_left"`
    * `cross < 0` -> `"luantorio:conveyor_turn_right"`
* **Segmented 3D Item Entity (`luantorio:visual_item`):**
  * Drive `luantorio:visual_item` along the polyline's `waypoints` array (`nodes[start_index .. length]` at `y - 0.25`, updating `set_velocity` at each waypoint) so items turn crisply around 90° bends.
* **Storage API (`api_storage.lua`):**
  * Delegate `luantorio.conveyor.is_conveyor(node.name)` inside `luantorio.storage.insert` directly to `luantorio.conveyor.insert_at(pos, item_name, count)`.

---

## 6. Wrench Tool (`wrench.lua`)

Create a new file `wrench.lua` registering `luantorio:wrench` (`core.register_tool`):

* **Item Definition:**
  * `description = S("Factory Wrench")`
  * `inventory_image = "luantorio_wrench.png"`
  * No wear / infinite durability (utility tool).
* **Left-Click (`on_use`) — Reverse Entire Conveyor Line (180° Flip):**
  * When used on any `luantorio_conveyor` node (after `core.is_protected` check):
    1. Call `luantorio.conveyor.reverse_line_at(pos)`:
       * Look up `line = luantorio.conveyor.lines[line_id]`.
       * Iterate through `line.nodes` in reverse order: for each node `nodes[i]`, compute its new outgoing direction pointing toward `nodes[i - 1]` (and for `nodes[1]`, invert its old outgoing direction `vector.multiply(old_flow, -1)`).
       * Swap each node's `param2` via `core.swap_node` and call `luantorio.conveyor.rebuild_line_at(pos)` so all corner variants (`turn_left` <-> `turn_right`), `tail_pos`/`head_pos`, `source_pos`/`target_pos`, and queued item timers update cleanly.
    2. Send a brief chat confirmation to the player: `S("Conveyor line direction reversed.")`.
* **Right-Click (`on_place`) — Rotate Single Block / Machine 90° CW:**
  * When right-clicking a `luantorio_conveyor` node: rotate its `param2` 90° clockwise horizontally (`(param2 + 1) % 4`) via `core.swap_node`, then call `luantorio.conveyor.rebuild_line_at(pos)` and `luantorio.conveyor.update_adjacent(pos)`.
  * When right-clicking a `luantorio` machine (`luantorio:electric_crusher`, `luantorio:electric_smelter`, `luantorio:solid_generator`, including `_active` variants): rotate its horizontal `param2` 90° clockwise via `core.swap_node` and call `luantorio.conveyor.update_adjacent(pos)` so adjacent belts immediately detect the rotated Left-Input / Right-Output ports.

---

## 7. Required Texture Assets

Ensure placeholder textures exist in `textures/`:

* `luantorio_conveyor_turn_left_animated.png` (16×64, 4-frame vertical spritesheet)
* `luantorio_conveyor_turn_right_animated.png` (16×64, 4-frame vertical spritesheet)
* `luantorio_wrench.png` (16×16 tool icon)
* `luantorio_machine_input.png` (16×16 left-side input port indicator for Crusher/Smelter)
* `luantorio_machine_output.png` (16×16 right-side output port indicator for Crusher/Smelter)

---

## 8. Acceptance Criteria

1. **Rail-Style L-Shape Building:** Walk sideways and place a chain of conveyors turning 90° without rotating the camera. Each previous open-ended conveyor must retroactively bend into `turn_left` / `turn_right` and form a single unified polyline.
2. **Locked Main Bus Protection:** Build two parallel conveyor lines 1 block apart, then place a third belt adjacent to the middle of the first line. The locked middle blocks of the first line must NOT bend or break.
3. **Left-In / Right-Out Machines:** Place an `Electric Crusher` and an `Electric Smelter`. Placing a conveyor on the machine's **left** side snaps it into the machine (input); placing a conveyor on the machine's **right** side snaps it away from the machine (output) and receives auto-pushed items.
4. **Wrench Reversal & Rotation:** Left-clicking any segment of a curved polyline with `luantorio:wrench` reverses the entire polyline's flow direction and swaps all corner visuals cleanly; right-clicking a machine rotates it 90° and updates adjacent belts.
5. **Sneak Override:** Holding `Sneak` while placing a conveyor disables auto-orientation and retroactive bending.