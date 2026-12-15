local S = core.get_translator("luantorio")
local mb, recipes = luantorio.multiblock, luantorio.recipes
local furnace = {}
luantorio.alloy_furnace = furnace

local controller = "luantorio:alloy_furnace_controller"
local rate, capacity, intake = 80, 4000, 160
local lists = {src_a = "input_a", src_b = "input_b"}

local function metal(ingot, dust, count)
    return {items = {ingot, "luantorio:" .. dust .. "_dust"}, count = count}
end

local function register(id, label, a, b, output, energy)
    recipes.register_alloying({id = id, label = label, input_a = a, input_b = b, output = output, energy = energy})
end

if core.registered_items["default:steel_ingot"] then
    register("steel", S("Steel Ingot"), metal("default:steel_ingot", "iron", 4),
        {items = {"luantorio:coal_coke"}, count = 1}, "luantorio:steel_ingot 4", 960)
end
if core.registered_items["default:copper_ingot"] then
    register("brass", S("Brass Ingot"), metal("default:copper_ingot", "copper", 1),
        metal("luantorio:zinc_ingot", "zinc", 1), "luantorio:brass_ingot 2", 320)
end
if core.registered_items["default:gold_ingot"] then
    register("electrum", S("Electrum Ingot"), metal("default:gold_ingot", "gold", 1),
        metal("luantorio:silver_ingot", "silver", 1), "luantorio:electrum_ingot 2", 480)
end
if core.registered_items["default:tin_ingot"] then
    register("solder", S("Solder Ingot"), metal("default:tin_ingot", "tin", 1),
        metal("luantorio:lead_ingot", "lead", 1), "luantorio:solder_ingot 2", 320)
end
if core.registered_items["default:bronze_ingot"] and core.registered_items["default:copper_ingot"]
        and core.registered_items["default:tin_ingot"] then
    register("bronze", S("Bronze Ingot"), metal("default:copper_ingot", "copper", 8),
        metal("default:tin_ingot", "tin", 1), "default:bronze_ingot 9", 1440)
end

local function matches(recipe, list, stack)
    local ingredient = recipe and recipe[lists[list]]
    return ingredient ~= nil and luantorio.storage.is_plain_stack(stack)
        and table.indexof(ingredient.items, stack:get_name()) ~= -1
end

local function set_work(meta, work, recipe, a, b)
    meta:set_int("work_progress", work)
    meta:set_string("alloy_signature", work > 0 and recipe.signature or "")
    meta:set_string("alloy_a", work > 0 and a:get_name() or "")
    meta:set_string("alloy_b", work > 0 and b:get_name() or "")
end

local function inspect(pos, reconcile)
    local meta = core.get_meta(pos)
    local inv = meta:get_inventory()
    local a, b, dst = inv:get_stack("src_a", 1), inv:get_stack("src_b", 1), inv:get_stack("dst", 1)
    local id = meta:get_string("recipe_id")
    local recipe = recipes.get_alloying(id)
    local energy, work = meta:get_int("energy"), meta:get_int("work_progress")
    local enabled = meta:get_int("alloy_disabled") == 0
    local match_a, match_b = matches(recipe, "src_a", a), matches(recipe, "src_b", b)
    local incompatible = work > 0 and (not recipe or recipe.signature ~= meta:get_string("alloy_signature")
        or work >= recipe.energy)
    if work > 0 and not incompatible and (not match_a or not match_b
            or a:get_name() ~= meta:get_string("alloy_a") or b:get_name() ~= meta:get_string("alloy_b")
            or a:get_count() < recipe.input_a.count or b:get_count() < recipe.input_b.count) then
        work = 0
        if reconcile then set_work(meta, 0) end
    end

    local state = {
        meta = meta, inv = inv, a = a, b = b, dst = dst, recipe = recipe, selected_id = id,
        energy = energy, work = work, enabled = enabled, batches = 0,
    }
    if meta:get_int("alloy_recovery_required") ~= 0 or energy < 0 or energy > capacity or work < 0 then
        state.status = "recovery_required"
    elseif incompatible then state.status = "invalid_recipe"
    elseif not recipe then state.status = "no_recipe"
    elseif not enabled then state.status = "disabled"
    elseif (not a:is_empty() and not match_a) or (not b:is_empty() and not match_b) then
        state.status = "invalid_input"
    elseif a:get_count() < recipe.input_a.count then state.status = "missing_input_a"
    elseif b:get_count() < recipe.input_b.count then state.status = "missing_input_b"
    else
        local preview, output = ItemStack(dst), ItemStack(recipe.output)
        if not preview:add_item(output):is_empty() then
            state.status = "output_full"
        elseif energy == 0 then
            state.status = "no_energy"
        else
            state.status = "processing"
            state.batches = math.min(math.floor(a:get_count() / recipe.input_a.count),
                math.floor(b:get_count() / recipe.input_b.count),
                1 + math.floor(preview:get_free_space() / output:get_count()))
        end
    end
    return state
