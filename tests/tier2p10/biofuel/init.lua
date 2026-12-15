local l,P=luantorio,"luantorio:"
local fluid,mb,recipes=l.fluids,l.multiblock,l.recipes
local suite=core.settings:get("biofuel_test_suite")
local saved=core.get_mod_storage()
local function p(x,z,y) return vector.new(x,y or 1000,z or 4) end
local function set(pos,id,rotation) core.set_node(pos,{name=id,param2=rotation or 0}) end
local function m(pos) return core.get_meta(pos) end
local function inv(pos) return m(pos):get_inventory() end
local function tick(pos,n)
    for _=1,n or 1 do core.registered_nodes[core.get_node(pos).name].on_timer(pos,1) end
end
local function stack(pos,list,item)
    local actual=inv(pos):get_stack(list,1)
    assert(actual:equals(ItemStack(item)),list .. " " .. actual:to_string() .. " expected " .. item)
end
local function put(pos,tank,id,n)
    assert(fluid.insert(pos,tank,id,n,{kind="internal"})==0)
end
local function take(pos,tank,id,n)
    assert(fluid.extract(pos,tank,id,n,{kind="internal"})==n)
end
local function form(pos,rotation,id)
    set(pos,id or P.."fermenter_controller",rotation)
    local ports={}
    for _, part in ipairs(mb.validate(pos).members) do
        if part.role~="controller" and part.role~="air" then
            set(part.pos,part.nodes[1],part.direction and core.dir_to_facedir(vector.multiply(part.direction,-1)) or 0)
        end
        if part.port_id then ports[part.port_id]=part end
    end
    assert(mb.form(pos))
    return ports
end
local function log(message) core.log("action","BIOFUEL TEST " .. message) end
local function done()
    log("PASS " .. suite)
    core.request_shutdown("Biofuel fixture complete",false,0)
end

local function containers()
    local api=l.fluid_containers
    local bucket="bucket:bucket_empty"
    assert(api.filling_result(ItemStack(bucket),"water").filled=="bucket:bucket_water")
    assert(api.filling_result(ItemStack(bucket),"ethanol").filled==P.."bucket_ethanol")
    assert(api.inspect(ItemStack("bucket:bucket_river_water")).fluid=="water")
    local altered=ItemStack(P.."ethanol_canister")
    altered:get_meta():set_string("mark","custom")
    assert(not api.inspect(altered))
    for _, spec in ipairs({
        {empty=bucket,filled=P.."bucket_ethanol",fluid="ethanol",capacity=10},
        {empty=bucket,filled="unknown:test",fluid="ethanol",capacity=10},
        {empty=bucket,filled="default:stick",fluid="ethanol",capacity=0},
        {empty=bucket,filled="default:stick",fluid="ethanol",capacity=10},
    }) do
        spec.id="bad_test_definition"
        assert(not pcall(api.register,spec))
    end

    local pos=p(31)
    set(pos,P.."fluid_tank")
    local bag=core.create_detached_inventory("containers",{})
    bag:set_size("main",1)
    local player={}
    function player:is_player() return true end
    function player:get_pos() return pos end
    function player:get_player_name() return "container_test" end
    function player:get_inventory() return bag end
    function player:get_wielded_item() return bag:get_stack("main",1) end
    function player:get_wield_list() return "main" end
    function player:get_wield_index() return 1 end
    local is_player=core.is_player
    core.is_player=function(obj) return obj==player or is_player(obj) end
    bag:set_stack("main",1,"bucket:bucket_river_water")
    assert(not api.exchange(pos,"main",player,true))
    core.set_player_privs("container_test",{interact=true})
    assert(api.exchange(pos,"main",player,true))
    assert(fluid.get_amount(pos,"main")==10 and bag:get_stack("main",1):get_name()==bucket)
    assert(api.exchange(pos,"main",player,false))
    assert(fluid.get_amount(pos,"main")==0 and bag:get_stack("main",1):get_name()=="bucket:bucket_water")
    bag:set_stack("main",1,P.."bucket_ethanol")
    for _=1,3 do
        assert(api.exchange(pos,"main",player,true))
        assert(fluid.get_amount(pos,"main")==10 and bag:get_stack("main",1):get_name()==bucket)
        assert(api.exchange(pos,"main",player,false))
        assert(fluid.get_amount(pos,"main")==0 and bag:get_stack("main",1):get_name()==P.."bucket_ethanol")
    end
    core.is_player=is_player
    log("Exact manual Water, River Water and Ethanol exchanges, access requirement and invalid registration rejection")
