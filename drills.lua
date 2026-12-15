local S = core.get_translator("luantorio")
local drills, recipes = luantorio.drills, luantorio.recipes
local prefix, coal = "luantorio:", "default:coal_lump"
local biofuel = luantorio.tool_fuel
local starts, operations, notices = {}, {}, {}
local standard_dig, default_dig = core.node_dig, core.nodedef_default.on_dig
local original_dig = {}
local tiers = {
    {label = S("Drill T1"), speed = 1, capacity = 0},
    {label = S("Drill T2"), speed = 1.5, capacity = 0},
    {label = S("Drill T3"), speed = 2, capacity = 16000},
}
local sources = {cracky = "default:pick_diamond", crumbly = "default:shovel_diamond"}
local baselines = {}
for group, name in pairs(sources) do
    local def = core.registered_items[name]
    if def then baselines[group] = def.tool_capabilities.groupcaps[group] end
end
-- Portable drills depend on the material capabilities and ingredients in Minetest Game.
if not baselines.cracky or not baselines.crumbly then return end

local function open(stack, user, pointed)
    if core.is_player(user) and pointed.type == "nothing" then
        drills.show_maintenance(user)
        return user:get_wielded_item()
    end
    return stack
end

for tier, def in ipairs(tiers) do
    local id = "drill_t" .. tier
    local name = prefix .. id
    def.tier = tier
    local caps = {groupcaps = {}, damage_groups = {}, max_drop_level = 3, punch_attack_uses = 0}
    for group, base in pairs(baselines) do
        local times = {}
        for rating, time in pairs(base.times) do times[rating] = time / def.speed end
        caps.groupcaps[group] = {times = times, maxlevel = base.maxlevel, uses = 0}
    end
    drills.tools[name] = def
    core.register_tool(name, {
        description = tier == 2 and def.label .. "\n" .. S("Bioethanol powered") or def.label,
        inventory_image = "luantorio_" .. id .. ".png"
            .. (tier == 2 and "^luantorio_biofuel_drill_icon.png" or ""),
        wield_image = "luantorio_" .. id .. "_wield.png"
            .. (tier == 2 and "^luantorio_biofuel_drill_wield.png" or ""),
        wield_scale = {x = 1.27, y = 1.27, z = 0.55},
        range = drills.range,
        groups = {disable_repair = 1, not_in_creative_inventory = tier == 3 and 1 or nil},
        tool_capabilities = caps,
        after_use = function(stack) return stack end,
        on_secondary_use = open,
        on_place = function(stack, player, pointed)
            if core.is_player(player) and pointed.type == "node" and player:get_player_control().sneak then
                drills.show_maintenance(player)
                return player:get_wielded_item()
            end
            return core.item_place(stack, player, pointed)
        end,
    })
    if tier == 3 then
        luantorio.chargeable.register_item({
            name = name, capacity = def.capacity, max_input = 400,
            read = function(stack)
                local state = drills.read(stack)
                if state then return state.energy end
                if drills.is_uninitialized_electric(stack) then return 0 end
            end,
            write = function(stack, energy)
                local state = drills.read(stack)
                if not state then
                    stack = drills.initialize_empty_electric(stack)
                    if not stack then return nil end
                    state = drills.read(stack)
                end
                state.energy = energy
                return drills.write(stack, state)
            end,
        })
    end
end

local function component(id)
    return prefix .. id
end

for _, recipe in ipairs({
    {"iron", "default:steel_ingot", 240},
    {"steel", "luantorio:steel_ingot", 480},
}) do
    local head = drills.heads[recipe[1]]
    recipes.register_constructing({
        id = recipe[1] .. "_drill_head", label = head.label, input = recipe[2], input_count = 2,
        output = head.item, energy = recipe[3],
    })
end
recipes.register_assembling({
    id = "diamond_drill_head", label = drills.heads.diamond.label,
    input_a = {items = {drills.heads.steel.item}, count = 1},
    input_b = {items = {component("diamond_dust")}, count = 3},
    output = drills.heads.diamond.item, energy = 960,
})

