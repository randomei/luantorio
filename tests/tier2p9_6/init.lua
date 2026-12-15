local l, prefix = luantorio, "luantorio:"
local mb, machine, recipes = l.multiblock, l.refractory_furnace, l.recipes
local origin = vector.new(0,1000,0)
local saved = core.get_mod_storage()
local suite = core.settings:get("metallurgy_test_suite")
local function log(s) core.log("action", "METALLURGY " .. s) end
local function done() log("PASS " .. suite); core.request_shutdown("Metallurgy test complete") end
local function form(pos, rotation)
    core.set_node(pos,{name=prefix.."refractory_furnace_controller",param2=rotation})
    local members = mb.validate(pos).members
    local ports = {}
    assert(#members == 27)
    for _, m in ipairs(members) do
        if m.role ~= "controller" then
            local rotation = m.direction and core.dir_to_facedir(vector.multiply(m.direction,-1)) or 3
            core.set_node(m.pos,{name=m.nodes[1],param2=rotation})
        end
        if m.port_id then ports[m.port_id]=m end
    end
    local start = core.get_us_time()
    assert(mb.form(pos))
    return ports, core.get_us_time()-start
end
local function tick(pos)
    return core.registered_nodes[core.get_node(pos).name].on_timer(pos,1)
end
local function seed(pos,recipe,batches,energy)
    local meta=core.get_meta(pos)
    local inv=meta:get_inventory()
    machine.cancel(pos)
    for _,key in ipairs({"src_a","src_b","dst"}) do inv:set_stack(key,1,"") end
    assert(not machine.select(pos,recipe.id))
    for list,role in pairs({src_a="input_a",src_b="input_b"}) do
        local r=recipe[role]
        local input=r and ItemStack({name=r.items[1],count=r.count*batches}) or ItemStack(prefix.."coal_coke 7")
        inv:set_stack(list,1,input)
    end
    meta:set_int("energy",energy)
    return inv
end
local function catchup(pos,seconds)
    local block,clock=core.compare_block_status,core.get_gametime
    core.get_gametime=function() return clock()+200000 end
    core.compare_block_status=function(p,s) return not vector.equals(pos,p) and block(p,s) end
    assert(mb.refresh(pos)=="suspended")
    core.compare_block_status=block
    core.get_meta(pos):set_string("mb_accounted_at",tostring(core.get_gametime()-seconds))
    assert(mb.refresh(pos)=="formed" and mb.refresh(pos)=="formed")
    core.get_gametime=clock
end
local function registry_checks()
    local template=recipes.get_refractory("tungsten_sintering")
    template.signature=nil
    assert(not pcall(recipes.register_refractory,template))
    template.id="fixture_powder"
    for field,values in pairs({
        label={"  "}, energy={-1,0,1.5,2147483648},output={"default:stick 65537","unknown:item"},
        input_a={{items={},count=1}},input_b={false,{items={"default:stone"},count=100}},
    }) do
        for _,value in ipairs(values) do
            local bad=table.copy(template);bad[field]=value
            assert(not pcall(recipes.register_refractory,bad),"invalid recipe accepted for "..field)
        end
    end
    template.energy=9000
    template.input_a.items={prefix.."cobalt_dust",prefix.."tungsten_dust"}
    recipes.register_refractory(template)
    template.input_a.items[1]="default:stone"
    assert(recipes.get_refractory(template.id).input_a.items[1]==prefix.."cobalt_dust")
end

local function fault_checks(pos)
    local real_meta=core.get_meta
    local function proxy(ref,overrides)
        return setmetatable(overrides,{__index=function(_,key)
            return function(_,...) return ref[key](ref,...) end
        end})
    end
    for _,id in ipairs({"tungsten_sintering","cobalt_reduction"}) do
        local recipe=recipes.get_refractory(id)
        for _,field in ipairs({"src_a","src_b","dst","work_progress","energy"}) do
            if field~="src_b" or recipe.input_b then
                local inv=seed(pos,recipe,1,recipe.energy)
                while machine.view(pos).work<recipe.energy-160 do tick(pos) end
                local meta=real_meta(pos)
                local before=meta:to_table()
                local fired=false
                local function omit(key)
                    if key~=field or fired then return false end
                    fired=true
                    return true
                end
                local inventory=proxy(inv,{set_stack=function(_,key,index,value)
                    if not omit(key) then inv:set_stack(key,index,value) end
                end})
                local ref=proxy(meta,{get_inventory=function() return inventory end,
                    set_int=function(_,key,value) if not omit(key) then meta:set_int(key,value) end end})
                core.get_meta=function(p) return vector.equals(pos,p) and ref or real_meta(p) end
                local ok,err=pcall(tick,pos)
                core.get_meta=real_meta
                assert(ok,err)
                assert(fired and mb.get_state(pos)=="invalid")
                for _,key in ipairs({"src_a","src_b","dst"}) do
                    assert(inv:get_stack(key,1):equals(ItemStack(before.inventory[key][1])))
                end
                for _,key in ipairs({"energy","work_progress","assembly_signature","assembly_recipe_signature"}) do
                    assert(meta:get_string(key)==before.fields[key])
                end
                assert(mb.form(pos))
            end
        end
    end
end

local function production()
    dofile(core.get_modpath("metallurgy_test").."/audit.lua")()
    assert(#recipes.refractory==6)
    local catalog=recipes.refractory
    catalog[1].energy=1
    assert(recipes.get_refractory(catalog[1].id).energy==1600)
    local ports
    for rotation=0,3 do
        ports=form(origin,rotation)
        local power=assert(mb.get_energy_port(ports.power.pos), "rotation "..rotation.." state "..tostring(mb.refresh(origin)))
        assert(power.tier==2 and power.energy.capacity==8000 and power.energy.max_input==320)
        for _,p in pairs(ports) do assert(vector.equals(mb.get_port(p.pos).direction,p.direction)) end
        if rotation<3 then assert(mb.unform(origin)) end
    end
    for _,recipe in ipairs(recipes.refractory) do
        local inv=seed(origin,recipe,1,recipe.energy)
        local raw=inv:get_stack("src_b",1)
        tick(origin)
        assert(machine.view(origin).work==160)
        local b=ports.input_b
        if not recipe.input_b then
            assert(l.storage.insert(b.pos,prefix.."coal_coke",1,vector.add(b.pos,b.direction))==1)
            raw=ItemStack("default:stick 13")
            inv:set_stack("src_b",1,raw)
            mb.resource_changed(origin,"on_inventory_changed","src_b")
            assert(machine.view(origin).work==160)
        end
        inv:set_stack("dst",1,"default:stone")
        tick(origin)
        assert(machine.view(origin).work==160)
        inv:set_stack("dst",1,"")
        for _=2,math.ceil(recipe.energy/160) do tick(origin) end
        assert(inv:get_stack("dst",1):equals(ItemStack(recipe.output)))
        assert(inv:get_stack("src_a",1):is_empty() and machine.view(origin).energy==0)
        if not recipe.input_b then assert(inv:get_stack("src_b",1):equals(raw)) end
    end
    for _,row in ipairs({{"molybdenum_reduction",5,10,0,0},{"tungsten_sintering",10,8,0,320},{"cemented_carbide",2,16,1600,0}}) do
        local inv=seed(origin,recipes.get_refractory(row[1]),row[2],8000)
        catchup(origin,200000)
        assert(inv:get_stack("dst",1):get_count()==row[3])
        local view=machine.view(origin)
        assert(view.energy==row[4] and view.work==row[5])
        if row[1]=="tungsten_sintering" then assert(inv:get_stack("src_b",1):to_string()==prefix.."coal_coke 7") end
    end
    for _,row in ipairs({{"molybdenite","molybdenum","gold",360},{"cobaltite","cobalt","gold",360},{"wolframite","tungsten","diamond",480}}) do
        local mineral,metal,rock,cost=unpack(row)
        local ore,lump,crushed,concentrate=prefix.."stone_with_"..mineral,prefix..mineral.."_lump",prefix.."crushed_"..mineral,prefix..metal.."_concentrate"
        assert(core.get_node_drops(ore)[1]==lump and l.drills.material_cost(ore,core.registered_nodes[ore].groups)==2)
        assert(core.registered_nodes[ore].groups.cracky==core.registered_nodes["default:stone_with_"..rock].groups.cracky)
        for _,name in ipairs({ore,lump}) do local r=recipes.get_crushing(name); assert(r.output==crushed and r.energy==cost) end
        local r=recipes.get_sieving_by_input(crushed)
        assert(r.output==concentrate.." 2" and r.byproduct=="default:gravel" and r.energy==120)
        for _,name in ipairs({ore,lump,crushed,concentrate}) do assert(not recipes.get_smelting(name)) end
    end
    local d=l.drills
    local inventory=core.create_detached_inventory("metallurgy_fixture_drill",{})
    inventory:set_size("main",2)
    for tier=1,3 do
        local state=d.new_state(true)
        state.head_remaining=17
        state.energy=tier==3 and 230 or 0
        state.biofuel,state.auto_refuel=1372,true
        local stack=assert(d.write(ItemStack(prefix.."drill_t"..tier),state))
        inventory:set_stack("main",1,stack)
        inventory:set_stack("main",2,prefix.."carbide_drill_head")
        stack=assert(d.replace_head(inventory,"main",1,stack,"carbide"))
        assert(inventory:get_stack("main",2):is_empty())
        if tier==2 then
            assert(d.read(stack).biofuel==1372 and not l.chargeable.inspect(stack))
        elseif tier==3 then
            local added, charged=l.chargeable.insert(stack,400)
            assert(added==400 and d.read(charged).energy==630)
            stack=charged
        end
        local restored=d.read(ItemStack(stack:to_string()))
        assert(restored.head_type=="carbide" and restored.head_remaining==3600)
        state.head_remaining=3601; assert(not d.write(stack,state))
    end
    for _,id in ipairs({"tungsten_dust","tungsten_carbide_powder","cemented_carbide"}) do
        assert(not recipes.get_smelting(prefix..id))
    end
    assert(recipes.get_smelting(prefix.."cobalt_dust").energy==320)
    assert(core.get_craft_result({method="cooking",width=1,items={prefix.."cobalt_dust"}}).item:is_empty())
    local def=assert(core.get_craft_recipe(prefix.."refractory_furnace_controller"))
    assert(def.width==3 and def.items[8]==prefix.."basic_control_circuit")
    for _,name in ipairs(def.items) do assert(core.registered_items[name]) end
    registry_checks()
    fault_checks(origin)
    local output=ports.output
    core.remove_node(output.pos); mb.notify_node_changed(output.pos)
    assert(mb.get_state(origin)=="invalid" and not mb.get_energy_port(ports.power.pos))
    core.set_node(output.pos,{name=output.nodes[1],param2=core.dir_to_facedir(vector.multiply(output.direction,-1))})
    assert(mb.form(origin) and mb.unform(origin))
    done()
end
local function sample(lo,hi)
    local ores={{"molybdenite",-256},{"cobaltite",-384},{"wolframite",-512}}
    local stone=#core.find_nodes_in_area(lo,hi,{"default:stone"})
    for _,ore in ipairs(ores) do
        local mineral,ceiling=unpack(ore)
        local nodes=core.find_nodes_in_area(lo,hi,{prefix.."stone_with_"..mineral})
        local seen,largest={},0
        for _,p in ipairs(nodes) do
            assert(p.y<=ceiling, mineral.." exceeded its generation ceiling")
            seen[core.hash_node_position(p)]=true
        end
        for _,p in ipairs(nodes) do
            local key=core.hash_node_position(p)
            if seen[key] then
                local queue={p}; seen[key]=nil
                local i=1
                while queue[i] do
                    local n=queue[i];i=i+1
                    for _,v in ipairs({{1,0,0},{-1,0,0},{0,1,0},{0,-1,0},{0,0,1},{0,0,-1}}) do
                        local q=vector.offset(n,unpack(v)); local h=core.hash_node_position(q)
                        if seen[h] then seen[h]=nil;queue[#queue+1]=q end
                    end
                end
                largest=math.max(largest,#queue)
            end
        end
        log(("%s y=%d..%d stone=%d ore=%d largest_face_cluster=%d"):format(mineral,lo.y,hi.y,stone,#nodes,largest))
    end
end
local function emerge(lo,hi,fn)
    core.emerge_area(lo,hi,function(_,_,left) if left==0 then core.after(0,fn) end end)
end
core.after(0,function()
    if suite=="geology" then
        local function region(y,next_region)
            local lo,hi=vector.new(0,y,0),vector.new(63,y+63,63)
            emerge(lo,hi,function() sample(lo,hi);next_region() end)
        end
        local bands={-768,-544,-416,-288,-160}
        local function visit(i)
            if not bands[i] then return done() end
            region(bands[i],function() visit(i+1) end)
        end
        visit(1)
    else
        local lo,hi=vector.new(-8,990,-8),vector.new(52,1007,52)
        emerge(lo,hi,function()
            for x=-16,48,16 do for z=-16,48,16 do core.forceload_block(vector.new(x,1000,z),true) end end
            core.after(.75,function()
                if suite=="core" then production()
                elseif suite=="network" then dofile(core.get_modpath("metallurgy_test").."/network.lua")();done()
                elseif suite=="restart" then
                    if saved:get_int("phase")==0 then
                        form(origin,1)
                        seed(origin,recipes.get_refractory("tungsten_sintering"),10,117)
                        tick(origin); saved:set_int("phase",1)
                    else
                        assert(mb.refresh(origin)=="formed")
                        local v=machine.view(origin)
                        assert(v.work==117 and v.energy==0 and v.b:to_string()==prefix.."coal_coke 7")
                    end
                    done()
                elseif suite=="scale" then
                    local units,total={},0
                    for i=1,100 do
                        local pos=vector.offset(origin,(i-1)%10*5,0,math.floor((i-1)/10)*5)
                        local _,us=form(pos,0);total=total+us; units[i]=pos
                        seed(pos,recipes.get_refractory("tungsten_sintering"),10,8000)
                        if i==1 or i==10 or i==100 then
                            local start=core.get_us_time()
                            for _,p in ipairs(units) do assert(mb.validate(p,{bindings=true,require_visuals=true}).valid) end
                            local validated=core.get_us_time()
                            for _,p in ipairs(units) do tick(p) end
                            log(("units=%d formation_sum_ms=%.2f validation_ms=%.2f timers_ms=%.2f"):format(i,total/1000,(validated-start)/1000,(core.get_us_time()-validated)/1000))
                        end
                    end
                    local start=core.get_us_time()
                    for _,p in ipairs(units) do assert(mb.unform(p)) end
                    log(("100 unforms %.2f ms"):format((core.get_us_time()-start)/1000)); done()
                end
            end)
        end)
    end
end)
