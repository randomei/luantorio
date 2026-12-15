local S = core.get_translator("luantorio")
local api = {}
luantorio.agriculture = api

local agriculture = {}
local fertility_key = "luantorio:fertility"
local infotext_key = "luantorio:fertility_infotext"
local provenance_key = "luantorio:player_placed_geology"
local soils, materials, crops, crop_ids = {}, {}, {}, {}
local pending_growth, fertilizing = {}, {}
local ordinary = {base = "default:dirt", dry = "farming:soil", wet = "farming:soil_wet"}
local ordinary_states = {}
for state, name in pairs(ordinary) do ordinary_states[name] = state end
local stack_type = getmetatable(ItemStack())
local provider = "unavailable"
local enabled = false

local function valid_pos(pos)
    if type(pos) ~= "table" then return false end
    for _, axis in ipairs({"x", "y", "z"}) do
        local n = pos[axis]
        if type(n) ~= "number" or n % 1 ~= 0 or math.abs(n) > 31000 then return false end
    end
    return true
end

local function same_node(a, b)
    return a and b and a.name == b.name and a.param1 == b.param1 and a.param2 == b.param2
end

local function put_fertility(meta, def, amount, name)
    local old_text = meta:get_string(infotext_key)
    local text = meta:get_string("infotext")
    local own_or_empty = text == "" or (old_text ~= "" and text == old_text)
    if amount then
        meta:set_int(fertility_key, amount)
        local growth = name == def.nodes.wet and S("Growth multiplier: @1x", def.multiplier)
            or S("Growth multiplier when wet: @1x", def.multiplier)
        local new_text = core.registered_nodes[name].description .. "\n"
            .. S("Fertility: @1 / @2", amount, def.capacity) .. "\n" .. growth
        if own_or_empty then
            meta:set_string("infotext", new_text)
            meta:set_string(infotext_key, new_text)
        else
            meta:set_string(infotext_key, "")
        end
    else
        meta:set_string(fertility_key, "")
        if old_text ~= "" and text == old_text then meta:set_string("infotext", "") end
        meta:set_string(infotext_key, "")
    end
end

local function read_amount(raw, def)
    if not def or not raw:match("^%d+$") then return 0 end
    local amount = tonumber(raw)
    return amount and amount >= 1 and amount <= def.capacity and amount or 0
end

local function inspect(pos)
    local node = core.get_node_or_nil(pos)
    if not node or node.name == "ignore" then return nil, "unavailable" end
    local entry = soils[node.name]
    local state = entry and entry.state or ordinary_states[node.name]
    if not state then return nil, "unsupported_soil" end
    local meta = core.get_meta(pos)
    local raw = meta:get_string(fertility_key)
    local def = entry and entry.def
    return {node = node, state = state, def = def, amount = read_amount(raw, def), raw = raw}
end

local function matches(pos, snapshot)
    return same_node(core.get_node_or_nil(pos), snapshot.node)
        and core.get_meta(pos):get_string(fertility_key) == snapshot.raw
end

local function swap(pos, node, name)
    core.swap_node(pos, {name = name, param1 = node.param1, param2 = node.param2})
    local meta = core.get_meta(pos)
    if meta:get_string(provenance_key) == node.name then meta:set_string(provenance_key, name) end
    return meta
end

local function set_soil(pos, snapshot, name, def, amount)
    if not matches(pos, snapshot) or not core.registered_nodes[name] then return false end
    local meta = swap(pos, snapshot.node, name)
    put_fertility(meta, def, amount, name)
    return true
end

function api.register_soil(def)
    assert(type(def) == "table" and type(def.id) == "string" and type(def.nodes) == "table", "Invalid soil definition")
    assert(type(def.capacity) == "number" and def.capacity > 0 and def.capacity % 1 == 0
        and def.capacity <= 2147483647, "Invalid fertility capacity")
    assert(type(def.multiplier) == "number" and def.multiplier > 1 and def.multiplier <= 100,
        "Invalid fertility multiplier")
    assert(type(def.level) == "number" and def.level > 0 and def.level % 1 == 0, "Invalid fertility level")
    assert(core.registered_items[def.material] and not materials[def.material]
        and type(def.cost) == "number" and def.cost % 1 == 0 and def.cost >= 1
        and def.cost <= ItemStack(def.material):get_stack_max(), "Invalid fertilizer material")
    local names = {}
    for state in pairs(ordinary) do
        local name = def.nodes[state]
        assert(core.registered_nodes[name] and not soils[name] and not names[name]
            and not ordinary_states[name], "Invalid fertility state")
        names[name] = true
    end
    def = table.copy(def)
    for state, name in pairs(def.nodes) do
        if ordinary[state] then soils[name] = {state = state, def = def} end
    end
    materials[def.material] = def
