local api = {}
luantorio.mining = api
local materials, observers = {}, {}
local standard = core.node_dig
local default_dig = core.nodedef_default.on_dig
local marker = "luantorio:player_placed_geology"
local costs = {soil = 40, stone = 80, ore = 160, hard = 240}
local unload = luantorio.maploading
local strict_protection

function api.register_authorizer(callback)
    assert(type(callback) == "function" and not strict_protection, "Mining authorizer already registered")
    strict_protection = callback
end

function api.register_dig_observer(player_callback, automated_callback)
    assert(type(player_callback) == "function" and type(automated_callback) == "function")
    assert(not observers[player_callback], "Automated observer already registered")
    observers[player_callback] = automated_callback
end

function api.register_material(def)
    assert(type(def) == "table" and core.registered_nodes[def.node] and not materials[def.node], "Invalid mining node")
    assert(costs[def.category] and costs[def.category] == def.energy, "Invalid geological category or energy")
    local node = core.registered_nodes[def.node]
    assert(node.on_dig == standard or node.on_dig == default_dig or
        (luantorio.drills.is_stock_dig and luantorio.drills.is_stock_dig(def.node)), "Requires standard digging")
    assert(not node.can_dig and not node.after_dig_node and not node.preserve_metadata and not node.on_destruct
        and not node.after_destruct and not node.on_timer and node.diggable, "Unsafe geological lifecycle")
    local name, after = def.node, node.after_place_node
    materials[name] = {node = name, category = def.category, energy = def.energy}
    -- Mark before the engine's global placement callback can turn sand or
    -- gravel into a falling entity, which copies the original metadata.
    core.override_item(name,{
        after_place_node=function(pos, player, ...)
            if core.is_player(player) and core.get_node(pos).name==name then
                core.get_meta(pos):set_string(marker,name)
            end
            if after then return after(pos,player,...) end
        end,
    })
end

function api.get_material(name)
    return materials[name] and table.copy(materials[name])
end

local function was_placed(pos, node)
    return core.get_meta(pos):get_string(marker) == node.name
end

local stock_protection
local function authorized(pos, context)
    local owner = context and context.owner
    if type(owner) ~= "string" or owner == "" or not core.check_player_privs(owner, "interact") then
        return false, "owner_denied"
    end
    if core.is_protected(pos, owner) then return false, "protected" end
    if core.is_protected ~= stock_protection and
            (not strict_protection or strict_protection(pos, owner) ~= true) then
        return false, "protection_unverified"
    end
    return true
end
api.authorized = authorized

local function known_callbacks()
    for _, callback in ipairs(core.registered_on_dignodes) do
        if not observers[callback] then
            local source = debug.getinfo(callback, "S").source
            local origin = core.callback_origins[callback].mod
            local own = origin == "luantorio" and
                (source:match("/drills%.lua$") or source:match("/chainsaws%.lua$") or source:match("/api_multiblock%.lua$"))
            local engine = source:match("/builtin/game/falling%.lua$")
            local panes = origin == "xpanes" and source:match("/xpanes/init%.lua$")
            if not (own or engine or panes) then return false end
        end
    end
    return true
end

local offsets = {
    {-1,-1,0},{1,-1,0},{0,-1,-1},{0,-1,1},{0,-1,0},
    {-1,0,0},{1,0,0},{0,0,-1},{0,0,1},{0,1,0},
}
local function read(p)
    local node = core.get_node_or_nil(p)
    return node and node.name ~= "ignore" and node or nil
end

local function has_meta(pos)
    local meta = core.get_meta(pos):to_table()
    return meta and (next(meta.fields or {}) or next(meta.inventory or {}))
end

local function guarded(pos, node, context)
    return authorized(pos, context) and not was_placed(pos, node) and not luantorio.multiblock.get_instance(pos)
end

