local S = core.get_translator("luantorio")
local mb, fluid, recipes = luantorio.multiblock, luantorio.fluids, luantorio.recipes
local oven = {}
luantorio.coke_oven = oven

local controller = "luantorio:coke_oven_controller"
local active = controller .. "_active"
local coke = "luantorio:coal_coke"
local tank_id = "creosote"
local tick_interval = 1
local internal = {kind = "internal"}

if core.registered_items["default:coal_lump"] then
    recipes.register_coking({
        id = "coal_coking", label = S("Coal Coke"), input = "default:coal_lump",
        input_count = 1, output = coke, fluid_output = {fluid_id = "creosote", amount = 1}, time = 12,
    })
end
core.register_craft({type = "fuel", recipe = coke, burntime = 30})

local function ingredient_recipe(stack)
    local recipe = recipes.get_coking_for_input(stack:get_name())
    if recipe and (recipe.allow_custom_input or luantorio.storage.is_plain_stack(stack)) then return recipe end
end

local function set_progress(meta, recipe, progress)
    meta:set_float("work_progress", progress)
    meta:set_string("coking_recipe", progress > 0 and recipe.id or "")
    meta:set_string("coking_signature", progress > 0 and recipe.signature or "")
end

local function inspect(pos, reconcile)
    local meta = core.get_meta(pos)
    local inv = meta:get_inventory()
    local input, output = inv:get_stack("src", 1), inv:get_stack("dst", 1)
    local recipe = ingredient_recipe(input)
    local progress = meta:get_float("work_progress")
    local saved_id = meta:get_string("coking_recipe")
    local saved = progress > 0 and recipes.get_coking(saved_id)
    local invalid = progress > 0 and (not saved or saved.signature ~= meta:get_string("coking_signature")
        or progress >= saved.time)
    if not invalid and progress > 0 and (not recipe or recipe.id ~= saved_id or input:get_count() < recipe.input_count) then
        progress = 0
        if reconcile then set_progress(meta, nil, 0) end
    end
    local tank = fluid.get_tank(pos, tank_id)
    local result = {
        meta = meta, inv = inv, input = input, output = output, tank = tank, enabled = meta:get_int("coking_disabled") == 0,
        recipe = (invalid and (saved or recipe)) or recipe, progress = progress, batches = 0,
    }
    if invalid then result.status = "invalid_recipe"
    elseif not result.enabled then result.status = "disabled"
    elseif not recipe or input:get_count() < recipe.input_count then result.status = "no_input"
    else
        local product = ItemStack(recipe.output)
        local preview = ItemStack(output)
        if not preview:add_item(product):is_empty() then
            result.status = "item_output_full"
        elseif not tank or tank.state ~= "ready" then
            result.status = "recovery_required"
        else
            local by_fluid = math.floor(fluid.space(tank, recipe.fluid_output.fluid_id) / recipe.fluid_output.amount)
            if by_fluid == 0 then
                result.status = "fluid_output_full"
            else
                result.status = "processing"
                result.batches = math.min(math.floor(input:get_count() / recipe.input_count), by_fluid,
                    1 + math.floor(preview:get_free_space() / product:get_count()))
            end
        end
    end
    return result
end

function oven.view(pos)
    local state = inspect(pos, false)
    local details = mb.get_instance(pos)
    return {
        recipe = state.recipe or recipes.get_coking("coal_coking"), progress = state.progress,
        status = state.status, enabled = state.enabled, tank = state.tank,
        structure = details and details.state or "unformed",
    }
end

local function commit(pos, state, amount)
    local recipe, inv = state.recipe, state.inv
    local fluid_id = recipe.fluid_output.fluid_id
    local liters = amount * recipe.fluid_output.amount
    local input, output = ItemStack(state.input), ItemStack(state.output)
    local product = ItemStack(recipe.output)
    product:set_count(amount * product:get_count())
    local ingredient = input:take_item(amount * recipe.input_count)
    assert(ingredient:get_count() == amount * recipe.input_count and output:add_item(product):is_empty(),
        "Coke Oven item reservation no longer fits")

    local ok, err = pcall(function()
        assert(fluid.insert(pos, tank_id, fluid_id, liters, internal) == 0, "Coke Oven Creosote insertion was partial")
        inv:set_stack("dst", 1, output)
        inv:set_stack("src", 1, input)
        assert(inv:get_stack("dst", 1):to_string() == output:to_string()
            and inv:get_stack("src", 1):to_string() == input:to_string(), "Coke Oven inventory commit failed")
    end)
    if ok then return end

    local restored, rollback_error = pcall(function()
        inv:set_stack("src", 1, state.input)
        inv:set_stack("dst", 1, state.output)
        local current = fluid.get_tank(pos, tank_id)
        assert(current and current.state == "ready" and current.amount >= state.tank.amount,
            "Coke Oven fluid snapshot unavailable")
        local added = current.amount - state.tank.amount
        if added > 0 then
            assert(fluid.extract(pos, tank_id, fluid_id, added, internal) == added, "Coke Oven fluid rollback failed")
        end
        local restored_tank = fluid.get_tank(pos, tank_id)
        assert(restored_tank and restored_tank.amount == state.tank.amount
            and restored_tank.fluid_id == state.tank.fluid_id, "Coke Oven fluid rollback could not be verified")
        assert(inv:get_stack("src", 1):to_string() == state.input:to_string()
            and inv:get_stack("dst", 1):to_string() == state.output:to_string(), "Coke Oven inventory rollback failed")
    end)
    if not restored then
        core.log("error", "[Luantorio] Coke Oven rollback at " .. core.pos_to_string(pos) .. ": "
            .. tostring(rollback_error))
    end
    error(tostring(err))
