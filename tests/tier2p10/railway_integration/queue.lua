-- Runs inside the timetable fixture on both sides of a process restart.
return function(api, storage, place, add_train, stop, wait_for, pause, fuel, log, stats)
    local function cursor(id) return assert(api.get_consist(id)).timetable end
    local function first(player)
        local ctx = {player = player}
        local a, b = place(player, 15, 0), place(player, 29, 0)
        local c, d = place(player, 16, 32), place(player, 35, 32)
        local function compile(name, stops)
            local id = assert(api.create_timetable(name, ctx))
            assert(api.update_timetable(id, 1, {mode = "single", stops = stops}, ctx))
            local job = assert(api.compile_timetable(id, 2, ctx))
            local route = wait_for(function() return api.get_route_job(job).route_id end, 12, "compile")
            return api.get_timetable(id, ctx), api.get_route(route)
        end
        local function train(record, route, z, dir, empty)
            local sign = route.positions[2].z - route.positions[1].z
            local distance = math.abs(z - route.positions[1].z)
            local x = route.positions[1].x
            player:set_pos(vector.new(x + 2, 0, z))
            core.load_area(vector.new(x - 4, -3, 0), vector.new(x + 4, 4, 36))
            local v, g
            if empty then
                v, g = api.create_vehicle("luantorio:coal_locomotive", {route_id = route.id,
                    distance = distance, direction = dir * sign, orientation = dir * sign}, ctx)
                assert(v, g)
            else
                v, g = add_train(player, "luantorio:coal_locomotive", route.id, distance, dir * sign, 4000)
            end
            assert(api.assign_timetable(g, record.id, record.revision, ctx))
            assert(api.start_timetable(g, ctx))
            wait_for(function()
                assert(cursor(g).enabled or cursor(g).stage == "expired", cursor(g).reason)
                return cursor(g).phase == "docked"
            end, 14, "arrival")
            return g, v
        end
        local zero, zr = compile("No credits", {stop(c, "timeout", 0), stop(d)})
        assert(luantorio.storage.insert(c.pos, "default:coal_lump", 4, vector.offset(c.pos, 1, 0, 0)) == 0)
        local blocked, empty = train(zero, zr, 15.45, 1, true)
        wait_for(function() return not cursor(blocked).enabled end, 4, "blocked departure")
        assert(cursor(blocked).stage == "expired" and cursor(blocked).reason == "out_of_fuel")
        assert(api.start_timetable(blocked, ctx))
        pause(.6)
        assert(fuel(empty) == 0 and api.get_station(c.id, ctx).coal == 4)
        local record, route = compile("One shared queue", {stop(a, "minimum", 14), stop(b)})
        local one = train(record, route, 14.45, 1)
        local two, second = train(record, route, 19, -1)
        local three, third = train(record, route, 10, 1)
        local function position(id) return api.get_timetable_status(id, ctx).queue_position end
        assert(position(two) == 1 and position(three) == 2)
        assert(api.pause_timetable(two, ctx))
        assert(position(three) == 1)
        assert(api.start_timetable(two, ctx))
        assert(position(two) == 2 and position(three) == 1)
        local station = api.get_station(a.id, ctx)
        assert(station.waiting == 2 and station.consist == one)
        assert(luantorio.storage.insert(a.pos, "default:coal_lump", 2, vector.offset(a.pos, 1, 0, 0)) == 0)
        pause(.4)
        assert(fuel(second) < 4000 and fuel(third) < 4000 and api.get_station(a.id, ctx).coal == 2)
        assert(cursor(two).seconds == 14 and cursor(three).seconds == 14)
        storage:set_string("restart", core.write_json({one, three, two, blocked, empty, second, third,
            fuel(second), fuel(third), cursor(one).seconds}))
        log("RESULT zero timeout, blocked resume, three trains, opposing arrivals and paused waiter rejoins last")
        log("PASS first")
        core.request_shutdown("FIFO checkpoint", false, 0)
    end
    local function restart()
        local old = core.parse_json(storage:get_string("restart"))
        local begin = core.get_us_time()
        assert(math.abs(cursor(old[1]).seconds - old[10]) < .3)
        for i = 1, 3 do
            local g = old[i]
            wait_for(function()
                assert(cursor(g).enabled, cursor(g).reason)
                for j = i + 1, 3 do assert(cursor(old[j]).seconds == 14) end
                return cursor(g).seconds < 14
            end, 22, "FIFO handoff")
            log(("RESULT incumbent %d after %.3f s"):format(i, (core.get_us_time() - begin) / 1e6))
            if i == 2 then
                wait_for(function() return fuel(old[7]) > old[9] end, 4, "exclusive fuel")
                assert(fuel(old[6]) == old[8])
            end
        end
        assert(cursor(old[4]).stage == "expired" and fuel(old[5]) == 0)
        stats()
        log("PASS restart")
        core.request_shutdown("FIFO complete", false, 0)
    end
    return first, restart
end
