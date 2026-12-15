local S = core.get_translator("luantorio")
local drills, trees = luantorio.drills, luantorio.trees
local axe = core.registered_tools["default:axe_diamond"]
if not axe or not drills.in_range then return end

local saw = {tools = {}, modes = {single = S("Single Block"), whole_tree = S("Whole Tree")}}
luantorio.chainsaws = saw
local prefix, coal = "luantorio:", "default:coal_lump"
local store = core.get_mod_storage()
local starts, operations, notices, diggers = {}, {}, {}, {}
local biofuel = luantorio.tool_fuel
local fuels = {wood = 10, foliage = 1, coal = 400}
local electric = {wood = 20, foliage = 2}
local caps = {0, 0, 16000}
local speeds = {1, 1.5, 2}
local labels = {S("Chainsaw T1"), S("Chainsaw T2"), S("Chainsaw T3")}
local timing_key = "chainsaw_cut_timing"

local function without_cut_timing(stack)
    if not stack:get_meta():contains(timing_key) then return stack end
    local normal = ItemStack(stack)
    local meta = normal:get_meta()
    meta:set_string(timing_key, "")
    meta:set_tool_capabilities(nil)
    return normal
end

local function valid_number(n, maximum)
    return type(n) == "number" and n >= 0 and n <= maximum and n % 1 == 0
end

local function valid(tool, state, legacy)
    return type(state.id) == "string" and state.id:match("^[1-9]%d*$") and #state.id <= 15
        and saw.modes[state.mode] and valid_number(state.energy, legacy and 8000 or tool.capacity)
        and valid_number(state.fuel, tool.tier == 1 and fuels.coal or 0)
        and (tool.tier ~= 2 or legacy or (valid_number(state.biofuel,biofuel.capacity)
            and type(state.auto_refuel) == "boolean"))
end

function saw.read(stack)
    local tool = saw.tools[stack:get_name()]
    if not tool or stack:get_count() ~= 1 or stack:get_wear() ~= 0 then return end
    local meta = stack:get_meta()
    local version = meta:get_string("chainsaw_version")
    if version ~= "1" and (version ~= "2" or tool.tier ~= 2) then return end
    local legacy = version == "1" and tool.tier == 2
    local auto = meta:get_string("chainsaw_auto_refuel")
    if version == "2" and auto ~= "0" and auto ~= "1" then return end
    local state = {
        id = meta:get_string("chainsaw_id"), mode = meta:get_string("chainsaw_mode"),
        energy = tonumber(meta:get_string("chainsaw_energy")), fuel = tonumber(meta:get_string("chainsaw_fuel")),
        biofuel = tonumber(meta:get_string("chainsaw_ethanol")), auto_refuel = auto == "1",
    }
    if not valid(tool,state,legacy) then return end
    if legacy then state.energy,state.biofuel,state.auto_refuel,state.legacy = 0,0,true,true end
    return state,tool
end

function saw.write(stack, state)
    local tool = saw.tools[stack:get_name()]
    if not tool or stack:get_count() ~= 1 or stack:get_wear() ~= 0 or not valid(tool, state) then return end
    local updated = without_cut_timing(ItemStack(stack))
    local meta = updated:get_meta()
    meta:set_string("chainsaw_version",tool.tier == 2 and "2" or "1")
    meta:set_string("chainsaw_id", state.id)
    meta:set_string("chainsaw_mode", state.mode)
    meta:set_int("chainsaw_energy", state.energy)
    meta:set_int("chainsaw_fuel", state.fuel)
    if tool.tier == 2 then
        meta:set_int("chainsaw_ethanol",state.biofuel)
        meta:set_int("chainsaw_auto_refuel",state.auto_refuel and 1 or 0)
    end
    return updated
end

local function new_state(predict)
    local serial = (tonumber(store:get_string("chainsaw_last_id")) or 0) + 1
    local id = ("%.0f"):format(serial)
    if not predict then store:set_string("chainsaw_last_id", id) end
    return {id = id, mode = "whole_tree", energy = 0, fuel = 0, biofuel = 0, auto_refuel = true}
end

local function bare(stack)
    return saw.tools[stack:get_name()] and stack:get_count() == 1 and luantorio.storage.is_plain_stack(stack)
end

