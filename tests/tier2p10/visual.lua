local l, P = luantorio, "luantorio:"
local ag = l.agriculture
local key, mark = P.."fertility", P.."player_placed_geology"
local root = core.get_modpath("agriculture_visual")
local function p(x,y,z) return vector.new(x,y,z) end
local function up(pos) return vector.offset(pos,0,1,0) end
local function set(pos,name,param2) core.set_node(pos,{name=name,param2=param2 or 0}) end
local function get(pos) return core.get_node(pos).name end
local function pointed(pos) return {type="node",under=pos,above=up(pos)} end
local function tool(player,stack)
    player:get_inventory():set_stack("main",1,stack)
end
local function announce(player,phase)
    core.log("action","AGRICULTURE CLIENT " .. player:get_player_name() .. " " .. phase)
end
local function scene(player, eye_pos, target)
    local delta=vector.subtract(target,eye_pos)
    local relative_y=delta.y-player:get_properties().eye_height
    player:set_pos(eye_pos)
    player:set_look_horizontal(core.dir_to_yaw(delta))
    player:set_look_vertical(-math.atan(relative_y/math.sqrt(delta.x^2+delta.z^2)))
end
local function fertility(pos) return ag.get_fertility(pos).amount end
local function water_hole(pos)
    set(vector.offset(pos,0,-1,0),"default:cobble")
    set(pos,"default:water_source")
end
local function node_on_timer(pos, elapsed)
    local timer=core.get_node_timer(pos)
    elapsed=elapsed or timer:get_timeout()
    timer:stop()
    core.registered_nodes[get(pos)].on_timer(pos,elapsed)
end
local plot=p(0,5,0)
local locked=p(0,5,1)
local saved_protection=core.is_protected
core.is_protected=function(pos,name)
    return vector.equals(pos,locked) or saved_protection(pos,name)
end
l.mining.register_authorizer(function() return true end)

local function prepare()
    local vm=VoxelManip()
    vm:read_from_map(p(-32,0,-16),p(31,31,31))
    local data=vm:get_data()
    for i,id in ipairs(data) do if id==core.CONTENT_IGNORE then data[i]=core.CONTENT_AIR end end
    vm:set_data(data); vm:write_to_map()
    core.set_timeofday(.5)
    for x=-17,10 do
        for z=-7,11 do set(p(x,4,z),"default:cobble") end
    end
    for i,id in ipairs({"mulched","fertilized","enriched"}) do
        for j,suffix in ipairs({"dirt","soil","soil_wet"}) do
            local sample=p(-5+2*i,5,2+j)
            set(sample,P..id.."_"..suffix)
            core.get_meta(sample):set_int(key,({16,32,64})[i])
        end
    end
    for x=-3,3,2 do water_hole(p(x,4,6)) end
    set(plot,"default:dirt")
    set(locked,"default:dirt")
    local tree=p(-10,5,5)
    set(p(-10,4,5),"default:dirt")
    for y=5,12 do set(p(-10,y,5),"default:tree") end
    for y=12,13 do
        for x=-12,-8 do
            for z=3,7 do
                if x~=-10 or z~=5 or y~=12 then set(p(x,y,z),"default:leaves") end
            end
        end
    end
    return tree
end

