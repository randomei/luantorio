local S = core.get_translator("luantorio")
local recipes = luantorio.recipes
local idle, active = "luantorio:forge", "luantorio:forge_active"
local title = S("Forge")
local interval = 1
local max_events = 512
local fuel_wait = S("Waiting for fuel")
local processing = S("Processing")
local lists = {src = true, fuel = true, dst = true}
local ui

local function is_forge(name)
    return name == idle or name == active
end

luantorio.forge = {is_forge = is_forge}

local function can_use(pos, player)
    local player_pos = player and player:is_player() and player:get_pos()
    return player_pos and is_forge(core.get_node(pos).name)
        and vector.distance(pos, player_pos) <= 8
        and not core.is_protected(pos, player:get_player_name())
end

local function get_fuel(stack)
    if stack:is_empty() then return end
    local name = stack:get_name()
    local def = core.registered_items[name]
    if name == "bucket:bucket_lava" or not def or (def.liquidtype and def.liquidtype ~= "none") then return end

    local fuel, after = core.get_craft_result({method = "fuel", width = 1, items = {stack}})
    if fuel.time > 0 and fuel.time < math.huge then
        return fuel, after.items[1]
    end
end

local function fuel_plan(stack)
    local fuel, remaining = get_fuel(stack)
    if not fuel then return end
    -- Engine replacements that do not fit in the fuel slot must stay unconsumed.
    for _, replacement in ipairs(fuel.replacements or {}) do
        if not remaining:add_item(replacement):is_empty() then
            return nil, nil, S("Make room in the fuel slot for its replacement.")
        end
    end
    if remaining:to_string() ~= stack:to_string() then
        return fuel.time, remaining
    end
end

local function batch(inv, recipe)
    if not recipe then return nil, nil, S("No recipe selected") end
    local source = inv:get_stack("src", 1)
    if source:get_name() ~= recipe.input or source:get_count() < recipe.input_count then
        return nil, nil, S("Waiting for ingredients")
    end
    local result = inv:get_stack("dst", 1)
    if not result:add_item(ItemStack(recipe.output)):is_empty() then
        return source, nil, S("Output full")
    end
    return source, result
end

local function percent(value, total)
    if total <= 0 then return 0 end
    return math.floor(math.max(0, math.min(100, 100 * value / total)))
end

local function view(pos)
    local meta = core.get_meta(pos)
    local id = meta:get_string("recipe_id")
    local recipe = recipes.get_forging(id)
    local burn = meta:get_float("burn_time")
    return {
        selected_id = id,
        preview = recipe and {
            label = recipe.label,
            ingredients = {{name = recipe.input, count = recipe.input_count}},
            output = recipe.output,
            cost = S("@1 s", recipe.time),
        },
        status = meta:get_string("status"),
        progress = recipe and percent(meta:get_float("work_progress"), recipe.time) or 0,
        lists = {input = "src", output = "dst"},
        energy = {
            label = S("Fuel"),
            detail = S("Remaining burn time"),
            amount = S("@1 s", math.ceil(burn)),
            percent = percent(burn, meta:get_float("burn_total")),
            list = "fuel",
        },
    }
end

local function effects(pos, node, worked)
    if worked then
        core.sound_play("luantorio_forge_hammer", {pos = pos, gain = 0.26, max_hear_distance = 12}, true)
    end
    core.sound_play("luantorio_forge_fire", {pos = pos, gain = 0.15, max_hear_distance = 8}, true)
    if math.random(3) ~= 1 then return end
    local left = luantorio.conveyor.get_machine_face_dir(node, "left")
    local front = luantorio.conveyor.get_machine_face_dir(node, "front")
    local hearth = vector.add(pos, vector.add(vector.multiply(left, 0.23), vector.multiply(front, 0.04)))
    core.add_particle({
        pos = vector.offset(hearth, 0, -0.18, 0),
        velocity = vector.new(math.random(-10, 10) / 40, 0.55, math.random(-10, 10) / 40),
        acceleration = vector.new(0, -0.65, 0),
        expirationtime = 0.46,
        size = 0.6,
        texture = "[fill:2x2:#FFB35C",
        glow = 8,
    })
end

