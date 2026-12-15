local standard = {}
local schedule_key = "luantorio:crop_schedule"

local function point_above(pos)
    return {x = pos.x, y = pos.y + 1, z = pos.z}
end

local function from_mod(callback, path)
    return type(callback) == "function" and debug.getinfo(callback, "S").source == "@" .. path
end

local function find_abm(mod, label)
    for _, abm in ipairs(core.registered_abms) do
        if abm.label == label and abm.mod_origin == mod then return abm end
    end
end

function standard.detect()
    local path = core.get_modpath("farming")
    local soil_abm = find_abm("farming", "Farming soil")
    if not farming or not path or not soil_abm or soil_abm.interval ~= 15 or soil_abm.chance ~= 4
        or not from_mod(soil_abm.action, path .. "/nodes.lua")
        or not from_mod(farming.hoe_on_use, path .. "/api.lua")
        or not from_mod(farming.grow_plant, path .. "/api.lua")
        or not from_mod(farming.can_grow, path .. "/api.lua") then return end
    local expected = {base = "default:dirt", dry = "farming:soil", wet = "farming:soil_wet"}
    for state, name in pairs(expected) do
        local def = core.registered_nodes[name]
        local level = ({base = 1, dry = 2, wet = 3})[state]
        if not def or not def.soil or core.get_item_group(name, "soil") ~= level
            or def.soil.base ~= expected.base or def.soil.dry ~= expected.dry
            or def.soil.wet ~= expected.wet then return end
    end
    return soil_abm, path
end

function standard.install_hydration(agriculture, abm, redo)
    local original = abm.action
    abm.action = function(pos, node, ...)
        local fertile = agriculture.is_fertile_node(node.name)
        if not fertile and not agriculture.is_marked(pos, node) then return original(pos, node, ...) end
        local def = core.registered_nodes[node.name]
        local soil = def and def.soil
        if not soil or not soil.wet or not soil.base or not soil.dry then return end
        local above = core.get_node_or_nil(point_above(pos))
        if not above then return end
        local above_def = core.registered_nodes[above.name]
        local plant = core.get_item_group(above.name, "plant") ~= 0
        local growing = redo and core.get_item_group(above.name, "growing") ~= 0
        local seed = not redo and core.get_item_group(above.name, "seed") ~= 0
        local wet = node.name == soil.wet
        local state
        if above_def and above_def.walkable and not plant and not growing then
            state = "base"
        elseif core.find_node_near(pos, 3, {"group:water"}) then
            if not wet then state = "wet" end
        elseif not core.find_node_near(pos, 3, {"ignore"}) then
            if wet then
                state = "dry"
            elseif not plant and not growing and not seed then
                state = "base"
            end
        end
        if state and fertile then
            agriculture.transition(pos, node, state)
        elseif state then
            agriculture.swap_marked(pos, node, soil[state])
        end
    end
end

local function install_hoes(agriculture)
    local original = farming.hoe_on_use
    farming.hoe_on_use = function(stack, player, pointed, uses)
        local pos = pointed and pointed.type == "node" and pointed.under
        local node = pos and core.get_node_or_nil(pos)
        local fertile = node and agriculture.is_fertile_node(node.name)
        if not node or (not fertile and not agriculture.is_marked(pos, node)) then
            return original(stack, player, pointed, uses)
        end
        local name = core.is_player(player) and player:get_player_name()
        if not name or not pointed.above or not core.check_player_privs(name, "interact") then return stack end
        local above = point_above(pos)
        local def = core.registered_nodes[node.name]
        if not def or core.get_item_group(node.name, "soil") ~= 1 or not def.soil or not def.soil.dry
            or not def.soil.wet or core.get_node(above).name ~= "air" then return stack end
        for _, check in ipairs({pos, pointed.above, above}) do
            if core.is_protected(check, name) then
                core.record_protection_violation(check, name)
                return stack
            end
        end
        if fertile then
            if not agriculture.transition(pos, node, "dry") then return stack end
        else
            agriculture.swap_marked(pos, node, def.soil.dry)
        end
        core.sound_play("default_dig_crumbly", {pos = pos, gain = 0.3}, true)
        if not core.is_creative_enabled(name) then
            local tool = stack:get_definition()
            stack:add_wear_by_uses(uses)
            if stack:is_empty() and tool.sound and tool.sound.breaks then
                core.sound_play(tool.sound.breaks, {pos = pointed.above, gain = 0.5}, true)
            end
        end
        return stack
    end
end

