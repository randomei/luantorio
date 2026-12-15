local S = core.get_translator("luantorio")
local energy, chargeable = luantorio.energy, luantorio.chargeable
local machine = luantorio.machine_ui
local escape = core.formspec_escape
local name = "luantorio:charging_station"
local active = name .. "_active"
local title = S("LV Charging Station")
local capacity, rate = 2000, 400
local ui
local epoch, confirmation = 0, 0
local recent = {}

local function is_station(node)
    return node and (node.name == name or node.name == active)
end

local function accessible(pos, player)
    if not core.is_player(player) or not is_station(core.get_node_or_nil(pos)) then return false end
    local origin = player:get_pos()
    local user = player:get_player_name()
    return origin and vector.distance(origin, pos) <= 6 and core.check_player_privs(user, "interact")
        and not core.is_protected(pos, user)
end

local function visual(pos, working)
    local node = core.get_node_or_nil(pos)
    if not is_station(node) then return end
    local variant = working and active or name
    if node.name ~= variant then core.swap_node(pos, {name = variant, param2 = node.param2}) end
end

local function stored(meta)
    return math.max(0, math.min(capacity, meta:get_int("energy")))
end

local function ready(meta, info)
    return meta:get_int("enabled") == 1 and stored(meta) > 0 and info and info.free > 0
end

local function wake(pos)
    local meta = core.get_meta(pos)
    local info = chargeable.inspect(meta:get_inventory():get_stack("tool", 1))
    local timer = core.get_node_timer(pos)
    if ready(meta, info) then
        if not timer:is_started() then timer:start(1) end
    else
        timer:stop()
        recent[core.hash_node_position(pos)] = nil
        visual(pos, false)
    end
    ui.refresh(pos)
end

local function charge_step(pos)
    if not is_station(core.get_node_or_nil(pos)) then return false end
    local meta = core.get_meta(pos)
    local inv = meta:get_inventory()
    local stack = inv:get_stack("tool", 1)
    local current = stored(meta)
    local accepted = 0
    if ready(meta, chargeable.inspect(stack)) then
        local amount, updated = chargeable.insert(stack, math.min(current, rate))
        if amount > 0 and inv:get_stack("tool", 1):equals(stack) and meta:get_int("energy") == current then
            local ok, err = pcall(function()
                meta:set_int("energy", current - amount)
                assert(meta:get_int("energy") == current - amount, "Charging Station buffer write failed")
                inv:set_stack("tool", 1, updated)
                assert(inv:get_stack("tool", 1):equals(updated), "Charging Station tool write failed")
            end)
            if ok then
                accepted = amount
            else
                if inv:get_stack("tool", 1):equals(updated) then
                    local restored, detail = pcall(inv.set_stack, inv, "tool", 1, stack)
                    if not restored or not inv:get_stack("tool", 1):equals(stack) then
                        -- If the charged item is still present, keep the matching debit.
                        core.log("error", "[Luantorio] Charging Station tool rollback failed: " .. tostring(detail))
                    end
                end
                if not inv:get_stack("tool", 1):equals(updated) and meta:get_int("energy") == current - amount then
                    local restored, detail = pcall(meta.set_int, meta, "energy", current)
                    if not restored or meta:get_int("energy") ~= current then
                        core.log("error", "[Luantorio] Charging Station buffer rollback failed: " .. tostring(detail))
                    end
                end
                core.log("error", "[Luantorio] Charging Station transaction failed: " .. tostring(err))
            end
        end
    end
    local info = chargeable.inspect(inv:get_stack("tool", 1))
    local continuing = ready(meta, info) or (accepted > 0 and info and info.free > 0) or false
    local key = core.hash_node_position(pos)
    recent[key] = continuing and accepted > 0 and {rate = accepted, time = core.get_us_time()} or nil
    visual(pos, continuing and accepted > 0)
    ui.refresh(pos)
    return continuing
end

