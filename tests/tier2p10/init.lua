local l = luantorio
local ag = l.agriculture
local P = "luantorio:"
local key, tag, mark = P .. "fertility", P .. "crop_schedule", P .. "player_placed_geology"
local mode = core.settings:get("agriculture_test_suite")
local saved = core.get_mod_storage()
local root = core.get_modpath("agriculture_test")
local tiers = {
    {"mulched", "mulch", 4, 16, 1.5},
    {"fertilized", "organic_fertilizer", 2, 32, 2},
    {"enriched", "enriched_fertilizer", 4, 64, 3},
}
local function p(x, z, y) return vector.new(x or 7, y or 1000, z or 7) end
local function up(pos) return vector.offset(pos, 0, 1, 0) end
local function set(pos, name, param2) core.set_node(pos, {name = name, param2 = param2 or 0}) end
local function get(pos) return core.get_node(pos).name end
local function meta(pos) return core.get_meta(pos) end
local function fertile(pos, tier, state, count)
    set(pos, P .. tier[1] .. "_" .. state)
    meta(pos):set_int(key, count or tier[4])
end
local function equal(actual, expected, label)
    assert(actual == expected, ("%s expected %s, got %s"):format(label, tostring(expected), tostring(actual)))
end
local function msg(kind, message) core.log("action", "AGRICULTURE " .. kind .. " " .. message) end
local function done()
    msg("TEST", "PASS " .. mode)
    core.request_shutdown("Agriculture fixture complete", false, 0)
end
local function run_timer(pos, elapsed, callback)
    local timer = core.get_node_timer(pos)
    elapsed = elapsed or timer:get_timeout()
    timer:stop()
    callback = callback or core.registered_nodes[get(pos)].on_timer
    if callback then return callback(pos, elapsed) end
end
local function abm(label)
    for _, spec in ipairs(core.registered_abms) do if spec.label == label then return spec.action end end
    error(label)
end
local function craft(items, width)
    return core.get_craft_result({method = "normal", width = width or 3, items = items}).item
end
local function setup_map(minp, maxp)
    local vm = VoxelManip()
    vm:read_from_map(minp or p(0,0,992), maxp or p(31,31,1023))
    local data = vm:get_data()
    local ignore, air = core.CONTENT_IGNORE, core.CONTENT_AIR
    local dirty
    for i, id in ipairs(data) do
        if id == ignore then data[i] = air; dirty = true end
    end
    if dirty then
        vm:set_data(data)
        vm:write_to_map()
    end
