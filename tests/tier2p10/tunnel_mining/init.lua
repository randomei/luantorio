local l = luantorio
local drills = l.drills
local P = "luantorio:"
local stone, air = "default:stone", "air"
local origin = vector.new(8, 1000, 8)
local clock = core.get_us_time
local saved = core.get_mod_storage()
local native_is_player, native_get_player = core.is_player, core.get_player_by_name
local native_protection, native_node = core.is_protected, core.get_node_or_nil
local inv = core.create_detached_inventory("tunnel_fixture", {})
inv:set_size("main", 32)
local actor = {index = 1}
function actor:is_player() return true end
function actor:get_player_name() return "tunnel_fixture" end
function actor:get_pos() return self.pos end
function actor:get_properties() return {eye_height = 1.625} end
function actor:get_hp() return 20 end
function actor:get_look_dir() return self.direction end
function actor:get_look_horizontal() return core.dir_to_yaw(self.direction) end
function actor:get_player_control() return {dig = true} end
function actor:get_inventory() return inv end
function actor:get_wield_list() return "main" end
function actor:get_wield_index() return self.index end
function actor:get_wielded_item() return inv:get_stack("main", self.index) end
function actor:set_wielded_item(stack) inv:set_stack("main", self.index, stack) end

local function set(pos, name) core.set_node(pos, {name=name}) end
local function get(pos) return core.get_node(pos).name end
local function aim(pos, normal)
    local eye = vector.add(pos, vector.multiply(normal, 2.15))
    actor.pos = vector.offset(eye, 0, -1.625, 0)
    actor.direction = vector.multiply(normal, -1)
end
local function tool(tier, mode, head, power, auto)
    local state = drills.new_state(false)
    state.mode, state.head_type, state.head_remaining = mode, "diamond", head
    state.biofuel, state.auto_refuel = tier == 2 and power or 0, auto == true
    state.energy = tier == 3 and power or 0
    return drills.write(ItemStack(P.."drill_t"..tier), state)
end
local function balance()
    local state, tier = drills.read(actor:get_wielded_item())
    return tier.tier == 2 and state.biofuel or state.energy, state.head_remaining