end

function furnace.view(pos)
    local state = inspect(pos, false)
    local structure = mb.get_instance(pos)
    return {
        selected_id = state.selected_id, recipe = state.recipe, a = state.a, b = state.b,
        work = state.work, energy = state.energy, capacity = capacity, status = state.status, enabled = state.enabled,
        structure = structure and structure.state or "unformed",
    }
end

local function commit(state, spent, completed, work)
    luantorio.commit_two_input_batch(state, completed, {
        energy = state.energy - spent,
        work_progress = work,
        alloy_signature = work > 0 and state.recipe.signature or "",
        alloy_a = work > 0 and state.a:get_name() or "",
        alloy_b = work > 0 and state.b:get_name() or "",
    }, "alloy_recovery_required")
end

local function advance(pos, seconds, context)
    local instance = mb.get_instance(pos)
    if not instance then return 0 end
    local uid = core.get_meta(pos):get_string("mb_uid")
    if context then
        if instance.state ~= "suspended" or instance.generation ~= context.generation then return 0 end
    elseif not mb.is_operational(pos) then
        return 0
    end
    local current = mb.get_instance(pos)
    local state = inspect(pos, true)
    if not current or current.id ~= instance.id or current.generation ~= instance.generation
            or uid == "" or uid ~= state.meta:get_string("mb_uid") or state.status ~= "processing" then return 0 end
    local cost = state.recipe.energy
    local spent = math.min(math.floor(seconds * rate), state.energy, state.batches * cost - state.work)
    if spent <= 0 then return 0 end
    local work = state.work + spent
    local completed = math.floor(work / cost)
    commit(state, spent, completed, work % cost)
    return spent
end

local sounds, pending = {}, {}
local function effects(pos, running, sparks)
    mb.set_active(pos, running)
    local key = core.hash_node_position(pos)
    local sound = sounds[key]
    if not running then
        if sound then core.sound_stop(sound) end
        sounds[key] = nil
    else
        if not sound then
            sounds[key] = core.sound_play("luantorio_smelter_work", {
                pos = pos, gain = 0.12, max_hear_distance = 9, loop = true,
            })
        end
        if sparks and math.random(3) == 1 then
            local rotation = mb.get_instance(pos).rotation
            local front = mb.rotate_face("front", rotation)
            core.add_particle({
                pos = vector.add(pos, mb.rotate_offset(vector.new(0, 0.12, -0.23), rotation)),
                velocity = vector.add(vector.multiply(front, 0.22), vector.new(0, 0.42, 0)),
                acceleration = vector.new(0, -0.75, 0), expirationtime = 0.55,
                size = 0.6, glow = 6, texture = "[fill:2x2:#FFC261",
            })
        end
    end
end

local function refresh_ui(pos)
    local key = core.hash_node_position(pos)
    if pending[key] then return end
    pending[key] = true
    core.after(0, function()
        pending[key] = nil
        furnace.ui.refresh(pos)
    end)
end

local function synchronize(pos)
    local previous = core.get_meta(pos):get_int("work_progress")
    local state = inspect(pos, true)
    local running = mb.get_state(pos) == "formed" and state.status == "processing"
    local timer = core.get_node_timer(pos)
    if previous > 0 and state.work == 0 then timer:stop() end
    if running then
        if not timer:is_started() then timer:start(1) end
    else
        timer:stop()
        effects(pos, false)
    end
    refresh_ui(pos)
end

local function start(pos)
    core.get_node_timer(pos):stop()
    synchronize(pos)
end

local function stop(pos)
    effects(pos, false)
    local node = core.get_node_or_nil(pos)
    if node and mb.base_node(node.name) == controller then core.get_node_timer(pos):stop() end
    furnace.ui.close(pos)
end

local function timer(pos)
    local spent = advance(pos, 1)
    local running = mb.get_state(pos) == "formed" and inspect(pos, true).status == "processing"
    effects(pos, running and spent > 0, true)
    refresh_ui(pos)
    return running
end

function furnace.select(pos, id)
    local meta = core.get_meta(pos)
    if meta:get_string("recipe_id") == id then return end
    local selection = recipes.get_alloying(id)
    if not selection then return S("Invalid Recipe") end
    local state = inspect(pos, true)
    if state.work ~= 0 then return S("Cancel unfinished work before switching recipes.") end
    if (not state.a:is_empty() and not matches(selection, "src_a", state.a))
            or (not state.b:is_empty() and not matches(selection, "src_b", state.b)) then
        return S("Remove incompatible ingredients before switching recipes.")
    end
    meta:set_string("recipe_id", id)
    start(pos)
