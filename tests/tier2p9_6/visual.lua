local l = luantorio
local mb, furnace = l.multiblock, l.refractory_furnace
local prefix = "luantorio:"
local origin = vector.new(0, 1000, 0)
local function p(x, y, z) return vector.offset(origin, x, y, z) end
local function place(pos, name, param2) core.set_node(pos, {name = name, param2 = param2 or 0}) end
local function direction_param(dir) return core.dir_to_facedir(vector.multiply(dir, -1)) end

local function look(player, eye, target)
    player:add_velocity(vector.multiply(player:get_velocity(), -1))
    player:set_pos(eye)
    local height = player:get_properties().eye_height or 1.625
    local dir = vector.subtract(target, vector.offset(eye, 0, height, 0))
    player:set_look_horizontal(core.dir_to_yaw(dir))
    player:set_look_vertical(math.atan2(-dir.y, math.sqrt(dir.x^2 + dir.z^2)))
end

local function connect(ports)
    for _, port in ipairs(ports) do
        if port.role == "energy_input" then
            for n = 1, 2 do
                local where = vector.add(port.pos, vector.multiply(port.direction, n))
                place(where, prefix .. (port.tier==2 and "cable_mv" or "cable_lv"))
                l.energy.on_node_placed(where)
            end
        elseif port.role == "fluid_output" then
            for n = 1, 2 do place(vector.add(port.pos, vector.multiply(port.direction, n)), prefix .. "brass_pipe") end
            local tank = vector.add(port.pos, vector.multiply(port.direction, 3))
            place(tank, prefix .. "fluid_tank", direction_param(port.direction))
            l.fluid_transfer.touch(port.pos)
            l.fluid_transfer.touch(tank)
        elseif port.role == "item_input" or port.role == "item_output" then
            local flow = port.role == "item_input" and vector.multiply(port.direction, -1) or port.direction
            for n = 1, 2 do
                local where = vector.add(port.pos, vector.multiply(port.direction, n))
                place(where, prefix .. "conveyor", direction_param(flow))
                l.conveyor.rebuild_line_at(where)
            end
        end
    end
end

