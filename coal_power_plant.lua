local S = core.get_translator("luantorio")
local mb, fluid, energy = luantorio.multiblock, luantorio.fluids, luantorio.energy
local plant = {}
luantorio.coal_power_plant = plant

local prefix = "luantorio:coal_power_plant_"
local controller = prefix .. "controller"
local coal, tank_id = "default:coal_lump", "water"
local rate, capacity, fuel_time, water_capacity = 320, 16000, 10, 100
local effects, pending_refresh = {}, {}
local hash = core.hash_node_position

local function is_coal(stack)
    return stack:get_name() == coal and luantorio.storage.is_plain_stack(stack)
end

local function state(pos)
    local meta = core.get_meta(pos)
    local inv = meta:get_inventory()
    local stack = inv:get_stack("fuel", 1)
    local tank = fluid.get_tank(pos, tank_id)
    local status
    local stored, remaining = meta:get_int("energy"), meta:get_int("coal_plant_remaining")
    local count = is_coal(stack) and stack:get_count() or 0
    local enabled = meta:get_int("coal_plant_disabled") == 0
    if meta:get_int("coal_plant_fault") ~= 0 or stored < 0 or stored > capacity
            or remaining < 0 or remaining >= fuel_time or not tank or tank.state ~= "ready"
            or (tank.amount > 0 and tank.fluid_id ~= tank_id) then
        status = "recovery_required"
    elseif not enabled then
        status = "disabled"
    elseif count == 0 and remaining == 0 then
        status = "no_coal"
    elseif tank.amount == 0 then
        status = "no_water"
    elseif capacity - stored < rate then
        status = "buffer_full"
    end
    return {
        meta = meta, inv = inv, stack = stack, tank = tank, count = count,
        stored = stored, remaining = remaining, enabled = enabled, status = status, structure = mb.get_state(pos),
        uid = meta:get_string("mb_uid"), id = meta:get_string("mb_id"), generation = meta:get_int("mb_generation"),
    }
end

local function same_controller(pos, before)
    local node = core.get_node_or_nil(pos)
    local meta = before.meta
    return node and mb.base_node(node.name) == controller and before.uid ~= ""
        and meta:get_string("mb_uid") == before.uid and meta:get_string("mb_id") == before.id
        and meta:get_int("mb_generation") == before.generation
end

local function advance(pos, seconds)
    local before = state(pos)
    if before.status then return 0 end
    local n = math.min(seconds, before.remaining + fuel_time * before.count,
        before.tank.amount, math.floor((capacity - before.stored) / rate))
    if n < 1 then return 0 end
    -- The lifecycle checks live bindings immediately before the timer/catch-up call.
    if not same_controller(pos, before) then return 0 end
    local k = math.ceil(math.max(0, n - before.remaining) / fuel_time)
    local after_stack = ItemStack(before.stack)
    after_stack:take_item(k)
    local after_energy = before.stored + n * rate
    local after_remaining = before.remaining + k * fuel_time - n
    local context = {kind = "internal"}
    local function verify(stack, stored, remaining, liters, kind)
        local tank = fluid.get_tank(pos, tank_id)
        return same_controller(pos, before) and before.inv:get_stack("fuel", 1):equals(stack)
            and before.meta:get_int("energy") == stored and before.meta:get_int("coal_plant_remaining") == remaining
            and tank and tank.state == "ready" and tank.amount == liters and tank.fluid_id == kind
    end
    if not verify(before.stack, before.stored, before.remaining, before.tank.amount, before.tank.fluid_id) then
        return 0
    end
    local ok, err = pcall(function()
        local taken, kind = fluid.extract(pos, tank_id, tank_id, n, context)
        assert(taken == n and kind == tank_id, "Water extraction did not commit the planned volume")
        assert(same_controller(pos, before) and mb.get_state(pos) == before.structure,
            "controller or structure changed during Water extraction")
        if k > 0 then before.inv:set_stack("fuel", 1, after_stack) end
        before.meta:set_int("energy", after_energy)
        before.meta:set_int("coal_plant_remaining", after_remaining)
        local liters = before.tank.amount - n
        assert(verify(after_stack, after_energy, after_remaining, liters, liters > 0 and tank_id or nil),
            "resource balances did not match the generation plan")
    end)
    if ok then return n end
    local restored = same_controller(pos, before)
    if restored then
        local tank = fluid.resolve(fluid.ref(pos, tank_id))
        pcall(function()
            if tank and (tank.amount ~= before.tank.amount or tank.fluid_id ~= before.tank.fluid_id) then
                tank.write(before.tank.fluid_id, before.tank.amount)
            end
        end)
        pcall(function() before.inv:set_stack("fuel", 1, before.stack) end)
        pcall(function() before.meta:set_int("energy", before.stored) end)
        pcall(function() before.meta:set_int("coal_plant_remaining", before.remaining) end)
        restored = verify(before.stack, before.stored, before.remaining, before.tank.amount, before.tank.fluid_id)
        if not restored then before.meta:set_int("coal_plant_fault", 1) end
    end
    local message = "[Luantorio] Coal Power Plant commit failed at " .. core.pos_to_string(pos) .. ": " .. tostring(err)
    if not restored then error(message .. ". Verify the controller's resource balances before recovery.") end
    core.log("warning", message .. ". Previous balances restored.")
    return 0
