-- api_storage.lua
luantorio = luantorio or {}
luantorio.storage = {}

local S = core.get_translator("luantorio")
local empty_stack_meta = ItemStack():get_meta()

local function is_plain_stack(stack)
    return stack:get_wear() == 0 and stack:get_meta():equals(empty_stack_meta)
end

luantorio.storage.is_plain_stack = is_plain_stack

-- Constants for Cache network limits
luantorio.CACHE_CAPACITY = 5000
luantorio.MAX_NETWORK_SIZE = 100 -- Maximum connected caches in one network (500,000 items)

local NEIGHBOR_DIRS = {
    {x =  1, y =  0, z =  0},
    {x = -1, y =  0, z =  0},
    {x =  0, y =  1, z =  0},
    {x =  0, y = -1, z =  0},
    {x =  0, y =  0, z =  1},
    {x =  0, y =  0, z = -1},
}

function luantorio.storage.is_cache(name)
    return core.get_item_group(name, "luantorio_cache") > 0
end

local is_cache = luantorio.storage.is_cache

local function is_generator(name)
    return name == "luantorio:solid_generator" or name == "luantorio:solid_generator_active"
end

local function get_cache_node(pos)
    local node = core.get_node(pos)
    if node.name == "ignore" then
        core.load_area(pos)
        node = core.get_node(pos)
    end
    return node
end

