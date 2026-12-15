local api, mb, loading = {}, luantorio.multiblock, luantorio.maploading
luantorio.quarry_regions = api
local store = core.get_mod_storage()
local marker_name, bound_marker = "luantorio:quarry_marker", "luantorio:quarry_marker_bound"
function api.is_marker(name)
    return name == marker_name or name == bound_marker
end
local function marker_visual(pos, bound)
    local node = core.get_node_or_nil(pos)
    if not node or not api.is_marker(node.name) then return end
    local expected = bound and bound_marker or marker_name
    if node.name ~= expected then node.name = expected; core.swap_node(pos,node) end
end
api.marker_visual = marker_visual
local reservations, buckets, marker_owners = {}, {}, {}
local count = 0

local function position(region, x, y, z)
    return vector.add(region.pos, mb.rotate_offset(vector.new(x,y,z),region.rotation))
end
api.position = position

local function bounds(origin, rotation, width, length, depth)
    local region = {pos = vector.copy(origin), rotation = rotation, width = width, length = length, depth = depth, version = 1}
    region.xmin, region.zmin = -math.floor(width/2), -length-1
    region.xmax = region.xmin+width-1
    local a = position(region,region.xmin,-depth,region.zmin)
    local b = position(region,region.xmax,-1,-2)
    region.low = vector.new(math.min(a.x,b.x),a.y,math.min(a.z,b.z))
    region.high = vector.new(math.max(a.x,b.x),b.y,math.max(a.z,b.z))
    return region
end

