# Luantorio: New Ores, Basic Components, Starter Recipes & Constructor — AI Agent Specification

This document provides complete, self-contained implementation instructions for an AI coding agent to add **Lead** and **Silver** ores/metals, **Tier 1 single-resource basic components**, **crafting recipes for all existing starter blocks**, and the **Electric Constructor** (`luantorio:constructor`) to `luantorio`.

> **Important Note on Tin:** Tin (`default:stone_with_tin`, `default:tin_lump`, `default:tin_ingot`) already exists in `default` (Minetest Game). Do **not** register duplicate tin ores or ingots—use `default:tin_ingot` directly in recipes.

---

## 1. Global Coding Standards & Engine Constraints

Follow these rules strictly across all created and modified files:

* **Engine Namespace:** Always use `core.*` (never the legacy `minetest.*` alias).
* **Language Policy:** All Lua code, identifiers, comments, node descriptions, `infotext`, chat messages, and formspec labels must be strictly in **English**.
* **Localization:** Wrap all user-facing strings in `local S = core.get_translator("luantorio")`.
* **Node State Swapping:** Use `core.swap_node(pos, {name = ..., param2 = node.param2})` when toggling between idle and `_active` states so metadata, inventories, and running node timers are preserved.
* **Protection Compliance:** Check `core.is_protected(pos, player_name)` (and call `core.record_protection_violation`) in `can_dig`, `on_receive_fields`, and all `allow_metadata_inventory_*` callbacks.
* **Machine Port Standard:** Just like `electric_crusher` and `electric_smelter`, the Constructor uses **Left = Input (`"src"`)** and **Right = Output (`"dst"`)** with auto-pushing to the right neighbor.

---

## 2. Module Load Order (`init.lua`)

Update `init.lua` to load the new files in this dependency order:

1. `api_storage.lua` (update `insert` and `extract_any` for `luantorio:constructor`)
2. `api_conveyor.lua`
3. `api_energy.lua`
4. `api_recipes.lua` (add `luantorio.recipes.constructing` registry)
5. `ores.lua` (**NEW** — Lead & Silver ores, lumps, ingots, dusts, smelting/crushing)
6. `components.lua` (**NEW** — Tier 1 basic components + manual 3×3 & Constructor recipes)
7. `cache.lua`
8. `strongbox.lua`
9. `conveyor.lua`
10. `wrench.lua`
11. `splitter_merger.lua`
12. `conveyor_lift.lua`
13. `cable.lua`
14. `solid_generator.lua`
15. `electric_crusher.lua`
16. `electric_smelter.lua`
17. `constructor.lua` (**NEW** — Tier 1 Electric Constructor)
18. `crafts.lua` (**NEW** — Starter crafting recipes for all `luantorio` blocks and tools)

---

## 3. New Ores & Metals (`ores.lua`)

Register **Lead** and **Silver** using `core.register_node`, `core.register_craftitem`, `core.register_ore` (`ore_type = "scatter"`), `core.register_craft` (`type = "cooking"`), and `luantorio.recipes.register_crushing` / `register_smelting`.

### Lead
* **Ore Node:** `luantorio:stone_with_lead` (`description = S("Lead Ore")`, `tiles = {"default_stone.png^luantorio_mineral_lead.png"}`, `groups = {cracky = 2}`, `drop = "luantorio:lead_lump"`)
* **Mapgen (`core.register_ore`):** `ore_type = "scatter"`, `wherein = "default:stone"`, `clust_scarcity = 10 * 10 * 10`, `clust_num_ores = 5`, `clust_size = 3`, `y_max = -16`, `y_min = -2048`.
* **Craftitems:**
  * `luantorio:lead_lump` — `S("Lead Lump")`
  * `luantorio:lead_ingot` — `S("Lead Ingot")`
  * `luantorio:lead_dust` — `S("Lead Dust")`
* **Smelting & Crushing:**
  * Cooking (`core.register_craft`): `luantorio:lead_lump` -> `luantorio:lead_ingot`, `luantorio:lead_dust` -> `luantorio:lead_ingot`.
  * Crushing (`luantorio.recipes.register_crushing`): `luantorio:stone_with_lead` -> `luantorio:lead_dust 2` (`180 FE`), `luantorio:lead_lump` -> `luantorio:lead_dust 2` (`180 FE`).

### Silver
* **Ore Node:** `luantorio:stone_with_silver` (`description = S("Silver Ore")`, `tiles = {"default_stone.png^luantorio_mineral_silver.png"}`, `groups = {cracky = 2}`, `drop = "luantorio:silver_lump"`)
* **Mapgen (`core.register_ore`):** `ore_type = "scatter"`, `wherein = "default:stone"`, `clust_scarcity = 14 * 14 * 14`, `clust_num_ores = 4`, `clust_size = 3`, `y_max = -64`, `y_min = -31000`.
* **Craftitems:**
  * `luantorio:silver_lump` — `S("Silver Lump")`
  * `luantorio:silver_ingot` — `S("Silver Ingot")`
  * `luantorio:silver_dust` — `S("Silver Dust")`
