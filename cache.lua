-- cache.lua
local S = core.get_translator("luantorio")
local cache_icons = {}
local is_cache = luantorio.storage.is_cache
local cache_names = {[0] = "luantorio:cache"}
local facedir_up = {
    vector.new(0, 1, 0), vector.new(0, 0, 1), vector.new(0, 0, -1),
    vector.new(1, 0, 0), vector.new(-1, 0, 0), vector.new(0, -1, 0),
}
local pending_textures = {}

local function refresh_cache_textures()
    local positions = pending_textures
    pending_textures = {}
    local visited = {}

    for key, start_pos in pairs(positions) do
        if not visited[key] then
            if core.get_node(start_pos).name == "ignore" then core.load_area(start_pos) end
            if is_cache(core.get_node(start_pos).name) then
                local component = luantorio.storage.get_cache_component(start_pos)
                local members = {}
                local oversized = #component > luantorio.MAX_NETWORK_SIZE
                local first_item
                local mixed = false
                for _, pos in ipairs(component) do
                    local hash = core.hash_node_position(pos)
                    visited[hash] = true
                    local item = core.get_meta(pos):get_string("item_name")
                    members[hash] = {node = core.get_node(pos), item = item}
                    if item ~= "" then
                        mixed = mixed or (first_item ~= nil and first_item ~= item)
                        first_item = first_item or item
                    end
                end

                if not oversized and mixed then
                    for _, pos in ipairs(component) do
                        local member = members[core.hash_node_position(pos)]
                        if member.item == "" then
                            local _, item = luantorio.storage.get_cache_network(pos)
                            member.item = item
                        end
                    end
                end

                for _, pos in ipairs(component) do
                    local member = members[core.hash_node_position(pos)]
                    local node = member.node
                    local mask = 0
                    local facedir = node.param2 % 32
                    local up = facedir_up[math.floor(facedir / 4) + 1]
                    if not oversized and up then
                        local right = vector.cross(up, core.facedir_to_dir(facedir))
                        local edges = {vector.multiply(right, -1), right, up, vector.multiply(up, -1)}
                        for index, edge in ipairs(edges) do
                            local neighbor = members[core.hash_node_position(vector.add(pos, edge))]
                            if neighbor and neighbor.node.param2 % 32 == facedir
                                    and (not mixed or neighbor.item == member.item) then
                                mask = mask + 2 ^ (index - 1)
                            end
                        end
                    end
                    local name = cache_names[mask]
                    if node.name ~= name then
                        node.name = name
                        core.swap_node(pos, node)
                    end
                end
            end
        end
    end
end

function luantorio.queue_cache_texture_update(pos)
    if next(pending_textures) == nil then core.after(0, refresh_cache_textures) end
    pending_textures[core.hash_node_position(pos)] = vector.new(pos)
end

local function position_icon(object, pos, facedir)
    -- The Cache front uses the -Z tile.
    local front = vector.multiply(core.facedir_to_dir(facedir), -1)
    object:set_pos(vector.add(pos, vector.multiply(front, 0.56)))
    object:set_rotation(vector.dir_to_rotation(front))
end

core.register_entity("luantorio:cache_icon", {
    initial_properties = {
        visual = "item",
        visual_size = {x = 0.26, y = 0.26, z = 0.06},
        physical = false,
        pointable = false,
        static_save = false,
    },

    on_step = function(self, dtime)
        if not self.cache_pos then return end
        self.check_time = (self.check_time or 0) + dtime
        if self.check_time < 1 then return end
        self.check_time = 0

        local node = core.get_node(self.cache_pos)
        if node.name == "ignore" then return end
        if not is_cache(node.name) then
            self.object:remove()
        elseif node.param2 ~= self.facedir then
            self.facedir = node.param2
            position_icon(self.object, self.cache_pos, self.facedir)
            luantorio.queue_cache_texture_update(self.cache_pos)
        end
    end,

    on_deactivate = function(self)
        if self.cache_key and cache_icons[self.cache_key] == self.object then
            cache_icons[self.cache_key] = nil
        end
    end,
})

local function remove_cache_icon(pos)
    local key = core.hash_node_position(pos)
    local object = cache_icons[key]
    if object then
        cache_icons[key] = nil
        object:remove()
    end
end

function luantorio.update_cache_icon(pos)
    local node = core.get_node(pos)
    if not is_cache(node.name) then return end

    local item = core.get_meta(pos):get_string("item_name")
    if item == "" or not core.registered_items[item] then
        remove_cache_icon(pos)
        return
    end

    local key = core.hash_node_position(pos)
    local object = cache_icons[key]
    if not object then
        object = core.add_entity(pos, "luantorio:cache_icon")
        if not object then return end
        cache_icons[key] = object
    end

    local icon = object:get_luaentity()
    icon.cache_key = key
    icon.cache_pos = vector.new(pos)
    icon.facedir = node.param2
    object:set_properties({wield_item = item})
    position_icon(object, pos, node.param2)
