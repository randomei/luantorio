local S = core.get_translator("luantorio")
local machines = {nodes = {}}
luantorio.machines = machines

local statuses = {
    idle = S("Idle"),
    working = S("Active"),
    no_power = S("No Power"),
    blocked = S("Output Full"),
}

local function output_pos(pos, node)
    return vector.add(pos, luantorio.conveyor.get_machine_face_dir(node, "right"))
end

function machines.wake(pos)
    local timer = core.get_node_timer(pos)
    if not timer:is_started() then timer:start(1) end
    local def = machines.nodes[core.get_node(pos).name]
    if def and def.ui then def.ui.refresh(pos) end
end

local function input_recipe(def, stack, meta, automated)
    if stack:is_empty() then return end
    local recipe = def.recipe(stack:get_name(), meta)
    if recipe and (not def.input_allowed or def.input_allowed(stack, recipe, automated)) then return recipe end
end

local function accepts(def, stack, meta, automated)
    if def.accept_input then return def.accept_input(stack, meta) end
    return input_recipe(def, stack, meta, automated) ~= nil
end

function machines.insert(pos, node, source, stack)
    local def = machines.nodes[node.name]
    if source and luantorio.conveyor.get_neighbor_role(pos, source) ~= "machine_input" then return stack end
    local meta = core.get_meta(pos)
    if not accepts(def, stack, meta, true) then return stack end

    local inv = meta:get_inventory()
    local leftover = inv:add_item("src", stack)
    if leftover:get_count() < stack:get_count() then machines.wake(pos) end
    return leftover
end

local function push_output(pos, target, inv)
    local stack = inv:get_stack("dst", 1)
    if stack:is_empty() or not luantorio.storage.is_plain_stack(stack) then return end
    local leftover = luantorio.storage.insert(target, stack:get_name(), stack:get_count(), pos)
    if leftover < stack:get_count() then
        stack:set_count(leftover)
        inv:set_stack("dst", 1, stack)
    end
end

local function refresh(pos, node, def, meta, status, percent)
    local name = status == "working" and def.active or def.name
    if node.name ~= name then
        node.name = name
        core.swap_node(pos, node)
    end

    local energy = meta:get_int("energy")
    local energy_label = S("@1/@2 FE", energy, def.capacity)
    local status_label = statuses[status]
    if def.ui and def.get_recipe and not def.get_recipe(meta:get_string("recipe_id")) then
        status_label = S("No recipe selected")
    end
    meta:set_string("infotext", S("@1: @2 (@3% | @4)", def.description, status_label, percent, energy_label))

    if def.ui then
        -- World saves may still contain the former node-metadata formspec.
        if meta:get_string("formspec") ~= "" then meta:set_string("formspec", "") end
        def.ui.refresh(pos)
        return
    end

    local form = "size[8,9]label[2,0.3;" .. core.formspec_escape(def.description) .. "]"
    local energy_percent = math.floor(100 * energy / def.capacity)
    meta:set_string("formspec", form ..
        "list[context;src;2,1.5;1,1;]" ..
        "image[3.5,1.8;1,0.35;luantorio_generator_bar_empty.png^[lowpart:" .. percent ..
        ":luantorio_generator_bar_heat.png^[transformR270]" ..
        "list[context;dst;5,1.5;1,1;]" ..
        "image[0.5,0.5;0.5,3;luantorio_generator_bar_empty.png^[lowpart:" .. energy_percent ..
        ":luantorio_generator_bar_energy.png]" ..
        "label[2,2.85;" .. core.formspec_escape(status_label) .. "]" ..
        "label[2,3.35;" .. core.formspec_escape(energy_label) .. "]" ..
        "list[current_player;main;0,5;8,4;]" ..
        "listring[context;src]listring[current_player;main]" ..
        "listring[context;dst]listring[current_player;main]")
end

local function reset_work(meta)
    meta:set_int("work_progress", 0)
    meta:set_string("work_recipe", "")
end

local function work_key(def, stack, recipe, result)
    if def.batch_recovery_field and recipe.signature then
        if recipe.allow_worn_input then return recipe.signature .. "|" .. stack:get_wear() end
        return recipe.signature
    end
    return stack:get_name() .. "|" .. recipe.energy .. "|" .. result:to_string()
