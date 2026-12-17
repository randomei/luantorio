-- Run from the repository root with lua tests/tier2p10/railway_core/routes_test.lua.
-- Uses an in-memory node map and controlled loader responses.
local time, world, pending = 0, {}, {}
vector = {}
function vector.new(x, y, z)
    if type(x) == "table" then return vector.new(x.x, x.y, x.z) end
    return {x=x, y=y, z=z}
end
function vector.offset(v, x, y, z) return vector.new(v.x+x,v.y+y,v.z+z) end
function vector.add(v, other) return vector.offset(v,other.x,other.y,other.z) end
local function hash(p) return (p.y+32768)*4294967296+(p.z+32768)*65536+p.x+32768 end
function table.copy(t)
    local result = {}
    for k,v in pairs(t) do result[k] = type(v)=="table" and table.copy(v) or v end
    return result
end
core = {
    settings={get=function() return nil end},
    registered_nodes={
        air={}, support={walkable=true}, thin={walkable=true,collision_box={type="fixed"}},
        ["carts:rail"]={}, ["carts:powerrail"]={}, ["carts:brakerail"]={}, ["test:rail"]={},
    },
    registered_aliases={["default:rail"]="carts:rail"},
    get_us_time=function() return time end,
    hash_node_position=hash,
    get_node_or_nil=function(p) return not pending[hash(p)] and (world[hash(p)] or {name="air"}) or nil end,
    register_on_placenode = function() end,
    register_on_dignode = function() end,
    get_node_boxes=function() return {{-.5,-.5,-.5,.5,0,.5}} end,
    log=function() end,
}
local queued = {}
luantorio = {maploading = {
    valid_position=function(p)
        if type(p)~="table" then return false end
        for _,k in ipairs({"x","y","z"}) do
            if type(p[k])~="number" or p[k]%1~=0 or math.abs(p[k])>30912 then return false end
        end
        return true
    end,
    request_data = function(owner, p)
        queued[owner] = p
        return "pending"
    end,
    cancel_data = function(owner) queued[owner] = nil end,
}}
local store, serial = {routes={}}, 0
local function new_api()
    local api = dofile("railway_routes.lua")({
        store=store,
        actor=function(context) return context.actor end,
        authorized=function(p,owner) return owner=="a" end,
        allocate = function(prefix)
            serial = serial + 1
            return prefix .. "_" .. serial
        end,
        commit=function() return true end,
        in_use=function() return false end,
    })
    api.restore()
    return api
end
local actor = {actor="a"}
local function pos(x,y,z) return vector.new(x,y,z) end
local function set(p,name)
    world[hash(p)]={name=name,param2=0}
end
local function rail(p,name)
    set(p,name or "carts:rail")
    set(vector.offset(p,0,-1,0),"support")
end
local api = new_api()
local function request(p,q)
    return assert(api.request_route(p,q,actor))
end
local function await(id,max)
    for _=1,max or 200 do
        api.step()
        time=time+50000
        local job=assert(api.get_route_job(id))
        if job.state=="completed" or job.state=="rejected" then return job end
    end
    error("route job did not finish")