* **Smelting & Crushing:**
  * Cooking (`core.register_craft`): `luantorio:silver_lump` -> `luantorio:silver_ingot`, `luantorio:silver_dust` -> `luantorio:silver_ingot`.
  * Crushing (`luantorio.recipes.register_crushing`): `luantorio:stone_with_silver` -> `luantorio:silver_dust 2` (`240 FE`), `luantorio:silver_lump` -> `luantorio:silver_dust 2` (`240 FE`).

---

## 4. Tier 1 Basic Components (`components.lua`)

Every basic component is made from **exactly one resource type**. Manual 3×3 crafting has an intentional **manual efficiency penalty** (requires more raw ingots or yields fewer parts) to motivate players to automate with the **Constructor**.

Register all 8 craftitems (`core.register_craftitem`), their manual `core.register_craft` recipes, and their efficient `luantorio.recipes.register_constructing` recipes:

| Component ID | Description | Manual 3×3 Recipe (Penalized) | Constructor Recipe (Efficient) | Constructor Energy |
| :--- | :--- | :--- | :--- | :---: |
| `luantorio:iron_plate` | `S("Iron Plate")` | `2× default:steel_ingot` (horizontal 2×1) -> `1` | `1× default:steel_ingot` -> `1` | `120 FE` |
| `luantorio:iron_rod` | `S("Iron Rod")` | `2× default:steel_ingot` (vertical 1×2) -> `2` | `1× default:steel_ingot` -> `2` | `120 FE` |
| `luantorio:iron_screw` | `S("Iron Screw")` | `1× luantorio:iron_rod` (shapeless) -> `4` | `1× luantorio:iron_rod` -> `6` | `100 FE` |
| `luantorio:copper_wire` | `S("Copper Wire")` | `1× default:copper_ingot` (shapeless) -> `2` | `1× default:copper_ingot` -> `3` | `100 FE` |
| `luantorio:tin_plate` | `S("Tin Plate")` | `2× default:tin_ingot` (horizontal 2×1) -> `1` | `1× default:tin_ingot` -> `1` | `120 FE` |
| `luantorio:tin_gear` | `S("Tin Gear")` | `4× default:tin_ingot` (plus shape, empty center) -> `1` | `2× default:tin_ingot` -> `1` | `160 FE` |
| `luantorio:lead_plate` | `S("Lead Plate")` | `2× luantorio:lead_ingot` (horizontal 2×1) -> `1` | `1× luantorio:lead_ingot` -> `1` | `140 FE` |
| `luantorio:silver_wire` | `S("Silver Wire")` | `1× luantorio:silver_ingot` (shapeless) -> `2` | `1× luantorio:silver_ingot` -> `3` | `120 FE` |

---

## 5. Starter Block Crafting Recipes (`crafts.lua`)

Register shaped `core.register_craft` recipes for all existing `luantorio` blocks and tools using only **Tier 1 basic components** and vanilla `default` items. No deadlocks: players can hand-craft their first Wrench, Generator, Cables, and Constructor from basic smelted ingots.

1. **Factory Wrench (`luantorio:wrench`, output `1`):**
   * `3× luantorio:iron_rod`, `1× luantorio:tin_gear`
2. **LV Copper Cable (`luantorio:cable_lv`, output `6`):**
   * Top & bottom rows empty; middle row: `luantorio:copper_wire`, `luantorio:tin_plate`, `luantorio:copper_wire` (plus `1× luantorio:copper_wire` above center -> `3× copper_wire + 1× tin_plate`).
3. **Conveyor Belt (`luantorio:conveyor`, output `4`):**
   * `3× luantorio:iron_plate` (top row), `1× luantorio:tin_gear` (center), `2× luantorio:iron_screw` (left & right of center).
4. **Conveyor Lift (`luantorio:conveyor_lift`, output `2`):**
   * `2× luantorio:conveyor`, `2× luantorio:iron_rod`, `1× luantorio:tin_gear`, `2× luantorio:iron_screw`.
5. **Conveyor Splitter (`luantorio:splitter`, output `1`):**
   * `2× luantorio:iron_plate`, `1× luantorio:conveyor`, `2× luantorio:tin_gear`, `2× luantorio:silver_wire`.
6. **Conveyor Merger (`luantorio:merger`, output `1`):**
   * `2× luantorio:tin_plate`, `1× luantorio:conveyor`, `2× luantorio:tin_gear`, `2× luantorio:silver_wire`.
