return function(api, env, codec)
    local S = core.get_translator("luantorio")
    local exchange = luantorio.railway_player_inventory
    local sessions, hints = {}, {}
    local serial = 0

    local function read(inv, size)
        local slots = {}
        for i = 1, size do slots[i] = codec.encode(inv:get_stack("cargo", i)) end
        return slots
    end

    local function sync(session, slots)
        local stacks = codec.decode(slots, session.size)
        session.inv:set_list("cargo", stacks)
        return codec.same(read(session.inv, session.size), slots)
    end

    local function close(session, notify)
        sessions[session.name], hints[session.name] = nil, nil
        if notify then core.close_formspec(session.name, session.form) end
        core.remove_detached_inventory(session.id)
    end

    local function context(session, player)
        return {player = player, generation = session.generation, vehicle = session.vehicle, route = session.route}
    end

    local function current(session, player)
        if not core.is_player(player) or sessions[session.name] ~= session or session.closed
                or session.name ~= player:get_player_name() or exchange.is_busy(session.name) then return nil end
        if env.projection(session.consist, session.vehicle) ~= session.parent then return nil end
        local v, g = env.lookup(session.vehicle)
        if not v or g.id ~= session.consist or g.generation ~= session.generation or not env.stationary(g) then
            return nil
        end
        return v, g
    end

    local function guarded(session, player)
        local v = current(session, player)
        if v and api.check_vehicle_access(v.id, context(session, player), 5, true)
                and current(session, player) == v then return v end
    end

    -- The allow callbacks are previews. Luanti calls both directions' allow
    -- callbacks on swaps, and invokes its post callbacks on the final state.
    local function admit(session, inv, player, action)
        local v = guarded(session, player)
        if not v or inv:get_size("cargo") ~= session.size then return false end
        local before = read(inv, session.size)
        if not codec.same(v.cargo, before) then
            session.pending = nil
            sync(session, v.cargo)
            return false
        end
        session.pending = {cargo = before, lists = player:get_inventory():get_lists(), action = action}
        return true
    end

    local function changes_since(inv, before)
        local changes = {}
        local observed = inv:get_lists()
        for list, stacks in pairs(before) do
            local after = observed[list]
            if not after or #after ~= #stacks then return changes, false end
            for index, stack in ipairs(stacks) do
                if not after[index]:equals(stack) then
                    changes[#changes + 1] = {list = list, index = index, before = stack, after = after[index]}
                end
            end
            observed[list] = nil
        end
        return changes, next(observed) == nil
    end

    local function balanced(before, after, change)
        local counts = {}
        local function add(stack, sign)
            if stack:is_empty() then return end
            local count = stack:get_count()
            stack:set_count(1)
            local key = codec.encode(stack)
            counts[key] = (counts[key] or 0) + sign * count
        end
        for _, stack in ipairs(before) do add(stack, 1) end
        for _, stack in ipairs(after) do add(stack, -1) end
        if change then
            add(ItemStack(change.before), 1)
            add(ItemStack(change.after), -1)
        end
        for _, amount in pairs(counts) do
            if amount ~= 0 then return false end
        end
        return true
    end

    local function committed(session, inv, player)
        local after = read(inv, session.size)
        local pending = session.pending
        if not pending and session.completed and codec.same(after, session.completed) then
            return -- second post callback for the same native swap
        end
        session.pending, hints[session.name] = nil, nil
        local player_inv = player:get_inventory()
        local changes, same_lists = changes_since(player_inv, pending and pending.lists or {})
        local info = context(session, player)
        local before = pending and codec.decode(pending.cargo, session.size)
        local stacks = codec.decode(after, session.size)
        local expected_changes = pending and pending.action == "move" and 0 or 1
        local known = before and stacks and same_lists and #changes == expected_changes
            and balanced(before, stacks, changes[1])
        local function hold(reason)
            session.closed = true
            exchange.quarantine(session.name, info, "native_cargo", changes, reason,
                {before = pending and pending.cargo, after = after}, env.hold)
        end
        if not known then hold("unverified_native_transfer"); return end
        local function checkpoint()
            local v = guarded(session, player)
            if not v or not codec.same(v.cargo, pending.cargo) then return nil, "inventory_changed" end
            return env.replace(v, after)
        end
        local ran, ok, reason = pcall(checkpoint)
        if not ran or reason == "ambiguous_checkpoint" then hold(reason or ok); return end
        if ok then session.completed = after; return end
        local restored, verified = pcall(function()
            return exchange.restore(player_inv, changes) and sync(session, pending.cargo)
        end)
        if not restored or not verified then hold(reason); return end
        session.completed = pending.cargo
        core.chat_send_player(session.name, S("Minecart inventory transfer could not be saved"))
    end

    -- The engine previews the player destination immediately before
    -- allow_take. This also keeps direct world drops out of the detached UI.
    core.register_allow_player_inventory_action(function(player, action, _, info)
        local name = player:get_player_name()
        if not sessions[name] then return end
        hints[name] = nil
        if action ~= "put" or info.listname ~= "main" then return end
        local hint = {stack = ItemStack(info.stack)}
        hints[name] = hint
        core.after(0, function()
            if hints[name] == hint then hints[name] = nil end
        end)
    end)

    function api.open_cargo_inventory(id, info)
        local player = info.player
        local v, g = api.check_vehicle_access(id, info, 5, true)
        if not v then return nil, g end
        local size = env.slots(v)
        if not size then return nil, "no_inventory" end
        local name = player:get_player_name()
        if exchange.is_busy(name) then return nil, "inventory_conflict" end
        local parent = env.projection(g.id, id)
        if not parent then return nil, "stale_generation" end
        if sessions[name] then close(sessions[name], true) end
        serial = serial + 1
        local session = {name = name, id = "luantorio_cargo_" .. serial, vehicle = id, size = size,
            generation = g.generation, consist = g.id, parent = parent, route = g.route}
        session.form = "luantorio:minecart_" .. serial
        local inv = core.create_detached_inventory(session.id, {
            allow_move = function(ref, from, _, to, _, count, actor)
                if from == "cargo" and to == "cargo" and admit(session, ref, actor, "move") then return count end
                return 0
            end,
            allow_put = function(ref, list, _, stack, actor)
                if list == "cargo" and stack:is_known() and admit(session, ref, actor, "put") then
                    return math.min(stack:get_count(), stack:get_stack_max())
                end
                return 0
            end,
            allow_take = function(ref, list, _, stack, actor)
                local hint = hints[session.name]
                if hint and core.is_player(actor) and actor:get_player_name() == session.name then
                    hints[session.name] = nil
                    if list == "cargo" and hint.stack:equals(stack) and admit(session, ref, actor, "take") then
                        return stack:get_count()
                    end
                end
                return 0
            end,
            on_move = function(ref, _, _, _, _, _, actor) committed(session, ref, actor) end,
            on_put = function(ref, _, _, _, actor) committed(session, ref, actor) end,
            on_take = function(ref, _, _, _, actor) committed(session, ref, actor) end,
        }, name)
        if not inv then return nil, "inventory_unavailable" end
        session.inv = inv
        inv:set_size("cargo", size)
        local actual = env.lookup(id)
        if not sync(session, actual.cargo) then
            core.remove_detached_inventory(session.id)
            return nil, "inventory_unavailable"
        end
        session.completed = actual.cargo
        sessions[name] = session
        local rows = math.ceil(size / 8)
        local form = ("formspec_version[4]size[10.5,%g]label[.4,.4;%s]" ..
            "list[detached:%s;cargo;.4,.8;8,%d;]list[current_player;main;.4,%g;8,4;]" ..
            "listring[detached:%s;cargo]listring[current_player;main]" ..
            "button[7.85,.13;2.21,.55;retrieve;%s]"):format(rows * 1.25 + 6.15,
                core.formspec_escape(ItemStack(v.type):get_description()), session.id, rows, rows * 1.25 + 1.03,
                session.id, core.formspec_escape(S("Retrieve")))
        -- Let the engine publish the detached list before showing its form.
        core.after(0, function()
            if current(session, player) then core.show_formspec(name, session.form, form) end
        end)
        return true
    end

    core.register_on_player_receive_fields(function(player, formname, fields)
        local session = sessions[player:get_player_name()]
        if not session or session.form ~= formname then return end
        if fields.quit then
            close(session, false)
        elseif fields.retrieve then
            local v = current(session, player)
            if not v then return true end
            local info = context(session, player)
            local copy, g = api.check_vehicle_access(v.id, info, 5, true)
            if not copy then return true end
            local ok, reason = luantorio.locomotive.retrieve(player, info, copy, g)
            if ok then
                close(session, true)
            else
                local message = reason == "vehicle_in_use" and S("Retrieve only an isolated, empty minecart")
                    or luantorio.locomotive.reason_text(reason)
                core.chat_send_player(session.name, message)
            end
        end
        return true
    end)

    core.register_on_leaveplayer(function(player)
        local session = sessions[player:get_player_name()]
        if session then close(session, false) end
    end)

    return {
        step = function()
            for name, session in pairs(sessions) do
                local player = core.get_player_by_name(name)
                local v = current(session, player)
                if not v or not player:get_pos() or vector.distance(player:get_pos(), session.parent:get_pos()) > 5 then
                    close(session, player ~= nil)
                elseif not codec.same(v.cargo, session.completed) then
                    if sync(session, v.cargo) then session.completed = v.cargo end
                end
            end
        end,
        invalidate = function(group)
            for _, session in pairs(sessions) do
                if session.consist == group then session.closed = true end
            end
        end,
    }
end