local coil = component("induction_coil")
local craft_patterns = {
    {{"", drills.heads.iron.item, ""}, {coil, component("brass_bushing"), coil},
        {component("insulating_substrate"), component("brass_tube"), ""}},
    {{component("drill_t1"), component("steel_shaft"), component("reinforced_plate")}},
}
for tier, recipe in ipairs(craft_patterns) do
    core.register_craft({output = component("drill_t" .. tier), recipe = recipe})
end

local function craft_state(output, grid, predict)
    local tool = drills.tools[output:get_name()]
    if not tool then return nil end
    if tool.tier == 3 then return ItemStack("") end
    if tool.tier == 1 then
        return drills.write(output, drills.new_state(predict))
    end
    local previous = component("drill_t" .. (tool.tier - 1))
    for _, stack in ipairs(grid) do
        if stack:get_name() == previous then
            local state = drills.read(stack)
            if not state then break end
            state.fuel_remaining, state.biofuel, state.auto_refuel = 0,0,true
            local upgraded = ItemStack(stack)
            upgraded:set_name(output:get_name())
            return drills.write(upgraded, state)
        end
    end
    return ItemStack("")
end

core.register_craft_predict(function(output, _, grid)
    return craft_state(output, grid, true)
end)
core.register_on_craft(function(output, _, grid)
    return craft_state(output, grid, false)
end)

local materials = {}
for _, name in ipairs({
    "stone", "desert_stone", "sandstone", "desert_sandstone", "silver_sandstone",
    "dirt", "dirt_with_grass", "dirt_with_grass_footsteps", "dirt_with_dry_grass",
    "dirt_with_snow", "dirt_with_rainforest_litter", "dirt_with_coniferous_litter",
    "dry_dirt", "dry_dirt_with_dry_grass", "permafrost", "permafrost_with_stones",
    "permafrost_with_moss", "sand", "desert_sand", "silver_sand", "gravel", "clay",
    "obsidian",
}) do materials["default:" .. name] = 1 end
for _, ore in ipairs({"coal", "iron", "copper", "tin", "gold", "mese", "diamond"}) do
    materials["default:stone_with_" .. ore] = 2
end
for _, ore in ipairs({"zinc", "saltpeter", "sulfur", "lead", "silver", "molybdenite", "cobaltite", "wolframite"}) do
    materials[prefix .. "stone_with_" .. ore] = 2
end

function drills.material_cost(name, groups)
    if materials[name] == 2 then return 2 end
    if materials[name] and groups.cracky == 1 then return 3 end
    return 1
end

local function same_node(a, b)
    return a and b and a.name == b.name and a.param2 == b.param2
end

local function eye_pos(player)
    local origin = player:get_pos()
    if not origin then return end
    local height = player:get_properties().eye_height or 1.625
    return vector.offset(origin, 0, height, 0)
end

local function in_range(pos, player)
    local origin = eye_pos(player)
    if not origin then return false end
    -- Distance to the closest point of the node cube, in node units.
    local x = math.max(0, math.abs(origin.x - pos.x) - 0.5)
    local y = math.max(0, math.abs(origin.y - pos.y) - 0.5)
    local z = math.max(0, math.abs(origin.z - pos.z) - 0.5)
    return x * x + y * y + z * z <= drills.range * drills.range
end

local function dig_time_valid(params, start)
    local elapsed = (core.get_us_time() - start.time) / 1000000
    -- Allow ordinary arrival-time jitter without accepting immediate completion.
    return elapsed >= params.time - math.min(0.07, params.time * 0.24)
        and elapsed <= math.max(12, params.time + 5)
end

drills.same_node, drills.in_range, drills.dig_time_valid = same_node, in_range, dig_time_valid

