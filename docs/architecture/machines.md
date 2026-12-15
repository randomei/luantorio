# Machine and recipe APIs, Forge, Sieve and Sawmill

[Architecture index](README.md)

## 8. Electric Machines and Recipe APIs

| Machine | Work (FE/s) | Maximum intake (FE/s) | Buffer (FE) |
| --- | ---: | ---: | ---: |
| Electric Crusher | 60 | 120 | 2,000 |
| Electric Smelter | 50 | 100 | 2,000 |
| Electric Constructor | 50 | 100 | 2,000 |

* [api_machines.lua](../../api_machines.lua) registers idle and active variants, inventories, timers, energy callbacks, and ports. The left face feeds the single `src` slot and the right face serves the single `dst` slot, as viewed from the machine front. Machines push through that output face and allow automation to pull from it. Dismantling requires empty slots, permission, and a tool with the `cracky` capability.
* Active processing and output retries use a one-second timer. Partial power advances work in FE. Completed batches consume inputs and put the result in `dst`. A downstream jam allows processing to continue while `dst` has room for a full batch. The generator and each electric machine have their own positional working sound.
* `luantorio.recipes.register_crushing(input, {output = ..., energy = ...})` and `register_smelting(input, {output = ..., energy = ...})` register item-based recipes. The Crusher makes crushed ore from metallic ore or lumps. The Industrial Sieve converts each crushed ore into two existing dusts and one Gravel. Stone → Cobblestone, Cobblestone → Gravel and Gravel → Sand each cost 120 FE. The Smelter prefers registered electric recipes and falls back to furnace cooking recipes at 40 FE per cook second, rounded down with an 80 FE minimum.
* `luantorio.recipes.register_constructing({id = ..., label = ..., input = ..., input_count = ..., output = ..., energy = ...})` adds a selectable Constructor recipe. Use a unique, stable ID and positive integer input count and energy. The Constructor saves the selection as `recipe_id` in node metadata and accepts only its ingredient. `components.lua` registers the starter components and Warfare adds ammunition parts through the same API.
* The generator and electric machines already register loading block modifiers with `run_at_every_load = true`. On activation, the generator credits elapsed burn time and can consume additional fuel with simple decrements. Electric machines simulate work using stored energy and local inventories. The regular timers resume automated transfers and sounds. [Luanti loading block modifiers](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md#loading-block-modifier-definition)
* For new electric processors, use `luantorio.machines.register(def)` to inherit storage routing, ports, topology hooks, and catch-up. Custom receiving blocks can register faces and a `luantorio.logistics.inserters` handler. Pass the sending position to `luantorio.storage.insert` and call `luantorio.conveyor.update_adjacent(pos)` when the block's ports appear, move, or disappear.

### Shared Forge and Constructor interface

* The Forge and Electric Constructor use the same three-column recipe sidebar, selection highlight, tooltips, graphical preview, progress indicator, status, and inventory layout. The Constructor catalog follows registration order and includes addon recipes. [api_machine_ui.lua](../../api_machine_ui.lua)
* The Constructor preview displays FE per batch. Its power panel shows the stored FE and configured capacity, and its work bar reads the FE invested in the current batch. The Forge supplies the fuel slot, burn gauge, and recipe duration in the same layout.
* Each viewer has an independent scroll position. The form refreshes in place when display values change. Reopening brings the selected recipe into view.
* Constructor recipe changes are allowed with compatible input and zero valid unfinished work. Finished items can remain in `dst`. Clicking the selected recipe preserves its progress. Mapblock activation clears the old dropdown form while keeping the saved recipe ID, inventories, and work state.

### Unified Inventory recipe guide

When Unified Inventory is enabled, Luantorio registers its machine recipes after resolving group inputs and before the guide indexes ingredient uses. Recipes come from the live catalogs, including Constructor recipes supplied by addons. The guide shows item counts, concrete alternatives in slot order, solid byproducts, and liquid amounts in the machine label. Fermenter recipes with only liquid output appear under their ingredient's uses. Fluid Filler entries use the registered container definitions. Ordinary crafting and cooking entries are indexed by Unified Inventory itself. [Unified Inventory craft API](https://github.com/minetest-mods/unified_inventory/blob/master/doc/mod_api.txt) · [Luantorio adapter](../../unified_inventory.lua)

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

The model was created with the repository's `luantorio-multiblock-modeler` skill and Toolkit. The runtime uses generated Lua, OBJ meshes and atlases. It shows a tilted screen, hopper, spring supports, motor, two visibly distinct chutes and an active controller indicator. A positional mechanical loop and local dust run during live work. Original construction drops and deferred collision-safe restoration use the existing formed-variant API. See the [Task 09.2 report](../../tests/tier2p9_2/README.md) for reproduction commands, measured results, client images and verification limits.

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

Each row takes one item. The base group rules cover all five standard Logs, Planks and foliage, including Pine Needles. Exact recipes cover five wooden tools and 40 wooden products where the corresponding optional items are present. The [recycling audit](../../tests/tier2p9_3/README.md#recycling-economy) lists every product family, the checked craft quantities and actual yields. Crushing an intact Log yields 90 Sawdust. Sawing then crushing produces 85 Sawdust and one Bark, or 87 Mulch. Sawing and crushing a Plank yields 13 Sawdust compared with 14 from direct crushing.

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

Catch-up uses as much as 86400 seconds of elapsed game time and applies the same commit using persisted input, compatible work, stored FE and space in the required outputs. It excludes historical logistics, power and effects. Formed variants keep the original construction drops and use shared collision-safe restoration. See the [Task 09.3 report](../../tests/tier2p9_3/README.md) for audited yields, performance, saved-state checks, model regeneration and native client captures.
