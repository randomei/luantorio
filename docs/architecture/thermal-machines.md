# Coke Oven and Advanced Alloy Furnace

[Architecture index](README.md)

## 14. Multiblock Coke Oven

The Coke Oven provides the survival route for Coal Coke and Creosote. One batch takes 12 processing seconds and consumes one Coal Lump to produce one Coal Coke and 1 L of Creosote. Production requires 0 FE and uses Coal as its sole ingredient. Continuous operation can produce five batches per minute or 300 per hour, provided both outputs can drain. A standalone oven can complete up to 50 batches from an initially empty Creosote tank.

### Controller crafting and structure

Craft `luantorio:coke_oven_controller` in the standard grid. `luantorio:coke_oven_controller_active` is the hidden working variant. Both use the same controller metadata, placement identity, inventories, tank and multiblock bindings. The active variant drops the ordinary controller.

| Row | Left | Center | Right |
| --- | --- | --- | --- |
| Top | Refractory Brick | Iron Ingot | Refractory Brick |
| Middle | Iron Gear | Refractory Casing | Iron Plate |
| Bottom | Empty | Iron Ingot | Empty |

Iron Ingot is `default:steel_ingot`. The construction and crafting recipes use existing Iron, refractory blocks and starter components. Refractory Casing uses the Constructor's Stamped Refractory Casing. Creosote drainage uses Brass Pipe and can feed a passive Fluid Tank built before industrial Steel.

The exact structure definition uses the universal multiblock API. Layers run from bottom to top and each row runs left to right, with the rows listed front to back. The controller anchors rotation at the center of the front face.

```lua
{
    id = "coke_oven",
    version = 1,
    controller = "luantorio:coke_oven_controller",
    active_controller = "luantorio:coke_oven_controller_active",
    layers = {
        {"BBB", "BBB", "BBB"},
        {"ICO", "#.#", "#F#"},
        {"BBB", "B#B", "BBB"},
    },
    symbols = {
        B = {node = "luantorio:refractory_bricks", role = "casing"},
        ["#"] = {node = "luantorio:refractory_casing", role = "casing"},
        I = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "coal_input", inventory = "src", face = "left"},
        O = {node = "luantorio:item_output_port", role = "item_output",
            port_id = "coke_output", inventory = "dst", face = "right"},
        F = {node = "luantorio:fluid_output_port", role = "fluid_output",
            port_id = "creosote_output", tank_id = "creosote", face = "back", max_transfer = 4},
    },
    max_catch_up = 86400,
}
```

The footprint reserves 26 physical blocks and one air cell, including 17 Refractory Bricks blocks, five Refractory Casings, three ports and one controller. The coal input is one node left of the controller and faces left. The coke output is one node to the right and faces right. The Creosote port is two nodes behind the controller and faces back. Rotation applies to the whole pattern and each port's external face.

The three ports use partial `formed_variants` mappings. `luantorio:coke_oven_formed_coal_input`, `luantorio:coke_oven_formed_coke_output` and `luantorio:coke_oven_formed_creosote_output` retain full-cube selection and collision and carry the original item and fluid connector pixels over Refractory Casing. Each mapping turns its connector toward its declared outward face. The shared bindings continue to resolve transfers to the original port roles and the controller's resources. Unforming restores the original universal port nodes and their saved orientations. The other oven blocks and the idle and active controller retain their existing visuals.

### Recipes and processing

`luantorio.recipes.register_coking(def)` accepts a stable, unique `id`, a translated `label`, one registered `input`, positive `input_count`, an `output` ItemStack string, `fluid_output = {fluid_id = "creosote", amount = N}`, and finite positive `time` in seconds. Quantities must fit the oven's single slots and 50 L tank. Set `allow_custom_input = true` only for a recipe that explicitly consumes stacks with wear or metadata. The registry rejects multiple recipes for the same ingredient. `get_coking(id)` and `get_coking_for_input(item_name)` return a copy or `nil`. `recipes.coking` lists recipe snapshots. Extensions register after Luantorio and their recipe items have loaded.

The approved `coal_coking` recipe selects itself from the Coal Lump in the one-slot `src` list. The one-slot `dst` list accepts completed Coke. The Creosote tank is filtered to `creosote`, has 50 L capacity, 0 L/s network input and up to 4 L/s passive output. Conveyor access routes through the declared port binding and preserves the existing plain-stack rules. Brass Pipe can take Creosote directly from the port into its shared segment budget, and a passive Fluid Tank can accept the fluid downstream.

