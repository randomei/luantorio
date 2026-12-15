local l,P=luantorio,"luantorio:"
local q,mb,map,R=l.quarry,l.multiblock,l.maploading,l.quarry_regions
local suite=core.settings:get("quarry_test_suite")
local saved=core.get_mod_storage()
local center=(suite=="network" or suite=="factory") and vector.new(3,1000,8) or vector.new(0,1000,0)
local username="quarry_fixture"
local player={get_player_name=function() return username end, get_pos=function() return center end}
local function p(x,y,z) return vector.offset(center,x,y,z) end
local function equal(a,b,m) assert(a==b, string.format("%s: expected %s, got %s",m or "fixture",tostring(b),tostring(a))) end
local function log(message) core.log("action","QUARRY TEST "..message) end
local function end_test() log("PASS "..suite);core.request_shutdown("Quarry fixture complete") end
local function place(pos,name,param2) core.set_node(pos,{name=name,param2=param2 or 0}) end
local function item(pos,list,index) return core.get_meta(pos):get_inventory():get_stack(list,index or 1) end
local function position_wait(test,done,seconds)
    local end_time=core.get_us_time()+(seconds or 35)*1000000
    local function poll()
        if test() then done();return end
        local m=core.get_meta(center)
        assert(core.get_us_time()<end_time,"timeout "..m:get_string("quarry_status").." cursor "..m:get_int("quarry_cursor"))
        core.after(.1,poll)
    end
    poll()
end

local function build(pos,rotation,id,owner)
    place(pos,P..id,rotation)
    local ports={}
    local members=mb.validate(pos).members
    local before=core.get_us_time()
    for _,m in ipairs(members) do
        if m.role=="air" then place(m.pos,"air")
        elseif m.role~="controller" then
            local param=m.direction and core.dir_to_facedir(vector.multiply(m.direction,-1)) or 0
            place(m.pos,m.nodes[1],param)
        end
        if m.port_id then ports[m.port_id]=m end
    end
    assert(mb.form(pos,owner))
    return ports,members,core.get_us_time()-before
end

