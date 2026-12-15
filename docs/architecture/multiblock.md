# Universal multiblock API

[Architecture index](README.md)

## 12. Universal multiblock API v1

The controller is the authoritative node for inventories, production progress, FE, and fluid tanks. Casings and ports store only binding information. Luantorio registers four universal casings and six ports for items, LV, MV, and fluids. Subsequent machine mods register controllers and declare patterns using these blocks or their own registered nodes.

### Pattern registration and coordinates

A definition supplies a unique `id`, a positive integer `version`, a translated `description`, a `controller` node name, `layers`, and `symbols`. Optional fields include `active_controller`, `controller_variants`, `energy` with integer `capacity`, `max_input` and `max_output`, `max_catch_up` in seconds, and `callbacks`. Register the controller and definition during mod loading. Port node registrations and their resource adapters must exist by the end of startup.

Layers run bottom to top along +Y. Rows run from the front toward the back (+Z at rotation 0). Characters run left to right (+X). The single required `C` anchors the pattern at the controller, wherever it occurs. `.` requires actual air and reserves the position. `_` is ignored. Every other character maps to a role. A casing accepts a `node` or a list of alternative `nodes`. A port has one node, a unique `port_id`, and a local external `face`. Item, fluid, and energy roles respectively specify `inventory`, `tank_id`, and `tier`.

The construction screen shows each layer from the structure's front, with the nearest row at the bottom and the rear row at the top. Port arrows follow that view. Numbered buttons select a layer. The screen remembers each player's selection per controller until they disconnect.

Dimensions are limited to 16 per axis and 512 checked cells. One controller supports up to eight item ports, eight fluid ports, one energy input, and one energy output. The energy ports can have different tiers and share the controller's capacity. Horizontal facedirs 0–3 rotate both the offsets and external faces around the controller. A physical port's front must face the specified direction. A port face cannot point into a required occupied cell.

### Public API

Functions are on `luantorio.multiblock`. A position is a Luanti node vector. For `form`, `unform`, and `rotate`, pass an initiating ObjectRef or player name to enforce area protection. Server code may omit the player for a trusted operation. Functions returning a definition, member, or instance provide a snapshot copy.

| Call | Return and effect |
| --- | --- |
| `register_structure(def)` | Registers a definition at startup. Malformed patterns raise a Lua error. Validation reports unavailable registered nodes or adapter roles. |
| `get_definition(id)` | Definition snapshot or `nil`. |
| `validate(pos, options?)` | Report with `valid`, `damaged`, `required_nodes`, `matched_nodes`, `errors`, `members`, and, when available, `structure` and `rotation`. Options are `player` for protection checks, `load` to read existing mapblocks, and `bindings` to verify existing ownership and metadata. No structural changes. |
| `form(pos, player?)` | `ok, code, report?`. Explicit formation or repair can read existing mapblocks. A successful call persists the reservation and assigns a new binding generation. |
| `unform(pos, player?)` | `ok, code`. Releases the controller and its whole footprint, including unloaded members. Retains controller resources. |
| `invalidate(pos, reason?)` | Boolean indicating a state change. Stops production and port activity and preserves reservations. |
| `refresh(pos)` | Current state after rechecking loaded data. May persist a transition and invoke lifecycle callbacks. |
| `get_instance(pos)` | Snapshot of the reserved instance at a checked position, with id, controller position, definition, version, rotation, generation, state, owner, and reason. |
| `get_controller(pos)` | `controller_pos, instance` when the controller and member bindings can be resolved. Air cells do not resolve as members. Use `get_port` for live routing. |
| `get_state(pos)` | `unformed`, `formed`, `invalid`, `suspended`, or `nil` for an unrelated or unavailable position. |
| `get_members(pos)`, `get_ports(pos)` | Pattern snapshots for a reserved instance, or empty lists. Ports in this list can be inactive. |
| `get_port(pos)` | Live port snapshot or `nil`. Includes `controller`, `instance_id`, `generation`, `role`, `port_id`, `pos`, and rotated `direction`. Includes the relevant inventory, tank, or energy configuration. |
| `get_energy_port(pos, verification?)` | Energy port snapshot with its controller placement ID and enabled state. Pass a fresh verification table per operation or reuse it during one batch for a single integrity check per structure. |
| `is_operational(pos)` | Boolean after a full structural recheck. Call before committing a production batch. |
| `set_active(pos, active)` | Boolean. Swaps the working controller variant where configured while retaining metadata and rotation. |
| `notify_node_changed(pos)` | Revalidates the owning structure after external edits. Call after applying edits that bypass normal node callbacks. |
| `register_endpoint_adapter(name, adapter)` | Registers a port node with its supported `roles`, optional `tier`, and optional `refresh(pos, previous_grid_id)` callback. |
| `insert_stack(pos, stack, source)`, `extract_stack(pos, count, target, name?, plain_only?)` | Direct ItemStack routing. Returns the remainder or extracted stack. Source or target must be immediately outside the declared face. |
| `rotate_offset(offset, rotation)`, `rotate_face(face, rotation)` | Map a controller-local offset or face to world coordinates. |