end
local normals = {vector.new(0,0,-1),vector.new(0,0,1),vector.new(1,0,0),vector.new(-1,0,0)}
local modes = {tunnel_horizontal={-1,1,0},tunnel_up={0,2,1},tunnel_down={-2,0,-1}}
local function expected(pos, normal, mode, width)
    local right = vector.new(-normal.z, 0, normal.x)
    local cells = {pos}
    for y=modes[mode][1],modes[mode][2] do
        for x=2-width,1 do
            if x~=0 or y~=0 then cells[#cells+1] = vector.offset(pos,right.x*x,y,right.z*x) end
        end
    end
    return cells
end

local function press(pos, normal, absent)
    local def = core.registered_nodes[get(pos)]
    local node = core.get_node(pos)
    def.on_punch(pos, node, actor, not absent and {type="node",under=pos,above=vector.add(pos,normal)} or nil)
    return function()
        local before = clock()
        core.get_us_time = function() return before+3000000 end
        local ok, result = pcall(def.on_dig,pos, node, actor)
        core.get_us_time = clock
        assert(ok,result)
        return result
    end
end

local function section(pos, normal, mode, width)
    local cells = expected(pos,normal,mode,width)
    for _, cell in ipairs(cells) do set(cell,stone) end
    aim(pos,normal)
    return cells
end
local function prepare(tier, mode, head, power, auto)
    inv:set_list("main",{})
    actor:set_wielded_item(assert(tool(tier, mode, head, power, auto)))
end

local function geometry()
    for mode in pairs(modes) do
        assert(not tool(1,mode,12,0))
        for _, normal in ipairs(normals) do
            for width=2,3 do
                local actual = drills.pattern(origin, normal, vector.new(1,0,0), mode, width)
                local cells = expected(origin, normal, mode, width)
                assert(#actual == width*3)
                for i, pos in ipairs(cells) do assert(vector.equals(pos,actual[i])) end
                for _, other in ipairs({vector.new(0,1,0),vector.new(0,-1,0),vector.new(.5,0,.5)}) do
                    assert(#drills.pattern(origin, other, nil, mode, width)==0)
                end
                assert(#drills.pattern(origin, nil, nil, mode, width)==0)
                prepare(width,mode,100,200)
                section(origin,normal,mode,width)
                assert(press(origin,normal)(),mode.." width "..width.." normal "..core.pos_to_string(normal))
                for _, cell in ipairs(cells) do assert(get(cell)==air) end
                local power, head = balance()
                assert(power==200-width*3*(width==2 and 10 or 20) and head==100-width*3)
            end
        end
    end
end

local fault, trigger, changed
core.register_on_dignode(function(pos, _, digger)
    if digger ~= actor or not trigger or not vector.equals(pos,trigger) then return end
    if fault == "tool" then
        inv:set_stack("main", 2, actor:get_wielded_item())
        actor:set_wielded_item(ItemStack("default:stick"))
    elseif fault == "world" then set(changed,"default:stonebrick") end
end)

local function guarded_cases()
    local normal, mode = normals[1],"tunnel_horizontal"
    local cells = expected(origin,normal,mode,2)
    local function setup(head, power, auto)
        section(origin,normal,mode,2)
        prepare(2,mode,head or 100,power or 100,auto)
        return actor:get_wielded_item()
    end
    local function refuse(status, original, pointing)
        local plan = drills.tunnel_preview(actor,original,drills.read(original),drills.tools[original:get_name()])
        assert(plan and plan.reason==status, status .. "/" .. tostring(plan and plan.reason))
        assert(not press(origin,pointing or normal)())
        assert(actor:get_wielded_item():equals(original) and get(origin)==stone)
    end
    local original = setup()
    assert(not press(origin,normal,true)() and actor:get_wielded_item():equals(original))
    for _, face in ipairs({vector.new(0,1,0), vector.new(0,-1,0), vector.new(.5,0,.5)}) do
        assert(not press(origin,face)() and actor:get_wielded_item():equals(original))
    end
    local release = press(origin,normal)
    aim(origin,normals[3])
    assert(not release() and actor:get_wielded_item():equals(original))
    aim(origin,normal)
    release = press(origin,normal)
    set(cells[4],air)
    assert(not release() and actor:get_wielded_item():equals(original))

    for _, name in ipairs({"default:stonebrick","default:water_source"}) do
        original=setup()
        set(cells[4],name)
        refuse("unsupported",original)
    end
    original=setup()
    set(origin,"default:stonebrick")
    assert(not press(origin,normal)() and actor:get_wielded_item():equals(original))
    assert(get(origin)=="default:stonebrick")
    original=setup()
    core.get_meta(cells[4]):set_string("fixture","keep")
    refuse("unsupported",original)
    original=setup()
    core.get_node_or_nil=function(pos)
        if vector.equals(pos,cells[4]) then return nil end
        return native_node(pos)
    end
    refuse("unavailable",original)
    core.get_node_or_nil=native_node
    original=setup()
    core.is_protected=function(pos,name)
        return vector.equals(pos,cells[4]) or native_protection(pos,name)
    end
    refuse("protected",original)
    core.is_protected=native_protection
    original=setup()
    set(cells[4],"default:obsidian")
    refuse("difficulty",original)
    original=setup()
    actor.pos=vector.offset(actor.pos,0,0,-2.31)
    refuse("reach",original)

    original=setup(5,100)
    refuse("head",original)
    original=setup(100,59)
    refuse("ethanol",original)
    section(origin,normal,mode,3)
    prepare(3,mode,100,179)
    assert(not press(origin,normal)())
    assert(balance()==179 and get(origin)==stone)
    section(origin,normal,mode,3)
    for i=2,#cells do set(cells[i],air) end
    set(cells[2],"default:stone_with_iron")
    set(origin,"default:obsidian")
    prepare(2,mode,5,20)
    assert(press(origin,normal)())
    local power, head = balance()
    assert(power==0 and head==0)

    original=setup(100,0,true)
    inv:set_stack("main",2,P.."ethanol_canister")
    local finish=press(origin,normal)
    assert(actor:get_wielded_item():equals(original) and inv:get_stack("main",2):get_name()==P.."ethanol_canister")
    assert(finish())
    assert(balance()==1940 and inv:contains_item("main",P.."empty_fuel_canister"))
    original=setup(100,0,true)
    inv:set_stack("main",2,P.."ethanol_canister")
    finish=press(origin,normal)
    inv:set_stack("main",2,"")
    assert(not finish() and get(origin)==stone and actor:get_wielded_item():equals(original))
    setup(100,0,true)
    inv:set_stack("main",2,P.."ethanol_canister 2")
    for i=3,32 do inv:set_stack("main",i,"default:stick 99") end
    refuse("ethanol",actor:get_wielded_item())

    original=setup()
    local checks=0
    release=press(origin,normal)
    core.is_protected=function(pos,name)
        if vector.equals(pos,origin) then
            checks = checks+1
            if checks>=3 then return true end
        end
        return native_protection(pos,name)
    end
    assert(not release() and get(origin)==stone and actor:get_wielded_item():equals(original))
    core.is_protected=native_protection
    for _, action in ipairs({"tool","world"}) do
        setup()
        fault,trigger,changed=action,origin,cells[6]
        assert(press(origin,normal)())
        fault,trigger=nil,nil
        assert(get(origin)==air and get(cells[2])==stone)
        if action=="tool" then
            assert(actor:get_wielded_item():get_name()=="default:stick")
            assert(drills.read(inv:get_stack("main",2)).biofuel==90)
        else
            assert(get(changed)=="default:stonebrick" and balance()==90)
        end
    end
end

local function corridor(mode, length, first)
    local normal, slope, width = normals[1],modes[mode][3],2
    prepare(width,mode,5400,4000,true)
    inv:set_stack("main",2,P.."ethanol_canister 2")
    local function position(i) return vector.offset(first,0,i*slope,i) end
    for i=0,length-1 do
        local pos=position(i)
        section(pos,normal,mode,width)
        for x=0,1 do set(vector.offset(pos,x,modes[mode][1]-1,0),stone) end
    end
    local preview_time, dig_time=0,0
    for i=0,length-1 do
        local pos=position(i)
        aim(pos,normal)
        local stack=actor:get_wielded_item()
        local state, def=drills.read(stack)
        local start=clock()
        local plan=assert(drills.tunnel_preview(actor,stack,state,def))
        preview_time=preview_time+clock()-start
        assert(plan.count==6 and not plan.reason)
        start=clock()
        assert(press(pos,normal)())
        dig_time=dig_time+clock()-start
        for _, cell in ipairs(expected(pos,normal,mode,width)) do assert(get(cell)==air) end
        assert(get(vector.offset(pos,0,modes[mode][1]-1,0))==stone)
    end
    local power, head=balance()
    local canisters=length*60<=4000 and 0 or 1
    assert(head==5400-length*6 and power==4000+canisters*2000-length*60)
    core.log("action",("TUNNEL TIMING %s %d sections, preview mean %.3f ms, callbacks mean %.3f ms")
        :format(mode,length,preview_time/length/1000,dig_time/length/1000))
end

local function setup_probe()
    local normal=normals[1]
    local cells=section(origin,normal,"tunnel_horizontal",2)
    prepare(2,"tunnel_horizontal",100,100)
    local falling=vector.offset(origin,0,2,0)
    local water=vector.offset(origin,-1,0,0)
    set(falling,"default:sand")
    set(water,"default:water_source")
    assert(press(origin,normal)())
    assert(get(water)=="default:water_source")
    assert(get(cells[1])==air)
    core.after(3,function()
        assert(get(falling)~="default:sand","native falling update")
        assert(get(vector.offset(water,1,0,0)):find("water",1,true)
            or get(vector.offset(water,2,0,0)):find("water",1,true),"native liquid update")
        local t2, t3 = tool(2,"tunnel_up",137,2461,true), tool(3,"tunnel_down",481,9720)
        saved:set_string("t2",t2:to_string())
        saved:set_string("t3",t3:to_string())
        saved:set_string("t2_id",drills.read(t2).id)
        saved:set_string("t3_id",drills.read(t3).id)
        saved:set_int("phase",1)
        core.log("action","TUNNEL PASS 1")
        core.request_shutdown("done",false,0)
    end)
end

core.after(0,function()
    if saved:get_int("phase")==1 then
        local t2=assert(drills.read(ItemStack(saved:get_string("t2"))))
        local t3=assert(drills.read(ItemStack(saved:get_string("t3"))))
        assert(t2.id==saved:get_string("t2_id") and t2.mode=="tunnel_up" and t2.biofuel==2461
            and t2.head_type=="diamond" and t2.head_remaining==137 and t2.auto_refuel)
        assert(t3.id==saved:get_string("t3_id") and t3.mode=="tunnel_down" and t3.energy==9720
            and t3.head_type=="diamond" and t3.head_remaining==481)
        assert(not core.get_all_craft_recipes(P.."drill_t3"))
        core.log("action","TUNNEL PASS 2")
        core.request_shutdown("done",false,0)
        return
    end
    core.emerge_area(vector.new(0,880,0),vector.new(63,1120,127),function(_,_,remaining)
        if remaining~=0 then return end
        core.is_player=function(value) return value==actor or native_is_player(value) end
        core.get_player_by_name=function(name) return name==actor:get_player_name() and actor or native_get_player(name) end
        core.set_player_privs(actor:get_player_name(),{interact=true})
        geometry()
        guarded_cases()
        for row,mode in ipairs(drills.tunnel_order) do
            for band,length in ipairs({10,50,100}) do
                corridor(mode,length,vector.new((row-1)*16+band*4,1000,12))
            end
        end
        setup_probe()
    end)
end)
