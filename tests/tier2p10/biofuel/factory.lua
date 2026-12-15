return function(env)
    local l,P=luantorio,"luantorio:"
    local p,set,m,inv,tick=env.p,env.set,env.m,env.inv,env.tick
    local get=function(pos) return core.get_node(pos).name end
    local fluid,energy,storage=l.fluids,l.energy,l.storage
    if env.suite=="scale" then
        local all={}
        for i=1,20 do
            local x,z=4+(i-1)%5*6,4+math.floor((i-1)/5)*6
            local pos,filler=p(x,z),p(x+3,z)
            env.form(pos,0)
            inv(pos):set_stack("src",1,"farming:wheat 40")
            env.put(pos,"water","water",40)
            m(pos):set_int("energy",4000)
            set(filler,P.."fluid_filler")
            inv(filler):set_stack("src",1,P.."empty_fuel_canister 10")
            env.put(filler,"main","ethanol",50)
            m(filler):set_int("energy",1000)
            all[i]={pos,filler}
        end
        for _, count in ipairs({1,10,20}) do
            local times={}
            for _=1,10 do
                local t=core.get_us_time()
                for i=1,count do tick(all[i][1]); tick(all[i][2]) end
                times[#times+1]=(core.get_us_time()-t)/1000
            end
            table.sort(times)
            env.log(("scale %d paired machines, group tick median %.3f ms, maximum %.3f ms, Lua heap %.0f KiB")
                :format(count,times[5],times[10],collectgarbage("count")))
        end
        env.done()
        return
    end

    local actual_clock=core.get_us_time
    local actor, loot = {index=1},core.create_detached_inventory("biofuel_factory_player",{})
    loot:set_size("main",32)
    local root=p(5,29)
    actor.pos=vector.offset(root,0,-1,-2)
    actor.aim=root
    function actor:is_player() return true end
    function actor:get_player_name() return "biofuel_actor" end
    function actor:get_pos() return self.pos end
    function actor:get_look_dir() return vector.direction(vector.offset(self.pos,0,1.625,0),self.aim) end
    function actor:get_look_horizontal() return 0 end
    function actor:get_properties() return {eye_height=1.625} end
    function actor:get_hp() return 20 end
    function actor:get_player_control() return {dig=true} end
    function actor:get_inventory() return loot end
    function actor:get_wield_list() return "main" end
    function actor:get_wield_index() return self.index end
    function actor:get_wielded_item() return loot:get_stack("main",self.index) end
    function actor:set_wielded_item(stack) loot:set_stack("main",self.index,stack) end
    local original_player,original_lookup=core.is_player,core.get_player_by_name
    core.is_player=function(obj) return obj==actor or original_player(obj) end
    core.get_player_by_name=function(name) return name=="biofuel_actor" and actor or original_lookup(name) end
    core.set_player_privs("biofuel_actor",{interact=true})
    local function count(name)
        local result=0
        for _, stack in ipairs(loot:get_list("main")) do
            if stack:get_name()==name then result=result+stack:get_count() end
        end
        return result
    end
    local function cut_tree()
        set(vector.offset(root,0,-1,0),"default:dirt")
        for y=0,7 do set(vector.offset(root,0,y,0),"default:tree") end
        for x=-2,2 do
            for z=-2,2 do
                if x~=0 or z~=0 then set(vector.offset(root,x,7,z),"default:leaves") end
            end
        end
        local saw=l.chainsaws
        actor:set_wielded_item(assert(saw.write(ItemStack(P.."chainsaw_t2"),
            {id="909",mode="whole_tree",energy=0,fuel=0,biofuel=0,auto_refuel=true})))
        loot:set_stack("main",2,P.."ethanol_canister")
        local after=core.after
        local pending,operation
        core.after=function(delay, callback, context, ...)
            if type(context)=="table" and context.player==actor and context.duration_us then
                pending,operation=callback,context
                return
            end
            return after(delay,callback,context,...)
        end
        local planning={}
        for i=1,20 do
            local began=actual_clock()
            assert(l.trees.detect_tree(root))
            planning[i]=(actual_clock()-began)/1000
        end
        table.sort(planning)
        env.log(("Whole Tree detection over 20 samples, median %.3f ms, maximum %.3f ms")
            :format(planning[10],planning[20]))
        local start=actual_clock()
        saw.use(actor,{type="node",under=root,above=vector.offset(root,0,0,-1)})
        core.after=after
        assert(pending and operation and operation.plan,"Whole Tree plan with automatic refuel")
        assert(saw.read(actor:get_wielded_item()).biofuel==0 and count(P.."ethanol_canister")==1)
        core.get_us_time=function() return start+operation.duration_us+500000 end
        assert(pending(operation))
        core.get_us_time=actual_clock
        local state=saw.read(actor:get_wielded_item())
        local logs,leaves=count("default:tree"),count("default:leaves")
        assert(logs==8 and leaves==24 and state.biofuel==2000-10*logs-leaves)
        assert(count(P.."empty_fuel_canister")==1)
        env.log(("T2 Whole Tree made %d logs and %d leaves with one 5 L refill and used %d of 2000 units")
            :format(logs,leaves,2000-state.biofuel))
        return logs,leaves
    end
    local logs,leaves=cut_tree()
    local tool_stock={actor:get_wielded_item()}
    actor.index=32
    -- Supply an established organic line with the actual Whole Tree harvest.
    -- The leftover foliage stays in the player's bag.
    assert(loot:remove_item("main","default:tree 8"):get_count()==8)
    assert(loot:remove_item("main","default:leaves 8"):get_count()==8)
    local function craft(items,width)
        return core.get_craft_result({method="normal",width=width or 3,items=items}).item
    end
    local crop_count=0
    local function harvest(soils, mulch)
        local light=core.get_node_light
        core.get_node_light=function() return 14 end
        for i, tier in ipairs({"mulched","fertilized","enriched"}) do
            local soil_pos=p(2+i,21)
            set(vector.offset(soil_pos,0,-1,0),"default:cobble")
            local soil=ItemStack(soils[tier])
            core.item_place(soil,actor,{type="node",under=vector.offset(soil_pos,0,-1,0),above=soil_pos})
            local crop=vector.offset(soil_pos,0,1,0)
            local pointed={type="node",under=soil_pos,above=crop}
            local hoe=ItemStack("farming:hoe_wood")
            hoe:get_definition().on_use(hoe,actor,pointed)
            set(p(2+i,23),"default:water_source")
            for _, abm in ipairs(core.registered_abms) do
                if abm.label=="Farming soil" then abm.action(soil_pos,core.get_node(soil_pos)) end
            end
            actor:set_wielded_item("")
            for _=1,16 do
                local seed=ItemStack("farming:seed_wheat")
                assert(seed:get_definition().on_place(seed,actor,pointed):is_empty())
                for stage=1,8 do
                    local timer=core.get_node_timer(crop)
                    local elapsed=timer:get_timeout()
                    timer:stop()
                    core.registered_nodes[get(crop)].on_timer(crop,elapsed)
                end
                assert(get(crop)=="farming:wheat_8")
                core.node_dig(crop,core.get_node(crop),actor)
            end
            assert(l.agriculture.get_fertility(soil_pos).amount==0)
            if i==1 then
                actor.pos=vector.offset(soil_pos,0,0,-1)
                actor:set_wielded_item(mulch)
                assert(l.agriculture.fertilize(soil_pos,{player=actor,stack=mulch}))
            end
        end
        core.get_node_light=light
        crop_count=count("farming:wheat")
        assert(crop_count>=40,"harvest collected " .. crop_count .. " Wheat")
    end
    assert(loadfile(core.get_modpath("biofuel_test") .. "/organic.lua"))({
        p=p,set=set,get=get,craft=craft,logs=logs,leaves=math.min(8,leaves),
        msg=function(_,text) env.log(text) end,done=function() end,final_plot=harvest,
    })

    local fermenter,filler,tank,pump=p(13,33),p(27,33),p(21,34),p(9,34)
    local ports=env.form(fermenter,0)
    set(filler,P.."fluid_filler")
    local facing_east=core.dir_to_facedir(vector.new(-1,0,0))
    set(tank,P.."fluid_tank",facing_east)
    set(pump,P.."water_pump_lv",facing_east)
    set(p(8,34),"default:water_source")
    for x=10,11 do set(p(x,34),P.."brass_pipe") end
    for x=15,20 do set(p(x,34),P.."brass_pipe") end
    for x=22,27 do set(p(x,34),P.."brass_pipe") end
    for _, x in ipairs({10,15,22}) do assert(l.fluid_network.rebuild(p(x,34))) end
    for _, endpoints in ipairs({{p(10,34),pump},{p(11,34),ports.water.pos},
        {p(15,34),ports.ethanol.pos},{p(20,34),tank},{p(22,34),tank},{p(27,34),filler}}) do
        assert(l.fluid_network.can_connect(unpack(endpoints)),"fluid connection " .. core.pos_to_string(endpoints[2]))
    end
    local function east_route(box, belt, tier, kind)
        set(box,P..(kind or "strongbox"))
        set(belt,P..(tier==2 and "conveyor_t2" or "conveyor"),facing_east)
        l.conveyor.rebuild_line_at(belt)
    end
    local source, residue, cans, out=p(10,33),p(16,33),p(25,33),p(29,33)
    east_route(source,p(11,33)); east_route(residue,p(15,33))
    east_route(cans,p(26,33),2,"cache"); east_route(out,p(28,33))
    local gens={p(13,39),p(15,39),p(17,39)}
    for _, generator in ipairs(gens) do
        set(generator,P.."solid_generator")
        assert(l.insert_generator_fuel(generator,ItemStack("default:coal_lump 10")):is_empty())
    end
    local function cable(pos)
        if get(pos)~=P.."cable_lv" then set(pos,P.."cable_lv"); energy.on_node_placed(pos) end
    end
    for _, contact in ipairs({p(13,35),p(9,34,1001),p(27,33,1001),p(13,38),p(15,38),p(17,38)}) do
        for y=contact.y,1004 do cable(p(contact.x,contact.z,y)) end
        for z=contact.z,39 do cable(p(contact.x,z,1004)) end
    end
    for x=9,27 do cable(p(x,39,1004)) end
    assert(energy.get_grid(ports.power.pos) and energy.get_grid(ports.power.pos)==energy.get_grid(filler))
    assert(energy.get_grid(pump)==energy.get_grid(filler))
    core.after(.25,function()
        local steps={}
        for _, callback in ipairs(core.registered_globalsteps) do
            local filename=debug.getinfo(callback,"S").source:match("([^/]+)%.lua$")
            if filename=="api_energy" or filename=="api_fluid_transfer" or filename=="api_transport" then steps[filename]=callback end
        end
        local sim=actual_clock()
        core.get_us_time=function() return sim end
        local seconds,water,work,pump_fe=0,0,0,0
        local function step()
            seconds=seconds+1
            for _, generator in ipairs(gens) do tick(generator) end
            for i=1,20 do
                sim=sim+50000
                if i%10==0 then
                    steps.api_energy(.5)
                    local before=m(pump):get_int("energy")
                    steps.api_fluid_transfer(.5)
                    pump_fe=pump_fe+before-m(pump):get_int("energy")
                    water=water+l.fluid_transfer.device_statistics(pump).production*.5
                    if water==40 then set(p(8,34),"air") end
                end
                steps.api_transport(.05)
            end
            for _, pos in ipairs({fermenter,filler}) do
                local before=m(pos):get_int("energy")
                tick(pos)
                work=work+before-m(pos):get_int("energy")
            end
        end
        local full,empty=P.."ethanol_canister",P.."empty_fuel_canister"
        local refueling={}
        local function insert(where,name,n) assert(storage.insert(where,name,n)==0) end
        local returned=ItemStack(empty.." 2")
        for cycle=1,2 do
            assert(loot:remove_item("main","farming:wheat 20"):get_count()==20)
            insert(source,"farming:wheat",20)
            insert(cans,returned:get_name(),returned:get_count())
            local collected=0
            for _=1,210 do
                step()
                collected=collected+storage.extract(out,full,2-collected)
                if collected==2 then break end
            end
            assert(collected==2,("canisters received %d, produced %d L Water, fermenter %d L Water/%d L Ethanol/%d FE/%s, tank %d L, filler %d L/%d FE/%s/%s")
                :format(collected,water,fluid.get_amount(fermenter,"water"),fluid.get_amount(fermenter,"ethanol"),
                    m(fermenter):get_int("energy"),inv(fermenter):get_stack("src",1):to_string(),
                    fluid.get_amount(tank,"main"),fluid.get_amount(filler,"main"),m(filler):get_int("energy"),
                    inv(filler):get_stack("src",1):to_string(),inv(filler):get_stack("dst",1):to_string()))
            assert(storage.extract(residue,P.."mulch",5)==5)
            -- Both filled canisters enter one actual tool before being returned.
            local drill=l.drills.new_state(false)
            drill.biofuel,drill.auto_refuel=0,true
            actor:set_wielded_item(assert(l.drills.write(ItemStack(P.."drill_t2"),drill)))
            assert(loot:add_item("main",ItemStack(full.." 2")):is_empty())
            for _=1,2 do
                local began=actual_clock()
                assert(l.tool_fuel.refill(actor,actor:get_wielded_item(),l.drills.read,l.drills.write))
                refueling[#refueling+1]=(actual_clock()-began)/1000
            end
            assert(l.drills.read(actor:get_wielded_item()).biofuel==4000)
            local rock=p(7,25)
            set(rock,"default:stone")
            actor.pos=vector.offset(rock,0,-1,-2)
            actor.aim=rock
            local looked=core.registered_nodes["default:stone"]
            looked.on_punch(rock,core.get_node(rock),actor,{type="node",under=rock,above=vector.offset(rock,0,0,-1)})
            sim=sim+2000000
            assert(looked.on_dig(rock,core.get_node(rock),actor) and get(rock)=="air")
            assert(l.drills.read(actor:get_wielded_item()).biofuel==3990)
            tool_stock[#tool_stock+1]=actor:get_wielded_item()
            returned=loot:remove_item("main",empty.." 2")
            assert(returned:get_count()==2)
        end
        core.get_us_time=actual_clock
        core.is_player,core.get_player_by_name=original_player,original_lookup
        assert(water==40 and pump_fe==400 and work==4200)
        assert(l.chainsaws.read(tool_stock[1]).biofuel==1896 and l.drills.read(tool_stock[2]).biofuel==3990
            and l.drills.read(tool_stock[3]).biofuel==3990)
        assert(fluid.get_amount(fermenter,"ethanol")==0 and fluid.get_amount(tank,"main")==0
            and fluid.get_amount(filler,"main")==0)
        env.log(("Factory %d controlled grid seconds, %d Wheat harvested, 40 Wheat and 40 L Water consumed, 20 L Ethanol, 10 Mulch, 4600 FE, 2 canisters reused")
            :format(seconds,crop_count))
        table.sort(refueling)
        env.log(("Exact-slot manual refueling over four samples, median %.3f ms, maximum %.3f ms")
            :format((refueling[2]+refueling[3])/2,refueling[4]))
        env.done()
    end)
end