end

local function fermenter()
    local pos=p(5)
    for rotation=0,3 do
        local where=p(5,4+rotation*5)
        local ports=form(where,rotation)
        assert(fluid.get_capacity(where,"water")==50 and fluid.get_capacity(where,"ethanol")==50)
        assert(vector.equals(mb.get_port(ports.water.pos).direction,mb.rotate_face("left",rotation)))
        assert(vector.equals(mb.get_port(ports.ethanol.pos).direction,mb.rotate_face("right",rotation)))
        assert(mb.get_port(ports.power.pos).tier==1)
    end
    inv(pos):set_stack("src",1,"farming:wheat 8")
    inv(pos):set_stack("dst_residue",1,P.."mulch 99")
    m(pos):set_int("energy",840)
    put(pos,"water","water",8)
    tick(pos,3)
    assert(m(pos):get_int("energy")==840)
    inv(pos):set_stack("dst_residue",1,"")
    put(pos,"ethanol","ethanol",49)
    tick(pos)
    assert(m(pos):get_int("energy")==840)
    take(pos,"ethanol","ethanol",49)
    tick(pos,9)
    assert(m(pos):get_int("work_progress")==360 and fluid.get_amount(pos,"water")==8)
    tick(pos)
    stack(pos,"src","farming:wheat 4")
    stack(pos,"dst_residue",P.."mulch")
    assert(fluid.get_amount(pos,"water")==4 and fluid.get_amount(pos,"ethanol")==2)
    tick(pos,10)
    stack(pos,"src","")
    stack(pos,"dst_residue",P.."mulch 2")
    assert(m(pos):get_int("energy")==40 and fluid.get_amount(pos,"ethanol")==4)
    if core.registered_items["farming:sugar"] then
        inv(pos):set_stack("src",1,"farming:sugar 3")
        inv(pos):set_stack("dst_residue",1,P.."mulch 99")
        m(pos):set_int("energy",320)
        put(pos,"water","water",4)
        tick(pos,8)
        stack(pos,"dst_residue",P.."mulch 99")
        assert(fluid.get_amount(pos,"ethanol")==6 and m(pos):get_int("energy")==0)
    end
    assert(mb.invalidate(pos,"test") or mb.get_state(pos)~="formed")
    tick(pos)
    log("Fermenter port rotations, item and fluid blockage, partial work and exact complete outputs")
end

local function hook_fault(pos, key, value, callback)
    local original=core.get_meta
    local hit=false
    core.get_meta=function(where)
        local meta=original(where)
        if not vector.equals(where,pos) then return meta end
        return setmetatable({}, {__index=function(_, member)
            if member=="set_int" then return function(_, field, new)
                if not hit and field==key and new==value then hit=true; error("injected fluid write failure") end
                return meta:set_int(field,new)
            end end
            return function(_,...) return meta[member](meta,...) end
        end})
    end
    local ok,err=pcall(callback)
    core.get_meta=original
    assert(ok,err)
    assert(hit,"fault injection did not reach transaction")
end