end

function api.register_crop(def)
    assert(type(def) == "table" and type(def.id) == "string" and def.id ~= "" and not crop_ids[def.id]
        and type(def.seed) == "string"
        and type(def.stages) == "table" and #def.stages >= 2, "Invalid crop definition")
    local stages = table.copy(def.stages)
    local previous = def.seed
    local visited = {[previous] = true}
    for _, name in ipairs(stages) do
        local node = core.registered_nodes[previous]
        assert(node and node.next_plant == name and not crops[previous] and not visited[name]
            and core.registered_nodes[name],
            "Unverified crop transition")
        visited[name] = true
        previous = name
    end
    crop_ids[def.id] = true
    crops[def.seed] = {next = stages[1], seed = true}
    for i = 1, #stages - 1 do crops[stages[i]] = {next = stages[i + 1]} end
end

function api.get_provider()
    return provider, enabled
end

function api.get_fertility(pos)
    if not valid_pos(pos) then return nil, "invalid_position" end
    local soil, reason = inspect(pos)
    if not soil then return nil, reason end
    return {
        node = soil.node.name, state = soil.state, level = soil.amount > 0 and soil.def.id or nil,
        amount = soil.amount, capacity = soil.def and soil.def.capacity or 0,
        multiplier = enabled and soil.amount > 0 and soil.state == "wet" and soil.def.multiplier or 1,
    }
end

function api.get_growth_multiplier(pos)
    if not enabled or not valid_pos(pos) then return 1 end
    local node = core.get_node_or_nil(pos)
    local entry = node and soils[node.name]
    if not entry or entry.state ~= "wet" then return 1 end
    local raw = core.get_meta(pos):get_string(fertility_key)
    return read_amount(raw, entry.def) > 0 and entry.def.multiplier or 1
end

local function fertilize(pos, context)
    local player = context.player
    local stack = context.stack
    if not core.is_player(player) or not player:get_pos() then return false, "invalid_player" end
    local name = player:get_player_name()
    if not core.check_player_privs(name, "interact") then return false, "no_interact" end
    local inv, list, index = player:get_inventory(), player:get_wield_list(), player:get_wield_index()
    local before = player:get_wielded_item()
    if not inv or list == "" or not before:equals(stack) or not inv:get_stack(list, index):equals(before) then
        return false, "stale_stack"
    end
    local def = materials[before:get_name()]
    if not def or before:get_wear() ~= 0 or next(before:get_meta():to_table().fields or {}) then
        return false, "invalid_material"
    end
    local range = before:get_definition().range or 4
    local eye = vector.add(player:get_pos(), {x = 0, y = player:get_properties().eye_height, z = 0})
    -- The pointed position is the center of the node, not its near face.
    if vector.distance(eye, pos) > range + math.sqrt(3) / 2 then return false, "out_of_range" end
    local soil, reason = inspect(pos)
    if not soil then return false, reason end
    if core.is_protected(pos, name) then
        core.record_protection_violation(pos, name)
        return false, "protected"
    end
    if before:get_count() < def.cost then return false, "insufficient_material" end
    if soil.amount > 0 then
        if soil.def.level > def.level then return false, "weaker_material" end
        if soil.def == def and soil.amount == def.capacity then return false, "already_full" end
    end
    if not matches(pos, soil) or player:get_wield_list() ~= list or player:get_wield_index() ~= index
        or not inv:get_stack(list, index):equals(before) then return false, "stale_target" end

    local after = ItemStack(before)
    if not core.is_creative_enabled(name) then after:take_item(def.cost) end
    local meta = core.get_meta(pos)
    local snapshot, written = {}, {}
    for _, field in ipairs({fertility_key, infotext_key, provenance_key, "infotext"}) do
        snapshot[field] = meta:get_string(field)
    end
    local target = def.nodes[soil.state]
    if not set_soil(pos, soil, target, def, def.capacity) then return false, "stale_target" end
    local committed_node = core.get_node_or_nil(pos)
    for field in pairs(snapshot) do written[field] = meta:get_string(field) end
    if not luantorio.drills.commit_slots(inv, {{list = list, index = index, before = before, after = after}}) then
        if same_node(core.get_node_or_nil(pos), committed_node) and meta:get_string(fertility_key) == written[fertility_key] then
            core.swap_node(pos, soil.node)
            for field, value in pairs(written) do
                if meta:get_string(field) == value then meta:set_string(field, snapshot[field]) end
            end
        end
        return false, "inventory_changed"
    end
    return true, after
end

function api.fertilize(pos, context)
    if not enabled then return false, "unsupported_provider" end
    if not valid_pos(pos) or type(context) ~= "table" or type(context.stack) ~= "userdata"
        or getmetatable(context.stack) ~= stack_type then
        return false, "invalid_context"
    end
    local key = core.hash_node_position(pos)
    if fertilizing[key] then return false, "busy" end
    fertilizing[key] = true
    local ran, ok, result = pcall(fertilize, pos, context)
    fertilizing[key] = nil
    if not ran then error(ok, 0) end
    return ok, result
end

function api.consume_fertility(pos, amount, context)
    if not valid_pos(pos) or amount ~= 1 or type(context) ~= "table" then return false, "invalid_context" end
    local operation = pending_growth[core.hash_node_position(pos)]
    if not operation or operation.token ~= context or operation.consumed
        or not operation.confirmed or not same_node(core.get_node_or_nil(operation.crop), operation.confirmed) then
        return false, "unauthorized_growth"
    end
    local soil = operation.soil
    local remaining = soil.amount - 1
    local name = remaining == 0 and ordinary[soil.state] or soil.node.name
    if not set_soil(pos, soil, name, soil.def, remaining > 0 and remaining or nil) then
        return false, "stale_target"
    end
    operation.consumed = true
    return true
end

function agriculture.set_provider(name, active)
    provider, enabled = name, active
end

function agriculture.placement(pos, player, name)
    if not core.is_player(player) then return end
    local soil = inspect(pos)
    if not soil or soil.node.name ~= name then return end
    local meta = core.get_meta(pos)
    meta:set_string(provenance_key, name)
    put_fertility(meta, soil.def, soil.def.capacity, name)
end

function agriculture.normalize(pos)
    local soil = inspect(pos)
    if soil and soil.def and soil.amount == 0 then
        local fallback = ordinary[soil.state]
        if not core.registered_nodes[fallback] then fallback = ordinary.base end
        set_soil(pos, soil, fallback, nil, nil)
    end
end

function agriculture.transition(pos, node, state)
    local soil = inspect(pos)
    if not soil or not same_node(soil.node, node) then return false end
    local def = soil.amount > 0 and soil.def or nil
    local name = def and def.nodes[state] or ordinary[state]
    return set_soil(pos, soil, name, def, def and soil.amount or nil)
end

function agriculture.is_fertile_node(name)
    return soils[name] ~= nil
end

function agriculture.is_marked(pos, node)
    return core.get_meta(pos):get_string(provenance_key) == node.name
end

function agriculture.swap_marked(pos, node, name)
    if same_node(core.get_node_or_nil(pos), node) then swap(pos, node, name) end
end

function agriculture.crop(name)
    return crops[name]
end

function agriculture.commit_growth(pos, previous, next_name, soil_pos, run, retry)
    local soil = inspect(soil_pos)
    if not soil or soil.amount < 1 or soil.state ~= "wet" then return false end
    local key = core.hash_node_position(soil_pos)
    if pending_growth[key] then return false end
    local operation = {token = {}, soil = soil, crop = pos}
    pending_growth[key] = operation
    local function advance()
        run()
        local result = core.get_node_or_nil(pos)
        if not result or result.name ~= next_name then return false end
        operation.confirmed = result
        if api.consume_fertility(soil_pos, 1, operation.token) then return true end

        -- The verified provider does one swap_node, followed by timer scheduling.
        -- Restore only its exact resulting node if the debit lost its soil snapshot.
        if same_node(core.get_node_or_nil(pos), result) then
            core.swap_node(pos, previous)
            core.get_node_timer(pos):start(retry)
        end
        return false
    end
    local ran, committed = pcall(advance)
    pending_growth[key] = nil
    if not ran then error(committed, 0) end
    return committed
end

return agriculture