end
assert(api.register_track({name="test:rail",family="test:rail",grade=false}))
assert(not api.register_track({name = "default:rail"}))
assert(not api.register_track({name = "test:missing"}))
assert(not api.request_route(pos(0.5, 0, 0), pos(1, 0, 0), actor))
assert(not api.request_route(pos(0, 0, 0), pos(1, 0, 0), {actor = "other"}))
local start, finish = pos(-5,0,0),pos(2,2,1)
local line={start,pos(-4,0,0),pos(-3,0,0),pos(-2,1,0),pos(-1,2,0),pos(0,2,0),pos(1,2,0),pos(2,2,0),finish}
for i,p in ipairs(line) do rail(p,i==4 and "carts:brakerail") end
set(start,"default:rail")
assert(api.get_track(start).name=="carts:rail")
local job=await(request(start,finish))
assert(job.state=="completed",job.reason)
local route=store.routes[job.route_id]
assert(route.has_turns and math.abs(route.length-6-2*math.sqrt(2))<.00000001)
assert(api.speed_limit(route,4)==4)
assert(api.verify(route,0,route.length,api.read,"a",{}))
local snapshot=api.get_route(route.id)
snapshot.positions[1].x=0
assert(route.positions[1].x==-5)
set(vector.offset(line[4],0,-1,0),"thin")
local ok,why=api.verify(route,0,route.length,api.read,"a",{})
assert(not ok and why=="missing_support",why)
rail(line[4],"carts:brakerail")
rail(pos(0,2,1))
ok,why=api.verify(route,0,route.length,api.read,"a",{})
assert(not ok and why=="ambiguous_junction",why)
set(pos(0,2,1),"air")
local reverse = await(request(finish, start))
assert(reverse.state == "completed", reverse.reason)
assert(#assert(api.get_routes_at(start, actor)) == 2)
assert(api.release_route(reverse.route_id, actor))
-- Physically independent tracks can occupy nearby corridors.
for x = 1, 6 do
    rail(pos(x, 2, 8))
    rail(pos(x, 2, 9), "test:rail")
end
local parallel = await(request(pos(1, 2, 8), pos(6, 2, 8)))
assert(parallel.state == "completed", parallel.reason)
assert(api.release_route(parallel.route_id, actor))
local separated = await(request(pos(1, 2, 9), pos(6, 2, 9)))
assert(separated.state == "completed", separated.reason)
assert(api.release_route(separated.route_id, actor))
assert(api.release_route(route.id,actor))
job=await(request(finish,start))
assert(job.state=="completed",job.reason)
route=store.routes[job.route_id]
assert(route.positions[1].x==finish.x and route.positions[#route.positions].x==start.x)
local duplicate=table.copy(route)
duplicate.id="route_forced"
store.routes[duplicate.id]=duplicate
api=new_api()
assert(api.is_held(route.id)=="reservation_rebuilding")
api.step()
assert(not api.is_held(route.id) and not api.is_held(duplicate.id))
assert(api.release_route(route.id,actor))
assert(api.release_route(duplicate.id,actor))

local loop_start = pos(40, 4, 32)
for x = 0, 2 do
    for z = 0, 4 do
        if x == 0 or x == 2 or z == 0 or z == 4 then rail(vector.offset(loop_start, x, 0, z)) end
    end
end
local middle = vector.offset(loop_start, 0, 0, 2)
local toward = vector.offset(middle, 0, 0, 1)
local window, at = api.local_path(middle, "a", toward)
assert(window and #window.positions == 12 and window.length == 11 and at == 7)
assert(hash(window.positions[at + 1]) == hash(toward))
assert(api.valid_local(window, "a") and api.verify(window, 0, window.length, api.read, "a", {}))

for index, heading in ipairs({pos(1, 0, 0), pos(-1, 0, 0), pos(0, 0, 1), pos(0, 0, -1)}) do
    local origin = pos(index * 24, 10, -24)
    local destination
    for step, height in ipairs({0, 0, 1, 2, 2, 1, 0, 0}) do
        destination = vector.offset(origin, heading.x * step, height, heading.z * step)
        rail(destination)
    end
    local first = vector.add(origin, heading)
    job = await(request(first, destination))
    assert(job.state == "completed", job.reason)
    local graded = assert(api.get_route(job.route_id))
    assert(not graded.has_turns and math.abs(graded.length - (3 + 4 * math.sqrt(2))) < .000001)
    assert(api.release_route(job.route_id, actor))
end

local left,right=pos(-9000,0,8),pos(7383,0,8)
for x = left.x, right.x do rail(pos(x, 0, 8)) end
job=await(request(left,right),300)
assert(job.state=="completed" and job.count==16384,job.reason)
assert(api.release_route(job.route_id,actor))
rail(pos(7384,0,8))
job=await(request(left,pos(7384,0,8)),300)
assert(job.reason=="route_too_long",job.reason)
local unknown=pos(-20,0,-20)
pending[hash(unknown)]=true
local wait=request(unknown,pos(-21,0,-20))
api.step()
assert(api.get_route_job(wait).state=="waiting_for_map")
assert(next(queued))
assert(api.cancel_route_job(wait,actor))
assert(not next(queued))
assert(api.get_route_job(wait).state=="cancelled")
core.registered_nodes["carts:rail"] = nil
core.registered_nodes["carts:powerrail"] = nil
core.registered_nodes["carts:brakerail"] = nil
api=new_api()
assert(api.register_track({name="test:rail"}))
assert(not api.get_track(start))
print("RAILWAY ROUTE MODULE PASS")

if arg[1] == "benchmark" then
    core.registered_nodes["carts:rail"] = {}
    for _, sample in ipairs({{128, 64}, {1024, 512}, {8192, 2048}, {16384, 0}}) do
        local length, elevation = sample[1], sample[2]
        api = new_api()
        local first = pos(-12000, 50, 24)
        local last
        for i = 0, length - 1 do
            last = pos(first.x + i, first.y + math.min(elevation, i), first.z)
            rail(last)
        end
        local elapsed = os.clock()
        job = await(request(first, last), 320)
        elapsed = os.clock() - elapsed
        assert(job.state == "completed" and job.count == length, job.reason)
        local compiled = assert(api.get_route(job.route_id))
        assert(math.abs(compiled.length - (length - 1 + elevation * (math.sqrt(2) - 1))) < 1e-6)
        print(("RAILWAY ROUTE BENCH rails=%d elevation=%d cpu_ms=%.2f"):format(length, elevation, elapsed * 1000))
        assert(api.release_route(job.route_id, actor))
        for i = 0, length - 1 do
            local p = pos(first.x + i, first.y + math.min(elevation, i), first.z)
            world[hash(p)] = nil
            world[hash(vector.offset(p, 0, -1, 0))] = nil
        end
    end
end