local function view(pos)
    local meta = core.get_meta(pos)
    local stack = meta:get_inventory():get_stack("tool", 1)
    local info = chargeable.inspect(stack)
    local charged = recent[core.hash_node_position(pos)]
    local actual = charged and core.get_us_time() - charged.time < 1750000 and charged.rate or 0
    local buffer, enabled = stored(meta), meta:get_int("enabled") == 1
    local status
    if not enabled then status = S("Disabled")
    elseif stack:is_empty() then status = S("Waiting for tool")
    elseif not info then status = S("Unsupported item")
    elseif info.free == 0 then status = S("Fully charged")
    elseif buffer == 0 then status = S("No energy")
    else status = S("Charging") end
    local grid = energy.get_grid(pos)
    return {stack = stack, info = info, energy = buffer, enabled = enabled, actual = actual,
        status = status, connected = grid and not grid.blocked and grid.members and #grid.members > 1}
end

local function render(pos, data, _, viewer)
    local label = machine.label
    local location = ("nodemeta:%d,%d,%d"):format(pos.x, pos.y, pos.z)
    local parts = {
        "formspec_version[8]size[11.55,10.48]",
        "box[0.35,0.88;5.20,2.75;#27231DE8]box[5.72,0.88;5.48,2.75;#211E1BE8]",
        label(0.38, 0.43, title),
        label(5.96, 0.43, data.status),
        label(0.59, 1.20, data.connected and S("LV Connected") or S("LV Disconnected")),
        label(0.59, 1.69, S("Energy Buffer")),
        machine.bar(0.59, 1.97, 4.46, math.floor(100 * data.energy / capacity), "luantorio_generator_bar_energy.png"),
        label(0.59, 2.41, S("@1 / @2 FE", data.energy, capacity)),
        label(0.59, 3.12, S("Charge rate: @1 / @2 FE/s", data.actual, rate)),
        label(5.96, 1.20, S("Tool")),
        ("list[%s;tool;5.96,1.62;1,1;]listring[%s;tool]"):format(location, location),
        "list[current_player;main;0.78,5.50;8,4;]listring[current_player;main]",
        label(0.78, 5.17, S("Player inventory")),
        "button[0.35,3.93;3.15,0.70;toggle;" .. escape(data.enabled and S("Disable") or S("Enable")) .. "]",
    }
    if data.info then
        local info = data.info
        local pct = math.floor(info.energy * 100 / info.capacity)
        local seconds = math.ceil(info.free / math.min(rate, info.max_input))
        local description = data.stack:get_definition().description
        parts[#parts + 1] = label(7.19, 1.75, description)
        parts[#parts + 1] = label(7.19, 2.21, S("@1 / @2 FE (@3%)", info.energy, info.capacity, pct))
        parts[#parts + 1] = label(5.96, 3.12, S("Time at full power: @1 s", seconds))
    end
    if viewer.discharge and viewer.discharge.energy == data.energy and data.stack:is_empty() then
        parts[#parts + 1] = ("button[5.72,3.93;5.48,0.70;confirm_%d;%s]"):format(
            viewer.discharge.token, escape(S("Discard @1 FE", data.energy)))
    elseif data.energy > 0 and data.stack:is_empty() then
        parts[#parts + 1] = "button[5.72,3.93;5.48,0.70;discharge;" .. escape(S("Discharge buffer")) .. "]"
    end
    if viewer.message then parts[#parts + 1] = label(0.39, 4.89, viewer.message) end
    return table.concat(parts)
end

ui = machine.register({
    form_prefix = "luantorio:charging_station_", recipes = {}, render = render, view = view,
    identity = function(pos)
        if is_station(core.get_node_or_nil(pos)) then return core.get_meta(pos):get_string("charging_station_id") end
    end,
    can_use = accessible,
    action = function(pos, _, fields, viewer)
        local meta = core.get_meta(pos)
        local empty = meta:get_inventory():is_empty("tool")
        local pending = viewer.discharge
        if fields.toggle and not fields.discharge then
            viewer.discharge = nil
            meta:set_int("enabled", 1 - meta:get_int("enabled"))
            wake(pos)
            return "refresh"
        end
        if fields.discharge and not fields.toggle and empty and stored(meta) > 0 then
            confirmation = confirmation + 1
            viewer.discharge = {token = confirmation, energy = stored(meta)}
        elseif pending and fields["confirm_" .. pending.token] and not fields.toggle and not fields.discharge then
            viewer.discharge = nil
            if empty and stored(meta) == pending.energy then
                meta:set_int("energy", 0)
                viewer.message = S("Buffer discharged")
                wake(pos)
            else
                viewer.message = S("Buffer changed. Confirm again.")
            end
        end
        return "refresh"
    end,
})

local endpoint = {
    role = "consumer", tier = 1, capacity = capacity, max_input = rate, max_output = 0,
    on_energy_received = wake,
}
energy.register_node(name, endpoint)
energy.register_node(active, endpoint)

local case = "luantorio_charging_station_case.png"
local definition = {
    description = title, paramtype2 = "facedir",
    groups = {cracky = 2, luantorio_energy_lv = 1, not_in_creative_inventory = 1},
    tiles = {"luantorio_charging_station_top.png", case, case, case, case, "luantorio_charging_station_front.png"},
    on_construct = function(pos)
        local meta = core.get_meta(pos)
        meta:get_inventory():set_size("tool", 1)
        meta:set_int("enabled", 1)
        epoch = epoch + 1
        meta:set_string("charging_station_id", core.get_us_time() .. "_" .. epoch)
        meta:set_string("infotext", title)
    end,
    after_place_node = function(pos) energy.on_node_placed(pos) end,
    after_dig_node = function(pos, _, oldmeta) energy.on_node_removed(pos, oldmeta) end,
    on_destruct = function(pos)
        recent[core.hash_node_position(pos)] = nil
        ui.close(pos)
    end,
    on_rightclick = function(pos, _, player, stack)
        if accessible(pos, player) then ui.open(pos, player) end
        return stack
    end,
    allow_metadata_inventory_put = function(pos, list, index, stack, player)
        return list == "tool" and index == 1 and ui.can_use(pos, player) and chargeable.inspect(stack) and 1 or 0
    end,
    allow_metadata_inventory_take = function(pos, list, index, stack, player)
        return list == "tool" and index == 1 and ui.can_use(pos, player) and stack:get_count() or 0
    end,
    allow_metadata_inventory_move = function() return 0 end,
    on_metadata_inventory_put = wake,
    on_metadata_inventory_take = wake,
    can_dig = function(pos, player)
        if not accessible(pos, player) then return false end
        local meta = core.get_meta(pos)
        return meta:get_inventory():is_empty("tool") and meta:get_int("energy") == 0
    end,
    on_timer = charge_step,
}
core.register_node(name, definition)
local lit = table.copy(definition)
lit.tiles[6] = "luantorio_charging_station_front_active.png"
lit.groups.not_in_creative_inventory = 1
lit.drop = name
core.register_node(active, lit)

core.register_lbm({
    name = "luantorio:wake_charging_station",
    nodenames = {name, active}, run_at_every_load = true,
    action = wake,
})
