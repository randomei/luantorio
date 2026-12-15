local mb, machine, registry = luantorio.multiblock, luantorio.assembler, luantorio.recipes
local energy, storage, conveyor = luantorio.energy, luantorio.storage, luantorio.conveyor
local suite = core.settings:get("tier2p8_test_suite")
local saved = core.get_mod_storage()
local prefix = "luantorio:"
local controller = prefix .. "assembler_controller"
local origin = vector.new(0, 1000, 0)
local function p(x, y, z) return vector.offset(origin, x, y, z) end
local function log(message) core.log("action", "TIER2P8 TEST " .. message) end
local function equal(actual, expected, message)
    assert(actual == expected, ("%s expected %s, got %s"):format(message, tostring(expected), tostring(actual)))
end
local function done(message)
    log("PASS " .. (message or ("suite " .. suite)))
    core.request_shutdown("Tier2p8 fixture finished", false, 0)
end
local function place(pos, name, rotation)
    core.set_node(pos, {name = name, param2 = rotation or 0})
    return pos
end
local function facing(dir) return core.dir_to_facedir(vector.multiply(dir, -1)) end
local function node_def(pos) return core.registered_nodes[core.get_node(pos).name] end
local function meta(pos) return core.get_meta(pos) end
local function inv(pos) return meta(pos):get_inventory() end
local function stack(pos, list) return inv(pos):get_stack(list, 1) end
local function fe(pos) return meta(pos):get_int("energy") end
local function work(pos) return meta(pos):get_int("work_progress") end
local function tick(pos, elapsed)
    return node_def(pos).on_timer(pos, elapsed or 1)
end

local function build(pos, rotation, base, skip_form)
    place(pos, base or controller, rotation)
    local test = {pos = pos, parts = mb.validate(pos).members, ports = {}}
    for _, m in ipairs(test.parts) do
        if m.role ~= "air" and m.role ~= "controller" then
            local param = m.direction and facing(m.direction) or 7
            place(m.pos, m.nodes[1], param)
        end
        if m.port_id then
            m.outside = vector.add(m.pos, m.direction)
            test.ports[m.port_id] = m
        end
    end
    if not skip_form then
        local ok, reason = mb.form(pos)
        assert(ok, tostring(reason))
    end
    return test
end

local function seed(pos, id, batches, stored, output)
    machine.cancel(pos)
    meta(pos):set_string("recipe_id", id)
    local recipe = assert(registry.get_assembling(id))
    inv(pos):set_stack("src_a", 1, ItemStack({name = recipe.input_a.items[1], count = recipe.input_a.count * batches}))
    inv(pos):set_stack("src_b", 1, ItemStack({name = recipe.input_b.items[1], count = recipe.input_b.count * batches}))
    inv(pos):set_stack("dst", 1, output or "")
    meta(pos):set_int("energy", stored)
    return recipe
end

local expected = {
    {"rotor", "steel_shaft", 1, "reinforced_plate", 1, 1, 480},
    {"stator", "reinforced_plate", 1, "induction_coil", 2, 1, 640},
    {"electric_motor", "rotor", 1, "stator", 1, 1, 1200},
    {"bearing", "steel_shaft", 1, "brass_bushing", 1, 2, 480},
    {"gearbox", "electric_motor", 1, "steel_gear", 2, 1, 1000},
    {"printed_circuit_board", "insulating_substrate", 1, "electrum_wire", 2, 1, 600},
    {"contact_module", "electrum_wire", 1, "solder_wire", 1, 1, 480},
    {"basic_control_circuit", "printed_circuit_board", 1, "contact_module", 2, 1, 960},
    {"servo_motor", "electric_motor", 1, "basic_control_circuit", 1, 1, 1600},
}