-- Check the exact neighborhood used by the engine's falling pass. A falling
-- column may move only through a bounded, authorized air shaft to a solid floor.
local function side_effects(pos, context)
    for _, d in ipairs(offsets) do
        local p = vector.offset(pos, unpack(d))
        local node = read(p)
        if not node then return false, "map_unavailable", p end
        local definition = core.registered_nodes[node.name]
        if definition and definition.liquidtype ~= "none" then
            local ok, reason = authorized(p, context)
            if not ok then return false, reason end
            for _, edge in ipairs(offsets) do
                local neighbour = vector.offset(pos, unpack(edge))
                local neighbor_node = read(neighbour)
                if not neighbor_node then return false, "map_unavailable", neighbour end
                local neighbor_def = core.registered_nodes[neighbor_node.name]
                if (neighbor_node.name == "air" or (neighbor_def and neighbor_def.liquidtype ~= "none"))
                        and not guarded(neighbour,neighbor_node,context) then return false, "unsafe_neighbour" end
            end
        end
        if core.get_item_group(node.name, "pane") > 0 or core.get_item_group(node.name, "attached_node") > 0 then
            return false, "unsafe_neighbour"
        end
        if core.get_item_group(node.name, "falling_node") > 0 then
            if d[2] == 1 then
                local floor_found, head = false, node
                for y = 1, 16 do
                    local above = vector.offset(pos, 0, y, 0)
                    head = read(above)
                    if not head then return false, "map_unavailable", above end
                    if core.get_item_group(head.name, "falling_node") == 0 then
                        if core.get_item_group(head.name, "attached_node") > 0 then return false, "unsafe_neighbour" end
                        floor_found = true
                        break
                    end
                    if not materials[head.name] or not guarded(above, head, context)
                            or has_meta(above)
                            or core.get_node_timer(above):is_started() then return false, "unsafe_falling" end
                    for _, offset in ipairs(offsets) do
                        if offset[1]~=0 or offset[3]~=0 then
                            local adjacent=vector.offset(above,unpack(offset))
                            local other=read(adjacent)
                            if not other then return false,"map_unavailable",adjacent end
                            if core.get_item_group(other.name,"attached_node")>0
                                    or core.get_item_group(other.name,"falling_node")>0 then
                                return false,"unsafe_falling"
                            end
                        end
                    end
                end
                if not floor_found then return false, "unsafe_falling" end
                floor_found = false
                for y = 1, 32 do
                    local down = vector.offset(pos, 0, -y, 0)
                    local below = read(down)
                    if not below then return false, "map_unavailable", down end
                    if not guarded(down, below, context) then return false, "unsafe_falling" end
                    local def = core.registered_nodes[below.name]
                    if def and def.walkable and not def.buildable_to then floor_found = true; break end
                    if below.name ~= "air" then return false, "unsafe_falling" end
                end
                if not floor_found then return false, "unsafe_falling" end
            else
                local support = vector.offset(p, 0, -1, 0)
                local below = read(support)
                if not below then return false, "map_unavailable", support end
                local def = core.registered_nodes[below.name]
                local merges = def and node.name==below.name and def.paramtype2=="leveled"
                    and core.get_node_level(support)<core.get_node_max_level(support)
                if not def or not def.walkable or def.buildable_to or merges then return false, "unsafe_falling" end
            end
        end
    end
    return true
end

local skips = {
    air = true,
    ["default:water_source"] = true, ["default:water_flowing"] = true,
    ["default:river_water_source"] = true, ["default:river_water_flowing"] = true,
    ["default:lava_source"] = true, ["default:lava_flowing"] = true,
}

