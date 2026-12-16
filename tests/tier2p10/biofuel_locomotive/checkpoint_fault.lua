local railway = luantorio.railway
local coal = core.settings:get_bool("coal_locomotive_fixture", false)
local profile = coal and luantorio.coal_rolling_stock or luantorio.biofuel_rolling_stock
local source_item = coal and "default:coal_lump" or "luantorio:ethanol_canister"
local return_item = coal and "" or "luantorio:empty_fuel_canister"
local units = coal and 400 or 2000
local storage = core.get_mod_storage()
local state_key = "checkpoint_fixture_state"
local track_positions = {}
for z = 0, 47 do track_positions[#track_positions + 1] = vector.new(0, 0, z) end
local shown_form
local show_formspec = core.show_formspec
core.show_formspec = function(name, form, spec)
    if name == "checkpoint_driver" and form:match("^" .. profile.id .. "_") then
        shown_form = form
    end
    return show_formspec(name, form, spec)
end

local function log(message, ...)
    core.log("action", "CHECKPOINT FIXTURE " .. message:format(...))
end

local function wait_for(check, done)
    local function step()
        local value = check()
        if value then done(value) else core.after(.1, step) end
    end
    step()
end

local function route_ready(route_id)
    local route = railway.get_route(route_id)
    return route and route.status == "reserved"
end

local function projected_vehicle(vehicle_id)
    for _, object in ipairs(core.get_objects_inside_radius(vector.new(0, 0, 0), 8)) do
        if not object:is_player() and object:get_pos() then
            local entity = object:get_luaentity()
            if entity and entity.name == "luantorio:railway_projection" and entity.vehicle == vehicle_id then
                return entity
            end
        end
    end
end

local function submit_form(player, formname, field)
    assert(formname, "production locomotive form did not open")
    for _, callback in ipairs(core.registered_on_player_receive_fields) do
        if callback(player, formname, {[field] = "true"}) then return end
    end
    error("locomotive form field was not handled")
end

local function prepare_world()
    for z = -1, 48 do
        core.set_node(vector.new(0, -1, z), {name = "default:stone"})
        if z >= 0 and z < 48 then core.set_node(vector.new(0, 0, z), {name = "carts:rail"}) end
    end
end

local function first_boot(player)
    core.emerge_area(vector.new(-2, -3, -2), vector.new(2, 3, 49), function(_, _, remaining)
        if remaining ~= 0 then return end
        core.after(0, function()
    prepare_world()
    player:set_pos(vector.new(-2, 0, 4))
    local context = {player = player}
    local job = assert(railway.request_route(track_positions[1], track_positions[#track_positions], context))
    wait_for(function()
        local status = assert(railway.get_route_job(job))
        assert(status.state ~= "rejected",
            ("%s after %d positions"):format(tostring(status.reason), status.count))
        return status.route_id
    end, function(route_id)
        assert(route_ready(route_id))
        local vehicle, group = railway.create_vehicle(profile.id,
            {route_id = route_id, distance = .55}, context)
        assert(vehicle, group)
        local current = assert(railway.get_vehicle(vehicle))
        context.generation = current.generation

        core._checkpoint_fault_test.set_mode("before")
        local changed, reason = railway.change_fuel(vehicle, 100, context)
        assert(changed == 0 and reason == "checkpoint_failed", tostring(reason))
        assert(railway.get_vehicle(vehicle).fuel == 0)

        core._checkpoint_fault_test.set_mode("after")
        changed, reason = railway.change_fuel(vehicle, 100, context)
        assert(changed == 100, tostring(reason))
        assert(railway.get_vehicle(vehicle).fuel == 100)
        assert(railway.change_fuel(vehicle, -100, context, true) == -100)

        local inventory = player:get_inventory()
        inventory:set_size("main", 3)
        inventory:set_stack("main", 1, source_item)
        inventory:set_stack("main", 2, "default:stone")
        inventory:set_stack("main", 3, "")

        storage:set_string(state_key, core.write_json({
            phase = "restart",
            route = route_id,
            vehicle = vehicle,
            group = group,
            generation = current.generation,
        }))
        wait_for(function() return projected_vehicle(vehicle) end, function(entity)
            shown_form = nil
            entity:on_rightclick(player)
            assert(shown_form and inventory:get_stack("main", 1):equals(ItemStack(source_item)))
            if coal then
                core._checkpoint_fault_test.set_mode("before")
                submit_form(player, shown_form, "refuel")
                assert(inventory:get_stack("main", 1):equals(ItemStack(source_item)))
                assert(railway.get_vehicle(vehicle).fuel == 0)
                core._checkpoint_fault_test.set_mode("after")
                submit_form(player, shown_form, "refuel")
                assert(inventory:get_stack("main", 1):is_empty())
                assert(railway.get_vehicle(vehicle).fuel == units)
                core._checkpoint_fault_test.set_mode("before")
                submit_form(player, shown_form, "recover")
                assert(inventory:get_stack("main", 1):is_empty())
                assert(railway.get_vehicle(vehicle).fuel == units)
                submit_form(player, shown_form, "recover")
                assert(inventory:get_stack("main", 1):equals(ItemStack(source_item)))
                assert(railway.get_vehicle(vehicle).fuel == 0)
            end
            core._checkpoint_fault_test.set_mode("third")
            submit_form(player, shown_form, "refuel")
            local source = inventory:get_stack("main", 1)
            assert(source:equals(ItemStack(return_item)), "ambiguous refueling changed the written inventory")
            assert(railway.get_statistics().failure == "ambiguous_checkpoint")

            local diagnostic = core._checkpoint_fault_test.read(
                "railway_inventory_conflict:checkpoint_driver")
            local record = assert(core.parse_json(diagnostic))
            assert(record.operation == "refuel" and record.vehicle == vehicle
                and record.generation == current.generation)
            assert(record.fuel_before.units == 0 and record.fuel_before.credit == 0)
            assert(record.fuel_after.units == units and record.fuel_after.credit == 0)
            assert(#record.slots == 1)
            assert(record.slots[1].before == source_item and record.slots[1].after == return_item)

            storage:set_string(state_key, core.write_json({
                phase = "restart", route = route_id, vehicle = vehicle, group = group,
                generation = current.generation, diagnostic = diagnostic,
            }))
            log("FIRST PASS write_before=rolled_back write_after=accepted refuel_inventory=quarantined")
            core.request_shutdown("restart ambiguous locomotive refuel", false, 0)
        end)
        end)
    end)
    end)
end

local function restarted(player, saved)
    assert(railway.get_statistics().failure == "ambiguous_checkpoint")
    local diagnostic = core._checkpoint_fault_test.read(
        "railway_inventory_conflict:checkpoint_driver")
    assert(diagnostic == saved.diagnostic, "player inventory conflict record changed on restart")
    local record = assert(core.parse_json(diagnostic))
    assert(record.operation == "refuel" and record.vehicle == saved.vehicle)
    assert(record.fuel_before.units == 0 and record.fuel_after.units == units)
    local route, route_reason = railway.get_route(saved.route)
    assert(not route and route_reason == "ambiguous_checkpoint", tostring(route_reason))
    local job, job_reason = railway.request_route(track_positions[1], track_positions[#track_positions],
        {player = player})
    assert(not job and job_reason == "ambiguous_checkpoint", tostring(job_reason))
    local changed, reason = railway.change_fuel(saved.vehicle, 1, {
        player = player, generation = saved.generation,
    })
    assert(changed == 0 and reason == "ambiguous_checkpoint",
        "restarted railway accepted a mutation after an indeterminate checkpoint")
    log("RESTART PASS valid_third_state_quarantined")
    core.request_shutdown("checkpoint restart test complete", false, 0)
end

core.register_on_joinplayer(function(player)
    if player:get_player_name() ~= "checkpoint_driver" then return end
    local state = storage:get_string(state_key)
    if state == "" then
        core.after(.25, function() first_boot(player) end)
    else
        local saved = assert(core.parse_json(state))
        assert(saved.phase == "restart")
        core.after(.25, function() restarted(player, saved) end)
    end
end)

core.register_on_mods_loaded(function()
    core.log("action", "CHECKPOINT FIXTURE READY")
end)
