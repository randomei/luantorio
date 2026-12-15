local S = core.get_translator("luantorio")
local energy = luantorio.energy

local function geometry(radius)
    return {
        fixed = {-radius, -radius, -radius, radius, radius, radius},
        connect_right = {radius, -radius, -radius, 0.5, radius, radius},
        connect_left = {-0.5, -radius, -radius, -radius, radius, radius},
        connect_top = {-radius, radius, -radius, radius, 0.5, radius},
        connect_bottom = {-radius, -0.5, -radius, radius, -radius, radius},
        connect_back = {-radius, -radius, radius, radius, radius, 0.5},
        connect_front = {-radius, -radius, -0.5, radius, radius, -radius},
    }
end

local function definition(item_name, description, texture, group, box)
    return {
        description = description, drawtype = "nodebox", paramtype = "light", tiles = {texture},
        groups = {cracky = 3, oddly_breakable_by_hand = 1, [group] = 1, luantorio_cable = 1},
        node_box = box,
        after_place_node = function(pos) energy.on_node_placed(pos) end,
        after_dig_node = function(pos, _, oldmetadata) energy.on_node_removed(pos, oldmetadata) end,
        on_rightclick = function(pos, _, player, stack, pointed)
            if not player or not player:is_player() then return stack end
            if stack:get_name() == item_name and pointed and pointed.type == "node" then
                return (core.item_place_node(stack, player, pointed))
            end
            energy.ui.open(pos, player)
            return stack
        end,
    }
end

local lv = "luantorio:cable_lv"
local lv_box = geometry(0.125)
lv_box.type = "connected"
local copper = definition(lv, S("LV Copper Cable"), "luantorio_cable_lv.png", "luantorio_energy_lv", lv_box)
copper.connects_to = {"group:luantorio_energy_lv"}
core.register_node(lv, copper)
energy.register_node(lv, {role = "cable", tier = 1, capacity = 0, max_input = 0, max_output = 0})

local mv = "luantorio:cable_mv"
local mv_box = geometry(0.15625)
local sides = {"right", "left", "top", "bottom", "back", "front"}
local variants = {[0] = mv}
local spec = {role = "cable", tier = 2, capacity = 0, max_input = 0, max_output = 0}
spec.on_connections_changed = function(pos, mask)
    local node = core.get_node(pos)
    if node.name ~= variants[mask] then
        node.name = variants[mask]
        core.swap_node(pos, node)
    end
end

local function on_construct(pos)
    core.after(0, function()
        if energy.nodes[core.get_node(pos).name] == spec and not energy.get_grid(pos) then
            energy.on_node_placed(pos)
        end
    end)
end

local function on_destruct(pos)
    local id = core.get_meta(pos):get_string("energy_grid_id")
    core.after(0, function()
        if energy.grids[id] then energy.refresh_endpoint(pos, id) end
    end)
end

-- Connected nodeboxes only know node groups. Use the actual face mask for MV,
-- including ports whose eligibility depends on controller bindings.
for mask = 0, 63 do
    local boxes = {mv_box.fixed}
    for i, side in ipairs(sides) do
        if math.floor(mask / 2 ^ (i - 1)) % 2 == 1 then
            boxes[#boxes + 1] = mv_box["connect_" .. side]
        end
    end
    local name = mask == 0 and mv or mv .. "_connected_" .. mask
    variants[mask] = name
    local electrum = definition(mv, S("MV Electrum Cable"), "luantorio_cable_mv.png", "luantorio_energy_mv",
        {type = "fixed", fixed = boxes})
    electrum.on_construct, electrum.on_destruct = on_construct, on_destruct
    if mask ~= 0 then
        electrum.groups.not_in_creative_inventory = 1
        electrum.drop = mv
    end
    core.register_node(name, electrum)
    energy.register_node(name, spec)
end
