local conveyor, lifts, storage = luantorio.conveyor, luantorio.lifts, luantorio.storage
local suite = core.settings:get("tier2p9_test_suite")
local saved = core.get_mod_storage()
local prefix, item = "luantorio:", "default:steel_ingot"
local origin = vector.new(0, 1000, 0)
local function p(x, y, z) return vector.offset(origin, x, y, z) end
local function log(message) core.log("action", "TIER2P9 TEST " .. message) end
local function eq(got, expected, message)
    assert(got == expected, ("%s expected %s, got %s"):format(message, tostring(expected), tostring(got)))
end
local function done(message)
    log("PASS " .. (message or ("suite " .. suite)))
    core.request_shutdown("Tier2p9 fixture finished", false, 0)
end
local function place(pos, id, param2)
    core.set_node(pos, {name = id, param2 = param2 or 0})
    return pos
end
local function facing(flow) return core.dir_to_facedir(vector.multiply(flow, -1), flow.y ~= 0) end
local function belt(tier) return prefix .. (tier == 1 and "conveyor" or "conveyor_t2") end
local function lift(tier) return prefix .. (tier == 1 and "conveyor_lift" or "conveyor_lift_t2") end
local function line_at(pos) return conveyor.lines[conveyor.node_to_line[core.hash_node_position(pos)]] end
local function lift_at(pos)
    for _, line in pairs(lifts.lines) do
        if line.bottom_pos.x == pos.x and line.bottom_pos.z == pos.z
                and line.bottom_pos.y <= pos.y and line.top_pos.y >= pos.y then return line end
    end
end
local function path(nodes, target, tier)
    for i, pos in ipairs(nodes) do
        place(pos, belt(tier), facing(vector.subtract(nodes[i + 1] or target, pos)))
    end
    conveyor.rebuild_line_at(nodes[1])
    return line_at(nodes[1])
end
local function column(bottom, height, tier, entry_face, exit_face, direction)
    for offset = 0, height - 1 do
        local face = offset == height - 1 and exit_face or entry_face
        place(vector.offset(bottom, 0, offset, 0), lift(tier), facing(face))
    end
    return lifts.rebuild_at(bottom, direction)
end
local function cache(pos, count)
    place(pos, prefix .. "cache")
    if count then eq(storage.insert(pos, item, count), 0, "source delivery") end
    return pos
end
local function amount(pos)
    local _, _, count = storage.get_cache_network(pos)
    return count
end
local cases = {}