local function fermenter_recovery()
    local pos=p(5,25)
    form(pos,0)
    inv(pos):set_stack("src",1,"farming:wheat 8")
    put(pos,"water","water",4)
    m(pos):set_int("energy",800)
    tick(pos,9)
    hook_fault(pos,"fluid_tank_ethanol_amount",2,function() tick(pos) end)
    stack(pos,"src","farming:wheat 8")
    stack(pos,"dst_residue","")
    assert(fluid.get_amount(pos,"water")==4 and fluid.get_amount(pos,"ethanol")==0)
    assert(m(pos):get_int("energy")==440 and m(pos):get_int("work_progress")==360)
    local compare, clock=core.compare_block_status,core.get_gametime
    core.compare_block_status=function(where,status)
        if vector.equals(where,pos) and status=="active" then return false end
        return compare(where,status)
    end
    local suspended=mb.refresh(pos)
    core.compare_block_status=compare
    assert(suspended=="suspended")
    local later=clock()+100000
    core.get_gametime=function() return later end
    local ok,resumed=pcall(mb.refresh,pos)
    core.get_gametime=clock
    assert(ok and resumed=="formed")
    stack(pos,"src","farming:wheat 4")
    stack(pos,"dst_residue",P.."mulch")
    assert(fluid.get_amount(pos,"water")==0 and fluid.get_amount(pos,"ethanol")==2)
    assert(m(pos):get_int("energy")==400 and m(pos):get_int("work_progress")==0)
    log("Fermenter fluid write rollback and catch-up bounded by saved Water")
end

local function filler()
    local pos=p(15,4)
    set(pos,P.."fluid_filler")
    local front, back=p(15,3),p(15,5)
    set(front,P.."brass_pipe"); set(back,P.."brass_pipe")
    assert(l.fluid_network.can_connect(back,pos) and not l.fluid_network.can_connect(front,pos))
    inv(pos):set_stack("src",1,P.."empty_fuel_canister 2")
    put(pos,"main","ethanol",10)
    m(pos):set_int("energy",200)
    tick(pos)
    assert(m(pos):get_int("work_progress")==40 and fluid.get_amount(pos,"main")==10)
    hook_fault(pos,"fluid_tank_main_amount",5,function() tick(pos) end)
    stack(pos,"src",P.."empty_fuel_canister 2")
    stack(pos,"dst","")
    assert(m(pos):get_int("work_progress")==40 and m(pos):get_int("energy")==160 and fluid.get_amount(pos,"main")==10)
    tick(pos,2)
    stack(pos,"dst",P.."ethanol_canister 2")
    assert(fluid.get_amount(pos,"main")==0 and m(pos):get_int("energy")==100)
    inv(pos):set_stack("src",1,inv(pos):get_stack("dst",1))
    inv(pos):set_stack("dst",1,"")
    assert(l.fluid_filler.set_mode(pos,"drain"))
    assert(l.fluid_network.can_connect(front,pos) and not l.fluid_network.can_connect(back,pos))
    tick(pos,3)
    stack(pos,"dst",P.."empty_fuel_canister 2")
    assert(fluid.get_amount(pos,"main")==10 and m(pos):get_int("energy")==0)
    take(pos,"main","ethanol",10)
    assert(l.fluid_filler.set_mode(pos,"fill"))
    inv(pos):set_stack("src",1,"bucket:bucket_empty")
    inv(pos):set_stack("dst",1,"")
    m(pos):set_int("energy",100)
    put(pos,"main","water",10)
    tick(pos,3)
    stack(pos,"dst","bucket:bucket_water")
    assert(m(pos):get_int("energy")==0 and fluid.get_amount(pos,"main")==0)
    if l.fluid_containers.get("farming_redo_ethanol") then
        local bottle=l.fluid_containers.get("farming_redo_ethanol")
        inv(pos):set_stack("src",1,bottle.filled)
        inv(pos):set_stack("dst",1,"")
        m(pos):set_int("energy",20)
        assert(l.fluid_filler.set_mode(pos,"drain"))
        tick(pos)
        stack(pos,"dst",bottle.empty)
        assert(fluid.get_amount(pos,"main")==1 and m(pos):get_int("energy")==10)
        inv(pos):set_stack("src",1,bottle.empty)
        inv(pos):set_stack("dst",1,"")
        assert(l.fluid_filler.set_mode(pos,"fill"))
        tick(pos)
        stack(pos,"dst",bottle.filled)
        assert(fluid.get_amount(pos,"main")==0 and m(pos):get_int("energy")==0)
        inv(pos):set_stack("src",1,bottle.empty .. " 5")
        inv(pos):set_stack("dst",1,"")
        put(pos,"main","ethanol",5)
        m(pos):set_int("energy",50)
        tick(pos)
        stack(pos,"dst",bottle.filled .. " 4")
        assert(fluid.get_amount(pos,"main")==1 and m(pos):get_int("energy")==10)
    end
    for rotation=0,3 do
        local pos=p(18,7+rotation*4)
        set(pos,P.."fluid_filler",rotation)
        for _, tag in ipairs({"back","front"}) do set(vector.add(pos,fluid.face(core.get_node(pos),tag)),P.."brass_pipe") end
        local rear, nose=vector.add(pos,fluid.face(core.get_node(pos),"back")),
            vector.add(pos,fluid.face(core.get_node(pos),"front"))
        assert(l.fluid_network.can_connect(rear,pos) and not l.fluid_network.can_connect(nose,pos))
        assert(l.fluid_filler.set_mode(pos,"drain"))
        assert(not l.fluid_network.can_connect(rear,pos) and l.fluid_network.can_connect(nose,pos))
    end
    log("Fluid Filler 10 FE/L, positional faces, reusable canisters, standard Water buckets and injected rollback")