-- Default's ordinary grass conversions also use set_node. Apply the same
-- conditions for marked nodes, where erasing metadata would expose placed dirt.
function standard.preserve_grass_provenance(agriculture)
    local modpath = core.get_modpath("default")
    local path = modpath .. "/functions.lua"
    for _, label in ipairs({"Grass spread", "Grass covered"}) do
        local abm = find_abm("default", label)
        if abm and from_mod(abm.action, path) then
            local original = abm.action
            abm.action = function(pos, node, ...)
                if not agriculture.is_marked(pos, node) then return original(pos, node, ...) end
                local above = point_above(pos)
                local name
                if label == "Grass spread" then
                    if (core.get_node_light(above) or 0) < 13 then return end
                    local near = core.find_node_near(pos, 1, "group:spreading_dirt_type")
                    if near then
                        name = core.get_node(near).name
                    else
                        local seed = core.get_node(above).name
                        if seed == "default:snow" then
                            name = "default:dirt_with_snow"
                        elseif core.get_item_group(seed, "dry_grass") ~= 0 then
                            name = "default:dirt_with_dry_grass"
                        elseif core.get_item_group(seed, "grass") ~= 0 then
                            name = "default:dirt_with_grass"
                        end
                    end
                else
                    local top = core.get_node(above).name
                    local def = core.registered_nodes[top]
                    if top ~= "ignore" and def and not ((def.sunlight_propagates or def.paramtype == "light")
                            and def.liquidtype == "none") then
                        name = node.name == "default:dry_dirt_with_dry_grass" and "default:dry_dirt" or "default:dirt"
                    end
                end
                if name then agriculture.swap_marked(pos, node, name) end
            end
        end
    end
    for _, name in ipairs({"default:snow", "default:snowblock"}) do
        local def = core.registered_nodes[name]
        local original = def and def.on_construct
        if from_mod(original, modpath .. "/nodes.lua") then
            core.override_item(name, {on_construct = function(pos)
                local below = {x = pos.x, y = pos.y - 1, z = pos.z}
                local node = core.get_node_or_nil(below)
                if node and node.name == "default:dirt_with_grass" and agriculture.is_marked(below, node) then
                    agriculture.swap_marked(below, node, "default:dirt_with_snow")
                    return
                end
                return original(pos)
            end})
        end
    end
end

local function install_crops(agriculture)
    local api = luantorio.agriculture
    local original = farming.grow_plant
    local can_grow = farming.can_grow
    local in_callback = {}

    local function on_timer(pos, elapsed)
        local current = core.get_node(pos)
        local crop = agriculture.crop(current.name)
        if not crop then return original(pos, elapsed) end
        local meta = core.get_meta(pos)
        local pending = meta:get_string(schedule_key)
        if pending ~= "" then meta:set_string(schedule_key, "") end
        local scheduled_node, duration, rate = pending:match("^([^ ]+) (%d+) ([%d.]+)$")
        duration, rate = tonumber(duration), tonumber(rate)
        local timed = not crop.seed and scheduled_node == current.name
            and duration and duration >= 166 and duration <= 286 and rate and rate > 1 and rate <= 100
        local soil_pos = {x = pos.x, y = pos.y - 1, z = pos.z}
        local compatible = farming.can_grow == can_grow and not core.registered_nodes[current.name].can_grow
        local multiplier = compatible and api.get_growth_multiplier(soil_pos) or 1
        local accelerated = timed and multiplier >= rate
        if timed and not accelerated and elapsed < duration then
            core.get_node_timer(pos):start(duration - elapsed)
            return
        end
        local function grow()
            return original(pos, elapsed)
        end
        if accelerated then
            if not agriculture.commit_growth(pos, current, crop.next, soil_pos, grow, math.max(1, duration - elapsed)) then
                return
            end
        else
            grow()
        end
        local next_node = core.get_node(pos).name
        local next_def = core.registered_nodes[next_node]
        if next_node ~= crop.next or not agriculture.crop(next_node) or not compatible
            or not next_def or next_def.on_timer ~= core.registered_nodes[current.name].on_timer
            or next_def.can_grow then return end
        multiplier = api.get_growth_multiplier(soil_pos)
        if multiplier <= 1 then return end
        local timer = core.get_node_timer(pos)
        local timeout = timer:get_timeout()
        if timer:is_started() and timeout >= 166 and timeout <= 286 and timeout % 1 == 0 then
            meta:set_string(schedule_key, ("%s %d %s"):format(next_node, timeout, multiplier))
            timer:start(timeout / multiplier)
        end
    end

    local function guarded_timer(pos, elapsed)
        local key = core.hash_node_position(pos)
        if in_callback[key] then return end
        in_callback[key] = true
        local ok, err = pcall(on_timer, pos, elapsed)
        in_callback[key] = nil
        if not ok then error(err, 0) end
    end

    for _, name in ipairs({"wheat", "cotton"}) do
        local plant = farming.registered_plants[name]
        local seed = "farming:seed_" .. name
        local stages, previous = {}, seed
        if plant and plant.steps == 8 then
            for i = 1, plant.steps do
                local def = core.registered_nodes[previous]
                local next_node = def and def.next_plant
                local next_def = next_node and core.registered_nodes[next_node]
                if not next_def or def.on_timer ~= original or def.can_grow
                    or core.get_item_group(next_node, name) ~= i then break end
                stages[i], previous = next_node, next_node
            end
        end
        if #stages == 8 and not core.registered_nodes[previous].next_plant then
            api.register_crop({id = "farming:" .. name, seed = seed, stages = stages})
            core.override_item(seed, {on_timer = guarded_timer})
            for i = 1, #stages - 1 do core.override_item(stages[i], {on_timer = guarded_timer}) end
        else
            core.log("warning", "[Luantorio] No verified standard Farming stage chain for " .. name)
        end
    end
end

function standard.install(agriculture, soil_abm)
    standard.install_hydration(agriculture, soil_abm)
    install_hoes(agriculture)
    standard.preserve_grass_provenance(agriculture)
    install_crops(agriculture)
end

return standard
