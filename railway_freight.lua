-- Buffers and wagon cargo belong to the same railway checkpoint.
return function(api, env, codec)
    local S = core.get_translator("luantorio")
    local storage, conveyor = luantorio.storage, luantorio.conveyor
    local mod_storage, loading = core.get_mod_storage(), luantorio.maploading
    local hash, read = core.hash_node_position, env.routes.read
    local nodes = {
        ["luantorio:minecart_loader"] = "load",
        ["luantorio:minecart_unloader"] = "unload",
    }
    local modes = {any = true, selected = true, disabled = true}
    local size, rate, tolerance = 4, 16, .55
    local records, positions, conflicts = env.records, {}, {}
    local active, queue, head, tail = {}, {}, 1, 0
    local visits, candidates = {}, {}
    local service = {}

    local function rear(d)
        return vector.add(d.pos, core.facedir_to_dir(d.param2))
    end

    local function front(d)
        return vector.subtract(d.pos, core.facedir_to_dir(d.param2))
    end

    local function index(d, delta)
        local key = hash(d.pos)
        local count = (positions[key] or 0) + delta
        positions[key] = count > 0 and count or nil
    end

    local function at(pos, node)
        if not node or not nodes[node.name] then return end
        local d = records[core.get_meta(pos):get_string("railway_freight_id")]
        if d and d.node == node.name and d.param2 == node.param2 and vector.equals(pos, d.pos) then return d end
    end

    local function conflict_key(d)
        return "railway_freight_conflict:" .. d.id
    end

    local function available(d)
        return not env.failure() and not conflicts[d.id] and not env.player_inventory.is_busy(d.owner)
    end

    local function authorized(d, pos)
        return env.authorized(pos, d.owner, not core.get_player_by_name(d.owner))
    end

    local function live(d)
        return available(d) and at(d.pos, read(d.pos)) == d and authorized(d, d.pos)
    end

    local function activate(d)
        if active[d.id] then return end
        tail = tail + 1
        queue[tail], active[d.id] = d, true
    end

    local function selected(d, item)
        return d.mode == "any" or (d.mode == "selected" and d.filter == item)
    end

    local function replace(d, slots)
        local before = d.slots
        d.slots = slots
        local ok, reason = env.commit()
        if not ok then d.slots = before end
        return ok, reason
    end

    local function hold(d, pos, before, after, detail, operation, peer)
        conflicts[d.id] = true
        local evidence = core.write_json({device = d.id, pos = d.pos, owner = d.owner, peer = pos,
            before = before, after = after, operation = operation, detail = detail, external = peer})
        local ok, result = pcall(mod_storage.set_string, mod_storage, conflict_key(d), evidence)
        core.log("error", "[Luantorio] Freight exchange needs reconciliation: " .. evidence
            .. ((ok and result ~= false) and "" or " (conflict record write failed)"))
    end

    local function belt_peer(d, pos, node, role)
        if not live(d) or d.mode == "disabled" or not pos or not vector.equals(pos, rear(d)) then return end
        local peer = read(pos)
        return peer and conveyor.is_conveyor(peer.name) and authorized(d, pos)
            and conveyor.get_neighbor_role(pos, d.pos) == role and at(d.pos, node) == d
    end

    local function belt_deliver(pos, node, item, count, source)
        local d = at(pos, node)
        if not d or not core.registered_items[item] or not selected(d, item)
                or not belt_peer(d, source, node, "conveyor_in") then return count end
        local before = d.slots
        local after, amount = codec.insert_plain(before, item, count)
        if amount == 0 then return count end
        local ok, reason = replace(d, after)
        if reason == "ambiguous_checkpoint" then
            hold(d, source, before, after, reason, "conveyor_delivery", {item = item, count = amount})
        end
        return ok and count - amount or count
    end

    local function belt_pull(pos, node, limit, target)
        local d = at(pos, node)
        if not d or not belt_peer(d, target, node, "conveyor_out") then return nil, 0 end
        local counts, names = codec.counts(d.slots, true)
        for _, item in ipairs(names) do
            if selected(d, item) then
                local before = d.slots
                local after, amount = codec.extract_plain(before, item, math.min(limit, counts[item]))
                local ok, reason = replace(d, after)
                if reason == "ambiguous_checkpoint" then
                    hold(d, target, before, after, reason, "conveyor_pull", {item = item, count = amount})
                end
                if ok then return item, amount end
                break
            end
        end
        return nil, 0
    end

    local function container_plan(d, pos)
        local before, after, plan, denied = d.slots
        local function guard(member) return authorized(d, member) end
        if nodes[d.node] == "load" then
            plan, denied = storage.prepare_container_transfer(pos, nil, function(item, count)
                if not selected(d, item) then return 0 end
                local amount
                after, amount = codec.insert_plain(before, item, math.min(count, 4))
                return amount
            end, guard)
        else
            local counts, names = codec.counts(before, true)
            for _, item in ipairs(names) do
                if selected(d, item) then
                    plan, denied = storage.prepare_container_transfer(pos, item, function(_, space)
                        return math.min(space, counts[item], 4)
                    end, guard)
                    if denied then break end
                    if plan then
                        after = codec.extract_plain(before, item, plan.amount)
                        break
                    end
                end
            end
        end
        return plan, after, denied
    end

    local function container_exchange(d)
        if d.mode == "disabled" or not live(d) then return end
        local pos = rear(d)
        local node = read(pos)
        if not node or not (storage.is_cache(node.name) or node.name == "luantorio:strongbox")
                or not authorized(d, pos) then return end
        local before = d.slots
        local plan, after = container_plan(d, pos)
        if not plan or not live(d) or d.slots ~= before or not plan.matches("before") then return end
        local ran, written = pcall(plan.write, "after", "before")
        if not ran or not written then
            if not plan.matches("before") then
                hold(d, pos, before, after, "container_write_unverified", "container", plan.changes)
            end
            return
        end
        local ok, reason = replace(d, after)
        if ok then return end
        if reason ~= "ambiguous_checkpoint" then
            local restored, verified = pcall(plan.write, "before", "after")
            if restored and verified then return end
        end
        hold(d, pos, before, after, reason, "container", plan.changes)
    end

    -- Propose a plain transfer without touching either authoritative list.
    local function plan_cargo(d, v, limit)
        local loading_cart = nodes[d.node] == "load"
        local source = loading_cart and d.slots or v.cargo
        local dest = loading_cart and v.cargo or d.slots
        local counts, names, special = codec.counts(source, true)
        local moved, matched, updated_dest, updated_source = 0, false, dest, source
        for _, item in ipairs(names) do
            if selected(d, item) then
                matched = true
                local amount
                updated_dest, amount = codec.insert_plain(updated_dest, item, math.min(counts[item], limit - moved))
                if amount > 0 then
                    updated_source = codec.extract_plain(updated_source, item, amount)
                    moved = moved + amount
                    if moved == limit then break end
                end
            end
        end
        if moved > 0 then
            if loading_cart then return moved, updated_source, updated_dest end
            return moved, updated_dest, updated_source
        end
        if matched then return 0, loading_cart and "no_input" or "output_full" end
        if #names > 0 then return 0, "filter_mismatch" end
        return 0, special and "special_stack" or "no_input"
    end

    local function full(v)
        for _, stack in ipairs(codec.decode(v.cargo, #v.cargo)) do
            if stack:is_empty() or stack:get_count() ~= stack:get_stack_max() then return false end
        end
        return true
    end

    local neighbors = {vector.new(1, 0, 0), vector.new(-1, 0, 0), vector.new(0, 0, 1), vector.new(0, 0, -1)}

    -- Only probe a rear container when the wagon itself cannot move
    -- an item. Reuse positive answers until the next external interval.
    local function external(d, v, visit, now, read_near)
        local pos = rear(d)
        local node = read_near(pos)
        if not node or not (storage.is_cache(node.name) or node.name == "luantorio:strongbox") then return end
        if not authorized(d, pos) then visit.problem = "access_denied"; return end
        local probe = visit.entry.probe
        if probe and probe.device == d.id and probe.wagon == v.id and probe.revision == d.revision
                and now < probe.until_time then return true end
        local plan, after, denied = container_plan(d, pos)
        if denied == "unavailable_map" then visit.pending = denied; return end
        if denied then visit.problem = denied; return end
        if not plan then return end
        if not plan.matches("before") then visit.problem = "inventory_conflict"; return end
        local buffer = {slots = after, node = d.node, mode = d.mode, filter = d.filter}
        -- Draining even part of an incompatible stack can eventually
        -- free a slot. Loading requires legal capacity for this item.
        if nodes[d.node] == "unload" or plan_cargo(buffer, v, 1) > 0 then
            visit.entry.probe = {device = d.id, wagon = v.id, revision = d.revision, until_time = now + .25}
            return true
        end
    end

    function service.visit(g, route, entry, claim_guard, stage, now)
        if env.failure() or env.player_inventory.is_busy(g.owner) then return "failed", "inventory_conflict" end
        local cargo = entry.freight or {}
        local visit = {entry = entry, guard = claim_guard, route = route, owner = g.owner,
            previous = cargo.epoch == entry.epoch and cargo.credits or {}, credits = {}}
        local first_pair, blocked_pairs = #candidates + 1, {}
        local function read_near(pos)
            local node, reason = read(pos, entry.load_key)
            if not node then visit.pending = reason end
            return node
        end
        visit.offline = not core.get_player_by_name(g.owner)
        local function consider(pos, rail, i, gap, v)
            if not loading.valid_position(pos) or not positions[hash(pos)] then return end
            local node = read_near(pos)
            if not node then return end
            -- A removed device can still own an orphaned buffer in the
            -- checkpoint. A readable non-device node confirms its absence.
            if not nodes[node.name] then return end
            local d = at(pos, node)
            if not d then visit.problem = "stale_arrival"; return end
            local role = nodes[d.node]
            if d.owner ~= g.owner or not vector.equals(rail, front(d)) or d.mode == "disabled" then return end
            activate(d)
            if stage and role ~= stage then return end
            if role == "load" and full(v) or role == "unload" and codec.is_empty(v.cargo) then return end
            if not available(d) then visit.problem = "inventory_conflict"; return end
            if not authorized(d, pos) then visit.problem = "access_denied"; return end
            local valid, reason = env.routes.check(route, i, g.owner, nil, visit.offline)
            if not valid then visit.problem = reason or "stale_arrival"; return end
            local amount, blocked = plan_cargo(d, v, 1)
            if amount > 0 then
                entry.probe = nil
                candidates[#candidates + 1] = {device = d, wagon = v, visit = visit, rail = i, gap = gap}
                read_near(rear(d))
            elseif not stage then
                read_near(rear(d))
            elseif role == "load" or blocked == "output_full" then
                blocked_pairs[#blocked_pairs + 1] = {device = d, wagon = v}
            end
        end
        for _, v in ipairs(g.vehicles) do
            if env.cargo_slots(v) then
                local distance = g.distance + v.offset
                local first = env.coordinate_index(route, distance)
                for i = math.max(1, first - 1), math.min(#route.positions, first + 1) do
                    local gap = math.abs(route.distances[i] - distance)
                    if gap <= tolerance + 1e-8 then
                        local rail = route.positions[i]
                        for _, dir in ipairs(neighbors) do consider(vector.add(rail, dir), rail, i, gap, v) end
                    end
                end
            end
        end
        -- One viable pair keeps the whole phase open. Only scan rear
        -- networks when the phase would otherwise finish.
        if #candidates < first_pair and not visit.problem and not visit.pending then
            for _, pair in ipairs(blocked_pairs) do
                if external(pair.device, pair.wagon, visit, now, read_near) then
                    visit.external = true
                    break
                end
            end
        end
        if stage and (visit.problem or visit.pending) then
            for i = #candidates, first_pair, -1 do candidates[i] = nil end
            entry.freight = nil
            if visit.problem then return "failed", visit.problem end
            return "pending", visit.pending
        end
        if #candidates >= first_pair then
            visits[#visits + 1] = visit
            return "possible"
        end
        entry.freight = nil
        if visit.pending then return "pending", visit.pending end
        return visit.external and "interval" or "none"
    end

    local function transfer_cargo(now)
        table.sort(candidates, function(a, b)
            if a.gap ~= b.gap then return a.gap < b.gap end
            if a.wagon.id ~= b.wagon.id then return a.wagon.id < b.wagon.id end
            return a.device.id < b.device.id
        end)
        local used_devices, used_wagons, changes = {}, {}, {}
        for _, pair in ipairs(candidates) do
            local d, v, visit = pair.device, pair.wagon, pair.visit
            if not used_devices[d.id] and not used_wagons[v.id] then
                used_devices[d.id], used_wagons[v.id] = true, true
                local prior = visit.previous[d.id]
                local credit = prior and prior.wagon == v.id and prior.revision == d.revision and now - prior.last <= .25
                    and prior.fraction + (now - prior.last) * rate or 0
                local limit = math.floor(credit + 1e-8)
                local fraction = math.max(0, credit - limit)
                if limit > 0 then
                    local amount, buffer, wagon = plan_cargo(d, v, limit)
                    -- Revalidate the claim and live placement before including
                    -- the pair in the coordinated railway write.
                    if amount > 0 and visit.guard() and live(d)
                            and env.routes.check(visit.route, pair.rail, visit.owner, nil, visit.offline) then
                        changes[#changes + 1] = {device = d, vehicle = v, buffer = buffer, wagon = wagon,
                            old_buffer = d.slots, old_wagon = v.cargo}
                    else
                        visit.failed = true
                    end
                    if amount < limit then fraction = 0 end
                end
                visit.ready = visit.ready or limit > 0
                visit.credits[d.id] = {wagon = v.id, last = now, fraction = fraction, revision = d.revision}
            end
        end
        local ok, reason = true, nil
        if #changes > 0 then
            for _, change in ipairs(changes) do
                change.device.slots, change.vehicle.cargo = change.buffer, change.wagon
            end
            ok, reason = env.commit()
            if not ok then
                for _, change in ipairs(changes) do
                    change.device.slots, change.vehicle.cargo = change.old_buffer, change.old_wagon
                end
            end
        end
        for _, visit in ipairs(visits) do
            local entry = visit.entry
            local valid = ok and not visit.failed
            entry.cargo_availability = not valid and "failed" or visit.ready and "possible" or "interval"
            entry.freight_problem = not valid and (reason or "stale_arrival") or nil
            entry.freight = {credits = valid and visit.credits or {}, epoch = entry.epoch}
        end
        visits, candidates = {}, {}
    end

    local next_external = 0
    function service.step(now)
        if #visits > 0 then transfer_cargo(now) end
        if now < next_external then return end
        next_external = now + .25
        local started = core.get_us_time()
        for _ = 1, math.min(16, tail - head + 1) do
            if env.failure() then break end
            local d = queue[head]
            queue[head], head, active[d.id] = nil, head + 1, nil
            if at(d.pos, read(d.pos)) == d then
                container_exchange(d)
                activate(d)
            end
            if core.get_us_time() - started > 4000 then break end
        end
        if head > tail then head, tail = 1, 0 end
    end

    function service.restore()
        for id, d in pairs(records) do
            if type(id) ~= "string" or not id:match("^freight_%d+_%x+$") or type(d) ~= "table"
                    or d.id ~= id or not nodes[d.node] or not loading.valid_position(d.pos)
                    or type(d.owner) ~= "string" or d.owner == "" or type(d.param2) ~= "number"
                    or d.param2 % 1 ~= 0 or d.param2 < 0 or d.param2 > 3 or not modes[d.mode]
                    or type(d.filter) ~= "string" or (d.mode == "selected" and d.filter == "")
                    or type(d.revision) ~= "number" or d.revision % 1 ~= 0 or d.revision < 1
                    or not loading.valid_position(rear(d)) or not loading.valid_position(front(d))
                    or not codec.decode(d.slots, size) then return nil, "invalid_freight_store" end
            index(d, 1)
            conflicts[id] = mod_storage:get_string(conflict_key(d)) ~= "" or nil
        end
        return true
    end

    local function create(pos, node, player)
        local owner = env.actor({player = player})
        if env.failure() or not owner or not env.authorized(pos, owner, false) then return nil end
        local meta = core.get_meta(pos)
        if meta:get_string("railway_freight_id") ~= "" then return nil end
        local id = env.allocate("freight")
        if not id then return nil end
        local d = {id = id, owner = owner, pos = vector.copy(pos), node = node.name, param2 = node.param2,
            mode = "any", filter = "", revision = 1, slots = codec.empty(size)}
        if not loading.valid_position(rear(d)) or not loading.valid_position(front(d)) then return nil end
        records[id] = d
        local ok = env.commit()
        if not ok then records[id] = nil; return nil end
        meta:set_string("railway_freight_id", id)
        meta:mark_as_private("railway_freight_id")
        index(d, 1)
        activate(d)
        return true
    end

    local function delete_empty(d)
        if not available(d) or not codec.is_empty(d.slots) then return end
        records[d.id] = nil
        local ok = env.commit()
        if not ok then records[d.id] = d else index(d, -1) end
    end

    local function access(d, player, recovering)
        if not d or not available(d) or not env.actor({player = player}, d.owner)
                or player:get_hp() <= 0 or vector.distance(player:get_pos(), d.pos) > 6
                or not env.authorized(d.pos, d.owner, false) then return false end
        local node = read(d.pos)
        if not node then return false end
        return (at(d.pos, node) ~= d) == (recovering == true)
    end

    local function configure(d, player, mode, filter)
        if not access(d, player) or not modes[mode] or (filter ~= "" and not core.registered_items[filter])
                or (mode == "selected" and filter == "") then return false end
        if mode == d.mode and filter == d.filter then return true end
        local old_mode, old_filter, revision = d.mode, d.filter, d.revision
        d.mode, d.filter, d.revision = mode, filter, revision + 1
        local ok = env.commit()
        if not ok then d.mode, d.filter, d.revision = old_mode, old_filter, revision end
        return ok
    end

    local function exchange(d, player, index, recovering, expected)
        if not access(d, player, recovering) then return false end
        local inv, before, changes = player:get_inventory(), d.slots, {}
        local after
        if index then
            local stack = codec.decode(before, size)[index]
            if not stack or stack:is_empty() or (expected and before[index] ~= expected) then return false end
            if not luantorio.fluid_containers.plan_return(inv, changes, stack) then return false end
            after = table.copy(before)
            after[index] = ""
        else
            local i, stack = player:get_wield_index(), player:get_wielded_item()
            if player:get_wield_list() ~= "main" or stack:is_empty() or not stack:is_known() then return false end
            local remainder
            after, remainder = codec.insert(before, stack)
            if remainder:get_count() == stack:get_count() then return false end
            changes[1] = {list = "main", index = i, before = stack, after = remainder}
        end
        -- The exchange guard owns the player's in-flight edit. The live
        -- device/placement check still applies while that guard is held.
        local context = {device = d.id, placement = d.pos}
        local ok = env.player_inventory.commit(player, inv, changes, context, "freight_buffer", function()
            local node = read(d.pos)
            if env.failure() or records[d.id] ~= d or d.slots ~= before or not node
                    or (at(d.pos, node) ~= d) ~= (recovering == true)
                    or not env.actor({player = player}, d.owner)
                    or not env.authorized(d.pos, d.owner, false) then return nil, "inventory_changed" end
            return replace(d, after)
        end, {before = before, after = after})
        if ok and recovering then delete_empty(d) end
        return ok
    end

    local ui = dofile(core.get_modpath("luantorio") .. "/railway_freight_ui.lua")({
        access = access, configure = configure, exchange = exchange, records = records, codec = codec, size = size,
    })

    function api.get_freight_device(pos, context)
        if not loading.valid_position(pos) then return end
        local d = at(pos, read(pos))
        if access(d, type(context) == "table" and context.player) then return table.copy(d) end
    end

    for name, role in pairs(nodes) do
        core.register_node(name, {
            description = role == "load" and S("Minecart Loader") or S("Minecart Unloader"),
            tiles = {"luantorio_machine_top.png", "luantorio_machine_bottom.png",
                "luantorio_machine_side.png", "luantorio_machine_side.png",
                role == "load" and "luantorio_machine_input.png" or "luantorio_machine_output.png",
                role == "load" and "luantorio_machine_output.png" or "luantorio_machine_input.png"},
            paramtype2 = "facedir", groups = {cracky = 2}, on_rotate = false,
            node_dig_prediction = "", node_placement_prediction = "",
            sounds = default.node_sound_metal_defaults(),
            on_place = function(stack, player, pointed)
                if not core.is_player(player) or not pointed or pointed.type ~= "node" then return stack end
                local under = read(pointed.under)
                local def = under and core.registered_nodes[under.name]
                local pos = def and def.buildable_to and pointed.under or pointed.above
                local old = read(pos)
                if not old then return stack end
                local metadata = core.get_meta(pos):to_table()
                local direction = core.dir_to_facedir(vector.subtract(pos, player:get_pos()))
                local before = ItemStack(stack)
                local result, placed = core.item_place(stack, player, pointed, direction)
                if not placed then return result end
                local current = read(placed)
                if current and current.name == name and current.param2 == direction
                        and core.get_meta(placed):get_string("railway_freight_id") == "" then
                    if not create(placed, current, player) then
                        core.set_node(placed, old)
                        core.get_meta(placed):from_table(metadata)
                        conveyor.update_adjacent(placed)
                        core.chat_send_player(player:get_player_name(), S("Freight device placement could not be saved"))
                        return before
                    end
                    conveyor.update_adjacent(placed)
                end
                return result
            end,
            on_rightclick = function(pos, node, player, stack)
                ui.open(at(pos, node), player)
                return stack
            end,
            can_dig = function(pos, player)
                local d = at(pos, read(pos))
                return access(d, player) and codec.is_empty(d.slots)
            end,
            on_destruct = function(pos)
                local d = at(pos, read(pos))
                if d then delete_empty(d) end
            end,
            after_destruct = function(pos) conveyor.update_adjacent(pos) end,
        })
        if role == "load" then
            conveyor.register_machine_ports(name, {inputs = {back = true}})
            luantorio.logistics.inserters[name] = belt_deliver
        else
            conveyor.register_machine_ports(name, {outputs = {back = true}})
            luantorio.logistics.extractors[name] = belt_pull
        end
    end

    core.register_lbm({
        label = "Activate railway freight devices", name = "luantorio:activate_freight_devices",
        nodenames = {"luantorio:minecart_loader", "luantorio:minecart_unloader"}, run_at_every_load = true,
        action = function(pos, node)
            local d = at(pos, node)
            if d then activate(d) end
        end,
    })
    return service
end
