return function(api, storage, place, await_route, wait_for, set_cache, saved, tally, log)
    local timed = core.settings:get_bool("freight_timeout", false)
    local V, ore = vector, "freight_fixture:ore"
    local function count(cart) return tally(api.get_vehicle(cart).cargo, ore) end
    local function first(player)
        local ctx = {player = player}
        local stops = {}
        for i, z in ipairs({12, 22, 31}) do
            local pos = V.new(1, 0, z)
            place(pos, "luantorio:railway_station_t2", player)
            stops[i] = {station = api.get_station_at(pos, ctx).id,
                service = i == 1 and {mode = timed and "timeout" or "minimum", seconds = 1}
                    or i == 2 and {mode = "timeout", seconds = 0} or {mode = "automatic"}}
        end
        local id = assert(api.create_timetable("Mixed fleet", ctx))
        assert(api.update_timetable(id, 1, {mode = "shuttle", stops = stops}, ctx))
        local route_id = await_route(assert(api.compile_timetable(id, 2, ctx)))
        local route = assert(api.get_route(route_id))
        local dir = route.positions[2].z - route.positions[1].z
        local station = V.new(1, 0, 12)
        assert(luantorio.storage.insert(station, "default:coal_lump", 12, V.new(2, 0, 12)) == 0)
        local pipe = V.new(1, 0, 11)
        for i = 0, 5 do core.set_node(V.offset(pipe, i, 0, 0), {name = "luantorio:brass_pipe"}) end
        local net = luantorio.fluid_network
        assert(net.rebuild(pipe))
        local ref = wait_for(function() return net.ref(pipe) end, 6, "pipe")
        local privileges = core.get_player_privs(player:get_player_name())
        privileges.server = true
        core.set_player_privs(player:get_player_name(), privileges)
        assert(luantorio.fluids.insert_ref(ref, "ethanol", 12, {kind = "admin", player = player}) == 0)
        wait_for(function() return api.get_station_at(station, ctx).ethanol == 12 end, 10, "T2 intake")
        local fleet = {}
        for i, kind in ipairs({"coal", "biofuel"}) do
            local z = 11 + 9 * i
            player:set_pos(V.new(-2, 0, z))
            local engine, train = api.create_vehicle("luantorio:" .. kind .. "_locomotive", {
                route_id = route_id, distance = math.abs(z - route.positions[1].z),
                direction = dir, orientation = dir}, ctx)
            assert(engine, train)
            local function info() return {player = player, generation = api.get_vehicle(engine).generation} end
            assert(api.change_fuel(engine, 2000, info(), true) == 2000)
            local function add(name) return assert(api.create_coupled_vehicle("luantorio:" .. name, engine, "tail", info())) end
            local front = add("minecart_t1")
            add("passenger_minecart")
            local back = add("minecart_t2")
            if not timed or i == 1 then
                for _ = 1, 8 do assert(api.insert_stack(front, ItemStack(ore .. " 4"), info()):is_empty()) end
            end
            assert(api.assign_timetable(train, id, api.get_timetable(id, ctx).revision, ctx))
            fleet[i] = {id = train, engine = engine, front = front, back = back,
                start = api.get_consist(train).distance, rate = i == 1 and 1.05 or .35}
        end
        for _, z in ipairs({16, 13, 25}) do
            place(V.new(1, 0, z), z == 13 and "luantorio:minecart_loader" or "luantorio:minecart_unloader", player)
            set_cache(V.new(2, 0, z), ore, z == 13 and 256 or 0)
        end
        -- Opposite the loader, on the very same wagon.
        place(V.new(-1, 0, 13), "luantorio:minecart_unloader", player, true)
        for _, t in ipairs(fleet) do assert(api.start_timetable(t.id, ctx)) end
        local first_train = fleet[1]
        local fault = core._freight_fixture
        if not timed then
            fault.reject_phase(first_train.id)
            assert(wait_for(fault.result, 20, "rejected phase transition") == "unload")
            local x = api.get_consist(first_train.id).timetable
            assert(x.stage == "unload" and count(first_train.back) == 0)
            if not x.enabled then assert(api.start_timetable(first_train.id, ctx)) end
            log("RESULT rejected load phase retained unloading and empty second wagon")
        end
        wait_for(function()
            local g = api.get_consist(first_train.id)
            assert(g.timetable.enabled, g.timetable.reason)
            if count(first_train.front) > 0 then assert(count(first_train.back) == 0) end
            if timed then return count(first_train.front) <= 27 end
            return count(first_train.back) >= 8
        end, 25, "consist unloading priority")
        local cursor = api.get_consist(first_train.id).timetable
        if timed then
            assert(cursor.stage == "unload" and cursor.seconds > 0 and cursor.seconds < 1)
            log("RESULT restart in unloading with active timeout")
        else
            assert(count(first_train.front) == 0 and api.get_vehicle(first_train.engine).fuel > 2000)
            assert(cursor.stage == "load")
            log("RESULT concurrent refueling and unloading before loading, restart in loading")
        end
        storage:set_string("restart", core.write_json({fleet = fleet, station = stops[1].station}))
        log("PASS first")
        core.request_shutdown("Fleet checkpoint", false, 0)
    end
    local function restart()
        local state = core.parse_json(storage:get_string("restart"))
        local begin = core.get_us_time()
        if timed then
            local one, two = state.fleet[1], state.fleet[2]
            assert(api.get_consist(one.id).timetable.stage == "unload")
            wait_for(function() return api.get_consist(two.id).timetable.index == 2 end, 25, "timeout handoff")
            local removed, loaded = 32 - count(one.front), count(two.back)
            assert(removed > 0 and removed <= 16 and count(one.back) == 0)
            assert(loaded > 0 and loaded <= 16)
            local station = saved().stations[state.station]
            assert(station.coal >= 8 and station.coal < 12)
            assert(station.ethanol >= 8 * 400 and station.ethanol < 12 * 400)
            log(("RESULT timeouts unloaded %d loaded %d retained %d coal %.4f L"):format(
                removed, loaded, station.coal, (station.ethanol + station.ethanol_credit) / 400))
            log("PASS restart")
            core.request_shutdown("Timeout complete", false, 0)
            return
        end
        assert(api.get_consist(state.fleet[1].id).timetable.stage == "load")
        local function elapsed() return (core.get_us_time() - begin) / 1e6 end
        wait_for(function()
            local done = true
            for i, t in ipairs(state.fleet) do
                local g = api.get_consist(t.id)
                local x = g.timetable
                assert(x.enabled, x.reason)
                if x.phase == "docked" and x.leg ~= t.leg then
                    t.distance = (t.distance or 0) + math.abs(g.distance - (t.previous or t.start))
                    t.previous, t.leg, t.arrival = g.distance, x.leg, elapsed()
                    if x.index == 1 and t.trips == 2 and not t.returned then
                        t.returned = true
                        local v = api.get_vehicle(t.engine)
                        assert(math.abs(v.fuel + v.fuel_credit + t.distance * t.rate - 6800) < 1e-6)
                        log(("RESULT train %d second return %.3f total fuel %.6f"):format(i, elapsed(), t.distance * t.rate))
                    end
                end
                if x.phase == "docked" and x.index == 1 and x.stage == "load" and not t.loading then
                    t.loading, t.initial = elapsed(), count(t.back)
                end
                if x.phase == "traveling" and t.arrival then
                    if t.loading then
                        local n = count(t.back)
                        log(("RESULT train %d load %d dwell %.3f rate %.3f"):format(i, n,
                            elapsed() - t.arrival, (n - t.initial) / (elapsed() - t.loading)))
                        if n == 64 then
                            if not t.depart then t.depart = elapsed() end
                            t.last = elapsed()
                        end
                        t.loading = nil
                    end
                    t.arrival = nil
                end
                if x.phase == "docked" and x.index == 3 and count(t.back) == 0 and t.delivery ~= x.leg then
                    t.delivery, t.trips = x.leg, (t.trips or 0) + 1
                    local v = api.get_vehicle(t.engine)
                    assert(math.abs(v.fuel + v.fuel_credit + t.distance * t.rate - 6800) < 1e-6)
                    log(("RESULT train %d delivery %d elapsed %.3f fuel %.6f"):format(i, t.trips, elapsed(), t.distance * t.rate))
                end
                if not t.returned then done = false end
            end
            return done
        end, 135, "two unattended round trips")
        local checkpoint = saved()
        local station = checkpoint.stations[state.station]
        assert(station.coal == 0 and station.ethanol == 0 and station.ethanol_credit == 0)
        core.load_area(V.new(2, 0, 25))
        local delivered = core.get_meta(V.new(2, 0, 25)):get_int("item_count")
        for _, d in pairs(checkpoint.freight_devices) do
            if d.pos.x == -1 then assert(tally(d.slots, ore) == 0) end
            if d.pos.z == 25 then delivered = delivered + tally(d.slots, ore) end
        end
        assert(delivered == 256, delivered)
        local s = api.get_statistics()
        log(("RESULT delivered %d, round trips %.3f/%.3f s, median/p95/worst %d/%d/%d us, requests %d loads %d leases %d checkpoints %d bytes %d mean %.2f us"):format(
            delivered, state.fleet[1].last - state.fleet[1].depart, state.fleet[2].last - state.fleet[2].depart,
            s.median_us, s.p95_us, s.worst_callback_us, s.routes.load_requests, s.maploading.loads,
            luantorio.maploading.get_statistics().active, s.checkpoints, s.checkpoint_bytes, s.checkpoint_us / s.checkpoints))
        log("PASS restart")
        core.request_shutdown("Fleet complete", false, 0)
    end
    return first, restart
end