Lookups and routine transfers use loaded data. In normal logs, formation and unforming return `formed`, `already_formed`, or `unformed` when successful. Reports can include `missing_node`, `wrong_node`, `wrong_orientation`, `blocked_space`, `already_claimed`, `protected`, `unloaded`, `invalid_controller`, `invalid_definition`, `unsupported_version`, and `binding_mismatch`. Lifecycle operations can also return `callback_failed` or `busy`. Diagnostic entries include position, layer, expected node, and, where available, found node and expected face.

### Lifecycle, protection and persistence

- **Unformed.** The controller exists with a placement identity. The wrench's right-click action validates the full footprint and the initiating player's access, including required air. Formation assigns a persistent instance ID and writes bindings. An occupied reservation blocks formation even if its owner is currently damaged or unloaded.
- **Formed.** The controller and ports can operate while their bindings and map data are available. Removing a member or filling required air invalidates the structure through node callbacks. Administrative tools that bypass callbacks should call `notify_node_changed`. The round-robin fallback checks up to four instances per quarter second, so latency depends on the number of registered structures and server step time.
- **Invalid.** Timers and port transfers stop, with inventories, FE and progress retained. Repair the pattern and right-click the controller with the wrench to rebind it. Repair advances the generation and resets the time baseline. Definition version changes require unforming and rebuilding.
- **Suspended.** Unavailable data or an inactive controller mapblock pauses operation. Ownership remains reserved. Automatic recovery verifies loaded nodes and bindings, accounts eligible time, then resumes. Explicit formation can load existing map data. Neither routine routing nor recovery generates terrain.
- **Manual unforming.** Sneak plus wrench right-click checks protection across the saved footprint and releases it. Loaded member bindings clear immediately. Recovery clears orphaned bindings as their mapblocks activate. A controller can be dismantled with a suitable tool after item inventories, FE and progress have been recovered. Machines with additional resource stores supply a `can_dismantle` check.

ModStorage holds `multiblock_next_id` and the JSON object `multiblock_structures`, keyed by instance ID. Records persist the controller position and placement UID, definition and version, owner, rotation, generation, state, reason, and complete checked-position footprint. Controller metadata mirrors the identity and state. Member metadata stores instance and controller references, role, port ID, and binding generation. Restart rebuilds the position index and treats previously formed records as suspended until live data is checked. LBMs assist recovery. Future custom casing nodes can opt into that cleanup with group `luantorio_multiblock_member = 1`.

Right-click a construction controller without the wrench to see the layer preview, expected items, orientation, installed counts, required air, and error locations. Wrench right-click reports formation or repair status. On a bound port, it reports the controller and port role. It rotates an unbound port. The construction view can rotate an unformed controller. Maintenance exposes authorized inventory retrieval and machine-supplied cancellation and recovery controls. Forms track each viewer independently and validate controller placement identity and permissions on submission. A formed controller may provide a separate machine UI.

### Lifecycle callbacks and offline processing

Each callback receives the controller position first. `on_form(pos, "formed")` runs after binding. `on_invalidate(pos, reason)`, `on_suspend(pos)`, and `on_unform(pos)` run after transfers and production have been disabled. `on_resume(pos, reason)` receives `"repaired"` after manual repair and `"reloaded"` after automatic recovery. Start the machine's node timer from `on_form` and `on_resume` as needed. Lifecycle callbacks run before the deferred network refresh. A failing activation or processing callback disables the structure.

`on_catch_up(pos, seconds, context)` runs after automatic verification and before endpoints and regular timers activate. `seconds` is capped by `max_catch_up` (default 86,400, highest supported 604,800). The context contains `elapsed`, `skipped`, and `generation`. The accounted timestamp advances before the callback to avoid reusing the interval during the same saved history. An invalid or manually unformed structure accrues no eligible time, and a missing or backwards timestamp yields no catch-up. The machine must use its recorded recipe and progress, consume real local inputs and stored energy or fuel, respect output capacity, and retain any unfinished work correctly. Network supply, deliveries and power cannot be reconstructed historically. Luanti saves map data and ModStorage separately, so a crash can lose or replay persisted work across a partial save.