function saw.ensure_wield(player, stack)
    local state = saw.read(stack)
    local updated = bare(stack) and saw.write(stack,new_state(false))
        or state and state.legacy and saw.write(stack,state) or without_cut_timing(stack)
    if not updated:equals(stack) and drills.commit_slots(player:get_inventory(), {{
        list = player:get_wield_list(), index = player:get_wield_index(), before = stack, after = updated,
    }}) then return updated end
    return stack
end

local function open(stack, player, pointed)
    if core.is_player(player) and pointed and pointed.type == "nothing" then
        saw.open(player)
        return player:get_wielded_item()
    end
    return stack
end

local reference = axe.tool_capabilities
for tier, capacity in ipairs(caps) do
    local name = prefix .. "chainsaw_t" .. tier
    local speed = speeds[tier]
    saw.tools[name] = {tier = tier, label = labels[tier], speed = speed, capacity = capacity}
    local times = {}
    for rating, duration in pairs(reference.groupcaps.choppy.times) do times[rating] = duration / speed end
    core.register_tool(name, {
        description = tier == 2 and labels[tier] .. "\n" .. S("Bioethanol powered") or labels[tier], inventory_image = "luantorio_chainsaw_t" .. tier .. ".png"
            .. (tier == 2 and "^luantorio_biofuel_chainsaw.png" or ""),
        range = drills.range, stack_max = 1, groups = {disable_repair = 1, not_in_creative_inventory = tier == 3 and 1 or nil},
        tool_capabilities = {
            full_punch_interval = reference.full_punch_interval, max_drop_level = reference.max_drop_level,
            groupcaps = {choppy = {times = times, maxlevel = reference.groupcaps.choppy.maxlevel, uses = 0}},
            damage_groups = {}, punch_attack_uses = 0,
        },
        after_use = function(stack, player)
            -- A drop callback can change the wield slot before the engine applies wear.
            return core.is_player(player) and player:get_wielded_item() or stack
        end,
        on_use = function(_, player, pointed)
            saw.use(player, pointed)
        end,
        on_drop = function(stack, player, pos)
            return core.item_drop(without_cut_timing(stack), player, pos)
        end,
        on_secondary_use = open,
        on_place = function(stack, player, pointed)
            if core.is_player(player) and pointed.type == "node" and player:get_player_control().sneak then
                saw.open(player)
                return player:get_wielded_item()
            end
            return core.item_place(stack, player, pointed)
        end,
    })
    if tier == 3 then
        luantorio.chargeable.register_item({
            name = name, capacity = capacity, max_input = 400,
            read = function(stack)
                local state = saw.read(stack)
                if state then return state.energy end
                if bare(stack) then return 0 end
            end,
            write = function(stack, amount)
                local state = saw.read(stack)
                if not state and bare(stack) then state = new_state(false) end
                if not state then return end
                state.energy = amount
                return saw.write(stack, state)
            end,
        })
    end
end

local function item(id) return prefix .. id end
local plate = item("iron_plate")
for tier, recipe in ipairs({
    {{plate, item("saw_chain"), plate}, {item("iron_gear"), item("bronze_bushing"), item("induction_coil")},
        {"", item("insulating_substrate"), ""}},
    {{item("chainsaw_t1"), item("steel_shaft"), item("reinforced_plate")}},
}) do
    core.register_craft({output = item("chainsaw_t" .. tier), recipe = recipe})
end

local function craft_state(output, grid, predict)
    local tool = saw.tools[output:get_name()]
    if not tool then return end
    if tool.tier == 3 then return ItemStack("") end
    if tool.tier == 1 then return saw.write(output, new_state(predict)) end
    local source, previous = nil, item("chainsaw_t" .. (tool.tier - 1))
    for _, stack in ipairs(grid) do
        if stack:get_name() == previous then
            if source then return ItemStack("") end
            source = stack
        end
    end
    local state = source and saw.read(source)
    if not state then return ItemStack("") end
    state.fuel,state.biofuel,state.auto_refuel = 0,0,true
    local result = ItemStack(source)
    result:set_name(output:get_name())
    return saw.write(result, state) or ItemStack("")
end

core.register_craft_predict(function(output, _, grid) return craft_state(output, grid, true) end)
core.register_on_craft(function(output, _, grid) return craft_state(output, grid, false) end)

