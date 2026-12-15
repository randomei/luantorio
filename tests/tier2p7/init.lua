local mb, energy, fluid = luantorio.multiblock, luantorio.energy, luantorio.fluids
local transfer, network = luantorio.fluid_transfer, luantorio.fluid_network
local plant = luantorio.coal_power_plant
local suite = core.settings:get("tier2p7_test_suite")
local saved = core.get_mod_storage()
local prefix = "luantorio:"
local controller = prefix .. "coal_power_plant_controller"
local coal, steel = "default:coal_lump", "default:steel_ingot"
local mv, lv, pipe = prefix .. "cable_mv", prefix .. "cable_lv", prefix .. "brass_pipe"
local name = core.get_current_modname()
local origin = vector.new(0, 1000, 0)
local function p(x, y, z) return vector.offset(origin, x, y, z) end
local function log(message) core.log("action", "TIER2P7 TEST " .. message) end
local function equal(actual, expected, message)
    assert(actual == expected, ("%s expected %s, got %s"):format(message, tostring(expected), tostring(actual)))
end
local function done(message)
    log("PASS " .. (message or ("suite " .. suite)))
    core.request_shutdown("Tier2p7 fixture finished", false, 0)
end
local function place(pos, id, rotation)
    core.set_node(pos, {name = id, param2 = rotation or 0})
    return pos
end
local function direction_param(dir) return core.dir_to_facedir(vector.multiply(dir, -1)) end
local function fe(pos) return core.get_meta(pos):get_int("energy") end

local obstacle_name = name .. ":obstacle"
core.register_entity(obstacle_name, {
    initial_properties = {
        visual = "sprite", textures = {"blank.png"}, physical = true, static_save = true,
        collisionbox = {-.12, -.10, -.12, .12, .10, .12},
    },
})
local sink = name .. ":mv_load"
core.register_node(sink, {description = "MV test load", tiles = {"default_steel_block.png"}})
energy.register_node(sink, {tier = 2, role = "consumer", capacity = 64000, max_input = 320, max_output = 0})

local mini_controller = name .. ":mini_controller"
local mini_formed = name .. ":mini_formed"
local mini_alt_formed = name .. ":mini_alt_formed"
core.register_node(mini_controller, {tiles = {"default_steel_block.png"}, paramtype2 = "facedir"})
for _, id in ipairs({mini_formed, mini_alt_formed}) do
    core.register_node(id, {tiles = {"default_steel_block.png"}, paramtype2 = "facedir"})
end
mb.register_structure({
    id = "tier2p7_visual_alternatives", version = 1, description = "Visual alternative fixture",
    controller = mini_controller, layers = {{"BC"}},
    symbols = {B = {role = "casing", nodes = {"default:steelblock", "default:copperblock"}}},
    formed_variants = {
        {offset = vector.new(-1, 0, 0), base_node = "default:steelblock", formed_node = mini_formed},
        {offset = vector.new(-1, 0, 0), base_node = "default:copperblock",
            formed_node = mini_alt_formed, rotation_offset = 1},
    },
})

