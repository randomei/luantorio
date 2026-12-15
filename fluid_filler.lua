local S = core.get_translator("luantorio")
local l = luantorio
local fluid, containers = l.fluids, l.fluid_containers
local register_ui = dofile(core.get_modpath("luantorio") .. "/biofuel_machine_ui.lua")
local name = "luantorio:fluid_filler"
local active = name .. "_active"
local mode_key = "fluid_filler_mode"
local fault = "fluid_filler_recovery_required"

local filler = {}
l.fluid_filler = filler

local function mode(meta)
    return meta:get_string(mode_key) == "drain" and "drain" or "fill"
end

function filler.is_node(node_name)
    return node_name == name or node_name == active
end

function filler.set_mode(pos, selected)
    if selected ~= "fill" and selected ~= "drain" or not filler.is_node(core.get_node(pos).name) then return false end
    local meta = core.get_meta(pos)
    if meta:get_int(fault) ~= 0 or mode(meta) == selected then return false end
    meta:set_string(mode_key, selected)
    meta:set_int("work_progress",0)
    meta:set_string("work_recipe","")
    l.fluid_network.refresh_endpoint(pos)
    l.machines.wake(pos)
    return true
end

local function recipe(item, meta)
    local stack = ItemStack(item)
    local selected = mode(meta)
    local def
    if selected == "drain" then
        def = containers.inspect(stack)
    else
        local id = meta:get_string("fluid_tank_main_type")
        if id ~= "" then
            def = containers.filling_result(stack,id)
        elseif meta:get_int("work_progress") > 0 then
            local old = core.parse_json(meta:get_string("work_recipe"))
            local saved = type(old) == "table" and old[1] == "fill" and containers.get(old[2])
            if saved and saved.empty == item then def = containers.filling_result(stack,saved.fluid) end
        end
    end
    if not def then return end
    return {
        label = selected == "fill" and S("Filling @1 L",def.capacity) or S("Draining @1 L",def.capacity),
        input_count = 1, output = selected == "fill" and def.filled or def.empty,
        energy = def.capacity * 10, fluid = def.fluid,
        amount = selected == "fill" and -def.capacity or def.capacity,
        signature = core.write_json({selected,def.id,def.empty,def.filled,def.fluid,def.capacity,10}),
    }
end

local function accepts(stack, meta)
    if mode(meta) == "drain" then return containers.inspect(stack) ~= nil end
    return containers.is_empty(stack)
end

local function capacity(pos, operation)
    local tank = fluid.get_tank(pos,"main")
    local room = operation.amount > 0 and fluid.space(tank,operation.fluid)
        or fluid.available(tank,operation.fluid)
    return math.floor(room/math.abs(operation.amount))
end

local function can_use(pos, player)
    return core.is_player(player) and core.check_player_privs(player:get_player_name(), "interact")
        and fluid.can_access(pos,player) and filler.is_node(core.get_node(pos).name)
end

function filler.view(pos)
    local meta = core.get_meta(pos)
    local inv = meta:get_inventory()
    local input = inv:get_stack("src",1)
    local operation = luantorio.storage.is_plain_stack(input) and recipe(input:get_name(),meta)
    local work = operation and meta:get_string("work_recipe") == operation.signature and meta:get_int("work_progress") or 0
    local fe = meta:get_int("energy")
    local tank = fluid.get_tank(pos,"main")
    local status
    if meta:get_int(fault) ~= 0 or not tank or tank.state ~= "ready" then status = "recovery_required"
    elseif input:is_empty() then status = "waiting"
    elseif not accepts(input,meta) then status = "invalid_input"
    elseif not operation then status = "waiting_fluid"
    elseif capacity(pos,operation) == 0 then status = "blocked_fluid"
    elseif l.batch_output_capacity(inv:get_stack("dst",1),ItemStack(operation.output)) == 0 then status = "residue_full"
    elseif fe == 0 then status = "no_energy"
    else status = "ready" end
    local now = core.get_us_time()
    local sample = filler.last[core.hash_node_position(pos)]
    return {recipe=operation,work=work,energy=fe,capacity=2000,status=status,mode=mode(meta),
        recent=sample and now-sample.at < 1450000 and sample.rate or 0}
end