local function advance(pos, mode)
    local node = core.get_node(pos)
    local meta = core.get_meta(pos)
    local inv = meta:get_inventory()
    local recipe = recipes.get_forging(meta:get_string("recipe_id"))
    local now = core.get_gametime() or 0
    local previous = tonumber(meta:get_string("updated_at")) or now
    local elapsed = math.max(0, now - previous)
    local seconds = elapsed + meta:get_float("catchup_remaining")
    local burn = meta:get_float("burn_time")
    local total = meta:get_float("burn_total")
    local progress = meta:get_float("work_progress")
    if mode == "change" then
        -- New inventory contents only become eligible from this checkpoint.
        burn = math.max(0, burn - seconds)
        seconds = 0
    end

    local worked, status = false, fuel_wait
    for _ = 1, max_events do
        local source, output, blocked = batch(inv, recipe)
        if not source or progress >= recipe.time then progress = 0 end
        if not output then
            burn = math.max(0, burn - seconds)
            seconds = 0
            status = blocked
            break
        end
        if burn <= 0 then
            local fuel, remaining, reason = fuel_plan(inv:get_stack("fuel", 1))
            if not fuel then
                status = reason or fuel_wait
                seconds = 0
                break
            end
            inv:set_stack("fuel", 1, remaining)
            burn, total = fuel, fuel
        end
        status = processing
        if seconds <= 0 then break end

        local needed = recipe.time - progress
        local step = math.min(seconds, burn, needed)
        seconds = seconds - step
        burn = burn - step
        if step == needed then
            -- The copies above were checked before this step. No other callback
            -- can change either inventory until the complete batch is committed.
            source:take_item(recipe.input_count)
            inv:set_stack("src", 1, source)
            inv:set_stack("dst", 1, output)
            progress = 0
        else
            progress = progress + step
        end
        worked = true
    end

    meta:set_string("updated_at", tostring(now))
    meta:set_float("catchup_remaining", seconds)
    meta:set_float("work_progress", progress)
    meta:set_float("burn_time", burn)
    meta:set_float("burn_total", total)
    meta:set_string("status", status)
    meta:set_string("infotext", S("@1: @2", title, status))
    local name = burn > 0 and active or idle
    if node.name ~= name then
        node.name = name
        core.swap_node(pos, node)
    end
    if burn > 0 and elapsed > 0 and mode == "timer" then effects(pos, node, worked) end
    ui.refresh(pos)
    return burn > 0 or seconds > 0 or status == processing
end

local function inventory_changed(pos)
    local pending = advance(pos, "change")
    local timer = core.get_node_timer(pos)
    if pending and not timer:is_started() then timer:start(interval) end
    if not pending then timer:stop() end
end

local function select_recipe(pos, id)
    local meta = core.get_meta(pos)
    if meta:get_string("recipe_id") == id then return end
    if not meta:get_inventory():is_empty("src") or meta:get_float("work_progress") > 0 then
        return S("Remove the ingredients before selecting another recipe.")
    end
    meta:set_string("recipe_id", id)
    inventory_changed(pos)
end

ui = luantorio.machine_ui.register({
    title = title,
    form_prefix = "luantorio:forge_",
    recipes = recipes.forging,
    view = view,
    select = select_recipe,
    can_use = can_use,
})

local function allow_put(pos, list, _, stack, player)
    if not can_use(pos, player) then return 0 end
    if list == "src" then
        local recipe = recipes.get_forging(core.get_meta(pos):get_string("recipe_id"))
        if recipe and stack:get_name() == recipe.input then return stack:get_count() end
    elseif list == "fuel" and get_fuel(stack) then
        return stack:get_count()
    end
    return 0
end

local function on_rightclick(pos, _, player, stack)
    if can_use(pos, player) then
        ui.open(pos, player)
    elseif player and player:is_player() and core.is_protected(pos, player:get_player_name()) then
        core.record_protection_violation(pos, player:get_player_name())
    end
    return stack
end

local function can_dig(pos, player)
    if not can_use(pos, player) then return false end
    local inv = core.get_meta(pos):get_inventory()
    for list in pairs(lists) do
        if not inv:is_empty(list) then return false end
    end
    local caps = player:get_wielded_item():get_tool_capabilities()
    return caps and caps.groupcaps and caps.groupcaps.cracky ~= nil or false
end

local bounds = {
    type = "fixed",
    fixed = {
        {-0.5, -0.5, -0.5, 0.5, -0.3125, 0.5},
        {-0.45, -0.3125, -0.3, -0.03, 0.02, 0.39},
        {0.05, -0.3125, -0.22, 0.45, 0.09, 0.31},
    },
}
local definition = {
    description = title,
    drawtype = "mesh",
    mesh = "luantorio_forge.obj",
    tiles = {"luantorio_forge.png"},
    paramtype = "light",
    paramtype2 = "facedir",
    collision_box = bounds,
    selection_box = bounds,
    groups = {cracky = 2},
    on_construct = function(pos)
        local inv = core.get_meta(pos):get_inventory()
        for list in pairs(lists) do inv:set_size(list, 1) end
        advance(pos, "change")
    end,
    on_rightclick = on_rightclick,
    allow_metadata_inventory_put = allow_put,
    allow_metadata_inventory_take = function(pos, list, _, stack, player)
        return lists[list] and can_use(pos, player) and stack:get_count() or 0
    end,
    allow_metadata_inventory_move = function(pos, from, from_index, to, to_index, count, player)
        if not lists[from] then return 0 end
        local stack = core.get_meta(pos):get_inventory():get_stack(from, from_index)
        return math.min(count, allow_put(pos, to, to_index, stack, player))
    end,
    on_metadata_inventory_put = inventory_changed,
    on_metadata_inventory_take = inventory_changed,
    on_metadata_inventory_move = inventory_changed,
    can_dig = can_dig,
    on_destruct = function(pos)
        core.get_node_timer(pos):stop()
        ui.close(pos)
    end,
    on_timer = function(pos)
        return advance(pos, "timer")
    end,
}

local burning = table.copy(definition)
burning.tiles = {"luantorio_forge_active.png"}
burning.light_source = 8
burning.drop = idle
burning.groups.not_in_creative_inventory = 1
core.register_node(idle, definition)
core.register_node(active, burning)

core.register_lbm({
    name = "luantorio:resume_forge",
    nodenames = {idle, active},
    run_at_every_load = true,
    action = function(pos)
        local pending = advance(pos, "load")
        local timer = core.get_node_timer(pos)
        if pending then timer:start(interval) else timer:stop() end
    end,
})
