local api = luantorio.railway
local V = vector
local t1, t2 = "luantorio:minecart_t1", "luantorio:minecart_t2"
if core.settings:get_bool("minecart_fixture_verify_quarantine", false) then
    core.after(0, function()
        local store = assert(core.parse_json(core._checkpoint_fault_test.read("railway:v1")))
        local marker = "missing_mod:retained_stack 3 0"
        for _, group in pairs(store.groups) do
            for _, member in ipairs(group.vehicles) do
                if member.cargo and member.cargo[1] == marker then
                    local loaded = assert(api.get_vehicle(member.id))
                    local status = assert(api.get_status(group.id))
                    assert(loaded.cargo[1] == marker and loaded.cargo[2] == member.cargo[2])
                    assert(status.state == "recovery" and status.reason == "invalid_resources")
                    assert(not api.get_cargo(member.id))
                    core.log("action", "MINECART QUARANTINE PASS exact unknown slot retained")
                    core.request_shutdown("saved inventory quarantine verified", false, 0)
                    return
                end
            end
        end
        error("unknown cargo fixture missing")
    end)
    return
end
local native = core.settings:get_bool("minecart_fixture_native", true)
local driver, route, cart, cart2
local center_before_coupling
local set_aim
local worn = ItemStack("default:pick_steel")
worn:set_wear(23456)
worn:get_meta():set_string("manifest", "worn pick\000from level 2")
worn:get_meta():set_string("description", "Tagged pick")
local fuel = ItemStack("luantorio:ethanol_canister")
local stone_cargo = ItemStack("default:stone 97")
stone_cargo:get_meta():set_string("origin", "lower\000mine")
stone_cargo:get_meta():set_string("batch", "17")

local function stage(name)
    core.log("action", "MINECART STEP " .. name)
end

local function wait_for(check, done)
    local deadline = core.get_us_time() + 18000000
    local function step()
        local result = check()
        if result then done(result); return end
        assert(core.get_us_time() < deadline, "minecart fixture timed out")
        core.after(.05, step)
    end
    step()
end

local function info(id)
    return {player = driver, generation = api.get_vehicle(id).generation, vehicle = id}
end

local function slots(id)
    return assert(api.get_inventory_snapshot(id, info(id)))
end

local function projection(id)
    for object in core.objects_inside_radius(driver:get_pos(), 15) do
        local ent = object:get_luaentity()
        if ent and ent.name == "luantorio:railway_projection" and ent.vehicle == id then return object end
    end
end

local function display_names(parent)
    local names = {}
    for _, child in ipairs(parent:get_children()) do
        assert(child:get_luaentity().name == "luantorio:minecart_cargo_display")
        local props = child:get_properties()
        assert(not props.pointable and not props.physical and not props.static_save)
        names[props.wield_item] = true
    end
    return names
end

local function spawn(parent, stack, x, y, z, falling)
    local pos = V.offset(parent:get_pos(), x, y, z)
    local object = assert(core.add_item(pos, stack))
    if not falling then
        object:set_velocity(V.zero())
        object:set_acceleration(V.zero())
    else
        object:set_velocity(V.new(0, -1, 0))
    end
    return object
end

local protected
local engine_protection = core.is_protected
core.is_protected = function(pos, name)
    return (protected and V.equals(protected, V.round(pos))) or engine_protection(pos, name)
end
assert(api.register_transit_authorizer(function() return true end))
core.register_craftitem("minecart_fixture:restricted", {
    description = "Restricted fixture item", inventory_image = "default_mese_crystal.png",
    on_pickup = function() return nil end,
})
core.register_node("minecart_fixture:barrier", {
    description = "Fixture barrier", tiles = {"default_stone.png"}, drawtype = "nodebox",
    node_box = {type = "fixed", fixed = {-.5, -.78, -.5, .5, -.755, .5}},
})