local function normal_at(pos, pointed)
    if not pointed or pointed.type ~= "node" or not pointed.under or not pointed.above
        or not vector.equals(pos, pointed.under) then return nil end
    local n = vector.subtract(pointed.above, pointed.under)
    if math.abs(n.x) + math.abs(n.y) + math.abs(n.z) == 1 then return n end
end

local function notify(player, message)
    local stack = player:get_wielded_item()
    local state = drills.read(stack)
    if state then
        notices[player:get_player_name()] = {
            text = message, id = state.id, item = stack:get_name(), mode = state.mode,
            until_time = core.get_us_time() + 1800000,
        }
    end
end

function drills.status(player, state, tool)
    if not state then
        if drills.is_uninitialized_electric(player:get_wielded_item()) then
            return S("Open maintenance to install a drill head")
        end
        return S("Invalid drill state")
    end
    if state.head_remaining == 0 then return S("Worn-out drill head") end
    local notice = notices[player:get_player_name()]
    if notice and notice.id == state.id and notice.mode == state.mode and notice.item == player:get_wielded_item():get_name()
        and notice.until_time > core.get_us_time() then return notice.text end
    if tool.tier == 3 and state.energy < drills.energy_per_node then return S("Insufficient energy") end
    if tool.tier == 2 and state.biofuel < biofuel.wood and not state.auto_refuel then
        return S("Insufficient Ethanol")
    end
    if tool.tier == 1 and state.mode ~= "1x1" and state.fuel_remaining == 0
        and not drills.find_plain(player:get_inventory(), coal) then
        return S("Insufficient fuel for area mining")
    end
    return ""
end

function drills.clear_notice(player)
    notices[player:get_player_name()] = nil
end

local function current_wield(op)
    return op.player:get_wield_list() == op.list and op.player:get_wield_index() == op.index
        and op.player:get_wielded_item():equals(op.stack)
end
drills.current_wield = current_wield

local function geological_area(name, def)
    local dig = original_dig[name]
    return materials[name] and not def.preserve_metadata
        and (dig == standard_dig or (dig == default_dig and core.node_dig == standard_dig))
end

local tunnel_messages = {
    face = S("Aim at a vertical wall face"),
    stale = S("Tunnel target changed. Aim and try again."),
    protected = S("Tunnel is blocked by protected terrain"),
    unsupported = S("Tunnel is blocked by unsupported material"),
    unavailable = S("Tunnel map data is unavailable"),
    reach = S("Part of the tunnel is out of reach"),
    difficulty = S("Aim at the hardest block in the cross-section"),
    head = S("Insufficient head durability for this tunnel"),
    ethanol = S("Insufficient Ethanol or no room for an empty canister"),
    power = S("Insufficient energy for this tunnel"),
}
drills.tunnel_messages = tunnel_messages

local function block_coordinate(value)
    return math.floor((value + 0.5) / 16)
end

local function aimed_wall(player)
    local eye = eye_pos(player)
    if not eye then return nil, nil, "face" end
    local tip = vector.add(eye, vector.multiply(player:get_look_dir(), drills.range))
    -- Check the bounded ray's mapblocks before using the engine's selection boxes.
    for x = block_coordinate(math.min(eye.x, tip.x)), block_coordinate(math.max(eye.x, tip.x)) do
        for y = block_coordinate(math.min(eye.y, tip.y)), block_coordinate(math.max(eye.y, tip.y)) do
            for z = block_coordinate(math.min(eye.z, tip.z)), block_coordinate(math.max(eye.z, tip.z)) do
                local node = core.get_node_or_nil(vector.new(x * 16, y * 16, z * 16))
                if not node or node.name == "ignore" then return nil, nil, "unavailable" end
            end
        end
    end
    local pointed = core.raycast(eye, tip, false, true):next()
    if not pointed then return nil, nil, "face" end
    local normal = normal_at(pointed.under, pointed)
    if not normal or normal.y ~= 0 then return nil, nil, "face" end
    local hit = pointed.intersection_point
    if hit and (math.abs(hit.y - pointed.under.y) >= 0.5 - 1e-6
        or (normal.x == 0 and math.abs(hit.x - pointed.under.x) >= 0.5 - 1e-6)
        or (normal.z == 0 and math.abs(hit.z - pointed.under.z) >= 0.5 - 1e-6)) then
        return nil, nil, "face"
    end
    return pointed.under, normal
