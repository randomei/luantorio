local S = core.get_translator("luantorio")
local energy = luantorio.energy
local IDLE = "luantorio:solid_generator"
local ACTIVE = "luantorio:solid_generator_active"
local GEN_RATE = 40
local MAX_ENERGY = 5000
local MAX_OUTPUT = 80

local function fuel_result(stack)
    return core.get_craft_result({method = "fuel", width = 1, items = {stack}})
end

local function wake(pos)
    local timer = core.get_node_timer(pos)
    if not timer:is_started() then timer:start(1) end
end

function luantorio.insert_generator_fuel(pos, stack)
    if fuel_result(stack).time <= 0 then return stack end
    local leftover = core.get_meta(pos):get_inventory():add_item("fuel", stack)
    if leftover:get_count() < stack:get_count() then wake(pos) end
    return leftover
end

local function begin_burn(inv, offline)
    local stack = inv:get_stack("fuel", 1)
    local fuel, after = fuel_result(stack)
    if fuel.time <= 0 then return 0 end

    local remaining = after.items[1]
    local replacements = fuel.replacements or {}
    if offline then
        local decremented = ItemStack(stack)
        decremented:take_item(1)
        if #replacements > 0 or remaining:to_string() ~= decremented:to_string() then return 0 end
    end
    if #replacements > 0 then
        if not remaining:is_empty() or #replacements ~= 1 then return 0 end
        remaining = replacements[1]
    end

    inv:set_stack("fuel", 1, remaining)
    return math.max(1, math.floor(fuel.time))
end

local function refresh(pos, meta)
    local amount = meta:get_int("energy")
    local burn = meta:get_int("burn_time")
    local total = meta:get_int("burn_total")
    local name = burn > 0 and ACTIVE or IDLE
    local node = core.get_node(pos)
    if node.name ~= name then
        node.name = name
        core.swap_node(pos, node)
    end
    local burn_percent = math.floor(100 * burn / math.max(1, total))
    local energy_percent = math.floor(100 * amount / MAX_ENERGY)
    local label = S("@1 / @2 FE", amount, MAX_ENERGY)
    local info = burn > 0
        and S("Solid-Fuel Generator: Active (@1 / @2 FE | +@3 FE/s)", amount, MAX_ENERGY, GEN_RATE)
        or S("Solid-Fuel Generator: Idle (@1 / @2 FE)", amount, MAX_ENERGY)
    meta:set_string("infotext", info)
    meta:set_string("formspec", "formspec_version[4]size[10.5,8.5]" ..
        "label[0.5,0.5;" .. core.formspec_escape(S("Solid-Fuel Generator")) .. "]" ..
        "label[0.5,1.15;" .. core.formspec_escape(S("Fuel")) .. "]" ..
        "list[context;fuel;0.5,1.5;1,1;]" ..
        "image[1.65,1.5;1,1;luantorio_generator_bar_empty.png^[lowpart:" .. burn_percent ..
        ":luantorio_generator_bar_heat.png]" ..
        "image[3,1.75;6.8,0.5;luantorio_generator_bar_empty.png^[lowpart:" .. energy_percent ..
        ":luantorio_generator_bar_energy.png^[transformR90]" ..
        "label[3,2.55;" .. core.formspec_escape(label) .. "]" ..
        "list[current_player;main;0.5,3.3;8,4;]" ..
        "listring[context;fuel]listring[current_player;main]")
end

local function advance(pos, seconds, offline)
    local meta = core.get_meta(pos)
    local inv = meta:get_inventory()
    local amount = meta:get_int("energy")
    local burn = meta:get_int("burn_time")
    local total = meta:get_int("burn_total")
    local initial = amount

    local function consume_time()
        local used = math.min(seconds, burn)
        burn = burn - used
        seconds = seconds - used
        amount = math.min(MAX_ENERGY, amount + used * GEN_RATE)
    end

    consume_time()
    if offline then
        while seconds > 0 and amount < MAX_ENERGY do
            burn = begin_burn(inv, true)
            if burn == 0 then break end
            total = burn
            consume_time()
        end
    elseif burn == 0 and amount < MAX_ENERGY then
        burn = begin_burn(inv, false)
        total = burn
    end

    meta:set_int("energy", amount)
    meta:set_int("burn_time", burn)
    meta:set_int("burn_total", total)
    if not offline then energy.report_generation(pos, amount - initial) end
    refresh(pos, meta)
    return burn > 0