local function check_player(player)
    local inventory=player:get_inventory()
    local name=player:get_player_name()
    player:set_physics_override({gravity=0})
    player:add_velocity(vector.multiply(player:get_velocity(),-1))
    local tree=prepare()
    assert(player:get_wield_index()==1)
    local sampled=p(1,5,0)
    local tiers={{"mulched",16},{"fertilized",32},{"enriched",64}}
    for _, tier in ipairs(tiers) do
        local pos=p(-1,5,0)
        set(pos,"air")
        local below=p(-1,4,0)
        local stack=ItemStack(P..tier[1].."_dirt")
        tool(player,stack)
        local placed, where=core.item_place(stack,player,pointed(below))
        assert(where and vector.equals(where,pos) and placed:is_empty())
        assert(fertility(pos)==tier[2])
        assert(core.get_meta(pos):get_string(mark)==get(pos))
        local drops=core.get_node_drops(get(pos))
        assert(#drops==1 and drops[1]=="default:dirt")
        core.node_dig(pos,core.get_node(pos),player)
        assert(get(pos)=="air")
    end
    local hoes=0
    for id, def in pairs(core.registered_tools) do
        if id:match("^farming:hoe_") and def.on_use then
            hoes=hoes+1
            set(sampled,P.."mulched_dirt")
            local soil=core.get_meta(sampled)
            soil:set_int(key,12)
            soil:set_string("owner",name)
            local hoe=ItemStack(id)
            local worked=def.on_use(hoe,player,pointed(sampled))
            assert(worked:get_wear()>0 and get(sampled)==P.."mulched_soil" and fertility(sampled)==12)
            assert(soil:get_string("owner")==name)
        end
    end
    assert(hoes>0)
    -- Ordinary geological placement also survives the Farming hoe and the
    -- native hydration ABM before Quarry checks eligibility.
    set(sampled,"air")
    local _,where=core.item_place(ItemStack("default:dirt"),player,pointed(p(1,4,0)))
    assert(where and core.get_meta(sampled):get_string(mark)=="default:dirt")
    local hoe=ItemStack("farming:hoe_wood")
    hoe:get_definition().on_use(hoe,player,pointed(sampled))
    for _, abm in ipairs(core.registered_abms) do
        if abm.label=="Farming soil" then abm.action(sampled,core.get_node(sampled)) end
    end
    assert(get(sampled)=="default:dirt" and core.get_meta(sampled):get_string(mark)=="default:dirt")
    local plan,reason=l.mining.inspect(sampled,{owner=name})
    assert(not plan and reason=="placed_geology",tostring(reason))
    scene(player,p(0,4.5,-2.7),plot)
    tool(player,P.."organic_fertilizer 4")
    core.after(2,function()
        local feet = player:get_pos()
        local eye = vector.offset(feet,0,player:get_properties().eye_height,0)
        local end_pos = vector.add(eye,vector.multiply(player:get_look_dir(),5))
        local hit = core.raycast(eye,end_pos,false,false):next()
        core.log("action","AGRICULTURE CLIENT aim " .. core.pos_to_string(feet) .. " " ..
            core.pos_to_string(player:get_look_dir()) .. " " .. (hit and core.pos_to_string(hit.under) or "air"))
        announce(player,"apply")
        local deadline=core.get_us_time()+12000000
        local function after_apply()
            if get(plot)~=P.."fertilized_dirt" then
                assert(core.get_us_time()<deadline,"native fertilizer use was not received")
                core.after(.1,after_apply)
                return
            end
            assert(fertility(plot)==32 and inventory:get_stack("main",1):get_count()==2)
            announce(player,"applied")
            core.after(2,function()
                local plain=ItemStack(P.."organic_fertilizer 2")
                local function apply(pos,stack)
                    tool(player,stack)
                    return ag.fertilize(pos,{player=player,stack=ItemStack(stack)})
                end
                local ok,reason=apply(plot,plain)
                assert(not ok and reason=="already_full")
                ok,reason=apply(locked,plain)
                assert(not ok and reason=="protected" and inventory:get_stack("main",1):equals(plain))
                assert(plain:get_definition().on_place(plain,player,pointed(locked)):equals(plain))
                assert(not ag.fertilize(plot,{player=player,stack=ItemStack(P.."organic_fertilizer 4")}))
                ok,reason=apply(plot,ItemStack(P.."mulch 5"))
                assert(not ok and reason=="weaker_material")
                ok,reason=apply(plot,ItemStack(P.."enriched_fertilizer 3"))
                assert(not ok and reason=="insufficient_material")
                local commit=l.drills.commit_slots
                l.drills.commit_slots=function() return false end
                ok,reason=apply(plot,ItemStack(P.."enriched_fertilizer 4"))
                l.drills.commit_slots=commit
                assert(not ok and reason=="inventory_changed" and fertility(plot)==32)
                assert(inventory:get_stack("main",1):get_count()==4)
                ok,reason=apply(plot,ItemStack(P.."enriched_fertilizer 4"))
                assert(ok and reason:is_empty() and fertility(plot)==64)
                core.get_meta(plot):set_int(key,1)
                local hoe=ItemStack("farming:hoe_wood")
                hoe:get_definition().on_use(hoe,player,pointed(plot))
                water_hole(p(-2,4,0))
                for _, abm in ipairs(core.registered_abms) do
                    if abm.label=="Farming soil" then abm.action(plot,core.get_node(plot)) end
                end
                assert(get(plot)==P.."enriched_soil_wet")
                local seed=ItemStack("farming:seed_wheat")
                local result=seed:get_definition().on_place(seed,player,pointed(plot))
                assert(result:is_empty())
                node_on_timer(up(plot),200)
                node_on_timer(up(plot))
                assert(get(up(plot))=="farming:wheat_2" and get(plot)=="farming:soil_wet" and fertility(plot)==0)
                announce(player,"depleted")
                core.after(2,function()
                    core.get_meta(plot):set_string("infotext","Field A")
                    local timeout=core.get_node_timer(up(plot)):get_timeout()
                    ok,reason=apply(plot,ItemStack(P.."organic_fertilizer 2"))
                    assert(ok and reason:is_empty() and fertility(plot)==32)
                    assert(get(up(plot))=="farming:wheat_2" and core.get_meta(plot):get_string("infotext")=="Field A")
                    assert(core.get_node_timer(up(plot)):get_timeout()==timeout)
                    core.get_meta(plot):set_int(key,11)
                    ok,reason=apply(plot,ItemStack(P.."organic_fertilizer 3"))
                    assert(ok and reason:get_count()==1 and fertility(plot)==32)
                    local crop=up(plot)
                    for _=1,6 do node_on_timer(crop) end
                    assert(get(crop)=="farming:wheat_8" and fertility(plot)==27)
                    tool(player,ItemStack(""))
                    core.node_dig(crop,core.get_node(crop),player)
                    assert(get(crop)=="air")
                    local cotton=ItemStack("farming:seed_cotton")
                    assert(cotton:get_definition().on_place(cotton,player,pointed(plot)):is_empty())
                    node_on_timer(crop,200)
                    assert(get(crop)=="farming:cotton_1")
                    scene(player,p(0,8,-.4),p(0,5,4))
                    local S=core.get_translator("luantorio")
                    core.show_formspec(name,"agriculture_visual:materials",
                        "formspec_version[4]size[13,2.9]" ..
                        "item_image[1.25,0.35;1.4,1.4;luantorio:mulch]" ..
                        "item_image[5.5,0.35;1.4,1.4;luantorio:organic_fertilizer]" ..
                        "item_image[9.9,0.35;1.4,1.4;luantorio:enriched_fertilizer]" ..
                        "label[0.9,2.25;" .. core.formspec_escape(S("Mulch")) .. "]" ..
                        "label[4.4,2.25;" .. core.formspec_escape(S("Organic Fertilizer")) .. "]" ..
                        "label[8.8,2.25;" .. core.formspec_escape(S("Enriched Fertilizer")) .. "]")
                    announce(player,"materials")
                    core.after(3,function()
                        core.close_formspec(name,"agriculture_visual:materials")
                        announce(player,"plots")
                        core.after(2,function()
                            scene(player,p(-10,4.5,1.8),tree)
                            tool(player,P.."chainsaw_t1")
                            inventory:set_stack("main",2,"default:coal_lump 2")
                            announce(player,"tree")
                            local tree_deadline=core.get_us_time()+18000000
                            local function await_tree()
                                if get(tree)~="air" then
                                    assert(core.get_us_time()<tree_deadline,"native chainsaw did not fell the tree")
                                    core.after(.1,await_tree)
                                    return
                                end
                                local function count(item)
                                    local n=0
                                    for _, stack in ipairs(inventory:get_list("main")) do
                                        if stack:get_name()==item then n=n+stack:get_count() end
                                    end
                                    return n
                                end
                                assert(count("default:tree")==8 and count("default:leaves")>=8)
                                announce(player,"harvested")
                                local vm=VoxelManip()
                                vm:read_from_map(p(0,992,0),p(31,1023,31))
                                local data=vm:get_data()
                                for i,id in ipairs(data) do if id==core.CONTENT_IGNORE then data[i]=core.CONTENT_AIR end end
                                vm:set_data(data); vm:write_to_map()
                                for x=0,24 do for z=0,17 do set(p(x,999,z),"default:cobble") end end
                                local logs,leaves=8,8
                                inventory:remove_item("main","default:tree 8")
                                inventory:remove_item("main","default:leaves 8")
                                for _, pos in ipairs({p(7,1000,7),p(23,1000,7),p(7,1000,23),p(23,1000,23)}) do
                                    assert(core.forceload_block(pos,true))
                                end
                                local bed=p(12,1000,7)
                                core.after(.5,function()
                                    assert(loadfile(root .. "/industry.lua"))({
                                    logs=logs,leaves=leaves,
                                    p=function(x,z,y) return p(x,y or 1000,z) end,set=set,get=get,
                                    craft=function(items,width)
                                        return core.get_craft_result({method="normal",width=width or 3,items=items}).item
                                    end,
                                    msg=function(_,text) core.log("action","AGRICULTURE CLIENT " .. text) end,
                                    final_plot=function(soils, refill)
                                        scene(player,p(12,999.5,4.7),bed)
                                        local soil=soils.mulched
                                        local _, where=core.item_place(soil,player,pointed(p(12,999,7)))
                                        assert(where and vector.equals(where,bed) and fertility(bed)==16)
                                        local hoe=ItemStack("farming:hoe_wood")
                                        hoe:get_definition().on_use(hoe,player,pointed(bed))
                                        water_hole(p(12,999,8))
                                        for _, abm in ipairs(core.registered_abms) do
                                            if abm.label=="Farming soil" then abm.action(bed,core.get_node(bed)) end
                                        end
                                        assert(get(bed)==P.."mulched_soil_wet")
                                        local crop=up(bed)
                                        local light=core.get_node_light
                                        core.get_node_light=function() return 14 end
                                        for _=1,3 do
                                            local seed=ItemStack("farming:seed_wheat")
                                            assert(seed:get_definition().on_place(seed,player,pointed(bed)):is_empty())
                                            node_on_timer(crop,200)
                                            for _=1,7 do node_on_timer(crop) end
                                            assert(get(crop)=="farming:wheat_8")
                                            core.node_dig(crop,core.get_node(crop),player)
                                        end
                                        core.get_node_light=light
                                        assert(get(bed)=="farming:soil_wet" and fertility(bed)==0)
                                        tool(player,refill)
                                        local applied=ag.fertilize(bed,{player=player,stack=refill})
                                        assert(applied and fertility(bed)==16)
                                        announce(player,"recycled-soil")
                                    end,
                                    done=function()
                                        scene(player,p(12,1005,3),p(12,1000,9))
                                        announce(player,"factory")
                                    end,
                                    })
                                end)
                            end
                            core.after(.1,await_tree)
                        end)
                    end)
                end)
            end)
        end
        core.after(.1,after_apply)
    end)
end

core.register_on_joinplayer(function(player)
    core.after(2,check_player,player)
end)