end

local function tunnel_candidate(pos, node, op, primary_time)
    if not node or node.name == "ignore" then return "unavailable" end
    if node.name == "air" then return "empty" end
    if not in_range(pos, op.player) then return "reach" end
    if core.is_protected(pos, op.name) then return "protected" end
    local def = core.registered_nodes[node.name]
    if not def or not def.diggable or def.can_dig or not geological_area(node.name, def)
        or not drills.is_stock_dig(node.name) or (def.liquidtype and def.liquidtype ~= "none")
        or #core.find_nodes_with_meta(pos, pos) > 0 then return "unsupported" end
    local params = core.get_dig_params(def.groups, op.capabilities, 0)
    if not params.diggable or (primary_time and params.time > primary_time + 1e-6) then return "difficulty" end
    return "eligible", drills.material_cost(node.name, def.groups), params
end

local function tunnel_preflight(pos, normal, op, state, tier)
    local plan = {normal = normal, cells = {}, count = 0, head = 0, power = 0}
    for i, target in ipairs(drills.pattern(pos, normal, nil, state.mode, tier)) do
        local node = core.get_node_or_nil(target)
        local status, cost, params = tunnel_candidate(target, node, op, plan.primary and plan.primary.time)
        plan.cells[i] = {pos = target, node = node, status = status, cost = cost}
        if status == "eligible" then
            if i == 1 then plan.primary = params end
            plan.count = plan.count + 1
            plan.head = plan.head + cost
        elseif status ~= "empty" then
            plan.reason = plan.reason or status
        end
    end
    plan.power = plan.count * (tier == 2 and biofuel.wood or drills.energy_per_node)
    if not plan.reason then
        if not plan.primary then plan.reason = "stale"
        elseif state.head_remaining < plan.head then plan.reason = "head"
        elseif tier == 2 and not biofuel.can_supply(op.inv, state, plan.power) then plan.reason = "ethanol"
        elseif tier == 3 and state.energy < plan.power then plan.reason = "power" end
    end
    return plan
end

local function context(player, stack)
    return {
        player = player, name = player:get_player_name(), inv = player:get_inventory(), stack = stack,
        list = player:get_wield_list(), index = player:get_wield_index(), capabilities = stack:get_tool_capabilities(),
    }
end

function drills.tunnel_preview(player, stack, state, tool)
    local mode = state and drills.modes[state.mode]
    if not mode or not mode.tunnel or player:get_hp() <= 0
        or not core.check_player_privs(player:get_player_name(), "interact") then return end
    local pos, normal, reason = aimed_wall(player)
    if not pos then return nil, reason end
    return tunnel_preflight(pos, normal, context(player, stack), state, tool.tier)
end

local function capture(pos, node, player, pointed, stack)
    local name = player:get_player_name()
    if operations[name] then return end
    starts[name] = nil
    local state, tool = drills.read(stack)
    if not state or not in_range(pos, player) then return end
    local start = {
        pos = vector.copy(pos), node = {name = node.name, param2 = node.param2},
        normal = normal_at(pos, pointed), stack = stack, index = player:get_wield_index(),
        list = player:get_wield_list(), time = core.get_us_time(),
    }
    if drills.modes[state.mode].tunnel then
        local plan, reason = drills.tunnel_preview(player, stack, state, tool)
        -- The supplied native face must agree with the server's view at the start.
        if not start.normal or start.normal.y ~= 0 then reason = "face"
        elseif plan and (not vector.equals(plan.cells[1].pos, pos)
                or not same_node(plan.cells[1].node, node)
                or not vector.equals(plan.normal, start.normal)) then reason = "stale" end
        start.tunnel = plan
        start.blocked = reason or (plan and plan.reason) or (not plan and "face")
        if start.blocked then notify(player, tunnel_messages[start.blocked]) end
    end
    starts[name] = start