local function region_for(pos,rotation,width,length,depth,owner)
    local markers={}
    local xmin=-math.floor(width/2)
    for _,x in ipairs({xmin-1,xmin+width}) do
        for _,z in ipairs({-length-2,-1}) do
            local marker=vector.add(pos,mb.rotate_offset(vector.new(x,0,z),rotation))
            place(marker,P.."quarry_marker")
            core.get_meta(marker):set_string("marker_owner",username)
            markers[#markers+1]=R.marker(marker)
        end
    end
    assert(q.configure(pos,owner or player,{markers[4],markers[2],markers[1],markers[3]},depth))
    return assert(q.region(pos)),markers
end

local function test_filter()
    local splitter=p(18,0,0)
    place(splitter,P.."filter_splitter")
    local node=core.get_node(splitter)
    local function face(side)
        return vector.add(splitter,l.conveyor.get_machine_face_dir(node,side))
    end
    for _,side in ipairs({"left","right","front"}) do place(face(side),P.."strongbox") end
    assert(l.logistics.set_filter(splitter,"a",1,"default:cobble"))
    assert(l.logistics.set_filter(splitter,"b",16,"default:diamond"))
    assert(not l.logistics.set_filter(splitter,"b",1,"default:cobble"))
    assert(not l.logistics.set_filter(splitter,"a",1,"group:stone"))
    local now=l.conveyor.now
    local t=1000000
    l.conveyor.now=function() return t end
    local function insert(name,n,side) return l.storage.insert(splitter,name,n,face(side or "back")) end
    equal(insert("default:cobble",3),2,"at most one item")
    equal(insert("default:diamond",1),1,"shared rate limit")
    t=t+124999
    equal(insert("default:diamond",1),1,"125 ms deadline")
    t=t+1
    equal(insert("default:diamond",1),0,"filtered right")
    t=t+125000
    place(face("left"),"air")
    equal(insert("default:cobble",1),1,"blocked match")
    equal(insert("default:dirt",1,"right"),1,"rear only")
    equal(insert("default:dirt",1),0,"blocked item uses no capacity")
    equal(item(face("right"),"main"):get_name(),"default:diamond","exclusive route")
    equal(item(face("front"),"main"):get_name(),"default:dirt","unmatched")
    l.conveyor.now=now
    log("Filter Splitter exact routing, backpressure, entry checks and 125 ms shared throttle passed")
end

local unseen=vector.new(24000,-19000,23000)
local function leases(done)
    local generated=0
    core.register_on_generated(function(lo,hi)
        if unseen.x>=lo.x and unseen.x<=hi.x and unseen.y>=lo.y and unseen.y<=hi.y
                and unseen.z>=lo.z and unseen.z<=hi.z then generated=generated+1 end
    end)
    for _,x in ipairs({-17,-16,-1,0,15,16}) do
        local _,origin=map.block(vector.new(x,0,0))
        equal(origin.x,math.floor(x/16)*16,"negative block normalization")
    end
    map.acquire("a",center)
    map.acquire("b",p(1,0,0))
    map.acquire("no_generation",unseen)
    position_wait(function() return map.get_statistics("a").status=="ready" and map.get_statistics("b").status=="ready"
        and map.get_statistics("no_generation").status=="not_generated" end,function()
        equal(map.get_statistics().active,1,"shared active block")
        map.release_all("a");equal(map.get_statistics().active,1,"shared ownership after release")
        map.release_all("b");map.release_all("no_generation")
        equal(map.get_statistics().active,0,"final transient release")
        equal(generated,0,"no mapgen callback")
        local unknown=core.get_node_or_nil(unseen)
        assert((not unknown or unknown.name=="ignore") and not map.is_ready(unseen),"unseen terrain activated")
        log("Reference counts, 16-node normalization and no-generation guard passed")
        done()
    end)
end

local function build_core()
    core.set_player_privs(username,{interact=true})
    assert(core.check_player_privs(username,"interact"))
    assert(l.mining.get_material("default:stone") and l.mining.get_material(P.."stone_with_wolframite"))
    local bit=l.recipes.get_assembling("industrial_drill_bit")
    assert(bit.energy==1920 and bit.input_b.count==4 and not core.get_all_craft_recipes(P.."industrial_drill_bit"))
    for orientation=0,3 do
        local ports,members,us=build(center,orientation,"quarry_controller",player)
        equal(#members,45,"45 checked cells")
        local physical=0
        for _,m in ipairs(members) do
            if m.role~="air" then
                physical=physical+1
                local def=core.registered_nodes[core.get_node(m.pos).name]
                equal(def.drawtype,"mesh","formed node")
                equal(def.drop,m.nodes[1],"base drop")
            end
        end
        equal(physical,36,"physical cells")
        equal(ports.power.tier,2,"MV port")
        local region=region_for(center,orientation,4,5,2)
        local unique={}
        for layer=0,1 do
            local nodes=R.layer(region,layer)
            equal(#nodes,20,"even asymmetric bounds")
            for _,pos in ipairs(nodes) do
                local key=core.hash_node_position(pos)
                assert(not unique[key] and R.reserved_at(pos))
                unique[key]=true
            end
        end
        assert(mb.unform(center,player))
        assert(not R.reserved_at(region.low))
        for _,corner in ipairs(R.corners(region)) do place(corner,"air") end
        for _,m in ipairs(members) do place(m.pos,"air") end
        log(("rotation %d formed and unformed in the shared lifecycle, setup and form %.3f ms"):format(orientation,us/1000))
    end
    test_filter()
    leases(function()
        local ports=build(center,0,"quarry_controller",player)
        local region=region_for(center,0,3,3,1)
        local points=R.layer(region,0)
        local contents={"default:obsidian","default:stone","default:dirt","default:water_source",
            P.."stone_with_wolframite","default:gravel","air","default:stone","default:sand"}
        for i,pos in ipairs(points) do place(vector.offset(pos,0,-1,0),"default:stone");place(pos,contents[i]) end
        local meta=core.get_meta(center)
        meta:set_int("energy",1000)
        assert(q.start(center,player))
        core.forceload_free_block(center,true)
        position_wait(function() return meta:get_int("quarry_cursor")==9 end,function()
            equal(meta:get_int("energy"),320,"exact 680 FE")
            equal(meta:get_int("quarry_mined"),7,"mined nodes")
            equal(meta:get_int("quarry_skipped"),2,"free skips")
            equal(meta:get_string("quarry_status"),"completed","completion")
            equal(core.get_node(points[4]).name,"default:water_source","liquid preserved")
            equal(item(center,"dst"):get_name(),"default:obsidian","normal drops")
            assert(ports.output and map.get_statistics().active==0,"completion releases leases")
            assert(not next(core.get_connected_players()))
            assert(R.reserved_at(points[1]))
            log("No-player live quarry completed mixed target pass, charged 680 FE and skipped water/air")
            end_test()
        end)
    end)
end

local function network()
    core.set_player_privs(username,{interact=true})
    local quarry_ports=build(center,0,"quarry_controller",player)
    local plant=p(8,0,3)
    local plant_ports=build(plant,0,"coal_power_plant_controller",player)
    local function cable(pos)
        place(pos,P.."cable_mv");l.energy.on_node_placed(pos)
    end
    for z=3,6 do cable(p(0,0,z)) end
    for x=1,9 do cable(p(x,0,6)) end
    assert(l.energy.get_grid(quarry_ports.power.pos)==l.energy.get_grid(plant_ports.power.pos))
    local region=region_for(center,0,3,3,1)
    local positions=R.layer(region,0)
    local contents={"default:stone","default:stone",P.."stone_with_wolframite","default:dirt",
        P.."stone_with_wolframite","default:stone","default:dirt","default:dirt","default:tree"}
    for i,pos in ipairs(positions) do place(pos,contents[i]) end
    local pivot=p(6,0,0)
    local forward=vector.new(1,0,0)
    local facedir=core.dir_to_facedir(vector.multiply(forward,-1))
    place(pivot,P.."filter_splitter",facedir)
    assert(l.logistics.set_filter(pivot,"a",1,"default:cobble"))
    assert(l.logistics.set_filter(pivot,"b",1,P.."wolframite_lump"))
    for x=3,5 do place(p(x,0,0),P.."conveyor_t2",facedir) end
    l.conveyor.rebuild_line_at(p(3,0,0))
    local bins={}
    for _,row in ipairs({{"left",1,"default:cobble",3},{"right",2,P.."wolframite_lump",2},{"front",2,"default:dirt",3}}) do
        local face,tier,item,expected=unpack(row)
        local d=l.conveyor.get_machine_face_dir(core.get_node(pivot),face)
        local belt,box=vector.add(pivot,d),vector.add(pivot,vector.multiply(d,2))
        place(belt,P..(tier==1 and "conveyor" or "conveyor_t2"),core.dir_to_facedir(vector.multiply(d,-1)))
        place(box,P.."strongbox")
        l.conveyor.rebuild_line_at(belt)
        bins[#bins+1]={pos=box,item=item,count=expected}
    end
    local plant_meta=core.get_meta(plant)
    plant_meta:get_inventory():set_stack("fuel",1,"default:coal_lump 3")
    equal(l.fluids.insert(plant,"water","water",30,{kind="internal"}),0,"plant water")
    mb.resource_changed(plant,"on_inventory_changed","fuel")
    assert(q.start(center,player))
    core.forceload_free_block(center,true)
    local controller=core.get_meta(center)
    position_wait(function()
        for _,bin in ipairs(bins) do
            if not core.get_meta(bin.pos):get_inventory():contains_item("main",ItemStack({name=bin.item,count=bin.count})) then
                return false
            end
        end
        return controller:get_string("quarry_status")=="unsupported_node"
    end,function()
        assert(not next(core.get_connected_players()))
        assert(controller:get_int("quarry_mined")==8 and core.get_node(positions[9]).name=="default:tree")
        assert(map.get_statistics().active==1,"only the shared stationary block remains active")
        log("Coal Power Plant to MV Quarry to T2 belt to Filter Splitter to T1/T2 bins passed without players")
        log("Three Cobblestone went left, two Wolframite Lumps went right and three Dirt went forward")
        place(positions[9],"air")
        position_wait(function() return controller:get_string("quarry_status")=="completed" end,function()
            equal(map.get_statistics().active,0,"all Quarry references released")
            end_test()
        end)
    end,70)
end

local function guards()
    core.set_player_privs(username,{interact=true})
    build(center,0,"quarry_controller",player)
    local region,markers=region_for(center,0,3,3,1)
    local positions=R.layer(region,0)
    local target=positions[1]
    local meta=core.get_meta(center)
    local inv=meta:get_inventory()
    meta:set_int("energy",1000)
    local function start() assert(q.start(center,player)) end
    local function expect(reason,done)
        position_wait(function() return meta:get_string("quarry_status")==reason end,function()
            equal(meta:get_int("quarry_cursor"),0)
            equal(meta:get_int("energy"),1000)
            equal(core.get_node(target).name,"default:stone")
            assert(q.pause(center,player))
            done()
        end)
    end
    place(target,"default:stone")
    core.get_meta(target):set_string("luantorio:player_placed_geology","default:stone")
    start()
    expect("placed_geology",function()
        core.get_meta(target):set_string("luantorio:player_placed_geology","")
        place(vector.offset(target,0,1,0),"default:torch")
        start()
        expect("unsafe_neighbour",function()
            place(vector.offset(target,0,1,0),"air")
            for i=1,16 do inv:set_stack("dst",i,"default:dirt 99") end
            start()
            expect("output_blocked",function()
                inv:set_stack("dst",16,"")
                local protected=core.is_protected
                core.is_protected=function(pos,name) return vector.equals(pos,target) or protected(pos,name) end
                l.mining.register_authorizer(function(pos,name) return not core.is_protected(pos,name) end)
                start()
                expect("protected",function()
                    core.is_protected=protected
                    local get_drops,rolls=core.get_node_drops,0
                    core.get_node_drops=function()
                        rolls=rolls+1
                        return {"quarry_test:unsupported_drop"}
                    end
                    local context={owner=username}
                    local first=assert(l.mining.prepare(target,context))
                    local next_plan=assert(l.mining.prepare(target,context,first))
                    core.get_node_drops=get_drops
                    assert(first.error=="unsafe_drops" and next_plan==first and rolls==1)
                    start()
                    core.remove_node(markers[1].pos)
                    equal(meta:get_string("quarry_status"),"invalid_marker")
                    equal(meta:get_int("quarry_running"),0)
                    assert(R.reserved_at(target))
                    assert(not q.start(center,player))
                    log("Provenance, support, full output, strict protection and marker removal each stopped a cut without debit")
                    end_test()
                end)
            end)
        end)
    end)
end

local function faults()
    core.set_player_privs(username,{interact=true})
    build(center,0,"quarry_controller",player)
    local region=region_for(center,0,3,3,1)
    local target=R.layer(region,0)[1]
    place(target,"default:stone")
    local real_remove=core.remove_node
    core.remove_node=function(pos)
        if vector.equals(pos,target) then return false end
        return real_remove(pos)
    end
    local meta=core.get_meta(center)
    meta:set_int("energy",320)
    assert(q.start(center,player))
    position_wait(function() return meta:get_string("quarry_status")=="removal_failed" end,function()
        assert(meta:get_string("quarry_journal")=="" and meta:get_int("quarry_cursor")==0)
        equal(meta:get_int("energy"),320)
        equal(core.get_node(target).name,"default:stone")
        assert(q.pause(center,player))
        core.remove_node=function(pos)
            local success=real_remove(pos)
            if vector.equals(pos,target) then error("fixture interrupted after removal") end
            return success
        end
        assert(q.start(center,player))
        position_wait(function() return mb.get_state(center)=="invalid" end,function()
            core.remove_node=real_remove
            equal(core.get_node(target).name,"air")
            assert(meta:get_string("quarry_journal")~="" and meta:get_int("quarry_cursor")==0)
            equal(meta:get_int("energy"),320)
            assert(item(center,"dst"):is_empty())
            assert(mb.form(center,player))
            local ok,reason=q.start(center,player)
            assert(not ok and reason=="recovery_required")
            assert(q.recover(center,player))
            equal(meta:get_string("quarry_journal"),"")
            equal(meta:get_int("quarry_cursor"),9)
            log("Definite removal failure retained all state; a post-removal error quarantined the pass without credit")
            end_test()
        end)
    end)
end

local function scale()
    core.set_player_privs(username,{interact=true})
    local units,total={},0
    local timings,api=0,0
    local function prepare(i)
        local pos=p((i-1)*16+5,0,9)
        assert(core.forceload_block(pos,true))
        core.after(.26,function()
            local owner={get_player_name=player.get_player_name,get_pos=function() return pos end}
            local _,_,measured=build(pos,0,"quarry_controller",owner)
            total=total+measured
            local region=region_for(pos,0,9,9,2,owner)
            for layer=0,1 do
                for _,where in ipairs(R.layer(region,layer)) do place(where,"default:stone") end
            end
            local meta=core.get_meta(pos)
            meta:set_int("energy",16000)
            units[i]=pos
            assert(q.start(pos,owner))
            core.forceload_free_block(pos,true)
            if i==1 or i==5 or i==10 then
                position_wait(function()
                    for _,where in ipairs(units) do
                        if core.get_meta(where):get_int("quarry_cursor")==0 then return false end
                    end
                    return true
                end,function()
                    local clock=core.get_us_time()
                    for _,where in ipairs(units) do
                        local node=core.get_node(where)
                        core.registered_nodes[node.name].on_timer(where,1)
                    end
                    timings=core.get_us_time()-clock
                    local sample=units[#units]
                    local sample_region=q.region(sample)
                    clock=core.get_us_time()
                    for _,where in ipairs(R.layer(sample_region,0)) do l.mining.inspect(where,{owner=username}) end
                    api=core.get_us_time()-clock
                    log(("scale=%d leases=%d formation_sum_ms=%.3f timers_ms=%.3f inspect_81_ms=%.3f"):format(
                        i,map.get_statistics().active,total/1000,timings/1000,api/1000))
                    if i==10 then end_test() else prepare(i+1) end
                end)
            else
                prepare(i+1)
            end
        end)
    end
    prepare(1)
end

local function limits()
    local first,second=p(-17,0,0),p(17,0,0)
    map.request("quarry_group",{first,second})
    position_wait(function() return map.get_statistics("quarry_group").status=="engine_refused" end,function()
        equal(map.get_statistics("quarry_group").held,0,"partial activation group rolled back")
        equal(map.get_statistics().active,0,"no orphan engine references")
        map.acquire("second_owner",second)
        position_wait(function() return map.get_statistics("second_owner").status=="ready" end,function()
            equal(map.get_statistics().active,1,"other owner can use released capacity")
            map.release_all("quarry_group");map.release_all("second_owner")
            assert(core.compare_block_status(center,"active"),"outside reference is still held")
            log("Engine capacity refused a two-block group, rolled back its partial reference and admitted a second owner")
            end_test()
        end)
    end)
end

local function scan()
    core.set_player_privs(username,{interact=true})
    build(center,0,"quarry_controller",player)
    local region=region_for(center,0,9,9,32)
    local seen,count={},0
    for layer=0,31 do
        for _,pos in ipairs(R.layer(region,layer)) do
            local key=core.hash_node_position(pos)
            assert(not seen[key] and pos.y==region.high.y-layer)
            seen[key]=true
            count=count+1
        end
    end
    equal(count,2592,"maximum traversal volume")
    local meta=core.get_meta(center)
    assert(q.start(center,player))
    core.forceload_free_block(center,true)
    position_wait(function() return meta:get_int("quarry_cursor")>0 end,function()
        equal(meta:get_int("quarry_cursor"),32,"one callback capped at 32 air positions")
        equal(meta:get_int("quarry_skipped"),32)
        equal(meta:get_int("energy"),0)
        assert(q.pause(center,player))
        assert(R.reserved_at(region.low))
        equal(map.get_statistics().active,0)
        log("A 9×9×32 pass covers 2592 unique positions and the first tick stops at 32 free skips")
        end_test()
    end)
end

local function factory()
    core.set_player_privs(username,{interact=true})
    dofile(core.get_modpath("quarry_test").."/factory.lua")({
        center=center,p=p,place=place,player=player,build=build,region_for=region_for,wait=position_wait,log=log,done=end_test,
    })
end

local function restart()
    core.set_player_privs(username,{interact=true})
    if saved:get_int("phase")==0 then
        local filter=p(6,0,0)
        place(filter,P.."filter_splitter",2)
        assert(l.logistics.set_filter(filter,"a",16,"default:cobble"))
        assert(l.logistics.set_filter(filter,"b",1,P.."wolframite_lump"))
        build(center,0,"quarry_controller",player)
        local region=region_for(center,0,3,3,1)
        local point=R.layer(region,0)[1]
        place(point,"default:obsidian")
        local meta=core.get_meta(center)
        meta:set_int("energy",160)
        assert(q.start(center,player))
        core.forceload_free_block(center,true)
        position_wait(function() return meta:get_int("work_progress")==160 end,function()
            equal(meta:get_int("quarry_cursor"),0)
            saved:set_int("phase",1)
            end_test()
        end)
    else
        local meta=core.get_meta(center)
        position_wait(function() return meta:get_string("quarry_status")=="no_energy" end,function()
            local filter=p(6,0,0)
            equal(core.get_node(filter).param2,2,"saved splitter orientation")
            equal(core.parse_json(core.get_meta(filter):get_string("filter_a"))[16],"default:cobble","saved A filter")
            equal(core.parse_json(core.get_meta(filter):get_string("filter_b"))[1],P.."wolframite_lump","saved B filter")
            equal(meta:get_int("work_progress"),160,"saved partial work")
            equal(meta:get_int("quarry_cursor"),0,"no historical work")
            meta:set_int("energy",80)
            position_wait(function() return meta:get_int("quarry_cursor")==9 end,function()
                equal(item(center,"dst"):get_name(),"default:obsidian","recovered drop")
                equal(meta:get_int("energy"),0,"only remaining FE spent")
                end_test()
            end)
        end)
    end
end

core.after(0,function()
    if suite=="restart" and saved:get_int("phase")==1 then
        core.after(.1,restart)
        return
    end
    core.emerge_area(p(-24,-8,-24),p(suite=="scale" and 160 or suite=="factory" and 48 or 24,12,24),function(_,_,left)
        if left==0 then
            assert(core.forceload_block(center,true))
            if suite=="factory" then
                for x=0,48,16 do
                    for z=0,16,16 do
                        if x~=0 or z~=0 then assert(core.forceload_block(vector.new(x,1000,z),true)) end
                    end
                end
            end
            local suites={restart=restart,core=build_core,network=network,guards=guards,faults=faults,scale=scale,scan=scan,limits=limits,factory=factory}
            core.after(.35,assert(suites[suite]))
        end
    end)
end)
