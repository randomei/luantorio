local l = luantorio
local mb, storage, energy, fluid = l.multiblock, l.storage, l.energy, l.fluids
local prefix = "luantorio:"
local alloy, coke = prefix .. "alloy_furnace_controller", prefix .. "coke_oven_controller"
local alloy_id, coke_id = "alloy_furnace", "coke_oven"
local suite, saved = core.settings:get("thermal_test_suite"), core.get_mod_storage()
local function p(x, z) return vector.new(x, 1000, z or 0) end
local function log(message) core.log("action", "THERMAL TEST " .. message) end
local function equal(actual, expected, message)
    assert(actual == expected, ("%s expected %s, got %s"):format(message, tostring(expected), tostring(actual)))
end
local function place(pos, name, facedir)
    core.set_node(pos, {name = name, param2 = facedir or 0})
    return pos
end
local function facing(flow) return core.dir_to_facedir(vector.multiply(flow, -1)) end
local function meta(pos) return core.get_meta(pos) end
local function inv(pos) return meta(pos):get_inventory() end
local function at(pos) return core.get_node(pos) end
local function stack(pos, list, expected)
    local actual = inv(pos):get_stack(list, 1)
    assert(actual:equals(ItemStack(expected)), list .. ": expected " .. ItemStack(expected):to_string()
        .. ", got " .. actual:to_string())
end
local function tick(pos)
    return core.registered_nodes[at(pos).name].on_timer(pos, 1)
end
local function done(message)
    log("PASS " .. (message or ("suite " .. suite)))
    core.request_shutdown("Task 09.4 fixture finished", false, 0)
end

local function build(pos, controller, rotation)
    place(pos, controller, rotation)
    local ports, parts, old = {}, mb.validate(pos).members, {}
    for _, part in ipairs(parts) do
        if part.role == "air" then
            core.remove_node(part.pos)
        elseif part.role ~= "controller" then
            place(part.pos, part.nodes[1], part.direction and facing(part.direction) or 13)
        end
        old[core.hash_node_position(part.pos)] = at(part.pos)
        if part.port_id then ports[part.port_id] = part end
    end
    assert(mb.validate(pos).valid)
    return ports, parts, old
end

local function invariant_state()
    local positions = {[alloy_id] = p(2, 1), [coke_id] = p(8, 1)}
    local data = {machines = {}, alloying = l.recipes.alloying, coking = l.recipes.coking, construction_nodes = {}}
    for id, pos in pairs(positions) do
        local def = mb.get_definition(id)
        build(pos, def.controller, 0)
        local members = {}
        local inventories = {}
        for list in pairs(inv(pos):get_lists()) do inventories[list] = inv(pos):get_size(list) end
        for _, part in ipairs(mb.validate(pos).members) do
            members[#members + 1] = {
                char = part.char, role = part.role, position = vector.subtract(part.pos, pos),
                node = part.role == "controller" and def.controller or part.nodes[1],
                port_id = part.port_id, direction = part.direction, inventory = part.inventory,
                tier = part.tier, tank_id = part.tank_id, max_transfer = part.max_transfer,
            }
            if part.role ~= "air" then
                local node = at(part.pos)
                data.construction_nodes[node.name] = {
                    tiles = core.registered_nodes[node.name].tiles,
                    selection = core.get_node_boxes("selection_box", part.pos, node),
                    collision = core.get_node_boxes("collision_box", part.pos, node),
                }
            end
        end
        local recipe = core.get_craft_recipe(def.controller)
        local grid = {}
        for slot = 1, 9 do grid[slot] = recipe.items[slot] or "" end
        local tank = id == coke_id and fluid.get_tank(pos, "creosote")
        data.machines[id] = {
            version = def.version, layers = def.layers, controller = def.controller,
            members = members, inventories = inventories, energy = def.energy,
            clock = def.clock or "wall", catch_up = def.max_catch_up, craft = grid,
            tank = tank and {
                capacity = tank.capacity, max_input = tank.max_input, max_output = tank.max_output, filter = tank.filter,
            } or nil,
        }
    end
    assert(core.safe_file_write(core.get_worldpath() .. "/invariants.json", core.write_json(data)))
