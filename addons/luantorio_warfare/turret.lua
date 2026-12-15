local S = core.get_translator("luantorio_warfare")
local turret = "luantorio_warfare:basic_turret"
local ammo_name = "luantorio_warfare:turret_ammo"
local shot_name = "luantorio_warfare:shot"
local conveyor = luantorio.conveyor
local logistics = luantorio.logistics

local range = 12
local interval = 1
local shot_speed = 64
local damage = {full_punch_interval = interval, damage_groups = {fleshy = 4}}
local description = S("Basic Turret")
local formspec = "formspec_version[4]size[10.25,8]" ..
    "label[0.4,0.5;" .. core.formspec_escape(description) .. "]" ..
    "label[4.35,1.0;" .. core.formspec_escape(S("Ammunition")) .. "]" ..
    "list[context;ammo;4.65,1.4;1,1;]" ..
    "list[current_player;main;0.4,3.0;8,4;]" ..
    "listring[context;ammo]listring[current_player;main]"

local function can_access(pos, player)
    return player and player:is_player() and logistics.can_access(pos, player:get_player_name())
end

local function start_timer(pos)
    local timer = core.get_node_timer(pos)
    if not timer:is_started() then timer:start(interval) end
end

local function can_see(pos, origin, aim)
    for hit in core.raycast(origin, aim, false, false) do
        if not vector.equals(hit.under, pos) then return false end
    end
    return true
end

local function find_target(pos, origin, owner)
    local target, aim
    local closest = range
    for object in core.objects_inside_radius(origin, range) do
        local mob = object:get_luaentity()
        if mob and mob.type == "monster" and not mob.tamed and (not mob.owner or mob.owner == "")
                and object:get_hp() > 0 then
            local center = object:get_pos()
            local box = object:get_properties().collisionbox
            center.y = center.y + (box[2] + box[5]) / 2
            local distance = vector.distance(origin, center)
            if distance < closest and not core.is_protected(vector.round(center), owner)
                    and can_see(pos, origin, center) then
                target, aim, closest = object, center, distance
            end
        end
    end
    return target, aim, closest
end

-- The tracer also supplies an ObjectRef to the mob's punch callback.
core.register_entity(shot_name, {
    initial_properties = {
        physical = false,
        pointable = false,
        static_save = false,
        visual = "sprite",
        visual_size = {x = 0.11, y = 0.11},
        textures = {"[fill:2x2:#ffce6b"},
        glow = 10,
    },
    lifetime = 0,
    on_step = function(self, dtime)
        self.lifetime = self.lifetime - dtime
        if self.lifetime <= 0 then self.object:remove() end
    end,
})

local function fire(pos)
    local meta = core.get_meta(pos)
    local inv = meta:get_inventory()
    local ammo = inv:get_stack("ammo", 1)
    if ammo:get_name() ~= ammo_name then return false end

    local origin = vector.offset(pos, 0, 0.17, 0)
    local target, aim, distance = find_target(pos, origin, meta:get_string("owner"))
    if not target then return true end

    local direction = vector.direction(origin, aim)
    local shot = core.add_entity(origin, shot_name)
    if not shot then return true end
    shot:get_luaentity().lifetime = distance / shot_speed
    shot:set_velocity(vector.multiply(direction, shot_speed))

    local node = core.get_node(pos)
    local heading = core.dir_to_fourdir(direction)
    if node.param2 ~= heading then
        node.param2 = heading
        core.swap_node(pos, node)
    end

    ammo:take_item()
    inv:set_stack("ammo", 1, ammo)
    core.sound_play("luantorio_warfare_turret_shot", {pos = origin, gain = 0.55, max_hear_distance = 24}, true)
    target:punch(shot, interval, damage, direction)
    return not ammo:is_empty()
end

core.register_node(turret, {
    description = description,
    drawtype = "nodebox",
    node_box = {
        type = "fixed",
        fixed = {
            {-0.4375, -0.5, -0.4375, 0.4375, -0.3125, 0.4375},
            {-0.25, -0.3125, -0.25, 0.25, -0.0625, 0.25},
            {-0.3125, -0.0625, -0.25, 0.3125, 0.3125, 0.25},
            {-0.09375, 0.0625, 0.25, 0.09375, 0.25, 0.5},
            {-0.125, 0.03125, 0.375, 0.125, 0.28125, 0.5},
        },
    },
    tiles = {
        "luantorio_machine_top.png", "luantorio_machine_bottom.png",
        "luantorio_machine_side.png",
    },
    paramtype = "light",
    paramtype2 = "4dir",
    groups = {cracky = 2},
    on_construct = function(pos)
        local meta = core.get_meta(pos)
        meta:get_inventory():set_size("ammo", 1)
        meta:set_string("infotext", description)
        meta:set_string("formspec", formspec)
    end,
    after_place_node = function(pos, placer)
        if placer and placer:is_player() then
            core.get_meta(pos):set_string("owner", placer:get_player_name())
        end
        conveyor.update_adjacent(pos)
    end,
    after_dig_node = function(pos)
        conveyor.update_adjacent(pos)
    end,
    allow_metadata_inventory_put = function(pos, list, _, stack, player)
        if list == "ammo" and stack:get_name() == ammo_name and can_access(pos, player) then
            return stack:get_count()
        end
        return 0
    end,
    allow_metadata_inventory_take = function(pos, _, _, stack, player)
        return can_access(pos, player) and stack:get_count() or 0
    end,
    allow_metadata_inventory_move = function() return 0 end,
    on_metadata_inventory_put = start_timer,
    can_dig = function(pos, player)
        return logistics.can_dig(pos, player) and core.get_meta(pos):get_inventory():is_empty("ammo")
    end,
    on_timer = fire,
})

conveyor.register_machine_ports(turret, {inputs = {left = true, right = true, front = true, back = true}})
logistics.inserters[turret] = function(pos, _, name, count, source)
    if name ~= ammo_name or (source and conveyor.get_neighbor_role(pos, source) ~= "machine_input") then
        return count
    end
    local inv = core.get_meta(pos):get_inventory()
    local stack = ItemStack(ammo_name)
    local offered = math.min(count, stack:get_stack_max())
    stack:set_count(offered)
    local accepted = offered - inv:add_item("ammo", stack):get_count()
    if accepted > 0 then start_timer(pos) end
    return count - accepted
end

local plate = "luantorio:iron_plate"
local screw = "luantorio:iron_screw"
core.register_craft({
    output = turret,
    recipe = {
        {"", "luantorio:iron_rod", ""},
        {plate, "luantorio:iron_gear", plate},
        {screw, "luantorio:copper_wire", screw},
    },
})