end

local function tools()
    local d,s,f=l.drills,l.chainsaws,l.tool_fuel
    for _, name in ipairs({"drill_t3","chainsaw_t3","charging_station"}) do
        assert(core.registered_items[P..name] and not core.get_all_craft_recipes(P..name))
    end
    for _, spec in ipairs({
        {"drill",d,d.new_state(true)},
        {"chainsaw",s,{id="711",mode="whole_tree",energy=0,fuel=0}},
    }) do
        local id,api,state=unpack(spec)
        state.biofuel,state.auto_refuel=1372,true
        local tool=assert(api.write(ItemStack(P..id.."_t2"),state))
        local legacy=ItemStack(tool)
        local meta=legacy:get_meta()
        meta:set_string(id.."_version","1")
        meta:set_int(id.."_energy",7999)
        meta:set_string(id.."_ethanol","")
        meta:set_string(id.."_auto_refuel","")
        meta:set_string("foreign","fixture")
        local migrated=assert(api.read(legacy))
        assert(migrated.legacy and migrated.energy==0 and migrated.biofuel==0 and migrated.id==state.id)
        assert(api.read(tool).biofuel==1372)
        assert(api.write(legacy,migrated):get_meta():get_string("foreign")=="fixture")
        assert(not l.chargeable.inspect(tool))
        assert(l.chargeable.inspect(ItemStack(P..id.."_t3")))
        meta:set_int(id.."_energy",8001)
        assert(not api.read(legacy))
        local inv=core.create_detached_inventory("fuel_"..id,{})
        inv:set_size("main",4)
        inv:set_stack("main",1,tool)
        inv:set_stack("main",2,P.."ethanol_canister 2")
        inv:set_stack("main",3,"default:stick 99")
        inv:set_stack("main",4,"default:stone 99")
        assert(not f.can_supply(inv,state,2100),"full inventory must refuse a single canister")
        inv:set_stack("main",2,P.."ethanol_canister")
        assert(f.can_supply(inv,state,2100))
        local player={}
        function player:get_player_name() return "fuel_fixture" end
        function player:get_inventory() return inv end
        function player:get_wielded_item() return inv:get_stack("main",1) end
        function player:get_wield_list() return "main" end
        function player:get_wield_index() return 1 end
        core.set_player_privs("fuel_fixture",{interact=true})
        local original=core.is_player
        core.is_player=function(value) return value==player or original(value) end
        local updated=assert(f.refill(player,tool,api.read,api.write))
        assert(api.read(updated).biofuel==3372 and inv:get_stack("main",2):get_name()==P.."empty_fuel_canister")
        assert(not f.refill(player,tool,api.read,api.write))
        core.is_player=original
    end
    log("T2 state migration, overflow rejection, full-inventory refueling and T3 legacy charging registry")
