-- Independent comparison fixtures. These approximate algorithm families only.
local directions, faces = {}, {}
for y = -1, 1 do for z = -1, 1 do for x = -1, 1 do
    local length = math.abs(x) + math.abs(y) + math.abs(z)
    if length > 0 then directions[#directions + 1] = vector.new(x,y,z) end
    if length == 1 then faces[#faces + 1] = vector.new(x,y,z) end
end end end
local hash = core.hash_node_position
local function inspect(base, variant)
    local node = core.get_node(base)
    local anchor = node.name
    local is_tree = core.get_item_group(anchor, "tree") > 0
    local result = {status = "invalid_root", logs = {}, leaves = {}, diagnostics = {node_reads = 1, graph_visits = 0}}
    if not is_tree and anchor ~= "forestry_odd:rootwood" then return result end
    local steps = variant == "face" and faces or directions
    local reads, visited = 1, 0
    local seen = {[hash(base)] = true}
    local queue = {{pos = base, name = anchor, kind = "logs", distance = 0}}
    local i, roots = 1, 0
    while queue[i] and #queue <= 1152 do
        local item = queue[i]
        visited = visited + 1
        result[item.kind][#result[item.kind] + 1] = item
        if variant == "species" and item.kind == "logs" then
            local below = core.get_node(vector.offset(item.pos,0,-1,0)).name
            reads = reads + 1
            if core.get_item_group(below,"soil") > 0 then roots = roots + 1 end
        end
        for _, dir in ipairs(steps) do
            local pos = vector.add(item.pos, dir)
            local key = hash(pos)
            if not seen[key] and pos.y >= base.y and pos.y < base.y + 32
                    and math.abs(pos.x - base.x) <= 8 and math.abs(pos.z - base.z) <= 8 then
                seen[key] = true
                reads = reads + 1
                local name = core.get_node(pos).name
                local is_leaf = core.get_item_group(name, "leaves") > 0 or name == "forestry_odd:crown"
                local log = name == anchor or variant == "timber" and core.get_item_group(name,"tree") > 0
                local allowed_leaf = variant == "timber" and is_leaf or variant == "species" and item.distance < 5
                    and ((anchor == "default:tree" and name == "default:leaves")
                    or (anchor == "forestry_odd:rootwood" and name == "forestry_odd:crown")
                    or (anchor == "forestry_extra:timber" and name == "forestry_extra:foliage"))
                if log and (item.kind == "logs" or variant == "timber") then
                    queue[#queue+1] = {pos = pos, name = name, kind = "logs", distance = 0}
                elseif allowed_leaf then
                    queue[#queue+1] = {pos = pos, name = name, kind = "leaves", distance = item.distance + 1}
                end
            end
        end
        i = i + 1
    end
    result.diagnostics = {node_reads = reads, graph_visits = visited}
    if #queue > 1152 or variant == "species" and (roots > 1 or #result.logs < 3 or #result.leaves < 3) then
        result.logs, result.leaves = {}, {}
    else
        result.status = "valid"
    end
    return result
end
return {
    face = function(pos) return inspect(pos, "face") end,
    species = function(pos) return inspect(pos, "species") end,
    timber = function(pos) return inspect(pos, "timber") end,
}
