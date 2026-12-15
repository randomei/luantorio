local l,P=luantorio,"luantorio:"
local q,mb,R=l.quarry,l.multiblock,l.quarry_regions
local center=vector.new(0,1000,0)
local forms, show = {}, core.show_formspec
core.show_formspec=function(name,form,spec)
    forms[name]=form
    return show(name,form,spec)
end
local function p(x,y,z) return vector.offset(center,x,y,z) end
local function place(pos,name,param2) core.set_node(pos,{name=name,param2=param2 or 0}) end
local function look(player,from,at)
    player:set_pos(from)
    player:add_velocity(vector.multiply(player:get_velocity(),-1))
    local d=vector.subtract(at,vector.offset(from,0,player:get_properties().eye_height or 1.625,0))
    player:set_look_horizontal(core.dir_to_yaw(d))
    player:set_look_vertical(math.atan2(-d.y,math.sqrt(d.x^2+d.z^2)))
end
local function run(player)
    core.set_timeofday(.32)
    player:set_physics_override({gravity=0})
    player:hud_set_flags({hotbar=false,healthbar=false,wielditem=false,chat=false,crosshair=false})
    local stages={}
    local ports={}
    local function stage(name,fn,delay) stages[#stages+1]={name,fn,delay or .8} end
    local function front() look(player,p(-6,2.1,-7),p(0,0,.7)) end
    stage("quarry-construction",function()
        for x=-16,16 do for z=-17,12 do
            place(p(x,-2,z),"default:stonebrick")
        end end
        local anchor, sand=p(-10,0,3),p(-11,0,3)
        place(anchor,"default:stonebrick")
        core.item_place_node(ItemStack("default:sand"),player,{type="node",under=anchor,above=sand})
        place(center,P.."quarry_controller")
        for _,m in ipairs(mb.validate(center).members) do
            if m.role=="air" then place(m.pos,"air")
            elseif m.role~="controller" then
                place(m.pos,m.nodes[1],m.direction and core.dir_to_facedir(vector.multiply(m.direction,-1)))
            end
            if m.port_id then ports[m.port_id]=m end
        end
        front()
    end)
    stage("quarry-construction-plan",function()
        look(player,p(-3,.5,-5),center)
        mb.ui.open(center,player)
    end)
    stage("quarry-formed",function()
        local landing=p(-11,-1,3)
        assert(core.get_node(landing).name=="default:sand"
            and core.get_meta(landing):get_string("luantorio:player_placed_geology")=="default:sand",
            "Player provenance follows the engine's falling sand entity")
        mb.ui.close(center)
        assert(mb.form(center,player))
        local target=vector.add(ports.output.pos,ports.output.direction)
        place(target,P.."conveyor_t2",core.dir_to_facedir(vector.multiply(ports.output.direction,-1)))
        l.conveyor.rebuild_line_at(target)
        front()
    end)
    stage("quarry-rear-mv",function()
        local cable=vector.add(ports.power.pos,ports.power.direction)
        place(cable,P.."cable_mv")
        l.energy.on_node_placed(cable)
        look(player,p(5.5,2.0,6.6),p(0,.1,1.25))
    end)
    local function submit(fields)
        local form=assert(forms[player:get_player_name()])
        assert(core.run_callbacks(core.registered_on_player_receive_fields,5,player,form,fields))
    end
    stage("quarry-marker-link",function()
        look(player,p(0,1.1,-4),center)
        assert(q.ui.open(center,player))
        submit({link=true,depth="1"})
        local wrench=ItemStack(P.."wrench")
        player:set_wielded_item(wrench)
        for _,x in ipairs({-4,4}) do for _,z in ipairs({-8,-1}) do
            local where=p(x,0,z)
            place(where,P.."quarry_marker")
            core.get_meta(where):set_string("marker_owner",player:get_player_name())
            core.registered_items[P.."wrench"].on_place(wrench,player,
                {type="node",under=where,above=vector.offset(where,0,1,0)})
        end end
        assert(not q.region(center),"region waits for confirmation")
    end)
    stage("quarry-gantry-active",function()
        submit({confirm=true})
        assert(q.region(center))
        for x=-3,3 do for z=-7,-2 do
            place(p(x,-1,z),z%3==0 and "default:stone_with_iron" or "default:stone")
        end end
        core.get_meta(center):set_int("energy",16000)
        submit({start=true})
        assert(core.get_meta(center):get_int("quarry_running")==1)
        core.close_formspec(player:get_player_name(),"")
        look(player,p(-10,4,-10),p(0,.2,-3))
    end,4.0)
    stage("quarry-operating",function()
        look(player,p(2,1.2,-4),center)
        assert(q.ui.open(center,player))
    end)
    stage("quarry-output",function()
        core.close_formspec(player:get_player_name(),"")
        q.pause(center,player)
        look(player,p(7,1.2,-4),p(0,-.08,.8))
    end)
    stage("filter-splitter",function()
        local pos=p(8,0,0)
        place(pos,P.."filter_splitter")
        l.logistics.set_filter(pos,"a",1,"default:cobble")
        l.logistics.set_filter(pos,"b",1,P.."wolframite_lump")
        look(player,p(8,.4,-3),pos)
        core.registered_nodes[P.."filter_splitter"].on_rightclick(pos,core.get_node(pos),player,ItemStack(""))
    end)
    local function advance(i)
        local entry=stages[i]
        if not entry or not player:is_valid() then return end
        entry[2]()
        core.after(entry[3],function()
            if entry[1]=="quarry-gantry-active" then
                assert(core.get_node(center).name==P.."quarry_controller_active",core.get_meta(center):get_string("quarry_status"))
                local count=0
                for object in core.objects_in_area(p(-12,-5,-14),p(12,7,5)) do
                    local entity=object:get_luaentity()
                    if entity and entity.name==P.."quarry_visual" then count=count+1 end
                end
                assert(count==5,"five gantry parts are visible")
            end
            core.log("action","QUARRY CAPTURE "..player:get_player_name().." "..entry[1])
            core.after(1.35,advance,i+1)
        end)
    end
    advance(1)
end

core.register_on_joinplayer(function(player)
    player:set_pos(p(0,2,-6))
    core.after(0,function()
        core.emerge_area(p(-24,-8,-24),p(24,12,24),function(_,_,left)
            if left==0 then core.after(1,run,player) end
        end)
    end)
end)
