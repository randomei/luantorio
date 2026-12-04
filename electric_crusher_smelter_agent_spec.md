# Luantorio: Electric Crusher & Electric Smelter — AI Agent Specification

This document provides complete, self-contained implementation instructions for an AI coding agent to build the shared machine recipe registry (`api_recipes.lua`), the Tier 1 Electric Crusher (`luantorio:electric_crusher`), and the Tier 1 Electric Smelter (`luantorio:electric_smelter`) for the Luanti mod `luantorio`.

---

## 1. Global Coding Standards & Engine Constraints

Follow these rules strictly across all created and modified files:

*   **Engine Namespace:** Always use `core.*` (never the legacy `minetest.*` alias).
*   **Language Policy:** All Lua code, identifiers, comments, node descriptions, `infotext`, chat messages, and formspec labels must be strictly in **English**.
*   **Localization:** Wrap all user-facing strings in `local S = core.get_translator("luantorio")` (use parameterized `S("...@1...", ...)` where dynamic values are formatted).
*   **Unloaded Chunks (`ignore`):** `core.get_node(pos)` returns `{name = "ignore", param1 = 0, param2 = 0}` for unloaded mapblocks. Never crash when encountering `"ignore"`.
*   **Node State Swapping:** Use `core.swap_node(pos, {name = ..., param2 = node.param2})` when toggling between idle and `_active` states so metadata, inventories, and running node timers are preserved without firing `on_construct` / `on_destruct`.
*   **Protection Compliance:** Check `core.is_protected(pos, player_name)` (and call `core.record_protection_violation(pos, player_name)`) inside `can_dig` and all `allow_metadata_inventory_*` callbacks.
*   **Conveyor Flow Orientation:** Remember the established `luantorio` placement convention: `core.facedir_to_dir(node.param2)` points toward the placing player (the machine's front/face). Therefore, the vector pointing **away** from the front face (or into adjacent output blocks) is `local front_dir = core.facedir_to_dir(node.param2)`, while the back of the machine is `vector.multiply(front_dir, -1)`. Auto-pushing finished products must target the **back** or **right/left** output port consistently (defined explicitly in Section 3 below).

---

## 2. Module Load Order (`init.lua`)

Update `init.lua` to load the new recipe API and machine nodes in this exact dependency order:

| Load Order | File Name | Responsibility |
| :--- | :--- | :--- |
| **1** | `api_storage.lua` | Universal storage API (update `insert` and `extract_any` for machines) |
| **2** | `api_conveyor.lua` | Virtual conveyor pipelines (unchanged) |
| **3** | `api_energy.lua` | Virtual energy grid API (unchanged) |
| **4** | `api_recipes.lua` | **[NEW]** Custom machine recipe registry (crushing, plus engine `cooking` fallback) |
| **5** | `cache.lua` | Multiblock Cache (unchanged) |
| **6** | `strongbox.lua` | Strongbox chest (unchanged) |
| **7** | `conveyor.lua` | Conveyor belt node (unchanged) |
| **8** | `cable.lua` | Tier 1 LV Copper Cable (unchanged) |
| **9** | `solid_generator.lua` | Tier 1 Solid-Fuel Generator (unchanged) |
| **10** | `electric_crusher.lua` | **[NEW]** Tier 1 Electric Crusher (`luantorio:electric_crusher` + `_active`) |
| **11** | `electric_smelter.lua` | **[NEW]** Tier 1 Electric Smelter (`luantorio:electric_smelter` + `_active`) |

---

## 3. Shared Machine Architecture & I/O Conventions

Both `luantorio:electric_crusher` and `luantorio:electric_smelter` share an identical physical and logical layout so players experience consistent factory automation:

### Port & Automation Layout (Directional I/O)
*   **Front Face (`front_dir = core.facedir_to_dir(node.param2)`):** Displays the machine screen/furnace front texture (animated when `_active`). Never pushes items out of the front face.
*   **Auto-Push Output (`back_pos = vector.subtract(pos, front_dir)`):** At the end of a work cycle (and whenever the `"dst"` slot is non-empty), the machine automatically attempts to push finished items into `back_pos` via `luantorio.storage.insert(back_pos, item_name, count)`.
    *   *Conveyor Compatibility:* Because conveyors placed facing away from a machine expect items pushed into their tail (`insert`), placing a conveyor behind the machine (pointing away) seamlessly receives the machine's output.
    *   *Storage Compatibility:* Placing a `luantorio:cache` or `luantorio:strongbox` directly behind the machine also receives items automatically.
*   **Input & Side/Top Pulling:**
    *   Conveyors pointing into any non-output face (top, left, right, front) insert items into the machine's `"src"` inventory via `luantorio.storage.insert`.
    *   If a player places a conveyor pulling *from* the machine without relying on auto-push, `luantorio.storage.extract_any(pos, max_count)` extracts finished items from the `"dst"` inventory slot.

### Inventory Lists
Each machine defines two `NodeMetaRef` inventory lists:
*   `"src"` (size `1`): Input raw material slot. Only accepts items that have a valid recipe for that machine type.
*   `"dst"` (size `1`): Output finished product slot. Players cannot manually put items into `"dst"` (`allow_metadata_inventory_put` returns `0` for `listname == "dst"`).

### Brownout / Partial Energy Handling (Factorio-style)
Because `luantorio.energy` distributes energy proportionally during deficits (`satisfaction` from `0.0` to `1.0`), machines must **not** require a full second of energy in one lump sum to make progress:
*   Each machine has `ENERGY_PER_SEC` (e.g., `60 FE/s`) and `CAPACITY` (e.g., `2000 FE`).
*   On every `on_timer` tick (`1.0` second interval), the machine checks how much `energy` is currently in its local buffer (`meta:get_int("energy")`):
    *   `local available = math.min(energy, ENERGY_PER_SEC)`
    *   If `available > 0`, it consumes `available` from `energy` and advances `work_progress` (measured in `FE` invested toward `recipe.energy_cost`) by `available`.
    *   At 100% power (`60 FE` available), a `180 FE` recipe completes in `3.0` seconds. At 50% power (`30 FE` available), it completes in `6.0` seconds without stalling or wasting energy.

### Dismantling & Protection (`can_dig`)
*   Return `false` if `core.is_protected(pos, player_name)` (and record violation).
*   Return `false` if `not inv:is_empty("src")` or `not inv:is_empty("dst")`.
*   Require a tool with `toolcaps.groupcaps.cracky` defined.

---

## 4. Recipe & Ore Processing Registry (`api_recipes.lua`)

Create `api_recipes.lua` to manage machine recipes cleanly and decouple recipes from node definitions.

### API Structure

```lua
luantorio = luantorio or {}
luantorio.recipes = {}
luantorio.recipes.crushing = {}
luantorio.recipes.smelting = {}

-- Register a crushing recipe:
-- luantorio.recipes.register_crushing(input_item, {
--     output = "luantorio:iron_dust 2", -- Itemstring with optional count
--     energy = 180,                   -- Total FE required (at 60 FE/s = 3.0s)
-- })
function luantorio.recipes.register_crushing(input_name, def)
    luantorio.recipes.crushing[input_name] = {
        output = def.output,
        energy = def.energy or 180,
    }
end

-- Register a custom electric smelting recipe (overrides vanilla cooking if desired):
function luantorio.recipes.register_smelting(input_name, def)
    luantorio.recipes.smelting[input_name] = {
        output = def.output,
        energy = def.energy or 120,
    }
end

-- Lookup helper for Crusher:
function luantorio.recipes.get_crushing(item_name)
    return luantorio.recipes.crushing[item_name]
end

-- Lookup helper for Smelter (checks custom luantorio.recipes.smelting first,
-- then falls back to Luanti's built-in "cooking" recipes via core.get_craft_result):
function luantorio.recipes.get_smelting(item_name)
    if luantorio.recipes.smelting[item_name] then
        return luantorio.recipes.smelting[item_name]
    end
    local res = core.get_craft_result({
        method = "cooking",
        width = 1,
        items = {ItemStack(item_name .. " 1")},
    })
    if res and not res.item:is_empty() then
        -- Convert vanilla cooktime (seconds) to FE at 40 FE/s baseline (min 80 FE)
        local cook_time = (res.time and res.time > 0) and res.time or 3.0
        return {
            output = res.item:to_string(),
            energy = math.max(80, math.floor(cook_time * 40)),
        }
    end
    return nil
end
```

### Default Ores, Dusts & Starter Recipes (Registered in `api_recipes.lua`)
Register basic crushed dust items (`core.register_craftitem`) so the Crusher -> Smelter ore-doubling chain works out of the box alongside standard `default` (Minetest Game) nodes if present:

1.  **Craftitems (`core.register_craftitem`):**
    *   `luantorio:iron_dust` — `S("Iron Dust")`, `inventory_image = "luantorio_iron_dust.png"`
    *   `luantorio:copper_dust` — `S("Copper Dust")`, `inventory_image = "luantorio_copper_dust.png"`
    *   `luantorio:gold_dust` — `S("Gold Dust")`, `inventory_image = "luantorio_gold_dust.png"`
    *   `luantorio:tin_dust` — `S("Tin Dust")`, `inventory_image = "luantorio_tin_dust.png"`
    *   `luantorio:coal_dust` — `S("Coal Dust")`, `inventory_image = "luantorio_coal_dust.png"`
2.  **Default Crushing Recipes (Ore Doubling & Stone Processing):**
    *   `"default:stone"` -> `{output = "default:cobble 1", energy = 120}`
    *   `"default:cobble"` -> `{output = "default:gravel 1", energy = 120}`
    *   `"default:gravel"` -> `{output = "default:sand 1", energy = 120}`
    *   `"default:stone_with_iron"` -> `{output = "luantorio:iron_dust 2", energy = 180}`
    *   `"default:iron_lump"` -> `{output = "luantorio:iron_dust 2", energy = 180}`
    *   `"default:stone_with_copper"` -> `{output = "luantorio:copper_dust 2", energy = 180}`
    *   `"default:copper_lump"` -> `{output = "luantorio:copper_dust 2", energy = 180}`
    *   `"default:stone_with_gold"` -> `{output = "luantorio:gold_dust 2", energy = 240}`
    *   `"default:gold_lump"` -> `{output = "luantorio:gold_dust 2", energy = 240}`
    *   `"default:stone_with_tin"` -> `{output = "luantorio:tin_dust 2", energy = 180}`
    *   `"default:tin_lump"` -> `{output = "luantorio:tin_dust 2", energy = 180}`
    *   `"default:coal_lump"` -> `{output = "luantorio:coal_dust 1", energy = 120}`
3.  **Dust-to-Ingot Smelting Recipes (both `luantorio.recipes.register_smelting` and `core.register_craft({type = "cooking", ...})`):**
    *   `"luantorio:iron_dust"` -> `"default:steel_ingot 1"` (`energy = 120`)
    *   `"luantorio:copper_dust"` -> `"default:copper_ingot 1"` (`energy = 120`)
    *   `"luantorio:gold_dust"` -> `"default:gold_ingot 1"` (`energy = 160`)
    *   `"luantorio:tin_dust"` -> `"default:tin_ingot 1"` (`energy = 120`)

---

## 5. Tier 1 Electric Crusher (`electric_crusher.lua`)

### Balance Constants
```lua
local ENERGY_PER_SEC = 60   -- FE/s consumed at full speed
local MAX_ENERGY = 2000     -- Internal FE buffer capacity
local MAX_INPUT = 120       -- Max FE/s accepted from grid (allows fast buffer recharge)
```

### Dual Node Registration
*   **Idle Node:** `luantorio:electric_crusher`
    *   `description = S("Electric Crusher")`
    *   `paramtype2 = "facedir"`
    *   `groups = {cracky = 2, luantorio_energy_lv = 1}`
    *   Textures: `luantorio_machine_top.png`, `luantorio_machine_bottom.png`, `luantorio_machine_side.png`, `luantorio_machine_output.png` (back), `luantorio_machine_side.png`, `luantorio_crusher_front.png`.
*   **Active Node:** `luantorio:electric_crusher_active`
    *   `description = S("Electric Crusher")`
    *   `paramtype2 = "facedir"`, `light_source = 6`, `drop = "luantorio:electric_crusher"`
    *   `groups = {cracky = 2, luantorio_energy_lv = 1, not_in_creative_inventory = 1}`
    *   Animated front texture (`luantorio_crusher_front_animated.png` with `vertical_frames`).
*   **Energy Registration:** Register **both** `luantorio:electric_crusher` and `luantorio:electric_crusher_active` via `luantorio.energy.register_node`:
    *   `role = "consumer"`, `tier = 1`, `capacity = MAX_ENERGY`, `max_input = MAX_INPUT`, `max_output = 0`
    *   `on_energy_received(pos, amount)`: If `not inv:is_empty("src")`, ensure `core.get_node_timer(pos):start(1.0)` is started so a stalled machine wakes up immediately when power returns.

### Formspec & UI
*   `size[8,9]`
*   Input slot `"src"` at `2,1.5;1,1`
*   Progress arrow / bar between `"src"` and `"dst"` using `image[3.5,1.5;1,1;gui_furnace_arrow_bg.png^[lowpart:<pct>:gui_furnace_arrow_fg.png^[transformR270]` (or a clean `luantorio_progress_bg.png` / `luantorio_progress_fg.png` bar).
*   Output slot `"dst"` at `5,1.5;1,1`
*   Energy bar on the left (`0.5,0.5;0.5,3`) using `lowpart` + numeric tooltip/label (`<energy>/<MAX_ENERGY> FE`).
*   Player `"main"` inventory at `0,5;8,4` with `listring` for `"src"`, `"dst"`, and `"main"`.

### Timer Execution Loop (`on_timer`, 1.0s interval)
1.  **Auto-Push Output First:**
    *   Inspect `dst_stack = inv:get_stack("dst", 1)`.
    *   If `not dst_stack:is_empty()`:
        *   Compute `back_pos = vector.subtract(pos, core.facedir_to_dir(node.param2))`.
        *   Call `local leftover = luantorio.storage.insert(back_pos, dst_stack:get_name(), dst_stack:get_count())`.
        *   If `leftover < dst_stack:get_count()`, update `dst_stack:set_count(leftover)` and `inv:set_stack("dst", 1, dst_stack)`.
2.  **Validate Recipe & Output Space:**
    *   Inspect `src_stack = inv:get_stack("src", 1)`.
    *   Look up `recipe = not src_stack:is_empty() and luantorio.recipes.get_crushing(src_stack:get_name()) or nil`.
    *   If `not recipe`: reset `work_progress = 0`, swap node to idle `luantorio:electric_crusher`, update `infotext` (`Electric Crusher: Idle (<energy>/<MAX_ENERGY> FE)`), update `formspec`, and return `false` (stop timer).
    *   Check if `inv:room_for_item("dst", ItemStack(recipe.output))` is `true`. If `false` (output slot blocked/full): swap to idle node, set `infotext` to `Output Full`, update `formspec`, and return `false` (will wake up when player takes from `"dst"` or downstream space clears).
3.  **Consume Energy & Advance Progress:**
    *   Read `energy = meta:get_int("energy")` and `progress = meta:get_int("work_progress")`.
    *   `local spend = math.min(energy, ENERGY_PER_SEC)`
    *   If `spend > 0`:
        *   `energy = energy - spend`
        *   `progress = progress + spend`
        *   `meta:set_int("energy", energy)`
4.  **Complete Craft Cycle:**
    *   If `progress >= recipe.energy`:
        *   `progress = progress - recipe.energy`
        *   `src_stack:take_item(1)`
        *   `inv:set_stack("src", 1, src_stack)`
        *   `inv:add_item("dst", ItemStack(recipe.output))`
        *   Immediately attempt one auto-push to `back_pos` so output flows smoothly onto conveyors without a 1-second delay.
5.  **State & UI Update:**
    *   `meta:set_int("work_progress", progress)`
    *   `local is_working = (spend > 0)`
    *   Swap node to `luantorio:electric_crusher_active` if `is_working`, else `luantorio:electric_crusher`.
    *   Update `infotext` (`Electric Crusher: Active (<pct>% | <energy>/<MAX_ENERGY> FE)` or `No Power`) and `formspec`.
    *   Return `is_working` (keep timer running while powered and working; sleep if out of power until `on_energy_received` wakes it).

### Inventory & Topology Callbacks
*   `allow_metadata_inventory_put`: Reject if protected or `listname == "dst"`. For `"src"`, only allow if `luantorio.recipes.get_crushing(stack:get_name()) ~= nil`.
*   `on_metadata_inventory_put`: Start `core.get_node_timer(pos):start(1.0)`.
*   `on_metadata_inventory_take`: If `listname == "dst"` and `not inv:is_empty("src")`, start `core.get_node_timer(pos):start(1.0)`.
*   `after_place_node`: Call `luantorio.energy.on_node_placed(pos)` and `if luantorio.conveyor then luantorio.conveyor.update_adjacent(pos) end`.
*   `after_dig_node`: Call `luantorio.energy.on_node_removed(pos, oldmetadata)` and `if luantorio.conveyor then luantorio.conveyor.update_adjacent(pos) end`.

### Offline Catch-Up (`core.register_lbm`)
Register an LBM (`run_at_every_load = true`) for `{"luantorio:electric_crusher", "luantorio:electric_crusher_active"}`:
*   In `action(pos, node, dtime_s)`, if `dtime_s > 1`, calculate how many recipes can complete using the available `energy` in the machine's buffer, available items in `"src"`, and free stack space in `"dst"` during `dtime_s` seconds (at `ENERGY_PER_SEC`).
*   Deduct consumed `energy` and `"src"` items, add crafted outputs to `"dst"`, update `work_progress`, `infotext`, `formspec`, and restart the timer if work remains.

---

## 6. Tier 1 Electric Smelter (`electric_smelter.lua`)

Implement `luantorio:electric_smelter` and `luantorio:electric_smelter_active` following the **exact same architecture** as `electric_crusher.lua`, with these differences:

*   **Balance Constants:**
    *   `ENERGY_PER_SEC = 50` (`FE/s`)
    *   `MAX_ENERGY = 2000` (`FE`)
    *   `MAX_INPUT = 100` (`FE/s`)
*   **Recipe Lookup:** Uses `luantorio.recipes.get_smelting(item_name)` (supports both custom smelting recipes and all standard Luanti `cooking` recipes such as sand -> glass, cobble -> stone, raw food -> cooked food, and crushed dusts -> ingots).
*   **Textures:**
    *   Idle front: `luantorio_smelter_front.png`
    *   Active front: `luantorio_smelter_front_animated.png` (`vertical_frames`)
    *   Shared top/bottom/side/output textures (`luantorio_machine_top.png`, `luantorio_machine_bottom.png`, `luantorio_machine_side.png`, `luantorio_machine_output.png`).
*   **Energy & LBM Registration:** Register both `luantorio:electric_smelter` and `luantorio:electric_smelter_active` in `luantorio.energy.register_node` (`role = "consumer"`, `tier = 1`, `capacity = MAX_ENERGY`, `max_input = MAX_INPUT`) and in `core.register_lbm`.

---

## 7. Storage API Integration (`api_storage.lua`)

Update `luantorio.storage.insert` and `luantorio.storage.extract_any` in `api_storage.lua` so conveyors can feed raw materials into machines and pull finished outputs from them:

1.  **In `luantorio.storage.insert(pos, item_name, count)`:**
    *   Check if `node.name` is `"luantorio:electric_crusher"`, `"luantorio:electric_crusher_active"`, `"luantorio:electric_smelter"`, or `"luantorio:electric_smelter_active"`.
    *   Validate recipe eligibility:
        *   For Crusher nodes: `if not luantorio.recipes.get_crushing(item_name) then return count end`
        *   For Smelter nodes: `if not luantorio.recipes.get_smelting(item_name) then return count end`
    *   Insert into inventory list `"src"`: `local leftover = inv:add_item("src", item_name .. " " .. count)`.
    *   If `leftover:get_count() < count`, start `core.get_node_timer(pos):start(1.0)`.
    *   Return `leftover:get_count()`.

2.  **In `luantorio.storage.extract_any(pos, max_count)`:**
    *   Check if `node.name` is one of the four Crusher/Smelter node names.
    *   Inspect `stack = inv:get_stack("dst", 1)`.
    *   If `not stack:is_empty()`:
        *   `local to_take = math.min(max_count, stack:get_count())`
        *   `local taken = inv:remove_item("dst", stack:get_name() .. " " .. to_take)`
        *   If `taken:get_count() > 0` and `not inv:is_empty("src")`, ensure `core.get_node_timer(pos):start(1.0)` is started (in case the machine had paused due to `Output Full`).
        *   Return `taken:get_name(), taken:get_count()`.

---

## 8. Required Texture Assets

Ensure placeholder 16x16 (and 16x64 animated) PNG files exist in `textures/` for all referenced textures:
*   `luantorio_machine_top.png`, `luantorio_machine_bottom.png`, `luantorio_machine_side.png`, `luantorio_machine_output.png`
*   `luantorio_crusher_front.png`, `luantorio_crusher_front_animated.png` (16x64, 4 frames)
*   `luantorio_smelter_front.png`, `luantorio_smelter_front_animated.png` (16x64, 4 frames)
*   `luantorio_iron_dust.png`, `luantorio_copper_dust.png`, `luantorio_gold_dust.png`, `luantorio_tin_dust.png`, `luantorio_coal_dust.png`

---

## 9. Acceptance Criteria

Verify the following end-to-end factory scenarios after implementation:

1.  **Ore-Doubling Automation Chain:**
    *   `Cache (Iron Ore)` -> `Conveyor` -> `Electric Crusher` -> `Conveyor` -> `Electric Smelter` -> `Conveyor` -> `Cache (Steel Ingots)` powered by `Solid-Fuel Generator` + `LV Copper Cables`.
    *   1 Iron Ore must yield 2 Iron Dust in the Crusher, which automatically pushes onto the conveyor into the Smelter to yield 2 Steel Ingots.
2.  **Invalid Item Rejection:**
    *   Feeding a non-crushable item (e.g., `default:dirt`) into the Crusher via conveyor must leave the item on the conveyor and set the conveyor to `jammed` without inserting into `"src"`.
3.  **Brownout Scaling:**
    *   Connect 2 Crushers (`120 FE/s` total demand) to a single Tier 1 Solid-Fuel Generator (`40 FE/s` supply) with empty buffers. Both Crushers must operate smoothly at ~33% speed without stalling or losing energy.
4.  **Output Backpressure & Wake-Up:**
    *   Fill the Crusher's `"dst"` slot (or jam its output conveyor). The Crusher must pause (`Output Full`) without consuming further energy, and automatically resume processing once space is cleared.
5.  **Dismantling & Protection:**
    *   Machines containing items in either `"src"` or `"dst"` cannot be dug; empty machines can only be dug with a `cracky` tool and respect `core.is_protected`.