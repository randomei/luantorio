local mb, energy, transformer = luantorio.multiblock, luantorio.energy, luantorio.transformer
local suite = core.settings:get("tier2p6_test_suite")
local restart = core.get_mod_storage()
local capacity = 20000
local controller = "luantorio:transformer_mv_lv_controller"
local mv, lv = "luantorio:cable_mv", "luantorio:cable_lv"
local in_port, out_port = "luantorio:energy_port_mv", "luantorio:energy_port_lv"
local armed, step = nil, 0

local function log(message) core.log("action", "TIER2P6 TEST " .. message) end
local function equal(actual, expected, what)
    assert(actual == expected, ("%s expected %s, got %s"):format(what, tostring(expected), tostring(actual)))
end
local function done(message)
    armed = nil
    log("PASS " .. (message or ("suite " .. suite)))
    core.request_shutdown("Tier2p6 gameplay fixture finished", false, 0)
end

local function position(x, z) return vector.new(x, 1000, z or 8) end
local function place(pos, name, rotation)
    core.set_node(pos, {name = name, param2 = rotation or 0})
    return pos
end
local function stored(pos) return core.get_meta(pos):get_int("energy") end
local function charge(pos, fe) core.get_meta(pos):set_int("energy", fe) end
local function direction_param(dir) return core.dir_to_facedir(vector.multiply(dir, -1)) end
local function port_grid(port) return energy.get_grid(port.pos) end

local function device(id, role, tier, limit)
    local name = "tier2p6_test:" .. id
    core.register_node(name, {description = id, tiles = {"default_steel_block.png"}})
    energy.register_node(name, {
        role = role, tier = tier, capacity = capacity,
        max_input = role == "consumer" and limit or 0,
        max_output = role == "generator" and limit or 0,
    })
    return name
end
local source = device("mv_source", "generator", 2, 320)
local sink = device("lv_sink", "consumer", 1, 320)
local wide_sink = device("lv_bus_sink", "consumer", 1, 640)
local lv_source = device("lv_source", "generator", 1, 320)
local mv_consumer = device("mv_consumer", "consumer", 2, 160)

local generator_fixture = "tier2p6_test:mv_generator_fixture"
core.register_node(generator_fixture, {description = "MV generator test controller", tiles = {"default_steel_block.png"}})
mb.register_structure({
    id = "tier2p6_test_mv_output", version = 1, description = "MV output test fixture", controller = generator_fixture,
    layers = {{"CE"}}, symbols = {
        E = {node = in_port, role = "energy_output", port_id = "output", tier = 2, face = "right"},
    },
    energy = {capacity = capacity, max_input = 0, max_output = 640},
})