The controller owns the enabled flag, recipe ID and signature, unfinished eligible time, both inventories and the tank. The one-second timer runs while a batch can proceed. It rechecks current structure identity and both outputs before completion. A synchronous commit verifies the exact Creosote insertion and both inventory changes, and rolls back from captured values if a write fails. The multiblock wrapper invalidates the controller when commit fails. No Coal is consumed until a complete batch commits.

A full item slot or Creosote tank preserves compatible work until room opens. Disabling, structural damage, suspension and manual unforming also preserve compatible work. Removing the required ingredient or switching to a different ingredient resets its work. A changed or removed recipe signature blocks existing unfinished work until it is cancelled. Cancellation clears progress and leaves all resource balances intact. Completed outputs can drain while production is disabled. A delayed live tick counts one processing second. Catch-up is handled separately by the multiblock API.

### Lifecycle, interface and effects

Use the Factory Wrench to form, repair or unform using the universal controls. A damaged oven needs manual repair and reactivation. The construction form is generated from the pattern. The formed oven shows its selected recipe, progress, both inventory slots, exact Creosote amount, and enable and cancel controls. Independent viewer sessions validate placement identity, structure generation and permission on actions. Both interfaces are available in English and Russian.

Maintenance can retrieve stored items, inspect progress and use confirmed Creosote disposal. To recover Creosote as a resource, repair or form the oven and drain it through its output port. Empty inventories and tank and cancel unfinished work before dismantling a released controller.

The working controller gains a small amber-lit window and light level 4. One quiet positional loop reuses the Forge heating sound while live processing is active. The oven emits one short-lived smoke particle per three live ticks from the rotated roof center. State changes stop the loop and stop spawning particles.

### Fuel and offline balance

In the installed Minetest Game configuration, Coal Lump burns for 40 seconds and Coal Coke for 30 seconds. At the existing Solid-Fuel Generator's 40 FE/s, these correspond to 1600 FE and 1200 FE per full burn. The conversion supplies Creosote and metallurgical feedstock while retaining the approved fuel duration.

On mapblock or server recovery, the validated multiblock callback receives up to 86,400 eligible seconds. It computes the minimum of elapsed work, stored ingredients, compatible item space and available Creosote capacity, then commits the batches through the same resource path as live work. Fractional time is retained only while another batch can proceed. Damaged, disabled and manually released intervals receive zero credit. Catch-up uses local resources and leaves transport and working effects to live operation. Map data and ModStorage checkpoints are separate, so a crash can still interrupt an otherwise synchronous logical batch save.

The Advanced Alloy Furnace consumes the existing `luantorio:coal_coke` item through normal item logistics. At five Coke per minute, one oven supplies the four-Iron-per-Coke Steel recipe at up to 20 Steel Ingots per minute if the furnace can keep up.

### Implementation files

The machine and its production form are implemented in `coke_oven.lua` and `coke_oven_ui.lua`. The update extends `api_recipes.lua`, `api_machine_ui.lua`, `api_fluid_ui.lua`, `api_multiblock.lua` and `api_multiblock_ui.lua`, registers the controller craft in `crafts.lua`, and loads both oven files through `init.lua`. The original front, active front and smoke textures are `textures/luantorio_coke_oven_front.png`, `textures/luantorio_coke_oven_front_active.png`, and `textures/luantorio_coke_oven_smoke.png`. Both gettext catalogs and `AGENTS.md` include the new machine.

Task 09.4 used the `$luantorio-multiblock-modeler` skill in Repair mode for these ports. `tools/generate_coke_oven_ports.py` derives the three formed face textures from the universal port textures, Industrial Casing and Refractory Casing. Run the script with `--check` to verify the installed textures.

## 15. Advanced Alloy Furnace

The Advanced Alloy Furnace produces Steel, Brass, Electrum, Solder and vanilla Bronze Ingots. The controller, its support blocks and its ports use Iron, refractory materials, LV Copper Cable and Constructor components available before industrial alloy production. Steel uses Coal Coke from the Coke Oven. Steel Shafts, Impellers and other Steel components then become available through the existing Constructor recipes.

### Controller crafting and structure

Craft `luantorio:alloy_furnace_controller` in the standard grid. The hidden `luantorio:alloy_furnace_controller_formed` and `luantorio:alloy_furnace_controller_active` share the same controller mesh, collision and selection boxes. Both drop the ordinary controller and preserve its facing, metadata, inventories, FE and bindings.

| Row | Left | Center | Right |
| --- | --- | --- | --- |
| Top | Refractory Brick | LV Copper Cable | Refractory Brick |
| Middle | Iron Plate | Refractory Casing | Iron Plate |
| Bottom | Induction Coil | Iron Gear | Induction Coil |