Optional hooks include `accept_item(pos, port, stack)`, `on_inventory_changed(pos, list)`, `on_energy_received(pos, amount)`, `on_energy_drawn(pos, amount)`, `open_ui(pos, player)`, `can_dismantle(pos, player)`, `describe_resources(pos, player)`, `cancel_work(pos, player)`, and `recover_resources(pos, player)`. The last three may return translated maintenance text. Keep callbacks bounded and let the framework manage structure transitions.

### Logistics and crafting

Item ports route to the named controller inventory. A machine may use distinct input lists and accept different items at each port. Direct ItemStack transfers preserve wear and metadata. The existing conveyor and storage name/count path transfers plain stacks and leaves customized output stacks in the controller. Automatic transfers keep the existing logistics protection behavior.

LV and MV ports use one outward face for cable adjacency and resolve FE at the controller. The pattern declares each port's tier, role and relative face. The controller configuration supplies the shared capacity and the transfer limit for each role. Formation, repair, suspension, invalidation, and unforming refresh both affected networks when two ports are present. Single-block devices continue to use their static endpoint definitions.

| Output | Ingredients and shaped arrangement |
| --- | --- |
| 1 Refractory Bricks (`luantorio:refractory_bricks`) | Four Refractory Brick items in a square. |
| 1 Refractory Casing (`luantorio:refractory_casing`) | Iron Ingot, Stamped Refractory Casing, Iron Ingot in one row. |
| 2 Industrial Casings (`luantorio:industrial_casing`) | Iron Gear centered in a cross of four Iron Ingots. Iron uses `default:steel_ingot`. |
| 2 Reinforced Casings (`luantorio:reinforced_casing`) | Two Reinforced Plates above two industrial Steel Ingots (`luantorio:steel_ingot`). |
| 1 Item Input Port (`luantorio:item_input_port`) | Iron Gear left of Industrial Casing. |
| 1 Item Output Port (`luantorio:item_output_port`) | Industrial Casing left of Iron Gear. |
| 1 LV Energy Port (`luantorio:energy_port_lv`) | Industrial Casing left of LV Copper Cable. |
| 1 MV Energy Port (`luantorio:energy_port_mv`) | Reinforced Casing between two Electrum Wires. |

Fluid input and output ports each use one Industrial Casing and one Brass Tube in distinct layouts. The fluid scheduler resolves a live binding for the facing endpoint and uses the controller's `tank_id` and role. See the fluid infrastructure section for examples. Industrial Glass and Ventilated Casing can be registered as future casing nodes.

### Example controller registration

This example shows a hypothetical assembler controller. Register the node and pattern as part of the future machine mod. Implement processing and resource recovery in that mod. For production, call the same resource-bounded routine from the node timer and catch-up callback, and recheck structural eligibility before any live batch commits.

```lua
local mb = luantorio.multiblock
local S = core.get_translator("example")
local controller = "example:assembler_controller"

core.register_node(controller, {
    description = S("Example Assembler Controller"),
    tiles = {"luantorio_industrial_casing.png"},
    paramtype2 = "facedir",
    groups = {cracky = 2},
    on_construct = function(pos)
        local inv = core.get_meta(pos):get_inventory()
        inv:set_size("src", 4)
        inv:set_size("dst", 4)
    end,
    on_timer = function(pos)
        -- Implement a bounded live batch and return true to continue.
        return false
    end,
})

local function start(pos)
    core.get_node_timer(pos):start(1)
end

mb.register_structure({
    id = "example:assembler",
    version = 1,
    description = S("Example Assembler"),
    controller = controller,
    layers = {{"ICO", "#.E"}},
    symbols = {
        ["#"] = {role = "casing", node = "luantorio:industrial_casing"},
        I = {role = "item_input", node = "luantorio:item_input_port",
            port_id = "feed", inventory = "src", face = "left"},
        O = {role = "item_output", node = "luantorio:item_output_port",
            port_id = "product", inventory = "dst", face = "right"},
        E = {role = "energy_input", node = "luantorio:energy_port_lv",
            port_id = "power", tier = 1, face = "back"},
    },
    energy = {capacity = 1000, max_input = 40, max_output = 0},
    max_catch_up = 3600,
    callbacks = {
        on_form = start,
        on_resume = start,
        on_catch_up = function(pos, seconds, context)
            -- Implement bounded production using persisted local inputs and FE.
        end,
    },
})
```