end

local function advance(pos, seconds, context)
    local state = inspect(pos, true)
    if state.status ~= "processing" then return end
    local recipe = state.recipe
    local elapsed = state.progress + seconds
    local completed = math.min(math.floor(elapsed / recipe.time), state.batches)
    if completed > 0 then
        local instance = mb.get_instance(pos)
        local uid = state.meta:get_string("mb_uid")
        if context then
            if not instance or instance.state ~= "suspended" or instance.generation ~= context.generation then return end
        elseif not instance or not mb.is_operational(pos) then
            return
        end
        local current = mb.get_instance(pos)
        local live = inspect(pos, true)
        if not current or current.id ~= instance.id or current.generation ~= instance.generation
                or uid == "" or live.meta:get_string("mb_uid") ~= uid or live.status ~= "processing"
                or live.recipe.signature ~= recipe.signature or live.batches < completed then return end
        commit(pos, live, completed)
    end
    local remainder = completed < state.batches and math.max(0, elapsed - completed * recipe.time) or 0
    set_progress(state.meta, recipe, remainder)
end

local effects, pending_refresh = {}, {}
local function refresh_ui(pos)
    local key = core.hash_node_position(pos)
    if pending_refresh[key] then return end
    pending_refresh[key] = true
    core.after(0, function()
        pending_refresh[key] = nil
        oven.ui.refresh(pos)
    end)
end

local function working(pos, running, smoke)
    mb.set_active(pos, running)
    local key = core.hash_node_position(pos)
    local effect = effects[key]
    if not running then
        if effect and effect.sound then core.sound_stop(effect.sound) end
        effects[key] = nil
        return
    end
    if not effect then
        effect = {
            sound = core.sound_play("luantorio_forge_fire", {
                pos = pos, gain = 0.13, max_hear_distance = 9, loop = true,
            }),
            ticks = 0,
        }
        effects[key] = effect
    end
    if not smoke then return end
    effect.ticks = (effect.ticks + 1) % 3
    if effect.ticks ~= 1 then return end
    local instance = mb.get_instance(pos)
    local offset = mb.rotate_offset(vector.new(0, 1.55, 1), instance.rotation)
    core.add_particle({
        pos = vector.add(pos, offset), velocity = vector.new(0.06, 0.52, -0.02),
        acceleration = vector.new(0.02, 0.10, 0), expirationtime = 1.9, size = 2.4,
        texture = "luantorio_coke_oven_smoke.png",
    })
end

local function synchronize(pos)
    local progress = core.get_meta(pos):get_float("work_progress")
    local state = inspect(pos, true)
    local running = mb.get_state(pos) == "formed" and state.status == "processing"
    working(pos, running)
    local timer = core.get_node_timer(pos)
    if progress > 0 and state.progress == 0 then timer:stop() end
    if running then
        if not timer:is_started() then timer:start(tick_interval) end
    elseif timer:is_started() then
        timer:stop()
    end
    refresh_ui(pos)
end

local function stop(pos)
    working(pos, false)
    local node = core.get_node_or_nil(pos)
    if node and (node.name == controller or node.name == active) then core.get_node_timer(pos):stop() end
    oven.ui.close(pos)
end

local function restart_processing(pos)
    core.get_node_timer(pos):stop()
    synchronize(pos)
end

local function timer(pos)
    -- Account one live second per successful tick. Offline time is reconciled by the multiblock API.
    advance(pos, tick_interval)
    local running = mb.get_state(pos) == "formed" and inspect(pos, true).status == "processing"
    working(pos, running, true)
    refresh_ui(pos)
    return running
end