end

local function port(pos, id)
    for _, member in ipairs(mb.get_ports(pos)) do
        if member.port_id == id then return member.pos end
    end
end

local function refresh_ui(pos)
    local key = hash(pos)
    if pending_refresh[key] then return end
    pending_refresh[key] = true
    core.after(0, function()
        pending_refresh[key] = nil
        plant.ui.refresh(pos)
    end)
end

local function stop_effects(pos)
    local key = hash(pos)
    local effect = effects[key]
    if effect then
        if effect.sound then core.sound_stop(effect.sound) end
        if effect.output then energy.clear_generation(effect.output) end
    end
    effects[key] = nil
    mb.set_active(pos, false)
end

local function live_effects(pos, output)
    local key = hash(pos)
    local effect = effects[key]
    if not effect then
        local instance = mb.get_instance(pos)
        local chimney = mb.rotate_offset(vector.new(-1, 1.53, 2), instance.rotation)
        local turbine = mb.rotate_offset(vector.new(0.9, 0.15, 0.95), instance.rotation)
        effect = {
            chimney = vector.add(pos, chimney), tick = 0, output = output,
            sound = core.sound_play("luantorio_coal_plant_turbine", {
                pos = vector.add(pos, turbine), gain = 0.18, max_hear_distance = 15, loop = true,
            }),
        }
        effects[key] = effect
    end
    effect.tick = effect.tick + 1
    effect.succeeded_at = core.get_us_time()
    mb.set_active(pos, true)
    if effect.tick % 3 == 1 then
        core.add_particle({
            pos = effect.chimney, velocity = vector.new(0.12, 0.68, 0.06),
            acceleration = vector.new(0.06, 0.08, 0.02), expirationtime = 2.4, size = 3.2,
            texture = "luantorio_coke_oven_smoke.png",
        })
    end
    if output then energy.report_generation(output, rate, 1) end
end

local function stop(pos)
    core.get_node_timer(pos):stop()
    stop_effects(pos)
    if plant.ui then plant.ui.close(pos) end
end

local function wake(pos)
    if mb.get_state(pos) ~= "formed" then return end
    local timer = core.get_node_timer(pos)
    if not state(pos).status then
        if not timer:is_started() then timer:start(1) end
    elseif not effects[hash(pos)] then
        timer:stop()
    end
    refresh_ui(pos)
end

local function timer(pos)
    local n = advance(pos, 1)
    if n > 0 then live_effects(pos, port(pos, "power")) else stop_effects(pos) end
    refresh_ui(pos)
    -- A final successful tick may remain visible for one nominal second.
    return n > 0
end

function plant.enable(pos, enabled)
    if not mb.is_operational(pos) then return end
    core.get_meta(pos):set_int("coal_plant_disabled", enabled and 0 or 1)
    if not enabled then
        core.get_node_timer(pos):stop()
        stop_effects(pos)
    end
    wake(pos)
end

function plant.view(pos)
    local info = state(pos)
    local structure = mb.get_state(pos)
    local effect = effects[hash(pos)]
    local generating = effect and core.get_us_time() - effect.succeeded_at <= 1500000
    local output_pos, input_pos = port(pos, "power"), port(pos, "water_input")
    local grid = output_pos and energy.get_grid(output_pos)
    local signed_output = output_pos and energy.get_transfer_rate(output_pos) or 0
    local output = signed_output < 0 and -signed_output or 0
    local intake = input_pos and luantorio.fluid_transfer.device_statistics(input_pos).throughput or 0
    info.structure, info.grid, info.output, info.intake = structure, grid, output, intake
    info.status = generating and "generating" or info.status or "idle"
    info.generation_rate, info.water_use = generating and rate or 0, generating and 1 or 0
    info.capacity, info.max_rate, info.fuel_time = capacity, rate, fuel_time
    return info
end

local function cancel_fuel(pos, player, confirmed)
    local meta = core.get_meta(pos)
    local remaining = meta:get_int("coal_plant_remaining")
    if remaining <= 0 or confirmed ~= remaining then return end
    meta:set_int("coal_plant_remaining", 0)
    core.log("action", "[Luantorio] " .. player:get_player_name() .. " discarded " .. remaining
        .. " s of loaded Coal at " .. core.pos_to_string(pos))
    return S("Discarded @1 s of loaded fuel.", remaining)
end

local function dispose_energy(pos, player, confirmed)
    local meta = core.get_meta(pos)
    local stored = meta:get_int("energy")
    if stored <= 0 or stored ~= confirmed then return end
    meta:set_int("energy", 0)
    core.log("action", "[Luantorio] " .. player:get_player_name() .. " discarded " .. stored
        .. " FE at " .. core.pos_to_string(pos))
    return S("Discarded @1 FE.", stored)