7. **Strongbox (`luantorio:strongbox`, output `1`):**
   * `4× luantorio:tin_plate` (corners), `4× luantorio:iron_screw` (edges), `1× default:chest` (center).
8. **Cache (`luantorio:cache`, output `1`):**
   * `4× luantorio:iron_plate` (corners), `2× luantorio:tin_plate` (left/right), `2× luantorio:silver_wire` (top/bottom), `1× luantorio:strongbox` (center).
9. **Solid-Fuel Generator (`luantorio:solid_generator`, output `1`):**
   * `4× luantorio:lead_plate` (corners), `2× luantorio:copper_wire` (left/right), `1× luantorio:tin_gear` (top), `1× luantorio:iron_rod` (bottom), `1× default:furnace` (center).
10. **Electric Crusher (`luantorio:electric_crusher`, output `1`):**
    * `4× luantorio:lead_plate` (corners), `2× luantorio:tin_gear` (left/right), `2× luantorio:copper_wire` (top/bottom), `1× luantorio:iron_plate` (center).
11. **Electric Smelter (`luantorio:electric_smelter`, output `1`):**
    * `4× luantorio:iron_plate` (corners), `3× luantorio:copper_wire` (top/left/right), `1× luantorio:silver_wire` (bottom), `1× default:furnace` (center).
12. **Electric Constructor (`luantorio:constructor`, output `1`):**
    * `4× luantorio:iron_plate` (corners), `2× luantorio:tin_gear` (left/right), `2× luantorio:iron_screw` (top/bottom), `1× luantorio:copper_wire` (center).

---

## 6. Constructor Recipe Registry (`api_recipes.lua`)

Extend `api_recipes.lua` with an ordered list and ID lookup table for Constructor recipes so the machine's UI can display a clean recipe selector:

```lua
luantorio.recipes.constructing = {}       -- Ordered array of recipe defs for UI dropdown
luantorio.recipes.constructing_by_id = {} -- Lookup table keyed by recipe.id

-- luantorio.recipes.register_constructing({
--     id = "iron_plate",
--     label = "Iron Plate (1 Steel Ingot -> 1)",
--     input = "default:steel_ingot",
--     input_count = 1,
--     output = "luantorio:iron_plate 1",
--     energy = 120,
-- })
function luantorio.recipes.register_constructing(def)
    table.insert(luantorio.recipes.constructing, def)
    luantorio.recipes.constructing_by_id[def.id] = def
end

function luantorio.recipes.get_constructing(recipe_id)
    return luantorio.recipes.constructing_by_id[recipe_id]
end
```

---

## 7. Electric Constructor (`constructor.lua`)

A single-block, 1-input / 1-output Tier 1 machine that automates single-resource basic components (Satisfactory-style).

### Balance Constants
```lua
local ENERGY_PER_SEC = 50   -- FE/s consumed at full speed
local MAX_ENERGY = 2000     -- Internal FE buffer capacity
local MAX_INPUT = 100       -- Max FE/s accepted from grid
```

### Dual Node Registration & Ports
* **Idle Node:** `luantorio:constructor` (`description = S("Electric Constructor")`, `paramtype2 = "facedir"`, `groups = {cracky = 2, luantorio_energy_lv = 1}`).
* **Active Node:** `luantorio:constructor_active` (`light_source = 6`, `drop = "luantorio:constructor"`, `groups = {cracky = 2, luantorio_energy_lv = 1, not_in_creative_inventory = 1}`, animated front texture).
* **Side Textures:** Left side = `luantorio_machine_input.png`, Right side = `luantorio_machine_output.png`, Front = `luantorio_constructor_front.png` (or `_animated.png`).
* **Conveyor Port Registration:** Register **both** nodes via `luantorio.conveyor.register_machine_ports(..., { inputs = {left = true}, outputs = {right = true} })`.
* **Energy Registration:** Register **both** nodes via `luantorio.energy.register_node` (`role = "consumer"`, `tier = 1`, `capacity = MAX_ENERGY`, `max_input = MAX_INPUT`, `max_output = 0`, with `on_energy_received` waking up `core.get_node_timer(pos):start(1.0)`).

### Recipe Selection UI (`formspec` & `on_receive_fields`)
Because one input item (e.g., `default:steel_ingot`) can craft multiple components (`iron_plate` or `iron_rod`), the player **selects the target recipe** in the Constructor's Formspec:
* Store `meta:set_string("recipe_id", recipe_id)` (default `""` = No Recipe Selected).
* Include a `dropdown[1.5,0.2;6,0.8;recipe_select;<comma_separated_labels>;<selected_idx>]` in the Formspec.
* In `on_receive_fields(pos, formname, fields, sender)`:
  * Check `core.is_protected(pos, sender:get_player_name())`.
  * When `fields.recipe_select` changes: resolve the matching `recipe.id`, save to `meta:set_string("recipe_id", new_id)`, reset `work_progress = 0`, update `infotext` and `formspec`, and start `core.get_node_timer(pos):start(1.0)` if `"src"` already has matching input.