filler.last = {}
local ui = register_ui({
    id=name,title=S("Fluid Filler"),view=filler.view,output="dst",tanks={"main"},can_use=can_use,
    identity=function(pos) return fluid.identity(pos) end,
    details=function(operation)
        return S("@1 · @2 FE",ItemStack(operation.output):get_short_description(),operation.energy)
    end,
    controls=function(view)
        return {view.mode == "fill" and {"drain",S("Switch to Draining")} or {"fill",S("Switch to Filling")}}
    end,
    action=function(pos,fields)
        if fields.fill then filler.set_mode(pos,"fill")
        elseif fields.drain then filler.set_mode(pos,"drain")
        elseif fields.cancel then
            local meta = core.get_meta(pos)
            if meta:get_int(fault) == 0 then
                meta:set_int("work_progress",0)
                meta:set_string("work_recipe","")
                l.machines.wake(pos)
            end
        end
    end,
})
filler.ui = ui

local tiles = "luantorio_fluid_filler_"
l.machines.register({
    name=name,description=S("Fluid Filler"),capacity=2000,rate=40,max_input=80,energy_face=vector.new(0,1,0),
    recipe=recipe, accept_input=accepts, input_allowed=l.storage.is_plain_stack, batch_recovery_field=fault,
    batch_capacity=capacity,
    batch_fields=function(pos, operation, count, fields)
        return fluid.batch_fields(pos,{{tank="main",fluid=operation.fluid,amount=operation.amount*count}},fields)
    end,
    can_dig=function(pos) return not fluid.has_contents(pos) and core.get_meta(pos):get_int(fault) == 0 end,
    front=tiles .. "front.png", active_tile=tiles .. "active.png", work_sound="luantorio_constructor_work",
    configure_node=function(def)
        def.drawtype="nodebox"
        def.tiles={tiles.."top.png",tiles.."side.png",tiles.."right.png",tiles.."left.png",
            tiles.."rear.png",tiles.."front.png"}
        def.node_box={type="fixed",fixed={
            {-.5,-.5,-.5,.5,-.30,.5},
            {-.5,-.30,.14,.5,.5,.5},
            {-.21,-.03,-.5,.21,.23,.15},
            {-.12,-.22,-.32,.12,-.03,-.09},
            {-.5,-.30,-.19,-.32,-.17,.18},
            {.32,-.30,-.19,.5,-.17,.18},
        }}
        def.groups.luantorio_fluid_endpoint=1
        local construct, place, dig, tick = def.on_construct,def.after_place_node,def.after_dig_node,def.on_timer
        def.on_construct=function(pos)
            construct(pos)
            fluid.identity(pos)
            l.fluid_transfer.touch(pos)
        end
        def.after_place_node=function(pos)
            place(pos)
            l.fluid_network.refresh_endpoint(pos)
        end
        def.on_destruct=function(pos)
            ui.close(pos)
            l.fluid_transfer.forget(pos)
            filler.last[core.hash_node_position(pos)] = nil
        end
        def.after_dig_node=function(pos,node,meta,digger)
            dig(pos,node,meta,digger)
            l.fluid_network.refresh_endpoint(pos)
        end
        def.on_timer=function(pos)
            local meta = core.get_meta(pos)
            local before = meta:get_int("energy")
            local result = tick(pos)
            filler.last[core.hash_node_position(pos)]={at=core.get_us_time(),rate=before-meta:get_int("energy")}
            ui.refresh(pos)
            return result
        end
        def.on_rightclick=function(pos,_,player,stack)
            if can_use(pos,player) then ui.open(pos,player) end
            return stack
        end
    end,
})

for _, item in ipairs({name,active}) do
    fluid.register_storage(item,{
        tanks={main={capacity=50,max_input=4,max_output=4}},
        update_visual=function(pos)
            if filler.is_node(core.get_node(pos).name) then l.machines.wake(pos); ui.refresh(pos) end
        end,
    })
    fluid.register_endpoint(item,{
        max_transfer=4,
        faces=function(pos,node)
            return {fluid.face(node,mode(core.get_meta(pos)) == "fill" and "back" or "front")}
        end,
        requests=function(pos,node)
            if core.get_meta(pos):get_int(fault) ~= 0 then return {} end
            local filling = mode(core.get_meta(pos)) == "fill"
            local neighbor = l.fluid_network.neighbor(pos,fluid.face(node,filling and "back" or "front"))
            local tank = fluid.ref(pos,"main")
            if filling then return {{source=neighbor,target=tank,limit=2}} end
            return {{source=tank,target=neighbor,limit=2}}
        end,
    })
end
