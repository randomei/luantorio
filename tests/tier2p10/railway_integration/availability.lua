return function(api, storage, place, await_route, wait_for, pause, open, submit, set_cache, saved, tally, log)
    local V, ore = vector, "freight_fixture:ore"
    local function count(cart) return tally(api.get_vehicle(cart).cargo, ore) end
    local function first(player)
        local ctx = {player = player}
        local a, b = V.new(-6, 0, 12), V.new(-6, 0, 31)
        for _, pos in ipairs({a, b}) do place(pos, "luantorio:railway_station_t1", player) end
        local sa, sb = api.get_station_at(a, ctx), api.get_station_at(b, ctx)
        local id = assert(api.create_timetable("Availability", ctx))
        assert(api.update_timetable(id, 1, {stops = {
            {station = sa.id, service = {mode = "minimum", seconds = 2}},
            {station = sb.id},
        }}, ctx))
        local route_id = await_route(assert(api.compile_timetable(id, 2, ctx)))
        local route = assert(api.get_route(route_id))
        local forward = route.positions[2].z - route.positions[1].z
        player:set_pos(V.new(-9, 0, 20))
        local engine, train = api.create_vehicle("luantorio:coal_locomotive", {
            route_id = route_id, distance = math.abs(20 - route.positions[1].z),
            direction = forward, orientation = forward,
        }, ctx)
        assert(engine, train)
        local function access() return {player = player, generation = api.get_vehicle(engine).generation} end
        assert(api.change_fuel(engine, 2000, access(), true) == 2000)
        local front = assert(api.create_coupled_vehicle("luantorio:minecart_t1", engine, "tail", access()))
        local back = assert(api.create_coupled_vehicle("luantorio:minecart_t2", engine, "tail", access()))
        assert(api.insert_stack(front, ItemStack(ore .. " 4"), access()):is_empty())
        local function beside(cart, side)
            local distance = assert(api.get_station_stop(sa.id, train, -forward, ctx))
                + api.get_vehicle(cart).offset
            return V.offset(route.positions[math.floor(distance + .5) + 1], side, 0, 0)
        end
        local outlet, disabled = beside(front, 1), beside(front, -1)
        local inlet, removed = beside(back, 1), beside(back, -1)
        for _, spec in ipairs({{outlet, false}, {disabled, true}, {removed, true}}) do
            place(spec[1], "luantorio:minecart_unloader", player, spec[2])
        end
        place(inlet, "luantorio:minecart_loader", player)
        local source = V.offset(inlet, 1, 0, 0)
        set_cache(source, ore, 7)
        local function deposit(pos, stacks)
            open(pos, player)
            for _ = 1, stacks do
                player:get_inventory():set_stack("main", 1, ore .. " 4")
                submit(player, {deposit = true})
            end
        end
        deposit(outlet, 4)
        deposit(removed, 1)
        local orphan = api.get_freight_device(removed, ctx).id
        core.remove_node(removed)
        open(disabled, player)
        submit(player, {apply = true, mode = "3", filter = ""})
        open(a, player)
        submit(player, {toggle = true})
        assert(luantorio.storage.insert(a, "default:coal_lump", 2, V.offset(a, 1, 0, 0)) == 0)
        local peer = V.offset(outlet, 1, 0, 0)
        local read = core.get_node_or_nil
        core.get_node_or_nil = function(pos)
            if V.equals(pos, peer) then return {name = "ignore"} end
            return read(pos)
        end
        assert(api.assign_timetable(train, id, api.get_timetable(id, ctx).revision, ctx))
        assert(api.start_timetable(train, ctx))
        wait_for(function()
            local s = api.get_station(sa.id, ctx)
            return s and s.consist == train and s.freight == "pending"
        end, 16, "unverified rear map")
        pause(.4)
        assert(api.get_consist(train).timetable.stage == "unload")
        assert(count(front) == 4 and count(back) == 0)
        core.get_node_or_nil = read
        wait_for(function()
            local x = api.get_consist(train).timetable
            if x.phase == "completed" then return true end
            assert(x.enabled, x.reason)
        end, 30, "partial service completes single journey")
        assert(count(front) == 4 and count(back) == 7)
        assert(api.get_station(sa.id, ctx).coal == 2)
        assert(tally(saved().freight_devices[orphan].slots, ore) == 4)
        core.load_area(source)
        assert(core.get_meta(source):get_int("item_count") == 0)
        storage:set_string("restart", core.write_json({train = train, front = front, back = back, orphan = orphan}))
        log("RESULT pending map held unloading, disabled and full unloaders skipped, finite input loaded 7 items, orphan preserved")
        log("PASS first")
        core.request_shutdown("Availability checkpoint", false, 0)
    end
    local function restart()
        local prior = core.parse_json(storage:get_string("restart"))
        assert(api.get_consist(prior.train).timetable.phase == "completed")
        assert(count(prior.front) == 4 and count(prior.back) == 7)
        assert(tally(saved().freight_devices[prior.orphan].slots, ore) == 4)
        log("PASS restart")
        core.request_shutdown("Availability verified", false, 0)
    end
    return first, restart
end
