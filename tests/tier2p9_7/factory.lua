return function(env)
    local l,P=luantorio,"luantorio:"
    local p,place,build=env.p,env.place,env.build
    local center,player=env.center,env.player
    local mb,storage,energy=l.multiblock,l.storage,l.energy
    local quarry, regions=l.quarry,l.quarry_regions
    local start_time=core.get_us_time()

    local quarry_ports=build(center,0,"quarry_controller",player)
    local plant=p(8,0,3)
    local pp=build(plant,0,"coal_power_plant_controller",player)
    local transformer=p(14,0,7)
    local tp=build(transformer,0,"transformer_mv_lv_controller",player)
    local sieve=p(16,0,-3)
    local sp=build(sieve,0,"sieve_controller",player)
    local reduction,sintering=p(24,0,-3),p(31,0,-3)
    local rp=build(reduction,0,"refractory_furnace_controller",player)
    local wp=build(sintering,0,"refractory_furnace_controller",player)
    local crusher,constructor=p(10,0,-3),p(36,0,-3)
    place(crusher,P.."electric_crusher")
    place(constructor,P.."constructor")
    core.get_meta(constructor):set_string("recipe_id","tungsten_rod")
    assert(not l.refractory_furnace.select(sintering,"tungsten_sintering"))
    assert(not l.refractory_furnace.select(reduction,"tungsten_reduction"))

    local function cable(pos,tier)
        local id=P..(tier==2 and "cable_mv" or "cable_lv")
        if core.get_node(pos).name~=id then place(pos,id);energy.on_node_placed(pos) end
    end
    local function connect(pos,tier,y,z)
        for level=pos.y,center.y+y do cable(vector.new(pos.x,level,pos.z),tier) end
        local dest=center.z+z
        for row=math.min(pos.z,dest),math.max(pos.z,dest) do cable(vector.new(pos.x,center.y+y,row),tier) end
    end
    local function outside(port) return vector.add(port.pos,port.direction) end
    for _,port in ipairs({quarry_ports.power,pp.power,tp.mv_input,rp.power,wp.power}) do
        connect(outside(port),2,4,10)
    end
    for x=0,32 do cable(p(x,4,10),2) end
    for _,pos in ipairs({p(10,0,-2),outside(sp.power),outside(tp.lv_output),p(36,0,-2)}) do
        connect(pos,1,3,6)
    end
    for x=10,36 do cable(p(x,3,6),1) end
    assert(energy.get_grid(quarry_ports.power.pos)==energy.get_grid(rp.power.pos))
    assert(energy.get_grid(sp.power.pos)==energy.get_grid(tp.lv_output.pos))
    local function path(positions,direction,tier)
        local id=P..(tier==1 and "conveyor" or "conveyor_t2")
        local facedir=core.dir_to_facedir(vector.multiply(direction,-1))
        for _,pos in ipairs(positions) do place(pos,id,facedir) end
        l.conveyor.rebuild_line_at(positions[1])
    end
    local function east(x0,x1,z,tier)
        local route={}
        for x=x0,x1 do route[#route+1]=p(x,0,z) end
        path(route,vector.new(1,0,0),tier)
    end
    local pivot=p(6,0,0)
    place(pivot,P.."filter_splitter",core.dir_to_facedir(vector.new(-1,0,0)))
    assert(l.logistics.set_filter(pivot,"a",1,P.."wolframite_lump"))
    assert(l.logistics.set_filter(pivot,"b",1,"default:cobble"))
    east(3,5,0,2)

    local ore,stone,other=p(6,0,-3),p(6,0,3),p(8,0,0)
    place(ore,P.."cache")
    place(stone,P.."cache")
    place(other,P.."strongbox")
    path({p(6,0,-1),p(6,0,-2)},vector.new(0,0,-1),2)
    path({p(6,0,1),p(6,0,2)},vector.new(0,0,1),1)
    east(7,7,0,2)

    local gravel,coke,rod=p(19,0,-2),p(21,0,-2),p(38,0,-3)
    place(gravel,P.."strongbox");east(18,18,-2,1)
    place(coke,P.."strongbox");east(22,22,-2,1)
    assert(storage.insert(coke,P.."coal_coke",1)==0)
    place(rod,P.."cache")
    east(11,14,-3,2)
    east(18,22,-3,2)
    east(26,29,-3,2)
    east(33,35,-3,2)
    east(37,37,-3,2)

    local region=env.region_for(center,0,3,3,1)
    local points=regions.layer(region,0)
    for i,name in ipairs({P.."stone_with_wolframite","default:stone","default:dirt","default:tree"}) do
        place(points[i],name)
    end
    core.get_meta(plant):get_inventory():set_stack("fuel",1,"default:coal_lump 10")
    assert(l.fluids.insert(plant,"water","water",100,{kind="internal"})==0)
    mb.resource_changed(plant,"on_inventory_changed","fuel")
    assert(quarry.start(center,player))
    local controller=core.get_meta(center)
    local function cache_count(pos,item)
        local _,name,count=storage.get_cache_network(pos)
        return name==item and count or 0
    end
    env.wait(function()
        return cache_count(ore,P.."wolframite_lump")==1 and cache_count(stone,"default:cobble")==1
            and core.get_meta(other):get_inventory():contains_item("main","default:dirt")
    end,function()
        assert(controller:get_int("quarry_mined")==3 and core.get_node(points[4]).name=="default:tree")
        -- The cache is already authoritative. Attach the downstream conveyor
        -- after the sorting assertion, without moving any inventory by hand.
        east(7,9,-3,2)
        env.wait(function() return cache_count(rod,P.."tungsten_rod")==4 end,function()
            assert(cache_count(ore,P.."wolframite_lump")==0)
            assert(cache_count(stone,"default:cobble")==1)
            assert(core.get_meta(gravel):get_inventory():contains_item("main","default:gravel"))
            assert(core.get_meta(other):get_inventory():contains_item("main","default:dirt"))
            assert(not next(core.get_connected_players()))
            env.log(("Mined Wolframite crossed the ore cache, Crusher, Sieve, two Refractory Furnaces and Constructor to yield four Tungsten Rods in %.2f s"):format(
                (core.get_us_time()-start_time)/1000000))
            env.done()
        end,110)
    end,35)
end