end

local function eligible(pos, node, op, extra)
    local def = node and core.registered_nodes[node.name]
    if not def or node.name == "air" or node.name == "ignore" or not def.diggable
        or not in_range(pos, op.player) or original_dig[node.name] == nil then return nil end
    if extra and not geological_area(node.name, def) then return nil end
    local params = core.get_dig_params(def.groups, op.capabilities, 0)
    if not params.diggable or (extra and params.time > op.primary_time + 1e-6) then return nil end
    if core.is_protected(pos, op.name) then
        if not extra then core.record_protection_violation(pos, op.name) end
        return nil
    end
    if def.can_dig and not def.can_dig(vector.copy(pos), op.player) then return nil end
    if not current_wield(op) or not same_node(node, core.get_node_or_nil(pos)) then return nil end
    return params, drills.material_cost(node.name, def.groups)
end

-- Some after_dig handlers install a replacement node. Record the engine's
-- success notification in addition to checking the final map state.
core.register_on_dignode(function(pos, node, player)
    if not core.is_player(player) then return end
    local op = operations[player:get_player_name()]
    if op and op.target and vector.equals(op.target, pos) and same_node(op.target_node, node) then
        op.dug = true
    end
end)

local function restore_reserved_slots(op, before, charged, fuel, list, index)
    local inv = op.inv
    local changes = {{list = list, index = index, before = charged, after = before}}
    local restore_fuel = fuel and inv:get_stack("main", fuel.index):equals(fuel.after)
    if restore_fuel then
        changes[2] = {list = "main", index = fuel.index, before = fuel.after, after = fuel.before}
    end
    if drills.commit_slots(inv, changes) then
        if fuel and not restore_fuel then
            local leftover = inv:add_item("main", coal)
            if not leftover:is_empty() then core.item_drop(leftover, op.player, op.player:get_pos()) end
        end
        op.stack = before
    end
end

function drills.restore_failed_dig(op, before, charged, fuel, unique)
    local found_list, found_index
    for list, stacks in pairs(op.inv:get_lists()) do
        for index, stack in ipairs(stacks) do
            if stack:equals(charged) then
                if not unique then return restore_reserved_slots(op, before, charged, fuel, list, index) end
                if found_list then return end
                found_list, found_index = list, index
            end
        end
    end
    if found_list then restore_reserved_slots(op, before, charged, fuel, found_list, found_index) end
end

local function excavate(pos, node, op, extra, cost)
    local before = op.stack
    local state, tool = drills.read(before)
    if state.head_remaining < cost then
        notify(op.player, state.head_remaining == 0 and S("Worn-out drill head") or S("Insufficient head durability"))
        return false
    end
    local fuel
    if tool.tier == 2 then
        local reason
        state, reason = biofuel.ensure_for_cut(op,state,biofuel.wood,drills.read,drills.write)
        if not state then
            notify(op.player,reason or S("Insufficient Ethanol"))
            return false
        end
        before = op.stack
        state.biofuel = state.biofuel - biofuel.wood
    elseif tool.tier == 3 then
        if state.energy < drills.energy_per_node then
            notify(op.player, S("Insufficient energy"))
            return false
        end
        state.energy = state.energy - drills.energy_per_node
    elseif extra then
        if state.fuel_remaining == 0 then
            local index = drills.find_plain(op.inv, coal)
            if not index then
                notify(op.player, S("Insufficient fuel for area mining"))
                return false
            end
            local stack = op.inv:get_stack("main", index)
            local after = ItemStack(stack)
            after:take_item(1)
            fuel = {list = "main", index = index, before = stack, after = after}
            state.fuel_remaining = drills.fuel_per_coal
        end
        state.fuel_remaining = state.fuel_remaining - 1
    end
    state.head_remaining = state.head_remaining - cost
    local charged = drills.write(before, state)
    local changes = {{list = op.list, index = op.index, before = before, after = charged}}
    if fuel then changes[2] = fuel end
    if not drills.commit_slots(op.inv, changes) then return false end
    op.stack, op.target, op.target_node, op.dug = charged, vector.copy(pos), node, false
    local ok, result = pcall(original_dig[node.name], vector.copy(pos), table.copy(node), op.player)
    op.target = nil
    local current = core.get_node_or_nil(pos)
    local dug = op.dug or (current and current.name ~= node.name and current.name ~= "ignore"
        and (not ok or result ~= false))
    if not dug then drills.restore_failed_dig(op, before, charged, fuel) end
    if not ok then core.log("error", "[Luantorio] Node digging callback failed: " .. tostring(result)) end
    return dug, ok