local function build(pos, rotation, skip_form)
    place(pos, controller, rotation)
    local report = mb.validate(pos)
    equal(#report.members, 27, "checked footprint")
    local test = {pos = pos, parts = report.members, ports = {}}
    for _, member in ipairs(report.members) do
        if member.role ~= "air" and member.role ~= "controller" then
            local param = member.direction and direction_param(member.direction)
                or (member.char == "S" and 7 or 0)
            place(member.pos, member.nodes[1], param)
            if member.port_id then
                member.outside = vector.add(member.pos, member.direction)
                test.ports[member.port_id] = member
            end
        end
    end
    if not skip_form then
        local ok, reason = mb.form(pos, "test")
        assert(ok, tostring(reason))
    end
    return test
end

local function seed(pos, count, water, energy_fe, remaining, disabled)
    local meta = core.get_meta(pos)
    meta:get_inventory():set_stack("fuel", 1, count > 0 and coal .. " " .. count or "")
    local before = fluid.get_amount(pos, "water")
    if before > 0 then equal(fluid.extract(pos, "water", "water", before, {kind = "internal"}), before, "reset Water") end
    if water > 0 then equal(fluid.insert(pos, "water", "water", water, {kind = "internal"}), 0, "seed Water") end
    meta:set_int("energy", energy_fe)
    meta:set_int("coal_plant_remaining", remaining)
    meta:set_int("coal_plant_disabled", disabled and 1 or 0)
end

local function expect(pos, values, label)
    local s = plant.view(pos)
    local got = {s.count, s.tank.amount, s.stored, s.remaining}
    for i, value in ipairs(values) do equal(got[i], value, label .. " resource " .. i) end
    log(label .. " " .. table.concat(got, "/"))
end

local function shaped_recipe()
    local recipe = {
        "reinforced_plate", "induction_coil", "reinforced_plate", "brass_bushing", "steel_shaft",
        "steel_impeller", "brass_tube", "stamped_refractory_casing", "brass_tube",
    }
    for i, id in ipairs(recipe) do recipe[i] = ItemStack(prefix .. id) end
    equal(core.get_craft_result({method = "normal", width = 3, items = recipe}).item:get_name(),
        controller, "shaped controller recipe")
end

local function check_appearance(test, formed)
    local count = 0
    for _, member in ipairs(test.parts) do
        local node = core.get_node(member.pos)
        if member.role == "air" then
            equal(node.name, "air", "actual required air")
        else
            local base = member.nodes[1]
            equal(mb.base_node(node.name), base, "construction identity")
            if formed then
                local def = core.registered_nodes[node.name]
                equal(def.drawtype, "mesh", "drawtype")
                equal(def.drop, base, "drops construction block")
                equal(def.groups.not_in_creative_inventory, 1, "hidden")
                assert(#core.get_node_boxes("selection_box", member.pos, node) > 0)
                for _, box in ipairs(core.get_node_boxes("collision_box", member.pos, node)) do
                    for _, value in ipairs(box) do assert(math.abs(value) <= .501, "collider exceeds cell") end
                end
                count = count + 1
            else
                equal(node.name, base, "construction appearance")
                if member.char == "S" then equal(node.param2, 7, "original casing orientation") end
                if member.direction then equal(node.param2, direction_param(member.direction), "original port orientation") end
            end
        end
    end
    if formed then equal(count, 24, "formed mesh members") end
end

local function lifecycle()
    shaped_recipe()
    local mini = place(p(17, 0, 7), mini_controller, 3)
    local casing = vector.add(mini, mb.rotate_offset(vector.new(-1, 0, 0), 3))
    place(casing, "default:copperblock", 7)
    assert(mb.form(mini))
    equal(core.get_node(casing).name, mini_alt_formed, "selected actual casing")
    equal(core.get_node(casing).param2, 0, "formed rotation adjustment")
    assert(mb.unform(mini))
    equal(core.get_node(casing).name, "default:copperblock", "restore exact alternative")
    equal(core.get_node(casing).param2, 7, "restore exact alternative orientation")

    local fail = build(p(17, 0, 13), 0, true)
    local swap = core.swap_node
    core.swap_node = function(where, node)
        if node.name == controller .. "_formed" then error("injected mesh replacement failure") end
        return swap(where, node)
    end
    local ok, why = mb.form(fail.pos)
    core.swap_node = swap
    assert(not ok and why == "visual_mismatch", "failed formation went live")
    check_appearance(fail, false)
    assert(not mb.get_port(fail.ports.power.pos))
    assert(mb.form(fail.pos))
    log("alternative casing and formation rollback passed")

    for rotation = 0, 3 do
        local test = build(p(rotation * 7, 0, 0), rotation)
        check_appearance(test, true)
        local pos = test.pos
        local generation = mb.get_instance(pos).generation
        equal(select(2, mb.form(pos)), "already_formed", "idempotent formation")
        equal(mb.get_instance(pos).generation, generation, "no rebind on idempotent formation")
        for id, member in pairs(test.ports) do
            local current = assert(mb.get_port(member.pos))
            equal(current.port_id, id, "formed port ID")
            assert(vector.equals(current.direction, member.direction))
            equal(select(2, mb.rotate(member.pos)), "restoration_pending", "reject formed port rotation")
        end
        equal(select(2, mb.rotate(pos)), "restoration_pending", "reject formed controller rotation")
        assert(mb.set_active(pos, true))
        equal(core.get_node(pos).name, controller .. "_active", "active appearance")
        assert(mb.set_active(pos, false))
        equal(core.get_node(pos).name, controller .. "_formed", "formed idle appearance")
        assert(mb.unform(pos))
        check_appearance(test, false)
    end

    local test = build(p(0, 0, 10), 0)
    local pos = test.pos
    seed(pos, 4, 17, 2000, 8, true)
    local water = test.ports.water_input
    local wrong = core.get_node(water.pos)
    local meta = core.get_meta(water.pos)
    meta:set_int("mb_visual_generation", meta:get_int("mb_visual_generation") + 1)
    assert(not mb.get_port(water.pos), "stale binding bypassed port validation")
    meta:set_int("mb_visual_generation", mb.get_instance(pos).generation)
    local original = core.get_node_or_nil
    core.get_node_or_nil = function(where)
        if vector.equals(where, water.pos) then return nil end
        return original(where)
    end
    equal(mb.refresh(pos), "suspended", "unavailable member suspends")
    assert(not mb.get_port(test.ports.power.pos))
    core.get_node_or_nil = original
    equal(core.get_node(water.pos).name, wrong.name, "suspension retains mesh")
    core.swap_node(water.pos, {name = water.nodes[1], param2 = direction_param(water.direction)})
    equal(mb.refresh(pos), "formed", "partial saved transformation reconciled")
    check_appearance(test, true)
    local obstruction = p(.43, -.87, 10.44)
    local entity = assert(core.add_entity(obstruction, obstacle_name))
    local blocked = p(0, -1, 10)
    local broken = test.ports.coal_input.pos
    core.remove_node(broken)
    equal(mb.get_state(pos), "invalid", "damage invalidates immediately")
    assert(not mb.get_port(test.ports.power.pos))
    expect(pos, {4, 17, 2000, 8}, "damage preserves resources")
    equal(core.get_node(broken).name, "air", "damage does not recreate blocks")
    equal(core.get_node(blocked).name, prefix .. "coal_power_plant_foundation_front", "collision restoration deferred")
    equal(core.get_node(pos).name, controller, "safe members restore immediately")
    entity:remove()
    assert(mb.unform(pos))
    place(blocked, "default:stone")
    core.after(1, function()
        equal(core.get_node(blocked).name, "default:stone", "deferred cleanup leaves replacement alone")
        local rejected = build(p(8, 0, 10), 0, true)
        local part = rejected.ports.power
        place(part.pos, prefix .. "coal_power_plant_mv_connector")
        assert(not mb.form(rejected.pos), "orphan variant passed formation")
        assert(not mb.get_port(part.pos), "orphan variant exposed a live endpoint")
        local air = p(9, 1, 10)
        place(air, "default:stone")
        local report = mb.validate(rejected.pos)
        local found = false
        for _, error in ipairs(report.errors) do if error.code == "blocked_space" then found = true end end
        assert(found, "required air diagnostic missing")
        done()
    end)
end

local function check_maintenance(pos)
    local forms = {}
    local show, close = core.show_formspec, core.close_formspec
    core.show_formspec = function(name, form, spec) forms[name] = {name = form, spec = spec} end
    core.close_formspec = function() end
    local function viewer(name)
        return {
            get_player_name = function() return name end,
            get_pos = function() return pos end,
            get_wielded_item = function() return ItemStack("default:pick_steel") end,
        }
    end
    local a, b = viewer("tier2p7_a"), viewer("tier2p7_b")
    local function submit(player, fields)
        local form = forms[player:get_player_name()].name
        for _, fn in ipairs(core.registered_on_player_receive_fields) do
            if fn(player, form, fields) then return end
        end
        error("No handler accepted maintenance form")
    end
    mb.ui.open(pos, a, true)
    assert(mb.unform(pos))
    submit(a, {confirm_recover = true})
    equal(fe(pos), 840, "stale session from formed structure leaves FE intact")
    mb.ui.open(pos, a, true)
    mb.ui.open(pos, b, true)
    submit(a, {cancel = true})
    submit(b, {confirm_cancel = true})
    equal(plant.view(pos).remaining, 5, "no cross-viewer fuel confirmation")
    submit(a, {confirm_cancel = true})
    equal(plant.view(pos).remaining, 0, "confirmed cancellation")
    equal(plant.view(pos).count, 3, "cancellation never refunds Coal")
    submit(a, {recover = true})
    submit(b, {confirm_recover = true})
    equal(fe(pos), 840, "no cross-viewer FE confirmation")
    submit(a, {confirm_recover = true})
    equal(fe(pos), 0, "confirmed FE disposal")
    local can_dig = core.registered_nodes[controller].can_dig
    assert(not can_dig(pos, a), "Water and Coal prevent dismantling")
    assert(mb.ui.can_take(pos, a))
    core.show_formspec, core.close_formspec = show, close
    log("confirmed maintenance, independent viewers, stale forms and dismantling passed")
end

local function generation()
    local test = build(p(0, 0, 0), 0)
    local pos = test.pos
    local catch_up = mb.get_definition("coal_power_plant").callbacks.on_catch_up
    local offline = {
        {{20, 100, 0, 0}, 600, {15, 50, 16000, 0}},
        {{10, 13, 0, 0}, 600, {8, 0, 4160, 7}},
        {{4, 20, 1000, 6}, 8, {3, 12, 3560, 8}},
        {{10, 100, 15000, 0}, 600, {9, 97, 15960, 7}},
        {{0, 10, 0, 4}, 100, {0, 6, 1280, 0}},
        {{4, 20, 1000, 5, true}, 86400, {4, 20, 1000, 5}},
    }
    for i, case in ipairs(offline) do
        seed(pos, unpack(case[1]))
        catch_up(pos, case[2])
        expect(pos, case[3], "catch-up " .. string.char(64 + i))
        equal(core.get_node(pos).name, controller .. "_formed", "catch-up does not animate")
    end

    local input = test.ports.coal_input
    for _, item in ipairs({prefix .. "coal_coke", prefix .. "coal_dust", "default:wood", "default:stick", steel}) do
        seed(pos, 0, 0, 0, 0)
        equal(mb.insert_stack(input.pos, ItemStack(item), input.outside):get_count(), 1, "reject non-Coal")
    end
    equal(mb.insert_stack(input.pos, ItemStack(coal), p(-1, 0, -1)):get_count(), 1, "reject side entry")
    equal(mb.insert_stack(input.pos, ItemStack(coal), input.outside):get_count(), 0, "accept Coal")
    equal(fluid.insert(pos, "water", "creosote", 1, {kind = "internal"}), 1, "Water-only tank")
    log("fuel filtering and declared faces passed")

    local samples = {
        {{5, 20, 0, 0}, {4, 19, 320, 9}, 1},
        {{1, 10, 0, 0}, {0, 0, 3200, 0}, 10},
        {{5, 0, 640, 8}, {5, 0, 640, 8}, 1},
        {{5, 20, 15700, 4}, {5, 20, 15700, 4}, 1},
        {{5, 20, 15680, 4}, {5, 19, 16000, 3}, 1},
    }
    local function finish_live()
        -- Fault after a real, short Water extraction leaves all four balances unchanged.
        seed(pos, 5, 20, 600, 0)
        local extraction = fluid.extract
        fluid.extract = function(where, id, kind, amount, context)
            return extraction(where, id, kind, amount - 1, context)
        end
        catch_up(pos, 2)
        fluid.extract = extraction
        expect(pos, {5, 20, 600, 0}, "partial extraction rollback")

        seed(pos, 5, 20, 600, 0)
        local get_meta = core.get_meta
        local injected = false
        core.get_meta = function(where)
            local real = get_meta(where)
            if not vector.equals(where, pos) then return real end
            return setmetatable({}, {__index = function(_, key)
                return function(_, ...)
                    if key == "set_int" and (...) == "coal_plant_remaining" and not injected then
                        injected = true
                        error("injected late fuel write failure")
                    end
                    return real[key](real, ...)
                end
            end})
        end
        catch_up(pos, 2)
        core.get_meta = get_meta
        assert(injected)
        expect(pos, {5, 20, 600, 0}, "late fuel-state write rollback")

        seed(pos, 3, 20, 1000, 5)
        plant.enable(pos, false)
        local power = test.ports.power
        local load = vector.add(power.outside, power.direction)
        place(power.outside, mv)
        place(load, sink)
        energy.on_node_placed(load)
        local before = fe(load)
        local checked = false
        energy.register_after_cycle(function()
            if checked or fe(load) == before then return end
            checked = true
            local ok, err = pcall(function()
                equal(fe(load) - before, 160, "maximum per MV cycle")
                equal(fe(power.pos), 0, "port owns no FE")
                expect(pos, {3, 20, 840, 5}, "live F")
                equal(energy.get_transfer_rate(power.pos), -320, "actual output")
                equal(energy.get_grid(power.pos).last_generation, 0, "disabled generation rate")
            end)
            if ok then
                core.after(0, function()
                    check_maintenance(pos)
                    done()
                end)
            else
                core.after(0, error, err)
            end
        end)
        core.after(4, function() assert(checked, "no MV delivery") end)
    end
    local function start(i)
        local case = samples[i]
        if not case then finish_live(); return end
        core.get_node_timer(pos):stop()
        seed(pos, unpack(case[1]))
        plant.enable(pos, true)
        local started = core.get_us_time()
        local function check()
            local info = plant.view(pos)
            local elapsed = (core.get_us_time() - started) / 1000000
            local unchanged = case[1][3] == case[2][3]
            if ((unchanged and elapsed < 1.5) or (not unchanged and info.stored < case[2][3]))
                    and elapsed < case[3] + 4 then
                core.after(.08, check)
                return
            end
            core.get_node_timer(pos):stop()
            expect(pos, case[2], "live " .. string.char(64 + i))
            start(i + 1)
        end
        core.after(.08, check)
    end
    start(1)
end

local function automation()
    local one = build(p(0, 0, 0), 0)
    -- Face the second plant in the opposite direction so its Water inlet shares the western branch.
    local two = build(p(-7, 0, 4), 2)
    seed(one.pos, 0, 0, 0, 0)
    seed(two.pos, 30, 0, 0, 0)
    local inv = core.create_detached_inventory(name .. "_startup", {})
    inv:set_size("main", 1)
    inv:set_stack("main", 1, "bucket:bucket_water")
    local player = {
        is_player = function() return true end,
        get_player_name = function() return "tier2p7_test" end,
        get_pos = function() return one.pos end,
        get_inventory = function() return inv end,
        get_wield_list = function() return "main" end,
        get_wield_index = function() return 1 end,
        get_wielded_item = function() return inv:get_stack("main", 1) end,
    }
    local original_is_player = core.is_player
    core.is_player = function(obj) return obj == player or original_is_player(obj) end
    core.set_player_privs("tier2p7_test", {interact = true})
    local exchanged = fluid.ui.exchange(one.pos, "water", player, true)
    core.is_player = original_is_player
    assert(exchanged)
    equal(inv:get_stack("main", 1):get_name(), "bucket:bucket_empty", "startup returns empty bucket")
    equal(fluid.get_amount(one.pos, "water"), 10, "startup receives exactly one bucket")
    local source = p(-4, 0, 0)
    local belt = p(-2, 0, 0)
    place(source, prefix .. "cache")
    equal(luantorio.storage.insert(source, coal, 30), 0, "Coal Cache stocked")
    place(p(-3, 0, 0), prefix .. "conveyor", direction_param(vector.new(1, 0, 0)))
    place(belt, prefix .. "conveyor", direction_param(vector.new(1, 0, 0)))
    luantorio.conveyor.rebuild_line_at(belt)
    local plant_transformer = p(3, 0, 5)
    place(plant_transformer, prefix .. "transformer_mv_lv_controller")
    for _, member in ipairs(mb.validate(plant_transformer).members) do
        if member.port_id then place(member.pos, member.nodes[1], direction_param(member.direction)) end
    end
    assert(mb.form(plant_transformer))
    for z = 3, 5 do place(p(1, 0, z), mv) end

    -- Pump at (-4,0,4) faces north in this layout and takes the source from behind.
    local pump = p(-4, 0, 4)
    place(p(-4, 0, 5), "default:water_source")
    place(pump, prefix .. "water_pump_lv")
    for x = -2, -5, -1 do place(p(x, 0, 2), pipe) end
    place(p(-4, 0, 3), pipe)
    for x = 5, 7 do place(p(x, 0, 5), lv) end
    place(p(7, 1, 5), lv)
    for x = -4, 7 do place(p(x, 1, 6), lv) end
    for z = 4, 6 do place(p(-4, 1, z), lv) end

    energy.on_node_placed(p(1, 0, 3))
    energy.on_node_placed(p(5, 0, 5))
    transfer.touch(pump)
    local samples, start_time = {pump = 0, one = 0, two = 0}, core.get_us_time()
    local rates, initial, measured = 0, false, false
    core.register_globalstep(function(dtime)
        if measured or core.get_us_time() - start_time < 3500000 then return end
        if not initial then
            initial = true
            assert(plant.view(one.pos).count > 0 or plant.view(one.pos).remaining > 0, "no conveyor Coal")
            assert(fe(plant_transformer) > 0, "the transformer did not charge from manual Water")
        end
        local elapsed = (core.get_us_time() - start_time) / 1000000
        local one_stats = transfer.device_statistics(one.ports.water_input.pos)
        local two_stats = transfer.device_statistics(two.ports.water_input.pos)
        samples.pump = samples.pump + transfer.device_statistics(pump).production * dtime
        samples.one = samples.one + one_stats.throughput * dtime
        samples.two = samples.two + two_stats.throughput * dtime
        local grid = energy.get_grid(one.ports.power.pos)
        rates = math.max(rates, grid and grid.last_generation or 0)
        if elapsed < 33.5 then return end
        assert(samples.one > 0 and samples.two > 0 and samples.pump > 0, "no shared Water deliveries")
        assert(samples.pump / 30 > 1.65, "pump did not approach sustained 2 L/s")
        assert(rates <= 320 and rates > 0, "one-second batch overreported energy")
        log(("30 s averages pump=%.2f L/s first=%.2f L/s second=%.2f L/s; tank levels %d/%d L"):format(
            samples.pump / 30, samples.one / 30, samples.two / 30,
            fluid.get_amount(one.pos, "water"), fluid.get_amount(two.pos, "water")))
        log(("manual Water powered transformer and LV pump; max MV production sample %.0f FE/s"):format(rates))
        measured = true
        plant.enable(one.pos, false)
        plant.enable(two.pos, false)
        local before = fluid.get_amount(two.pos, "water")
        equal(fluid.insert(two.pos, "water", "water", 100 - before, {kind = "internal"}), 0, "fill second tank")
        local port = one.ports.water_input
        local resource = assert(fluid.resolve(network.neighbor(port.pos, port.direction)))
        resource.write("water", resource.capacity)
        core.after(.75, function()
            equal(transfer.device_statistics(port.pos).throughput, 4, "maximum automated Water intake")
            equal(fluid.get_amount(two.pos, "water"), 100, "Water capacity")
            log("automated Water intake reached 4 L/s from a stocked pipe")
            done()
        end)
    end)
end

local function restart()
    local pos, orphan = p(0, 0, 0), p(10, 0, 0)
    if saved:get_string("checkpoint") == "" then
        local test = build(pos, 3)
        seed(pos, 8, 42, 1000, 4)
        local key = mb.get_instance(pos)
        saved:set_string("instance", key.id)
        saved:set_int("generation", key.generation)
        saved:set_string("uid", core.get_meta(pos):get_string("mb_uid"))
        -- Partial persistence with an intact original node and intact saved binding.
        local part = test.ports.water_input
        core.register_on_shutdown(function()
            core.swap_node(part.pos, {name = part.nodes[1], param2 = direction_param(part.direction)})
            core.get_meta(pos):set_string("mb_accounted_at", "")
        end)
        build(orphan, 0)
        seed(orphan, 1, 77, 322, 6, true)
        core.add_entity(p(10.43, -.87, .44), obstacle_name)
        assert(mb.unform(orphan))
        equal(core.get_node(p(10, -1, 0)).name, prefix .. "coal_power_plant_foundation_front",
            "released pending visual survived into save")
        saved:set_string("checkpoint", "saved")
        done("restart saved")
    else
        local instance = assert(mb.get_instance(pos))
        equal(instance.id, saved:get_string("instance"), "instance across restart")
        equal(instance.generation, saved:get_int("generation"), "generation across restart")
        equal(core.get_meta(pos):get_string("mb_uid"), saved:get_string("uid"), "placement UID across restart")
        equal(mb.refresh(pos), "formed", "reconcile partially saved mesh on restart")
        assert(mb.is_operational(pos))
        local count = 0
        for _, member in ipairs(mb.get_members(pos)) do
            if member.role ~= "air" then
                equal(core.registered_nodes[core.get_node(member.pos).name].drawtype, "mesh", "recovered mesh")
                count = count + 1
            end
        end
        equal(count, 24, "all recovered pieces")
        expect(pos, {8, 42, 1000, 4}, "persisted formed resources")
        expect(orphan, {1, 77, 322, 6}, "persisted released resources")
        equal(mb.get_state(orphan), "unformed", "persisted release")
        for entity in core.objects_in_area(p(9, -2, -1), p(12, 1, 2)) do
            local lua = entity:get_luaentity()
            if lua and lua.name == obstacle_name then entity:remove() end
        end
        local part = mb.get_ports(pos)[1].pos
        local node_at = core.get_node_or_nil
        core.get_node_or_nil = function(where)
            if vector.equals(where, part) then return nil end
            return node_at(where)
        end
        equal(mb.refresh(pos), "suspended", "test world-time catch-up through scheduler")
        local accounted = tonumber(core.get_meta(pos):get_string("mb_accounted_at"))
        core.after(3.3, function()
            core.get_node_or_nil = node_at
            equal(core.get_node(p(10, -1, 0)).name, prefix .. "industrial_casing", "deferred restoration after restart")
            local seconds = core.get_gametime() - accounted
            assert(seconds >= 2 and seconds <= 5, "unexpected test game-time interval")
            equal(mb.refresh(pos), "formed", "resume catch-up")
            local used = math.ceil(math.max(0, seconds - 4) / 10)
            expect(pos, {8 - used, 42 - seconds, 1000 + 320 * seconds, 4 + 10 * used - seconds},
                "automatic catch-up from " .. seconds .. " world seconds")
            equal(core.get_node(pos).name, controller .. "_formed", "automatic catch-up stays visually idle")
            done()
        end)
    end
end

local function scale()
    local pos = {}
    local function measure(n, what, fn)
        local start = core.get_us_time()
        for i = 1, n do fn(i) end
        log(("%d plants %s %.2f ms"):format(n, what, (core.get_us_time() - start) / 1000))
    end
    for _, n in ipairs({1, 10, 100}) do
        for i = 1, n do
            pos[i] = p(((i - 1) % 10) * 5, 0, math.floor((i - 1) / 10) * 5)
            build(pos[i], 0, true)
        end
        measure(n, "form", function(i) assert(mb.form(pos[i])) end)
        measure(n, "verify", function(i) assert(mb.is_operational(pos[i])) end)
        for i = 1, n do seed(pos[i], 5, 50, 0, 0) end
        measure(n, "generation", function(i)
            core.registered_nodes[core.get_node(pos[i]).name].on_timer(pos[i], 1)
        end)
        measure(n, "unform", function(i) assert(mb.unform(pos[i])) end)
    end
    done()
end

local cases = {lifecycle = lifecycle, generation = generation, automation = automation, restart = restart, scale = scale}
core.after(0, function()
    local low, high = p(-9, -3, -3), p(suite == "scale" and 48 or 25, 4, suite == "scale" and 48 or 15)
    core.emerge_area(low, high, function(_, _, left)
        if left ~= 0 then return end
        for x = math.floor(low.x / 16) * 16, high.x, 16 do
            for z = math.floor(low.z / 16) * 16, high.z, 16 do
                assert(core.forceload_block(vector.new(x, origin.y, z), true))
            end
        end
        core.after(.75, cases[suite])
    end)
end)
