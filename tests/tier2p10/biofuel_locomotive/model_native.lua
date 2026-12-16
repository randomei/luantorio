-- Disposable native observer of the actual projection at static route samples.
local api = luantorio.railway
local profile = core.settings:get_bool("coal_locomotive_fixture", false)
    and luantorio.coal_rolling_stock or luantorio.biofuel_rolling_stock
local geometry = dofile(core.get_modpath("luantorio") .. "/railway_geometry.lua")
local rail_def = assert(geometry.register(profile))
local V = vector
local rails = {}
for z = 0, 40 do
    rails[#rails + 1] = V.new(0, math.min(math.max(z - 9, 0), 9) - math.max(0, math.min(z - 24, 9)), z)
end
-- Widened observer bay for the right-angle terminal bend.
for x = 1, 8 do rails[#rails + 1] = V.new(x, 0, 40) end

local stages = {
    {"level", 5, 0.3, 1}, {"ascent", 13, 0.2, 1},
    {"crest", 18, -0.5, 1}, {"descent", 28, 0.2, -1},
    {"bend", 40, -0.05, 1},
}

local function inspect(route_id, player)
    local route = assert(api.get_route(route_id))
    local context, old = {player = player}, nil
    for n, stage in ipairs(stages) do
        core.after(3 * (n - 1), function()
            if old then assert(api.remove_vehicle(old, context)) end
            local name, z, offset, orientation = unpack(stage)
            local distance = route.distances[z + 1] + offset
            local pose = assert(geometry.pose(route, distance, rail_def, orientation))
            local eye = V.offset(pose.position, -2.35, 0.15, 0.65)
            if name == "bend" then eye = V.offset(pose.position, 1.65, 0.47, 2.45) end
            player:set_pos(V.offset(eye, 0, -player:get_properties().eye_height, 0))
            local look = V.direction(eye, V.offset(pose.position, 0, -0.10, 0))
            player:set_look_horizontal(core.dir_to_yaw(look))
            player:set_look_vertical(-math.asin(look.y))
            local id, reason = api.create_vehicle(profile.id, {route_id = route_id,
                distance = distance, orientation = orientation}, context)
            assert(id, reason)
            old = id
            core.after(1.35, function() core.log("action", "BIOFUEL MODEL CAPTURE " .. name) end)
        end)
    end
    core.after(3 * #stages, function()
        core.log("action", "BIOFUEL MODEL PASS")
        core.request_shutdown("native projection inspection complete", false, 0)
    end)
end

core.register_on_joinplayer(function(player)
    player:set_physics_override({gravity = 0})
    player:hud_set_flags({hotbar = false, healthbar = false, crosshair = false, wielditem = false})
    core.emerge_area(V.new(-6, -4, -4), V.new(12, 14, 45), function(_, _, pending)
        if pending ~= 0 then return end
        core.after(0, function()
            for i, pos in ipairs(rails) do
                core.set_node(V.offset(pos, 0, -1, 0), {name = "default:stone"})
                core.set_node(pos, {name = "carts:rail"})
                if i < 10 or i > 24 then
                    core.set_node(V.offset(pos, 1, -1, 0), {name = "default:stone"})
                end
            end
            core.fix_light(V.new(-6, -4, -4), V.new(12, 14, 45))
            local job = assert(api.request_route(rails[1], rails[#rails], {player = player}))
            local deadline = core.get_us_time() + 10000000
            local function wait_for_route()
                local state = assert(api.get_route_job(job))
                assert(state.state ~= "rejected", tostring(state.reason))
                assert(core.get_us_time() < deadline, "route compilation took too long")
                if state.state == "completed" then inspect(state.route_id, player)
                else core.after(0.1, wait_for_route) end
            end
            wait_for_route()
        end)
    end)
end)