end

local function dump_definition()
    local def = mb.get_definition("alloy_furnace")
    local out = {
        id = def.id, version = def.version, controller = def.controller, layers = def.layers,
        symbols = {}, variants = {}, orientations = {}, registered_visuals = {},
    }
    local function list(v) return {v.x, v.y, v.z} end
    for key, symbol in pairs(def.symbols) do
        out.symbols[key] = table.copy(symbol)
        out.symbols[key].node = nil
    end
    for _, variant in ipairs(def.formed_variants) do
        local entry = table.copy(variant)
        entry.offset = list(entry.offset)
        out.variants[#out.variants + 1] = entry
        for _, name in ipairs({variant.formed_node, variant.active_node}) do
            local node = assert(core.registered_nodes[name])
            out.registered_visuals[name] = {
                mesh = node.mesh, texture = node.tiles[1], collision = node.collision_box.fixed,
                selection = node.selection_box.fixed, drop = node.drop, light_source = node.light_source,
            }
        end
    end
    for rotation = 0, 3 do
        local cells = {}
        for _, cell in ipairs(def.cells) do
            local entry = {offset = list(mb.rotate_offset(cell.relative, rotation))}
            if cell.symbol.face then entry.direction = list(mb.rotate_face(cell.symbol.face, rotation)) end
            cells[#cells + 1] = entry
        end
        out.orientations[rotation + 1] = cells
    end
    assert(core.safe_file_write(core.get_worldpath() .. "/definition.json", core.write_json(out)))
end

local function bind_visuals(controller)
    local def = mb.get_definition(controller == alloy and alloy_id or coke_id)
    local mappings = {}
    for _, entry in ipairs(def.formed_variants) do
        mappings[core.hash_node_position(entry.offset)] = entry
    end
    local expected = controller == alloy and 12 or 3
    equal(#def.formed_variants, expected, "visual count")
    return mappings
end

local function verify_members(pos, controller, parts, old, rotation)
    local mappings = bind_visuals(controller)
    for _, part in ipairs(parts) do
        local actual = at(part.pos)
        if part.role == "air" then
            equal(actual.name, "air", "reserved air")
        else
            local base = old[core.hash_node_position(part.pos)]
            local new_def, old_def = core.registered_nodes[actual.name], core.registered_nodes[base.name]
            local relative = mb.rotate_offset(vector.subtract(part.pos, pos), (4 - rotation) % 4)
            local visual = mappings[core.hash_node_position(relative)]
            if visual then
                equal(actual.name, visual.formed_node, "formed identity")
                equal(new_def.drop, base.name, "ordinary drop")
                equal(actual.param2, (rotation + (visual.rotation_offset or 0)) % 4, "visual orientation")
                assert(core.get_node_boxes("selection_box", part.pos, actual)[1], "selectable member")
                equal(new_def.groups.not_in_creative_inventory, 1, "hidden member")
                if controller == coke then
                    for i = 1, 5 do equal(new_def.tiles[i], "luantorio_refractory_casing.png", "matching background") end
                    equal(new_def.tiles[6], "luantorio_coke_oven_" .. part.port_id .. ".png", "connector face")
                    equal(actual.param2, base.param2, "cube port front")
                    equal(new_def.drawtype, old_def.drawtype, "original drawtype")
                    for _, shape in ipairs({"collision_box", "selection_box"}) do
                        local before = core.get_node_boxes(shape, part.pos, base)
                        local after = core.get_node_boxes(shape, part.pos, actual)
                        equal(core.write_json(after), core.write_json(before), "original " .. shape)
                    end
                else
                    equal(new_def.drawtype, "mesh", "segmented mesh")
                end
            else
                equal(actual.name, base.name, "expected ordinary member")
                equal(actual.param2, base.param2, "ordinary orientation")
            end
            if part.port_id then
                local port = assert(mb.get_port(part.pos), part.port_id .. " not bound")
                equal(port.port_id, part.port_id, "binding port identity")
                assert(vector.equals(port.direction, part.direction))
                assert(vector.equals(port.controller, pos))
                assert(not inv(part.pos):get_lists() or not next(inv(part.pos):get_lists()), "port owns no Items")
                equal(meta(part.pos):get_int("energy"), 0, "port owns no FE")
            end
        end
    end
end

local function restore_after_lifecycle(pos, controller, ports, parts, old)
    local first = controller == alloy and ports.input_a or ports.coal_input
    local product = controller == alloy and ports.output or ports.coke_output
    local input_inv = controller == alloy and "src_a" or "src"
    local item = controller == alloy and "default:steel_ingot" or "default:coal_lump"
    local source = vector.add(first.pos, first.direction)
    local uid = meta(pos):get_string("mb_uid")
    local instance = mb.get_instance(pos)
    local ok, status = mb.form(pos)
    assert(ok and status == "already_formed")
    equal(mb.get_instance(pos).generation, instance.generation, "idempotent formation")
    equal(storage.insert(first.pos, item, 1, vector.offset(first.pos, 0, 1, 0)), 1, "wrong input face")
    equal(storage.insert(product.pos, item, 1, vector.add(product.pos, product.direction)), 1, "output-only port")
    equal(storage.insert(first.pos, item, 5, source), 0, "accepted port input")

    if controller == alloy then
        local b = ports.input_b
        equal(storage.insert(b.pos, item, 1, vector.add(b.pos, b.direction)), 1, "fixed recipe role")
        equal(storage.insert(b.pos, prefix .. "coal_coke", 1, vector.add(b.pos, b.direction)), 0, "Input B")
        meta(pos):set_int("energy", 880)
    else
        equal(fluid.insert(pos, "creosote", "creosote", 12, {kind = "internal"}), 0, "coke tank state")
    end
    assert(tick(pos))
    equal(at(pos).name, controller .. "_active", "active appearance")
    local work = meta(pos):get_string("work_progress")
    local old_fe = meta(pos):get_int("energy")
    local liquid = controller == coke and fluid.get_amount(pos, "creosote")
    if controller == alloy then
        local hot = core.registered_nodes[controller .. "_active"]
        local idle = core.registered_nodes[controller .. "_formed"]
        equal(hot.mesh, idle.mesh, "identical idle and active mesh")
        equal(core.write_json(hot.selection_box), core.write_json(idle.selection_box), "identical selection")
        equal(core.write_json(hot.collision_box), core.write_json(idle.collision_box), "identical collision")
        equal(hot.light_source, 5, "retained light level")
    end
    local compare = core.compare_block_status
    core.compare_block_status = function(where, wanted)
        if vector.equals(where, pos) and wanted == "active" then return false end
        return compare(where, wanted)
    end
    local suspended = mb.refresh(pos)
    core.compare_block_status = compare
    equal(suspended, "suspended", "temporary unavailable block")
    assert(not mb.get_port(first.pos), "suspended transfers blocked")
    equal(mb.refresh(pos), "formed", "resume validates bindings")
    equal(meta(pos):get_string("work_progress"), work, "progress across controlled suspension")

    core.remove_node(product.pos)
    mb.notify_node_changed(product.pos)
    equal(mb.get_state(pos), "invalid", "damage invalidation")
    assert(not mb.get_port(first.pos))
    equal(at(product.pos).name, "air", "missing port remains missing")
    stack(pos, input_inv, item .. " 5")
    equal(meta(pos):get_int("energy"), old_fe, "stored FE after damage")
    equal(meta(pos):get_string("work_progress"), work, "progress after damage")
    if liquid then equal(fluid.get_amount(pos, "creosote"), liquid, "retained Creosote") end
    place(product.pos, product.nodes[1], facing(product.direction))
    assert(mb.form(pos))
    assert(mb.unform(pos))
    for _, part in ipairs(parts) do
        local base, restored = old[core.hash_node_position(part.pos)], at(part.pos)
        equal(restored.name, base.name, "construction identity restored")
        equal(restored.param2, base.param2, "construction orientation restored")
    end
    equal(meta(pos):get_string("work_progress"), work, "progress after unforming")
    equal(meta(pos):get_string("mb_uid"), uid, "controller ownership after visual transitions")
    if liquid then equal(fluid.get_amount(pos, "creosote"), liquid, "tank after unforming") end
end

local function restore_after_mapblock_load()
    local pos = p(36, 20)
    local ports, _, original = build(pos, alloy, 0)
    assert(mb.form(pos))
    local reload, replaced = ports.input_a.pos, ports.input_b.pos
    local get_node = core.get_node_or_nil
    core.get_node_or_nil = function(where)
        if vector.equals(where, reload) or vector.equals(where, replaced) then return nil end
        return get_node(where)
    end
    local ok, reason = mb.unform(pos)
    core.get_node_or_nil = get_node
    assert(ok, reason)
    assert(at(reload).name ~= original[core.hash_node_position(reload)].name)
    local recover
    for _, lbm in ipairs(core.registered_lbms) do
        if lbm.name == "luantorio:recover_multiblock" then recover = lbm.action; break end
    end
    assert(recover, "multiblock load callback")
    recover(reload, at(reload))
    equal(at(reload).name, original[core.hash_node_position(reload)].name, "load restores the construction port")
    equal(at(reload).param2, original[core.hash_node_position(reload)].param2, "load restores the facedir")
    place(replaced, prefix .. "industrial_casing", 2)
    recover(replaced, at(replaced))
    equal(at(replaced).name, prefix .. "industrial_casing", "late recovery leaves the replacement")
    place(replaced, ports.input_b.nodes[1], facing(ports.input_b.direction))
    assert(mb.form(pos))
    local new_instance = assert(mb.get_instance(pos))
    recover(reload, at(reload))
    equal(mb.get_instance(pos).id, new_instance.id, "late recovery leaves the new binding")
    assert(mb.get_port(reload))
end

local function lifecycle()
    invariant_state()
    dump_definition()
    local form_times = {[alloy] = 0, [coke] = 0}
    for rotation = 0, 3 do
        for i, controller in ipairs({alloy, coke}) do
            local pos = p(8 * rotation, 9 * i)
            local ports, parts, old = build(pos, controller, rotation)
            equal(#parts, controller == alloy and 12 or 27, "stable footprint")
            local before = core.get_us_time()
            assert(mb.form(pos))
            form_times[controller] = form_times[controller] + core.get_us_time() - before
            verify_members(pos, controller, parts, old, rotation)
            restore_after_lifecycle(pos, controller, ports, parts, old)
        end
    end
    local standalone = place(p(30, 18), prefix .. "item_input_port", 2)
    assert(not mb.get_port(standalone), "standalone port does not transfer")
    equal(core.registered_nodes[at(standalone).name].tiles[1], "luantorio_industrial_casing.png", "universal casing art")
    local forged_visual = place(p(31, 18), prefix .. "coke_oven_formed_creosote_output", 2)
    assert(not mb.get_port(forged_visual))
    local endpoint, node = fluid.endpoint(forged_visual, true)
    assert(endpoint and #endpoint.faces(forged_visual, node) == 0
        and #endpoint.requests(forged_visual, node) == 0, "formed name alone must not authorize transfer")
    restore_after_mapblock_load()
    log("Load callback restored the simulated absent member and left replacement nodes and new bindings intact")
    log(("Four rotations, bindings, energy and volume retention, damage, suspension and reformation passed. "
        .. "Mean formation time was %.1f us for the Alloy Furnace and %.1f us for the Coke Oven."):format(
        form_times[alloy] / 4, form_times[coke] / 4))
end

local function path(positions, target, tier)
    for i, pos in ipairs(positions) do
        place(pos, prefix .. (tier == 1 and "conveyor" or "conveyor_t2"),
            facing(vector.subtract(positions[i + 1] or target, pos)))
    end
    l.conveyor.rebuild_line_at(positions[1])
end
local function cache(pos, name, count)
    place(pos, prefix .. "cache")
    if name then equal(storage.insert(pos, name, count), 0, "source cache seed") end
    return pos
end
local function cache_count(pos, expected)
    local _, item, count = storage.get_cache_network(pos)
    return item == expected and count or 0
end
local function cable(pos, tier)
    place(pos, prefix .. (tier == 2 and "cable_mv" or "cable_lv"))
    energy.on_node_placed(pos)
end
local function generator(pos)
    place(pos, prefix .. "solid_generator")
    energy.on_node_placed(pos)
    assert(l.insert_generator_fuel(pos, ItemStack("default:coal_lump 2")):is_empty())
end

core.register_node("thermal_test:mv_source", {tiles = {"default_steel_block.png"}})
energy.register_node("thermal_test:mv_source", {
    role = "generator", tier = 2, capacity = 32000, max_input = 0, max_output = 640,
})

local function complete_heavy_industry(lines)
    local steel = prefix .. "steel_ingot"
    local stock = {}
    for _, line in ipairs(lines) do
        local extracted = storage.extract(line.target, steel, 12)
        assert(extracted == 12)
        stock[steel] = (stock[steel] or 0) + extracted
    end
    local function take(name, count)
        assert((stock[name] or 0) >= count, "missing " .. name)
        stock[name] = stock[name] - count
    end
    local constructor = p(35,10)
    place(constructor,prefix .. "constructor")
    generator(p(34,8)); generator(p(36,8))
    for x=34,36 do cable(p(x,9),1) end
    local allocator
    for _, step in ipairs(core.registered_globalsteps) do
        if debug.getinfo(step,"S").source:match("/api_energy%.lua$") then allocator=step; break end
    end
    assert(allocator)
    local used=0
    for _, job in ipairs({{"reinforced_plate",7},{"steel_shaft",2},{"steel_gear",1},{"steel_impeller",1}}) do
        local recipe = assert(l.recipes.get_constructing(job[1]))
        local count = job[2]*recipe.input_count
        take(recipe.input,count)
        inv(constructor):set_stack("src",1,recipe.input .. " " .. count)
        meta(constructor):set_string("recipe_id",recipe.id)
        local output=ItemStack(recipe.output)
        local expected=output:get_count()*job[2]
        for _=1,130 do
            tick(p(34,8)); tick(p(36,8))
            allocator(.5); allocator(.5)
            local before=meta(constructor):get_int("energy")
            tick(constructor)
            used=used+before-meta(constructor):get_int("energy")
            if inv(constructor):get_stack("dst",1):get_count()==expected then break end
        end
        equal(inv(constructor):get_stack("dst",1):get_count(),expected,"Constructor processed actual Steel")
        stock[output:get_name()]=expected
        inv(constructor):set_stack("dst",1,"")
    end
    equal(used,3200,"controller component FE")
    for id,n in pairs({induction_coil=3,brass_bushing=1,brass_tube=2,stamped_refractory_casing=1,
        electrum_wire=1,insulating_substrate=1}) do stock[prefix .. id]=n end
    local function make(id)
        local name=prefix .. id
        local row=core.get_craft_recipe(name)
        local items={}
        for i=1,#row.items do
            items[i]=row.items[i] or ""
            if items[i]~="" then take(items[i],1) end
        end
        local result=core.get_craft_result({method="normal",width=row.width,items=items}).item
        equal(result:get_name(),name,"actual construction recipe")
        stock[name]=(stock[name] or 0)+result:get_count()
    end
    make("reinforced_casing")
    make("coal_power_plant_controller")
    make("assembler_controller")
    take(prefix .. "coal_power_plant_controller",1)
    take(prefix .. "assembler_controller",1)
    local plant, assembler = p(31,25), p(39,26)
    local pp=build(plant,prefix .. "coal_power_plant_controller",0)
    local ap=build(assembler,prefix .. "assembler_controller",0)
    assert(mb.form(plant) and mb.form(assembler))
    local function outside(port,n)
        return vector.add(port.pos,vector.multiply(port.direction,n or 1))
    end
    for _, port in ipairs({pp.power,ap.power}) do
        local contact=outside(port)
        for y=contact.y,1004 do cable(vector.new(contact.x,y,contact.z),2) end
        for z=contact.z,36 do cable(vector.new(contact.x,1004,z),2) end
    end
    for x=outside(pp.power).x,outside(ap.power).x do cable(vector.new(x,1004,36),2) end
    local plant_grid, assembly_grid=energy.get_grid(pp.power.pos),energy.get_grid(ap.power.pos)
    assert(plant_grid and plant_grid==assembly_grid,"Plant and Assembler MV grid must share one component")
    local water=assert(pp.water_input)
    local pipe=outside(water)
    local tank=outside(water,2)
    place(pipe,prefix .. "brass_pipe")
    place(tank,prefix .. "fluid_tank",facing(vector.multiply(water.direction,-1)))
    assert(l.fluid_network.rebuild(pipe))
    assert(l.fluid_network.can_connect(pipe,water.pos),"Plant Water connection")
    assert(l.fluid_network.can_connect(pipe,tank),"Supply tank Water connection")
    equal(fluid.insert(tank,"main","water",20,{kind="internal"}),0,"supply tank Water")
    inv(plant):set_stack("fuel",1,"default:coal_lump")
    mb.resource_changed(plant,"on_inventory_changed","fuel")
    take(prefix .. "steel_shaft",1); take(prefix .. "reinforced_plate",1)
    inv(assembler):set_stack("src_a",1,prefix .. "steel_shaft")
    inv(assembler):set_stack("src_b",1,prefix .. "reinforced_plate")
    mb.resource_changed(assembler,"on_inventory_changed","src_a")
    local started=core.get_us_time()
    local function wait_for_rotor()
        if inv(assembler):get_stack("dst",1):get_count()==0 then
            assert(core.get_us_time()-started<18000000,
                ("Rotor timeout: tank %d L, plant %d L/%d FE, assembler %d FE, state %s")
                    :format(fluid.get_amount(tank,"main"),fluid.get_amount(plant,"water"),meta(plant):get_int("energy"),
                    meta(assembler):get_int("energy"),mb.get_state(assembler)))
            core.after(.15,wait_for_rotor)
            return
        end
        stack(assembler,"dst",prefix .. "rotor")
        equal(stock[steel],3,"Steel remainder")
        log(("24 Steel and 6 L Creosote; 3200 FE for components; Water from a tank through a Brass Pipe powered the new MV Rotor batch in %.2f s")
            :format((core.get_us_time()-started)/1000000))
        done()
    end
    core.after(.15,wait_for_rotor)
end

local function logistics()
    local lines = {}
    local started = core.get_us_time()
    local batches = suite == "heavy" and 3 or 1
    for tier = 1, 2 do
        local z = (tier - 1) * 16
        local furnace = p(5, z - 1)
        build(p(0, z), coke, 0)
        build(furnace, alloy, 0)
        assert(mb.form(p(0, z)) and mb.form(furnace))
        cache(p(-3, z), "default:coal_lump", batches)
        cache(p(2, z - 1), "default:steel_ingot", 4*batches)
        cache(p(9, z - 1))
        path({p(-2, z)}, p(-1, z), tier)
        path({p(2, z), p(3, z)}, p(4, z), tier)
        path({p(3, z - 1)}, p(4, z - 1), tier)
        path({p(7, z - 1), p(8, z - 1)}, p(9, z - 1), tier)
        for x = 5, 7 do cable(p(x, z + 1), 1) end
        generator(p(5, z + 2))
        generator(p(7, z + 2))
        for _, distance in ipairs({3, 4}) do place(p(0, z + distance), prefix .. "brass_pipe") end
        place(p(0, z + 5), prefix .. "fluid_tank", 2)
        local outlet = p(0, z + 2)
        assert(l.fluid_network.rebuild(p(0, z + 3)))
        assert(l.fluid_network.can_connect(p(0, z + 3), outlet))
        local endpoint, node = fluid.endpoint(outlet, true)
        local faces = endpoint and endpoint.faces(outlet, node)
        assert(faces and #faces == 1 and vector.equals(faces[1], vector.new(0, 0, 1)))
        lines[#lines + 1] = {tier = tier, z = z, target = p(9, z - 1), tank = p(0, z + 5), furnace = furnace}
    end

    local mv_probe = p(24, 0)
    build(mv_probe, alloy, 0)
    assert(mb.form(mv_probe))
    cable(p(25, 2), 2)
    place(p(25, 3), "thermal_test:mv_source")
    meta(p(25, 3)):set_int("energy", 20000)
    energy.on_node_placed(p(25, 3))

    local fluid_probe = p(24, 14)
    build(fluid_probe, coke, 0)
    assert(mb.form(fluid_probe))
    place(p(24, 17), prefix .. "brass_pipe")
    place(p(24, 18), prefix .. "fluid_tank", 2)
    assert(l.fluid_network.rebuild(p(24, 17)))
    equal(fluid.insert(fluid_probe, "creosote", "creosote", 12, {kind = "internal"}), 0, "fluid-rate fixture")
    local endpoint = assert(mb.get_port(p(24, 16)))
    equal(endpoint.max_transfer, 4, "Creosote port limit")
    assert(vector.equals(endpoint.direction, vector.new(0, 0, 1)))
    local device = assert(fluid.endpoint(endpoint.pos))
    local requests = device.requests(endpoint.pos)
    equal(#requests, 1, "one outward Creosote transfer")
    equal(requests[1].limit, 2, "Creosote limit per half-second cycle")

    local plant, transformer, powered_furnace = p(13, 25), p(16, 30), p(23, 26)
    build(plant, prefix .. "coal_power_plant_controller", 0)
    build(transformer, prefix .. "transformer_mv_lv_controller", 0)
    build(powered_furnace, alloy, 0)
    assert(mb.form(plant) and mb.form(transformer) and mb.form(powered_furnace))
    for z = 28, 30 do cable(p(14, z), 2) end
    for x = 18, 24 do cable(p(x, 30), 1) end
    for z = 28, 29 do cable(p(24, z), 1) end
    inv(plant):set_stack("fuel", 1, "default:coal_lump")
    equal(fluid.insert(plant, "water", "water", 20, {kind = "internal"}), 0, "plant Water")
    mb.resource_changed(plant, "on_inventory_changed", "fuel")
    inv(powered_furnace):set_stack("src_a", 1, "default:steel_ingot 4")
    inv(powered_furnace):set_stack("src_b", 1, prefix .. "coal_coke")
    mb.resource_changed(powered_furnace, "on_inventory_changed", "src_a")

    local function sample()
        local elapsed = (core.get_us_time() - started) / 1000000
        local ready = true
        for _, line in ipairs(lines) do
            if not line.done and cache_count(line.target, prefix .. "steel_ingot") == 4*batches
                    and fluid.get_amount(line.tank, "main") == batches then
                line.done = true
                log(("Conveyor T%d delivered %d Steel and %d L of Creosote in %.3f s including startup"):format(
                    line.tier, 4*batches, batches, elapsed))
            end
            ready = ready and line.done
        end
        local plant_line_done = inv(powered_furnace):get_stack("dst", 1):get_count() == 4
        if (not ready or not plant_line_done) and elapsed < (batches == 1 and 37 or 78) then
            core.after(.12, sample)
            return
        end
        for _, line in ipairs(lines) do
            assert(line.done, ("T%d line incomplete. Alloy status %s, input A %s, input B %s, Steel %d, Creosote %d"):format(
                line.tier, l.alloy_furnace.view(line.furnace).status,
                inv(line.furnace):get_stack("src_a", 1):to_string(),
                inv(line.furnace):get_stack("src_b", 1):to_string(),
                cache_count(line.target, prefix .. "steel_ingot"), fluid.get_amount(line.tank, "main")))
        end
        equal(meta(mv_probe):get_int("energy"), 0, "MV rejected by rear LV port")
        local delivered = assert(fluid.get_tank(p(24, 18), "main"))
        equal(delivered.amount, 12, "Creosote round trip")
        equal(delivered.fluid_id, "creosote", "unchanged fluid type")
        stack(powered_furnace, "dst", prefix .. "steel_ingot 4")
        log("Coal Power Plant supplied a Steel batch through the MV–LV Transformer and the formed LV port")
        log("Coke items, rear LV and Creosote port routing verified")
        if suite == "heavy" then complete_heavy_industry(lines) else done() end
    end
    core.after(.12, sample)
end

local function restart()
    local a, c = p(4, 4), p(13, 4)
    if saved:get_int("started") == 0 then
        build(a, alloy, 0)
        build(c, coke, 2)
        assert(mb.form(a) and mb.form(c))
        inv(a):set_stack("src_a", 1, "default:steel_ingot 8")
        inv(a):set_stack("src_b", 1, prefix .. "coal_coke 2")
        meta(a):set_int("energy", 2000)
        inv(c):set_stack("src", 1, "default:coal_lump 3")
        equal(fluid.insert(c, "creosote", "creosote", 16, {kind = "internal"}), 0, "saved Creosote")
        assert(tick(a) and tick(c))
        equal(at(a).name, alloy .. "_active", "saved modern active mesh")
        equal(at(c).name, coke .. "_active", "saved active Coke casing")
        local data = {}
        for i, pos in ipairs({a, c}) do
            core.get_node_timer(pos):stop()
            local instance = mb.get_instance(pos)
            data[i] = {uid = meta(pos):get_string("mb_uid"), id = instance.id, generation = instance.generation}
        end
        saved:set_string("owners", core.write_json(data))
        saved:set_int("started", 1)
        done("saved newly formed active machines")
        return
    end
    local owners = core.parse_json(saved:get_string("owners"))
    for i, pos in ipairs({a, c}) do
        equal(mb.refresh(pos), "formed", "normal restart restores formed instance")
        local instance = mb.get_instance(pos)
        equal(instance.id, owners[i].id, "saved instance")
        equal(instance.generation, owners[i].generation, "saved generation")
        equal(meta(pos):get_string("mb_uid"), owners[i].uid, "saved placement")
        for _, port in ipairs(mb.get_ports(pos)) do assert(mb.get_port(port.pos)) end
    end
    l.alloy_furnace.enable(a, false)
    l.coke_oven.set_enabled(c, false)
    equal(at(a).name, alloy .. "_formed", "idle mesh retains formed state")
    equal(at(c).name, coke, "idle Coke controller retains casing")
    stack(a, "src_a", "default:steel_ingot 8")
    stack(a, "src_b", prefix .. "coal_coke 2")
    stack(c, "src", "default:coal_lump 3")
    assert(meta(a):get_int("work_progress") >= 80)
    assert(meta(c):get_float("work_progress") >= 1)
    equal(fluid.get_amount(c, "creosote"), 16, "saved tank and no duplicate completion")
    log("Active visuals, saved placement and instance identities, work and stored Creosote retained on restart")
    done()
end

core.after(0, function()
    core.emerge_area(vector.offset(p(-16, -16), 0, -3, 0), vector.offset(p(47, 47), 0, 3, 0),
        function(_, _, left)
            if left ~= 0 then return end
            for x = -16, 47, 16 do
                for y = 992, 1008, 16 do
                    for z = -16, 47, 16 do assert(core.forceload_block(vector.new(x, y, z), true)) end
                end
            end
            core.after(.85, function()
                if suite == "baseline" then
                    invariant_state()
                    log("Pre-change patterns, construction geometry, ports, resource and recipe contracts recorded")
                    done()
                elseif suite == "lifecycle" then lifecycle(); done()
                elseif suite == "logistics" or suite == "heavy" then logistics()
                elseif suite == "restart" then restart()
                else error("Unknown fixture suite") end
            end)
        end)
end)
