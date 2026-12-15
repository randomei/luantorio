local mb = {}
luantorio.multiblock = mb
local visual = dofile(core.get_modpath("luantorio") .. "/api_multiblock_visuals.lua")

local storage = core.get_mod_storage()
local hash = core.hash_node_position
local definitions, controllers, adapters = {}, {}, {}
local instances, position_index = {}, {}
local order, order_index = {}, {}
local next_id = math.max(1, storage:get_int("multiblock_next_id"))
local horizontal = {front = true, back = true, left = true, right = true}
local roles = {
    item_input = "item", item_output = "item",
    fluid_input = "fluid", fluid_output = "fluid",
    energy_input = "energy", energy_output = "energy",
}
local max_catch_up = 7 * 86400

local function integer(value, minimum, maximum)
    return type(value) == "number" and value >= minimum and value <= maximum and value % 1 == 0
end

local function identifier(value)
    return type(value) == "string" and value:match("^[%w_:%-]+$") ~= nil
end

local function facedir(rotation, face)
    return luantorio.conveyor.get_machine_face_dir({name = "", param2 = rotation}, face)
end

function mb.rotate_offset(offset, rotation)
    assert(integer(rotation, 0, 3), "Expected horizontal facedir")
    local right, back = facedir(rotation, "right"), facedir(rotation, "back")
    return vector.new(right.x * offset.x + back.x * offset.z, offset.y, right.z * offset.x + back.z * offset.z)
end

function mb.rotate_face(face, rotation)
    assert(horizontal[face] and integer(rotation, 0, 3), "Expected horizontal face and facedir")
    return facedir(rotation, face)
end

local function node_names(symbol)
    if symbol.node then return {symbol.node} end
    return symbol.nodes
end

