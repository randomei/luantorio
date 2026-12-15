local energy = luantorio.energy
local mb = luantorio.multiblock
local suite = core.settings:get("tier2p6_test_suite")
local prefix = "tier2p6_test:"
local cable = "luantorio:cable_lv"
local tests = {}
local failures = 0
local next_site = 0
local ports = {}

local function log(message)
    core.log("action", "TIER2P6 TEST " .. message)
end

local function same(actual, expected, label)
    assert(actual == expected, ("%s expected %s, got %s"):format(label, tostring(expected), tostring(actual)))
end

local function add_test(label, check)
    tests[#tests + 1] = {label = label, check = check}
end

local function offset(pos, x, z)
    return vector.offset(pos, x, 0, z or 0)
end

local function site_position(index)
    return vector.new(index * 16 + 8, 1000, 8)
end

local function site()
    local pos = site_position(next_site)
    next_site = next_site + 1
    return pos
end

local function stored(pos)
    return pos and core.get_meta(pos):get_int("energy") or 0
end

local function grid_id(pos)
    return core.get_meta(pos):get_string("energy_grid_id")
end

local function place(pos, name, amount, facedir)
    core.set_node(pos, {name = name, param2 = facedir or 0})
    if amount then core.get_meta(pos):set_int("energy", amount) end
    return pos
end

local function device(id, role, tier, capacity, max_input, max_output)
    local name = prefix .. id
    core.register_node(name, {description = id, tiles = {"default_steel_block.png"}})
    energy.register_node(name, {
        role = role, tier = tier, capacity = capacity, max_input = max_input, max_output = max_output,
    })
    return name
end

local lv_source = device("lv_source", "generator", 1, 1000, 0, 320)
local mv_source = device("mv_source", "generator", 2, 1000, 0, 320)
local lv_sink = device("lv_sink", "consumer", 1, 1000, 320, 0)
local lv_fast_sink = device("lv_fast_sink", "consumer", 1, 1000, 160, 0)
local lv_slow_sink = device("lv_slow_sink", "consumer", 1, 1000, 80, 0)
local mv_sink = device("mv_sink", "consumer", 2, 1000, 320, 0)
local battery = device("battery", "storage", 1, 200, 80, 80)
local mv_test_cable = device("mv_test_cable", "cable", 2, 0, 0, 0)

local function setup_lv()
    local split = place(site(), cable)
    local source = place(offset(split, -1), lv_source, 50)
    local fast = place(offset(split, 1), lv_fast_sink, 0)
    local slow = place(offset(split, 0, -1), lv_slow_sink, 0)
    local isolated = place(offset(split, 0, 1), mv_sink, 0)
    energy.on_node_placed(isolated)
    energy.on_node_placed(split)
    add_test("LV proportional allocation, integer remainder, and tier isolation", function(tick)
        if tick ~= 1 then return end
        assert(grid_id(split) ~= "" and grid_id(fast) == grid_id(split) and grid_id(slow) == grid_id(split))
        assert(grid_id(isolated) ~= "" and grid_id(isolated) ~= grid_id(split))
        same(stored(source), 0, "source FE")
        same(stored(isolated), 0, "adjacent MV sink FE")
        local fast_fe, slow_fe = stored(fast), stored(slow)
        same(fast_fe + slow_fe, 50, "combined sink FE")
        assert((fast_fe == 34 and slow_fe == 16) or (fast_fe == 33 and slow_fe == 17),
            ("unexpected weighted allocation %d / %d FE"):format(fast_fe, slow_fe))
    end)

    local function storage_case(label, source_fe, battery_fe, source_after, battery_after, sink_after)
        local bus = place(site(), cable)
        local supply = place(offset(bus, -1), lv_source, source_fe)
        local sink = place(offset(bus, 1), lv_fast_sink, 0)
        local store = place(offset(bus, 0, 1), battery, battery_fe)
        energy.on_node_placed(bus)
        add_test(label, function(tick)
            if tick ~= 1 then return end
            same(stored(supply), source_after, "source FE")
            same(stored(store), battery_after, "storage FE")
            same(stored(sink), sink_after, "sink FE")
            same(stored(supply) + stored(store) + stored(sink), source_fe + battery_fe, "total FE")
        end)
    end
    storage_case("LV storage absorbs surplus", 150, 25, 30, 65, 80)
    storage_case("LV storage fills a supply shortfall", 20, 100, 0, 60, 60)

    local controller = place(site(), "luantorio:alloy_furnace_controller")
    local inlet
    for _, member in ipairs(mb.validate(controller).members) do
        if member.role == "air" then
            core.remove_node(member.pos)
        elseif member.role ~= "controller" then
            local facedir = member.direction and core.dir_to_facedir(vector.multiply(member.direction, -1))
            place(member.pos, member.nodes[1], nil, facedir)
            if member.role == "energy_input" then inlet = member end
        end
    end
    assert(inlet, "Missing LV energy input in Alloy Furnace")
    local external = vector.add(inlet.pos, inlet.direction)
    local supply = place(external, lv_source, 500)
    energy.on_node_placed(supply)
    local formed, reason = mb.form(controller)
    assert(formed, tostring(reason))
    energy.refresh_endpoint(inlet.pos)
    add_test("LV Alloy Furnace input credits only its controller", function(tick)
        same(stored(controller), tick * 80, "controller FE")
        same(stored(inlet.pos), 0, "port FE")
        same(stored(supply), 500 - tick * 80, "supply FE")
        assert(grid_id(supply) ~= "" and grid_id(supply) == grid_id(inlet.pos))
    end)
end

local proxy = prefix .. "shared_buffer_port"
core.register_node(proxy, {description = "Shared buffer test port", tiles = {"default_steel_block.png"}})
energy.register_endpoint(proxy, function(pos, verification)
    local port = ports[core.hash_node_position(pos)]
    if not port or port.owner.damaged then return end
    local input = port.role == "consumer"
    local limit = port.owner.disabled and 0 or 320
    local binding_id
    if input and port.owner.change_binding and verification then
        port.owner.first_verification = port.owner.first_verification or verification
        binding_id = verification == port.owner.first_verification and "initial" or "replaced"
    end
    return {
        role = port.role, tier = input and 2 or 1, capacity = 8000, storage_pos = port.owner.pos,
        face = vector.new(input and -1 or 1, 0, 0),
        max_input = input and limit or 0, max_output = input and 0 or limit,
        binding_id = binding_id,
        on_energy_received = function(where, count)
            assert(vector.equals(where, port.owner.pos), "input callback changed owner position")
            port.owner.received = port.owner.received + count
        end,
        on_energy_drawn = function(where, count)
            assert(vector.equals(where, port.owner.pos), "output callback changed owner position")
            port.owner.drawn = port.owner.drawn + count
        end,
    }
end)

-- Section 17 specifies transfers per half-second cycle. These proxies exercise
-- shared-owner scheduling through the Energy API before gameplay nodes exist.
local examples = {
    {label = "A initially empty", initial = 0, received = 160, drawn = 0, final = 160},
    {label = "B simultaneous transfer", initial = 1000, received = 160, drawn = 160, final = 1000},
    {label = "C initially full", initial = 8000, received = 0, drawn = 160, final = 7840},
    {label = "D partial free capacity", initial = 7950, received = 50, drawn = 160, final = 7840},
    {label = "E limited stored energy", initial = 40, received = 160, drawn = 40, final = 160},
    {label = "F partial external power", initial = 1000, source = 35, sink = 880,
        received = 35, drawn = 120, final = 915},
    {label = "G disabled", initial = 5600, disabled = true, received = 0, drawn = 0, final = 5600},
    {label = "H input disconnected", initial = 1000, no_source = true, received = 0, drawn = 160, final = 840},
    {label = "I output disconnected", initial = 1000, no_sink = true, received = 160, drawn = 0, final = 1160},
    {label = "J damaged", initial = 1000, damaged = true, received = 0, drawn = 0, final = 1000},
    {label = "binding changes between planning and commit", initial = 1000, change_binding = true,
        no_sink = true, received = 0, drawn = 0, final = 1000},
}

local function place_owner(pos, initial, disabled)
    local owner = {pos = place(pos, "default:steelblock", initial), disabled = disabled, received = 0, drawn = 0}
    owner.input = place(offset(pos, -1), proxy)
    owner.output = place(offset(pos, 1), proxy)
    ports[core.hash_node_position(owner.input)] = {role = "consumer", owner = owner}
    ports[core.hash_node_position(owner.output)] = {role = "generator", owner = owner}
    return owner
end

local function setup_shared_owners()
    for _, example in ipairs(examples) do
        local pos = site()
        local owner = place_owner(pos, example.initial, example.disabled)
        owner.change_binding = example.change_binding
        local source_fe = example.no_source and 0 or (example.source or 640)
        local sink_fe = example.sink or 0
        local source = not example.no_source and place(offset(pos, -2), mv_source, source_fe) or nil
        local sink = not example.no_sink and place(offset(pos, 2), lv_sink, sink_fe) or nil
        energy.refresh_endpoint(owner.input)
        energy.refresh_endpoint(owner.output)
        if example.damaged then
            owner.damaged = true
            core.remove_node(owner.input)
            energy.refresh_endpoint(owner.input)
            energy.refresh_endpoint(owner.output)
        end
        add_test(example.label, function(tick)
            if tick ~= 1 then return end
            local actual_input = source_fe - stored(source)
            local actual_output = stored(sink) - sink_fe
            local final = stored(pos)
            local actual = ("%d/%d/%d"):format(actual_input, actual_output, final)
            local expected = ("%d/%d/%d"):format(example.received, example.drawn, example.final)
            same(actual, expected, "input/output/final FE")
            same(final + stored(source) + stored(sink), example.initial + source_fe + sink_fe, "total FE")
            same(stored(owner.input), 0, "MV port FE")
            same(stored(owner.output), 0, "LV port FE")
            same(owner.received, actual_input, "received callback count")
            same(owner.drawn, actual_output, "drawn callback count")
        end)
    end

    -- One grid order would let the empty buffer discharge early. The reverse
    -- order would let the full buffer charge early. Test both on the same pair.
    local center = site()
    local empty = place_owner(offset(center, 0, -1), 0)
    local full = place_owner(offset(center, 0, 1), 8000)
    for z = -1, 1 do
        place(offset(center, -2, z), mv_test_cable)
        place(offset(center, 2, z), cable)
    end
    local source = place(offset(center, -3), mv_source, 640)
    local sink = place(offset(center, 3), lv_sink, 0)
    energy.on_node_placed(source)
    energy.on_node_placed(sink)
    add_test("parallel empty and full buffers respect both cycle boundaries", function(tick)
        if tick == 1 then
            assert(grid_id(empty.input) ~= "" and grid_id(empty.input) == grid_id(full.input))
            assert(grid_id(empty.output) ~= "" and grid_id(empty.output) == grid_id(full.output))
            same(empty.received, 160, "empty buffer received FE")
            same(empty.drawn, 0, "empty buffer supplied FE")
            same(full.received, 0, "full buffer received FE")
            same(full.drawn, 160, "full buffer supplied FE")
            same(stored(empty.pos), 160, "formerly empty buffer FE")
            same(stored(full.pos), 7840, "formerly full buffer FE")
        else
            same(stored(source), 320, "source FE after two cycles")
            same(stored(sink), 320, "sink FE after two cycles")
            same(empty.received + full.received, 320, "received FE after two cycles")
            same(empty.drawn + full.drawn, 320, "supplied FE after two cycles")
        end
        same(stored(source) + stored(sink) + stored(empty.pos) + stored(full.pos), 8640, "total FE")
    end)
end

local function setup_fault()
    local bus = place(site(), cable)
    local source = place(offset(bus, -1), lv_source, 200)
    local sink = place(offset(bus, 1), lv_sink, 0)
    local callbacks, failed = 0, false
    local original = core.get_meta
    local function notified() callbacks = callbacks + 1 end
    energy.nodes[lv_source].on_energy_drawn = notified
    energy.nodes[lv_sink].on_energy_received = notified
    energy.on_node_placed(bus)
    assert(core.hash_node_position(source) < core.hash_node_position(sink))
    core.get_meta = function(pos)
        local meta = original(pos)
        if not vector.equals(pos, sink) then return meta end
        return {
            get_int = function(_, key) return meta:get_int(key) end,
            get_string = function(_, key) return meta:get_string(key) end,
            set_int = function(_, key, value)
                meta:set_int(key, value)
                if key == "energy" and value > 0 and not failed then
                    failed = true
                    error("injected late destination write failure")
                end
            end,
        }
    end
    add_test("late metadata failure rolls back both balances and suppresses callbacks", function(tick)
        if tick == 1 then
            core.get_meta = original
            assert(failed, "fault was never injected")
            same(stored(source), 200, "source restored")
            same(stored(sink), 0, "sink restored")
            same(callbacks, 0, "no uncommitted notification")
        else
            same(stored(source), 40, "subsequent source FE")
            same(stored(sink), 160, "subsequent sink FE")
            same(callbacks, 2, "committed notifications")
        end
    end)
end

local ready = false
local site_count = ({lv = 4, fault = 1})[suite] or #examples + 1
local function setup_when_active()
    for index = 0, site_count - 1 do
        if not core.compare_block_status(site_position(index), "active") then
            core.after(0.1, setup_when_active)
            return
        end
    end
    if suite == "lv" then setup_lv()
    elseif suite == "fault" then setup_fault()
    else setup_shared_owners() end
    ready = true
end

core.after(0, function()
    core.emerge_area(vector.new(0, 992, 0), vector.new(site_count * 16 - 1, 1007, 15), function(_, _, remaining)
        if remaining ~= 0 then return end
        core.after(0, function()
            for index = 0, site_count - 1 do
                assert(core.forceload_block(site_position(index), true), "Cannot forceload test site")
            end
            setup_when_active()
        end)
    end)
end)

local elapsed = 0
local tick = 0
-- This callback is registered after the production scheduler by the mod dependency.
core.register_globalstep(function(dtime)
    elapsed = elapsed + dtime
    if elapsed < 0.5 then return end
    local cycles = math.floor(elapsed / 0.5)
    elapsed = elapsed - cycles * 0.5
    if not ready then return end
    assert(cycles == 1, "Server step skipped a fixture observation")
    tick = tick + 1
    for _, test in ipairs(tests) do
        if not test.failed then
            local ok, err = pcall(test.check, tick)
            if not ok then
                test.failed = true
                failures = failures + 1
                log("FAIL " .. test.label .. " " .. err)
            end
        end
    end
    if tick == 2 then
        for _, test in ipairs(tests) do
            if not test.failed then log("PASS " .. test.label) end
        end
        log(failures == 0 and ("PASS suite " .. suite) or ("FAIL suite " .. suite .. " failures " .. failures))
        core.request_shutdown("Tier2p6 fixture finished", false, 0)
    end
end)