local function build(pos, rotation)
    place(pos, controller, rotation)
    local report = mb.validate(pos)
    equal(#report.members, 3, "MCL checked nodes")
    local result = {pos = pos}
    for _, member in ipairs(report.members) do
        if member.port_id then
            place(member.pos, member.nodes[1], direction_param(member.direction))
            member.external = vector.add(member.pos, member.direction)
            member.device = vector.add(member.external, member.direction)
            result[member.port_id] = member
        end
    end
    assert(mb.validate(pos).valid)
    assert(not mb.get_port(result.mv_input.pos) and not mb.get_port(result.lv_output.pos))
    local ok, why = mb.form(pos, "test")
    assert(ok, tostring(why))
    local instance = assert(mb.get_instance(pos))
    equal(instance.rotation, rotation, "saved rotation")
    assert(not core.get_node_timer(pos):is_started())
    return result
end

local function attach(case, input, output)
    if input then
        place(case.mv_input.external, mv)
        place(case.mv_input.device, source)
        energy.on_node_placed(case.mv_input.external)
    end
    if output then
        place(case.lv_output.external, lv)
        place(case.lv_output.device, sink)
        charge(case.lv_output.device, capacity)
        energy.on_node_placed(case.lv_output.external)
    end
end

local examples = {
    {0, 1000, 1000, 160, 0, 160},
    {1000, 1000, 1000, 160, 160, 1000},
    {8000, 1000, 1000, 0, 160, 7840},
    {7950, 1000, 1000, 50, 160, 7840},
    {40, 1000, 1000, 160, 40, 160},
    {1000, 35, 120, 35, 120, 915},
    {5600, 1000, 1000, 0, 0, 5600},
    {1000, false, 1000, 0, 160, 840},
    {1000, 1000, false, 160, 0, 1160},
    {1000, 1000, 1000, 0, 0, 1000},
}

local function recipe(items, width, expected)
    local stacks = {}
    for i, item in ipairs(items) do stacks[i] = ItemStack(item) end
    equal(core.get_craft_result({method = "normal", width = width, items = stacks}).item:to_string(), expected, "craft")
end

local function registration()
    local electrum, insulation = "luantorio:electrum_wire", "luantorio:insulating_substrate"
    local casing, coil = "luantorio:reinforced_casing", "luantorio:induction_coil"
    recipe({electrum, insulation, electrum}, 3, mv .. " 4")
    recipe({electrum, casing, electrum}, 3, in_port)
    recipe({electrum, casing, electrum, coil, "luantorio:steel_ingot", coil, insulation, "", insulation}, 3, controller)
    recipe({"luantorio:industrial_casing", lv}, 2, out_port)
    assert(not core.registered_nodes["luantorio:transformer_mv_lv"])
    local spec = assert(mb.get_definition("transformer_mv_lv"))
    equal(spec.layers[1][1], "MCL", "pattern")
    equal(spec.energy.capacity, 8000, "configured capacity")
    equal(spec.energy.max_input, 320, "configured intake")
    equal(spec.energy.max_output, 320, "configured output")
    local bad = table.copy(spec)
    bad.id, bad.controller, bad.active_controller = "malformed_port_limit", "tier2p6_test:bad", nil
    bad.symbols.L.role = "energy_input"
    assert(not pcall(mb.register_structure, bad), "Accepted two inputs")
    bad.symbols.L.role = "energy_output"
    bad.energy = nil
    assert(not pcall(mb.register_structure, bad), "Accepted a missing energy specification")
    log("PASS recipes and declaration validation")
end

local function geometry()
    local hub = place(position(168), mv)
    local arms = {
        vector.offset(hub, 1, 0, 0), vector.offset(hub, -1, 0, 0), vector.offset(hub, 0, 1, 0),
        vector.offset(hub, 0, -1, 0), vector.offset(hub, 0, 0, 1), vector.offset(hub, 0, 0, -1),
    }
    for _, pos in ipairs(arms) do place(pos, mv) end
    local diagonal = place(vector.offset(hub, 1, 1, 1), mv)
    local incompatible = place(vector.offset(hub, -2, 0, 0), lv)
    energy.on_node_placed(hub)
    energy.on_node_placed(diagonal)
    energy.on_node_placed(incompatible)
    equal(#core.registered_nodes[core.get_node(hub).name].node_box.fixed, 7, "MV center and all six arms")
    equal(core.get_node(diagonal).name, mv, "diagonal has no arms")
    equal(energy.get_grid(hub).cable_count, 7, "MV component size")
    assert(energy.get_grid(diagonal) ~= energy.get_grid(hub))
    assert(energy.get_grid(incompatible) ~= energy.get_grid(hub))
    local removed = arms[2]
    local metadata = core.get_meta(removed):to_table()
    core.remove_node(removed)
    energy.on_node_removed(removed, metadata)
    equal(#core.registered_nodes[core.get_node(hub).name].node_box.fixed, 6, "MV removes a disconnected arm")
    local unbound = place(vector.offset(hub, -2, 0, 2), in_port, 0)
    local cable = place(vector.offset(unbound, 0, 0, -1), mv)
    energy.on_node_placed(cable)
    equal(core.get_node(cable).name, mv, "unbound port has no MV connection")
    log("PASS MV cable geometry, split refresh, and tier isolation")
end

local function maintenance(case)
    local player = {
        get_player_name = function() return "tier2p6_test" end,
        get_pos = function() return case.pos end,
        get_wielded_item = function() return ItemStack("default:pick_steel") end,
    }
    local formname
    local show, close = core.show_formspec, core.close_formspec
    core.show_formspec = function(_, form) formname = form end
    core.close_formspec = function() end
    local function submit(fields)
        for _, fn in ipairs(core.registered_on_player_receive_fields) do
            if fn(player, formname, fields) then return end
        end
        error("No handler accepted maintenance form")
    end
    local ok, err = pcall(function()
        mb.ui.open(case.pos, player, true)
        assert(formname and formname:find("luantorio:multiblock_", 1, true))
        submit({confirm_recover = true})
        equal(stored(case.pos), 5600, "disposal requires opening confirmation")
        submit({recover = true})
        charge(case.pos, 5599)
        submit({confirm_recover = true})
        equal(stored(case.pos), 5599, "stale disposal request")
        submit({confirm_recover = true})
        equal(stored(case.pos), 0, "confirmed disposal")
        local can_dig = core.registered_nodes[controller].can_dig
        assert(not can_dig(case.pos, player), "formed controller can be dismantled")
        charge(case.pos, 1)
        assert(mb.unform(case.pos))
        equal(stored(case.pos), 1, "unforming preserves FE")
        assert(not can_dig(case.pos, player), "charged controller can be dismantled")
        submit({recover = true})
        submit({confirm_recover = true})
        assert(can_dig(case.pos, player), "released empty controller cannot be dismantled")
    end)
    core.show_formspec, core.close_formspec = show, close
    assert(ok, tostring(err))
    log("PASS secure maintenance confirmation and dismantling")
end

local function competition()
    local case = build(position(184), 0)
    attach(case, true, true)
    local a = place(vector.offset(case.mv_input.external, 0, 0, 1), mv_consumer)
    local b = place(vector.offset(case.mv_input.external, 0, 0, -1), mv_consumer)
    charge(a, capacity)
    charge(b, capacity)
    local gen = place(vector.offset(case.lv_output.external, 0, 0, -1), lv_source)
    energy.on_node_placed(a)
    energy.on_node_placed(b)
    energy.on_node_placed(gen)
    return case, a, b, gen
end

local function parallel_setup()
    local first, second = build(position(8, 20), 0), build(position(8, 24), 0)
    for z = 20, 24 do
        place(position(6, z), mv)
        place(position(10, z), lv)
    end
    local generator = place(position(3, 22), generator_fixture)
    place(position(4, 22), in_port, direction_param(vector.new(1, 0, 0)))
    place(position(5, 22), mv)
    local receiver = place(position(11, 22), wide_sink)
    charge(receiver, capacity)
    assert(mb.form(generator))
    energy.on_node_placed(position(6, 22))
    energy.on_node_placed(position(10, 22))
    return first, second, generator, receiver
end

local function live()
    registration()
    geometry()
    local cases = {}
    for i, result in ipairs(examples) do
        local case = build(position(i * 16 - 8), (i - 1) % 4)
        attach(case, result[2], result[3])
        cases[i] = case
    end
    local competitive, a, b, generator = competition()
    local one, two, parallel_source, parallel_sink = parallel_setup()
    local suspended = build(position(24, 24), 0)
    attach(suspended, true, true)
    armed = function(tick)
        if tick == 1 then
            for i, result in ipairs(examples) do
                local case = cases[i]
                local input, output = assert(port_grid(case.mv_input)), assert(port_grid(case.lv_output))
                equal(input.tier, 2, "MV input grid tier")
                equal(output.tier, 1, "LV output grid tier")
                assert(input.id ~= output.id)
                assert(not energy.get_grid(case.pos))
                charge(case.pos, result[1])
                if result[2] then charge(case.mv_input.device, result[2]) end
                if result[3] then charge(case.lv_output.device, capacity - result[3]) end
            end
            assert(transformer.enable(cases[7].pos, false))
            core.remove_node(cases[10].mv_input.pos)
            mb.notify_node_changed(cases[10].mv_input.pos)
            equal(mb.get_state(cases[10].pos), "invalid", "damage invalidates transformer")
            charge(competitive.pos, 500)
            charge(competitive.mv_input.device, 1000)
            charge(competitive.lv_output.device, 0)
            charge(generator, 1000)
            charge(a, 0)
            charge(b, 0)
            assert(port_grid(one.mv_input) == port_grid(two.mv_input) and port_grid(one.lv_output) == port_grid(two.lv_output))
            charge(one.pos, 1000)
            charge(two.pos, 2000)
            charge(parallel_source, 1000)
            charge(parallel_sink, 0)
            charge(suspended.pos, 450)
            charge(suspended.mv_input.device, 900)
            charge(suspended.lv_output.device, 0)
            core.forceload_free_block(suspended.pos, true)
        elseif tick == 2 then
            for i, result in ipairs(examples) do
                local case = cases[i]
                local incoming = result[2] and result[2] - stored(case.mv_input.device) or 0
                local outgoing = result[3] and stored(case.lv_output.device) - (capacity - result[3]) or 0
                equal(incoming, result[4], "MV input")
                equal(outgoing, result[5], "LV output")
                equal(stored(case.pos), result[6], "final buffer")
                equal(result[1] + incoming - outgoing, result[6], "FE conservation")
                equal(stored(case.mv_input.pos) + stored(case.lv_output.pos), 0, "ports own no FE")
                local view = transformer.view(case.pos)
                equal(view.input.rate, incoming * 2, "measured input rate")
                equal(view.output.rate, outgoing * 2, "measured output rate")
                local working = incoming > 0 or outgoing > 0
                equal(core.get_node(case.pos).name, working and controller .. "_active" or controller, "active indicator")
                log(("PASS gameplay example %s: %d / %d / %d FE"):format(string.char(64 + i), incoming, outgoing, result[6]))
            end
            equal(stored(a), 40, "MV ordinary load A")
            equal(stored(b), 40, "MV ordinary load B")
            equal(stored(competitive.pos), 500, "transformer competitive charge and discharge")
            equal(stored(generator), 920, "LV conventional generation shares demand")
            equal(port_grid(competitive.lv_output).last_transformer_supply, 160, "actual transformer supply")
            equal(port_grid(competitive.lv_output).generator_count, 1, "transformer excluded from generator count")
            equal(stored(competitive.lv_output.device), 160, "combined LV supply")
            log("PASS mixed proportional allocation and grid statistics")
            equal(stored(one.pos), 1000, "first parallel buffer")
            equal(stored(two.pos), 2000, "second parallel buffer")
            equal(stored(parallel_source), 680, "parallel MV transfer")
            equal(stored(parallel_sink), 320, "parallel LV transfer")
            equal(stored(position(4, 22)), 0, "MV generator port owns no FE")
            equal(mb.get_state(suspended.pos), "suspended", "inactive mapblock suspends both ports")
            equal(stored(suspended.pos), 450, "suspension preserves FE")
            equal(stored(suspended.mv_input.device), 900, "suspended MV input")
            equal(stored(suspended.lv_output.device), 0, "suspended LV output")
            assert(core.forceload_block(suspended.pos, true))
            assert(transformer.enable(one.pos, false))
            maintenance(cases[7])
            local damaged = cases[10]
            local input = damaged.mv_input
            place(input.pos, in_port, (direction_param(input.direction) + 1) % 4)
            assert(not mb.form(damaged.pos), "wrong-facing port accepted")
            equal(#core.registered_nodes[core.get_node(input.external).name].node_box.fixed, 2,
                "MV cable arm points only toward source")
            place(input.pos, in_port, direction_param(input.direction))
            assert(not mb.get_port(input.pos), "damage repaired without wrench formation")
            assert(mb.form(damaged.pos))
            equal(stored(damaged.pos), 1000, "repair preserves FE")
        elseif tick == 3 then
            local damaged = cases[10]
            equal(stored(damaged.mv_input.device), 840, "repaired input resumes")
            equal(stored(damaged.lv_output.device), capacity - 840, "repaired output resumes")
            equal(#core.registered_nodes[core.get_node(damaged.mv_input.external).name].node_box.fixed, 3,
                "reformed MV port restores the cable arm")
            assert(mb.unform(damaged.pos))
            log("PASS manual repair resumes both ports")
            equal(stored(one.pos), 1000, "disabled parallel buffer")
            equal(stored(two.pos), 2000, "enabled parallel buffer")
            equal(stored(parallel_source), 520, "one active parallel transformer draws input")
            equal(stored(parallel_sink), 480, "one active parallel transformer keeps supplying")
            assert(transformer.enable(one.pos, true))
            core.remove_node(two.lv_output.pos)
            equal(mb.get_state(two.pos), "invalid", "parallel output port removal")
        elseif tick == 4 then
            equal(stored(parallel_source), 360, "only surviving parallel input transfers")
            equal(stored(parallel_sink), 640, "only surviving parallel output transfers")
            equal(stored(one.pos) + stored(two.pos) + stored(parallel_source) + stored(parallel_sink), 4000,
                "parallel FE conserved")
            assert(mb.unform(parallel_source))
            core.remove_node(position(4, 22))
            local reverse_sink = place(position(5, 21), mv_consumer)
            local reverse_source = place(parallel_sink, lv_source)
            energy.on_node_placed(reverse_sink)
            energy.on_node_placed(reverse_source)
            charge(reverse_source, 1000)
        else
            equal(stored(parallel_sink), 1000, "LV supply cannot charge transformer output")
            equal(stored(position(5, 21)), 0, "MV load cannot draw from transformer input")
            equal(stored(one.pos), 1000, "no reverse transfer")
            log("PASS parallel operation, MV output adapter and one-way transfer")
            equal(mb.get_state(suspended.pos), "formed", "activation resumes structure")
            assert(stored(suspended.mv_input.device) < 900 and stored(suspended.lv_output.device) > 0)
            equal(stored(suspended.pos) + stored(suspended.mv_input.device) + stored(suspended.lv_output.device),
                1350, "resumption conserves FE")
            log("PASS actual mapblock deactivation and reactivation")
            done()
        end
    end
end

local function persistent()
    local pos = position(8)
    local sending, receiving, mid = position(7, 14), position(55, 14), position(24, 14)
    if restart:get_int("ready") == 0 then
        local case = build(pos, 3)
        attach(case, true, true)
        place(sending, lv_source)
        place(receiving, sink)
        charge(receiving, capacity)
        for x = 8, 54 do place(position(x, 14), lv) end
        energy.on_node_placed(sending)
        armed = function()
            assert(transformer.enable(pos, false))
            charge(pos, 4087)
            charge(case.mv_input.device, 530)
            charge(case.lv_output.device, 500)
            charge(sending, 500)
            restart:set_string("instance", assert(mb.get_instance(pos)).id)
            restart:set_int("ready", 1)
            done("restart saved")
        end
    else
        armed = function(tick)
            local ports = {}
            for _, port in ipairs(mb.get_ports(pos)) do ports[port.port_id] = port end
            local mv_pos = vector.add(ports.mv_input.pos, vector.multiply(ports.mv_input.direction, 2))
            local lv_pos = vector.add(ports.lv_output.pos, vector.multiply(ports.lv_output.direction, 2))
            if tick == 1 then
                equal(assert(mb.get_instance(pos)).id, restart:get_string("instance"), "restored instance")
                equal(core.get_node(pos).param2, 3, "restored orientation")
                equal(transformer.view(pos).enabled, false, "restored enabled setting")
                equal(stored(pos), 4087, "restored FE")
                equal(stored(mv_pos), 530, "no offline MV transfer")
                equal(stored(lv_pos), 500, "no offline LV transfer")
                assert(core.compare_block_status(mid, "unknown"), "intermediate cable already loaded")
                assert(energy.get_grid(sending) == energy.get_grid(receiving))
                charge(receiving, 0)
                assert(transformer.enable(pos, true))
            elseif tick == 2 then
                equal(stored(pos), 4087, "FE conserved after restart")
                equal(stored(mv_pos), 370, "live MV resumed")
                equal(stored(lv_pos), 660, "live LV resumed")
                assert(core.compare_block_status(mid, "unknown"), "distribution loaded intermediate cable")
                equal(stored(sending), 340, "unloaded intermediate source debit")
                equal(stored(receiving), 160, "unloaded intermediate destination credit")
                energy.rebuild_grid_at(sending)
                assert(core.get_node_or_nil(mid), "rebuild failed to load existing intermediate cable")
                equal(energy.get_grid(sending).cable_count, 47, "rebuilt cable count across mapblocks")
                assert(energy.get_grid(sending) == energy.get_grid(receiving))
                log("PASS persisted LV line transfers across unloaded cable mapblocks and rebuilds on demand")
                log("PASS restart preserves binding, rotation and disabled FE with live-only resumption")
                local get_node, load_area = core.get_node_or_nil, core.load_area
                core.get_node_or_nil = function(where)
                    if not vector.equals(where, mid) then return get_node(where) end
                end
                core.load_area = function(where, endpos)
                    if not vector.equals(where, mid) then return load_area(where, endpos) end
                end
                local ok, err = pcall(energy.rebuild_grid_at, sending)
                core.get_node_or_nil, core.load_area = get_node, load_area
                assert(ok, tostring(err))
                local blocked = assert(energy.get_grid(sending))
                assert(blocked.blocked and blocked == energy.get_grid(receiving))
                equal(blocked.cable_count, 47, "unavailable topology preserves known members")
            elseif tick == 3 then
                equal(stored(sending), 340, "unverified topology does not debit source")
                equal(stored(receiving), 160, "unverified topology does not credit sink")
                energy.rebuild_grid_at(sending)
                assert(not energy.get_grid(sending).blocked)
            else
                equal(stored(receiving), 320, "recovered topology resumes transfer")
                log("PASS unverified topology pauses safely and recovers known membership")
                done()
            end
        end
    end
end

local function scale()
    local cases, totals = {}, {}
    local function measure(count, stage)
        totals[count .. " " .. stage] = energy.last_cycle_us
    end
    armed = function(tick)
        local count = ({1, 10, 100})[math.floor((tick - 1) / 4) + 1]
        local stage = (tick - 1) % 4
        if not count then
            for _, size in ipairs({1, 10, 100}) do
                log(("METRIC %d transformers: setup %d us; topology rebuild %d us; integrity %d us; idle %d us; " ..
                    "active %d us; LV only %d us; %d grids, %d member positions"):format(
                    size, totals[size .. " setup"], totals[size .. " rebuild"], totals[size .. " integrity"],
                    totals[size .. " idle"], totals[size .. " active"], totals[size .. " lv"],
                    totals[size .. " grids"], totals[size .. " members"]))
            end
            done()
        elseif stage == 0 then
            local start = core.get_us_time()
            for i = #cases + 1, count do
                local pos = position(4 + 8 * ((i - 1) % 10), 4 + 8 * math.floor((i - 1) / 10))
                cases[i] = build(pos, 0)
                attach(cases[i], true, true)
            end
            totals[count .. " setup"] = core.get_us_time() - start
            start = core.get_us_time()
            energy.rebuild_grid_at(cases[count].mv_input.external)
            totals[count .. " rebuild"] = core.get_us_time() - start
            local check = core.get_us_time()
            for i = 1, count do assert(mb.is_operational(cases[i].pos)) end
            totals[count .. " integrity"] = core.get_us_time() - check
        elseif stage == 1 then
            measure(count, "idle")
            local grids, members = 0, 0
            for _, grid in pairs(energy.grids) do
                grids = grids + 1
                members = members + #grid.members
            end
            totals[count .. " grids"], totals[count .. " members"] = grids, members
            for i = 1, count do
                local case = cases[i]
                if mb.get_state(case.pos) ~= "formed" then assert(mb.form(case.pos)) end
                charge(case.pos, 1000)
                charge(case.mv_input.device, 1000)
                charge(case.lv_output.device, 0)
            end
        elseif stage == 2 then
            measure(count, "active")
            for i = 1, count do
                local case = cases[i]
                equal(stored(case.pos), 1000, "scale FE")
                equal(stored(case.lv_output.device), 160, "scale delivered FE")
                local supply = place(case.lv_output.pos, lv_source)
                charge(supply, 1000)
                charge(case.lv_output.device, 0)
                assert(mb.unform(case.pos))
                energy.on_node_placed(supply)
            end
        elseif stage == 3 then
            measure(count, "lv")
            for i = 1, count do
                local case = cases[i]
                equal(stored(case.lv_output.device), 160, "LV comparison throughput")
                place(case.lv_output.pos, out_port, direction_param(case.lv_output.direction))
                assert(mb.form(case.pos))
                charge(case.pos, 0)
                charge(case.mv_input.device, 0)
                charge(case.lv_output.device, capacity)
            end
        end
    end
end

energy.register_after_cycle(function()
    if not armed then return end
    step = step + 1
    local ok, err = xpcall(function() armed(step) end, debug.traceback)
    if not ok then
        armed = nil
        log("FAIL " .. err)
        core.request_shutdown("Tier2p6 gameplay fixture failed", false, 0)
    end
end)

local last_x, last_z = 191, 31
if suite == "scale" then last_x, last_z = 95, 95 end
if suite == "restart" then last_x, last_z = 63, 15 end
local blocks = {}
for x = 0, last_x, 16 do
    for z = 0, last_z, 16 do
        if suite ~= "restart" or restart:get_int("ready") == 0 or x == 0 or x == 48 then
            blocks[#blocks + 1] = position(x, z)
        end
    end
end
local function after_load()
    for _, pos in ipairs(blocks) do
        if not core.compare_block_status(pos, "active") then
            core.after(0.1, after_load)
            return
        end
    end
    if suite == "transformer" then live()
    elseif suite == "restart" then persistent()
    else scale() end
end
core.after(0, function()
    local pending = #blocks
    for _, pos in ipairs(blocks) do
        core.emerge_area(pos, pos, function(_, _, remaining)
            if remaining == 0 then
                pending = pending - 1
                if pending == 0 then
                    core.after(0, function()
                        for _, block in ipairs(blocks) do assert(core.forceload_block(block, true)) end
                        after_load()
                    end)
                end
            end
        end)
    end
end)