end

function furnace.enable(pos, enabled)
    local meta = core.get_meta(pos)
    local disabled = enabled and 0 or 1
    if meta:get_int("alloy_disabled") == disabled then return end
    meta:set_int("alloy_disabled", disabled)
    start(pos)
end

function furnace.cancel(pos)
    set_work(core.get_meta(pos), 0)
    start(pos)
end

local definition = {
    description = S("Advanced Alloy Furnace Controller"),
    paramtype2 = "facedir", groups = {cracky = 2},
    tiles = {
        "luantorio_industrial_casing.png", "luantorio_refractory_casing.png",
        "luantorio_industrial_casing.png", "luantorio_industrial_casing.png",
        "luantorio_industrial_casing.png", "luantorio_alloy_furnace_front.png",
    },
    on_construct = function(pos)
        local meta = core.get_meta(pos)
        local inv = meta:get_inventory()
        for _, list in ipairs({"src_a", "src_b", "dst"}) do inv:set_size(list, 1) end
        local first = recipes.alloying[1]
        meta:set_string("recipe_id", first and first.id or "")
        meta:set_string("infotext", S("Advanced Alloy Furnace"))
    end,
    on_timer = timer,
    on_destruct = stop,
    allow_metadata_inventory_put = function(pos, list, _, stack, player)
        return furnace.ui.can_use(pos, player)
            and matches(recipes.get_alloying(core.get_meta(pos):get_string("recipe_id")), list, stack)
            and stack:get_count() or 0
    end,
    allow_metadata_inventory_take = function(pos, list, _, stack, player)
        return (lists[list] or list == "dst") and furnace.ui.can_use(pos, player) and stack:get_count() or 0
    end,
    allow_metadata_inventory_move = function() return 0 end,
    on_metadata_inventory_put = synchronize,
    on_metadata_inventory_take = synchronize,
}

core.register_node(controller, definition)

local geometry = dofile(core.get_modpath("luantorio") .. "/alloy_furnace_geometry.lua")
local function register_mesh(name, part, texture, light)
    core.register_node(name, {
        drawtype = "mesh", mesh = part.mesh, tiles = {texture},
        paramtype = "light", paramtype2 = "facedir", sunlight_propagates = true,
        light_source = light,
        collision_box = {type = "fixed", fixed = part.collision},
        selection_box = {type = "fixed", fixed = part.selection},
    })
end
for _, part in ipairs(geometry) do
    register_mesh(part.formed_node, part, part.texture, 0)
    if part.active_node then register_mesh(part.active_node, part, part.active_texture, 5) end
end
furnace.ui = luantorio.alloy_furnace_ui.register(furnace)

mb.register_structure({
    id = "alloy_furnace", version = 1, description = S("Advanced Alloy Furnace"),
    controller = controller, formed_variants = geometry.formed_variants,
    layers = {{"###", "###"}, {"ICO", "J#E"}},
    symbols = {
        ["#"] = {node = "luantorio:refractory_casing", role = "casing"},
        I = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "input_a", inventory = "src_a", face = "left"},
        J = {node = "luantorio:item_input_port", role = "item_input",
            port_id = "input_b", inventory = "src_b", face = "left"},
        O = {node = "luantorio:item_output_port", role = "item_output",
            port_id = "output", inventory = "dst", face = "right"},
        E = {node = "luantorio:energy_port_lv", role = "energy_input", port_id = "power", tier = 1, face = "back"},
    },
    energy = {capacity = capacity, max_input = intake, max_output = 0}, max_catch_up = 86400,
    callbacks = {
        on_form = start, on_resume = start, on_catch_up = advance,
        on_invalidate = stop, on_suspend = stop, on_unform = stop,
        on_energy_received = synchronize, on_inventory_changed = synchronize,
        accept_item = function(pos, port, stack)
            return matches(recipes.get_alloying(core.get_meta(pos):get_string("recipe_id")), port.inventory, stack)
        end,
        open_ui = furnace.ui.open, cancel_work = furnace.cancel,
        can_dismantle = function(pos) return mb.get_state(pos) == "unformed" end,
        describe_resources = function(pos)
            local state = furnace.view(pos)
            return S("Work: @1 / @2 FE", state.work, state.recipe and state.recipe.energy or 0)
        end,
        recover_resources = function(pos)
            local state = mb.get_state(pos)
            if state ~= "unformed" and state ~= "invalid" then return end
            local meta = core.get_meta(pos)
            local energy = meta:get_int("energy")
            meta:set_int("energy", 0)
            return S("Discharged @1 FE.", energy)
        end,
    },
})