end

local function invested_energy(meta, key)
    return meta:get_string("work_recipe") == key and meta:get_int("work_progress") or 0
end

local function process(pos, node, def, seconds, offline)
    local meta = core.get_meta(pos)
    local inv = meta:get_inventory()
    local recovery_field = def.batch_recovery_field
    if recovery_field and meta:get_int(recovery_field) ~= 0 then
        refresh(pos, node, def, meta, "idle", 0)
        meta:set_string("infotext", S("Recovery required"))
        return false
    end
    local target = output_pos(pos, node)
    if not offline then push_output(pos, target, inv) end

    local src = inv:get_stack("src", 1)
    local recipe = input_recipe(def, src, meta, false)
    local result = recipe and ItemStack(recipe.output)
    local input_count = recipe and (recipe.input_count or 1)
    if not result or result:is_empty() or src:get_count() < input_count then
        reset_work(meta)
        refresh(pos, node, def, meta, "idle", 0)
        return not inv:is_empty("dst")
    end

    local key = work_key(def, src, recipe, result)
    -- Older Crushers saved the old dust result in this key. Discard only the
    -- incompatible work before planning either a live or an offline batch.
    if meta:get_string("work_recipe") ~= key then reset_work(meta) end
    local progress = meta:get_int("work_progress")
    if recovery_field and (progress < 0 or progress > recipe.energy) then
        reset_work(meta)
        progress = 0
    end
    local dst = inv:get_stack("dst", 1)
    local output_batches
    if recovery_field then
        output_batches = luantorio.batch_output_capacity(dst, result)
    else
        local space = result:get_stack_max() - dst:get_count()
        output_batches = inv:room_for_item("dst", result) and math.floor(space / result:get_count()) or 0
    end
    local crafts = math.min(math.floor(src:get_count() / input_count), output_batches)
    if def.batch_capacity then crafts = math.min(crafts, def.batch_capacity(pos, recipe)) end
    local energy = meta:get_int("energy")
    local spend = math.max(0, math.min(energy, math.floor(seconds * def.rate), crafts * recipe.energy - progress))

    progress = progress + spend
    local completed = math.floor(progress / recipe.energy)
    if recovery_field then completed = math.min(crafts, completed) end
    progress = progress - completed * recipe.energy
    local remaining = src:get_count() - completed * input_count
    if remaining == 0 then key, progress = "", 0 end
    if recovery_field then
        local state = {
            inv = inv, meta = meta, src = src, recipe = recipe,
            outputs = {{list = "dst", stack = dst, result = result}},
        }
        local fields = {
            work_recipe = key, work_progress = progress, energy = energy - spend,
        }
        local ok, err = pcall(function()
            if completed > 0 and def.batch_fields then
                assert(def.batch_fields(pos, recipe, completed, fields), "Batch fluid snapshots changed")
            end
            luantorio.commit_single_input_batch(state, completed, fields, recovery_field)
        end)
        if not ok then
            core.log("error", ("[Luantorio] %s batch failed at %s: %s"):format(
                def.name, core.pos_to_string(pos), tostring(err)))
            refresh(pos, node, def, meta, "idle", 0)
            return false
        end
    elseif completed > 0 then
        src:take_item(completed * input_count)
        inv:set_stack("src", 1, src)
        result:set_count(result:get_count() * completed)
        inv:add_item("dst", result)
    end
    if not recovery_field then
        meta:set_string("work_recipe", key)
        meta:set_int("work_progress", progress)
        if spend > 0 then meta:set_int("energy", energy - spend) end
    end
    if completed > 0 and not offline then push_output(pos, target, inv) end

    local status = "idle"
    if spend > 0 and not offline then
        status = "working"
    elseif remaining > 0 then
        if crafts == 0 then
            status = "blocked"
        elseif energy == spend then
            status = "no_power"
        end
    end
    refresh(pos, node, def, meta, status, math.floor(100 * progress / recipe.energy))
    -- One pulse per working tick lets the sound expire when timers stop or unload.
    if status == "working" and def.work_sound then
        core.sound_play(def.work_sound, {pos = pos, gain = 0.35, max_hear_distance = 12}, true)
    end

    -- Retry queued products even when processing is blocked or out of power.
    return (spend > 0 and not offline) or not inv:is_empty("dst")
        or (remaining > 0 and crafts > completed and energy > spend)