end

local function unchanged_cells(cells, first)
    for i = first, #cells do
        local cell = cells[i]
        if not same_node(cell.node, core.get_node_or_nil(cell.pos)) then return false end
    end
    return true
end

local function mine_tunnel(pos, op, start, state, tier)
    if start.blocked then
        notify(op.player, tunnel_messages[start.blocked])
        return false
    end
    local aimed, normal, reason = aimed_wall(op.player)
    if not aimed or not vector.equals(aimed, pos) or not vector.equals(start.normal, normal) then
        notify(op.player, tunnel_messages[reason or "stale"])
        return false
    end
    if not unchanged_cells(start.tunnel.cells, 1) then
        notify(op.player, tunnel_messages.stale)
        return false
    end
    local plan = tunnel_preflight(pos, normal, op, state, tier)
    if plan.reason then
        notify(op.player, tunnel_messages[plan.reason])
        return false
    end
    if not dig_time_valid(plan.primary, start) then
        notify(op.player, tunnel_messages.stale)
        return false
    end

    drills.clear_notice(op.player)
    for i, cell in ipairs(plan.cells) do
        if core.get_player_by_name(op.name) ~= op.player or op.player:get_hp() <= 0 or not current_wield(op)
            or not core.check_player_privs(op.name, "interact") then break end
        if not unchanged_cells(plan.cells, i) then
            notify(op.player, tunnel_messages.stale)
            break
        end
        if cell.status == "eligible" then
            local status, cost = tunnel_candidate(cell.pos, cell.node, op, plan.primary.time)
            if status ~= "eligible" or cost ~= cell.cost or not current_wield(op)
                or not same_node(cell.node, core.get_node_or_nil(cell.pos)) then
                notify(op.player, tunnel_messages[status ~= "eligible" and status or "stale"])
                break
            end
            local dug, callback_ok = excavate(cell.pos, cell.node, op, i ~= 1, cost)
            if not dug then break end
            op.succeeded = true
            if not callback_ok then break end
        end
    end
    return op.succeeded == true
end

local function mine(pos, node, op, start)
    local state, tool = drills.read(op.stack)
    if drills.modes[state.mode].tunnel then return mine_tunnel(pos, op, start, state, tool.tier) end
    local params, cost = eligible(pos, node, op, false)
    if not params then return false end
    if not dig_time_valid(params, start) then return false end
    local direction = core.yaw_to_dir(op.player:get_look_horizontal())
    local area = geological_area(node.name, core.registered_nodes[node.name])
    local candidates = drills.pattern(pos, area and start.normal, direction, state.mode)
    drills.clear_notice(op.player)
    if not excavate(pos, node, op, false, cost) then return false end
    op.succeeded = true
    op.primary_time = params.time
    for i = 2, #candidates do
        if not current_wield(op) then break end
        local target = candidates[i]
        local neighbor = core.get_node_or_nil(target)
        local _, extra_cost = eligible(target, neighbor, op, true)
        if extra_cost then excavate(target, neighbor, op, true, extra_cost) end
    end
    return true