function api.inspect(pos, context)
    if not unload.valid_position(pos) or not unload.is_ready(pos) then return nil, "map_unavailable" end
    local node = read(pos)
    if not node then return nil, "map_unavailable" end
    if skips[node.name] then return {skip = true, name = node.name} end
    local ok, reason = authorized(pos, context)
    if not ok then return nil, reason end
    local material = materials[node.name]
    if not material then return nil, "unsupported_node" end
    if was_placed(pos, node) then return nil, "placed_geology" end
    if luantorio.multiblock.get_instance(pos) then return nil, "claimed_target" end
    local def = core.registered_nodes[node.name]
    if not def or not def.diggable or def.can_dig or def.after_dig_node or def.preserve_metadata
            or def.on_destruct or def.after_destruct or def.on_timer
            or (def.on_dig ~= standard and def.on_dig ~= default_dig
                and not (luantorio.drills.is_stock_dig and luantorio.drills.is_stock_dig(node.name)))
            or has_meta(pos) or core.get_node_timer(pos):is_started()
            or not known_callbacks() then return nil, "unsafe_adapter" end
    local safe, code, missing = side_effects(pos, context)
    if not safe then return nil, code, missing end
    return {pos = vector.copy(pos), name = node.name, param2 = node.param2, energy = material.energy}
end

function api.prepare(pos, context, previous)
    local plan, reason, missing = api.inspect(pos, context)
    if not plan or plan.skip then return plan, reason, missing end
    if previous and previous.name == plan.name and previous.param2 == plan.param2 and previous.energy == plan.energy
            and vector.equals(previous.pos, pos) then return previous, "compatible" end
    plan.drops = {}
    local drops = core.get_node_drops({name = plan.name, param2 = plan.param2}, "")
    if #drops > 32 then
        plan.error = "unsafe_drops"
        return plan
    end
    for _, item in ipairs(drops) do
        local stack = ItemStack(item)
        if stack:is_empty() or not core.registered_items[stack:get_name()]
                or not luantorio.storage.is_plain_stack(stack) then
            -- Preserve the refused roll so an automatic retry cannot pick a
            -- different product from an unchanged target.
            plan.drops = nil
            plan.error = "unsafe_drops"
            return plan
        end
        plan.drops[#plan.drops+1] = stack:to_string()
    end
    return plan
end

function api.execute(plan, context)
    if plan.error then return false, plan.error end
    local current, code, missing = api.inspect(plan.pos, context)
    if not current or current.name ~= plan.name or current.param2 ~= plan.param2 or current.energy ~= plan.energy then
        return false, code or "target_changed", missing
    end
    if core.remove_node(plan.pos) == false then return false, "removal_failed" end
    if core.get_node(plan.pos).name ~= "air" then return false, "uncertain_removal" end
    core.check_for_falling(plan.pos)
    luantorio.multiblock.notify_node_changed(plan.pos)
    for _, callback in pairs(observers) do callback(table.copy(plan), context.owner) end
    return true
end

core.register_on_mods_loaded(function()
    if debug.getinfo(core.is_protected, "S").source:match("/builtin/game/misc%.lua$") then
        stock_protection = core.is_protected
    end
    local function register(category, prefix, names)
        for _, suffix in ipairs(names) do
            local node = prefix .. suffix
            if core.registered_nodes[node] and not materials[node] then
                local ok, err = pcall(api.register_material, {node = node, category = category, energy = costs[category]})
                if not ok then core.log("warning", "[Luantorio] Quarry excluded " .. node .. ": " .. tostring(err)) end
            end
        end
    end
    register("soil", "default:", {"dirt","dirt_with_grass","dirt_with_grass_footsteps","dirt_with_dry_grass",
        "dirt_with_snow","dirt_with_rainforest_litter","dirt_with_coniferous_litter","dry_dirt","dry_dirt_with_dry_grass",
        "permafrost","permafrost_with_stones","permafrost_with_moss","sand","desert_sand","silver_sand","gravel","clay"})
    register("stone", "default:", {"stone","desert_stone","sandstone","desert_sandstone","silver_sandstone"})
    register("hard", "default:", {"obsidian"})
    register("ore", "default:stone_with_", {"coal","iron","copper","tin","gold","mese","diamond"})
    register("ore", "luantorio:stone_with_", {"zinc","lead","silver","sulfur","saltpeter","molybdenite","cobaltite","wolframite"})
end)