end

local function permitted(pos, player)
    if not player or not player:is_player() then return false end
    local name = player:get_player_name()
    if not core.is_protected(pos, name) then return true end
    core.record_protection_violation(pos, name)
    return false
end

local function recipe_state(def, meta, recipe)
    if not recipe then return 0, S("No recipe selected") end
    local inv = meta:get_inventory()
    local src = inv:get_stack("src", 1)
    if src:get_name() ~= recipe.input or src:get_count() < recipe.input_count then
        return 0, S("Waiting for ingredients")
    end
    local result = ItemStack(recipe.output)
    local progress = invested_energy(meta, work_key(def, src, recipe, result))
    if not inv:room_for_item("dst", result) then return progress, S("Output full") end
    if meta:get_int("energy") <= 0 then return progress, S("Insufficient energy") end
    return progress, S("Processing")
end

local function recipe_view(pos, def)
    local meta = core.get_meta(pos)
    local id = meta:get_string("recipe_id")
    local recipe = def.get_recipe(id)
    local progress, status = recipe_state(def, meta, recipe)
    local energy = meta:get_int("energy")
    return {
        selected_id = id,
        preview = recipe and {
            ingredients = {{name = recipe.input, count = recipe.input_count}},
            output = recipe.output,
            cost = S("@1 FE", recipe.energy),
        },
        status = status,
        progress = recipe and math.floor(100 * progress / recipe.energy) or 0,
        lists = {input = "src", output = "dst"},
        energy = {
            label = S("Energy"),
            detail = S("Energy buffer"),
            amount = S("@1 / @2 FE", energy, def.capacity),
            percent = math.floor(100 * energy / def.capacity),
            icon = "luantorio_machine_energy.png",
            fill = "luantorio_generator_bar_energy.png",
        },
    }
end

local function select_recipe(pos, def, id)
    local meta = core.get_meta(pos)
    local previous = meta:get_string("recipe_id")
    if previous == id then return end

    local recipe = def.get_recipe(id)
    if not recipe then return end
    local inv = meta:get_inventory()
    local src = inv:get_stack("src", 1)
    if not src:is_empty() and src:get_name() ~= recipe.input then
        return S("Remove the ingredients before selecting another recipe.")
    end
    if recipe_state(def, meta, def.get_recipe(previous)) > 0 then
        return S("Finish the current batch or remove its ingredients before selecting another recipe.")
    end

    meta:set_string("recipe_id", id)
    reset_work(meta)
    refresh(pos, core.get_node(pos), def, meta, "idle", 0)
    if not inv:is_empty("dst") or src:get_count() >= recipe.input_count then
        machines.wake(pos)
    else
        core.get_node_timer(pos):stop()
    end
end