local function build(pos, name, rotation, formed)
    place(pos, prefix .. name, rotation)
    local ports = {}
    for _, member in ipairs(mb.validate(pos).members) do
        if member.role ~= "air" and member.role ~= "controller" then
            place(member.pos, member.nodes[1], member.direction and direction_param(member.direction))
        end
        if member.port_id then ports[#ports + 1] = member end
    end
    if formed then assert(mb.form(pos)) end
    connect(ports)
end

local function clear(center)
    if mb.get_instance(center) then assert(mb.unform(center)) end
    for x = -4, 4 do
        for y = -1, 2 do
            for z = -4, 4 do
                local pos = vector.offset(center, x, y, z)
                local node = core.get_node(pos)
                if l.conveyor.is_conveyor(node.name) then
                    local old = core.get_meta(pos):to_table()
                    core.remove_node(pos)
                    l.conveyor.remove_at(pos, old)
                else
                    core.remove_node(pos)
                end
            end
        end
    end
end

local function begin(player)
    for x = -14, 14 do
        for z = -10, 12 do
            place(p(x, -2, z), (x + z) % 8 == 0 and "default:stone_block" or "default:stonebrick")
        end
    end
    player:set_physics_override({gravity = 0})
    player:hud_set_flags({hotbar = false, healthbar = false, crosshair = false, wielditem = false, chat = false})
    core.set_timeofday(.38)

    local stages = {}
    local function stage(name, fn, delay) stages[#stages + 1] = {name, fn, delay or .90} end
    local controller = "refractory_furnace_controller"
    local function front() look(player,p(-4.4,1.65,-4.6),p(0,-.04,.8)) end
    local function open(pos)
        look(player,vector.offset(pos,0,.4,-3),pos)
        local node=core.get_node(pos)
        core.registered_nodes[node.name].on_rightclick(pos,node,player,ItemStack(""))
    end
    stage("advanced-metallurgy-ores",function()
        for x=-2,2 do for y=0,2 do place(p(x,y,0),"default:stone") end end
        for i,id in ipairs({"molybdenite","cobaltite","wolframite"}) do place(p(i-2,1,0),prefix.."stone_with_"..id) end
        look(player,p(0,0,-3.6),p(0,1,0))
    end)
    stage("refractory-furnace-construction",function()
        clear(origin); build(origin,controller,0,false); front()
    end)
    stage("refractory-furnace-formed-idle",function() assert(mb.form(origin)); front() end)
    stage("refractory-furnace-inputs",function() look(player,p(-4,.85,-.55),p(0,0,.8)) end)
    stage("refractory-furnace-output",function() look(player,p(4.5,1.2,-1.5),p(0,0,.8)) end)
    stage("refractory-furnace-rear-power",function() look(player,p(4.2,1.55,5.55),p(0,0,1.15)) end)
    for i=0,3 do
        stage("refractory-furnace-orientation-"..i,function() clear(origin); build(origin,controller,i,true);front() end)
    end
    stage("refractory-furnace-formed-active",function()
        clear(origin);build(origin,controller,0,true); front()
        local meta=core.get_meta(origin); local inv=meta:get_inventory()
        inv:set_stack("src_a",1,prefix.."molybdenum_concentrate 8")
        inv:set_stack("src_b",1,prefix.."coal_coke 4")
        meta:set_int("energy",8000);mb.resource_changed(origin,"on_inventory_changed","src_a")
    end,1.6)
    stage("refractory-furnace-recipe-catalog",function() open(origin) end)
    stage("refractory-furnace-single-input",function()
        furnace.ui.close(origin);furnace.cancel(origin)
        local inv=core.get_meta(origin):get_inventory()
        inv:set_stack("src_a",1,"")
        assert(not furnace.select(origin,"tungsten_sintering"))
        inv:set_stack("src_a",1,prefix.."tungsten_dust 6")
        open(origin)
        local def=core.registered_nodes[core.get_node(origin).name]
        assert(def.allow_metadata_inventory_put(origin,"src_b",1,ItemStack(prefix.."coal_coke"),player)==0)
        local previous=inv:get_stack("src_b",1)
        assert(not previous:is_empty())
        assert(def.allow_metadata_inventory_take(origin,"src_b",1,previous,player)==previous:get_count())
    end)
    stage("refractory-furnace-powder-metallurgy",function()
        furnace.ui.close(origin);furnace.cancel(origin)
        local inv=core.get_meta(origin):get_inventory()
        inv:set_stack("src_a",1,"");inv:set_stack("src_b",1,"")
        assert(not furnace.select(origin,"cemented_carbide")); open(origin)
    end)
    stage("molybdenum-steel-recipe",function()
        furnace.ui.close(origin);local pos=p(8,0,0);build(pos,"alloy_furnace_controller",0,true)
        assert(not l.alloy_furnace.select(pos,"molybdenum_steel"));open(pos)
    end)
    stage("advanced-constructor-components",function()
        l.alloy_furnace.ui.close(p(8,0,0))
        local pos=p(8,0,-6);place(pos,prefix.."constructor")
        core.get_meta(pos):set_string("recipe_id","carbide_cutting_insert");open(pos)
    end)
    stage("advanced-assembler-components",function()
        core.close_formspec(player:get_player_name(),"")
        local pos=p(-8,0,0);build(pos,"assembler_controller",0,true)
        assert(not l.assembler.select(pos,"carbide_drill_head"));open(pos)
    end)
    stage("advanced-metallurgy-materials",function()
        l.assembler.ui.close(p(-8,0,0))
        local items={"molybdenite_lump","cobaltite_lump","wolframite_lump","crushed_molybdenite","crushed_cobaltite","crushed_wolframite",
            "molybdenum_concentrate","cobalt_concentrate","tungsten_concentrate","molybdenum_ingot","cobalt_dust","cobalt_ingot","tungsten_dust",
            "tungsten_ingot","tungsten_carbide_powder","cemented_carbide","molybdenum_steel_ingot","molybdenum_steel_plate","molybdenum_steel_shaft",
            "molybdenum_steel_gear","tungsten_rod","tungsten_wire","carbide_cutting_insert","heavy_duty_bearing","tungsten_heating_element","carbide_drill_head"}
        local inv=player:get_inventory()
        for i,name in ipairs(items) do inv:set_stack("main",i,prefix..name) end
        core.show_formspec(player:get_player_name(),"metallurgy:stock","formspec_version[8]size[11,6]label[.6,.5;Advanced metallurgy]list[current_player;main;.6,1;8,4;]")
    end)
    stage("carbide-drill-head-maintenance",function()
        core.close_formspec(player:get_player_name(),"metallurgy:stock")
        local state=l.drills.new_state(true)
        state.head_type,state.head_remaining,state.energy="carbide",3600,2400
        state.biofuel,state.auto_refuel,state.energy=3000,true,0
        player:set_wielded_item(assert(l.drills.write(ItemStack(prefix.."drill_t2"),state)))
        for i,id in ipairs(l.drills.head_order) do player:get_inventory():set_stack("main",i+1,l.drills.heads[id].item) end
        l.drills.show_maintenance(player)
    end)
    local targets={"molybdenite","cobaltite","wolframite"}
    for tier,mineral in ipairs(targets) do
        stage("carbide-drill-head-mining-t"..tier,function()
            core.close_formspec(player:get_player_name(),"")
            local target=p(0,0,-8)
            place(target,prefix.."stone_with_"..mineral)
            local state=l.drills.new_state(true)
            state.head_type,state.head_remaining,state.mode="carbide",2,"1x1"
            state.energy=tier==1 and 0 or 20
            player:set_wielded_item(assert(l.drills.write(ItemStack(prefix.."drill_t"..tier),state)))
            look(player,p(0,-1,-10.65),target)
            player:hud_set_flags({crosshair=true,wielditem=true})
            core.after(2.15,function()
                local result=l.drills.read(player:get_wielded_item())
                assert(core.get_node(target).name=="air" and result.head_remaining==0 and result.energy==0)
                core.log("action","CARBIDE DIG PASS "..tier)
            end)
        end,.50)
    end
    stage("advanced-metallurgy-production-line",function()
        look(player,p(66,14,-13),p(68,0,15))
        dofile(core.get_modpath("thermal_visual").."/network.lua")(48)
    end,1.4)
    local function run(index)
        local entry = stages[index]
        if not player:is_player() or not entry then return end
        entry[2]()
        core.after(entry[3], function()
            if entry[1] == "refractory-furnace-formed-active" then
                assert(core.get_node(origin).name == prefix .. "refractory_furnace_controller_active")

            end
            core.log("action", "THERMAL CAPTURE " .. player:get_player_name() .. " " .. entry[1])
        end)
        core.after(2.55, run, index + 1)
    end
    core.after(.7, run, 1)
end

core.register_on_joinplayer(function(player)
    core.after(0, function()
        core.emerge_area(p(-15, -3, -12), p(96, 7, 40), function(_, _, left)
            if left == 0 then
                for x=48,96,16 do for z=0,32,16 do core.forceload_block(p(x,0,z),true) end end
                core.after(.6, begin, player)
            end
        end)
    end)
end)
