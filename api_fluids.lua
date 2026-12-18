local S = core.get_translator("luantorio")
local fluid = {directions = {
    vector.new(1, 0, 0), vector.new(-1, 0, 0), vector.new(0, 1, 0),
    vector.new(0, -1, 0), vector.new(0, 0, 1), vector.new(0, 0, -1),
}}
luantorio.fluids = fluid

local definitions, providers, endpoints = {}, {}, {}
local visual_updates, pending_visuals = {}, {}
local storage = core.get_mod_storage()
local uid = storage:get_int("fluid_device_serial")
local hash = core.hash_node_position

local function base_name(node)
    local mb = luantorio.multiblock
    return node and (mb and mb.base_node(node.name) or node.name)
end

local function refresh_visuals()
    local positions = pending_visuals
    pending_visuals = {}
    for _, pos in pairs(positions) do
        local node = core.get_node_or_nil(pos)
        local update = visual_updates[base_name(node)]
        if update then
            local ok, err = pcall(update, pos)
            if not ok then core.log("error", "[Luantorio] Fluid storage visual failed: " .. tostring(err)) end
        end
    end
end

function fluid.integer(value, minimum, maximum)
    return type(value) == "number" and value >= (minimum or 0) and value <= (maximum or 2147483647)
        and value % 1 == 0
end

local function identifier(value)
    return type(value) == "string" and value:match("^[%w_:%-]+$") ~= nil
end

function fluid.register_fluid(def)
    assert(identifier(def.id) and not definitions[def.id], "Invalid or duplicate fluid ID")
    assert(type(def.description) == "string" and type(def.icon) == "string"
        and type(def.color) == "string" and def.color:match("^#%x%x%x%x%x%x$"), "Invalid fluid definition")
    definitions[def.id] = table.copy(def)
end

function fluid.get_fluid(id)
    return definitions[id] and table.copy(definitions[id])
end

function fluid.register_storage(name, def)
    assert(not providers[name] and type(def.tanks) == "table", "Invalid or duplicate fluid storage provider")
    assert(def.update_visual == nil or type(def.update_visual) == "function", "Invalid fluid storage visual callback")
    for id, tank in pairs(def.tanks) do
        assert(identifier(id) and fluid.integer(tank.capacity, 1)
            and fluid.integer(tank.max_input) and fluid.integer(tank.max_output), "Invalid tank configuration")
        assert(tank.filter == nil or type(tank.filter) == "string" or type(tank.filter) == "table",
            "Invalid tank filter")
    end
    providers[name] = table.copy(def.tanks)
    visual_updates[name] = def.update_visual
end

function fluid.has_tank(name, tank_id)
    local mb = luantorio.multiblock
    local tanks = providers[name] or (mb and providers[mb.base_node(name)])
    return tanks ~= nil and tanks[tank_id] ~= nil
end

function fluid.identity(pos)
    local meta = core.get_meta(pos)
    local value = meta:get_string("mb_uid")
    if value ~= "" then return value end
    value = meta:get_string("fluid_uid")
    if value == "" then
        uid = uid + 1
        storage:set_int("fluid_device_serial", uid)
        value = "fluid_device_" .. uid
        meta:set_string("fluid_uid", value)
    end
    return value
end

function fluid.ref(pos, tank_id)
    local node = core.get_node_or_nil(pos)
    local tanks = providers[base_name(node)]
    if tanks and tanks[tank_id] then
        return {kind = "node", pos = vector.copy(pos), tank_id = tank_id, uid = fluid.identity(pos)}
    end
end