end

local function on_drill_dig(pos, node, player, stack)
    local name = player:get_player_name()
    local start = starts[name]
    starts[name] = nil
    local state = drills.read(stack)
    if not start or not vector.equals(start.pos, pos) or not same_node(start.node, node)
        or not start.stack:equals(stack) or not state or not core.check_player_privs(name, "interact") then
        if state and drills.modes[state.mode].tunnel then notify(player, tunnel_messages.stale) end
        return false
    end
    local op = context(player, stack)
    op.list, op.index = start.list, start.index
    operations[name] = op
    local ok, dug = pcall(mine, pos, node, op, start)
    operations[name] = nil
    if not ok then core.log("error", "[Luantorio] Drill operation failed: " .. tostring(dug)) end
    if op.succeeded then
        local sound = drills.tools[stack:get_name()].tier == 2 and "luantorio_drill_biofuel" or "luantorio_drill_work"
        core.sound_play(sound,{pos=pos,gain=.35,max_hear_distance=15},true)
    end
    return ok and dug
end

local stock_wrappers = {}
function drills.is_stock_dig(name)
    local wrapper = stock_wrappers[name]
    return wrapper ~= nil and core.registered_nodes[name].on_dig == wrapper
end

core.register_on_mods_loaded(function()
    local saw = luantorio.chainsaws
    for name, def in pairs(core.registered_nodes) do
        local punch, dig = def.on_punch, def.on_dig
        local can_dig = def.can_dig
        original_dig[name] = dig
        if saw and dig then
            saw.register_digger(name, dig, dig == standard_dig or dig == default_dig and core.node_dig == standard_dig)
        end
        if dig then
            local overrides = {
                on_punch = function(pos, node, player, pointed)
                    if core.is_player(player) then
                        local stack = player:get_wielded_item()
                        if drills.tools[stack:get_name()] then
                            capture(pos, node, player, pointed, stack)
                        end
                    end
                    if punch then return punch(pos, node, player, pointed) end
                end,
                on_dig = function(pos, node, player)
                    if core.is_player(player) then
                        local player_name = player:get_player_name()
                        if operations[player_name] or saw and saw.is_digging(player_name) then return false end
                        local stack = player:get_wielded_item()
                        if drills.tools[stack:get_name()] then return on_drill_dig(pos, node, player, stack) end
                        if saw and saw.tools[stack:get_name()] then return false end
                    end
                    return dig(pos, node, player)
                end,
            }
            if can_dig then
                overrides.can_dig = function(pos, player)
                    local op = core.is_player(player) and operations[player:get_player_name()]
                    if op and op.target and op.target_node.name == name and vector.equals(op.target, pos) then
                        -- The original predicate already approved this exact target before the debit.
                        return current_wield(op)
                    end
                    if saw and core.is_player(player) then
                        local approved = saw.reserved_permission(pos, name, player)
                        if approved ~= nil then return approved end
                    end
                    return can_dig(pos, player)
                end
            end
            if dig == standard_dig or (dig == default_dig and core.node_dig == standard_dig) then
                stock_wrappers[name] = overrides.on_dig
            end
            core.override_item(name, overrides)
        end
    end
end)

local function touches(session, action, info)
    if action == "move" then
        return (session.list == info.from_list and session.index == info.from_index)
            or (session.list == info.to_list and session.index == info.to_index)
    end
    return session.list == info.listname and session.index == info.index
end
drills.touches_slot = touches

core.register_on_player_inventory_action(function(player, action, _, info)
    local name = player:get_player_name()
    if starts[name] and touches(starts[name], action, info) then starts[name] = nil end
end)

core.register_on_leaveplayer(function(player)
    local name = player:get_player_name()
    starts[name], operations[name], notices[name] = nil, nil, nil
end)
