local S = core.get_translator("luantorio")
local conveyor, logistics = luantorio.conveyor, luantorio.logistics
local id = "luantorio:filter_splitter"
local sessions, deadlines = {}, {}
local serial = 0

local function filters(meta)
    local a, b = meta:get_string("filter_a"), meta:get_string("filter_b")
    return a ~= "" and core.parse_json(a) or {}, b ~= "" and core.parse_json(b) or {}
end

function logistics.set_filter(pos, side, index, name)
    if core.get_node(pos).name ~= id or (side ~= "a" and side ~= "b")
            or type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > 16
            or type(name) ~= "string" or (name ~= "" and not core.registered_items[name]) then return false end
    local meta = core.get_meta(pos)
    local a, b = filters(meta)
    local list, other = side == "a" and a or b, side == "a" and b or a
    if name ~= "" then
        for i = 1, 16 do
            if other[i] == name or (i ~= index and list[i] == name) then return false end
        end
    end
    for i = 1, 16 do list[i] = list[i] or "" end
    list[index] = name
    meta:set_string("filter_" .. side, core.write_json(list))
    return true
end

logistics.inserters[id] = function(pos, node, item, count, source)
    local back = conveyor.get_machine_face_dir(node, "back")
    if source and not vector.equals(source, vector.add(pos, back)) then return count end
    local key = core.hash_node_position(pos)
    local time = conveyor.now()
    if time < (deadlines[key] or 0) then return count end
    return logistics.route_junction(key, count, function()
        local a, b = filters(core.get_meta(pos))
        local face = table.indexof(a, item) ~= -1 and "left" or table.indexof(b, item) ~= -1 and "right" or "front"
        local target = vector.add(pos, conveyor.get_machine_face_dir(node, face))
        if luantorio.storage.insert(target, item, 1, pos) ~= 0 then return count end
        deadlines[key] = time + 125000
        return count - 1
    end)
end

local function allowed(pos, player)
    return luantorio.multiblock.can_access(pos, player)
        and core.check_player_privs(player:get_player_name(), "interact")
end

local function render(session, player, feedback)
    local fs = core.formspec_escape
    local name = player:get_player_name()
    local a, b = filters(core.get_meta(session.pos))
    local direction = conveyor.get_machine_face_dir(core.get_node(session.pos), "front")
    local parts = {"formspec_version[8]size[12.25,8.4]",
        luantorio.machine_ui.label(.35,.38,S("Filter Splitter")),
        luantorio.machine_ui.label(6.6,.38,S("Forward (unmatched) @1",core.pos_to_string(direction))),
        luantorio.machine_ui.label(.35,.92,S("Left filter")),
        luantorio.machine_ui.label(6.35,.92,S("Right filter")),
        "field[.35,6.35;7.1,.8;item;"..fs(S("Exact registered item name"))..";]",
        "button[7.7,6.35;2,.8;use_held;"..fs(S("Use held item")).."]",
        "button[9.9,6.35;1.9,.8;set;"..fs(S("Set filter")).."]",
        luantorio.machine_ui.label(.35,7.55,feedback or S("Select a filter position, then enter an item name or use the held item.")),
    }
    for j, list in ipairs({a,b}) do
        local side = j == 1 and "a" or "b"
        local start = j == 1 and .40 or 6.40
        for index = 1, 16 do
            local x, y = start+(index-1)%4*1.14, 1.25+math.floor((index-1)/4)*1.02
            local item = list[index] or ""
            local field = side .. index
            if side == session.side and index == session.index then
                parts[#parts+1] = ("box[%.2f,%.2f;1,1;#DB9D44]"):format(x-.02,y-.02)
            end
            parts[#parts+1] = (item == "" and ("button[%.2f,%.2f;.96,.96;%s;]"):format(x,y,field)
                or ("item_image_button[%.2f,%.2f;.96,.96;%s;%s;]"):format(x,y,fs(item),field))
            if item ~= "" then parts[#parts+1] = "tooltip["..field..";"..fs(luantorio.machine_ui.item_name(item)).."]" end
        end
        parts[#parts+1] = ("button[%.2f,5.45;2.2,.65;clear_%s;%s]"):format(start,side,fs(S("Clear list")))
    end
    parts[#parts+1] = "button[9.9,7.48;1.9,.62;clear_slot;"..fs(S("Clear entry")).."]"
    core.show_formspec(name, session.form, table.concat(parts))
end

core.register_node(id, {
    description = S("Filter Splitter"), groups = {cracky = 2}, paramtype2 = "facedir",
    tiles = {"luantorio_filter_splitter_top.png", "luantorio_splitter_side.png",
        "luantorio_filter_splitter_right.png", "luantorio_filter_splitter_left.png",
        "luantorio_splitter_input.png", "luantorio_filter_splitter_forward.png"},
    on_construct = function(pos)
        serial = serial + 1
        core.get_meta(pos):set_string("filter_uid", core.get_us_time()..":"..serial)
    end,
    can_dig = logistics.can_dig,
    after_place_node = function(pos) conveyor.update_adjacent(pos) end,
    on_destruct = function(pos) deadlines[core.hash_node_position(pos)] = nil end,
    after_dig_node = function(pos) conveyor.update_adjacent(pos) end,
    on_rightclick = function(pos, _, player, stack)
        if allowed(pos, player) then
            serial = serial + 1
            local session = {pos = vector.copy(pos), uid = core.get_meta(pos):get_string("filter_uid"),
                form = "luantorio:filter_splitter_"..serial, side = "a", index = 1}
            sessions[player:get_player_name()] = session
            render(session, player)
        end
        return stack
    end,
})
conveyor.register_machine_ports(id,{inputs={back=true},outputs={left=true,right=true,front=true}})
core.register_craft({output=id,recipe={
    {"luantorio:iron_plate","luantorio:basic_control_circuit","luantorio:iron_plate"},
    {"luantorio:servo_motor","luantorio:splitter","luantorio:servo_motor"},
    {"","luantorio:electrum_wire",""},
}})

core.register_on_player_receive_fields(function(player, form, fields)
    local name = player:get_player_name()
    local session = sessions[name]
    if not session or session.form ~= form then return end
    local pos = session.pos
    if fields.quit or not allowed(pos, player) or core.get_node(pos).name ~= id
            or session.uid ~= core.get_meta(pos):get_string("filter_uid") then
        sessions[name] = nil
        return true
    end
    local feedback
    for field in pairs(fields) do
        local side, index = field:match("^([ab])(%d+)$")
        index = tonumber(index)
        if side and index >= 1 and index <= 16 then session.side, session.index = side, index end
    end
    if fields.clear_a or fields.clear_b then
        core.get_meta(pos):set_string(fields.clear_a and "filter_a" or "filter_b", "")
    elseif fields.clear_slot or fields.set or fields.use_held then
        local item = fields.clear_slot and "" or fields.use_held and player:get_wielded_item():get_name() or fields.item
        if not logistics.set_filter(pos,session.side,session.index,item) then feedback = S("Unknown or duplicate filter item.") end
    end
    render(session, player, feedback)
    return true
end)

core.register_on_leaveplayer(function(player) sessions[player:get_player_name()] = nil end)