The 3×2×2 pattern reserves all 12 positions. The foundation and rear wall use seven Refractory Casings. The controller anchors the upper front row and has two item inputs to the left, an output to the right, and one LV port facing back.

```lua
{
    id = "alloy_furnace",
    version = 1,
    controller = "luantorio:alloy_furnace_controller",
    formed_variants = geometry.formed_variants,
    layers = {{"###", "###"}, {"ICO", "J#E"}},
    symbols = {
        ["#"] = {node = "luantorio:refractory_casing", role = "casing"},
        I = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "input_a", inventory = "src_a", face = "left"},
        J = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "input_b", inventory = "src_b", face = "left"},
        O = {node = "luantorio:item_output_port", role = "item_output",
            port_id = "output", inventory = "dst", face = "right"},
        E = {node = "luantorio:energy_port_lv", role = "energy_input",
            port_id = "power", tier = 1, face = "back"},
    },
    energy = {capacity = 4000, max_input = 160, max_output = 0},
    max_catch_up = 86400,
}
```

At rotation zero, the offsets of A, B, outlet and LV port relative to the controller are respectively `(-1,0,0)`, `(-1,0,1)`, `(1,0,0)`, and `(1,0,1)`. The multiblock API rotates member positions and external faces together. Only the LV port's outward face can charge the controller. An intact formed oven can charge while idle, disabled or blocked.

The 12 formed variants cover all physical cells, including the controller. The refractory foundation supports an induction crucible, two differently shaped loading mechanisms, a casting tray and a rear LV cabinet. The bound port faces follow the declaration independently of the models. Damage and manual release use the shared collision-safe restoration to return the recorded construction nodes and facedirs.

### Ingredient equivalence and recipes

Each input is a separate single-stack inventory. Accepted forms are interchangeable for the recipe but stay distinct ItemStacks. One ingot and one corresponding dust represent one unit of metal. All listed dusts have an existing one-to-one smelting result.

| Metal | Ingot ID | Dust ID |
| --- | --- | --- |
| Iron | `default:steel_ingot` | `luantorio:iron_dust` |
| Copper | `default:copper_ingot` | `luantorio:copper_dust` |
| Zinc | `luantorio:zinc_ingot` | `luantorio:zinc_dust` |
| Gold | `default:gold_ingot` | `luantorio:gold_dust` |
| Silver | `luantorio:silver_ingot` | `luantorio:silver_dust` |
| Tin | `default:tin_ingot` | `luantorio:tin_dust` |
| Lead | `luantorio:lead_ingot` | `luantorio:lead_dust` |

| Recipe | Input A | Input B | Full output | Batch cost | Full-power time |
| --- | --- | --- | --- | ---: | ---: |
| Steel | 4 Iron | 1 Coal Coke | 4 `luantorio:steel_ingot` | 960 FE | 12 s |
| Brass | 1 Copper | 1 Zinc | 2 `luantorio:brass_ingot` | 320 FE | 4 s |
| Electrum | 1 Gold | 1 Silver | 2 `luantorio:electrum_ingot` | 480 FE | 6 s |
| Solder | 1 Tin | 1 Lead | 2 `luantorio:solder_ingot` | 320 FE | 4 s |
| Bronze | 8 Copper | 1 Tin | 9 `default:bronze_ingot` | 1440 FE | 18 s |

Bronze uses the installed vanilla ingot recipe's 8:1 ratio and nine-ingot yield. Its cost is 160 FE per ingot, matching Brass and Solder. The vanilla crafting-grid recipe and the existing Brass Blend crafting and smelting route remain available. The four Tier 2 recipes have 14 combinations of ingredient forms. Bronze adds four.

`luantorio.recipes.register_alloying(def)` registers a recipe with a unique ID, translated label, `input_a` and `input_b` specifications, ItemStack output and positive integer `energy`. Each ingredient specification supplies a nonempty array of registered `items` and a single positive integer `count`. Every alternative must fit that count in one slot. `get_alloying(id)` returns a copy or `nil`. `recipes.alloying` enumerates display snapshots in registration order. Extensions register after their items and Luantorio have loaded. For example, the actual Brass entry is equivalent to the following definition.

```lua
luantorio.recipes.register_alloying({
    id = "brass",
    label = S("Brass Ingot"),
    input_a = {items = {"default:copper_ingot", "luantorio:copper_dust"}, count = 1},
    input_b = {items = {"luantorio:zinc_ingot", "luantorio:zinc_dust"}, count = 1},
    output = "luantorio:brass_ingot 2",
    energy = 320,
})
```