end

local texture = "luantorio_coal_plant_atlas"
local casing = "luantorio_reinforced_casing.png"
core.register_node(controller, {
    description = S("Coal Power Plant Controller"),
    tiles = {casing, casing, casing, casing, casing, "luantorio_coal_plant_front.png"},
    paramtype2 = "facedir", groups = {cracky = 2},
    on_construct = function(pos) core.get_meta(pos):get_inventory():set_size("fuel", 1) end,
    on_timer = timer,
    allow_metadata_inventory_put = function(pos, list, _, stack, player)
        return plant.ui.can_use(pos, player) and list == "fuel" and is_coal(stack) and stack:get_count() or 0
    end,
    allow_metadata_inventory_take = function(pos, list, _, stack, player)
        return plant.ui.can_use(pos, player) and list == "fuel" and stack:get_count() or 0
    end,
    on_metadata_inventory_put = wake, on_metadata_inventory_take = wake,
})

fluid.register_storage(controller, {
    tanks = {water = {capacity = water_capacity, max_input = 4, max_output = 0, filter = tank_id}},
    update_visual = wake,
})
plant.ui = luantorio.coal_plant_ui.register(plant)
energy.register_after_cycle(function() plant.ui.refresh() end)

local modpath = core.get_modpath("luantorio")
local geometry = dofile(modpath .. "/coal_plant_geometry.lua")
local function register_mesh(name, model, boxes, lit)
    core.register_node(name, {
        drawtype = "mesh", mesh = "luantorio_coal_plant_" .. model .. ".obj",
        tiles = {texture .. (lit and "_active" or "") .. ".png"},
        paramtype = "light", paramtype2 = "facedir", sunlight_propagates = true,
        light_source = lit and 5 or 0,
        collision_box = {type = "fixed", fixed = boxes},
        selection_box = {type = "fixed", fixed = boxes},
    })
end
local formed = {}
for _, part in ipairs(geometry) do
    local name = prefix .. part.name
    local active
    if part.base == "coal_power_plant_controller" then
        active = prefix .. "controller_active"
        register_mesh(active, part.mesh, part.boxes, true)
    end
    register_mesh(name, part.mesh, part.boxes, false)
    formed[#formed + 1] = {
        offset = vector.new(part.x, part.y, part.z),
        base_node = "luantorio:" .. part.base, formed_node = name, active_node = active,
    }
end

mb.register_structure({
    id = "coal_power_plant", version = 1, controller = controller, description = S("Coal Power Plant"),
    layers = {{"SSS", "SSS", "SSS"}, {"ICT", "BBT", "WBE"}, {"BB.", "BBT", "H.."}},
    symbols = {
        S = {node = "luantorio:industrial_casing", role = "casing"},
        B = {node = "luantorio:refractory_casing", role = "casing"},
        H = {node = "luantorio:refractory_casing", role = "casing"},
        T = {node = "luantorio:reinforced_casing", role = "casing"},
        I = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "coal_input", inventory = "fuel", face = "left"},
        W = {node = "luantorio:fluid_input_port", role = "fluid_input",
            port_id = "water_input", tank_id = tank_id, face = "left", max_transfer = 4},
        E = {node = "luantorio:energy_port_mv", role = "energy_output",
            port_id = "power", tier = 2, face = "back"},
    },
    formed_variants = formed,
    energy = {capacity = capacity, max_input = 0, max_output = rate},
    max_catch_up = 86400, clock = "game",
    callbacks = {
        on_form = wake, on_resume = wake, on_catch_up = function(pos, seconds) advance(pos, seconds) end,
        on_invalidate = stop, on_suspend = stop, on_unform = stop,
        accept_item = function(_, _, stack) return is_coal(stack) end,
        on_inventory_changed = wake, on_energy_drawn = wake,
        open_ui = function(pos, player)
            local state_at_open = state(pos)
            core.after(0, function()
                if player:is_player() and mb.can_access(pos, player) and mb.is_operational(pos)
                        and same_controller(pos, state_at_open) then plant.ui.open(pos, player) end
            end)
        end,
        can_dismantle = function(pos)
            local meta = core.get_meta(pos)
            return mb.get_state(pos) == "unformed" and meta:get_int("coal_plant_remaining") == 0
                and meta:get_int("coal_plant_fault") == 0
        end,
        describe_resources = function(pos)
            local info = state(pos)
            if info.status == "recovery_required" then return fluid.ui.state("recovery_required") end
            return S("@1 / @2 s", info.remaining, fuel_time) .. " · " .. (info.enabled and S("Enabled") or S("Disabled"))
        end,
        cancel_amount = function(pos) return core.get_meta(pos):get_int("coal_plant_remaining") end,
        cancel_work = cancel_fuel, recover_resources = dispose_energy,
    },
})
