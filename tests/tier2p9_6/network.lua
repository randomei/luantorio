-- Real machines, allocation and belts, advanced with a controlled live clock.
return function(x_offset)
    local l, P = luantorio, "luantorio:"
    local mb, r = l.multiblock, l.recipes
    local function pos(x,z,y) return vector.new(x+(x_offset or 0),y or 1000,z) end
    local function place(p,name,rotation) core.set_node(p,{name=P..name,param2=rotation or 0}) end
    local function side(p,d,n) return vector.add(p,vector.multiply(d,n or 1)) end
    local function build(x,z,id)
        local p=pos(x,z)
        place(p,id)
        local m={pos=p}
        for _,cell in ipairs(mb.validate(p).members) do
            if cell.role~="air" and cell.role~="controller" then
                core.set_node(cell.pos,{name=cell.nodes[1],param2=cell.direction and core.dir_to_facedir(vector.multiply(cell.direction,-1)) or 0})
            end
            if cell.port_id then m[cell.port_id]=cell end
        end
        assert(mb.form(p))
        return m
    end
    local function single(x,z,id)
        local p=pos(x,z);place(p,id)
        return {pos=p,input={pos=p,direction=vector.new(-1,0,0)},output={pos=p,direction=vector.new(1,0,0)},
            power={pos=p,direction=vector.new(0,0,1)}}
    end
    local plant=build(4,4,"coal_power_plant_controller")
    local furnace=build(13,4,"refractory_furnace_controller")
    local assembler=build(22,4,"assembler_controller")
    local transformer=build(31,12,"transformer_mv_lv_controller")
    local crusher=single(5,24,"electric_crusher")
    local sieve=build(13,24,"sieve_controller")
    local smelter=single(21,24,"electric_smelter")
    local constructor=single(30,24,"constructor")
    local alloy=build(39,24,"alloy_furnace_controller")
    local function cable(p,tier)
        local name=tier==2 and "cable_mv" or "cable_lv"
        if core.get_node(p).name==P..name then return end
        place(p,name);l.energy.on_node_placed(p)
    end
    local function connect_power(port,tier,bus)
        local p=side(port.pos,port.direction)
        for y=p.y,1004 do cable(vector.new(p.x,y,p.z),tier) end
        for z=math.min(p.z,bus),math.max(p.z,bus) do cable(vector.new(p.x,1004,z),tier) end
    end
    for _,m in ipairs({plant,furnace,assembler}) do connect_power(m.power,2,12) end
    connect_power(transformer.mv_input,2,12)
    for x=4,29 do cable(pos(x,12,1004),2) end
    for _,m in ipairs({crusher,sieve,smelter,constructor,alloy}) do connect_power(m.power,1,32) end
    connect_power(transformer.lv_output,1,32)
    for x=5,40 do cable(pos(x,32,1004),1) end
    assert(l.energy.get_grid(plant.power.pos)==l.energy.get_grid(furnace.power.pos))
    assert(l.energy.get_grid(sieve.power.pos)==l.energy.get_grid(transformer.lv_output.pos))
    local function conveyor(port,input,tier)
        local belt,box=side(port.pos,port.direction),side(port.pos,port.direction,2)
        place(box,"strongbox")
        place(belt,tier==1 and "conveyor" or "conveyor_t2",core.dir_to_facedir(vector.multiply(port.direction,input and 1 or -1)))
        l.conveyor.rebuild_line_at(belt)
        port.box=box
    end
    for _,m in ipairs({furnace,assembler,crusher,sieve,smelter,constructor,alloy}) do
        conveyor(m.input_a or m.input,true,1)
        if m.input_b then conveyor(m.input_b,true,2) end
        conveyor(m.output or m.product,false,2)
        if m.gravel then conveyor(m.gravel,false,1) end
    end
    local soil=l.storage
    assert(soil.insert(plant.coal_input.pos,"default:coal_lump",80,side(plant.coal_input.pos,plant.coal_input.direction))==0)
    local step={}
    for _,fn in ipairs(core.registered_globalsteps) do
        local file=debug.getinfo(fn,"S").source:match("([^/]+)%.lua$")
        if file=="api_energy" or file=="api_transport" then step[file]=fn end
    end
    assert(step.api_energy and step.api_transport)
    local real_clock,seconds=core.get_us_time,0
    local generated,consumed=0,0
    local function fe(m) return core.get_meta(m.pos):get_int("energy") end
    local simulated=real_clock()
    core.get_us_time=function() return simulated end
    local function timer(p) core.registered_nodes[core.get_node(p).name].on_timer(p,1) end
    local function advance(m)
        seconds=seconds+1
        l.fluids.insert(plant.pos,"water","water",1,{kind="internal"})
        local previous=fe(plant)
        timer(plant.pos)
        generated=generated+fe(plant)-previous
        for i=1,20 do
            simulated=simulated+50000
            if i%10==0 then
                local stored=fe(furnace)
                step.api_energy(.5)
                local received=fe(furnace)-stored
                assert(received>=0 and received<=160 and fe(furnace)<=8000)
            end
            step.api_transport(.05)
        end
        local before=fe(m)
        timer(m.pos)
        consumed=consumed+before-fe(m)
    end
    local stock={["luantorio:molybdenite_lump"]=1,["luantorio:cobaltite_lump"]=1,["luantorio:wolframite_lump"]=5,
        [P.."coal_coke"]=8,[P.."coal_dust"]=4,[P.."steel_ingot"]=8,[P.."bronze_bushing"]=1,
        [P.."insulating_substrate"]=1,[P.."steel_drill_head"]=1}
    local function feed(port,id,n)
        assert(stock[id] and stock[id]>=n,"missing intermediate "..id)
        stock[id]=stock[id]-n
        assert(soil.insert(port.box,id,n)==0)
    end
    local function batch(m,a,ca,b,cb,out,co)
        feed(m.input or m.input_a,a,ca)
        if b then feed(m.input_b,b,cb) end
        local receiver=(m.output or m.product).box
        local qty=0
        for i=1,450 do
            advance(m)
            qty=qty+soil.extract(receiver,out,co-qty)
            if qty==co then break end
        end
        assert(qty==co,out.." received "..qty.."/"..co.." energy "..core.get_meta(m.pos):get_int("energy"))
        stock[out]=(stock[out] or 0)+qty
    end
    local function selected(m,api,recipe,n)
        assert(not api.select(m.pos,recipe.id))
        local a,b,out=recipe.input_a,recipe.input_b,ItemStack(recipe.output)
        batch(m,a.items[1],a.count*n,b and b.items[1],b and b.count*n,out:get_name(),out:get_count()*n)
    end
    for _,row in ipairs({{"molybdenite","molybdenum",1},{"cobaltite","cobalt",1},{"wolframite","tungsten",5}}) do
        local mineral,metal,n=unpack(row)
        local crushed,concentrate=P.."crushed_"..mineral,P..metal.."_concentrate"
        batch(crusher,P..mineral.."_lump",n,nil,nil,crushed,n)
        batch(sieve,crushed,n,nil,nil,concentrate,2*n)
        selected(furnace,l.refractory_furnace,r.get_refractory(metal.."_reduction"),n)
    end
    batch(smelter,P.."cobalt_dust",1,nil,nil,P.."cobalt_ingot",1)
    for _,job in ipairs({{"tungsten_sintering",2},{"tungsten_carbide",4},{"cemented_carbide",1}}) do
        selected(furnace,l.refractory_furnace,r.get_refractory(job[1]),job[2])
    end
    selected(alloy,l.alloy_furnace,r.get_alloying("molybdenum_steel"),1)
    for _,id in ipairs({"molybdenum_steel_plate","molybdenum_steel_shaft","molybdenum_steel_gear","tungsten_rod","tungsten_wire","carbide_cutting_insert"}) do
        local recipe=r.get_constructing(id)
        core.get_meta(constructor.pos):set_string("recipe_id",id)
        local n=id=="carbide_cutting_insert" and 4 or 1
        local out=ItemStack(recipe.output)
        batch(constructor,recipe.input,n*recipe.input_count,nil,nil,out:get_name(),out:get_count()*n)
    end
    for _,id in ipairs({"heavy_duty_bearing","tungsten_heating_element","carbide_drill_head","industrial_drill_bit"}) do
        selected(assembler,l.assembler,r.get_assembling(id),1)
    end
    local retained=0
    for _,m in ipairs({plant,transformer,furnace,assembler,crusher,sieve,smelter,constructor,alloy}) do retained=retained+fe(m) end
    assert(retained+consumed==generated,"factory energy conservation")
    core.log("action",("METALLURGY generated=%d consumed=%d retained=%d FE"):format(generated,consumed,retained))
    core.get_us_time=real_clock
    assert(stock[P.."carbide_drill_head"]==1 and stock[P.."heavy_duty_bearing"]==2
        and stock[P.."industrial_drill_bit"]==1)
    core.log("action","METALLURGY complete factory produced all 24 routes including the Industrial Drill Bit in "..seconds.." simulated live seconds")
end