function oven.set_enabled(pos, enabled)
    local meta = core.get_meta(pos)
    local disabled = enabled and 0 or 1
    if meta:get_int("coking_disabled") == disabled then return end
    meta:set_int("coking_disabled", disabled)
    synchronize(pos)
end

function oven.cancel(pos)
    set_progress(core.get_meta(pos), nil, 0)
    core.get_node_timer(pos):stop()
    synchronize(pos)
end

local definition = {
    description = S("Coke Oven Controller"),
    paramtype2 = "facedir",
    groups = {cracky = 2},
    tiles = {
        "luantorio_refractory_casing.png", "luantorio_refractory_casing.png",
        "luantorio_refractory_casing.png", "luantorio_refractory_casing.png",
        "luantorio_refractory_casing.png", "luantorio_coke_oven_front.png",
    },
    on_construct = function(pos)
        local meta = core.get_meta(pos)
        local inv = meta:get_inventory()
        inv:set_size("src", 1)
        inv:set_size("dst", 1)
        meta:set_string("infotext", S("Coke Oven"))
    end,
    on_timer = timer,
    on_destruct = stop,
    allow_metadata_inventory_put = function(pos, list, _, stack, player)
        return list == "src" and ingredient_recipe(stack) and oven.ui.can_use(pos, player) and stack:get_count() or 0
    end,
    allow_metadata_inventory_take = function(pos, list, _, stack, player)
        return (list == "src" or list == "dst") and oven.ui.can_use(pos, player) and stack:get_count() or 0
    end,
    allow_metadata_inventory_move = function() return 0 end,
    on_metadata_inventory_put = synchronize,
    on_metadata_inventory_take = synchronize,
}

local glow = table.copy(definition)
glow.tiles[6] = "luantorio_coke_oven_front_active.png"
glow.light_source = 4
glow.groups.not_in_creative_inventory = 1
glow.drop = controller
core.register_node(controller, definition)
core.register_node(active, glow)

local storage = {
    tanks = {creosote = {capacity = 50, max_input = 0, max_output = 4, filter = "creosote"}},
    update_visual = synchronize,
}
fluid.register_storage(controller, storage)
fluid.register_storage(active, storage)

oven.ui = luantorio.coke_oven_ui.register(oven)

local refractory_ports = {}
local refractory = "luantorio_refractory_casing.png"
local function register_port(role, base, offset, side)
    local name = "luantorio:coke_oven_formed_" .. role
    local node = table.copy(core.registered_nodes[base])
    node.tiles = {refractory, refractory, refractory, refractory, refractory, "luantorio_coke_oven_" .. role .. ".png"}
    core.register_node(name, node)
    refractory_ports[#refractory_ports + 1] = {
        offset = offset, base_node = base, formed_node = name,
        rotation_offset = core.dir_to_facedir(vector.multiply(mb.rotate_face(side, 0), -1)),
    }
end

register_port("coal_input", "luantorio:item_input_port", vector.new(-1, 0, 0), "left")
register_port("coke_output", "luantorio:item_output_port", vector.new(1, 0, 0), "right")
register_port("creosote_output", "luantorio:fluid_output_port", vector.new(0, 0, 2), "back")

mb.register_structure({
    id = "coke_oven",
    version = 1,
    description = S("Coke Oven"),
    controller = controller,
    active_controller = active,
    formed_variants = refractory_ports,
    layers = {
        {"BBB", "BBB", "BBB"},
        {"ICO", "#.#", "#F#"},
        {"BBB", "B#B", "BBB"},
    },
    symbols = {
        B = {node = "luantorio:refractory_bricks", role = "casing"},
        ["#"] = {node = "luantorio:refractory_casing", role = "casing"},
        I = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "coal_input", inventory = "src", face = "left"},
        O = {node = "luantorio:item_output_port", role = "item_output",
            port_id = "coke_output", inventory = "dst", face = "right"},
        F = {node = "luantorio:fluid_output_port", role = "fluid_output",
            port_id = "creosote_output", tank_id = tank_id, face = "back", max_transfer = 4},
    },
    max_catch_up = 86400,
    callbacks = {
        on_form = restart_processing,
        on_resume = restart_processing,
        on_catch_up = advance,
        on_invalidate = stop,
        on_suspend = stop,
        on_unform = stop,
        accept_item = function(_, _, stack) return ingredient_recipe(stack) ~= nil end,
        on_inventory_changed = synchronize,
        open_ui = oven.ui.open,
        can_dismantle = function(pos) return mb.get_state(pos) == "unformed" end,
        describe_resources = function(pos)
            local view = oven.view(pos)
            return S("@1 · @2 / @3 s", luantorio.coke_oven_ui.status(view.status),
                math.floor(view.progress), view.recipe and view.recipe.time or 0)
        end,
        cancel_work = oven.cancel,
    },
})
