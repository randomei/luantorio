local l = luantorio
local scenes = {}
local first_cuts = {}
local motor, motor_starts, motor_stops = nil, 0, 0
local play_sound, stop_sound = core.sound_play, core.sound_stop
core.sound_play = function(spec, parameters, ephemeral)
    local handle = play_sound(spec, parameters, ephemeral)
    if spec == "luantorio_chainsaw_work" then
        assert(handle and parameters.loop and not motor, "one positional motor loop")
        motor, motor_starts = handle, motor_starts + 1
    end
    return handle
end
core.sound_stop = function(handle)
    if handle == motor then motor, motor_stops = nil, motor_stops + 1 end
    return stop_sound(handle)
end
local requested_crafts = {}
local saved = core.get_mod_storage()
local function p(x,y,z) return vector.new(x, 1000+y, z) end
local function place(pos, name) core.set_node(pos, {name=name}) end
local function count(player, item)
    local total = 0
    for _, stack in ipairs(player:get_inventory():get_list("main")) do
        if stack:get_name() == item then total = total + stack:get_count() end
    end
    return total
end
local function look(player, eye, target)
    player:set_pos(eye)
    player:add_velocity(vector.multiply(player:get_velocity(), -1))
    local height = player:get_properties().eye_height or 1.625
    local delta = vector.subtract(target, vector.offset(eye,0,height,0))
    player:set_look_horizontal(core.dir_to_yaw(delta))
    player:set_look_vertical(math.atan2(-delta.y, math.sqrt(delta.x^2 + delta.z^2)))
end
local function saw(tier, energy, fuel)
    return assert(l.chainsaws.write(ItemStack("luantorio:chainsaw_t" .. tier),
        {id = tostring(tier), mode = "whole_tree", energy = energy or 0, fuel = fuel or 0}))
end

local function craft(player, tier)
    local t1 = saw(1,0,317)
    local t2 = saw(2,5400)
    for _, old in ipairs({t1,t2}) do old:get_meta():set_string("chainsaw_mode","single") end
    local recipes = {
        {"luantorio:iron_plate", "luantorio:saw_chain", "luantorio:iron_plate", "luantorio:iron_gear",
            "luantorio:bronze_bushing", "luantorio:induction_coil", "", "luantorio:insulating_substrate", ""},
        {t1, "luantorio:steel_shaft", "luantorio:reinforced_plate", "", "", "", "", "", ""},
        {"", "luantorio:gearbox", "", "luantorio:bearing", t2, "luantorio:servo_motor", "", "", ""},
    }
    local inv = player:get_inventory()
    inv:set_list("main", {})
    inv:set_stack("craftresult",1,"")
    inv:set_list("craft",recipes[tier])
    local name = player:get_player_name()
    requested_crafts[name] = tier
    core.show_formspec(name,"forestry_visual:craft", "formspec_version[8]size[9.2,8.0]"
        .. "list[current_player;craft;0.6,0.5;3,3;]list[current_player;craftpreview;5.5,1.75;1,1;]"
        .. "list[current_player;main;0.6,4.0;7,3;]listring[current_player;main]listring[current_player;craft]")
end

core.register_on_craft(function(stack, player)
    local name = player:get_player_name()
    local tier = requested_crafts[name]
    if not tier then return end
    local state, tool = l.chainsaws.read(stack)
    assert(state and tool.tier==tier and state.energy==(tier==3 and 5400 or 0) and state.fuel==0)
    assert(state.mode==(tier==1 and "whole_tree" or "single"))
    if tier>1 then assert(state.id==tostring(tier-1)) end
    requested_crafts[name] = nil
    core.log("action", "FORESTRY CLIENT CRAFT " .. tier)
end)
local station, target = p(-7,0,-2), p(0,0,0)
local marked = p(3,0,-1)
local neighbor = p(5,0,1)
local show_formspec = core.show_formspec
core.show_formspec = function(name, id, formspec)
    show_formspec(name, id, formspec)
    if id:match("^luantorio:chainsaw_") then core.log("action", "FORESTRY CLIENT SHOW " .. id) end
end

local function inventory(player)
    local inv = player:get_inventory()
    inv:set_list("main", {})
    inv:set_stack("main", 1, saw(1,0,246))
    inv:set_stack("main", 2, saw(2,5400))
    inv:set_stack("main", 3, saw(3,12400))
    inv:set_stack("main", 4, "luantorio:saw_chain 4")
    inv:set_stack("main", 5, "default:coal_lump 2")
end

