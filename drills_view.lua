local S = core.get_translator("luantorio")
local drills = luantorio.drills
local view = {interval = 0.065}
luantorio.drills.view = view

local displays, images = {}, {}
local preference = "luantorio:drill_native_view"

for tier = 1, 3 do
    local base = "luantorio_drill_t" .. tier
    local idle = base .. "_held.png"
    local frames = {idle = idle}
    for frame = 0, 5 do
        frames[frame] = ("[combine:512x512:0,0=%s_spin.png\\^[sheet\\:3x2\\:%d,%d:" ..
            "256,0=%s\\^[sheet\\:2x1\\:1,0"):format(base, frame % 3, math.floor(frame / 3), idle)
    end
    if tier == 2 then
        for key,image in pairs(frames) do
            frames[key] = "(" .. image .. ")^luantorio_biofuel_drill_held.png"
        end
    end
    images[tier] = frames
end

local function image_scale(name)
    local info = core.get_player_window_information(name)
    local size = info and info.size
    local width, height = 1280, 800
    if size and size.x > 0 and size.y > 0 then width, height = size.x, size.y end
    local pixels = math.min(height * 0.82, width * 0.58)
    return {x = -100 * pixels / width, y = -100 * pixels / height}
end

local function clear(player, name, display)
    if not display then return end
    player:hud_remove(display.id)
    player:hud_set_flags({wielditem = true})
    displays[name] = nil
end

local function can_spin(player, state, tool)
    return state and state.head_remaining > 0
        and (tool.tier == 1 or (tool.tier == 2 and (state.biofuel >= luantorio.tool_fuel.wood or state.auto_refuel))
            or (tool.tier == 3 and state.energy >= drills.energy_per_node))
        and player:get_player_control().dig
end

function view.update(player, stack, tool)
    local name = player:get_player_name()
    local display = displays[name]
    if not tool or player:get_hp() <= 0 or player:get_meta():get_int(preference) == 1 then
        clear(player, name, display)
        return
    end
    local camera = player:get_camera().mode
    if camera == "third" or camera == "third_front" then
        clear(player, name, display)
        return
    end
    local now = core.get_us_time()
    local frames = images[tool.tier]
    if not display then
        if not player:hud_get_flags().wielditem then return end
        local scale = image_scale(name)
        local id = player:hud_add({
            type = "image", name = "Luantorio drill wield view", text = frames.idle,
            position = {x = 1, y = 1}, alignment = {x = -1, y = -0.28},
            scale = scale, z_index = -200,
        })
        if not id then return end
        player:hud_set_flags({wielditem = false})
        display = {id = id, image = frames.idle, scale = scale, resize_at = now + 500000}
        displays[name] = display
    end
    if now >= display.resize_at then
        local scale = image_scale(name)
        if scale.x ~= display.scale.x or scale.y ~= display.scale.y then
            player:hud_change(display.id, "scale", scale)
            display.scale = scale
        end
        display.resize_at = now + 500000
    end
    local image = frames.idle
    if can_spin(player, drills.read(stack), tool) then
        display.started_at = display.started_at or now
        image = frames[math.floor((now - display.started_at) / (view.interval * 1000000)) % 6]
    else
        display.started_at = nil
    end
    if image ~= display.image then
        player:hud_change(display.id, "text", image)
        display.image = image
    end
end

core.register_chatcommand("drillview", {
    description = S("Toggle the drill activation view"),
    func = function(name)
        local player = core.get_player_by_name(name)
        if not player then return false end
        local meta = player:get_meta()
        local use_activation = meta:get_int(preference) == 1
        meta:set_int(preference, use_activation and 0 or 1)
        if not use_activation then clear(player, name, displays[name]) end
        return true, use_activation and S("Drill activation view enabled.") or S("Standard drill view enabled.")
    end,
})

core.register_on_leaveplayer(function(player)
    displays[player:get_player_name()] = nil
end)