### Production, lifecycle and recovery

The controller owns `src_a`, `src_b` and `dst`, each with one slot, plus the 4000 FE buffer, recipe selection and work. The universal item adapter passes the validated port's `inventory` to `accept_item(pos, port, stack)`. The furnace matches that list against the corresponding recipe ingredient. This keeps roles fixed for manual and automated delivery. An occupied input refuses the other item form until the slot can accept it. Customized stacks require manual recovery.

A controller starts with Steel selected. The player can select another recipe after clearing unfinished work and ensuring both occupied inputs are compatible with the new recipe. Completed output stays in place. The progress key records the actual A and B identities along with a canonical signature of the recipe ID, sorted alternatives, counts, output and cost. It excludes labels. Changing ingredient form or reducing an input below the batch amount resets work. A recipe signature change requires explicit cancellation before work can resume. Cancellation and resets leave the unspent buffer and physical resources intact.

The one-second timer spends at most 80 FE from the controller buffer. For example, an eligible tick with 25 FE adds 25 FE of work and drains exactly 25 FE. In that tick an extension recipe may complete multiple small batches within the same 80 FE total. The budget stops at the last batch both inputs and the output slot can support. The commit reserves both source quantities, complete output and metadata writes, verifies every mutation, and restores the previous balances on failure. The multiblock wrapper invalidates the controller if a commit throws. Invested work pauses during output backpressure, insufficient power, disable and structural damage. A delayed live callback is limited to one tick's expenditure.

The validated `on_catch_up` callback uses the same commit path with `floor(eligible_seconds * 80)` as the time budget, capped at 86,400 seconds. New FE expenditure is the minimum of that budget, stored FE and local recipe capacity after accounting for previously invested work. Historical deliveries and output removal are excluded. For example, with 4,000 FE and enough Steel inputs and output space, catch-up produces four batches and retains 160 FE of compatible work on the fifth. With room for only four Steel Ingots, it completes one batch and leaves 3,040 FE unspent. Map data and ModStorage save independently, so a crash can still interrupt a logical commit.

Use the Factory Wrench for formation, manual repair and release. The generated construction screen shows both layers. The production screen uses the shared three-column catalog, per-viewer scroll and current recipe preview. Each ingredient icon lists all accepted forms in its tooltip. Drag items to either input or choose A or B as the destination for shift-clicking from player inventory. Shift-clicks from all three furnace slots return to the player inventory. Luanti's inventory ring sends a shift-click to one destination. The maintenance panel lets an authorized player recover items, cancel work or confirm discharge of the displayed FE from an unformed or damaged controller. Dismantling requires a released structure, empty inventories and buffer, cleared work and a suitable tool.

A working furnace switches its controller to the active atlas with an amber inspection window and status indicator. The controller keeps its light level of 5, its positional electric-smelter sound and its occasional short-lived sparks, which originate at the rotated inspection window. The light, sound and sparks follow live work. The universal LV endpoint limits charging to 160 FE/s while the machine spends up to 80 FE/s. Future MV integration should register a tier-specific physical endpoint through the same multiblock and energy APIs and keep the controller as the only resource owner.

### Implementation files

The changes add `alloy_furnace.lua`, `alloy_furnace_ui.lua`, `textures/luantorio_alloy_furnace_front.png` and `textures/luantorio_alloy_furnace_front_active.png`. They extend `api_recipes.lua`, `api_machine_ui.lua` and `api_multiblock_ui.lua` and update `crafts.lua`, `init.lua`, `locale/luantorio.en.po`, `locale/luantorio.ru.po` and `AGENTS.md`.

Task 09.4 used the `$luantorio-multiblock-modeler` skill in Redesign mode for the Furnace. The Multiblock Modeling Toolkit generates `alloy_furnace_geometry.lua`, 12 OBJ meshes, the idle and active atlases and `.modeler/alloy_furnace.json` from `tools/machine_models/alloy_furnace/manifest.json` and `model.py`. The Toolkit accepts `#` in the manifest to match the runtime casing symbol. Regenerate with `python -m tools.multiblock_modeler build alloy_furnace`.

### Manual transition to Tier 2 Task 09.4

Disable existing Alloy Furnaces and Coke Ovens, recover valuable items and drain any Creosote you want to keep. Unform each structure with the Factory Wrench on the previous version, then update and form the machines again. Rebuild from ordinary construction blocks if necessary. Automatic conversion of older formed structures is outside the supported transition. Newly formed structures resume normally after mapblock suspension and server restart.