local function grow_scene(player)
    for x=-13,13 do for z=-14,9 do
        place(p(x,-1,z), "default:dirt_with_grass")
        place(p(x,-2,z), "default:dirt")
    end end
    for y=0,5 do place(p(0,y,0), "default:tree") end
    for y=4,7 do for z=-2,2 do for x=-2,2 do
        if (x==0 and z==0 and y>=6) or ((x~=0 or z~=0) and math.abs(x)+math.abs(z)+(y==7 and 2 or 0) <= 4) then
            place(p(x,y,z), "default:leaves")
        end
    end end end
    for y=0,7 do place(vector.offset(neighbor,0,y,0), "default:pine_tree") end
    for y=3,7 do for z=-1,1 do for x=-1,1 do
        if x~=0 or z~=0 then place(vector.offset(neighbor,x,y,z), "default:pine_needles") end
    end end end
    place(vector.offset(neighbor,0,8,0), "default:pine_needles")
    local under = vector.offset(marked,0,-1,0)
    local _, placed = core.item_place_node(ItemStack("default:tree"), player, {type="node",under=under,above=marked},0)
    assert(placed and l.trees.player_placed(marked,"default:tree"), "normal placement records provenance")
    for x=3,6 do for z=-4,-2 do place(p(x,0,z), "default:wood") end end
    for y=1,3 do for x=3,6 do place(p(x,y,-4), "default:wood") end end
    place(station, "luantorio:charging_station")
    core.get_meta(station):set_int("energy",1200)
    core.get_meta(station):get_inventory():set_stack("tool",1,saw(3,12400))
    local plan = l.trees.detect_tree(target)
    assert(plan.status=="valid" and #plan.logs==6 and #plan.leaves>60)
    scenes[player:get_player_name()] = plan
end

core.register_on_punchnode(function(pos, node, player)
    if not vector.equals(pos, target) then return end
    local name = player:get_player_name()
    if first_cuts[name] then return end
    local stack = player:get_wielded_item()
    local _, tool = l.chainsaws.read(stack)
    local plan = scenes[name]
    local base = core.get_dig_params(core.registered_nodes[node.name].groups, stack:get_tool_capabilities(), 0).time
    local time = base + (0.20 * (#plan.logs - 1) + 0.025 * #plan.leaves) / tool.speed
    assert(time > 1, "native client first-cut time includes the tree")
    local cut = {start = core.get_us_time(), time = time}
    first_cuts[name] = cut
    core.after(time * .55, function()
        if first_cuts[name] ~= cut then return end
        assert(core.get_node(target).name == node.name and count(player,"default:tree") == 0)
        core.log("action", "FORESTRY CLIENT " .. name .. " first block still cutting")
    end)
end)

core.register_on_dignode(function(pos, _, player)
    if not core.is_player(player) then return end
    local name = player:get_player_name()
    local plan = scenes[name]
    if vector.equals(pos, target) then
        local cut = assert(first_cuts[name])
        cut.finished = core.get_us_time()
        assert(cut.finished - cut.start >= (cut.time - .09) * 1000000, "first block cut before size-scaled deadline")
    end
    if plan and vector.equals(pos, plan.logs[#plan.logs].pos) then
        local cut = assert(first_cuts[name])
        core.log("action", ("FORESTRY CLIENT first cut %.3f s, remaining harvest %.3f s"):format(
            (cut.finished - cut.start) / 1000000, (core.get_us_time() - cut.finished) / 1000000))
        core.log("action", "FORESTRY CLIENT " .. name .. " harvest complete")
    end
end)

local function apply(player, stage)
    local inv = player:get_inventory()
    if stage == "setup" then
        inventory(player)
        look(player,p(-7,1,-6),p(-7,4,0))
    elseif stage == "air" then
        look(player,p(-7,1,-6),p(-7,9,0))
    elseif stage == "mode" then
        assert(l.chainsaws.read(player:get_wielded_item()).mode=="single", "native mode button")
    elseif stage == "station" then
        look(player,p(-7,0,-4),station)
    elseif stage == "before" or stage == "after" then
        if stage == "after" then
            assert(not motor and motor_starts == 2 and motor_stops == 2, "motor stopped at harvest completion")
            local plan = scenes[player:get_player_name()]
            assert(core.get_node(target).name=="air" and core.get_node(marked).name=="default:tree"
                and core.get_node(neighbor).name=="default:pine_tree")
            assert(count(player,"default:tree")==#plan.logs and count(player,"default:leaves")==#plan.leaves)
            local state = l.chainsaws.read(player:get_wielded_item())
            assert(state.energy == 12400-#plan.logs*20-#plan.leaves*2)
        end
        look(player,p(-8,3,-11),p(1,3,0))
    elseif stage == "cut" then
        look(player,p(0,0,-2.7),target)
    elseif stage == "released" then
        local name = player:get_player_name()
        assert(first_cuts[name] and not first_cuts[name].finished, "short native cut was started and cancelled")
        assert(core.get_node(target).name == "default:tree" and count(player,"default:tree") == 0)
        assert(not motor and motor_starts == 1 and motor_stops == 1, "motor stopped on release")
        first_cuts[name] = nil
    elseif stage == "depleted" then
        inv:set_stack("main",player:get_wield_index(),saw(3,0))
        look(player,p(5,0,-1.7),neighbor)
    elseif stage == "check" then
        assert(core.get_node(neighbor).name=="default:pine_tree", "depleted tool left primary intact")
    elseif stage:match("^craft[123]$") then
        craft(player,tonumber(stage:sub(-1)))
    elseif stage == "persist" then
        local running = saw(3,5430)
        running:get_meta():set_string("chainsaw_mode","single")
        inv:set_stack("main", 1, running)
        saved:set_string("forestry_restart", player:get_player_name())
    elseif stage == "stop" then
        core.request_shutdown("Native forestry checks complete")
    else
        error("Unknown fixture scene")
    end
    core.log("action", "FORESTRY CLIENT " .. player:get_player_name() .. " " .. stage)
end

core.register_chatcommand("forestry_scene", {
    func = function(name, stage) apply(assert(core.get_player_by_name(name)),stage); return true end,
})
core.register_on_joinplayer(function(player)
    core.after(0,function()
        core.emerge_area(p(-18,-3,-18),p(18,18,18),function(_,_,remaining)
            if remaining == 0 then core.after(.75,function()
                if saved:get_string("forestry_restart") == player:get_player_name() then
                    local state = assert(l.chainsaws.read(player:get_inventory():get_stack("main", 1)))
                    assert(state.id=="3" and state.mode=="single" and state.energy==5430)
                    core.log("action", "FORESTRY CLIENT RESTART PASS")
                    core.request_shutdown("Chainsaw restart verified")
                    return
                end
                player:set_physics_override({gravity=0,speed_walk=0,jump=0})
                grow_scene(player)
                apply(player,"setup")
            end) end
        end)
    end)
end)