local function read_pattern(def)
    local height = #def.layers
    local depth = type(def.layers[1]) == "table" and #def.layers[1] or 0
    local first = depth > 0 and def.layers[1][1]
    local width = type(first) == "string" and #first or 0
    assert(integer(width, 1, 16) and integer(height, 1, 16) and integer(depth, 1, 16),
        "Multiblock dimensions must be between 1 and 16")
    def.size = vector.new(width, height, depth)
    local cells, origin, ports = {}, nil, {}
    local counts = {item = 0, fluid = 0, energy = 0, energy_input = 0, energy_output = 0}
    for y, layer in ipairs(def.layers) do
        assert(type(layer) == "table" and #layer == depth, "Inconsistent multiblock layers")
        for z, row in ipairs(layer) do
            assert(type(row) == "string" and #row == width, "Inconsistent multiblock rows")
            for x = 1, width do
                local char = row:sub(x, x)
                if char ~= "_" then
                    local offset = vector.new(x - 1, y - 1, z - 1)
                    local symbol
                    if char == "C" then
                        assert(not origin, "Multiblock must have exactly one controller")
                        origin = offset
                        symbol = {role = "controller", nodes = def.controller_names}
                    elseif char == "." then
                        symbol = {role = "air", nodes = {"air"}}
                    else
                        symbol = assert(def.symbols[char], "Unknown multiblock symbol: " .. char)
                        symbol.nodes = node_names(symbol)
                        assert(type(symbol.nodes) == "table" and #symbol.nodes > 0, "Expected member node names")
                        for _, name in ipairs(symbol.nodes) do
                            assert(identifier(name) and name:find(":", 1, true) and name ~= "air",
                                "Invalid member node name")
                        end
                        local category = roles[symbol.role]
                        assert(category or symbol.role == "casing", "Unsupported multiblock member role")
                        if category then
                            assert(identifier(symbol.port_id) and not ports[symbol.port_id], "Invalid or duplicate port ID")
                            assert(horizontal[symbol.face], "Invalid port face")
                            assert(#symbol.nodes == 1, "A port requires one node type")
                            ports[symbol.port_id] = true
                            counts[category] = counts[category] + 1
                            if category == "item" then
                                assert(identifier(symbol.inventory), "Invalid inventory list")
                            elseif category == "fluid" then
                                assert(identifier(symbol.tank_id), "Invalid tank ID")
                                assert(symbol.max_transfer == nil or integer(symbol.max_transfer, 1, 4),
                                    "Invalid multiblock fluid port rate")
                            else
                                assert(integer(symbol.tier, 1, 255), "Invalid energy tier")
                                counts[symbol.role] = counts[symbol.role] + 1
                            end
                            local neighbor = vector.add(offset, facedir(0, symbol.face))
                            local next_row = layer[neighbor.z + 1]
                            local next_char = next_row and neighbor.x >= 0 and neighbor.x < width
                                and next_row:sub(neighbor.x + 1, neighbor.x + 1)
                            assert(not next_char or next_char == "." or next_char == "_",
                                "A port face points into an occupied structure position")
                        end
                    end
                    cells[#cells + 1] = {offset = offset, symbol = symbol, char = char}
                end
            end
        end
    end
    assert(origin and #cells <= 512, "Expected one controller and at most 512 checked positions")
    assert(counts.energy_input <= 1 and counts.energy_output <= 1 and counts.item <= 8 and counts.fluid <= 8,
        "Multiblock port limit exceeded")
    for _, cell in ipairs(cells) do cell.relative = vector.subtract(cell.offset, origin) end
    def.cells = cells
    return counts
end

function mb.register_structure(def)
    assert(type(def) == "table" and identifier(def.id) and not definitions[def.id],
        "Invalid or duplicate multiblock definition ID")
    assert(integer(def.version, 1, 2147483647), "Invalid multiblock definition version")
    assert(type(def.description) == "string" and def.description ~= "", "Expected a translated machine name")
    assert(def.construction_hint == nil or type(def.construction_hint) == "string", "Invalid construction hint")
    assert(identifier(def.controller) and def.controller:find(":", 1, true), "Invalid controller name")
    assert(type(def.layers) == "table" and type(def.symbols) == "table", "Expected layers and symbols")
    assert(def.max_catch_up == nil or integer(def.max_catch_up, 0, max_catch_up), "Invalid catch-up limit")
    def = table.copy(def)
    def.callbacks = def.callbacks or {}
    for _, callback in pairs(def.callbacks) do assert(type(callback) == "function", "Invalid machine callback") end
    def.controller_names = {def.controller}
    for _, name in ipairs(def.controller_variants or {}) do
        table.insert(def.controller_names, name)
    end
    if def.active_controller then table.insert(def.controller_names, def.active_controller) end
    for _, name in ipairs(def.controller_names) do
        assert(identifier(name) and name:find(":", 1, true) and not controllers[name] and not visual.variants[name],
            "A controller node cannot belong to multiple definitions")
    end
    local counts = read_pattern(def)
    local variants = visual.declare(def, integer, identifier)
    assert(def.clock == nil or def.clock == "game", "Unknown multiblock clock")
    assert((counts.energy == 0 and def.energy == nil) or type(def.energy) == "table",
        "Invalid or missing energy specification")
    if def.energy then
        for _, name in ipairs({"capacity", "max_input", "max_output"}) do
            assert(integer(def.energy[name], 0, 2147483647), "Invalid controller energy specification")
        end
        assert(counts.energy == 0 or (def.energy.capacity > 0
            and (counts.energy_input == 0 or def.energy.max_input > 0)
            and (counts.energy_output == 0 or def.energy.max_output > 0)), "Invalid energy port limits")
    end
    for name in pairs(variants) do
        assert(not controllers[name], "A formed node cannot also be a construction controller")
    end
    for name, variant in pairs(variants) do
        visual.variants[name] = variant
        if variant.role == "controller" then
            def.formed_controller = true
            table.insert(def.controller_names, name)
        end
    end
    definitions[def.id] = def
    for _, name in ipairs(def.controller_names) do controllers[name] = def end
end

function mb.register_endpoint_adapter(name, adapter)
    assert(identifier(name) and not adapters[name] and type(adapter.roles) == "table",
        "Invalid or duplicate multiblock endpoint adapter")
    adapters[name] = table.copy(adapter)
end

function mb.get_definition(id)
    return definitions[id] and table.copy(definitions[id])
end

local function layout(def, pos, rotation)
    local members = {}
    for _, cell in ipairs(def.cells) do
        local symbol = cell.symbol
        local location = vector.add(pos, mb.rotate_offset(cell.relative, rotation))
        members[#members + 1] = {
            pos = location, offset = cell.offset, char = cell.char, role = symbol.role, nodes = symbol.nodes,
            port_id = symbol.port_id, inventory = symbol.inventory, tank_id = symbol.tank_id, tier = symbol.tier,
            max_transfer = symbol.max_transfer, visuals = cell.visuals,
            face = symbol.face, direction = symbol.face and mb.rotate_face(symbol.face, rotation),
        }
    end
    return members
end

local function block_pos(pos)
    return vector.apply(pos, function(n) return math.floor(n / core.MAP_BLOCKSIZE) end)
end

local function make_index(record)
    local def = definitions[record.definition]
    record.members, record.ports, record.blocks, record.by_position = {}, {}, {}, {}
    if def and def.ready and def.version == record.version then
        record.members = layout(def, record.pos, record.rotation)
        for _, member in ipairs(record.members) do
            if member.port_id then record.ports[#record.ports + 1] = member end
            record.blocks[hash(block_pos(member.pos))] = member.pos
            record.by_position[hash(member.pos)] = member
        end
    end
end

local function claim(record)
    for _, key in ipairs(record.footprint) do
        local other = position_index[key]
        if other then
            other.state, record.state = "invalid", "invalid"
            other.reason, record.reason = "already_claimed", "already_claimed"
        else
            position_index[key] = record
        end
    end
end

local function persist()
    local records = {}
    for id, record in pairs(instances) do
        records[id] = {
            pos = record.pos, definition = record.definition, version = record.version, rotation = record.rotation,
            generation = record.generation, uid = record.uid, owner = record.owner,
            footprint = record.footprint, state = record.state, reason = record.reason,
        }
    end
    storage:set_string("multiblock_structures", next(records) and core.write_json(records) or "{}")
end

local function allocate(prefix)
    local id = prefix .. next_id
    next_id = next_id + 1
    storage:set_int("multiblock_next_id", next_id)
    return id
end

local function add(record)
    instances[record.id] = record
    order[#order + 1] = record
    order_index[record.id] = #order
    make_index(record)
    claim(record)
end

local function at(pos)
    return position_index[hash(pos)]
end

local function get_node(pos)
    local node = core.get_node_or_nil(pos)
    return node and node.name ~= "ignore" and node or nil
end

local function is_controller(record, pos, node)
    return vector.equals(pos, record.pos) and controllers[node.name] ~= nil
        and controllers[node.name] == definitions[record.definition]
end

local function identity_matches(record, meta)
    return meta:get_string("mb_uid") == record.uid and meta:get_string("mb_id") == record.id
        and meta:get_int("mb_generation") == record.generation
        and meta:get_string("mb_type") == record.definition and meta:get_int("mb_version") == record.version
end

local function binding_matches(record, member, meta)
    return meta:get_string("mb_id") == record.id and meta:get_int("mb_generation") == record.generation
        and meta:get_string("mb_controller") == core.pos_to_string(record.pos)
        and meta:get_string("mb_role") == member.role and meta:get_string("mb_port_id") == (member.port_id or "")
end

local function available_controller(record)
    local node = get_node(record.pos)
    if not node or not is_controller(record, record.pos, node) then return false end
    -- Checking the controller's identity does not require the rest of the mapblock to be active.
    local meta = core.get_meta(record.pos)
    return identity_matches(record, meta) and (not visual.variants[node.name]
        or visual.matches(record, record.by_position[hash(record.pos)], node, meta))
end

function mb.base_node(name)
    local variant = visual.variants[name]
    return variant and variant.base or name
end

local function cleanup_visual(pos)
    local node = get_node(pos)
    local variant = node and visual.variants[node.name]
    if not variant then return end
    local record = at(pos)
    local meta = core.get_meta(pos)
    local token = visual.token(pos, node, variant, meta)
    if not token then visual.warn(pos, node); return end
    if record then
        local member = record.by_position[hash(pos)]
        if not member or not visual.matches(record, member, node, meta) then
            visual.warn(pos, node)
            return
        end
        if record.state ~= "invalid" and record.state ~= "unformed" then return end
    elseif variant.role ~= "controller" then
        -- A currently reserved controller may have an inconsistent footprint. Leave it for inspection.
        local owner = at(token.origin)
        if owner and owner.id == token.id then visual.warn(pos, node); return end
    end
    if not visual.restore(pos, node, token, not record or record.state == "unformed") then return "pending" end
end

local function restore_visuals(record)
    local def = definitions[record.definition]
    if not def or not def.formed_variants then return end
    for _, member in ipairs(record.members) do
        if member.visuals and cleanup_visual(member.pos) == "pending" then visual.enqueue(member.pos) end
    end
end

function mb.can_dig_visual(pos)
    local node = get_node(pos)
    local variant = node and visual.variants[node.name]
    if not variant or not visual.token(pos, node, variant, core.get_meta(pos)) then return false end
    local record = at(pos)
    return variant.role ~= "controller" or (record and record.state == "invalid")
end

local function player_name(player)
    if type(player) == "string" then return player end
    return player and player:get_player_name()
end

local function inspect(pos, options)
    options = options or {}
    local record = at(pos)
    if record and not vector.equals(record.pos, pos) then record = nil end
    local node = get_node(pos)
    if not node and options.load then
        core.load_area(pos)
        node = get_node(pos)
    end
    local def = node and controllers[node.name] or (record and definitions[record.definition])
    local result = {valid = false, damaged = false, required_nodes = 0, matched_nodes = 0, errors = {}, members = {}}
    local function problem(code, member, actual)
        local entry = {
            code = code, pos = member and member.pos or vector.copy(pos),
            layer = member and member.offset.y + 1 or nil,
            expected = member and member.nodes[1] or nil, actual = actual,
            expected_face = member and member.direction or nil,
        }
        if member then member.error = member.error or code end
        result.errors[#result.errors + 1] = entry
        if code ~= "unloaded" then
            result.damaged = true
            result.damage_reason = result.damage_reason or code
        end
    end
    if not def then
        problem(node and "invalid_controller" or "unloaded")
        return result
    end
    result.structure = def.id
    if record and (record.definition ~= def.id or record.version ~= def.version) then
        problem("unsupported_version")
        return result, def, record
    end
    local rotation = node and node.param2 or (record and record.rotation)
    if not def.ready then
        problem("invalid_definition")
        return result, def, record
    end
    if not integer(rotation, 0, 3) or (record and rotation ~= record.rotation) then
        problem("wrong_orientation")
        return result, def, record
    end
    result.rotation = rotation
    result.members = layout(def, pos, rotation)
    local checked_blocks = {}
    for _, member in ipairs(result.members) do
        local location = member.pos
        local current = get_node(location)
        if not current and options.load then
            local key = hash(block_pos(location))
            if not checked_blocks[key] then
                checked_blocks[key] = true
                core.load_area(location)
            end
            current = get_node(location)
        end
        local owner = at(location)
        local name = player_name(options.player)
        if name and core.is_protected(location, name) then problem("protected", member) end
        if options.forming and luantorio.quarry_regions and luantorio.quarry_regions.reserved_at(location) then
            problem("already_claimed", member)
        end
        if (owner and owner ~= record) or (options.bindings and owner ~= record) then
            problem("already_claimed", member)
        end
        if member.role ~= "air" then result.required_nodes = result.required_nodes + 1 end
        local variant = current and visual.variants[current.name]
        if not current then
            problem("unloaded", member)
        elseif variant then
            if not visual.matches(record, member, current, core.get_meta(location)) then
                problem("binding_mismatch", member, current.name)
            elseif record.state == "invalid" and not options.bindings then
                result.restoration_pending = true
                if options.forming then problem("restoration_pending", member, current.name) end
            end
        elseif table.indexof(member.nodes, current.name) == -1 then
            local code = member.role == "air" and "blocked_space"
                or (current.name == "air" and "missing_node" or "wrong_node")
            problem(code, member, current.name)
        elseif member.direction and (not integer(current.param2, 0, 3)
                or not vector.equals(facedir(current.param2, "front"), member.direction)) then
            problem("wrong_orientation", member, current.name)
        elseif options.bindings and member.role ~= "air" then
            local meta = core.get_meta(location)
            local correct
            if member.role == "controller" then
                correct = record and identity_matches(record, meta)
            else
                correct = record and binding_matches(record, member, meta)
            end
            if not correct then problem("binding_mismatch", member, current.name) end
        end
        if current and member.visuals and not variant and member.visuals[current.name] and not member.error then
            result.needs_visuals = true
            if options.require_visuals then problem("visual_mismatch", member, current.name) end
        end
        member.actual = current and mb.base_node(current.name)
        if not member.error and member.role ~= "air" then result.matched_nodes = result.matched_nodes + 1 end
    end
    result.valid = #result.errors == 0
    return result, def, record
end

function mb.validate(pos, options)
    return table.copy((inspect(pos, options)))
end

local pending_endpoints, pending_energy, pending_energy_positions = {}, {}, {}

local function refresh_energy_endpoints()
    local changes = pending_energy
    pending_energy = {}
    pending_energy_positions = {}
    local ok, err = pcall(luantorio.energy.refresh_endpoints, changes)
    if ok then return end
    core.log("error", "[Luantorio] Multiblock energy refresh failed: " .. tostring(err))
    for _, change in ipairs(changes) do
        local current = at(change.pos)
        if current and current.state == "formed" then mb.invalidate(current.pos, "callback_failed") end
    end
end

local function update_endpoints(record)
    for _, port in ipairs(record.ports) do
        local key = hash(port.pos)
        local adapter = adapters[port.nodes[1]]
        if adapter and adapter.refresh and not pending_endpoints[key] then
            local node = get_node(port.pos)
            local grid = node and core.get_meta(port.pos):get_string("energy_grid_id")
            if adapter.refresh == luantorio.energy.refresh_endpoint then
                if #pending_energy == 0 then core.after(0, refresh_energy_endpoints) end
                if not pending_energy_positions[key] then
                    pending_energy_positions[key] = true
                    pending_energy[#pending_energy + 1] = {
                        pos = port.pos, previous_id = grid, direction = port.direction, tier = port.tier,
                    }
                end
            else
                pending_endpoints[key] = true
                core.after(0, function()
                    pending_endpoints[key] = nil
                    local ok, err = pcall(adapter.refresh, port.pos, grid)
                    if not ok then
                        core.log("error", "[Luantorio] Multiblock endpoint refresh failed: " .. tostring(err))
                        local current = at(port.pos)
                        if current and current.state == "formed" then mb.invalidate(current.pos, "callback_failed") end
                    end
                end)
            end
        end
    end
end

local function update_state(record, state, reason)
    record.state, record.reason = state, reason
    if available_controller(record) then
        local meta = core.get_meta(record.pos)
        meta:set_string("mb_state", state)
        meta:set_string("mb_reason", reason or "")
        if state == "invalid" or state == "unformed" then meta:set_string("mb_accounted_at", "") end
    end
    persist()
end

local function callback(record, name, ...)
    local def = definitions[record.definition]
    local fn = def and def.callbacks[name]
    if not fn then return true end
    record.busy = true
    local ok, result = pcall(fn, vector.copy(record.pos), ...)
    record.busy = nil
    if not ok then core.log("error", "[Luantorio] Multiblock " .. name .. " failed: " .. tostring(result)) end
    return ok and result ~= false, not ok
end

local function stop(record)
    if not available_controller(record) then return end
    core.get_node_timer(record.pos):stop()
    mb.set_active(record.pos, false)
end

function mb.invalidate(pos, reason)
    local record = at(pos)
    if not record or record.busy or record.state == "invalid" then return false end
    update_state(record, "invalid", reason or "wrong_node")
    stop(record)
    update_endpoints(record)
    callback(record, "on_invalidate", record.reason)
    restore_visuals(record)
    return true
end

local function suspend(record)
    if record.state ~= "formed" then return end
    update_state(record, "suspended", "unloaded")
    stop(record)
    update_endpoints(record)
    if not callback(record, "on_suspend") then mb.invalidate(record.pos, "callback_failed") end
end

local function clock(record)
    local def = definitions[record.definition]
    if def and def.clock == "game" then return core.get_gametime() or 0 end
    return os.time()
end

local function checkpoint(record)
    core.get_meta(record.pos):set_string("mb_accounted_at", tostring(clock(record)))
end

local function checked_callback(record, name, ...)
    if not callback(record, name, ...) then
        mb.invalidate(record.pos, "callback_failed")
        return false
    end
    local result = inspect(record.pos, {bindings = true, require_visuals = true})
    if result.damaged then
        mb.invalidate(record.pos, result.damage_reason)
        return false
    end
    if not result.valid then
        suspend(record)
        return false
    end
    return true
end

local function transform(record)
    local def = definitions[record.definition]
    if not def.formed_variants then return true end
    local ok, err = pcall(function()
        local before = inspect(record.pos, {bindings = true})
        assert(before.valid, "invalid pre-swap binding or pattern")
        for _, member in ipairs(record.members) do
            if member.visuals then
                visual.swap(record, member, get_node(member.pos))
            end
        end
        assert(inspect(record.pos, {bindings = true, require_visuals = true}).valid,
            "invalid post-swap binding or appearance")
    end)
    if not ok then
        core.log("error", "[Luantorio] Formed appearance failed for " .. record.id .. ": " .. tostring(err))
        return false
    end
    return true
end

local function resume(record)
    if not transform(record) then
        mb.invalidate(record.pos, "visual_mismatch")
        return false
    end
    local meta = core.get_meta(record.pos)
    local previous = tonumber(meta:get_string("mb_accounted_at"))
    local now = clock(record)
    local elapsed = previous and previous >= 0 and previous <= now and math.floor(now - previous) or 0
    local def = definitions[record.definition]
    local limit = def.max_catch_up or 86400
    local accounted = math.min(elapsed, limit)
    -- Reserve this interval before calling into a machine. A failed handler cannot replay it.
    meta:set_string("mb_accounted_at", tostring(now))
    if accounted > 0 and not checked_callback(record, "on_catch_up", accounted, {
        elapsed = elapsed, skipped = elapsed - accounted, generation = record.generation,
    }) then return false end
    update_state(record, "formed")
    if not checked_callback(record, "on_resume", "reloaded") then return false end
    update_endpoints(record)
    return true
end

function mb.refresh(pos)
    local record = at(pos)
    if not record or record.busy then return mb.get_state(pos) end
    if not core.compare_block_status(record.pos, "active") then
        suspend(record)
        return record.state
    end
    local node = get_node(record.pos)
    if node and (not is_controller(record, record.pos, node)
            or not identity_matches(record, core.get_meta(record.pos))) then
        if record.state ~= "invalid" then mb.invalidate(pos, "invalid_controller") end
        return record.state
    end
    if record.state == "invalid" then
        if available_controller(record) then
            local meta = core.get_meta(record.pos)
            if meta:get_string("mb_state") ~= "invalid" then
                stop(record)
                meta:set_string("mb_state", "invalid")
                meta:set_string("mb_reason", record.reason or "")
                meta:set_string("mb_accounted_at", "")
            end
        end
        return record.state
    end
    if not node then
        suspend(record)
        return record.state
    end
    local result = inspect(record.pos, {bindings = true})
    if result.damaged then
        mb.invalidate(pos, result.damage_reason)
    elseif not result.valid then
        suspend(record)
    else
        if result.needs_visuals then suspend(record) end
        if record.state == "suspended" then resume(record) end
    end
    return record.state
end

local function clear_member(meta)
    for _, field in ipairs({"mb_id", "mb_generation", "mb_controller", "mb_role", "mb_port_id"}) do
        meta:set_string(field, "")
    end
end

local function release(record)
    for _, member in ipairs(record.members) do
        local node = get_node(member.pos)
        if member.role ~= "controller" and member.role ~= "air" and node and not visual.variants[node.name] then
            local meta = core.get_meta(member.pos)
            if binding_matches(record, member, meta) then clear_member(meta) end
        end
    end
    for _, key in ipairs(record.footprint) do
        if position_index[key] == record then position_index[key] = nil end
    end
    local index = order_index[record.id]
    local last = table.remove(order)
    if last ~= record then
        order[index] = last
        order_index[last.id] = index
    end
    instances[record.id], order_index[record.id] = nil, nil
    persist()
end

local function assign(record)
    local meta = core.get_meta(record.pos)
    meta:set_string("mb_id", record.id)
    meta:set_string("mb_type", record.definition)
    meta:set_int("mb_version", record.version)
    meta:set_int("mb_rotation", record.rotation)
    meta:set_int("mb_generation", record.generation)
    meta:set_string("mb_owner", record.owner)
    for _, member in ipairs(record.members) do
        if member.role ~= "controller" and member.role ~= "air" then
            local binding = core.get_meta(member.pos)
            binding:set_string("mb_id", record.id)
            binding:set_int("mb_generation", record.generation)
            binding:set_string("mb_controller", core.pos_to_string(record.pos))
            binding:set_string("mb_role", member.role)
            binding:set_string("mb_port_id", member.port_id or "")
        end
    end
end

function mb.form(pos, player)
    local result, def, record = inspect(pos, {player = player, load = true, forming = true})
    if record and record.busy then return false, "busy" end
    if record and record.state == "invalid" and result.restoration_pending then
        restore_visuals(record)
        result = inspect(pos, {player = player, load = true, forming = true})
    end
    if not result.valid then
        if record and record.state == "formed" then mb.refresh(pos) end
        return false, result.errors[1].code, result
    end
    if record and record.state == "formed" then
        local state = mb.refresh(pos)
        return state == "formed", state == "formed" and "already_formed" or state, result
    end
    if record and record.state == "suspended" then
        local state = mb.refresh(pos)
        return state == "formed", state
    end
    local meta = core.get_meta(pos)
    local uid = meta:get_string("mb_uid")
    if uid == "" then
        uid = allocate("controller_")
        meta:set_string("mb_uid", uid)
    end
    local repairing = record and record.uid == uid
    if not repairing then
        if record then release(record) end
        record = {
            id = allocate("mb_"), pos = vector.copy(pos), uid = uid, definition = def.id,
            version = def.version, generation = 0, rotation = result.rotation,
            owner = player_name(player) or "", state = "invalid", footprint = {},
        }
        for _, member in ipairs(result.members) do record.footprint[#record.footprint + 1] = hash(member.pos) end
        add(record)
    end
    record.generation = record.generation + 1
    -- Reserve first and persist a stopped record before writing member bindings.
    update_state(record, "invalid", "binding_mismatch")
    assign(record)
    if not transform(record) then
        update_state(record, "invalid", "visual_mismatch")
        restore_visuals(record)
        update_endpoints(record)
        return false, "visual_mismatch"
    end
    checkpoint(record)
    update_state(record, "formed")
    local event = repairing and "on_resume" or "on_form"
    if not checked_callback(record, event, repairing and "repaired" or "formed") then
        return false, record.reason or "callback_failed"
    end
    update_endpoints(record)
    return true, "formed", result
end

function mb.unform(pos, player)
    local record = at(pos)
    local node = get_node(pos)
    if not node or not controllers[node.name] then return false, "invalid_controller" end
    if record and not vector.equals(record.pos, pos) then return false, "already_claimed" end
    local name = player_name(player)
    if name and core.is_protected(pos, name) then return false, "protected" end
    local meta = core.get_meta(pos)
    if not record then
        if visual.variants[node.name] then
            if cleanup_visual(pos) == "pending" then visual.enqueue(pos) end
            return false, "restoration_pending"
        end
        clear_member(meta)
        meta:set_string("mb_state", "unformed")
        meta:set_string("mb_accounted_at", "")
        return true, "unformed"
    end
    if record.busy then return false, "busy" end
    for _, key in ipairs(record.footprint) do
        if name and core.is_protected(core.get_position_from_hash(key), name) then return false, "protected" end
    end
    update_state(record, "unformed")
    if available_controller(record) then
        stop(record)
        callback(record, "on_unform")
    end
    restore_visuals(record)
    local current = get_node(pos)
    if current and not visual.variants[current.name] and identity_matches(record, meta) then clear_member(meta) end
    update_endpoints(record)
    release(record)
    return true, "unformed"
end

function mb.get_state(pos)
    local record = at(pos)
    if record then return record.state end
    local node = get_node(pos)
    if node and controllers[node.name] then
        local meta = core.get_meta(pos)
        return (meta:get_string("mb_id") == "" or meta:get_string("mb_state") == "unformed")
            and "unformed" or "invalid"
    end
end

function mb.get_instance(pos)
    local record = at(pos)
    if record then
        return {
            id = record.id, pos = vector.copy(record.pos), generation = record.generation,
            definition = record.definition, version = record.version, rotation = record.rotation,
            state = record.state, owner = record.owner, reason = record.reason,
        }
    end
end

function mb.get_controller(pos)
    local record = at(pos)
    if not record or not available_controller(record) then return end
    if not vector.equals(record.pos, pos) then
        local member = record.by_position[hash(pos)]
        local node = get_node(pos)
        if not member or member.role == "air" or not node or
                (visual.variants[node.name] and not visual.matches(record, member, node, core.get_meta(pos)))
                or table.indexof(member.nodes, mb.base_node(node.name)) == -1
                or not binding_matches(record, member, core.get_meta(pos)) then return end
    end
    return vector.copy(record.pos), mb.get_instance(pos)
end

function mb.get_members(pos)
    local record = at(pos)
    return record and table.copy(record.members) or {}
end

function mb.get_ports(pos)
    local record = at(pos)
    return record and table.copy(record.ports) or {}
end

local function operational(record)
    if not record or record.busy or record.state ~= "formed" or not available_controller(record)
            or not core.compare_block_status(record.pos, "active") then return false end
    for _, pos in pairs(record.blocks) do
        if not get_node(pos) then return false end
    end
    return true
end

function mb.is_operational(pos)
    local record = at(pos)
    return record ~= nil and mb.refresh(record.pos) == "formed" and operational(record)
end

function mb.get_port(pos)
    local record = at(pos)
    if not operational(record) then return end
    local port = record.by_position[hash(pos)]
    local node = port and port.port_id and get_node(pos)
    if not node then return end
    local meta = core.get_meta(pos)
    if visual.variants[node.name] then
        if not visual.matches(record, port, node, meta) then return end
    elseif node.name ~= port.nodes[1] or (port.visuals and port.visuals[node.name])
            or not integer(node.param2, 0, 3)
            or not vector.equals(facedir(node.param2, "front"), port.direction)
            or not binding_matches(record, port, meta) then return end
    local result = table.copy(port)
    result.controller = vector.copy(record.pos)
    result.instance_id, result.generation = record.id, record.generation
    if roles[port.role] == "energy" then
        result.energy = table.copy(definitions[record.definition].energy)
        result.owner_id = record.uid
    end
    return result
end

-- A batch shares integrity checks across both ports of the same controller.
-- A fresh batch is used when the energy scheduler revalidates its allocations.
function mb.get_energy_port(pos, verification)
    local record = at(pos)
    if not record then return end
    if verification then
        if verification[record] == nil then verification[record] = mb.refresh(record.pos) == "formed" end
        if not verification[record] then return end
    end
    local port = mb.get_port(pos)
    if not port or not port.energy then return end
    local enabled, failed = callback(record, "energy_enabled")
    if failed then
        mb.invalidate(record.pos, "callback_failed")
        return
    end
    port.enabled = enabled
    return port
end

function mb.accept_item(port, stack)
    local record = at(port.pos)
    if not operational(record) or record.id ~= port.instance_id or record.generation ~= port.generation then
        return false
    end
    local accepted, failed = callback(record, "accept_item", port, ItemStack(stack))
    if failed then mb.invalidate(record.pos, "callback_failed") end
    return accepted
end

function mb.resource_changed(pos, event, ...)
    local record = at(pos)
    if operational(record) and not callback(record, event, ...) then mb.invalidate(pos, "callback_failed") end
end

function mb.set_active(pos, active)
    local node = get_node(pos)
    local def = node and controllers[node.name]
    if not def or (active and mb.get_state(pos) ~= "formed") then return false end
    local variant = visual.variants[node.name]
    if def.formed_controller and not variant then return not active end
    local name
    if variant then
        local record = at(pos)
        if not record or not available_controller(record) then return false end
        name = active and variant.active or variant.idle
    else
        name = active and def.active_controller or def.controller
    end
    if name and node.name ~= name then
        node.name = name
        core.swap_node(pos, node)
    end
    return true
end

function mb.notify_node_changed(pos)
    local record = at(pos)
    if not record or record.state == "invalid" or record.busy then return end
    local result = inspect(record.pos, {bindings = true, require_visuals = record.state == "formed"})
    if result.damaged then
        mb.invalidate(pos, result.damage_reason)
    elseif not result.valid then
        suspend(record)
    end
end

function mb.node_removed(pos)
    local record = at(pos)
    if not record then return end
    if vector.equals(record.pos, pos) then
        mb.invalidate(pos, "invalid_controller")
        update_endpoints(record)
        release(record)
    else
        mb.invalidate(pos, "missing_node")
    end
end

function mb.node_kind(name)
    if controllers[name] then return "controller" end
    if adapters[mb.base_node(name)] then return "port" end
end

function mb.rotate(pos, player)
    local node = get_node(pos)
    local name = player_name(player)
    if not node or not mb.node_kind(node.name) then return false, "invalid_controller" end
    if name and core.is_protected(pos, name) then return false, "protected" end
    if visual.variants[node.name] then return false, "restoration_pending" end
    if at(pos) or (controllers[node.name] and mb.get_state(pos) ~= "unformed") then
        return false, "already_claimed"
    end
    node.param2 = (node.param2 + 1) % 4
    core.swap_node(pos, node)
    local adapter = adapters[node.name]
    if adapter and adapter.refresh then adapter.refresh(pos) end
    return true
end

function mb.can_access(pos, player)
    local name = player_name(player)
    local player_pos = player and player:get_pos()
    return name and player_pos and vector.distance(pos, player_pos) <= 8 and not core.is_protected(pos, name)
end

function mb.controller_details(pos)
    local node = get_node(pos)
    local def = node and controllers[node.name]
    if not def then return end
    local meta = core.get_meta(pos)
    local input_tier, output_tier
    for _, cell in ipairs(def.cells) do
        if cell.symbol.role == "energy_input" then input_tier = cell.symbol.tier end
        if cell.symbol.role == "energy_output" then output_tier = cell.symbol.tier end
    end
    local tier = input_tier or output_tier
    if input_tier and output_tier and input_tier ~= output_tier then tier = nil end
    local record = at(pos)
    return {
        description = def.description, size = vector.copy(def.size), rotation = node.param2,
        construction_hint = def.construction_hint,
        tier = tier, uid = meta:get_string("mb_uid"), state = mb.get_state(pos),
        input_tier = input_tier, output_tier = output_tier,
        instance_id = record and record.id, generation = record and record.generation,
        energy = meta:get_int("energy"), capacity = def.energy and def.energy.capacity,
        restoration_pending = visual.variants[node.name] ~= nil and mb.get_state(pos) ~= "formed"
            and mb.get_state(pos) ~= "suspended",
        strict_sessions = def.formed_variants ~= nil,
        views_resources = def.callbacks.describe_resources ~= nil,
        cancel_amount = def.callbacks.cancel_amount and def.callbacks.cancel_amount(pos),
        can_cancel = def.callbacks.cancel_work ~= nil,
        can_recover = def.callbacks.recover_resources ~= nil,
        recover_formed = def.recover_formed == true,
        recovery_state = def.callbacks.recovery_state and def.callbacks.recovery_state(pos),
    }
end

function mb.maintenance(pos, player, action, confirmed)
    if not mb.can_access(pos, player) then return end
    local node = get_node(pos)
    local def = node and controllers[node.name]
    if not def then return end
    local may_recover = action == "recover_resources" and def.recover_formed
    if action ~= "describe_resources" and not may_recover and mb.get_state(pos) == "formed" then return end
    local events = {describe_resources = true, cancel_work = true, recover_resources = true}
    local fn = events[action] and def.callbacks[action]
    if not fn then return end
    local ok, value = pcall(fn, vector.copy(pos), player, confirmed)
    if ok then return value end
    core.log("error", "[Luantorio] Multiblock maintenance callback failed: " .. tostring(value))
    return mb.describe("callback_failed")
end

local function can_dig(pos, player, def, original)
    if not mb.can_access(pos, player) or mb.get_state(pos) == "formed"
            or visual.variants[core.get_node(pos).name] then return false end
    if luantorio.fluids.has_contents(pos) then return false end
    local meta = core.get_meta(pos)
    if meta:get_int("energy") ~= 0 or meta:get_float("work_progress") ~= 0 then return false end
    local inv = meta:get_inventory()
    for list in pairs(inv:get_lists()) do
        if not inv:is_empty(list) then return false end
    end
    local can_remove = def.callbacks.can_dismantle
    if can_remove then
        local ok, yes = pcall(can_remove, pos, player)
        if not ok or not yes then return false end
    end
    local caps = player:get_wielded_item():get_tool_capabilities()
    return caps and caps.groupcaps and caps.groupcaps.cracky and (not original or original(pos, player))
end

local function wrap_controller(name, def)
    local node = core.registered_nodes[name]
    local previous = {
        on_construct = node.on_construct, on_destruct = node.on_destruct, on_timer = node.on_timer,
        can_dig = node.can_dig, take = node.allow_metadata_inventory_take,
        put = node.allow_metadata_inventory_put, move = node.allow_metadata_inventory_move,
    }
    local groups = table.copy(node.groups)
    groups.luantorio_multiblock_member = 1
    core.override_item(name, {
        groups = groups,
        on_construct = function(pos)
            local meta = core.get_meta(pos)
            meta:set_string("mb_uid", allocate("controller_"))
            meta:set_string("mb_state", "unformed")
            if previous.on_construct then previous.on_construct(pos) end
        end,
        on_destruct = function(pos)
            mb.node_removed(pos)
            if mb.ui then mb.ui.close(pos) end
            if previous.on_destruct then previous.on_destruct(pos) end
        end,
        on_timer = function(pos, elapsed, current, timeout)
            local record = at(pos)
            if not record or record.state ~= "formed" or not mb.is_operational(pos) then return false end
            checkpoint(record)
            if not previous.on_timer then return false end
            local ok, again = pcall(previous.on_timer, pos, elapsed, current, timeout)
            if not ok then
                core.log("error", "[Luantorio] Multiblock timer failed: " .. tostring(again))
                mb.invalidate(pos, "callback_failed")
                return false
            end
            return again == true and operational(record)
        end,
        on_rightclick = function(pos, _, player, stack)
            if not mb.can_access(pos, player) then return stack end
            if mb.is_operational(pos) and def.callbacks.open_ui then
                local record = at(pos)
                if not callback(record, "open_ui", player) then
                    mb.invalidate(pos, "callback_failed")
                    if mb.ui then mb.ui.open(pos, player) end
                end
            elseif mb.ui then
                mb.ui.open(pos, player)
            end
            return stack
        end,
        on_rotate = function() return false end,
        can_dig = function(pos, player) return can_dig(pos, player, def, previous.can_dig) end,
        allow_metadata_inventory_take = function(pos, list, index, stack, player)
            if not mb.can_access(pos, player) then return 0 end
            if mb.ui and mb.ui.can_take(pos, player) then
                return stack:get_count()
            end
            if mb.is_operational(pos) and previous.take then
                return previous.take(pos, list, index, stack, player)
            end
            return 0
        end,
        allow_metadata_inventory_put = function(pos, list, index, stack, player)
            if not mb.can_access(pos, player) or not mb.is_operational(pos) then return 0 end
            return previous.put and previous.put(pos, list, index, stack, player) or 0
        end,
        allow_metadata_inventory_move = function(pos, from, from_index, to, to_index, count, player)
            if not mb.can_access(pos, player) or not mb.is_operational(pos) then return 0 end
            return previous.move and previous.move(pos, from, from_index, to, to_index, count, player) or 0
        end,
    })
end

local function definition_ready(def)
    for _, cell in ipairs(def.cells) do
        local symbol = cell.symbol
        for _, name in ipairs(symbol.nodes) do
            if not core.registered_nodes[name]
                    or (visual.variants[name] and symbol.role ~= "controller") then return false end
            local adapter = adapters[name]
            if roles[symbol.role] and (not adapter or not adapter.roles[symbol.role]) then return false end
            if symbol.role == "casing" and (controllers[name] or adapter) then return false end
            if roles[symbol.role] == "energy" then
                if not def.energy or (adapter.tier and symbol.tier ~= adapter.tier) then return false end
            end
            if roles[symbol.role] == "fluid" then
                for _, controller in ipairs(def.controller_names) do
                    if not luantorio.fluids.has_tank(mb.base_node(controller), symbol.tank_id) then return false end
                end
            end
        end
    end
    return true
end

local function restore()
    local saved = storage:get_string("multiblock_structures")
    if saved == "" or saved == "null" then return end
    local records = core.parse_json(saved)
    if type(records) ~= "table" then
        core.log("warning", "[Luantorio] Invalid multiblock registry. Orphan bindings will be rejected.")
        return
    end
    local ids = {}
    for id in pairs(records) do table.insert(ids, id) end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local record = records[id]
        local pos = type(record) == "table" and record.pos
        if type(record) == "table" and type(pos) == "table" and integer(pos.x, -32768, 32767)
                and integer(pos.y, -32768, 32767) and integer(pos.z, -32768, 32767)
                and type(record.footprint) == "table" and #record.footprint <= 512
                and integer(record.version, 1, 2147483647) and integer(record.generation, 1, 2147483647)
                and integer(record.rotation, 0, 3) and type(record.uid) == "string"
                and type(record.definition) == "string" then
            local keys, valid = {}, true
            for _, key in ipairs(record.footprint) do
                if not integer(key, 0, 281474976710655) or keys[key] then valid = false; break end
                keys[key] = true
            end
            if valid and keys[hash(pos)] then
                record.id = id
                if record.state == "formed" or record.state == "suspended" then
                    record.state = "suspended"
                else
                    record.state = "invalid"
                end
                record.owner = type(record.owner) == "string" and record.owner or ""
                local serial = tonumber(id:match("^mb_(%d+)$")) or 0
                next_id = math.max(next_id, serial + 1, (tonumber(record.uid:match("^controller_(%d+)$")) or 0) + 1)
                add(record)
            else
                core.log("warning", "[Luantorio] Ignored damaged multiblock footprint " .. id)
            end
        else
            core.log("warning", "[Luantorio] Ignored damaged multiblock record " .. id)
        end
    end
end

local recovery = {}
core.register_lbm({
    name = "luantorio:recover_multiblock",
    nodenames = {"group:luantorio_multiblock_member"},
    run_at_every_load = true,
    action = function(pos, node)
        local record = at(pos)
        local meta = core.get_meta(pos)
        if visual.variants[node.name] then
            if not record or record.state == "invalid" then
                if cleanup_visual(pos) == "pending" then visual.enqueue(pos) end
            end
        elseif controllers[node.name] then
            if meta:get_string("mb_uid") == "" then meta:set_string("mb_uid", allocate("controller_")) end
            if not record and meta:get_string("mb_id") ~= "" then
                meta:set_string("mb_state", "invalid")
                meta:set_string("mb_reason", "binding_mismatch")
                core.get_node_timer(pos):stop()
            end
        elseif meta:get_string("mb_id") ~= "" then
            local owner = instances[meta:get_string("mb_id")]
            if not owner or record ~= owner then clear_member(meta) end
        end
        if record and not recovery[record.id] then
            recovery[record.id] = true
            core.after(0, function()
                recovery[record.id] = nil
                if instances[record.id] == record then mb.refresh(record.pos) end
            end)
        end
    end,
})

core.register_on_mods_loaded(function()
    local failed = {}
    for name, variant in pairs(visual.variants) do
        if not visual.install(name, variant, mb) then failed[variant.definition] = true end
    end
    for _, def in pairs(definitions) do
        def.ready = not failed[def.id] and definition_ready(def)
        for _, name in ipairs(def.controller_names) do
            if core.registered_nodes[name] then wrap_controller(name, def) end
        end
    end
    restore()
end)

core.register_on_placenode(function(pos) mb.notify_node_changed(pos) end)
core.register_on_dignode(function(pos) mb.notify_node_changed(pos) end)

local elapsed, cursor = 0, 0
core.register_globalstep(function(dtime)
    elapsed = elapsed + dtime
    if elapsed < 0.25 then return end
    elapsed = 0
    visual.retry(cleanup_visual)
    for _ = 1, math.min(4, #order) do
        cursor = cursor % #order + 1
        local record = order[cursor]
        if mb.refresh(record.pos) == "formed" then checkpoint(record) end
    end
end)