### Formed member variants

A structure may declare `formed_variants`, a list of position-specific visual mappings. Each entry supplies `offset` relative to the controller, `base_node` from that position's allowed construction nodes, and a unique registered `formed_node`. An optional `rotation_offset` in 0–3 is added modulo four to the structure facedir for the visual. Ports keep their declared outward face independently of the visual facedir. A controller entry uses the construction controller as its base with zero rotation adjustment and may supply `active_node` for `set_active(pos, true)`. A formed controller declaration replaces the previous `active_controller` and `controller_variants` mechanism for that controller. Existing structures continue to use their old declarations and appearances.

Casings, controllers, item and fluid input and output ports, and LV and MV energy ports can all be mapped. Register every visual node with `paramtype2 = "facedir"`. Give each occupied cell an appropriate selection and collision box. Use a distinct hidden node registration for each mapping, including alternatives at the same offset. Registrations can share the same mesh asset. The API inherits construction tool and capability groups, rejects normal placement and independent rotation, supplies the construction item drop, and wires controller processing and inventory callbacks to the visual controller. `mb.base_node(name)` returns the construction node name or the input name for an ordinary node. Storage and conveyor routing, fluid and energy adapters, the wrench and cable visuals still resolve live ports. Canonicalizing a name conveys no transfer permission.

For example, this structure has a controller and one visually transformed casing. A controller and a port can use the same declaration format when their roles are declared in the pattern.

```lua
local mb = luantorio.multiblock
local controller = "example:visual_controller"
local base = "luantorio:industrial_casing"
local visual = "example:formed_service_bay"
core.register_node(controller, {
    description = "Service Bay Controller",
    tiles = {"luantorio_industrial_casing.png"},
    groups = {cracky = 2},
    paramtype2 = "facedir",
})
local low = {type = "fixed", fixed = {-0.5, -0.5, -0.5, 0.5, -0.15, 0.5}}
core.register_node(visual, {
    drawtype = "nodebox",
    node_box = low,
    collision_box = low,
    selection_box = low,
    tiles = {"luantorio_industrial_casing.png"},
    paramtype = "light",
    paramtype2 = "facedir",
})
mb.register_structure({
    id = "example_service_bay", version = 1, description = "Service Bay",
    controller = controller,
    layers = {{"BC"}},
    symbols = {B = {role = "casing", node = base}},
    formed_variants = {
        {offset = vector.new(-1, 0, 0), base_node = base, formed_node = visual},
    },
})
```

Formation reserves the footprint and assigns stopped bindings before any appearance swaps. Each swap keeps metadata, records the original node and param2, and writes a token with the controller position, placement UID, instance, generation, definition, version and rotation. Validation pairs that token with the existing controller or member binding at the declared offset. A fresh structure requires construction nodes. A suspended instance may reconcile a mixture of matching formed nodes and original nodes with intact bindings. Both the preflight and final checks run before activation. A failed swap keeps endpoints stopped and attempts guarded restoration of already changed cells. Only the controller changes between idle and active during ordinary production.

Damage stops the machine and all ports before restoration. Its footprint remains reserved until released or repaired. Unforming releases the reservation and retains the controller's resources. Restoration checks a surviving node's declaration, identity, binding, rotation and current owner before restoring its exact original node and param2. It leaves missing or replacement nodes in place. Luanti's rotated collision boxes and the bounds of nearby physical objects are used to reject expansions that would trap them. The object search has a 16-node origin margin, which covers standard players and mobs. Mods with physical AABBs extending beyond that margin should keep their objects outside the construction footprint during release. Collision-blocked cells use a fair retry queue of up to eight checks per quarter second. Unloaded cells wait for mapblock activation.

The saved member token and underlying binding are the durable restoration record, including for a released structure whose mapblock was unavailable. The load-time recovery uses them to restore an orphaned variant, and the same checks prevent replacing a newer binding. A formed node without consistent recovery data remains nonfunctional and logs its location for inspection. Luanti saves nodes and ModStorage separately. If a partial write lost the binding or a construction block, recovery may require repair or administrator inspection. It cannot safely infer missing provenance or recreate construction materials. See the [Luanti 5.18.1 Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md).

The MV Assembler uses the same per-cell mapping. Its active controller reuses the idle mesh with a lit panel and task light. Its work and resources remain at the controller, and its connectors share the declared outward faces.
