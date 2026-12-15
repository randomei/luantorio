local mb, fluid = luantorio.multiblock, luantorio.fluids
local mode = core.settings:get("modeler_fixture_mode")
local modpath = core.get_modpath("modeler_runtime")
local save = core.get_mod_storage()
local center = vector.new(0, 1000, 0)

if mode == "fixture" then
    local geometry = dofile(modpath .. "/service_module_geometry.lua")
    local base = "modeler_runtime:controller"
    core.register_node(base, {
        tiles = {"luantorio_industrial_casing.png"}, paramtype2 = "facedir",
        on_construct = function(pos) core.get_meta(pos):get_inventory():set_size("supply", 1) end,
    })
    local function visual(name, part, texture)
        core.register_node(name, {
            drawtype = "mesh", mesh = part.mesh, tiles = {texture},
            paramtype = "light", paramtype2 = "facedir",
            collision_box = {type = "fixed", fixed = part.collision},
            selection_box = {type = "fixed", fixed = part.selection},
        })
    end
    for _, part in ipairs(geometry) do
        visual(part.formed_node, part, part.texture)
        if part.active_node then visual(part.active_node, part, part.active_texture) end
    end
    mb.register_structure({
        id = "service_module", version = 1, description = "Service Module Fixture", controller = base,
        layers = {{"CBI", "B._"}},
        symbols = {
            B = {nodes = {"luantorio:industrial_casing", "default:steelblock"}, role = "casing"},
            I = {node = "luantorio:item_input_port", role = "item_input",
                port_id = "supply", face = "right", inventory = "supply"},
        },
        formed_variants = geometry.formed_variants,
    })
end

local function array(point)
    return {point.x, point.y, point.z}
end

local function dump_definition(def)
    local result = {
        id = def.id, version = def.version, controller = def.controller,
        layers = def.layers, symbols = {}, variants = {}, orientations = {},
        registered_visuals = {},
    }
    for key, symbol in pairs(def.symbols) do
        local entry = table.copy(symbol)
        entry.node = nil
        result.symbols[key] = entry
    end
    for _, variant in ipairs(def.formed_variants) do
        local entry = table.copy(variant)
        entry.offset = array(variant.offset)
        entry.rotation_offset = variant.rotation_offset or 0
        result.variants[#result.variants + 1] = entry
        for _, name in ipairs({variant.formed_node, variant.active_node}) do
            local node = assert(core.registered_nodes[name])
            result.registered_visuals[name] = {
                mesh = node.mesh, texture = node.tiles[1], collision = node.collision_box.fixed,
                selection = node.selection_box.fixed, drop = node.drop, light_source = node.light_source,
            }
        end
    end
    for rotation = 0, 3 do
        local positions = {}
        for _, cell in ipairs(def.cells) do
            local symbol = cell.symbol
            if symbol.role ~= "air" then
                local point = {offset = array(mb.rotate_offset(cell.relative, rotation))}
                if symbol.face then point.direction = array(mb.rotate_face(symbol.face, rotation)) end
                positions[#positions + 1] = point
            end
        end
        result.orientations[rotation + 1] = positions
    end
    assert(core.safe_file_write(core.get_worldpath() .. "/definition.json", core.write_json(result)))
end

local function place(pos, name, rotation)
    core.set_node(pos, {name = name, param2 = rotation or 0})
end

local function construct(pos, controller, rotation, alternative)
    place(pos, controller, rotation)
    for _, member in ipairs(mb.validate(pos).members) do
        if member.role ~= "controller" and member.role ~= "air" then
            local param = member.direction and core.dir_to_facedir(vector.multiply(member.direction, -1))
            place(member.pos, alternative and member.nodes[2] or member.nodes[1], param)
        end
    end
    assert(mb.form(pos))
end

local function service_module(def)
    for rotation = 0, 3 do
        local alternative = rotation % 2 == 1
        construct(center, def.controller, rotation, alternative)
        assert(mb.is_operational(center))
        local port = assert(mb.get_ports(center)[1])
        local live = assert(mb.get_port(port.pos))
        assert(vector.equals(live.direction, mb.rotate_face("right", rotation)))
        local before = core.get_node(port.pos)
        assert(before.param2 == (rotation + 1) % 4)
        local origin = vector.add(center, mb.rotate_offset(vector.new(1, 0, 0), rotation))
        local name = alternative and "default:steelblock" or "luantorio:industrial_casing"
        assert(core.registered_nodes[core.get_node(origin).name].drop == name)
        assert(mb.set_active(center, true))
        assert(core.get_node(center).name == "modeler_runtime:controller_active")
        assert(mb.unform(center))
        assert(core.get_node(origin).name == name)
        for _, member in ipairs(mb.validate(center).members) do core.remove_node(member.pos) end
    end
end

local function run()
    local selected = mode == "export" and core.settings:get("modeler_fixture_structure")
    local def = assert(mb.get_definition(selected or (mode == "fixture" and "service_module" or "coal_power_plant")))
    dump_definition(def)
    if mode == "fixture" then
        service_module(def)
    elseif mode == "save" then
        construct(center, def.controller, 1)
        local meta = core.get_meta(center)
        meta:set_int("coal_plant_disabled", 1)
        meta:set_int("coal_plant_remaining", 6)
        meta:set_int("energy", 2760)
        meta:get_inventory():set_stack("fuel", 1, "default:coal_lump 9")
        assert(fluid.insert(center, "water", "water", 77, {kind = "internal"}) == 0)
        save:set_string("instance", core.write_json(mb.get_instance(center)))
        save:set_string("uid", meta:get_string("mb_uid"))
    elseif mode == "restore" then
        local before = assert(core.parse_json(save:get_string("instance")))
        assert(mb.is_operational(center))
        local after = assert(mb.get_instance(center))
        for _, key in ipairs({"id", "definition", "version", "rotation", "generation"}) do
            assert(after[key] == before[key], key .. " changed")
        end
        local meta = core.get_meta(center)
        assert(meta:get_string("mb_uid") == save:get_string("uid"))
        assert(meta:get_int("coal_plant_disabled") == 1 and meta:get_int("coal_plant_remaining") == 6)
        assert(meta:get_int("energy") == 2760 and fluid.get_amount(center, "water") == 77)
        assert(meta:get_inventory():get_stack("fuel", 1):to_string() == "default:coal_lump 9")
        for _, member in ipairs(mb.get_members(center)) do
            local node = core.get_node(member.pos)
            if member.role ~= "air" then
                assert(core.registered_nodes[node.name].drawtype == "mesh")
                assert(core.registered_nodes[node.name].drop == member.nodes[1])
            else
                assert(node.name == "air")
            end
        end
    end
    core.log("action", "MODELER TEST PASS " .. mode)
    core.request_shutdown("Modeler fixture complete", false, 0)
end

core.after(0, function()
    core.emerge_area(vector.offset(center, -4, -2, -4), vector.offset(center, 4, 3, 4), function(_, _, left)
        if left ~= 0 then return end
        for x = -16, 0, 16 do
            for z = -16, 0, 16 do
                assert(core.forceload_block(vector.new(x, center.y, z), true))
            end
        end
        core.after(.75, run)
    end)
end)