end
local function registry()
    equal(ag.get_provider(), "standard_farming", "provider")
    local recipe = l.recipes.get_constructing("organic_fertilizer")
    equal(recipe.energy, 120, "Constructor FE")
    equal(recipe.input, P .. "mulch", "Constructor input")
    equal(recipe.input_count, 4, "Constructor quantity")
    equal(recipe.output, P .. "organic_fertilizer", "Constructor output")
    assert(not core.get_all_craft_recipes(P .. "organic_fertilizer"))
    for _, row in ipairs(l.recipes.forging) do assert(row.output ~= P .. "organic_fertilizer") end
    equal(craft({P .. "organic_fertilizer", P .. "saltpeter_dust", P .. "organic_fertilizer"}):to_string(),
        P .. "enriched_fertilizer 2", "enriched recipe")
    for _, tier in ipairs(tiers) do
        local items = {"default:dirt"}
        for _ = 1, tier[3] do items[#items + 1] = P .. tier[2] end
        equal(craft(items):to_string(), P .. tier[1] .. "_dirt", "fertile dirt recipe")
        for state, group in pairs({dirt = 1, soil = 2, soil_wet = 3}) do
            local name = P .. tier[1] .. "_" .. state
            equal(core.get_item_group(name, "soil"), group, "soil group")
            equal(core.get_item_group(name, "not_in_creative_inventory"), group == 1 and 0 or 1, "creative entry")
            equal(core.registered_nodes[name].drop, "default:dirt", "safe drop")
            assert(not l.mining.get_material(name))
            equal(ItemStack(name):get_stack_max(), 99, "stack size")
        end
    end
end
local function lifecycle()
    local soil = p()
    local crop = up(soil)
    local water = p(9,7)
    local far = p(14,7)
    local hydrate = abm("Farming soil")
    fertile(soil, tiers[1], "soil", 9)
    meta(soil):set_string("owner", "fixture")
    meta(soil):set_string("infotext", "Foreign display")
    meta(soil):set_string(mark, get(soil))
    core.get_node_timer(soil):set(71, 3)
    set(water, "default:water_source")
    hydrate(soil, core.get_node(soil))
    equal(get(soil), P .. "mulched_soil_wet", "hydration")
    equal(ag.get_fertility(soil).amount, 9, "no hydration debit")
    equal(core.get_node_timer(soil):get_elapsed(), 3, "timer survived swap")
    equal(meta(soil):get_string(mark), get(soil), "wet provenance")
    set(water, "air")
    set(far, "default:water_source")
    hydrate(soil, core.get_node(soil))
    equal(get(soil), P .. "mulched_soil", "dehydration")
    set(crop, "farming:seed_wheat")
    hydrate(soil, core.get_node(soil))
    equal(get(soil), P .. "mulched_soil", "seed preserves dry farmland")
    set(crop, "air")
    hydrate(soil, core.get_node(soil))
    equal(get(soil), P .. "mulched_dirt", "unused farmland reversion")
    equal(meta(soil):get_string(mark), get(soil), "dirt provenance")
    equal(meta(soil):get_string("owner"), "fixture", "owner preserved")
    equal(meta(soil):get_string("infotext"), "Foreign display", "foreign infotext")
    equal(ag.get_fertility(soil).amount, 9, "exact conserved fertilizer")
    core.get_node_timer(soil):stop()
    meta(soil):set_string(key, "9.4")
    local normalize
    for _, def in ipairs(core.registered_lbms) do
        if def.name == P .. "normalize_fertility" then normalize = def.action end
    end
    assert(normalize)
    normalize(soil)
    equal(get(soil), "default:dirt", "malformed fertilizer normalized")
    equal(meta(soil):get_string(mark), "default:dirt", "ordinary provenance")
    equal(meta(soil):get_string("owner"), "fixture", "normalization preserved metadata")
    core.set_player_privs("agriculture_owner", {interact=true})
    assert(l.mining.get_material(get(soil)) and meta(soil):get_string(mark) == get(soil))
end
local function crop_tests()
    local soil, crop = p(), up(p())
    local light = core.get_node_light
    local brightness = 14
    core.get_node_light = function() return brightness end
    for _, species in ipairs({"wheat", "cotton"}) do
        fertile(soil, tiers[2], "soil_wet", 3)
        set(crop, "farming:seed_" .. species)
        run_timer(crop, 240)
        equal(get(crop), "farming:" .. species .. "_1", "germination")
        equal(ag.get_fertility(soil).amount, 3, "seed free")
        local timer = core.get_node_timer(crop)
        assert(timer:get_timeout() >= 83 and timer:get_timeout() <= 143)
        for i = 2, 4 do
            run_timer(crop)
            equal(get(crop), "farming:" .. species .. "_" .. i, "confirmed transition")
            equal(ag.get_fertility(soil).amount, 4 - i, "exact stage debit")
        end
        equal(get(soil), "farming:soil_wet", "depleted conversion")
        assert(timer:get_timeout() >= 166 and meta(crop):get_string(tag) == "")
        for i = 5, 8 do
            run_timer(crop)
            equal(get(crop), "farming:" .. species .. "_" .. i, "ordinary after depletion")
        end
        assert(not timer:is_started())
    end
    fertile(soil, tiers[3], "soil_wet")
    set(crop, "farming:seed_wheat")
    run_timer(crop, 200)
    brightness = 0
    run_timer(crop)
    equal(get(crop), "farming:wheat_1", "darkness")
    equal(ag.get_fertility(soil).amount, 64, "no failed attempt debit")
    local timer = core.get_node_timer(crop)
    assert(timer:get_timeout() >= 40 and timer:get_timeout() <= 80)
    brightness = 14
    run_timer(crop)
    equal(ag.get_fertility(soil).amount, 64, "normal retry is free")
    local standard = tonumber(meta(crop):get_string(tag):match(" (%d+) "))
    local shortened = timer:get_timeout()
    assert(standard and shortened < standard)
    abm("Farming soil")(soil, core.get_node(soil))
    equal(get(soil), P .. "enriched_soil", "dry before the shortened timer")
    run_timer(crop)
    equal(get(crop), "farming:wheat_2", "wait for ordinary deadline")
    assert(math.abs(timer:get_timeout() - (standard - shortened)) < 0.01)
    run_timer(crop)
    equal(get(crop), "farming:wheat_2", "dry failure")
    equal(ag.get_fertility(soil).amount, 64, "dry failure free")
    fertile(soil, tiers[3], "soil_wet")
    set(crop, "farming:seed_wheat")
    run_timer(crop, 200)
    local old_timer = timer:get_timeout()
    core.get_node_light = function()
        -- Reentry must leave the active transaction alone. An unrelated
        -- soil edit then invalidates the authorized debit.
        core.registered_nodes[get(crop)].on_timer(crop, old_timer)
        meta(soil):set_int(key, 63)
        return 14
    end
    run_timer(crop, old_timer)
    equal(get(crop), "farming:wheat_1", "failed debit rolled crop back")
    equal(ag.get_fertility(soil).amount, 63, "foreign nutrient edit survives")
    assert(timer:is_started() and meta(crop):get_string(tag) == "")
    core.get_node_light = function() return 14 end
    run_timer(crop)
    equal(get(crop), "farming:wheat_2", "ordinary retry after rollback")
    equal(ag.get_fertility(soil).amount, 63, "ordinary retry is free")
    assert(not ag.consume_fertility(soil, 1, {}))
    core.get_node_light = light
end
local function restart()
    local soil, crop = p(), up(p())
    if saved:get_int("phase") == 0 then
        local light = core.get_node_light
        core.get_node_light = function() return 14 end
        fertile(soil, tiers[1], "soil_wet", 12)
        set(crop, "farming:seed_wheat")
        run_timer(crop, 200)
        local timer = core.get_node_timer(crop)
        timer:set(timer:get_timeout(), 10)
        saved:set_int("phase", 1)
        saved:set_string("tag", meta(crop):get_string(tag))
        core.get_node_light = light
    else
        local timer = core.get_node_timer(crop)
        equal(ag.get_fertility(soil).amount, 12, "saved soil")
        equal(get(crop), "farming:wheat_1", "saved crop")
        equal(meta(crop):get_string(tag), saved:get_string("tag"), "saved schedule")
        assert(timer:is_started() and timer:get_elapsed() >= 10)
        local light = core.get_node_light
        core.get_node_light = function() return 14 end
        run_timer(crop)
        core.get_node_light = light
        equal(get(crop), "farming:wheat_2", "growth after restart")
        equal(ag.get_fertility(soil).amount, 11, "debit after restart")
    end
end
local function redo()
    local provider, accelerated = ag.get_provider()
    equal(provider, "farming_redo", "redo adapter")
    equal(accelerated, true, "redo fertile cultivation")
    assert(core.get_all_craft_recipes(P .. "mulched_dirt"))
    assert(not ag.fertilize(p(), {}))
    local soil, crop = p(), up(p())
    fertile(soil, tiers[1], "soil_wet", 10)
    set(crop, "farming:wheat_1")
    local light = core.get_node_light
    core.get_node_light = function() return 14 end
    run_timer(crop, 240)
    equal(get(crop), "farming:wheat_2", "ordinary Redo stage")
    equal(ag.get_fertility(soil).amount, 10, "no ordinary debit")
    run_timer(crop)
    core.get_node_light = light
    equal(get(crop), "farming:wheat_3", "accelerated Redo stage")
    equal(ag.get_fertility(soil).amount, 9, "one accelerated debit")
end

local function unload()
    local soil, crop = p(), up(p())
    assert(core.forceload_block(soil, true))
    local light = core.get_node_light
    core.get_node_light = function() return 14 end
    fertile(soil, tiers[3], "soil_wet", 11)
    set(crop, "farming:seed_cotton")
    run_timer(crop, 200)
    core.get_node_light = light
    local schedule = meta(crop):get_string(tag)
    assert(schedule ~= "")
    core.after(.7, function()
        assert(core.compare_block_status(soil, "active"))
        core.forceload_free_block(soil, true)
        local deadline = core.get_us_time() + 20000000
        local function wait_for_unload()
            if core.get_node_or_nil(soil) then
                assert(core.get_us_time() < deadline, "test mapblock did not unload")
                core.after(.5, wait_for_unload)
                return
            end
            core.load_area(soil)
            assert(core.forceload_block(soil, true))
            core.after(.5, function()
                equal(ag.get_fertility(soil).amount, 11, "reloaded soil")
                equal(get(crop), "farming:cotton_1", "saved stage")
                equal(meta(crop):get_string(tag), schedule, "reloaded schedule")
                assert(core.get_node_timer(crop):is_started())
                done()
            end)
        end
        core.after(.5, wait_for_unload)
    end)
end

core.after(1, function()
    setup_map()
    if mode == "core" then
        registry()
        lifecycle()
        crop_tests()
        assert(loadfile(root .. "/progression.lua"))()()
    elseif mode == "restart" then
        restart()
    elseif mode == "redo" then
        redo()
    elseif mode == "unload" then
        unload()
        return
    elseif mode == "natural" or mode == "benchmark" then
        assert(loadfile(root .. "/measure.lua"))({
            natural = mode == "natural", p = p, set = set, get = get, up = up, meta = meta,
            tiers = tiers, fertile = fertile, done = done, msg = msg, tag = tag, run_timer = run_timer,
            setup_map = setup_map,
        })
        return
    elseif mode == "industry" then
        for _, pos in ipairs({p(7,7),p(23,7),p(7,23),p(23,23)}) do
            assert(core.forceload_block(pos,true))
        end
        core.after(.5,function()
            assert(loadfile(root .. "/industry.lua"))({p=p, set=set, get=get, craft=craft, msg=msg, done=done})
        end)
        return
    end
    done()
end)