local function test_registry()
    local catalog = registry.assembling
    equal(#catalog, #expected + 5, "initial catalog length")
    equal(catalog[#expected + 1].id, "diamond_drill_head", "drill head recipe follows the core components")
    for i, row in ipairs(expected) do
        local id, a, ca, b, cb, count, cost = unpack(row)
        local recipe = assert(registry.get_assembling(id))
        equal(catalog[i].id, id, "catalog registration order")
        equal(recipe.input_a.items[1], prefix .. a, "recipe input A")
        equal(recipe.input_a.count, ca, "recipe input A count")
        equal(recipe.input_b.items[1], prefix .. b, "recipe input B")
        equal(recipe.input_b.count, cb, "recipe input B count")
        equal(ItemStack(recipe.output):get_name(), prefix .. id, "recipe output")
        equal(ItemStack(recipe.output):get_count(), count, "recipe output count")
        equal(recipe.energy, cost, "recipe energy")
        assert(core.registered_items[prefix .. id])
        assert(not registry.get_constructing(id) and not registry.get_forging(id) and not registry.get_alloying(id))
        assert(not core.get_all_craft_recipes(prefix .. id), "unexpected alternate recipe")
    end
    catalog[1].input_a.items[1] = "invalid"
    catalog[1] = nil
    equal(registry.assembling[1].input_a.items[1], prefix .. "steel_shaft", "isolated catalog")
    local rotor = registry.get_assembling("rotor")
    rotor.energy = 1
    equal(registry.get_assembling("rotor").energy, 480, "isolated lookup")
    local template = registry.get_assembling("rotor")
    template.signature = nil
    for _, bad in ipairs({
        {id = "rotor"}, {id = ""}, {label = ""}, {energy = math.huge}, {energy = 0},
        {energy = 1.5}, {energy = 0/0}, {output = "missing:item"}, {output = prefix .. "rotor 100"},
        {output = prefix .. "rotor 65537"}, {output = prefix .. "rotor 0"},
        {input_a = {count = 1, items = {"missing:item"}}},
        {input_a = {count = 1, items = {}}},
        {input_a = {count = 0, items = {prefix .. "steel_shaft"}}},
        {input_a = {count = 100, items = {prefix .. "steel_shaft"}}},
        {input_a = {count = 1, items = {prefix .. "steel_shaft", prefix .. "steel_shaft"}}},
        {input_a = {count = 1, items = {[1] = prefix .. "steel_shaft", [3] = prefix .. "brass_bushing"}}},
        {input_c = {count = 1, items = {prefix .. "steel_shaft"}}},
    }) do
        local def = table.copy(template)
        def.id = "invalid_case"
        for field, value in pairs(bad) do def[field] = value end
        assert(not pcall(registry.register_assembling, def), "invalid recipe accepted")
    end
    log("all nine output registrations, recipes, exclusive production paths and validation cases")
end

local function lifecycle()
    test_registry()
    local grid = {"reinforced_plate", "electrum_wire", "reinforced_plate", "steel_gear", "reinforced_casing",
        "steel_shaft", "induction_coil", "insulating_substrate", "induction_coil"}
    for i, id in ipairs(grid) do grid[i] = ItemStack(prefix .. id) end
    equal(core.get_craft_result({method = "normal", width = 3, items = grid}).item:get_name(), controller, "shaped craft")
    local def = mb.get_definition("assembler")
    equal(#def.formed_variants, 16, "variant count")
    equal(def.max_catch_up, 86400, "catch-up cap")
    for rotation = 0, 3 do
        local pos = p(rotation * 7, 0, 0)
        local unit = build(pos, rotation, nil, true)
        local report = mb.validate(pos)
        equal(#report.members, 18, "footprint checks")
        equal(report.required_nodes, 16, "physical members")
        local casing = unit.parts[1]
        local original = core.get_node(casing.pos)
        core.remove_node(casing.pos)
        assert(not mb.form(pos), "missing casing")
        place(casing.pos, "default:dirt")
        assert(not mb.form(pos), "incorrect casing")
        place(casing.pos, original.name, original.param2)
        local input = unit.ports.input_a
        place(input.pos, input.nodes[1], (facing(input.direction) + 1) % 4)
        assert(not mb.form(pos), "wrong port orientation")
        place(input.pos, input.nodes[1], facing(input.direction))
        local air
        for _, part in ipairs(unit.parts) do if part.role == "air" then air = part.pos end end
        place(air, "default:stone")
        assert(not mb.form(pos), "required air obstruction")
        core.remove_node(air)
        local protection = core.is_protected
        core.is_protected = function(where) return vector.equals(where, air) end
        assert(not mb.form(pos, "test"), "protected air")
        core.is_protected = protection
        local uid = meta(pos):get_string("mb_uid")
        assert(mb.form(pos))
        equal(meta(pos):get_string("mb_uid"), uid, "identity after form")
        equal(meta(pos):get_string("recipe_id"), "rotor", "initial recipe")
        for _, part in ipairs(unit.parts) do
            local name = core.get_node(part.pos).name
            equal(mb.base_node(name), part.nodes[1], "base identity and reserved air")
            if part.role ~= "air" then
                local registered = core.registered_nodes[name]
                equal(registered.drop, part.nodes[1], "construction drop")
                equal(registered.groups.not_in_creative_inventory, 1, "hidden variant")
                assert(#core.get_node_boxes("selection_box", part.pos) > 0)
            end
        end
        for id, part in pairs(unit.ports) do
            local port = assert(mb.get_port(part.pos))
            equal(port.port_id, id, "port role")
            assert(vector.equals(port.direction, part.direction))
        end
        assert(mb.set_active(pos, true))
        equal(core.get_node(pos).name, controller .. "_active", "active appearance")
        equal(meta(pos):get_string("mb_uid"), uid, "active identity")
        assert(mb.unform(pos))
        for _, member in ipairs(unit.parts) do
            equal(core.get_node(member.pos).name, member.nodes[1], "restored node")
            if member.role == "casing" then equal(core.get_node(member.pos).param2, 7, "restored facedir") end
            if member.port_id then equal(core.get_node(member.pos).param2, facing(member.direction), "restored port") end
        end
    end

    local pos = p(0, 0, 0)
    local unit = build(pos, 0)
    local neighbor = place(p(2, 0, 0), controller)
    local claimed = false
    for _, problem in ipairs(mb.validate(neighbor).errors) do
        if problem.code == "already_claimed" then claimed = true end
    end
    assert(claimed and not mb.form(neighbor), "overlapping member reservation")
    assert(mb.is_operational(pos), "overlap changed the original structure")
    core.remove_node(neighbor)
    seed(pos, "rotor", 3, 500)
    tick(pos)
    local part = unit.ports.input_a
    core.remove_node(part.pos)
    equal(mb.get_state(pos), "invalid", "damage invalidation")
    assert(not mb.get_port(unit.ports.power.pos))
    equal(work(pos), 160, "damage preserves work")
    equal(fe(pos), 340, "damage preserves FE")
    equal(core.get_node(part.pos).name, "air", "missing node wasn't restored")
    place(part.pos, "default:dirt")
    assert(not mb.form(pos))
    equal(core.get_node(part.pos).name, "default:dirt", "replacement wasn't overwritten")
    place(part.pos, part.nodes[1], facing(part.direction))
    assert(mb.form(pos))
    tick(pos)
    equal(work(pos), 320, "repair resumes work")
    local old_uid = meta(pos):get_string("mb_uid")
    meta(pos):set_string("mb_uid", "replacement")
    tick(pos)
    equal(work(pos), 320, "identity change prevents a batch")
    equal(fe(pos), 180, "identity change prevents FE debit")
    meta(pos):set_string("mb_uid", old_uid)
    assert(mb.form(pos))
    local damaged = unit.ports.input_b
    core.swap_node(damaged.pos, {name = "default:dirt"})
    tick(pos)
    equal(mb.get_state(pos), "invalid", "timer revalidates unannounced damage")
    equal(fe(pos), 180, "unannounced damage prevents FE debit")
    assert(not mb.get_port(unit.ports.power.pos))
    place(damaged.pos, damaged.nodes[1], facing(damaged.direction))
    assert(mb.form(pos))
    assert(mb.unform(pos))
    tick(pos, 10000)
    equal(work(pos), 320, "unforming preserves work and stops timer")
    log("exact craft, validation, four rotations, visual identity, ports, damage, repair and release")
    done()
end

local function catch_up(pos, seconds)
    -- Use the real suspend, world-game-time accounting and resume paths.
    local blocks, game_time = core.compare_block_status, core.get_gametime
    core.get_gametime = function() return game_time() + 200000 end
    core.compare_block_status = function(where, status)
        if vector.equals(where, pos) then return false end
        return blocks(where, status)
    end
    equal(mb.refresh(pos), "suspended", "test suspension")
    core.compare_block_status = blocks
    meta(pos):set_string("mb_accounted_at", tostring(core.get_gametime() - seconds))
    equal(mb.refresh(pos), "formed", "test resumption")
    equal(mb.refresh(pos), "formed", "same time not replayed")
    core.get_gametime = game_time
end

local function progress(pos, amount, stored)
    local state = machine.view(pos)
    local recipe = assert(state.recipe)
    meta(pos):set_int("work_progress", amount)
    meta(pos):set_string("assembly_recipe_signature", recipe.signature)
    meta(pos):set_string("assembly_signature", core.write_json({recipe.signature, state.a:get_name(), state.b:get_name()}))
    meta(pos):set_int("energy", stored)
end

local function transactions(pos)
    local get_meta = core.get_meta
    for _, field in ipairs({"src_a", "src_b", "dst", "partial", "energy", "work_progress"}) do
        seed(pos, "bearing", 2, 777)
        progress(pos, 400, 777)
        local actual = get_meta(pos)
        local actual_inv = actual:get_inventory()
        local before = actual:to_table()
        local fired = false
        local function proxy(ref, overrides)
            return setmetatable(overrides, {
                __index = function(_, key) return function(_, ...) return ref[key](ref, ...) end end,
            })
        end
        local fake_inv = proxy(actual_inv, {
            set_stack = function(_, list, index, value)
                if not fired and (list == field or field == "partial" and list == "dst") then
                    fired = true
                    if field == "partial" then actual_inv:set_stack(list, index, prefix .. "bearing") end
                    return
                end
                actual_inv:set_stack(list, index, value)
            end,
        })
        local fake = proxy(actual, {
            get_inventory = function() return fake_inv end,
            set_int = function(_, key, value)
                if not fired and key == field then fired = true; return end
                actual:set_int(key, value)
            end,
        })
        core.get_meta = function(where) return vector.equals(pos, where) and fake or get_meta(where) end
        local ok, err = pcall(tick, pos)
        core.get_meta = get_meta
        assert(ok, err)
        assert(fired, "injected write wasn't attempted")
        equal(mb.get_state(pos), "invalid", "failed transaction invalidates")
        for _, list in ipairs({"src_a", "src_b", "dst"}) do
            assert(stack(pos, list):equals(ItemStack(before.inventory[list][1])), "inventory rollback " .. list)
        end
        for _, key in ipairs({"energy", "work_progress", "assembly_signature", "assembly_recipe_signature"}) do
            equal(meta(pos):get_string(key), before.fields[key], "metadata rollback " .. key)
        end
        assert(mb.form(pos))
    end
    log("six injected write faults stopped production and restored both sources, output, FE and work")
end

local function interface(pos)
    local forms, players = {}, {}
    local show, close, player_by_name, chat = core.show_formspec, core.close_formspec,
        core.get_player_by_name, core.chat_send_player
    core.show_formspec = function(name, form, spec) forms[name] = {form = form, spec = spec} end
    core.close_formspec = function() end
    core.get_player_by_name = function(name) return players[name] or player_by_name(name) end
    core.chat_send_player = function() end
    local function viewer(name)
        local player = {
            get_player_name = function() return name end,
            get_pos = function() return pos end,
            get_wielded_item = function() return ItemStack("default:pick_steel") end,
        }
        players[name] = player
        return player
    end
    local a, b = viewer("assembly_a"), viewer("assembly_b")
    local function submit(player, fields, form)
        form = form or forms[player:get_player_name()].form
        for _, fn in ipairs(core.registered_on_player_receive_fields) do
            if fn(player, form, fields) then return true end
        end
        return false
    end
    seed(pos, "rotor", 0, 900)
    for i = 1, 3 do
        registry.register_assembling({
            id = "test_catalog_" .. i, label = "Catalog extension " .. i, output = prefix .. "rotor",
            input_a = {items = {prefix .. "steel_shaft"}, count = 1},
            input_b = {items = {prefix .. "reinforced_plate"}, count = 1}, energy = 480,
        })
    end
    for _, player in ipairs({a, b}) do
        node_def(pos).on_rightclick(pos, core.get_node(pos), player, ItemStack(""))
    end
    assert(forms.assembly_a.form ~= forms.assembly_b.form)
    assert(forms.assembly_a.spec:find("recipe_" .. #registry.assembling, 1, true))
    assert(submit(a, {recipe_scroll = "CHG:100", shift_b = ""}))
    assert(forms.assembly_a.spec:find("vertical;recipe_scroll;100]", 1, true))
    assert(forms.assembly_b.spec:find("vertical;recipe_scroll;0]", 1, true))
    assert(forms.assembly_a.spec:find(";src_b]listring[current_player;main]", 1, true))
    assert(forms.assembly_b.spec:find(";src_a]listring[current_player;main]", 1, true))
    assert(submit(a, {recipe_3 = ""}))
    equal(meta(pos):get_string("recipe_id"), "electric_motor", "catalog selects the exact recipe")
    machine.ui.refresh(pos)
    assert(forms.assembly_a.spec:find("vertical;recipe_scroll;100]", 1, true), "refresh lost scroll")
    local def = node_def(pos)
    equal(def.allow_metadata_inventory_put(pos, "src_a", 1, ItemStack(prefix .. "stator"), a), 0, "wrong manual role")
    equal(def.allow_metadata_inventory_put(pos, "src_b", 1, ItemStack(prefix .. "stator"), a), 1, "correct manual role")
    equal(def.allow_metadata_inventory_put(pos, "dst", 1, ItemStack(prefix .. "stator"), a), 0, "manual output insertion")
    equal(def.allow_metadata_inventory_move(pos, "src_a", 1, "src_b", 1, 1, a), 0, "inventory move")
    assert(submit(a, {disable = ""}))
    assert(not machine.view(pos).enabled)
    assert(submit(b, {enable = ""}))
    assert(machine.view(pos).enabled)
    seed(pos, "electric_motor", 2, 900)
    tick(pos)
    assert(submit(a, {cancel = ""}))
    equal(work(pos), 0, "cancel from the operating form")
    local stale = forms.assembly_a.form
    assert(submit(a, {maintenance = ""}))
    assert(forms.assembly_a.spec:find("Stored resources", 1, true))
    assert(forms.assembly_a.spec:find("Electric Motor", 1, true))
    assert(mb.unform(pos))
    assert(not submit(a, {disable = ""}, stale), "released session was accepted")
    mb.ui.open(pos, a, true)
    mb.ui.open(pos, b, true)
    assert(submit(a, {recover = ""}))
    assert(submit(b, {confirm_recover = ""}))
    equal(fe(pos), 740, "another viewer cannot confirm FE disposal")
    assert(submit(a, {confirm_recover = ""}))
    equal(fe(pos), 0, "confirmed FE disposal")
    assert(not node_def(pos).can_dig(pos, a), "controller still has ingredients")
    inv(pos):set_stack("src_a", 1, "")
    inv(pos):set_stack("src_b", 1, "")
    assert(node_def(pos).can_dig(pos, a), "empty released controller should allow suitable tool")
    core.show_formspec, core.close_formspec, core.get_player_by_name, core.chat_send_player =
        show, close, player_by_name, chat
    log("UI recipe selection, role filters, per-viewer scroll/shift routing, controls, maintenance, stale session and dismantling")
end

local function working_effects(pos)
    seed(pos, "rotor", 8, 960)
    local play, stop = core.sound_play, core.sound_stop
    local started, stopped = 0, 0
    core.sound_play = function(name, spec)
        equal(name, "luantorio_assembler_work", "working sound")
        assert(spec.loop and vector.equals(spec.pos, pos))
        started = started + 1
        return 81
    end
    core.sound_stop = function(handle)
        equal(handle, 81, "working loop handle")
        stopped = stopped + 1
    end
    tick(pos)
    equal(core.get_node(pos).name, controller .. "_active", "successful work activates the controller")
    equal(machine.view(pos).recent, 160, "measured working consumption")
    tick(pos)
    tick(pos)
    equal(started, 1, "one loop across successful ticks")
    machine.enable(pos, false)
    equal(stopped, 1, "pausing stops the loop")
    equal(core.get_node(pos).name, controller .. "_formed", "pausing restores idle appearance")
    catch_up(pos, 5)
    equal(started, 1, "historical work plays no sound")
    machine.enable(pos, true)
    core.sound_play, core.sound_stop = play, stop
    log("one positional loop during active work, correct recent FE and no catch-up effects")
end

local function production()
    test_registry()
    local pos = build(p(0, 0, 0), 0).pos
    for _, row in ipairs(expected) do
        local id, _, a, _, b, count, cost = unpack(row)
        seed(pos, id, 2, 8000)
        for t = 1, math.ceil(2 * cost / 160) do
            tick(pos, t == 1 and 1000 or 1)
            local spent = math.min(t * 160, 2 * cost)
            equal(fe(pos), 8000 - spent, id .. " FE")
            equal(work(pos), spent % cost, id .. " invested FE")
            equal(stack(pos, "dst"):get_count(), math.floor(spent / cost) * count, id .. " batches")
            equal(stack(pos, "src_a"):get_count(), (2 - math.floor(spent / cost)) * a, id .. " input A debit")
            equal(stack(pos, "src_b"):get_count(), (2 - math.floor(spent / cost)) * b, id .. " input B debit")
        end
        seed(pos, id, 1, 37)
        tick(pos)
        equal(work(pos), 37, id .. " partial tick")
        equal(fe(pos), 0, id .. " partial FE")
        tick(pos)
        equal(work(pos), 37, id .. " pause with no FE")
    end
    log("live rates, partial FE and repeated yields verified for all nine recipes")

    local bearing_max = ItemStack(prefix .. "bearing"):get_stack_max()
    local cases = {
        {"rotor", 30, 8000, 0, 600, nil, 16, 320, 0},
        {"electric_motor", 30, 8000, 0, 600, nil, 6, 800, 0},
        {"gearbox", 5, 700, 900, 5, nil, 1, 600, 0},
        {"bearing", 10, 8000, 0, 600, prefix .. "bearing " .. (bearing_max - 3), bearing_max - 1, 0, 7520},
        {"servo_motor", 5, 8000, 0, 3, nil, 0, 480, 7520},
        {"rotor", 5, 8000, 400, 600, nil, 0, 400, 8000, true},
        {"electric_motor", 5, 8000, 600, 600, prefix .. "electric_motor " .. bearing_max, bearing_max, 600, 8000},
        {"rotor", 1, 8000, 0, 600, nil, 1, 0, 7520},
    }
    for i, case in ipairs(cases) do
        local id, batches, stored, invested, time, output, count, remaining, energy_left, disabled = unpack(case, 1, 10)
        seed(pos, id, batches, stored, output)
        if invested > 0 then progress(pos, invested, stored) end
        machine.enable(pos, not disabled)
        catch_up(pos, time)
        equal(stack(pos, "dst"):get_count(), count, "catch-up output case " .. i)
        equal(work(pos), remaining, "catch-up work case " .. i)
        equal(fe(pos), energy_left, "catch-up FE case " .. i)
        equal(core.get_node(pos).name, controller .. "_formed", "no historical active effect")
        log(("catch-up case %d output=%d work=%d FE=%d"):format(i, count, remaining, energy_left))
    end

    seed(pos, "bearing", 3, 8000, prefix .. "bearing " .. (bearing_max - 1))
    tick(pos)
    equal(fe(pos), 8000, "one free cell cannot hold two bearings")
    inv(pos):set_stack("dst", 1, prefix .. "bearing " .. (bearing_max - 2))
    for _ = 1, 3 do tick(pos) end
    equal(stack(pos, "dst"):get_count(), bearing_max, "exactly two free cells")
    seed(pos, "rotor", 5, 8000)
    tick(pos)
    assert(machine.select(pos, "bearing"), "selected recipe changed with unfinished work")
    inv(pos):set_stack("dst", 1, "default:stone")
    tick(pos)
    equal(work(pos), 160, "blocked output preserves work")
    equal(fe(pos), 7840, "incompatible output blocks FE")
    inv(pos):set_stack("dst", 1, "")
    inv(pos):set_stack("src_a", 1, prefix .. "steel_shaft 7")
    tick(pos)
    equal(work(pos), 320, "added compatible ingredient preserves work")
    inv(pos):set_stack("src_a", 1, prefix .. "steel_shaft 1")
    tick(pos)
    equal(stack(pos, "dst"):get_count(), 1, "removing surplus preserves work")
    seed(pos, "stator", 2, 320)
    tick(pos)
    inv(pos):set_stack("src_b", 1, prefix .. "induction_coil")
    tick(pos)
    equal(work(pos), 0, "insufficient ingredient resets work")
    equal(fe(pos), 160, "spent work not refunded")
    assert(machine.select(pos, "bearing"), "selected recipe accepted incompatible occupied slots")
    seed(pos, "rotor", 1, 320)
    tick(pos)
    meta(pos):set_string("assembly_recipe_signature", "a changed recipe")
    tick(pos)
    equal(work(pos), 160, "definition drift requires explicit cancellation")
    equal(fe(pos), 160, "no spend with changed definition")
    machine.cancel(pos)
    equal(work(pos), 0, "cancel clears work")
    equal(fe(pos), 160, "cancel does not refund FE")

    local alt = {
        id = "alternate_test", label = "test alternative", output = prefix .. "rotor",
        input_a = {items = {prefix .. "steel_shaft", prefix .. "brass_bushing"}, count = 1},
        input_b = {items = {prefix .. "reinforced_plate"}, count = 1}, energy = 39,
    }
    registry.register_assembling(alt)
    seed(pos, alt.id, 10, 1000)
    tick(pos)
    equal(stack(pos, "dst"):get_count(), 4, "four low-cost batches in one tick")
    equal(work(pos), 4, "low-cost batch carry")
    equal(fe(pos), 840, "low-cost 160 FE ceiling")
    inv(pos):set_stack("src_a", 1, prefix .. "brass_bushing 5")
    tick(pos)
    equal(work(pos), 4, "input alternative reset before new work")
    local copy = table.copy(alt)
    copy.id, copy.label, copy.energy = "expensive_test", "test long work", 8200
    registry.register_assembling(copy)
    seed(pos, copy.id, 1, 8000)
    catch_up(pos, 600)
    equal(work(pos), 8000, "recipe over buffer capacity")
    meta(pos):set_int("energy", 200)
    tick(pos)
    tick(pos)
    equal(stack(pos, "dst"):get_count(), 1, "recipe over buffer capacity finishes")
    equal(#registry.assembling, #expected + 7, "extensions visible through catalog accessor")
    working_effects(pos)
    transactions(pos)
    interface(pos)
    done()
end

local function belt_path(nodes, target)
    for i, pos in ipairs(nodes) do
        place(pos, prefix .. "conveyor", facing(vector.subtract(nodes[i + 1] or target, pos)))
    end
    conveyor.rebuild_line_at(nodes[1])
end

local function input_path(port, name, count)
    local belt = port.outside
    local source = place(vector.add(belt, port.direction), prefix .. "strongbox")
    equal(storage.insert(source, prefix .. name, count), 0, "independent input box stocked")
    belt_path({belt}, port.pos)
    return source
end

local function cable(pos, name)
    place(pos, prefix .. name)
    energy.on_node_placed(pos)
end

local function fuel_plant(pos)
    meta(pos):get_inventory():set_stack("fuel", 1, "default:coal_lump 10")
    assert(luantorio.fluids.insert(pos, "water", "water", 100, {kind = "internal"}) == 0)
end

local power_probes = {}
for tier = 1, 2 do
    local name = core.get_current_modname() .. ":supply_" .. tier
    power_probes[tier] = name
    core.register_node(name, {description = "Test supply", tiles = {"default_steel_block.png"}})
    energy.register_node(name, {tier = tier, role = "generator", capacity = 64000, max_output = 640, max_input = 0})
end

local function isolated_power_check()
    local unit = build(p(34, 0, 0), 0)
    local pos, port = unit.pos, unit.ports.power
    local generator = vector.add(port.outside, port.direction)
    local peak, previous = 0, 0
    local watching = true
    local function supply(tier)
        place(generator, power_probes[tier])
        meta(generator):set_int("energy", 32000)
        cable(port.outside, tier == 1 and "cable_lv" or "cable_mv")
        energy.on_node_placed(generator)
    end
    supply(1)
    core.after(2, function()
        equal(fe(pos), 0, "a powered LV grid cannot feed the MV input")
        equal(fe(generator), 32000, "LV generator has no accepting device")
        core.remove_node(port.outside)
        core.remove_node(generator)
        supply(2)
        energy.register_after_cycle(function()
            if not watching then return end
            local current = fe(pos)
            peak = math.max(peak, current - previous)
            previous = current
        end)
        core.after(26.5, function()
            watching = false
            equal(fe(pos), 8000, "idle MV charge stops at capacity")
            equal(peak, 160, "maximum MV intake in one cycle")
            equal(work(pos), 0, "idle machine spends no power")
            equal(fe(port.pos), 0, "MV port has no buffer")
            local endpoint = assert(mb.get_energy_port(port.pos))
            equal(endpoint.role, "energy_input", "MV endpoint is input only")
            equal(endpoint.energy.max_output, 0, "no electrical output")
            seed(pos, "rotor", 2, 0, "default:stone")
            core.after(1.7, function()
                assert(fe(pos) > 0, "blocked MV Assembler can still charge")
                equal(work(pos), 0, "blocked charging does not invest work")
                log("isolated LV refusal, idle MV 160 FE/cycle to 8000 FE, input-only endpoint and blocked charging")
            end)
        end)
    end)
end

local function automation()
    isolated_power_check()
    local rotor = build(p(0, 0, 0), 0)
    local stator = build(p(0, 0, 5), 0)
    local motor = build(p(8, 0, 0), 0)
    local gearbox = build(p(16, 0, 0), 0)
    for _, unit in ipairs({rotor, stator, motor, gearbox}) do machine.enable(unit.pos, false) end
    assert(not machine.select(stator.pos, "stator"))
    assert(not machine.select(motor.pos, "electric_motor"))
    assert(not machine.select(gearbox.pos, "gearbox"))

    for id, name in pairs({input_a = "stator", input_b = "rotor"}) do
        local port = motor.ports[id]
        local offered = ItemStack(prefix .. name .. " 3")
        assert(mb.insert_stack(port.pos, offered, port.outside):equals(offered), "reversed input accepted")
        input_path(port, name, 5)
    end
    local input = motor.ports.input_a
    local wrong_face = vector.add(input.pos, vector.new(0, 0, -1))
    local custom = ItemStack(prefix .. "rotor")
    custom:get_meta():set_string("origin", "test")
    assert(mb.insert_stack(input.pos, custom, input.outside):equals(custom))
    equal(storage.insert(input.pos, prefix .. "rotor", 3, wrong_face), 3, "wrong input face")
    equal(storage.insert(motor.ports.output.pos, prefix .. "rotor", 3, motor.ports.output.outside), 3,
        "ordinary insertion into output")
    equal(storage.insert(input.pos, prefix .. "rotor", 100, input.outside), 1, "complete leftover stack count")
    assert(stack(motor.pos, "src_b"):is_empty())
    inv(motor.pos):set_stack("src_a", 1, "")

    local transformer = build(p(26, 0, 2), 0, prefix .. "transformer_mv_lv_controller")
    local first = build(p(22, 0, 10), 2, prefix .. "coal_power_plant_controller")
    local second = build(p(14, 0, 10), 2, prefix .. "coal_power_plant_controller")
    fuel_plant(first.pos)
    fuel_plant(second.pos)

    -- Separate LV section is placed directly at the motor's MV port first.
    local lv = motor.ports.power.outside
    cable(lv, "cable_lv")
    local started = core.get_us_time()
    core.after(2.2, function()
        equal(fe(motor.pos), 0, "LV port offered no MV")
        assert(stack(motor.pos, "src_a"):is_empty() and stack(motor.pos, "src_b"):is_empty(),
            "reversed conveyor supplies entered machine")
        local before = fe(motor.pos)
        core.remove_node(lv)
        for x = 1, 25 do cable(p(x, -2, 2), "cable_mv") end
        for z = 2, 8 do
            for _, x in ipairs({1, 13, 21}) do cable(p(x, -2, z), "cable_mv") end
        end
        for _, unit in ipairs({rotor, stator, motor, gearbox, first, second, transformer}) do
            local port = unit.ports.power or unit.ports.mv_input
            assert(port, "missing MV port")
            local outside = port.outside
            cable(outside, "cable_mv")
            cable(vector.offset(outside, 0, -1, 0), "cable_mv")
        end
        -- The transformer MV port is at x24/z2; the other rear branches share the underfloor trunk.
        local cycles, max_delta, previous = 0, 0, before
        local sample = true
        energy.register_after_cycle(function()
            if not sample then return end
            local now = fe(motor.pos)
            max_delta = math.max(max_delta, now - previous)
            previous = now
            cycles = cycles + 1
        end)
        core.after(6, function()
            sample = false
            assert(cycles > 0 and fe(motor.pos) > 0 and max_delta <= 160, "disabled MV charging at limit")
            assert(fe(transformer.pos) > 0, "transformer shares Coal Power Plant grid")
            equal(work(motor.pos), 0, "disabled machine spends no FE")
            equal(fe(motor.ports.power.pos), 0, "power port owns zero FE")
            log(("Coal Power Plants charge disabled Assembler and transformer; peak disabled intake %d FE/cycle"):format(max_delta))

            -- Replace the two reversed supply belts and route the upstream outputs.
            for z = 0, 1 do
                local old_belt = p(6, 0, z)
                local old_meta = meta(old_belt):to_table()
                core.remove_node(old_belt)
                conveyor.remove_at(old_belt, old_meta)
                core.remove_node(p(5, 0, z))
            end
            input_path(rotor.ports.input_a, "steel_shaft", 60)
            input_path(rotor.ports.input_b, "reinforced_plate", 60)
            input_path(stator.ports.input_a, "reinforced_plate", 60)
            input_path(stator.ports.input_b, "induction_coil", 90)
            input_path(gearbox.ports.input_b, "steel_gear", 60)
            local rotor_path = {}
            for x = 2, 6 do rotor_path[#rotor_path + 1] = p(x, 0, 0) end
            belt_path(rotor_path, motor.ports.input_a.pos)
            local stator_path = {p(2, 0, 5)}
            for z = 5, 1, -1 do stator_path[#stator_path + 1] = p(3, 0, z) end
            for x = 4, 6 do stator_path[#stator_path + 1] = p(x, 0, 1) end
            belt_path(stator_path, motor.ports.input_b.pos)
            local motor_path = {}
            for x = 10, 14 do motor_path[#motor_path + 1] = p(x, 0, 0) end
            belt_path(motor_path, gearbox.ports.input_a.pos)
            local out = place(p(21, 0, 0), prefix .. "cache")
            belt_path({p(18, 0, 0), p(19, 0, 0), p(20, 0, 0)}, out)
            for _, unit in ipairs({rotor, stator, motor, gearbox}) do machine.enable(unit.pos, true) end

            core.after(52, function()
                local result = storage.extract(out, prefix .. "gearbox", 99)
                for _, unit in ipairs({rotor, stator, motor, gearbox}) do
                    local view = machine.view(unit.pos)
                    log(("%s at finish: %s, %d/%d items in, %d items out, %d FE, %d work"):format(
                        view.selected_id, view.status, view.a:get_count(), view.b:get_count(),
                        stack(unit.pos, "dst"):get_count(), view.energy, view.work))
                end
                assert(result >= 2, "fewer than two chained gearboxes yielded: " .. tostring(result))
                local seconds = (core.get_us_time() - started) / 1000000
                log(("Rotor + Stator → Motor → Gearbox delivered %d items to cache in %.1f s with two Coal Power Plants"):format(
                    result, seconds))
                done()
            end)
        end)
    end)
end

local function restart()
    local positions = {p(0, 0, 0), p(7, 0, 0), p(14, 0, 0), p(21, 0, 0), p(28, 0, 0)}
    if saved:get_string("stage") == "" then
        local snapshot = {}
        for i, pos in ipairs(positions) do
            local unit = build(pos, i % 4)
            seed(pos, "electric_motor", 2, i == 3 and 8000 or 3000)
            if i ~= 3 then tick(pos) end
            if i == 1 then
                machine.enable(pos, false)
            elseif i == 2 then
                inv(pos):set_stack("dst", 1, "default:stone")
            elseif i == 3 then
                inv(pos):set_stack("src_a", 1, "")
            elseif i == 4 then
                core.remove_node(unit.ports.power.pos)
            else
                assert(mb.unform(pos))
            end
            snapshot[i] = {uid = meta(pos):get_string("mb_uid"), state = mb.get_state(pos),
                energy = fe(pos), work = work(pos), instance = mb.get_instance(pos), enabled = machine.view(pos).enabled,
                a = stack(pos, "src_a"):to_string(), b = stack(pos, "src_b"):to_string(),
                output = stack(pos, "dst"):to_string()}
        end
        -- Save an active appearance with compatible work alongside the idle and gated cases.
        assert(mb.set_active(positions[2], true))
        saved:set_string("stage", core.write_json(snapshot))
        done("restart saved")
    else
        local snapshot = core.parse_json(saved:get_string("stage"))
        for i, pos in ipairs(positions) do
            local s = snapshot[i]
            equal(mb.refresh(pos), s.state, "saved state")
            equal(meta(pos):get_string("mb_uid"), s.uid, "saved UID")
            equal(fe(pos), s.energy, "saved FE")
            equal(work(pos), s.work, "saved work")
            equal(machine.view(pos).enabled, s.enabled, "saved enabled")
            for list, value in pairs({src_a = s.a, src_b = s.b, dst = s.output}) do
                equal(stack(pos, list):to_string(), value, "saved " .. list)
            end
            if s.instance then
                local instance = assert(mb.get_instance(pos))
                equal(instance.id, s.instance.id, "saved instance")
                equal(instance.generation, s.instance.generation, "saved generation")
                equal(instance.rotation, s.instance.rotation, "saved rotation")
            end
        end
        log("restart preserved disabled, blocked/active visual, full idle, damaged and unformed controllers")
        done()
    end
end

local function scale()
    local units = {}
    local initial = core.get_us_time()
    for i = 1, 100 do
        local pos = p(((i - 1) % 10) * 5, 0, math.floor((i - 1) / 10) * 5)
        units[i] = build(pos, i % 4).pos
        seed(pos, "rotor", 1, 480)
        if i == 1 or i == 10 or i == 100 then
            local start = core.get_us_time()
            for j = 1, i do tick(units[j]) end
            log(("sample %d controllers, synchronous timer callbacks %.3f ms; fixture elapsed %.3f ms"):format(
                i, (core.get_us_time() - start) / 1000, (core.get_us_time() - initial) / 1000))
        end
    end
    done()
end

local cases = {lifecycle = lifecycle, production = production, automation = automation, restart = restart, scale = scale}
core.after(0, function()
    local low, high = p(-16, -8, -16), p(55, 7, 55)
    core.emerge_area(low, high, function(_, _, left)
        if left ~= 0 then return end
        for x = math.floor(low.x / 16) * 16, high.x, 16 do
            for z = math.floor(low.z / 16) * 16, high.z, 16 do
                assert(core.forceload_block(vector.new(x, origin.y, z), true))
            end
        end
        core.after(.75, assert(cases[suite]))
    end)
end)