function api.corners(region)
    local corners = {}
    for _, x in ipairs({region.xmin-1,region.xmax+1}) do
        for _, z in ipairs({region.zmin-1,-1}) do corners[#corners+1] = position(region,x,0,z) end
    end
    return corners
end

local function encompasses(region, p)
    local a,b=region.low,region.high
    return p.x>=a.x and p.x<=b.x and p.y>=a.y and p.y<=b.y and p.z>=a.z and p.z<=b.z
end

local function for_blocks(region, callback)
    local _, a = loading.block(region.low)
    local _, b = loading.block(region.high)
    local size = core.MAP_BLOCKSIZE
    for x=a.x,b.x,size do for y=a.y,b.y,size do for z=a.z,b.z,size do
        local key = loading.block(vector.new(x,y,z))
        callback(key)
    end end end
end

local function index(uid, region, add)
    for_blocks(region, function(key)
        local bucket = buckets[key] or {}
        bucket[uid] = add and region or nil
        buckets[key] = next(bucket) and bucket or nil
    end)
    for _, entry in ipairs(region.markers) do
        local key = core.hash_node_position(entry.pos)
        if add then marker_owners[key] = uid
        elseif marker_owners[key] == uid then marker_owners[key] = nil end
    end
end

local function persist()
    store:set_string("quarry_region_index_v1", core.write_json(reservations))
end

function api.reserved_at(pos)
    local key = loading.block(pos)
    for uid,region in pairs(buckets[key] or {}) do
        if encompasses(region,pos) then return uid end
    end
end

function api.release(uid)
    local region = reservations[uid]
    if not region then return end
    index(uid,region,false)
    reservations[uid],count = nil,count-1
    for _, entry in ipairs(region.markers) do
        local node = core.get_node_or_nil(entry.pos)
        if node and api.is_marker(node.name) then
            local meta = core.get_meta(entry.pos)
            if meta:get_string("marker_uid") == entry.uid and meta:get_string("quarry_uid") == uid then
                meta:set_string("quarry_uid","")
                marker_visual(entry.pos,false)
            end
        end
    end
    persist()
end

local function integer(x, min, max)
    return type(x)=="number" and x%1==0 and x>=min and x<=max
end

local saved = store:get_string("quarry_region_index_v1")
for uid, data in pairs(saved ~= "" and core.parse_json(saved) or {}) do
    if count < 256 and type(uid)=="string" and type(data)=="table" and loading.valid_position(data.pos)
            and integer(data.rotation,0,3) and integer(data.width,3,9) and integer(data.length,3,9)
            and integer(data.depth,1,32) and type(data.markers)=="table" and #data.markers==4 then
        local region = bounds(data.pos,data.rotation,data.width,data.length,data.depth)
        local valid = loading.valid_position(region.low) and loading.valid_position(region.high)
        for _,entry in ipairs(data.markers) do
            valid = valid and type(entry)=="table" and loading.valid_position(entry.pos) and type(entry.uid)=="string"
        end
        if valid then
            region.markers = data.markers
            reservations[uid],count = region,count+1
            index(uid,region,true)
        end
    end
end

function api.marker(pos)
    local node = core.get_node_or_nil(pos)
    if not node then return nil, "map_unavailable" end
    if not api.is_marker(node.name) then return nil, "invalid_marker" end
    local meta = core.get_meta(pos)
    local uid = meta:get_string("marker_uid")
    if uid == "" then return nil, "invalid_marker" end
    return {pos=vector.copy(pos),uid=uid,owner=meta:get_string("marker_owner"),bound=meta:get_string("quarry_uid")}
end

function api.check_markers(uid, region, owner)
    for _, entry in ipairs(region.markers) do
        local current, code = api.marker(entry.pos)
        if not current then return false, code, entry.pos end
        if current.uid ~= entry.uid or current.bound ~= uid or current.owner ~= owner
                or marker_owners[core.hash_node_position(entry.pos)] ~= uid then
            return false, "invalid_marker"
        end
        local ok, reason = luantorio.mining.authorized(entry.pos, {owner=owner})
        if not ok then return false, reason end
    end
    return true
end

function api.plan(origin, rotation, depth, markers, owner, uid)
    if not integer(depth,1,32) then return nil,"invalid_depth" end
    if #markers ~= 4 then return nil,"invalid_marker" end
    if count >= 256 and not reservations[uid] then return nil,"reservation_limit" end
    local selected, xmin, xmax, zmin, zmax = {}, math.huge, -math.huge, math.huge, -math.huge
    for _, entry in ipairs(markers) do
        local current = api.marker(entry.pos)
        local key = core.hash_node_position(entry.pos)
        if not current or current.uid ~= entry.uid or current.owner ~= owner or selected[key]
                or entry.pos.y ~= origin.y or core.is_protected(entry.pos,owner)
                or (marker_owners[key] and marker_owners[key] ~= uid) then return nil,"invalid_marker" end
        local offset = mb.rotate_offset(vector.subtract(entry.pos,origin),(4-rotation)%4)
        xmin,xmax,zmin,zmax = math.min(xmin,offset.x),math.max(xmax,offset.x),math.min(zmin,offset.z),math.max(zmax,offset.z)
        selected[key] = {pos=entry.pos,uid=entry.uid}
    end
    local width,length=xmax-xmin-1,zmax-zmin-1
    if not integer(width,3,9) or not integer(length,3,9) then return nil,"invalid_rectangle" end
    local region=bounds(origin,rotation,width,length,depth)
    if not loading.valid_position(region.low) or not loading.valid_position(region.high) then return nil,"invalid_rectangle" end
    region.markers={}
    for _, pos in ipairs(api.corners(region)) do
        local entry=selected[core.hash_node_position(pos)]
        if not entry or not loading.valid_position(pos) or mb.get_instance(pos) then return nil,"invalid_rectangle" end
        if api.reserved_at(pos) then return nil,"overlap" end
        region.markers[#region.markers+1]=entry
    end
    local a,b=region.low,region.high
    for x=a.x,b.x do for z=a.z,b.z do for y=a.y,b.y do
        local p=vector.new(x,y,z)
        local other=api.reserved_at(p)
        if (other and other~=uid) or marker_owners[core.hash_node_position(p)] or mb.get_instance(p) then
            return nil,"overlap"
        end
        local node=core.get_node_or_nil(p)
        if node and api.is_marker(node.name) then return nil,"overlap" end
    end end end
    return region
end

function api.commit(uid, region)
    local old = reservations[uid]
    if old then
        index(uid,old,false)
        for _,entry in ipairs(old.markers) do
            local current=api.marker(entry.pos)
            if current and current.uid==entry.uid and current.bound==uid then
                core.get_meta(entry.pos):set_string("quarry_uid","")
                marker_visual(entry.pos,false)
            end
        end
    else
        count=count+1
    end
    -- All checks are done synchronously before writing this bounded set.
    for _,entry in ipairs(region.markers) do
        core.get_meta(entry.pos):set_string("quarry_uid",uid)
        marker_visual(entry.pos,true)
    end
    reservations[uid]=region
    index(uid,region,true)
    persist()
end

function api.matches(uid, region)
    local previous=reservations[uid]
    if not previous or previous.version~=region.version or previous.rotation~=region.rotation
            or not vector.equals(previous.pos,region.pos) or previous.width~=region.width
            or previous.length~=region.length or previous.depth~=region.depth then return false end
    for i,entry in ipairs(previous.markers) do
        local other=region.markers[i]
        if not other or other.uid~=entry.uid or not vector.equals(other.pos,entry.pos) then return false end
    end
    return true
end

function api.marker_controller(pos)
    local uid=marker_owners[core.hash_node_position(pos)]
    return uid, uid and reservations[uid] and vector.copy(reservations[uid].pos)
end

-- Version 1 orders mapblocks by Z then X within a world-Y layer, zigzagging X
-- across each mapblock's clipped rows. The compact cursor is zero-based.
function api.layer(region, layer)
    local result={}
    local a,b=region.low,region.high
    local y=b.y-layer
    local size=core.MAP_BLOCKSIZE
    for bz=math.floor(a.z/size),math.floor(b.z/size) do
        for bx=math.floor(a.x/size),math.floor(b.x/size) do
            local x0,x1=math.max(a.x,bx*size),math.min(b.x,bx*size+size-1)
            local z0,z1=math.max(a.z,bz*size),math.min(b.z,bz*size+size-1)
            for z=z0,z1 do
                local reverse=(z-z0)%2==1
                for i=0,x1-x0 do result[#result+1]=vector.new(reverse and x1-i or x0+i,y,z) end
            end
        end
    end
    return result
end