local function node_storage(ref)
    local node = ref.pos and core.get_node_or_nil(ref.pos)
    local tanks = providers[base_name(node)]
    local spec = tanks and tanks[ref.tank_id]
    if not spec or not ref.uid or ref.uid ~= fluid.identity(ref.pos) then return end
    if ref.port then
        local port = luantorio.multiblock.get_port(ref.port)
        if not port or not vector.equals(port.controller, ref.pos) or port.tank_id ~= ref.tank_id
                or port.instance_id ~= ref.instance_id or port.generation ~= ref.generation
                or port.role ~= ref.role or not vector.equals(port.direction, ref.direction) then return end
    end
    local meta = core.get_meta(ref.pos)
    local prefix = "fluid_tank_" .. ref.tank_id .. "_"
    local raw = meta:get_string(prefix .. "amount")
    local amount = raw == "" and 0 or tonumber(raw)
    local id = meta:get_string(prefix .. "type")
    local invalid = not fluid.integer(amount, 0, spec.capacity)
        or (amount > 0 and not definitions[id])
    return {
        key = "tank:" .. hash(ref.pos) .. ":" .. ref.tank_id .. ":" .. ref.uid, pos = ref.pos,
        state = invalid and "recovery_required" or "ready", id = ref.tank_id,
        fluid_id = (invalid or amount > 0) and id or nil, amount = amount or 0,
        capacity = spec.capacity, max_input = spec.max_input, max_output = spec.max_output,
        filter = spec.filter, direction = ref.role,
        write = function(new_id, new_amount)
            meta:set_int(prefix .. "amount", new_amount)
            meta:set_string(prefix .. "type", new_amount > 0 and new_id or "")
            if visual_updates[base_name(node)] then
                if next(pending_visuals) == nil then core.after(0, refresh_visuals) end
                pending_visuals[hash(ref.pos)] = vector.copy(ref.pos)
            end
        end,
    }
end

function fluid.resolve(ref)
    if type(ref) ~= "table" then return end
    if ref.kind == "node" then return node_storage(ref) end
    if ref.kind == "network" then return luantorio.fluid_network.resolve(ref) end
end

function fluid.get_tank(pos, tank_id)
    local tank = fluid.resolve(fluid.ref(pos, tank_id))
    if not tank then return end
    tank.write = nil
    return table.copy(tank)
end

function fluid.get_tanks(pos)
    local node = core.get_node_or_nil(pos)
    local result = {}
    for id in pairs(providers[base_name(node)] or {}) do result[id] = fluid.get_tank(pos, id) end
    return result
end

function fluid.has_contents(pos)
    for _, tank in pairs(fluid.get_tanks(pos)) do
        if tank.state ~= "ready" or tank.amount > 0 then return true end
    end
    return false
end

function fluid.get_capacity(pos, tank_id)
    local tank = fluid.get_tank(pos, tank_id)
    return tank and tank.capacity or 0
end

function fluid.get_amount(pos, tank_id)
    local tank = fluid.get_tank(pos, tank_id)
    return tank and tank.amount or 0
end

function fluid.space(target, id)
    if not target or target.state ~= "ready" or not definitions[id]
            or (target.amount > 0 and target.fluid_id ~= id) then return 0 end
    local filter = target.filter
    if filter and filter ~= id and (type(filter) ~= "table"
            or (not filter[id] and table.indexof(filter, id) == -1)) then return 0 end
    return target.capacity - target.amount
end

function fluid.available(source, id)
    if not source or source.state ~= "ready" or (id and source.fluid_id ~= id) then return 0 end
    return source.amount
end

function fluid.get_free_space(pos, tank_id, id)
    return fluid.space(fluid.get_tank(pos, tank_id), id)
end

function fluid.can_insert(pos, tank_id, id, amount)
    return fluid.integer(amount, 1) and fluid.get_free_space(pos, tank_id, id) >= amount
end

function fluid.can_extract(pos, tank_id, id, amount)
    return fluid.integer(amount, 1) and fluid.available(fluid.get_tank(pos, tank_id), id) >= amount
end

function fluid.can_access(pos, player)
    local location = player and player:is_player() and player:get_pos()
    return location and vector.distance(location, pos) <= 8
        and not core.is_protected(pos, player:get_player_name())
end

local function allowance(ref, resource, dir, context, id)
    if not resource or resource.state ~= "ready" then return 0 end
    local mode = context and context.kind
    if mode == "internal" then return ref.kind == "node" and not ref.port and resource.capacity or 0 end
    if mode == "manual" then
        return ref.kind == "node" and not ref.port and fluid.can_access(resource.pos, context.player)
            and resource.capacity or 0
    end
    if mode == "admin" then
        return context.player and core.check_player_privs(context.player:get_player_name(), {server = true})
            and resource.capacity or 0
    end
    if ref.kind == "node" and not core.compare_block_status(resource.pos, "active") then return 0 end
    return luantorio.fluid_transfer.allowance(resource, dir, id)
end

local function account(resource, dir, amount, context, id)
    local mode = context and context.kind
    if mode ~= "internal" and mode ~= "manual" and mode ~= "admin" then
        luantorio.fluid_transfer.account(resource, dir, amount, id)
    end