function machines.register(def)
    def.active = def.name .. "_active"
    local function inventory_changed(pos, list)
        if list == "src" then
            local meta = core.get_meta(pos)
            local src = meta:get_inventory():get_stack("src", 1)
            if def.input_allowed then
                local recipe = input_recipe(def, src, meta, false)
                if not recipe or src:get_count() < recipe.input_count
                        or meta:get_string("work_recipe") ~= work_key(def, src, recipe, ItemStack(recipe.output)) then
                    reset_work(meta)
                end
            elseif src:is_empty() then
                reset_work(meta)
            end
        end
        machines.wake(pos)
    end
    local node_def = {
        description = def.description,
        paramtype2 = "facedir",
        groups = {cracky = 2, luantorio_energy_lv = 1},
        tiles = {
            "luantorio_machine_top.png", "luantorio_machine_bottom.png",
            "luantorio_machine_output.png", "luantorio_machine_input.png",
            "luantorio_machine_side.png", def.front,
        },
        on_construct = function(pos)
            local meta = core.get_meta(pos)
            local inv = meta:get_inventory()
            inv:set_size("src", 1)
            inv:set_size("dst", 1)
            refresh(pos, core.get_node(pos), def, meta, "idle", 0)
        end,
        after_place_node = function(pos)
            luantorio.energy.on_node_placed(pos)
            luantorio.conveyor.update_adjacent(pos)
        end,
        after_dig_node = function(pos, _, oldmetadata)
            luantorio.energy.on_node_removed(pos, oldmetadata)
            luantorio.conveyor.update_adjacent(pos)
        end,
        allow_metadata_inventory_put = function(pos, list, _, stack, player)
            if permitted(pos, player) and list == "src" and accepts(def, stack, core.get_meta(pos), false) then
                return stack:get_count()
            end
            return 0
        end,
        allow_metadata_inventory_take = function(pos, _, _, stack, player)
            return permitted(pos, player) and stack:get_count() or 0
        end,
        allow_metadata_inventory_move = function(pos, from, _, to, _, count, player)
            if permitted(pos, player) and from == to then return count end
            return 0
        end,
        on_metadata_inventory_put = def.input_allowed and inventory_changed or machines.wake,
        on_metadata_inventory_take = inventory_changed,
        can_dig = function(pos, player)
            if not permitted(pos, player) then return false end
            local inv = core.get_meta(pos):get_inventory()
            if not inv:is_empty("src") or not inv:is_empty("dst") then return false end
            if def.can_dig and not def.can_dig(pos) then return false end
            local caps = player:get_wielded_item():get_tool_capabilities()
            return caps and caps.groupcaps and caps.groupcaps.cracky ~= nil or false
        end,
        on_timer = function(pos)
            return process(pos, core.get_node(pos), def, 1, false)
        end,
    }

    if def.recipe_choices then
        local function can_use(pos, player)
            local player_pos = player and player:get_pos()
            return player_pos and vector.distance(pos, player_pos) <= 8
                and machines.nodes[core.get_node(pos).name] == def and permitted(pos, player)
        end
        def.ui = luantorio.machine_ui.register({
            title = def.description,
            form_prefix = def.name .. "_ui_",
            recipes = def.recipe_choices,
            view = function(pos) return recipe_view(pos, def) end,
            select = function(pos, id) return select_recipe(pos, def, id) end,
            can_use = can_use,
        })
        node_def.on_rightclick = function(pos, _, player, stack)
            if can_use(pos, player) then def.ui.open(pos, player) end
            return stack
        end
        node_def.on_destruct = def.ui.close
    end

    if def.configure_node then def.configure_node(node_def) end
    local active = table.copy(node_def)
    active.tiles[6] = def.active_tile or {
        name = def.front_active,
        animation = {type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = 0.6},
    }
    active.light_source = 6
    active.groups.not_in_creative_inventory = 1
    active.drop = def.name
    core.register_node(def.name, node_def)
    core.register_node(def.active, active)
    machines.nodes[def.name] = def
    machines.nodes[def.active] = def
    local ports = {
        inputs = {left = true},
        outputs = {right = true},
    }
    luantorio.conveyor.register_machine_ports(def.name, ports)
    luantorio.conveyor.register_machine_ports(def.active, ports)

    local spec = {
        role = "consumer", tier = 1, capacity = def.capacity, max_input = def.max_input, max_output = 0,
        face = def.energy_face,
        on_energy_received = function(pos)
            local meta = core.get_meta(pos)
            local inv = meta:get_inventory()
            if inv:is_empty("src") and inv:is_empty("dst") then
                refresh(pos, core.get_node(pos), def, meta, "idle", 0)
            else
                machines.wake(pos)
            end
        end,
    }
    luantorio.energy.register_node(def.name, spec)
    luantorio.energy.register_node(def.active, spec)

    core.register_lbm({
        name = def.name .. "_catchup",
        nodenames = {def.name, def.active},
        run_at_every_load = true,
        action = function(pos, node, elapsed)
            local seconds = elapsed and elapsed > 1 and elapsed or 0
            if process(pos, node, def, seconds, true) then machines.wake(pos) end
        end,
    })
end