local messages = {
    fuel = S("Insufficient fuel"), energy = S("Insufficient energy"), ethanol = S("Insufficient Ethanol"),
    invalid_root = S("Target the base of the trunk"),
    ambiguous_trunk = S("Ambiguous tree structure"),
    unsupported_species = S("Unsupported tree"),
    protected = S("Protected tree member"),
    unloaded = S("Tree is not fully loaded"),
    limit_exceeded = S("Tree exceeds harvesting limits"),
    interrupted = S("Harvest interrupted"),
    invalid_tool = S("Invalid chainsaw state"),
}

local function notify(player, reason, fallback)
    local name = player:get_player_name()
    local now = core.get_us_time()
    local message = messages[reason] or messages.interrupted
    if fallback then message = message .. ". " .. S("Select Single Block to cut just one node.") end
    local old = notices[name]
    if not old or old.message ~= message or old.until_time <= now then core.chat_send_player(name, message) end
    notices[name] = {message = message, until_time = now + 2500000}
end

function saw.status(player, state, tool)
    if not state then
        if bare(player:get_wielded_item()) then return S("Open chainsaw controls") end
        return messages.invalid_tool
    end
    local start = starts[player:get_player_name()]
    if start then
        local fraction = (core.get_us_time() - start.time) / start.duration_us
        return S("Cutting: @1%", math.floor(math.min(1, fraction) * 100))
    end
    local notice = notices[player:get_player_name()]
    if notice and notice.until_time > core.get_us_time() then return notice.message end
    if tool.tier == 3 and state.energy < electric.wood then return messages.energy end
    if tool.tier == 2 and state.biofuel < biofuel.wood and not state.auto_refuel then return S("Insufficient Ethanol") end
    return ""
end

function saw.resource_line(state, tool)
    if tool.tier == 1 then return S("Coal reserve: @1/@2", state.fuel, fuels.coal) end
    if tool.tier == 2 then return biofuel.line(state) end
    return S("Battery: @1/@2 FE", state.energy, tool.capacity)
end

function saw.cost_lines(state, tool, inv)
    if tool.tier == 1 then
        local _, stocked = drills.find_plain(inv, coal)
        return S("Primary cut: free · Additional wood: @1 fuel · Foliage: @2 fuel", fuels.wood, fuels.foliage),
            S("Additional wood: @1 blocks including @2 Coal Lumps", math.floor((state.fuel + stocked * fuels.coal) / fuels.wood), stocked)
    end
    if tool.tier == 2 then
        return S("Wood: @1 units · Foliage: @2 unit",biofuel.wood,biofuel.foliage),
            S("Ethanol Canisters: @1",biofuel.stock(inv))
    end
    return S("Primary and additional wood: @1 FE · Foliage: @2 FE", electric.wood, electric.foliage),
        S("Remaining wood cuts: @1", math.floor(state.energy / electric.wood))
end

function saw.register_digger(name, dig, standard)
    diggers[name] = {dig = dig, standard = standard}
end

function saw.is_digging(name)
    return operations[name] and operations[name].target ~= nil
end

function saw.reserved_permission(pos, node_name, player)
    local op = operations[player:get_player_name()]
    if op and op.target and op.target.name == node_name and vector.equals(pos, op.target.pos) then
        return drills.current_wield(op)
    end
end

local function active(op)
    return operations[op.name] == op and core.get_player_by_name(op.name) == op.player
        and not op.cancelled and op.player:get_hp() > 0 and core.check_player_privs(op.name, "interact")
        and drills.current_wield(op)
end

local function supports(record, leaf, capabilities)
    local handler, def = diggers[record.name], core.registered_nodes[record.name]
    if not handler or not def or (not handler.standard and (leaf or not trees.custom_log_dig(record.name))) then return false end
    return leaf or core.get_dig_params(def.groups, capabilities, 0).diggable
end

