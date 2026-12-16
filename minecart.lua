local S = core.get_translator("luantorio")
local railway, exchange = luantorio.railway, luantorio.railway_player_inventory
local minecarts, profiles, wrench_views, wrench_selection = {}, {}, {}, {}
luantorio.minecarts = minecarts

local function tell(player, message)
    core.chat_send_player(player:get_player_name(), message)
end

local function reject(player, reason)
    tell(player, luantorio.locomotive.reason_text(reason))
end

local function context(player, id, generation)
    return {player = player, vehicle = id, generation = generation}
end

local function place(stock, stack, player, pointed, anchor, generation)
    if not core.is_player(player) or player:get_hp() <= 0 then return end
    local name = player:get_player_name()
    if core.get_player_by_name(name) ~= player or not core.check_player_privs(name, "interact") then return end
    if stack:get_name() ~= stock or stack:get_count() ~= 1 or not luantorio.storage.is_plain_stack(stack)
            or not player:get_wielded_item():equals(stack) then
        tell(player, S("The held minecart changed"))
        return
    end
    local info = context(player, anchor, generation)
    local route_id, target, placement, ending
    local rail = pointed and pointed.type == "node" and pointed.under
    if anchor then
        local ends, group = railway.get_vehicle_couplers(anchor, info)
        if not ends then reject(player, group); return end
        local front, rear = ends.front, ends.rear
        if front.boundary and rear.boundary then reject(player, "incompatible_ends"); return end
        local eye = vector.offset(player:get_pos(), 0, player:get_properties().eye_height, 0)
        ending = "rear"
        if rear.boundary or (not front.boundary
                and vector.distance(eye, front.position) < vector.distance(eye, rear.position)) then
            ending = "front"
        end
        route_id = group.route
        info.placement = {coupler = ending}
    else
        placement, target = luantorio.locomotive.track_placement(player, rail)
        if not placement then reject(player, target); return end
        info.placement = placement
    end
    info.route = route_id
    local changes = {{list = player:get_wield_list(), index = player:get_wield_index(),
        before = ItemStack(stack), after = ItemStack("")}}
    local ok, reason = exchange.commit(player, player:get_inventory(), changes, info, "minecart_placement", function()
        if anchor then
            local ends, denied = railway.get_vehicle_couplers(anchor, info)
            if not ends then return nil, denied end
            return railway.create_coupled_vehicle(stock, anchor, ending, info)
        end
        local live = player:get_pos()
        if not live or vector.distance(live, rail) > 5 then return nil, "too_far" end
        local current = railway.get_track(rail)
        if not current or current.name ~= target.name or current.version ~= target.version
                or current.param2 ~= target.param2 then return nil, "track_changed" end
        return railway.create_vehicle(stock, placement, info)
    end)
    if not ok then reject(player, reason) end
end

local wrench_serial = 0
local function show_wrench(player, id, generation)
    local ends, reason = railway.get_vehicle_couplers(id, context(player, id, generation))
    if not ends then reject(player, reason); return end
    wrench_serial = wrench_serial + 1
    local form = "luantorio:couplers_" .. wrench_serial
    wrench_views[player:get_player_name()] = {id = id, generation = generation, form = form}
    local function label(endname, connected)
        if endname == "front" then return connected and S("Uncouple front") or S("Select front coupler") end
        return connected and S("Uncouple rear") or S("Select rear coupler")
    end
    core.show_formspec(player:get_player_name(), form,
        ("formspec_version[4]size[8,1.3]button_exit[.25,.25;3.65,.8;front;%s]" ..
        "button_exit[4.1,.25;3.65,.8;rear;%s]"):format(core.formspec_escape(label("front", ends.front.boundary)),
            core.formspec_escape(label("rear", ends.rear.boundary))))
end

function minecarts.use_projection(player, id, generation)
    if not core.is_player(player) then return false end
    local stack = player:get_wielded_item()
    local item = stack:get_name()
    if profiles[item] then
        place(item, stack, player, nil, id, generation)
    elseif item == "luantorio:wrench" then
        show_wrench(player, id, generation)
    else
        return false
    end
    return true
end

core.register_on_player_receive_fields(function(player, formname, fields)
    local name = player:get_player_name()
    local view = wrench_views[name]
    if not view or view.form ~= formname then return end
    wrench_views[name] = nil
    local ending = fields.front and "front" or fields.rear and "rear"
    if not ending or player:get_wielded_item():get_name() ~= "luantorio:wrench" then return true end
    local info = context(player, view.id, view.generation)
    local ends, group = railway.get_vehicle_couplers(view.id, info)
    if not ends then reject(player, group); return true end
    local boundary = ends[ending].boundary
    if boundary then
        local ok, reason = railway.uncouple(group.id, boundary, info)
        if not ok then reject(player, reason) end
        wrench_selection[name] = nil
        return true
    end
    local first = wrench_selection[name]
    wrench_selection[name] = nil
    if first and first.id ~= view.id and core.get_us_time() < first.expires then
        local current, reason = railway.get_vehicle_couplers(first.id, context(player, first.id, first.generation))
        if not current then reject(player, reason); return true end
        local ok
        ok, reason = railway.couple(first.id, first.ending, view.id, ending, {
            player = player, generation = first.generation, other_generation = view.generation,
        })
        if not ok then reject(player, reason) end
    else
        wrench_selection[name] = {id = view.id, generation = view.generation, ending = ending,
            expires = core.get_us_time() + 60 * 1000000}
        tell(player, S("Coupler selected. Select a facing coupler on the other vehicle"))
    end
    return true
end)

core.register_on_leaveplayer(function(player)
    local name = player:get_player_name()
    wrench_views[name], wrench_selection[name] = nil, nil
end)

local function register(tier, description, slots)
    local id = "luantorio:minecart_t" .. tier
    local media = "luantorio_minecart_t" .. tier
    assert(railway.register_vehicle({
        id = id, version = 1, role = "wagon",
        geometry = {
            body_length = .90, body_width = .72, body_height = .50,
            axle_spacing = .80, body_offset_y = .38, preferred_pitch = 1.95, endpoint_reserve = .55,
            front_coupler = {x = 0, y = -.127, z = .445},
            rear_coupler = {x = 0, y = -.127, z = -.445},
            rail_surface = true, wheel_offset_y = .245,
            wheel_box = {-.36, -.10, -.10, .36, .10, .10},
        },
        cargo = {mode = "inventory", slots = slots},
        visuals = {mesh = media .. ".obj", texture = media .. ".png", integrated_wheels = true},
    }))
    profiles[id] = true
    core.register_craftitem(id, {
        description = description, inventory_image = media .. "_item.png", stack_max = 1,
        on_place = function(stack, player, pointed) place(id, stack, player, pointed) end,
    })
    assert(railway.register_vehicle_interaction(id, function(player, vehicle, generation)
        local ok, reason = railway.open_cargo_inventory(vehicle, context(player, vehicle, generation))
        if not ok then reject(player, reason) end
    end))
end

register(1, S("Minecart T1"), 8)
register(2, S("Minecart T2"), 16)