end

function fluid.insert_ref(ref, id, amount, context)
    if not fluid.integer(amount, 1) then return amount, "invalid_amount" end
    local tank = fluid.resolve(ref)
    if tank and tank.direction == "fluid_output" then return amount end
    local count = math.min(amount, fluid.space(tank, id), allowance(ref, tank, "input", context, id))
    if count > 0 then
        tank.write(id, tank.amount + count)
        account(tank, "input", count, context, id)
    end
    return amount - count
end

function fluid.extract_ref(ref, id, amount, context)
    if not fluid.integer(amount, 1) then return 0, nil end
    local tank = fluid.resolve(ref)
    if tank and tank.direction == "fluid_input" then return 0, nil end
    local count = math.min(amount, fluid.available(tank, id), allowance(ref, tank, "output", context))
    if count > 0 then
        tank.write(tank.fluid_id, tank.amount - count)
        account(tank, "output", count, context, tank.fluid_id)
        return count, tank.fluid_id
    end
    return 0, nil
end

function fluid.insert(pos, tank_id, id, amount, context)
    return fluid.insert_ref(fluid.ref(pos, tank_id), id, amount, context)
end

function fluid.extract(pos, tank_id, id, amount, context)
    return fluid.extract_ref(fluid.ref(pos, tank_id), id, amount, context)
end

function fluid.transfer(source, target, amount, context)
    if not fluid.integer(amount, 1) then return 0 end
    local a, b = fluid.resolve(source), fluid.resolve(target)
    if not a or not b or a.key == b.key or a.direction == "fluid_input" or b.direction == "fluid_output" then
        return 0
    end
    if context and context.kind == "internal" and (not a.pos or not b.pos or not vector.equals(a.pos, b.pos)) then
        return 0
    end
    local id = a.fluid_id
    local count = math.min(amount, fluid.available(a, id), fluid.space(b, id),
        allowance(source, a, "output", context), allowance(target, b, "input", context, id))
    if count > 0 then
        a.write(id, a.amount - count)
        b.write(id, b.amount + count)
        account(a, "output", count, context, id)
        account(b, "input", count, context, id)
    end
    return count
end

function fluid.register_endpoint(name, def)
    assert(not endpoints[name] and type(def.faces) == "function" and type(def.requests) == "function",
        "Invalid or duplicate fluid endpoint")
    assert(def.max_transfer == nil or fluid.integer(def.max_transfer), "Invalid shared endpoint throughput")
    assert((def.commit_intake == nil and def.intake_space == nil)
        or (type(def.commit_intake) == "function" and type(def.intake_space) == "function"),
        "Guarded intake requires both capacity and commit callbacks")
    endpoints[name] = table.copy(def)
end

function fluid.endpoint(pos, active)
    if active and not core.compare_block_status(pos, "active") then return end
    local node = core.get_node_or_nil(pos)
    local def = endpoints[base_name(node)]
    return def, node
end

function fluid.face(node, face)
    return luantorio.conveyor.get_machine_face_dir(node, face)
end

fluid.register_fluid({
    id = "water", description = S("Water"), color = "#408BC2", icon = "luantorio_fluid_water.png",
    world_sources = {"default:water_source", "default:river_water_source"},
})
fluid.register_fluid({
    id = "creosote", description = S("Creosote"), color = "#65412C", icon = "luantorio_fluid_creosote.png",
})

-- Plan controller-local changes for the same metadata transaction as an
-- inventory batch. Network accounting and endpoint permissions stay separate.
function fluid.batch_fields(pos, changes, fields)
    local seen = {}
    local planned = {}
    for _, change in ipairs(changes) do
        if seen[change.tank] or not fluid.integer(math.abs(change.amount), 1)
            or not fluid.get_fluid(change.fluid) then return false end
        local tank = fluid.get_tank(pos, change.tank)
        local limit = change.amount > 0 and fluid.space(tank, change.fluid) or fluid.available(tank, change.fluid)
        if limit < math.abs(change.amount) then return false end
        local amount = tank.amount + change.amount
        local prefix = "fluid_tank_" .. change.tank .. "_"
        planned[prefix .. "amount"] = amount
        planned[prefix .. "type"] = amount > 0 and change.fluid or ""
        seen[change.tank] = true
    end
    for name, value in pairs(planned) do fields[name] = value end
    return true
end