local drop_cut, quiet_cut
core.register_on_mods_loaded(function()
    -- Standard digging announces the node's break sound to nearby players.
    local play_sound = core.sound_play
    core.sound_play = function(spec, parameters, ephemeral)
        local cut = quiet_cut
        if cut and cut.sound and spec == cut.sound and parameters and parameters.exclude_player == cut.name
            and parameters.pos and vector.equals(parameters.pos, cut.pos) then return end
        return play_sound(spec, parameters, ephemeral)
    end
    -- Hold standard Whole Tree drops until removal is verified, using the engine's single drop roll.
    local original = core.handle_node_drops
    core.handle_node_drops = function(pos, drops, player)
        local context = drop_cut
        if not context or player ~= context.player or not vector.equals(pos, context.pos) then
            return original(pos, drops, player)
        end
        if context.drops then return end
        context.drops = {}
        local has_foliage = false
        for _, entry in ipairs(drops) do
            local stack = ItemStack(entry)
            if stack:get_name() == context.foliage then has_foliage = true end
            context.drops[#context.drops + 1] = stack
        end
        if context.foliage and not has_foliage then
            context.drops[#context.drops + 1] = ItemStack(context.foliage)
        end
    end
end)

local function deliver(op, drops)
    for _, stack in ipairs(drops) do
        local left = op.inv:add_item("main", stack)
        if not left:is_empty() then
            local count = left:get_count()
            left:set_count(1)
            local key = left:to_string()
            local slot = op.overflow[key]
            if not slot then
                slot = {stack = left, count = 0}
                op.overflow[key] = slot
            end
            slot.count = slot.count + count
        end
    end
end

local function release_drops(op)
    for _, slot in pairs(op.overflow) do
        local max = slot.stack:get_stack_max()
        while slot.count > 0 do
            local count = math.min(slot.count, max)
            slot.stack:set_count(count)
            core.add_item(op.drop_pos, slot.stack)
            slot.count = slot.count - count
        end
    end
end

core.register_on_dignode(function(pos, node, player)
    local op = core.is_player(player) and operations[player:get_player_name()]
    if op and op.target and vector.equals(op.target.pos, pos) and drills.same_node(op.target, node) then op.dug = true end
end)

local function reserve(op, leaf, primary)
    local before = op.stack
    local state, tool = saw.read(before)
    if not state then return end
    local fuel
    if tool.tier == 2 then
        local cost = leaf and biofuel.foliage or biofuel.wood
        local reason
        state, reason = biofuel.ensure_for_cut(op,state,cost,saw.read,saw.write)
        if not state then notify(op.player,"ethanol"); return end
        before = op.stack
        state.biofuel = state.biofuel - cost
    elseif tool.tier == 3 then
        local cost = leaf and electric.foliage or electric.wood
        if state.energy < cost then return end
        state.energy = state.energy - cost
    elseif not primary then
        local cost = leaf and fuels.foliage or fuels.wood
        if state.fuel < cost then
            local index = drills.find_plain(op.inv, coal)
            if not index then return end
            local source = op.inv:get_stack("main", index)
            local remainder = ItemStack(source)
            remainder:take_item(1)
            fuel = {list = "main", index = index, before = source, after = remainder}
            state.fuel = state.fuel + fuels.coal
        end
        state.fuel = state.fuel - cost
    end
    local charged = saw.write(before, state)
    if not charged then return end
    local changes = {{list = op.list, index = op.index, before = before, after = charged}}
    if fuel then changes[2] = fuel end
    if (fuel or not charged:equals(before)) and not drills.commit_slots(op.inv, changes) then return end
    op.stack = charged
    return before, fuel
end

local function cut(op, record, leaf, primary, whole)
    local node = core.get_node_or_nil(record.pos)
    if not active(op) or not drills.same_node(record, node) then return false end
    local before, fuel = reserve(op, leaf, primary)
    if not before then return false end
    local charged = op.stack
    op.target, op.dug = record, false
    local handler = diggers[node.name]
    local context, previous_drop, previous_sound = nil, drop_cut, quiet_cut
    if whole and handler.standard then
        context = {pos = record.pos, player = op.player, foliage = leaf and record.name or nil}
        drop_cut = context
    end
    local sounds = core.registered_nodes[node.name].sounds
    quiet_cut = {pos = record.pos, name = op.name, sound = sounds and sounds.dug}
    local ok, response = pcall(handler.dig, vector.copy(record.pos), table.copy(node), op.player)
    if context then drop_cut = previous_drop end
    quiet_cut = previous_sound
    op.target = nil
    local current = core.get_node_or_nil(record.pos)
    local removed = current and current.name ~= "ignore" and current.name ~= node.name
    local dug = op.dug or removed and response ~= false
    if dug and context and context.drops then deliver(op, context.drops) end
    if not dug and current and current.name ~= "ignore" and drills.same_node(node, current) and not charged:equals(before) then
        drills.restore_failed_dig(op, before, charged, fuel, true)
    end
    if not ok then core.log("error", "[Luantorio] Chainsaw digging callback failed: " .. tostring(response)) end
    return dug == true, ok and response ~= false
end

local function cut_remaining(op, records, first, leaf)
    for i = first, #records do
        local record = records[i]
        if not active(op) then return false end
        local okay, _, called = trees.check_member(record, op.player)
        if not okay or not supports(record, leaf, op.capabilities)
            or (called and not trees.check_member(record, op.player, true)) then return false end
        local dug, safe = cut(op, record, leaf, false, true)
        if not dug or not safe then return false end
    end
    return true
end

local function plan_harvest(pos, op, state, tool)
    if state.mode == "single" then return nil, true end
    local plan = trees.detect_tree(pos)
    if plan.status == "not_tree" or plan.status == "player_placed" then return nil, true end
    if plan.status == "invalid_root" or plan.status == "unsupported_species" or plan.status == "ambiguous_trunk" then
        notify(op.player, plan.status)
        return nil, true
    end
    if plan.status ~= "valid" then notify(op.player, plan.status, true); return nil, false end
    local ok, reason = trees.validate_plan(plan, op.player, function(record, leaf)
        return supports(record, leaf, op.capabilities)
    end)
    if not ok then notify(op.player, reason, true); return nil, false end
    if tool.tier == 1 then
        local _, count = drills.find_plain(op.inv, coal)
        local available = state.fuel + count * fuels.coal
        if available == 0 then notify(op.player, "fuel"); return nil, true end
        if available < (#plan.logs - 1) * fuels.wood + #plan.leaves * fuels.foliage then
            notify(op.player, "fuel", true)
            return nil, false
        end
    elseif tool.tier == 2 then
        local needed = #plan.logs * biofuel.wood + #plan.leaves * biofuel.foliage
        if not biofuel.can_supply(op.inv,state,needed) then
            notify(op.player,"ethanol",true)
            return nil,false
        end
        op.biofuel_required = needed
    elseif state.energy < #plan.logs * electric.wood + #plan.leaves * electric.foliage then
        notify(op.player, "energy", true)
        return nil, false
    end
    return plan, true
end

local function clear_start(name)
    local start = starts[name]
    starts[name] = nil
    if start and start.sound then core.sound_stop(start.sound) end
    return start
end

local function aimed_at(player, pos)
    local position = player:get_pos()
    if not position then return false end
    local eye = vector.offset(position, 0, player:get_properties().eye_height or 1.625, 0)
    local target = vector.add(eye, vector.multiply(player:get_look_dir(), drills.range))
    local pointed = core.raycast(eye, target, false, false):next()
    return pointed and vector.equals(pointed.under, pos)
end

local finish_cut
local function watch_cut(start)
    if starts[start.name] ~= start then return end
    local player = start.player
    if core.get_player_by_name(start.name) ~= player or player:get_hp() <= 0
        or not player:get_player_control().dig or not drills.current_wield(start)
        or not drills.same_node(start.node, core.get_node_or_nil(start.pos))
        or not drills.in_range(start.pos, player) or not aimed_at(player, start.pos) then
        clear_start(start.name)
        return
    end
    local remaining = (start.time + start.duration_us - core.get_us_time()) / 1000000
    if remaining <= 0 then return finish_cut(start) end
    core.after(math.min(0.1, remaining), watch_cut, start)
end

function saw.use(player, pointed)
    if not core.is_player(player) or not pointed or pointed.type ~= "node" or not pointed.under then return end
    local name, pos = player:get_player_name(), pointed.under
    if operations[name] then return end
    clear_start(name)
    if player:get_hp() <= 0 or not core.check_player_privs(name, "interact") or not drills.in_range(pos, player)
        or not aimed_at(player, pos) then return end
    local node = core.get_node_or_nil(pos)
    local def = node and core.registered_nodes[node.name]
    if not def or not def.diggable or not diggers[node.name] then return end
    local stack = saw.ensure_wield(player, player:get_wielded_item())
    local state, tool = saw.read(stack)
    if not state then return end
    if core.is_protected(pos, name) then
        core.record_protection_violation(pos, name)
        return
    end
    if def.can_dig and not def.can_dig(vector.copy(pos), player) then return end
    if tool.tier == 3 and state.energy < electric.wood then notify(player,"energy"); return end

    local start = {
        name = name, player = player, inv = player:get_inventory(), stack = stack,
        pos = vector.copy(pos), node = {name = node.name, param2 = node.param2},
        list = player:get_wield_list(), index = player:get_wield_index(), time = core.get_us_time(),
        capabilities = stack:get_tool_capabilities(), overflow = {}, drop_pos = vector.copy(player:get_pos()),
    }
    local params = core.get_dig_params(def.groups, start.capabilities, 0)
    if not params.diggable then return end
    notices[name] = nil
    local plan, permitted = plan_harvest(pos, start, state, tool)
    if not permitted or not drills.current_wield(start) then return end
    if tool.tier == 2 and not plan and not biofuel.can_supply(start.inv,state,biofuel.wood) then
        notify(player,"ethanol")
        return
    end
    local duration = params.time
    if plan then duration = duration + (0.20 * (#plan.logs - 1) + 0.025 * #plan.leaves) / tool.speed end
    start.plan, start.duration_us = plan, math.max(1, duration * 1000000)
    starts[name] = start
    if def.on_punch then def.on_punch(vector.copy(pos), table.copy(node), player, pointed) end
    if starts[name] ~= start then return end
    local sound = tool.tier == 2 and "luantorio_chainsaw_biofuel" or "luantorio_chainsaw_work"
    start.sound = core.sound_play(sound, {pos = pos, gain = 0.4, max_hear_distance = 15, loop = true})
    core.after(math.min(0.1, duration), watch_cut, start)
end

local function same_members(before, after)
    if #before ~= #after then return false end
    for i, record in ipairs(before) do
        if not drills.same_node(record, after[i]) or not vector.equals(record.pos, after[i].pos) then return false end
    end
    return true
end

local function primary(op, pos, node)
    local state, tool = saw.read(op.stack)
    local def = core.registered_nodes[node.name]
    if not state or not def or not def.diggable or not active(op) or not drills.in_range(pos, op.player)
        or not diggers[node.name] or not drills.same_node(node, core.get_node_or_nil(pos)) then return false end
    if core.is_protected(pos, op.name) then core.record_protection_violation(pos, op.name); return false end
    if def.can_dig and not def.can_dig(vector.copy(pos), op.player) then return false end
    if tool.tier == 3 and state.energy < electric.wood then notify(op.player,"energy"); return false end

    local plan = op.plan
    if plan then
        local current, permitted = plan_harvest(pos, op, state, tool)
        if not permitted then return false end
        if not current or not same_members(plan.logs, current.logs) or not same_members(plan.leaves, current.leaves) then
            notify(op.player, "interrupted")
            return false
        end
    end
    local dug, safe = cut(op, {pos = pos, name = node.name, param2 = node.param2}, false, true, plan ~= nil)
    if dug and plan and (not safe or not cut_remaining(op, plan.leaves, 1, true)
        or not cut_remaining(op, plan.logs, 2, false)) then
        notify(op.player, "interrupted")
    end
    return dug
end

finish_cut = function(op)
    clear_start(op.name)
    operations[op.name] = op
    local ok, dug = pcall(primary, op, op.pos, op.node)
    operations[op.name] = nil
    release_drops(op)
    if not ok then core.log("error", "[Luantorio] Chainsaw operation failed: " .. tostring(dug)) end
    return ok and dug
end

function saw.cancel(player)
    local name = player:get_player_name()
    clear_start(name)
    if operations[name] then operations[name].cancelled = true end
end

core.register_on_player_inventory_action(function(player, action, _, info)
    local name = player:get_player_name()
    local op = operations[name] or starts[name]
    if op and drills.touches_slot(op, action, info) then saw.cancel(player) end
end)

core.register_on_leaveplayer(function(player)
    saw.cancel(player)
    notices[player:get_player_name()] = nil
end)