end

core.register_lbm({
    name = "luantorio:restore_cache_icon",
    nodenames = {"group:luantorio_cache"},
    run_at_every_load = true,
    action = function(pos)
        luantorio.update_cache_icon(pos)
        luantorio.queue_cache_texture_update(pos)
    end,
})

-- Track last click time (in microseconds) and node hash for double-click mass deposit
local last_click_data = {}

core.register_on_leaveplayer(function(player)
    if player then
        last_click_data[player:get_player_name()] = nil
    end
end)

local NEIGHBOR_DIRS = {
    {x =  1, y =  0, z =  0},
    {x = -1, y =  0, z =  0},
    {x =  0, y =  1, z =  0},
    {x =  0, y = -1, z =  0},
    {x =  0, y =  0, z =  1},
    {x =  0, y =  0, z = -1},
}

-- Helper function to give items to player, prioritizing active hotbar slot
local function give_item_to_player(player, itemstack)
    local inv = player:get_inventory()
    local wield_index = player:get_wield_index()
    local wield_stack = inv:get_stack("main", wield_index)
    local item_name = itemstack:get_name()
    local count = itemstack:get_count()

    if wield_stack:is_empty() or wield_stack:get_name() == item_name then
        local leftover_stack = wield_stack:add_item(itemstack)
        inv:set_stack("main", wield_index, wield_stack)
        if leftover_stack:is_empty() then
            return 0
        end
        count = leftover_stack:get_count()
        itemstack:set_count(count)
    end

    if count > 0 then
        local leftover_stack = inv:add_item("main", itemstack)
        return leftover_stack:get_count()
    end

    return 0
end

local cache_def
cache_def = {
    description = S("Cache"),
    tiles = {
        "luantorio_cache_top.png", "luantorio_cache_bottom.png",
        "luantorio_cache_side.png", "luantorio_cache_side.png",
        "luantorio_cache_side.png", "luantorio_cache_front.png"
    },
    paramtype2 = "facedir",
    groups = {cracky = 2, luantorio_cache = 1},

    on_construct = function(pos)
        local meta = core.get_meta(pos)
        meta:set_string("item_name", "")
        meta:set_int("item_count", 0)

        -- Form connection with adjacent caches and update capacities dynamically
        local net, net_item, net_count = luantorio.storage.get_cache_network(pos)
        luantorio.storage.set_cache_network(net, net_item, net_count)
        luantorio.queue_cache_texture_update(pos)
    end,

    after_place_node = function(pos, placer, itemstack, pointed_thing)
        if luantorio.conveyor then
            luantorio.conveyor.update_adjacent(pos)
        end
    end,

    on_destruct = function(pos)
        remove_cache_icon(pos)
        for _, dir in ipairs(NEIGHBOR_DIRS) do
            luantorio.queue_cache_texture_update(vector.add(pos, dir))
        end
    end,

    on_rotate = function(pos, node, player, mode, new_param2)
        if not cache_def.can_dig(pos, player) then return false end
        node.param2 = new_param2
        core.swap_node(pos, node)
        luantorio.update_cache_icon(pos)
        luantorio.queue_cache_texture_update(pos)
        return true
    end,

    -- Recalculate network capacities for remaining caches when one is destroyed
    after_dig_node = function(pos, oldnode, oldmetadata, digger)
        local updated_hashes = {}
        for _, dir in ipairs(NEIGHBOR_DIRS) do
            local npos = vector.add(pos, dir)
            local nhash = core.hash_node_position(npos)
            if not updated_hashes[nhash] then
                local nnode = core.get_node(npos)
                if is_cache(nnode.name) then
                    local net, net_item, net_count = luantorio.storage.get_cache_network(npos)
                    for _, net_pos in ipairs(net) do
                        updated_hashes[core.hash_node_position(net_pos)] = true
                    end
                    luantorio.storage.set_cache_network(net, net_item, net_count)
                end
            end
        end
        if luantorio.conveyor then
            luantorio.conveyor.update_adjacent(pos)
        end
    end,

    -- ALLOWS MINING ONLY IF: The local node is empty, unprotected, and using a cracky tool
    can_dig = function(pos, player)
        if not player or not player:is_player() then return false end

        local player_name = player:get_player_name()
        if core.is_protected(pos, player_name) then
            core.record_protection_violation(pos, player_name)
            return false
        end

        local meta = core.get_meta(pos)
        if meta:get_int("item_count") > 0 then
            return false
        end

        local wielded = player:get_wielded_item()
        local toolcaps = wielded:get_tool_capabilities()
        if toolcaps and toolcaps.groupcaps and toolcaps.groupcaps.cracky then
            return true
        end
        return false
    end,

    -- Player punches the block (Left Click): Withdraw items OR prepare for mining
    on_punch = function(pos, node, puncher, pointed_thing)
        if not puncher or not puncher:is_player() then return end

        local player_name = puncher:get_player_name()
        if core.is_protected(pos, player_name) then
            core.record_protection_violation(pos, player_name)
            return
        end

        local wielded = puncher:get_wielded_item()
        local toolcaps = wielded:get_tool_capabilities()
        if toolcaps and toolcaps.groupcaps and toolcaps.groupcaps.cracky then
            return
        end

        local net, net_item, net_count = luantorio.storage.get_cache_network(pos)
        if net_item == "" or net_count <= 0 then return end

        local controls = puncher:get_player_control()
        local max_stack = core.registered_items[net_item] and core.registered_items[net_item].stack_max or 99
        local total_taken = 0

        if controls.sneak then
            -- Sneak + Left Click: Extract as much as inventory can hold without redundant checks
            while net_count > 0 do
                local take_count = math.min(max_stack, net_count)
                local temp_stack = ItemStack(net_item .. " " .. take_count)
                local failed_count = give_item_to_player(puncher, temp_stack)
                local actually_taken = take_count - failed_count

                if actually_taken > 0 then
                    net_count = net_count - actually_taken
                    total_taken = total_taken + actually_taken
                end

                -- Stop as soon as player inventory cannot fit a full stack
                if failed_count > 0 or actually_taken == 0 then
                    break
                end
            end
        else
            -- Normal Left Click: Extract up to one stack
            local take_count = math.min(max_stack, net_count)
            local temp_stack = ItemStack(net_item .. " " .. take_count)
            local failed_count = give_item_to_player(puncher, temp_stack)
            local actually_taken = take_count - failed_count

            net_count = net_count - actually_taken
            total_taken = total_taken + actually_taken
        end

        if total_taken > 0 then
            luantorio.storage.set_cache_network(net, net_item, net_count)
        end
    end,

    -- Player right-clicks the block: Deposit items
    on_rightclick = function(pos, node, clicker, itemstack, pointed_thing)
        if not clicker or not clicker:is_player() then return itemstack end

        local player_name = clicker:get_player_name()
        if core.is_protected(pos, player_name) then
            core.record_protection_violation(pos, player_name)
            return itemstack
        end

        local current_time = core.get_us_time()
        local pos_hash = core.hash_node_position(pos)
        local _, cache_item = luantorio.storage.get_cache_network(pos)

        local last_data = last_click_data[player_name]
        local is_double_click = last_data
            and last_data.hash == pos_hash
            and (current_time - last_data.time) < 1000000

        last_click_data[player_name] = {time = current_time, hash = pos_hash}

        -- DOUBLE CLICK DETECTED (< 1.0s on the same Cache node)
        if is_double_click and cache_item ~= "" then
            local inv = clicker:get_inventory()
            local inv_size = inv:get_size("main")

            for i = 1, inv_size do
                local stack = inv:get_stack("main", i)
                if stack:get_name() == cache_item then
                    inv:set_stack("main", i, luantorio.storage.insert_cache_stack(pos, stack))
                end
            end

            last_click_data[player_name] = nil
            return clicker:get_wielded_item()
        end

        -- SINGLE CLICK DEPOSIT LOGIC
        return luantorio.storage.insert_cache_stack(pos, itemstack)
    end,
}

