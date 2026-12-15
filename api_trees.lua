-- Detection reads loaded nodes only. All world changes belong to the caller.
local trees = {}
luantorio.trees = trees
local by_log, by_leaf, ids = {}, {}, {}
local hash = core.hash_node_position
local marker = "luantorio:player_placed_tree_node"
local radius, height, max_logs, max_leaves = 8, 32, 128, 1024
local max_reads, max_graph = 24000, 4096
local six, neighbors = {}, {}
for y = -1, 1 do
    for z = -1, 1 do
        for x = -1, 1 do
            local length = math.abs(x) + math.abs(y) + math.abs(z)
            if length > 0 then neighbors[#neighbors + 1] = vector.new(x, y, z) end
            if length == 1 then six[#six + 1] = neighbors[#neighbors] end
        end
    end
end

local function bounded_integer(n, low, high)
    return type(n) == "number" and n >= low and n <= high and n % 1 == 0
end

function trees.register_species(def)
    assert(type(def.id) == "string" and def.id ~= "" and not ids[def.id], "Expected a unique tree species ID")
    local spec = {
        id = def.id, logs = {}, leaves = {}, soil = def.soil and table.copy(def.soil),
        min_stem = def.min_stem or 3, leaf_reach = def.leaf_reach or 5,
        rooting = def.rooting or "column", wood_neighbors = def.diagonal == false and six or neighbors,
        custom_log_dig = def.custom_log_dig == true,
    }
    assert(bounded_integer(spec.min_stem, 2, 8) and bounded_integer(spec.leaf_reach, 1, 6), "Invalid tree limits")
    assert(spec.rooting == "column" or spec.rooting == "square" or spec.rooting == "buttressed", "Invalid root pattern")
    if spec.soil then
        assert(type(spec.soil) == "table" and #spec.soil > 0, "Expected a list of soil IDs or groups")
        for _, name in ipairs(spec.soil) do assert(type(name) == "string", "Invalid soil selector") end
    end
    for _, kind in ipairs({"logs", "leaves"}) do
        assert(type(def[kind]) == "table" and #def[kind] > 0, "Species needs wood and foliage IDs")
        for _, name in ipairs(def[kind]) do
            assert(core.registered_nodes[name] and not by_leaf[name] and not by_log[name]
                and name ~= "air" and name ~= "ignore" and not spec.logs[name] and not spec.leaves[name],
                "Invalid or overlapping tree node " .. tostring(name))
            spec[kind][name] = true
        end
    end
    ids[spec.id] = true
    for name in pairs(spec.logs) do by_log[name] = spec end
    for name in pairs(spec.leaves) do by_leaf[name] = spec end
end

function trees.player_placed(pos, name, param2)
    local species = by_leaf[name]
    -- Minetest Game marks manually placed standard foliage to suppress leaf decay.
    return core.get_meta(pos):get_string(marker) == name or param2 == 1 and species ~= nil and species.vanilla == true
end

local function marked(pos, node)
    if node.placed == nil then node.placed = trees.player_placed(pos, node.name, node.param2) == true end
    return node.placed
end

local function normal_candidate(name)
    return by_log[name] or by_leaf[name] or core.get_item_group(name, "tree") > 0 or core.get_item_group(name, "leaves") > 0
end

core.register_on_placenode(function(pos, node, player)
    if core.is_player(player) and normal_candidate(node.name) then core.get_meta(pos):set_string(marker, node.name) end
end)

-- Minetest Game does not expose its built-in leaf-decay definitions after registration.
for _, names in ipairs({
    {"apple", "default:tree", "default:leaves"},
    {"jungle", "default:jungletree", "default:jungleleaves", "buttressed"},
    {"pine", "default:pine_tree", "default:pine_needles"},
    -- The three optional stem layers can all be omitted by the Acacia schematic.
    {"acacia", "default:acacia_tree", "default:acacia_leaves", nil, 2},
    {"aspen", "default:aspen_tree", "default:aspen_leaves"},
}) do
    if core.registered_nodes[names[2]] and core.registered_nodes[names[3]] then
        trees.register_species({id = names[1], logs = {names[2]}, leaves = {names[3]},
            rooting = names[4], min_stem = names[5]})
        by_leaf[names[3]].vanilla = true
    end
end

-- Unambiguous group-based addons may opt in simply by registering an ordinary
-- one-wood, one-foliage family under their namespace. Other shapes use explicit IDs.
core.register_on_mods_loaded(function()
    local namespaces = {}
    for name, def in pairs(core.registered_nodes) do
        local mod = name:match("^([^:]+):")
        local groups = def.groups
        if mod and mod ~= "default" and groups and not by_log[name] and not by_leaf[name] then
            local wood, leaf = (groups.tree or 0) > 0, (groups.leaves or 0) > 0
            if wood ~= leaf then
                local family = namespaces[mod] or {logs = {}, leaves = {}}
                namespaces[mod] = family
                local list = wood and family.logs or family.leaves
                list[#list + 1] = name
            end
        end
    end
    for mod, def in pairs(namespaces) do
        if #def.logs == 1 and #def.leaves == 1 then
            def.id = mod .. ":conventional"
            if not ids[def.id] then trees.register_species(def) end
        end
    end
end)

local function read(ctx, pos)
    local key = hash(pos)
    if ctx.cache[key] ~= nil then return ctx.cache[key] or nil end
    if ctx.reads >= max_reads then ctx.problem = "limit_exceeded"; return end
    ctx.reads = ctx.reads + 1
    local node = core.get_node_or_nil(pos)
    if node and node.name ~= "ignore" then
        ctx.cache[key] = node
        return node
    end
    ctx.cache[key] = false
    ctx.problem = "unloaded"
end

local function in_extent(pos, root, underground, discovery_margin)
    local range = radius + (discovery_margin or 0)
    return math.abs(pos.x - root.x) <= range and math.abs(pos.z - root.z) <= range
        and pos.y >= root.y - underground and pos.y < root.y + height
end

local function soil(name, spec)
    if not spec.soil then
        return core.get_item_group(name, "soil") > 0 or core.get_item_group(name, "sand") > 0
    end
    for _, selector in ipairs(spec.soil) do
        local group = selector:match("^group:(.+)$")
        if name == selector or group and core.get_item_group(name, group) > 0 then return true end
    end
    return false
end

local function snapshot(pos, node)
    return {pos = pos, name = node.name, param2 = node.param2}
end

local function wood_component(ctx, primary, node, spec)
    local first = snapshot(primary, node)
    local wood, seen = {first}, {[hash(primary)] = first}
    local underground = spec.rooting == "buttressed" and 2 or 1
    local margin = spec.rooting == "column" and 0 or 1
    local i = 1
    while wood[i] and not ctx.problem do
        for _, d in ipairs(spec.wood_neighbors) do
            local pos = vector.add(wood[i].pos, d)
            local key = hash(pos)
            if seen[key] == nil then
                local neighbor = read(ctx, pos)
                if neighbor and spec.logs[neighbor.name] and not marked(pos, neighbor) then
                    if #wood == max_logs or not in_extent(pos, primary, underground, margin) then
                        ctx.problem = "limit_exceeded"
                        break
                    end
                    wood[#wood + 1] = snapshot(pos, neighbor)
                    seen[key] = wood[#wood]
                else
                    seen[key] = false
                end
            end
        end
        i = i + 1
    end
    return wood, seen
end

local function root_columns(ctx, wood, component, spec)
    local roots = {}
    for _, record in ipairs(wood) do
        local pos = record.pos
        local below = vector.offset(pos, 0, -1, 0)
        local ground = read(ctx, below)
        if not ground then return roots end
        if soil(ground.name, spec) then
            local length = 1
            while component[hash(vector.offset(pos, 0, length, 0))] do length = length + 1 end
            roots[#roots + 1] = {pos = pos, length = length}
        end
    end
    table.sort(roots, function(a, b)
        if a.length ~= b.length then return a.length > b.length end
        return hash(a.pos) < hash(b.pos)
    end)
    return roots
end

local function valid_roots(roots, spec)
    local main = roots[1]
    if #roots == 1 then return true end
    if spec.rooting == "buttressed" then
        if #roots > 9 or main.length < 6 then return false end
        for i = 2, #roots do
            local other = roots[i]
            local d = vector.subtract(other.pos, main.pos)
            if math.max(math.abs(d.x), math.abs(d.z), math.abs(d.y)) > 1 or other.length > 4
                    or main.length < other.length + 3 then return false end
        end
        return true
    end
    if spec.rooting == "square" and #roots == 4 then
        local minx, maxx, minz, maxz = main.pos.x, main.pos.x, main.pos.z, main.pos.z
        for _, root in ipairs(roots) do
            if root.pos.y ~= main.pos.y or root.length < spec.min_stem then return false end
            local p = root.pos
            minx, maxx, minz, maxz = math.min(minx, p.x), math.max(maxx, p.x), math.min(minz, p.z), math.max(maxz, p.z)
        end
        return maxx == minx + 1 and maxz == minz + 1
    end
    return false
end

-- Each breadth-first wave traverses compatible foliage only. Foreign wood
-- terminates a path and becomes a competing anchor for the reverse wave.
local function foliage_wave(ctx, seeds, depth, spec, on_wood)
    local queue, seen = {}, {}
    for _, seed in ipairs(seeds) do
        seen[hash(seed.pos)] = true
        queue[#queue + 1] = {pos = seed.pos, distance = 0}
    end
    local leaves, i = {}, 1
    while queue[i] and not ctx.problem do
        local entry = queue[i]
        if entry.distance < depth then
            for _, d in ipairs(neighbors) do
                local pos = vector.add(entry.pos, d)
                local key = hash(pos)
                if seen[key] == nil then
                    local node = read(ctx, pos)
                    seen[key] = false
                    if node and spec.leaves[node.name] and not marked(pos, node) then
                        if #queue >= max_graph then ctx.problem = "limit_exceeded"; break end
                        local leaf = snapshot(pos, node)
                        leaf.distance = entry.distance + 1
                        queue[#queue + 1] = leaf
                        leaves[#leaves + 1] = leaf
                        seen[key] = true
                    elseif node and on_wood and spec.logs[node.name] then
                        on_wood(pos)
                    end
                end
            end
        end
        i = i + 1
    end
    ctx.graph = ctx.graph + #queue
    return leaves
end

local function by_position(a, b)
    if a.pos.y ~= b.pos.y then return a.pos.y > b.pos.y end
    return hash(a.pos) < hash(b.pos)
end

function trees.detect_tree(pos)
    local ctx = {cache = {}, reads = 0, graph = 0}
    local result = {status = "not_tree", logs = {}, leaves = {}, diagnostics = {}}
    local function finish(status)
        result.status = ctx.problem or status
        result.log_count, result.leaf_count = #result.logs, #result.leaves
        result.diagnostics.node_reads, result.diagnostics.graph_visits = ctx.reads, ctx.graph
        return result
    end
    local node = read(ctx, pos)
    if not node then return finish("unloaded") end
    local spec = by_log[node.name]
    if not spec then
        return finish(core.get_item_group(node.name, "tree") > 0 and "unsupported_species" or "not_tree")
    end
    if trees.player_placed(pos, node.name) then return finish("player_placed") end
    -- An upper side branch is never an entry point to an extended operation.
    if spec.rooting ~= "buttressed" then
        local below = read(ctx, vector.offset(pos, 0, -1, 0))
        if below and spec.logs[below.name] then below = read(ctx, vector.offset(pos, 0, -2, 0)) end
        if not below or not soil(below.name, spec) then return finish("invalid_root") end
    else
        local low = pos.y - 2
        local grounded = false
        for y = low, pos.y - 1 do
            local below = read(ctx, vector.new(pos.x, y, pos.z))
            if below and soil(below.name, spec) then grounded = true end
        end
        if not grounded then return finish("invalid_root") end
    end
    local wood, component = wood_component(ctx, pos, node, spec)
    result.diagnostics.wood_visits = #wood
    if ctx.problem then return finish(ctx.problem) end
    local roots = root_columns(ctx, wood, component, spec)
    local main = roots[1]
    result.diagnostics.roots = #roots
    if not main or main.length < spec.min_stem then return finish("invalid_root") end
    if not valid_roots(roots, spec) then return finish("ambiguous_trunk") end
    if pos.y > main.pos.y + 1 or math.max(math.abs(pos.x - main.pos.x), math.abs(pos.z - main.pos.z)) > 1 then
        return finish("invalid_root")
    end
    for _, log in ipairs(wood) do
        local p = log.pos
        if not in_extent(p, main.pos, spec.rooting == "buttressed" and 1 or 0) then return finish("limit_exceeded") end
        if p.y < main.pos.y + 2 and not vector.equals(p, main.pos) then
            local below = read(ctx, vector.offset(p, 0, -1, 0))
            local def = below and core.registered_nodes[below.name]
            if def and def.walkable and not spec.logs[below.name] and not soil(below.name, spec) then
                return finish("ambiguous_trunk")
            end
        end
    end
    local candidates = foliage_wave(ctx, wood, spec.leaf_reach, spec)
    if ctx.problem then return finish(ctx.problem) end
    local crown = false
    for _, leaf in ipairs(candidates) do
        if leaf.pos.y >= main.pos.y + spec.min_stem - 1 then crown = true; break end
    end
    if #candidates < 3 or not crown then return finish("ambiguous_trunk") end

    local foreign = {}
    foliage_wave(ctx, candidates, spec.leaf_reach, spec, function(where)
        if not component[hash(where)] then foreign[#foreign + 1] = {pos = where} end
    end)
    if ctx.problem then return finish(ctx.problem) end
    if #foreign > max_graph then return finish("limit_exceeded") end
    local shared = {}
    for _, leaf in ipairs(foliage_wave(ctx, foreign, spec.leaf_reach, spec)) do
        shared[hash(leaf.pos)] = true
    end
    if ctx.problem then return finish(ctx.problem) end
    local owned, ambiguous = {}, 0
    for _, leaf in ipairs(candidates) do
        if shared[hash(leaf.pos)] then
            ambiguous = ambiguous + 1
        elseif #owned == max_leaves or not in_extent(leaf.pos, main.pos, 0) then
            return finish("limit_exceeded")
        else
            leaf.distance = nil
            owned[#owned + 1] = leaf
        end
    end
    local first = table.remove(wood, 1)
    table.sort(wood, by_position)
    table.insert(wood, 1, first)
    table.sort(owned, by_position)
    result.root, result.species = vector.copy(main.pos), spec.id
    result.logs, result.leaves = wood, owned
    result.ambiguous = ambiguous > 0
    result.diagnostics.ambiguous_leaves, result.diagnostics.foreign_anchors = ambiguous, #foreign
    return finish("valid")
end

function trees.check_member(record, player, skip_callback)
    local node = core.get_node_or_nil(record.pos)
    if not node or node.name == "ignore" then return false, "unloaded" end
    if node.name ~= record.name or node.param2 ~= record.param2 or trees.player_placed(record.pos, node.name, node.param2) then
        return false, "changed"
    end
    local def = core.registered_nodes[node.name]
    if not def or not def.diggable or def.preserve_metadata then return false, "unsupported_species" end
    local meta = core.get_meta(record.pos):to_table()
    if next(meta.fields or {}) or next(meta.inventory or {}) then return false, "unsupported_species" end
    if player then
        if core.is_protected(record.pos, player:get_player_name()) then return false, "protected" end
        if not skip_callback and def.can_dig and not def.can_dig(vector.copy(record.pos), player) then return false, "protected" end
    end
    return true, nil, player and def.can_dig ~= nil
end

function trees.custom_log_dig(name)
    local spec = by_log[name]
    return spec and spec.custom_log_dig
end

function trees.validate_plan(plan, player, can_harvest)
    if plan.status ~= "valid" or #plan.logs < 1 or #plan.logs > max_logs or #plan.leaves > max_leaves then
        return false, "limit_exceeded"
    end
    local check_again = false
    local all = {plan.logs, plan.leaves}
    for _, records in ipairs(all) do
        for _, record in ipairs(records) do
            local ok, reason, called = trees.check_member(record, player)
            if not ok then return false, reason end
            if can_harvest and not can_harvest(record, records == plan.leaves) then return false, "unsupported_species" end
            check_again = check_again or called
        end
    end
    -- Third-party permission callbacks may change another member while inspecting it.
    if check_again then
        for _, records in ipairs(all) do
            for _, record in ipairs(records) do
                local ok, reason = trees.check_member(record, player, true)
                if not ok then return false, reason end
            end
        end
    end
    return true
end