end

local function permitted(pos, player)
    if not player or not player:is_player() then return false end
    local name = player:get_player_name()
    if not core.is_protected(pos, name) then return true end
    core.record_protection_violation(pos, name)
    return false
end

local definition = {
    description = S("Solid-Fuel Generator"),
    paramtype2 = "facedir",
    groups = {cracky = 2, luantorio_energy_lv = 1},
    tiles = {
        "luantorio_solid_generator_case.png", "luantorio_solid_generator_case.png",
        "luantorio_solid_generator_case.png", "luantorio_solid_generator_case.png",
        "luantorio_solid_generator_case.png", "luantorio_solid_generator_front.png",
    },
    on_construct = function(pos)
        local meta = core.get_meta(pos)
        meta:get_inventory():set_size("fuel", 1)
        refresh(pos, meta)
    end,
    after_place_node = function(pos)
        energy.on_node_placed(pos)
        luantorio.conveyor.update_adjacent(pos)
    end,
    after_dig_node = function(pos, _, oldmetadata)
        energy.on_node_removed(pos, oldmetadata)
        luantorio.conveyor.update_adjacent(pos)
    end,
    allow_metadata_inventory_put = function(pos, list, _, stack, player)
        if permitted(pos, player) and list == "fuel" and fuel_result(stack).time > 0 then
            return stack:get_count()
        end
        return 0
    end,
    allow_metadata_inventory_take = function(pos, _, _, stack, player)
        return permitted(pos, player) and stack:get_count() or 0
    end,
    allow_metadata_inventory_move = function(pos, _, _, _, _, count, player)
        return permitted(pos, player) and count or 0
    end,
    on_metadata_inventory_put = wake,
    can_dig = function(pos, player)
        if not permitted(pos, player) or not core.get_meta(pos):get_inventory():is_empty("fuel") then return false end
        local caps = player:get_wielded_item():get_tool_capabilities()
        return caps and caps.groupcaps and caps.groupcaps.cracky ~= nil or false
    end,
    on_timer = function(pos)
        local burning = advance(pos, 1, false)
        if burning then
            core.sound_play("luantorio_generator_work", {pos = pos, gain = 0.35, max_hear_distance = 12}, true)
        end
        return burning
    end,
}

local active = table.copy(definition)
active.tiles[6] = {
    name = "luantorio_solid_generator_front_active.png",
    animation = {type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = 0.6},
}
active.light_source = 8
active.drop = IDLE
active.groups.not_in_creative_inventory = 1
core.register_node(IDLE, definition)
core.register_node(ACTIVE, active)

local spec = {
    role = "generator", tier = 1, capacity = MAX_ENERGY, max_input = 0, max_output = MAX_OUTPUT,
    on_energy_drawn = function(pos)
        local meta = core.get_meta(pos)
        refresh(pos, meta)
        if not meta:get_inventory():is_empty("fuel") then wake(pos) end
    end,
}
energy.register_node(IDLE, spec)
energy.register_node(ACTIVE, spec)

local ports = {inputs = {top = true, back = true, left = true, right = true}}
luantorio.conveyor.register_machine_ports(IDLE, ports)
luantorio.conveyor.register_machine_ports(ACTIVE, ports)

core.register_lbm({
    name = "luantorio:resume_solid_generator",
    nodenames = {IDLE, ACTIVE},
    run_at_every_load = true,
    action = function(pos, _, dtime_s)
        local meta = core.get_meta(pos)
        if dtime_s and dtime_s > 1 then
            advance(pos, math.floor(dtime_s), true)
        else
            refresh(pos, meta)
        end
        if meta:get_int("burn_time") > 0 or
                (meta:get_int("energy") < MAX_ENERGY and not meta:get_inventory():is_empty("fuel")) then
            wake(pos)
        end
    end,
})