### Timer Execution Loop (`on_timer`, 1.0s interval)
Mirrors `electric_crusher.lua` exactly, with recipe-matched input count:
1. **Auto-Push Output First:** If `"dst"` is non-empty, push to the **right** neighbor (`right_pos = vector.add(pos, right_dir)`) via `luantorio.storage.insert(right_pos, name, count, pos)`.
2. **Validate Selected Recipe:**
   * Read `recipe = luantorio.recipes.get_constructing(meta:get_string("recipe_id"))`.
   * If `not recipe`, swap to idle, set `infotext` to `S("Electric Constructor: No Recipe Selected")`, return `false`.
   * Check `src_stack = inv:get_stack("src", 1)`: must match `src_stack:get_name() == recipe.input` and `src_stack:get_count() >= recipe.input_count`, and `inv:room_for_item("dst", ItemStack(recipe.output))`.
3. **Proportional Energy Consumption (Brownout Scaling):**
   * `local spend = math.min(energy, ENERGY_PER_SEC)`
   * Deduct `spend` from `energy`, add `spend` to `work_progress`.
4. **Complete Craft:**
   * When `work_progress >= recipe.energy`: subtract `recipe.energy`, take `recipe.input_count` from `"src"`, add `ItemStack(recipe.output)` to `"dst"`, and immediately attempt one auto-push to `right_pos`.
5. **Update State & UI:** Swap node (`_active` vs idle), update `infotext` and `formspec`, return `is_working`.

### Protection, Wrench, LBM & Storage Integration
* **`can_dig`:** Require unprotected area, empty `"src"` and `"dst"`, and a `cracky`-capable tool.
* **`luantorio:wrench` RMB:** Rotate 90° CW via `core.swap_node` and call `luantorio.conveyor.update_adjacent(pos)`.
* **Offline Catch-Up (`core.register_lbm`):** Register with `run_at_every_load = true` for `{"luantorio:constructor", "luantorio:constructor_active"}` to advance crafts during `dtime_s` using stored `energy` and `"src"` items.
* **`api_storage.lua` Integration:**
  * In `luantorio.storage.insert(pos, item_name, count, from_pos)`: match `luantorio:constructor` and `luantorio:constructor_active`. Look up the node's selected `recipe_id`. **Only accept `item_name == recipe.input`** (reject all other items or if no recipe is selected, so conveyors jam cleanly instead of clogging the slot). Wake up timer on insert.
  * In `luantorio.storage.extract_any(pos, max_count)`: extract from `"dst"` and wake up timer if `"src"` is non-empty.

---

## 8. Required Texture Assets

Add 16×16 (and 16×64 animated) placeholder PNGs to `textures/`:
* **Ores & Metals:** `luantorio_mineral_lead.png`, `luantorio_mineral_silver.png`, `luantorio_lead_lump.png`, `luantorio_lead_ingot.png`, `luantorio_lead_dust.png`, `luantorio_silver_lump.png`, `luantorio_silver_ingot.png`, `luantorio_silver_dust.png`
* **Basic Components:** `luantorio_iron_plate.png`, `luantorio_iron_rod.png`, `luantorio_iron_screw.png`, `luantorio_copper_wire.png`, `luantorio_tin_plate.png`, `luantorio_tin_gear.png`, `luantorio_lead_plate.png`, `luantorio_silver_wire.png`
* **Constructor:** `luantorio_constructor_front.png`, `luantorio_constructor_front_animated.png` (16×64, 4 frames)

---

## 9. Acceptance Criteria

1. **No Tin Duplication:** Lead and Silver ores generate underground via `core.register_ore` and double in the Electric Crusher; all Tin component recipes use `default:tin_ingot`.
2. **Manual vs. Automated Efficiency:** Hand-crafting `luantorio:iron_plate` requires 2 `default:steel_ingot`, whereas `luantorio:constructor` with `"Iron Plate"` selected crafts 1 plate from 1 `default:steel_ingot`.
3. **Recipe-Filtered Conveyor Feeding:** Feeding `default:copper_ingot` into a Constructor configured for `"Iron Plate"` is rejected by `luantorio.storage.insert` and cleanly jams the incoming belt.
4. **Full Automated Component Line:** `Cache (Steel Ingots)` -> `Conveyor` -> `Constructor (Left Input, Iron Rod)` -> `Conveyor (Right Output)` -> `Constructor (Left Input, Iron Screw)` -> `Cache (Iron Screws)` runs continuously when powered.
5. **Progression Playtest:** All 12 starter blocks/tools in `crafts.lua` are craftable in survival mode without deadlocks.