local function check_pickup_rejections(parent, done)
    local pos = V.round(parent:get_pos())
    protected = pos
    local denied = spawn(parent, ItemStack("default:mese_crystal"), 0, .35, 0)
    local opened, reason = api.open_cargo_inventory(cart2, info(cart2))
    assert(not opened and reason == "protected", reason)
    core.after(.4, function()
        assert(denied:get_pos())
        denied:remove()
        protected = nil
        local restricted = spawn(parent, ItemStack("minecart_fixture:restricted"), 0, .35, 0)
        local barrier = V.offset(pos, 0, 1, 0)
        core.set_node(barrier, {name = "minecart_fixture:barrier"})
        local behind = spawn(parent, ItemStack("default:mese_crystal"), 0, .44, 0)
        core.after(.4, function()
            core.remove_node(barrier)
            assert(behind:get_pos())
            behind:remove()
            core.after(.4, function()
                assert(restricted:get_pos())
                restricted:remove()
                assert(slots(cart2)[2]:is_empty())
                done()
            end)
        end)
    end)
end

local function craft(items, name)
    local result = core.get_craft_result({method = "normal", width = 3, items = items})
    assert(result.item:get_name() == name and result.item:get_count() == 1)
    assert(core.registered_items[name].stack_max == 1)
end

local t1_recipe = {"luantorio:iron_plate", "default:wood", "luantorio:iron_plate",
    "luantorio:iron_plate", "luantorio:industrial_casing", "luantorio:iron_plate",
    "luantorio:bronze_bushing", "luantorio:iron_rod", "luantorio:bronze_bushing"}
local t2_recipe = {"luantorio:reinforced_plate", "", "luantorio:reinforced_plate",
    "luantorio:bearing", t1, "luantorio:bearing", "", "luantorio:steel_shaft", ""}

local function native_craft(recipe, item, marker, done)
    local inv = driver:get_inventory()
    inv:set_list("craft", recipe)
    stage(marker)
    wait_for(function() return inv:contains_item("main", item) end, function()
        local result = inv:remove_item("main", item)
        assert(result:equals(ItemStack(item)))
        done(result)
    end)
end