core.register_node(cache_names[0], table.copy(cache_def))

-- Fill shared edges with the color of the inset panel. Extend the cabinet
-- frame across the ends of the strip wherever the perpendicular edge is open.
local function connected_front(mask)
    local texture = cache_def.tiles[6]
    local function fill(w, h, x, y, color)
        texture = texture .. ("^[fill:%dx%d:%d,%d:%s"):format(w, h, x, y, color)
    end
    local left = mask % 2 == 1
    local right = math.floor(mask / 2) % 2 == 1
    local top = math.floor(mask / 4) % 2 == 1
    local bottom = mask >= 8
    local panel = "#1c2d41"
    local frame = "#215054"
    local y = top and 0 or 3
    local height = (bottom and 32 or 29) - y

    for _, x in ipairs({0, 25}) do
        if (x == 0 and left) or (x == 25 and right) then
            fill(7, height, x, y, panel)
            if not top then fill(7, 3, x, 0, frame) end
            if not bottom then fill(7, 3, x, 29, frame) end
        end
    end
    local x = left and 0 or 3
    local width = (right and 32 or 29) - x
    for _, row in ipairs({0, 24}) do
        if (row == 0 and top) or (row == 24 and bottom) then
            fill(width, 8, x, row, panel)
            if not left then fill(3, 8, 0, row, frame) end
            if not right then fill(3, 8, 29, row, frame) end
        end
    end
    return texture
end

for mask = 1, 15 do
    local name = "luantorio:cache_connected_" .. mask
    cache_names[mask] = name
    local def = table.copy(cache_def)
    def.tiles[6] = connected_front(mask)
    def.groups.not_in_creative_inventory = 1
    def.drop = cache_names[0]
    core.register_node(name, def)
end
