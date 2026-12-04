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
end

function machines.insert(pos, node, source, stack)
    local def = machines.nodes[node.name]
    if source and luantorio.conveyor.get_neighbor_role(pos, source) ~= "machine_input" then return stack end
    local meta = core.get_meta(pos)
    if not def.recipe(stack:get_name(), meta) then return stack end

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
    local infotext = S("@1: @2 (@3% | @4)", def.description, status_label, percent, energy_label)
    local form = "size[8,9]label[2,0.3;" .. core.formspec_escape(def.description) .. "]"

    if def.recipe_choices then
        local no_recipe = S("No Recipe Selected")
        local labels = {core.formspec_escape(no_recipe)}
        local selected = 1
        local recipe_id = meta:get_string("recipe_id")
        for i, recipe in ipairs(def.recipe_choices) do
            labels[#labels + 1] = core.formspec_escape(recipe.label)
            if recipe.id == recipe_id then selected = i + 1 end
        end
        if selected == 1 then
            status_label = no_recipe
            infotext = S("@1: No Recipe Selected", def.description)
        end
        form = "formspec_version[4]size[8,9]real_coordinates[false]" ..
            "dropdown[1.5,0.2;6;recipe_select;" .. table.concat(labels, ",") .. ";" .. selected .. ";true]" ..
            "label[2,0.95;" .. core.formspec_escape(def.description) .. "]"
    end

    meta:set_string("infotext", infotext)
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

local function process(pos, node, def, seconds, offline)
    local meta = core.get_meta(pos)
    local inv = meta:get_inventory()
    local target = output_pos(pos, node)
    if not offline then push_output(pos, target, inv) end

    local src = inv:get_stack("src", 1)
    local recipe = not src:is_empty() and def.recipe(src:get_name(), meta)
    local result = recipe and ItemStack(recipe.output)
    local input_count = recipe and (recipe.input_count or 1)
    if not result or result:is_empty() or src:get_count() < input_count then
        reset_work(meta)
        refresh(pos, node, def, meta, "idle", 0)
        return not inv:is_empty("dst")
    end

    local key = src:get_name() .. "|" .. recipe.energy .. "|" .. result:to_string()
    local progress = meta:get_string("work_recipe") == key and meta:get_int("work_progress") or 0
    local space = result:get_stack_max() - inv:get_stack("dst", 1):get_count()
    local crafts = inv:room_for_item("dst", result)
        and math.min(math.floor(src:get_count() / input_count), math.floor(space / result:get_count())) or 0
    local energy = meta:get_int("energy")
    local spend = math.max(0, math.min(energy, math.floor(seconds * def.rate), crafts * recipe.energy - progress))

    progress = progress + spend
    local completed = math.floor(progress / recipe.energy)
    if completed > 0 then
        src:take_item(completed * input_count)
        inv:set_stack("src", 1, src)
        result:set_count(result:get_count() * completed)
        inv:add_item("dst", result)
        progress = progress - completed * recipe.energy
        if not offline then push_output(pos, target, inv) end
    end

    if src:is_empty() then key, progress = "", 0 end
    meta:set_string("work_recipe", key)
    meta:set_int("work_progress", progress)
    if spend > 0 then meta:set_int("energy", energy - spend) end

    local status = "idle"
    if spend > 0 and not offline then
        status = "working"
    elseif not src:is_empty() then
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
        or (not src:is_empty() and crafts > completed and energy > spend)
end

local function permitted(pos, player)
    if not player or not player:is_player() then return false end
    local name = player:get_player_name()
    if not core.is_protected(pos, name) then return true end
    core.record_protection_violation(pos, name)
    return false
end

function machines.register(def)
    def.active = def.name .. "_active"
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
            if permitted(pos, player) and list == "src" and def.recipe(stack:get_name(), core.get_meta(pos)) then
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
        on_metadata_inventory_put = machines.wake,
        on_metadata_inventory_take = function(pos, list)
            if list == "src" then
                local meta = core.get_meta(pos)
                if meta:get_inventory():is_empty("src") then
                    reset_work(meta)
                end
            end
            machines.wake(pos)
        end,
        can_dig = function(pos, player)
            if not permitted(pos, player) then return false end
            local inv = core.get_meta(pos):get_inventory()
            if not inv:is_empty("src") or not inv:is_empty("dst") then return false end
            local caps = player:get_wielded_item():get_tool_capabilities()
            return caps and caps.groupcaps and caps.groupcaps.cracky ~= nil or false
        end,
        on_timer = function(pos)
            return process(pos, core.get_node(pos), def, 1, false)
        end,
    }

    if def.recipe_choices then
        node_def.on_receive_fields = function(pos, _, fields, player)
            if not fields.recipe_select or not permitted(pos, player) then return end
            local index = tonumber(fields.recipe_select)
            if not index or index % 1 ~= 0 or index < 1 or index > #def.recipe_choices + 1 then return end
            local recipe = def.recipe_choices[index - 1]
            local id = recipe and recipe.id or ""
            local meta = core.get_meta(pos)
            if meta:get_string("recipe_id") == id then return end

            meta:set_string("recipe_id", id)
            reset_work(meta)
            refresh(pos, core.get_node(pos), def, meta, "idle", 0)

            local inv = meta:get_inventory()
            local src = inv:get_stack("src", 1)
            if not inv:is_empty("dst") or (recipe and src:get_name() == recipe.input
                    and src:get_count() >= recipe.input_count) then
                machines.wake(pos)
            else
                core.get_node_timer(pos):stop()
            end
        end
    end

    local active = table.copy(node_def)
    active.tiles[6] = {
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