-- Oversized physical components use local storage until split into smaller ones.
-- Discover independent of item type so every access point makes the same choice.
function luantorio.storage.get_cache_component(start_pos, limit, strict)
    local queue = {start_pos}
    local visited = {[core.hash_node_position(start_pos)] = true}
    local head = 1
    while head <= #queue do
        if limit and #queue > limit then return nil end
        local pos = queue[head]
        head = head + 1
        for _, dir in ipairs(NEIGHBOR_DIRS) do
            local neighbor = vector.add(pos, dir)
            local hash = core.hash_node_position(neighbor)
            if not visited[hash] then
                visited[hash] = true
                local node = get_cache_node(neighbor)
                if strict and node.name == "ignore" then return nil, "unavailable_map" end
                if is_cache(node.name) then
                    queue[#queue + 1] = neighbor
                end
            end
        end
    end
    return queue
end

-- Breadth-First Search (BFS) to find all connected Caches of the same item type
function luantorio.storage.get_cache_network(start_pos, forced_item, strict)
    local start_node = core.get_node(start_pos)
    if not is_cache(start_node.name) then
        return {}, "", 0, 0
    end

    local component, reason = luantorio.storage.get_cache_component(start_pos, luantorio.MAX_NETWORK_SIZE, strict)
    if reason then return {}, "", 0, 0, reason end
    if not component then
        local meta = core.get_meta(start_pos)
        local item = meta:get_string("item_name")
        if forced_item and forced_item ~= "" and item ~= "" and item ~= forced_item then
            return {}, "", 0, 0
        end
        return {start_pos}, item, meta:get_int("item_count"), luantorio.CACHE_CAPACITY
    end

    local visited = {}
    local queue = {start_pos}
    local network = {}
    local total_items = 0
    local network_item = forced_item or ""

    visited[core.hash_node_position(start_pos)] = true

    -- If no target item is forced, deduce it from the starting node
    if network_item == "" then
        local meta = core.get_meta(start_pos)
        network_item = meta:get_string("item_name")
    end

    local head = 1
    while head <= #queue and #network < luantorio.MAX_NETWORK_SIZE do
        local current_pos = queue[head]
        head = head + 1

        local node = core.get_node(current_pos)
        if is_cache(node.name) then
            local meta = core.get_meta(current_pos)
            local c_item = meta:get_string("item_name")
            local c_count = meta:get_int("item_count")

            -- If network is empty but we found an item, assimilate the network to this item
            if network_item == "" and c_item ~= "" then
                network_item = c_item
            end

            -- Only connect if the node is empty or matches the network's item type
            if c_item == "" or c_item == network_item or network_item == "" then
                table.insert(network, current_pos)
                total_items = total_items + c_count

                for _, dir in ipairs(NEIGHBOR_DIRS) do
                    local npos = vector.add(current_pos, dir)
                    local hash = core.hash_node_position(npos)
                    if not visited[hash] then
                        local nnode = core.get_node(npos)
                        if is_cache(nnode.name) then
                            visited[hash] = true
                            table.insert(queue, npos)
                        end
                    end
                end
            end
        end
    end

    -- Sort deterministically so sequential filling always uses the same node order
    table.sort(network, function(a, b)
        return core.hash_node_position(a) < core.hash_node_position(b)
    end)

    local total_capacity = #network * luantorio.CACHE_CAPACITY
    return network, network_item, total_items, total_capacity
end

-- Distributes items across the network and updates metadata only when changed
function luantorio.storage.set_cache_network(network, item_name, new_total)
    if #network == 0 then return end

    local capacity = #network * luantorio.CACHE_CAPACITY
    local remaining = new_total

    local display_name
    if new_total <= 0 or item_name == "" then
        display_name = S("Empty")
        item_name = ""
        new_total = 0
    else
        local def = core.registered_items[item_name]
        display_name = (def and def.description and def.description ~= "")
            and def.description:match("^[^\n]+")
            or item_name
    end

    local infotext = S("Cache: @1 (@2/@3)", display_name, new_total, capacity)

    local type_changed = false
    for _, pos in ipairs(network) do
        local meta = core.get_meta(pos)
        local store_amount = math.min(remaining, luantorio.CACHE_CAPACITY)
        remaining = remaining - store_amount

        local node_item = store_amount > 0 and item_name or ""

        if meta:get_int("item_count") ~= store_amount then
            meta:set_int("item_count", store_amount)
        end
        if meta:get_string("item_name") ~= node_item then
            meta:set_string("item_name", node_item)
            luantorio.update_cache_icon(pos)
            type_changed = true
        end
        if meta:get_string("infotext") ~= infotext then
            meta:set_string("infotext", infotext)
        end
    end
    if type_changed then luantorio.queue_cache_texture_update(network[1]) end
end

-- Attempts to insert items into any luantorio storage container or virtual pipeline
-- Automation passes source_pos so machines can enforce their input faces.
function luantorio.storage.insert(pos, item_name, count, source_pos)
    if count <= 0 or item_name == "" then return 0 end

    local node = core.get_node(pos)
    if node.name == "ignore" then return count end
    if source_pos and luantorio.conveyor.connection_problem(core.get_node(source_pos).name, node.name) then
        return count
    end

    if luantorio.multiblock and luantorio.multiblock.node_kind(node.name) == "port" then
        local offered = math.min(count, 65535)
        local stack = ItemStack(item_name .. " " .. offered)
        local leftover = luantorio.multiblock.insert_stack(pos, stack, source_pos)
        return count - offered + leftover:get_count()
    elseif is_cache(node.name) then
        local net, net_item, net_count, net_cap = luantorio.storage.get_cache_network(pos, item_name)
        if #net > 0 and (net_item == "" or net_item == item_name) then
            local free_space = net_cap - net_count
            local to_insert = math.min(count, free_space)
            if to_insert > 0 then
                luantorio.storage.set_cache_network(net, item_name, net_count + to_insert)
            end
            return count - to_insert
        end
        return count

    elseif node.name == "luantorio:strongbox" then
        local meta = core.get_meta(pos)
        local inv = meta:get_inventory()
        local leftover = inv:add_item("main", ItemStack(item_name .. " " .. count))
        return leftover:get_count()

    elseif is_generator(node.name) then
        if source_pos and luantorio.conveyor.get_neighbor_role(pos, source_pos) ~= "machine_input" then
            return count
        end
        local leftover = luantorio.insert_generator_fuel(pos, ItemStack(item_name .. " " .. count))
        return leftover:get_count()

    elseif luantorio.machines.nodes[node.name] then
        local leftover = luantorio.machines.insert(pos, node, source_pos, ItemStack(item_name .. " " .. count))
        return leftover:get_count()

    elseif luantorio.logistics and luantorio.logistics.inserters[node.name] then
        return luantorio.logistics.inserters[node.name](pos, node, item_name, count, source_pos)

    elseif luantorio.lifts and luantorio.lifts.is_lift(node.name) then
        return luantorio.lifts.insert_at(pos, item_name, count, source_pos)

    elseif luantorio.conveyor.is_conveyor(node.name) then
        return luantorio.conveyor.insert_at(pos, item_name, count, source_pos)
    end

    return count
end

function luantorio.storage.insert_cache_stack(pos, stack)
    if stack:is_empty() then return stack end
    if not is_plain_stack(stack) then return stack end
    stack:set_count(luantorio.storage.insert(pos, stack:get_name(), stack:get_count()))
    return stack
end

-- Extracts items from any luantorio storage container or conveyor
function luantorio.storage.extract(pos, item_name, count, target_pos)
    if count <= 0 or item_name == "" then return 0 end

    local node = core.get_node(pos)
    if node.name == "ignore" then return 0 end

    if luantorio.multiblock and luantorio.multiblock.node_kind(node.name) == "port" then
        return luantorio.multiblock.extract_stack(pos, count, target_pos, item_name, true):get_count()
    elseif is_cache(node.name) then
        local net, net_item, net_count = luantorio.storage.get_cache_network(pos)
        if net_item == item_name and net_count > 0 then
            local to_take = math.min(count, net_count)
            luantorio.storage.set_cache_network(net, item_name, net_count - to_take)
            return to_take
        end
        return 0

    elseif node.name == "luantorio:strongbox" then
        local meta = core.get_meta(pos)
        local inv = meta:get_inventory()
        local taken = inv:remove_item("main", ItemStack(item_name .. " " .. count))
        return taken:get_count()
    end

    return 0
end

-- Extracts ANY available item from the storage (useful for auto-pulling conveyors)
-- Returns: item_name, extracted_count (or nil, 0 if empty/failed)
function luantorio.storage.extract_any(pos, max_count, target_pos)
    if max_count <= 0 then return nil, 0 end

    local node = core.get_node(pos)
    if node.name == "ignore" then return nil, 0 end

    local extractors = luantorio.logistics and luantorio.logistics.extractors
    local extractor = extractors and extractors[node.name]
    if extractor then
        return extractor(pos, node, max_count, target_pos)
    elseif luantorio.multiblock and luantorio.multiblock.node_kind(node.name) == "port" then
        local stack = luantorio.multiblock.extract_stack(pos, max_count, target_pos, nil, true)
        if not stack:is_empty() then return stack:get_name(), stack:get_count() end
    elseif is_cache(node.name) then
        local net, net_item, net_count = luantorio.storage.get_cache_network(pos)
        if net_item ~= "" and net_count > 0 then
            local to_take = math.min(max_count, net_count)
            luantorio.storage.set_cache_network(net, net_item, net_count - to_take)
            return net_item, to_take
        end

    elseif luantorio.machines.nodes[node.name] then
        if target_pos and luantorio.conveyor.get_neighbor_role(pos, target_pos) ~= "machine_output" then
            return nil, 0
        end
        local inv = core.get_meta(pos):get_inventory()
        local stack = inv:get_stack("dst", 1)
        if not stack:is_empty() and is_plain_stack(stack) then
            local taken = stack:take_item(max_count)
            inv:set_stack("dst", 1, stack)
            if not inv:is_empty("src") then luantorio.machines.wake(pos) end
            return taken:get_name(), taken:get_count()
        end

    elseif node.name == "luantorio:strongbox" then
        local meta = core.get_meta(pos)
        local inv = meta:get_inventory()
        local size = inv:get_size("main")

        for i = 1, size do
            local stack = inv:get_stack("main", i)
            if not stack:is_empty() and is_plain_stack(stack) then
                local item_name = stack:get_name()
                local to_take = math.min(max_count, stack:get_count())
                local taken = stack:take_item(to_take)
                inv:set_stack("main", i, stack)
                return taken:get_name(), taken:get_count()
            end
        end
    end

    return nil, 0
end

-- Prepare a direct plain-item exchange and expose both sides for verification.
-- With an item name, select(name, space) chooses the deposit count. Otherwise
-- select(name, available) chooses a withdrawal from a compatible stack.
function luantorio.storage.prepare_container_transfer(pos, item, select, authorized)
    local node = core.get_node(pos)
    if node.name == "ignore" then return nil, "unavailable_map" end
    local function plan(name, amount, changes, read, write)
        if amount == 0 then return end
        local function matches(side)
            for _, change in ipairs(changes) do
                if not authorized(change.pos) or read(change) ~= change[side] then return false end
            end
            return true
        end
        return {
            item = name, amount = amount, changes = changes, matches = matches,
            write = function(side, expected)
                if not matches(expected) then return false end
                for _, change in ipairs(changes) do write(change, change[side]) end
                return matches(side)
            end,
        }
    end
    if is_cache(node.name) then
        local net, name, total, capacity, reason = luantorio.storage.get_cache_network(pos, item, true)
        if reason then return nil, reason end
        name = item or name
        if #net == 0 or name == "" then return end
        local amount = select(name, item and capacity - total or total)
        if amount == 0 then return end
        local remaining, changes = total + (item and amount or -amount), {}
        for _, member in ipairs(net) do
            if not authorized(member) then return nil, "access_denied" end
            local meta = core.get_meta(member)
            local after = math.min(remaining, luantorio.CACHE_CAPACITY)
            changes[#changes + 1] = {pos = member, name = core.get_node(member).name,
                before = meta:get_string("item_name") .. " " .. meta:get_int("item_count"),
                after = (after > 0 and name or "") .. " " .. after}
            remaining = remaining - after
        end
        return plan(name, amount, changes, function(change)
            if core.get_node(change.pos).name ~= change.name then return end
            local meta = core.get_meta(change.pos)
            return meta:get_string("item_name") .. " " .. meta:get_int("item_count")
        end, function(change, value)
            local stored, count = value:match("^(.*) (%d+)$")
            luantorio.storage.set_cache_network({change.pos}, stored, tonumber(count))
        end)
    elseif node.name == "luantorio:strongbox" then
        local inv = core.get_meta(pos):get_inventory()
        local function get_plan(name, amount, changes)
            return plan(name, amount, changes, function(change)
                if core.get_node(pos).name ~= node.name then return end
                return inv:get_stack("main", change.index):to_string()
            end, function(change, value)
                inv:set_stack("main", change.index, value)
            end)
        end
        if not item then
            for index, stack in ipairs(inv:get_list("main") or {}) do
                if not stack:is_empty() and is_plain_stack(stack) then
                    local name, before = stack:get_name(), stack:to_string()
                    local amount = select(name, stack:get_count())
                    if amount > 0 then
                        stack:take_item(amount)
                        return get_plan(name, amount,
                            {{pos = pos, index = index, before = before, after = stack:to_string()}})
                    end
                end
            end
            return
        end
        local source = ItemStack(item)
        local amount = select(item, source:get_stack_max())
        local left, changes = amount, {}
        local stacks = inv:get_list("main") or {}
        for _, empty_pass in ipairs({false, true}) do
            for index, stack in ipairs(stacks) do
                if stack:is_empty() == empty_pass and
                        (empty_pass or (stack:get_name() == item and is_plain_stack(stack))) then
                    source:set_count(left)
                    local before = stack:to_string()
                    local remainder = stack:add_item(source):get_count()
                    if remainder < left then
                        changes[#changes + 1] = {pos = pos, index = index, before = before, after = stack:to_string()}
                        left = remainder
                        if left == 0 then return get_plan(item, amount, changes) end
                    end
                end
            end
        end
        return get_plan(item, amount - left, changes)
    end
end