end

local function redo_checks()
    assert(l.agriculture.get_provider()=="farming_redo")
    local defs=l.fluid_containers.get("farming_redo_ethanol")
    assert(defs and defs.filled=="farming:bottle_ethanol" and defs.empty=="vessels:glass_bottle" and defs.capacity==1,
        "Expected Redo Ethanol bottle and its ordinary returned glass bottle")
    local fuel,after=core.get_craft_result({method="fuel",width=1,items={ItemStack(defs.filled)}})
    assert(fuel.time==80 and after.items[1]:get_name()==defs.empty)
    local generator=p(32)
    set(generator,P.."solid_generator")
    assert(l.insert_generator_fuel(generator,ItemStack(defs.filled)):is_empty())
    tick(generator,81)
    stack(generator,"fuel",defs.empty)
    assert(m(generator):get_int("energy")==3200)
    log("Farming Redo Ethanol bottle returned its glass and generated 3200 FE through existing fuel support")
    local pos=p(2)
    local crop=vector.offset(pos,0,1,0)
    local bomb_pos=p(36)
    local neighboring_plot=vector.offset(bomb_pos,1,0,0)
    local actor={get_player_name=function() return "redo_hoe_fixture" end}
    local is_player=core.is_player
    core.is_player=function(obj) return obj==actor or is_player(obj) end
    core.set_player_privs(actor:get_player_name(),{interact=true})
    set(bomb_pos,P.."mulched_dirt")
    m(bomb_pos):set_int(P.."fertility",11)
    set(neighboring_plot,P.."enriched_dirt")
    m(neighboring_plot):set_int(P.."fertility",30)
    local hoe=ItemStack("farming:hoe_wood")
    hoe:get_definition().on_use(hoe,actor,{type="node",under=bomb_pos,above=vector.offset(bomb_pos,0,1,0)})
    assert(core.get_node(bomb_pos).name==P.."mulched_soil")
    assert(l.agriculture.get_fertility(bomb_pos).amount==11)
    local bomb=ItemStack("farming:hoe_bomb")
    assert(bomb:get_definition().on_use(bomb,actor,{type="node",under=bomb_pos,
        above=vector.offset(bomb_pos,0,1,0)}):is_empty())
    core.is_player=is_player
    assert(core.get_node(neighboring_plot).name==P.."enriched_soil")
    assert(l.agriculture.get_fertility(neighboring_plot).amount==30)
    log("Farming Redo hoe and Hoe Bomb preserved partially fertile soil")
    local opts={"wheat","cotton","potato","beetroot"}
    for _, kind in ipairs(opts) do
        set(pos,P.."mulched_soil_wet")
        m(pos):set_int(P.."fertility",16)
        local ordinary=core.get_node_light
        core.get_node_light=function() return 14 end
        if kind=="wheat" or kind=="cotton" then
            set(crop,"farming:seed_"..kind)
            tick(crop)
        else
            set(crop,"farming:"..kind.."_1")
            local timer=core.get_node_timer(crop)
            core.registered_nodes[core.get_node(crop).name].on_timer(crop,timer:get_timeout())
        end
        local initial=core.get_node(crop).name
        local previous=l.agriculture.get_fertility(pos).amount
        local timer=core.get_node_timer(crop)
        assert(m(crop):get_string(P.."redo_crop_schedule")~="",kind.." acceleration")
        local elapsed=timer:get_timeout()
        timer:stop()
        core.registered_nodes[initial].on_timer(crop,elapsed+5000)
        assert(core.get_node(crop).name~=initial and l.agriculture.get_fertility(pos).amount==previous-1)
        core.get_node_light=ordinary
    end
    for _, stage in ipairs({"farming:grapes_1","farming:tomato_1"}) do
        if core.registered_nodes[stage] then
            local special=vector.offset(crop,0,1,0)
            set(crop,stage=="farming:grapes_1" and "farming:trellis" or "farming:beanpole")
            set(special,stage)
            local elapsed=core.get_node_timer(special):get_timeout()
            local previous=l.agriculture.get_fertility(pos).amount
            core.registered_nodes[stage].on_timer(special,elapsed)
            assert(m(special):get_string(P.."redo_crop_schedule")=="")
            assert(l.agriculture.get_fertility(pos).amount==previous)
        end
    end
    if core.get_modpath("bonemeal") then
        set(pos,P.."enriched_soil_wet")
        m(pos):set_int(P.."fertility",64)
        set(crop,"farming:seed_wheat")
        tick(crop)
        assert(m(crop):get_string(P.."redo_crop_schedule")~="")
        assert(bonemeal:on_use(crop,4,core.get_node(crop)))
        assert(core.get_node(crop).name=="farming:wheat_5")
        assert(l.agriculture.get_fertility(pos).amount==64 and m(crop):get_string(P.."redo_crop_schedule")=="")
        assert(core.get_node_timer(crop):is_started())
        log("Bonemeal advanced four stages without billing a pending natural fertilizer stage")
    end
    if suite=="redo-disabled" then
        for _, id in ipairs({"barley","rice","oat","rye","corn"}) do
            local item="farming:"..id
            assert((core.registered_craftitems[item]~=nil) == (recipes.get_fermenting_for_input(item)~=nil))
        end
    else
        assert(#recipes.fermenting==11)
    end
    log(("Farming Redo %d available recipes, native timer fertilizer debit, supported seeded and direct-planted crops")
        :format(#recipes.fermenting))
end

local function restart()
    local pos, fill=p(5),p(20)
    if saved:get_int("phase")==0 then
        form(pos,2)
        inv(pos):set_stack("src",1,"farming:wheat 4")
        put(pos,"water","water",4)
        m(pos):set_int("energy",400)
        tick(pos,4)
        assert(m(pos):get_int("work_progress")==160)
        set(fill,P.."fluid_filler")
        inv(fill):set_stack("src",1,P.."empty_fuel_canister")
        put(fill,"main","ethanol",5)
        m(fill):set_int("energy",50)
        tick(fill)
        assert(m(fill):get_int("work_progress")==40)
        saved:set_int("phase",1)
    else
        assert(mb.refresh(pos)=="formed")
        assert(m(pos):get_int("work_progress")==160 and fluid.get_amount(pos,"water")==4)
        tick(pos,6)
        assert(fluid.get_amount(pos,"ethanol")==2 and m(pos):get_int("energy")==0)
        assert(m(fill):get_int("work_progress")==40 and fluid.get_amount(fill,"main")==5)
        tick(fill)
        stack(fill,"dst",P.."ethanol_canister")
        assert(fluid.get_amount(fill,"main")==0 and m(fill):get_int("energy")==0)
    end
end

core.after(0,function()
    core.emerge_area(p(-16,-16,992),p(47,47,1023),function(_,_,left)
        if left ~= 0 then return end
        for x=-16,47,16 do
            for z=-16,47,16 do assert(core.forceload_block(p(x,z),true)) end
        end
        core.after(.75,function()
            if suite=="core" then
                assert(#recipes.fermenting==2)
                containers(); fermenter(); fermenter_recovery(); filler(); tools()
            elseif suite=="redo" or suite=="redo-disabled" then
                redo_checks(); fermenter(); filler()
            elseif suite=="restart" then restart()
            else
                assert(loadfile(core.get_modpath("biofuel_test").."/factory.lua"))()({suite=suite,
                    p=p,set=set,m=m,inv=inv,tick=tick,form=form,log=log,done=done,put=put,take=take})
                return
            end
            done()
        end)
    end)
end)