function cases.timing()
    local tracks = {}
    local tiers = core.registered_nodes[belt(2)] and 2 or 1
    for tier = 1, tiers do
        for i, length in ipairs({1, 8, 40, 100}) do
            local z = (tier - 1) * 28 + i * 4
            local nodes = {}
            for x = 1, length do nodes[#nodes + 1] = p(x, 0, z) end
            local input, output = p(0, 0, z), p(length + 1, 0, z)
            cache(input, 1100)
            cache(output)
            local line = path(nodes, output, tier)
            eq(line.length, length, "belt length")
            tracks[#tracks + 1] = {name = "belt", tier = tier, size = length, source = input, dest = output, line = line}
        end
        for i, height in ipairs({2, 8}) do
            local bottom = p(-7, 0, (tier - 1) * 16 + (i - 1) * 4)
            local top = vector.offset(bottom, 0, height - 1, 0)
            local left, right = vector.new(-1, 0, 0), vector.new(1, 0, 0)
            local input, output = cache(vector.add(bottom, left), 1100), cache(vector.add(top, right))
            local line = column(bottom, height, tier, left, right, 1)
            tracks[#tracks + 1] = {name = "lift", tier = tier, size = height, source = input, dest = output, line = line}
        end
    end
    -- All lengths are filled after 27 seconds, including the 100-block T1 line.
    core.after(27, function()
        local start = core.get_us_time()
        for _, track in ipairs(tracks) do
            track.received, track.remaining = amount(track.dest), amount(track.source)
        end
        core.after(60, function()
            local elapsed = (core.get_us_time() - start) / 1000000
            for _, track in ipairs(tracks) do
                local output, input = amount(track.dest), amount(track.source)
                local delivered, admitted = output - track.received, track.remaining - input
                local queued = #track.line.queue
                local minimum = track.tier == 2 and 7.8 or 3.4
                assert(delivered / elapsed >= minimum, "observed throughput too low for " .. track.name
                    .. " T" .. track.tier .. " length " .. track.size .. ": " .. delivered / elapsed)
                log(("%s T%d length=%d delivered=%d admitted=%d seconds=%.3f rate=%.3f occupancy=%d"):format(
                    track.name, track.tier, track.size, delivered, admitted, elapsed, delivered / elapsed, queued))
                eq(input + output + queued, 1100, "transport conservation")
            end
            done()
        end)
    end)
end

cases["legacy-save"] = function()
    local belt_nodes = {p(0, 0, 0), p(1, 0, 0), p(1, 0, 1), p(1, 0, 2)}
    local line = path(belt_nodes, p(1, 0, 3), 1)
    eq(storage.insert(belt_nodes[1], item, 1), 0, "legacy inventory seed")
    eq(storage.insert(belt_nodes[3], "default:coal_lump", 1), 0, "legacy side inventory seed")
    local base = p(6, 0, 0)
    local up, down = vector.new(-1, 0, 0), vector.new(0, 0, 1)
    local shaft = column(base, 4, 1, up, down, -1)
    eq(storage.insert(shaft.entry_pos, item, 1, shaft.source_pos), 0, "legacy lift inventory seed")
    local merger = place(p(10, 0, 0), prefix .. "merger")
    local behind = vector.add(merger, conveyor.get_machine_face_dir(core.get_node(merger), "back"))
    eq(storage.insert(merger, item, 1, behind), 0, "legacy latch")
    -- Persist occupied queues in a known jammed state with blocked destinations.
    for _, owner in ipairs({line, shaft}) do owner.jammed = true end
    local straight = path({p(18, 0, 0), p(19, 0, 0)}, p(20, 0, 0), 1)
    eq(storage.insert(straight.tail_pos, item, 1), 0, "legacy straight seed")
    saved:set_string("fixtures", core.write_json({line = line.tail_pos, shaft = base, merger = merger}))
    done()
end

local function queue_count(line, name)
    local count = 0
    for _, entry in ipairs(line.queue) do
        if not name or entry.name == name then count = count + entry.count end
    end
    return count
end

local function remove_belt(pos)
    local metadata = core.get_meta(pos):to_table()
    core.remove_node(pos)
    conveyor.remove_at(pos, metadata)
end

local function in_direction(pos, dir)
    return vector.add(pos, dir)
end
local east, west, north, south = vector.new(1, 0, 0), vector.new(-1, 0, 0),
    vector.new(0, 0, 1), vector.new(0, 0, -1)

local function verify_crafts()
    local ingredients = {
        {belt(1), prefix .. "gearbox", belt(1), belt(1), prefix .. "bearing", belt(1)},
        {lift(1), prefix .. "electric_motor", lift(1), "", prefix .. "gearbox", ""},
    }
    for i, recipe in ipairs(ingredients) do
        local result = core.get_craft_result({method = "normal", width = 3, items = recipe}).item
        eq(result:get_name(), i == 1 and belt(2) or lift(2), "shaped output")
        eq(result:get_count(), i == 1 and 4 or 2, "shaped yield")
    end
    for id, group in pairs({belt = belt, lift = lift}) do
        for _, suffix in ipairs(id == "belt" and {"", "_turn_left", "_turn_right"}
                or {"", "_top", "_shaft", "_shaft_down"}) do
            local name = group(2) .. suffix
            eq(conveyor.get_node_tier(name), 2, "variant tier")
            eq(conveyor.get_node_kind(name), id, "variant kind")
            if suffix ~= "" then
                local def = core.registered_nodes[name]
                eq(def.drop, group(2), "correct obtainable drop")
                eq(def.groups.not_in_creative_inventory, 1, "hidden variant")
            end
        end
    end
    local d = conveyor.get_tier(2)
    d.speed = 99
    eq(conveyor.get_tier(2).speed, 8, "protected registry")
    eq(conveyor.interval(1), 250000, "derived Tier 1 interval")
    eq(conveyor.interval(2), 125000, "derived Tier 2 interval")
    for _, def in ipairs({
        {id = 2, speed = 8, capacity_per_node = 1},
        {id = 0, speed = 4, capacity_per_node = 1},
        {id = 3, speed = math.huge, capacity_per_node = 1},
        {id = 3, speed = 0/0, capacity_per_node = 1},
        {id = 3, speed = 6, capacity_per_node = 1},
        {id = 3, speed = 8, capacity_per_node = 2},
    }) do
        assert(not pcall(conveyor.register_tier, def), "invalid tier was accepted")
    end
end

local function exact_timing()
    local source = cache(p(-10, 0, 12))
    local extraction = storage.extract_any
    storage.extract_any = function(pos)
        assert(vector.equals(pos, source))
        return item, 1
    end
    local function valid() return true end
    local function ignore() end
    for _, length in ipairs({1, 2, 8, 40, 100}) do
        local line = {tier = 2, length = length, queue = {}, source_pos = source}
        local now, deliveries, input = 0, 0, 0
        local interval, period = 125000, 50000
        local offset = length * interval
        local function push(_, _, first)
            assert(now >= first.ready_time and now - first.ready_time < period, "quantized delivery")
            deliveries = deliveries + 1
            return true
        end
        local function enqueue(l, _, name, slot)
            eq(slot, input * interval, "logical admission phase")
            assert(now >= slot)
            input = input + 1
            l.queue[#l.queue + 1] = {name = name, count = 1, ready_time = slot + offset}
            assert(#l.queue <= length)
        end
        for t = 0, offset + 10000000 + period, period do
            now = t
            conveyor.simulate_queue("test", line, t, valid, push, enqueue, ignore, ignore)
        end
        eq(deliveries, 81, "ten seconds of nominal throughput including first delivery")
    end

    local line = {tier = 2, length = 100, source_pos = source, queue = {}}
    for _ = 1, 100 do line.queue[#line.queue + 1] = {name = item, count = 1, ready_time = 125000} end
    local count, blocked = 0, true
    local function output()
        if blocked then return false end
        count = count + 1
        return true
    end
    local function input(l, _, name, time)
        l.queue[#l.queue + 1] = {name = name, count = 1, ready_time = time + 12500000}
    end
    conveyor.simulate_queue("test", line, 150000, valid, output, input, ignore, ignore)
    assert(line.jammed)
    blocked = false
    conveyor.simulate_queue("test", line, 300000000, valid, output, input, ignore, ignore)
    eq(count, 1, "no delayed transfer burst")
    eq(#line.queue, 100, "same-pass refill without an extra scheduler tick")
    conveyor.simulate_queue("test", line, 300050000, valid, output, input, ignore, ignore)
    eq(count, 1, "output has independent cooldown")
    conveyor.simulate_queue("test", line, 300150000, valid, output, input, ignore, ignore)
    eq(count, 2, "bounded restart of logical phase")
    storage.extract_any = extraction
    log("controlled 50 ms timing for lengths 1/2/8/40/100 and bounded stall recovery")
end

local function check_placement()
    local chat, original_place = core.chat_send_player, core.item_place_node
    core.chat_send_player = function() end
    local player = {
        is_player = function() return true end,
        get_player_name = function() return "fixture" end,
        get_look_dir = function() return east end,
        get_player_control = function() return {} end,
    }
    for tier = 1, 2 do
        for _, dy in ipairs({-1, 1}) do
            local base = p(tier * 5, 0, dy * 6)
            column(base, 1, tier, west, east, 1)
            local target = vector.offset(base, 0, dy, 0)
            local held = ItemStack(lift(3 - tier) .. " 3")
            core.item_place_node = function() error("mixed placement reached engine") end
            local result = core.registered_nodes[held:get_name()].on_place(held, player,
                {type = "node", under = base, above = target})
            eq(result:get_count(), 3, "mixed rejection preserves held units")
            eq(core.get_node(target).name, "air", "mixed rejection preserves map")
        end
    end
    local current = place(p(15, 0, 12), belt(1), facing(south))
    conveyor.rebuild_line_at(current)
    local target = in_direction(current, north)
    local stack = ItemStack(belt(2))
    local selected
    core.item_place_node = function(left, _, _, rotation)
        selected = rotation
        place(target, left:get_name(), rotation)
        return left, target
    end
    core.registered_nodes[stack:get_name()].on_place(stack, player,
        {type = "node", under = current, above = target})
    eq(selected, core.dir_to_facedir(player:get_look_dir()), "incompatible neighbor did not pick flow")
    eq(core.get_node(current).param2, facing(south), "incompatible belt was not bent")
    core.chat_send_player, core.item_place_node = chat, original_place
end

function cases.isolation()
    verify_crafts()
    exact_timing()
    check_placement()

    local t1 = p(0, 0, 16)
    local t2 = p(1, 0, 16)
    local dest = cache(p(3, 0, 16))
    local first = path({t1}, t2, 1)
    local second = path({t2, p(2, 0, 16)}, dest, 2)
    eq(first.length, 1, "T1 remains separate")
    eq(second.length, 2, "T2 remains separate")
    eq(conveyor.insert_at(t2, item, 4, t1), 4, "low-level direct tier isolation")
    eq(storage.insert(t2, item, 4, t1), 4, "Universal Storage tier isolation")
    eq(storage.insert(t1, item, 1), 0, "source seed")

    local side_target = p(12, 0, 16)
    local run = path({p(11, 0, 16), side_target, p(13, 0, 16)}, p(14, 0, 16), 2)
    local incompatible_side = p(12, 0, 17)
    path({incompatible_side}, side_target, 1)
    eq(conveyor.insert_at(side_target, item, 1, incompatible_side), 1, "cross-tier side rejection")
    local side = p(12, 0, 15)
    path({side}, side_target, 2)
    eq(line_at(side_target), run, "straight feeder priority")
    local clock = core.get_us_time
    local now = clock()
    core.get_us_time = function() return now end
    eq(storage.insert(run.tail_pos, item, 1), 0, "T2 tail admission")
    eq(storage.insert(side_target, item, 1, side), 1, "tail and side share an admission slot")
    now = now + 125000
    eq(storage.insert(side_target, "default:coal_lump", 1, side), 0, "next logical side slot")
    eq(run.queue[2].ready_time, now + 250000, "side-load uses remaining blocks")
    eq(storage.insert(run.head_pos, item, 1), 1, "direct callers share the slot")
    now = now + 125000
    eq(storage.insert(run.head_pos, item, 1), 0, "reuse the next independent slot")
    eq(storage.insert(run.head_pos, item, 1), 1, "full queue remains full")
    eq(#run.queue, 3, "one item per member")
    core.get_us_time = clock
    local protected = core.is_protected
    core.is_protected = function(pos) return vector.equals(pos, run.head_pos) end
    assert(not conveyor.reverse_line_at(run.tail_pos, "fixture"))
    eq(core.get_node(run.tail_pos).param2, facing(east), "protected path was not partly reversed")
    core.is_protected = protected
    assert(conveyor.reverse_line_at(run.tail_pos, "fixture"))
    eq(queue_count(line_at(run.head_pos)), 3, "reversal preserves queue")
    eq(core.get_node(incompatible_side).name, belt(1), "reversal leaves other tier untouched")

    local bottom = p(23, 0, 16)
    local column_line = column(bottom, 4, 2, west, east, 1)
    local input = column_line.source_pos
    path({input}, column_line.entry_pos, 1)
    eq(lifts.insert_at(bottom, item, 1, input), 1, "T1 belt to T2 lift refused")
    eq(lifts.insert_at(bottom, item, 1, in_direction(bottom, east)), 1, "wrong lift entrance")
    eq(storage.insert(bottom, item, 1), 0, "authorized context-free lift insert")
    local middle = vector.offset(bottom, 0, 1, 0)
    core.swap_node(middle, {name = lift(1), param2 = 0})
    eq(lifts.insert_at(bottom, item, 1, input), 1, "mixed lift does not admit from any tier")
    eq(lift_at(bottom), column_line, "mixed lift retains original owner")
    eq(queue_count(column_line), 1, "mixed lift retains original item")
    eq(column_line.block_reason, "mixed", "mixed lift status")
    eq(lifts.get_neighbor_role(column_line.exit_pos, column_line.target_pos), "solid", "mixed exit cannot connect")
    core.swap_node(middle, {name = lift(2), param2 = 0})
    column_line = lifts.rebuild_at(bottom)
    eq(queue_count(column_line), 1, "repaired lift retained item once")
    eq(lifts.reverse_at(middle, "fixture"), -1, "T2 lift reverse")
    column_line = lift_at(bottom)
    eq(column_line.entry_pos.y, bottom.y + 3, "downward entry is top")
    eq(core.get_node(middle).name, lift(2) .. "_shaft_down", "downward guide appearance")
    local facing_before = core.get_node(bottom).param2
    lifts.rotate_port(bottom, core.get_node(bottom))
    eq(core.get_node(bottom).param2, (facing_before + 1) % 4, "independent endpoint rotation")
    eq(queue_count(lift_at(bottom)), 1, "lift rotation retains item")
    local salvage, add_item = 0, core.add_item
    core.add_item = function(_, stack)
        salvage = salvage + ItemStack(stack):get_count()
    end
    core.remove_node(middle)
    core.registered_nodes[lift(2)].after_dig_node(middle)
    eq(queue_count(lift_at(vector.offset(bottom, 0, 2, 0))) + salvage, 1, "lift split conserved load")
    local swap = p(32, 0, 0)
    local old = path({swap}, p(33, 0, 0), 1)
    eq(storage.insert(swap, item, 1), 0, "replacement seed")
    core.swap_node(swap, {name = belt(2), param2 = facing(east)})
    conveyor.rebuild_line_at(swap)
    eq(queue_count(line_at(swap)), 0, "replacement did not convert old queue")
    eq(salvage, 1, "former tier item salvaged once")
    core.add_item = add_item

    -- A universal node owns the item between tiers.
    local bridge = cache(p(36, 0, 0))
    local bridge_out = cache(p(38, 0, 0))
    local bridge_input = path({p(35, 0, 0)}, bridge, 1)
    path({p(37, 0, 0)}, bridge_out, 2)
    eq(storage.insert(bridge_input.tail_pos, item, 1), 0, "cache bridge seed")

    local splitter = place(p(41, 0, 0), prefix .. "splitter", facing(east))
    local splitter_input = path({p(40, 0, 0)}, splitter, 1)
    local splitter_out = cache(p(43, 0, 0))
    path({p(42, 0, 0)}, splitter_out, 2)
    eq(storage.insert(splitter_input.tail_pos, item, 1), 0, "splitter skips blocked sides")
    local merger = place(p(46, 0, 0), prefix .. "merger", facing(east))
    local merger_input = path({p(45, 0, 0)}, merger, 2)
    local merger_out = cache(p(48, 0, 0))
    path({p(47, 0, 0)}, merger_out, 1)
    eq(storage.insert(merger_input.tail_pos, item, 1), 0, "merger accepts T2")

    core.after(1.7, function()
        eq(amount(dest), 0, "blocked destination received nothing")
        eq(queue_count(line_at(t1)), 1, "blocked source keeps item")
        eq(line_at(t1).block_reason, "incompatible", "blocked tier reason")
        eq(amount(bridge_out), 1, "universal cache bridge transferred exactly once")
        eq(amount(splitter_out), 1, "universal splitter bridge transferred exactly once")
        eq(amount(merger_out), 1, "universal merger bridge transferred exactly once")
        remove_belt(t2)
        remove_belt(p(2, 0, 16))
        path({t2, p(2, 0, 16)}, dest, 1)
        core.after(1.5, function()
            eq(amount(dest), 1, "same-tier repair resumes previous queued item")
            log("registry, placements, side admission, mixed column recovery, reversal, salvage and universal bridges")
            done()
        end)
    end)
end

cases["legacy-restore"] = function()
    local positions = assert(core.parse_json(saved:get_string("fixtures")))
    local line = assert(line_at(positions.line))
    local shaft = assert(lift_at(positions.shaft))
    eq(line.tier, 1, "missing belt tier legacy default")
    eq(shaft.tier, 1, "missing lift tier legacy default")
    eq(line.length, 4, "legacy curved line")
    eq(queue_count(line), 2, "legacy occupied belt preserved")
    eq(queue_count(line, "default:coal_lump"), 1, "legacy coal identity")
    eq(shaft.direction, -1, "legacy down direction")
    eq(queue_count(shaft), 1, "legacy lift queue")
    assert(vector.equals(shaft.source_pos, in_direction(vector.offset(positions.shaft, 0, 3, 0), north)))
    local latch = assert(luantorio.logistics.mergers[core.hash_node_position(positions.merger)])
    eq(latch.latch[2], item, "legacy merger latch")
    local straight = assert(line_at(p(18, 0, 0)))
    eq(straight.tier, 1, "legacy flow_dir tier")
    eq(#straight.nodes, 2, "legacy flow_dir expands ordered path")
    eq(queue_count(straight), 1, "legacy flow_dir item survived rebuild")
    log("pre-feature save loaded with T1 curves, down lift, queues, latch and older flow_dir data")
    done()
end

function cases.restart()
    local source = p(1, 0, 0)
    local dest = p(9, 0, 0)
    local bottom = p(18, 0, 0)
    if saved:get_string("fixtures") == "" then
        local line = path({source, p(2, 0, 0), p(3, 0, 0), p(4, 0, 0), p(5, 0, 0), p(6, 0, 0),
            p(7, 0, 0), p(8, 0, 0)}, dest, 2)
        cache(dest)
        eq(storage.insert(source, item, 1), 0, "T2 restart input")
        local lift_line = column(bottom, 5, 2, west, north, -1)
        eq(storage.insert(lift_line.entry_pos, "default:coal_lump", 1), 0, "T2 restart lift input")
        saved:set_string("fixtures", "saved")
        done("restart saved")
    else
        local line, lift_line = assert(line_at(source)), assert(lift_at(bottom))
        eq(line.tier, 2, "persisted belt tier")
        eq(queue_count(line), 1, "persisted belt load")
        eq(lift_line.tier, 2, "persisted lift tier")
        eq(lift_line.direction, -1, "persisted descent")
        eq(queue_count(lift_line, "default:coal_lump"), 1, "persisted lift load")
        eq(amount(dest), 0, "no historical output during restart")
        local next_time = core.get_us_time()
        assert(line.queue[1].ready_time - next_time > 100000 or line.queue[1].ready_time >= next_time,
            "T2 queue did not rebase")
        core.after(1.4, function()
            eq(amount(dest), 1, "rebased delivery occurred once")
            eq(queue_count(lift_line), 1, "blocked lift retained coal")
            log("T2 saved line and down lift rebased without historical transfers")
            done()
        end)
    end
end

function cases.scale()
    local tier = tonumber(core.settings:get("tier2p9_scale_tier")) or 1
    local lanes = {}
    local sizes = {1, 10, 100}
    local real_simulate = conveyor.simulate_queue
    local observed, sum = nil, 0
    conveyor.simulate_queue = function(...)
        if not observed then return real_simulate(...) end
        local start = core.get_us_time()
        real_simulate(...)
        sum = sum + core.get_us_time() - start
    end
    conveyor.register_transport_step(function()
        if observed then observed[#observed + 1] = sum end
        sum = 0
    end)
    local function phase(label, count, next_phase)
        local before_received, before_source = 0, 0
        for _, lane in ipairs(lanes) do
            before_received = before_received + amount(lane.out)
            before_source = before_source + amount(lane.source)
        end
        observed = {}
        local start = core.get_us_time()
        core.after(1.25, function()
            local samples = observed
            observed = nil
            table.sort(samples)
            local sourced, received, occupied, total = 0, 0, 0, 0
            local elapsed = (core.get_us_time() - start) / 1000000
            for _, lane in ipairs(lanes) do
                sourced = sourced + amount(lane.source)
                received = received + amount(lane.out)
                occupied = occupied + queue_count(lane.line)
            end
            for _, cost in ipairs(samples) do total = total + cost end
            log(("T%d %d nodes %s passes=%d seconds=%.3f mean=%.3f ms p95=%.3f ms max=%.3f ms "
                .. "admit=%d deliver=%d occupied=%d"):format(tier, count * 100, label, #samples,
                elapsed, total / #samples / 1000, samples[math.ceil(#samples * .95)] / 1000,
                samples[#samples] / 1000, before_source - sourced, received - before_received, occupied))
            next_phase()
        end)
    end
    local function populate(full)
        local now = core.get_us_time()
        for _, lane in ipairs(lanes) do
            local m = storage.get_cache_network
            local input_net, _, input_count = m(lane.source)
            storage.set_cache_network(input_net, item, 300)
            local dest_net = m(lane.out)
            storage.set_cache_network(dest_net, item, full and 5000 or 0)
            local line = lane.line
            for _, entry in ipairs(line.queue) do conveyor.retire_visual(entry) end
            line.queue, line.jammed = {}, false
            line.next_input, line.next_output = nil, nil
            for i = 1, full and 100 or 50 do
                line.queue[i] = {name = item, count = 1, ready_time = now, start_index = 1, spawn_time = now}
            end
        end
    end
    local function advance(index)
        local count = sizes[index]
        if not count then
            local visuals = 0
            for _, object in ipairs(core.get_objects_in_area(p(-1, -3, -1), p(103, 5, 202))) do
                local entity = object:get_luaentity()
                if entity and entity.name == prefix .. "visual_item" then visuals = visuals + 1 end
            end
            log("observed cosmetic items immediately after the final blocked sample " .. visuals)
            conveyor.simulate_queue = real_simulate
            done()
            return
        end
        local start = core.get_us_time()
        for n = #lanes + 1, count do
            local nodes, z = {}, n * 2
            for x = 1, 100 do nodes[x] = p(x, 0, z) end
            local source, out = cache(p(0, 0, z)), cache(p(101, 0, z))
            lanes[n] = {line = path(nodes, out, tier), source = source, out = out}
        end
        local setup = core.get_us_time() - start
        for _, lane in ipairs(lanes) do
            local src, dst = storage.get_cache_network(lane.source), storage.get_cache_network(lane.out)
            storage.set_cache_network(src, item, 0)
            storage.set_cache_network(dst, item, 0)
            lane.line.queue, lane.line.jammed = {}, false
        end
        start = core.get_us_time()
        conveyor.rebuild_line_at(lanes[1].line.tail_pos)
        local rebuild = core.get_us_time() - start
        start = core.get_us_time()
        conveyor.save()
        local persist = core.get_us_time() - start
        local indexed, lines = 0, 0
        for _ in pairs(conveyor.node_to_line) do indexed = indexed + 1 end
        for _ in pairs(conveyor.lines) do lines = lines + 1 end
        eq(indexed, count * 100, "position index at scale")
        eq(lines, count, "independent lines at scale")
        log(("T%d %d nodes lines=%d lifts=0 index=%d additional_setup=%.3f ms rebuild=%.3f ms save=%.3f ms"):format(
            tier, count * 100, lines, indexed, setup / 1000, rebuild / 1000, persist / 1000))
        phase("idle", count, function()
            populate(false)
            phase("supplied", count, function()
                populate(true)
                phase("blocked full", count, function()
                    advance(index + 1)
                end)
            end)
        end)
    end
    advance(1)
end

function cases.machines()
    local mb = luantorio.multiblock
    local expected, outputs = {}, {}
    local function expect_input(owner, list, item_name)
        expected[#expected + 1] = {pos = owner, list = list, name = item_name}
    end
    local function deliver(owner, inventory, endpoint, face, input)
        local pos = vector.add(endpoint, face)
        path({pos}, endpoint, 2)
        eq(storage.insert(pos, input, 1), 0, "queued for " .. inventory)
        expect_input(owner, inventory, input)
    end
    local function take_output(owner, inventory, endpoint, face, output)
        local pos = vector.add(endpoint, face)
        local dest = vector.add(pos, face)
        cache(dest)
        path({pos}, dest, 2)
        core.get_meta(owner):get_inventory():set_stack(inventory, 1, output)
        outputs[#outputs + 1] = {pos = dest, name = output}
    end
    local singles = {
        {"constructor", "default:steel_ingot", prefix .. "iron_plate"},
        {"electric_crusher", "default:stone", "default:cobble"},
        {"electric_smelter", prefix .. "iron_dust", "default:steel_ingot"},
    }
    for i, recipe in ipairs(singles) do
        local pos = place(p(i * 8, 0, 0), prefix .. recipe[1])
        local node = core.get_node(pos)
        if i == 1 then core.get_meta(pos):set_string("recipe_id", "iron_plate") end
        deliver(pos, "src", pos, conveyor.get_machine_face_dir(node, "left"), recipe[2])
        take_output(pos, "dst", pos, conveyor.get_machine_face_dir(node, "right"), recipe[3])
    end

    local coal, steel = "default:coal_lump", "default:steel_ingot"
    local structures = {
        {"coke_oven_controller", {src = coal}, prefix .. "coal_coke"},
        {"alloy_furnace_controller", {src_a = steel, src_b = prefix .. "coal_coke"}, prefix .. "steel_ingot"},
        {"coal_power_plant_controller", {fuel = coal}},
        {"assembler_controller", {src_a = prefix .. "steel_shaft", src_b = prefix .. "reinforced_plate"}, prefix .. "rotor"},
    }
    for i, recipe in ipairs(structures) do
        local pos = place(p(i * 11, 0, 16), prefix .. recipe[1])
        for _, part in ipairs(mb.validate(pos).members) do
            if part.role ~= "air" and part.role ~= "controller" then
                place(part.pos, part.nodes[1], part.direction and facing(part.direction))
            end
        end
        assert(mb.form(pos))
        for _, port in ipairs(mb.get_ports(pos)) do
            if port.role == "item_input" then
                assert(port.inventory)
                local name = assert(recipe[2][port.inventory])
                eq(storage.insert(port.pos, name, 1, vector.add(port.pos, vector.new(0, 1, 0))), 1,
                    "invalid face cannot reach formed inventory")
                deliver(pos, port.inventory, port.pos, port.direction, name)
            elseif port.role == "item_output" then
                take_output(pos, port.inventory, port.pos, port.direction, recipe[3])
            end
        end
    end

    local generator = place(p(38, 0, 0), prefix .. "solid_generator")
    deliver(generator, "fuel", generator, conveyor.get_machine_face_dir(core.get_node(generator), "back"), coal)
    local forge = place(p(50, 0, 0), prefix .. "forge")
    local feeder = p(49, 0, 0)
    local rejected = path({feeder}, forge, 2)
    eq(storage.insert(feeder, steel, 1), 0, "manual-only Forge routing probe")

    local box = place(p(60, 0, 0), prefix .. "strongbox")
    local customized = ItemStack(steel)
    customized:get_meta():set_string("origin", "verification")
    core.get_meta(box):get_inventory():set_stack("main", 1, customized)
    cache(p(62, 0, 0))
    path({p(61, 0, 0)}, p(62, 0, 0), 2)
    core.after(.75, function()
        for _, entry in ipairs(expected) do
            local stack = core.get_meta(entry.pos):get_inventory():get_stack(entry.list, 1)
            assert(stack:equals(ItemStack(entry.name)), entry.list .. " received incorrect T2 delivery")
        end
        for _, output in ipairs(outputs) do
            local _, name, count = storage.get_cache_network(output.pos)
            eq(name, output.name, "T2 output routed to storage")
            eq(count, 1, "T2 output count")
        end
        eq(queue_count(rejected), 1, "Forge still rejects automated inputs")
        assert(core.get_meta(box):get_inventory():get_stack("main", 1):equals(customized))
        log("T2 belts reach existing electric machines, generator and formed ports while retaining custom and Forge stacks")
        done()
    end)
end

local function run()
    local low, high = p(-16, -5, -16), p(112, 12, suite == "scale" and 205 or 55)
    core.emerge_area(low, high, function(_, _, left)
        if left ~= 0 then return end
        for x = low.x, high.x, 16 do
            for z = low.z, high.z, 16 do assert(core.forceload_block(vector.new(x, origin.y, z), true)) end
        end
        core.after(suite == "restart" and saved:get_string("fixtures") ~= "" and 0 or .75, assert(cases[suite]))
    end)
end
core.after(0, run)
