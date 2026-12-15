local l,P=luantorio,"luantorio:"
local function p(x,y,z) return vector.new(x,y,z) end
local function place(pos,name,rotation) core.set_node(pos,{name=name,param2=rotation or 0}) end
local function above(pos) return vector.offset(pos,0,1,0) end
local function aim(player,pos,target)
    player:set_pos(pos)
    local d=vector.subtract(target,vector.offset(pos,0,player:get_properties().eye_height,0))
    player:set_look_horizontal(core.dir_to_yaw(d))
    player:set_look_vertical(math.atan2(-d.y,math.sqrt(d.x^2+d.z^2)))
end
local function signal(player,stage)
    core.log("action","BIOFUEL CLIENT " .. player:get_player_name() .. " " .. stage)
end
local fermenter,filler,plot=p(0,5,0),p(4,5,0),p(-4,5,0)
local function init()
    local vm=VoxelManip()
    vm:read_from_map(p(-16,0,-16),p(15,15,15))
    local data=vm:get_data()
    for i,id in ipairs(data) do if id==core.CONTENT_IGNORE then data[i]=core.CONTENT_AIR end end
    vm:set_data(data); vm:write_to_map()
    core.set_timeofday(.5)
    for x=-9,9 do for z=-7,7 do place(p(x,3,z),"default:cobble") end end
    for x=-5,6 do place(p(x,4,0),"luantorio:industrial_casing") end
    for x=-5,5 do place(p(x,4,1),"luantorio:industrial_casing") end
    place(fermenter,P.."fermenter_controller")
    for _, member in ipairs(l.multiblock.validate(fermenter).members) do
        if member.role~="controller" then
            place(member.pos,member.nodes[1],member.direction
                and core.dir_to_facedir(vector.multiply(member.direction,-1)))
        end
    end
    assert(l.multiblock.form(fermenter))
    l.fluids.insert(fermenter,"water","water",32,{kind="internal"})
    l.fluids.insert(fermenter,"ethanol","ethanol",16,{kind="internal"})
    local meta=core.get_meta(fermenter)
    meta:set_int("energy",3200)
    meta:get_inventory():set_stack("src",1,"farming:wheat 20")
    l.multiblock.resource_changed(fermenter,"on_inventory_changed","src")
    place(filler,P.."fluid_filler")
    l.fluids.insert(filler,"main","ethanol",30,{kind="internal"})
    local filler_meta=core.get_meta(filler)
    filler_meta:set_int("energy",1530)
    filler_meta:get_inventory():set_stack("src",1,P.."empty_fuel_canister 3")
    l.machines.wake(filler)
    place(plot,"farming:soil_wet")
    place(p(-3,4,1),"default:water_source")
    place(p(-3,3,1),"default:cobble")
end

core.register_on_joinplayer(function(player)
    player:set_physics_override({gravity=0})
    player:add_velocity(vector.multiply(player:get_velocity(),-1))
    core.after(2,function()
        player:set_pos(p(6,5,-4))
        init()
        aim(player,p(3.1,5.4,-5.2),p(1,4.7,.3))
        signal(player,"factory")
        core.after(2,function()
            aim(player,p(.3,4.1,-3.3),fermenter)
            l.fermenter.ui.open(fermenter,player)
            signal(player,"fermenter")
            core.after(2.2,function()
                l.fermenter.ui.close(fermenter)
                aim(player,p(4.5,4.15,-3.1),filler)
                core.registered_nodes[core.get_node(filler).name].on_rightclick(filler,core.get_node(filler),player,ItemStack(""))
                signal(player,"filler")
                core.after(2.2,function()
                    l.fluid_filler.ui.close(filler)
                    aim(player,p(-2.2,5,-2.5),plot)
                    local inventory=player:get_inventory()
                    inventory:set_stack("main",1,P.."organic_fertilizer 2")
                    assert(l.agriculture.fertilize(plot,{player=player,stack=player:get_wielded_item()}))
                    local crop=above(plot)
                    local seed=ItemStack("farming:seed_wheat")
                    local result=seed:get_definition().on_place(seed,player,{type="node",under=plot,above=crop})
                    assert(result and result:is_empty())
                    local timer=core.get_node_timer(crop)
                    timer:stop()
                    core.registered_nodes[core.get_node(crop).name].on_timer(crop,200)
                    signal(player,"fertile")
                    core.after(2,function()
                        local state=l.drills.new_state(false)
                        state.biofuel,state.auto_refuel,state.mode=450,true,"2x3"
                        inventory:set_stack("main",1,assert(l.drills.write(ItemStack(P.."drill_t2"),state)))
                        inventory:set_stack("main",2,P.."ethanol_canister 2")
                        signal(player,"tool")
                        core.after(2,function()
                            l.drills.show_maintenance(player)
                            signal(player,"refuel")
                            local function checked()
                                if not player:is_player() then return end
                                local held=l.drills.read(player:get_wielded_item())
                                if held.biofuel==450 or held.auto_refuel then core.after(.1,checked); return end
                                assert(held.biofuel==2450)
                                assert(inventory:contains_item("main",P.."ethanol_canister"))
                                assert(inventory:contains_item("main",P.."empty_fuel_canister"))
                                signal(player,"refuel_checked")
                            end
                            core.after(.1,checked)
                        end)
                    end)
                end)
            end)
        end)
    end)
end)