local function visual_cleanup(parent, next_step)
    local old = parent:get_children()
    assert(#old > 0)
    driver:set_pos(V.new(-6, 6, 45))
    wait_for(function() return not parent:get_pos() end, function()
        for _, child in ipairs(old) do assert(not child:get_pos()) end
        driver:set_pos(V.new(10, -.5, 8))
        wait_for(function()
            local current = projection(cart2)
            return current and #current:get_children() == 3
        end, next_step)
    end)
end

local function verify_slope(done)
    local track = assert(api.get_route(route))
    local rail, distance = track.positions[20], track.distances[20]
    driver:set_pos(V.offset(rail, 2.4, -.5, 0))
    local placement = {player = driver}
    local engine, group = api.create_vehicle("luantorio:coal_locomotive",
        {route_id = route, distance = distance - 1.95}, placement)
    assert(engine, group)
    local wagon = assert(api.create_coupled_vehicle(t1, engine, "front", info(engine)))
    assert(api.change_fuel(engine, 8000, info(engine), true) == 8000)
    wait_for(function() return projection(wagon) end, function()
        local parent = projection(wagon)
        assert(math.abs(math.abs(math.deg(parent:get_rotation().x)) - 45) < .01)
        local load = spawn(parent, worn, 0, .10, 0)
        wait_for(function() return not load:get_pos() and #parent:get_children() == 1 end, function()
            assert(parent:get_children()[1]:get_attach() == parent and slots(wagon)[1]:equals(worn))
            local drills = luantorio.drills
            local state = drills.new_state(false)
            state.biofuel, state.auto_refuel, state.head_remaining = 2350, false, 450
            local powered = assert(drills.write(ItemStack("luantorio:drill_t2"), state))
            assert(api.insert_stack(wagon, powered, info(wagon)):is_empty())
            assert(slots(wagon)[2]:equals(powered) and drills.read(slots(wagon)[2]).biofuel == 2350)
            assert(api.open_cargo_inventory(wagon, info(wagon)))
            if not native then
                local guest = assert(core.get_player_by_name("minecart_guest"))
                guest:set_physics_override({gravity = 0})
                guest:set_pos(driver:get_pos())
                local opened, reason = api.open_cargo_inventory(wagon, {
                    player = guest, generation = api.get_vehicle(wagon).generation,
                })
                assert(not opened and reason == "access_denied")
            end
            local detached
            for name in pairs(core.detached_inventories) do
                if name:match("^luantorio_cargo_") then detached = name end
            end
            assert(detached)
            assert(api.request_departure(group, "end", info(engine)))
            local moving_load = spawn(parent, fuel, 0, .10, 0)
            moving_load:set_properties({physical = false})
            moving_load:get_luaentity().physical_state = false
            core.after(.45, function()
                local status = api.get_status(group)
                assert(status.speed > 0 and not api.get_inventory_snapshot(wagon, info(wagon)))
                assert(not core.get_inventory({type = "detached", name = detached}))
                assert(moving_load:get_pos() and ItemStack(moving_load:get_luaentity().itemstring):equals(fuel))
                moving_load:remove()
                stage("slope_and_departure")
                done()
            end)
        end)
    end)
end

local function finish(parent, remain)
    local exact = ItemStack(stone_cargo)
    exact:set_count(3)
    assert(ItemStack(remain:get_luaentity().itemstring):equals(exact))
    remain:remove()
    local names = display_names(parent)
    assert(names["default:stone"] and names["default:pick_steel"] and names["luantorio:ethanol_canister"])
    visual_cleanup(parent, function()
        local _, reason = api.remove_vehicle(cart2, info(cart2))
        assert(reason == "vehicle_in_use")
        for i = 1, 16 do assert(api.extract_stack(cart2, i, 99, info(cart2))) end
        wait_for(function() return #projection(cart2):get_children() == 0 end, function()
            local function passed()
                stage("collection_and_projection")
                verify_slope(function()
                    core.log("action", "MINECART PASS")
                    core.request_shutdown("minecart fixture complete", false, 0)
                end)
            end
            if native then
                driver:set_wielded_item(ItemStack("luantorio:wrench"))
                set_aim(projection(cart2):get_pos(), 2.4)
                stage("TAKE")
                wait_for(function() return not api.get_vehicle(cart2) end, function()
                    assert(driver:get_inventory():contains_item("main", t2))
                    passed()
                end)
            else
                assert(api.remove_vehicle(cart2, info(cart2)))
                passed()
            end
        end)
    end)
end

local function collection()
    local ctx = info(cart)
    local v = api.get_vehicle(cart)
    for i = 1, 8 do assert(api.extract_stack(cart, i, 99, ctx)) end
    local group = api.get_consist(v.consist_id)
    if #group.vehicles == 1 then
        cart2 = assert(api.create_coupled_vehicle(t2, cart, "front", ctx))
    else
        for _, member in ipairs(group.vehicles) do
            if member.type == t2 then cart2 = member.id end
        end
    end
    local coupled = api.get_consist(api.get_vehicle(cart2).consist_id)
    local current = coupled.distance + api.get_vehicle(cart).offset
    assert(math.abs(current - (center_before_coupling or group.distance)) < 1e-8)
    assert(#coupled.vehicles == 2 and coupled.vehicles[2].offset == 1.95 and #slots(cart2) == 16)
    assert(not api.get_inventory_snapshot(cart, {player = driver, generation = coupled.generation - 1}))
    local function split_done()
        assert(api.remove_vehicle(cart, info(cart)))
        wait_for(function() return projection(cart2) end, function()
            local parent = projection(cart2)
            assert(not next(display_names(parent)))
            local ctx2 = info(cart2)
            assert(api.insert_stack(cart2, worn, ctx2):is_empty())
            assert(api.insert_cargo(cart2, worn, 1, ctx2) == 0)
            assert(api.extract_cargo(cart2, worn:get_name(), 1, ctx2) == 0)
            local moved, why = api.transfer_cargo(cart2, "minecart_fixture:none",
                V.round(parent:get_pos()), "default:steel_ingot", 1, ctx2)
            assert(not moved and why == "unsupported_cargo_mode", why)
            check_pickup_rejections(parent, function()
                local delayed = spawn(parent, fuel, 0, .66, 0, true)
                local beside = spawn(parent, ItemStack("default:wood"), .54, .12, 0)
                local below = spawn(parent, ItemStack("default:dirt"), 0, -.26, 0)
                wait_for(function() return not delayed:get_pos() end, function()
                    assert(slots(cart2)[2]:equals(fuel))
                    assert(beside:get_pos() and below:get_pos())
                    beside:remove(); below:remove()
                    assert(api.insert_stack(cart2, stone_cargo, ctx2):is_empty())
                    assert(api.extract_cargo(cart2, "default:stone", 1, ctx2) == 0)
                    assert(api.insert_cargo(cart2, "default:stone", 13 * 99, ctx2) == 13 * 99)
                    local dropped = ItemStack(stone_cargo)
                    dropped:set_count(5)
                    local stone = spawn(parent, dropped, 0, .12, 0)
                    core._checkpoint_fault_test.set_mode("before")
                    wait_for(function()
                        local left = stone:get_luaentity()
                        return left and ItemStack(left.itemstring):get_count() == 3
                    end, function()
                        assert(api.get_cargo(cart2)["default:stone"] == 13 * 99)
                        local expected = ItemStack(stone_cargo)
                        expected:set_count(99)
                        assert(slots(cart2)[3]:equals(expected))
                        local denied = spawn(parent, ItemStack("default:stone"), .08, .10, 0)
                        core.after(.35, function()
                            assert(denied:get_pos())
                            denied:remove()
                            finish(parent, stone)
                        end)
                    end)
                end)
            end)
        end)
    end
    if native then
        local ends = assert(api.get_vehicle_couplers(cart, info(cart)))
        driver:set_wielded_item(ItemStack("luantorio:wrench"))
        stage(ends.front.boundary and "UNCOUPLE_FRONT" or "UNCOUPLE_REAR")
        wait_for(function() return api.get_vehicle(cart).consist_id ~= api.get_vehicle(cart2).consist_id end, split_done)
    else
        wait_for(function() return projection(cart) and projection(cart2) end, function()
            local source = ItemStack("default:mese_crystal 3")
            local dropped = spawn(projection(cart), source, 0, .13, 0)
            wait_for(function() return not dropped:get_pos() end, function()
                assert(slots(cart)[1]:equals(source) and slots(cart2)[1]:is_empty())
                assert(api.extract_stack(cart, 1, 3, info(cart)):equals(source))
                assert(api.uncouple(coupled.id, 1, info(cart2)))
                stage("adjacent_collectors")
                split_done()
            end)
        end)
    end
end

set_aim = function(target, distance, height)
    local pos = V.offset(target, distance, height or -.45, 0)
    driver:set_pos(pos)
    local eye = V.offset(pos, 0, driver:get_properties().eye_height, 0)
    local delta = V.subtract(target, eye)
    driver:set_look_horizontal(math.atan2(-delta.x, delta.z))
    driver:set_look_vertical(-math.atan2(delta.y, math.sqrt(delta.x ^ 2 + delta.z ^ 2)))
end

local function use_native()
    local parent = projection(cart)
    assert(not next(display_names(parent)))
    local inv = driver:get_inventory()
    inv:set_stack("main", 1, "default:stone 20")
    inv:set_stack("main", 2, worn)
    inv:set_stack("main", 3, fuel)
    set_aim(parent:get_pos(), 2.4)
    stage("OPEN")
    wait_for(function() return slots(cart)[3]:get_count() == 10 end, function()
        assert(inv:get_stack("main", 1):get_count() == 10)
        stage("SPLIT")
        wait_for(function() return slots(cart)[1]:equals(worn) end, function()
            stage("SHIFT_IN")
            wait_for(function() return slots(cart)[1]:equals(fuel) end, function()
                assert(inv:get_stack("main", 3):equals(worn))
                stage("SWAP")
                wait_for(function() return slots(cart)[8]:get_count() == 10 end, function()
                    assert(slots(cart)[3]:is_empty())
                    stage("MOVE")
                    wait_for(function() return slots(cart)[8]:is_empty() end, function()
                        assert(inv:get_stack("main", 1):get_count() == 20)
                        core._checkpoint_fault_test.set_mode("before")
                        stage("SHIFT_OUT")
                        core.after(1.0, function()
                            assert(slots(cart)[1]:equals(fuel), "rollback changed the wagon")
                            assert(not inv:contains_item("main", fuel), "rollback credited the player")
                            local saved = inv:get_list("main")
                            local packed = {}
                            for i = 1, #saved do packed[i] = ItemStack("default:cobble 99") end
                            inv:set_list("main", packed)
                            stage("FULL_PLAYER")
                            core.after(.85, function()
                                assert(slots(cart)[1]:equals(fuel) and not inv:contains_item("main", fuel))
                                for _, stack in ipairs(inv:get_list("main")) do
                                    assert(stack:get_name() == "default:cobble" and stack:get_count() == 99)
                                end
                                inv:set_list("main", saved)
                                driver:set_wielded_item(worn)
                                set_aim(parent:get_pos(), .60, .05)
                                stage("ROLLBACK")
                                wait_for(function() return slots(cart)[2]:equals(worn) end, function()
                                    assert(driver:get_wielded_item():is_empty())
                                    center_before_coupling = api.get_consist(api.get_vehicle(cart).consist_id).distance
                                    set_aim(parent:get_pos(), 2.4)
                                    local crafted = inv:remove_item("main", t2)
                                    assert(crafted:equals(ItemStack(t2)))
                                    driver:set_wielded_item(crafted)
                                    stage("DROPPED")
                                    wait_for(function()
                                        return #api.get_consist(api.get_vehicle(cart).consist_id).vehicles == 2
                                    end, function()
                                        assert(driver:get_wielded_item():is_empty())
                                        stage("COUPLED")
                                        collection()
                                    end)
                                end)
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end)
end

core.register_on_joinplayer(function(player)
    if player:get_player_name() ~= "minecart_driver" then return end
    driver = player
    craft(t1_recipe, t1)
    craft(t2_recipe, t2)
    local tagged_grid = {}
    for i, item in ipairs(t2_recipe) do tagged_grid[i] = ItemStack(item) end
    tagged_grid[5]:get_meta():set_string("manifest", "retain")
    assert(core.craft_predict(ItemStack(t2), driver, tagged_grid, driver:get_inventory()):is_empty())
    driver:set_physics_override({gravity = 0})
    driver:set_pos(V.new(10, -.5, 8))
    local first, last = V.new(8, 0, 0), V.new(8, 6, 32)
    core.emerge_area(V.offset(first, -10, -5, -4), V.offset(last, 10, 10, 5), function(_, _, left)
        if left ~= 0 then return end
        core.after(0, function()
            for z = first.z, last.z do
                local rise = math.max(0, math.min(6, z - 15))
                core.set_node(V.new(first.x, rise - 1, z), {name = "default:stone"})
                core.set_node(V.new(first.x, rise, z), {name = "carts:rail"})
            end
            local job = assert(api.request_route(first, last, {player = driver}))
            wait_for(function()
                local state = api.get_route_job(job)
                assert(state.state ~= "rejected", state.reason)
                route = state.route_id
                return route
            end, function()
                local track = V.new(first.x, 0, 8)
                local function placed(ref)
                    assert(driver:get_wielded_item():is_empty())
                    cart = ref:get_luaentity().vehicle
                    assert(#slots(cart) == 8)
                    for _, stack in ipairs(slots(cart)) do assert(stack:is_empty()) end
                    if native then use_native() else collection() end
                end
                local function find_placed()
                    for object in core.objects_inside_radius(track, 2) do
                        local ent = object:get_luaentity()
                        if ent and ent.name == "luantorio:railway_projection" then return object end
                    end
                end
                if native then
                    native_craft(t1_recipe, t1, "CRAFT_T1", function(first_cart)
                        local recipe = table.copy(t2_recipe)
                        recipe[5] = first_cart
                        native_craft(recipe, t2, "CRAFT_T2", function(upgraded)
                            native_craft(t1_recipe, t1, "CRAFT_PLACE", function(standard)
                                local inv = driver:get_inventory()
                                inv:set_stack("main", inv:get_size("main"), upgraded)
                                driver:set_wielded_item(standard)
                                set_aim(V.offset(track, 0, -.40, 0), 2.4, -.1)
                                stage("PLACE")
                                wait_for(find_placed, placed)
                            end)
                        end)
                    end)
                else
                    driver:set_wielded_item(ItemStack(t1))
                    core.registered_items[t1].on_place(driver:get_wielded_item(), driver, {type = "node", under = track})
                    wait_for(find_placed, placed)
                end
            end)
        end)
    end)
end)
