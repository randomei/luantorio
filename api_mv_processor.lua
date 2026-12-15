local S = core.get_translator("luantorio")
local mb = luantorio.multiblock
local lists = {src_a = "input_a", src_b = "input_b"}
local rate, capacity, intake = 160, 8000, 320
local max_catch_up = 86400

-- Each registration has its own effect handles, UI sessions and controller callbacks.
return function(config)
    local processor = {}
    local controller = "luantorio:" .. config.id .. "_controller"
    local function matches(recipe, list, stack)
        local ingredient = recipe and recipe[lists[list]]
        return ingredient ~= nil and luantorio.storage.is_plain_stack(stack)
            and table.indexof(ingredient.items, stack:get_name()) ~= -1
    end

    local function work_signature(recipe, a, b)
        return core.write_json({recipe.signature, a:get_name(), recipe.input_b and b:get_name() or ""})
    end

    local function clear_work(meta)
        meta:set_int("work_progress", 0)
        meta:set_string("assembly_recipe_signature", "")
        meta:set_string("assembly_signature", "")
    end

    local function inspect(pos, reconcile)
        local meta = core.get_meta(pos)
        local inv = meta:get_inventory()
        local a, b, dst = inv:get_stack("src_a", 1), inv:get_stack("src_b", 1), inv:get_stack("dst", 1)
        local id = meta:get_string("recipe_id")
        local recipe = config.get_recipe(id)
        local energy, work = meta:get_int("energy"), meta:get_int("work_progress")
        local enabled = meta:get_int("assembly_disabled") == 0
        local match_a, match_b = matches(recipe, "src_a", a), matches(recipe, "src_b", b)
        local incompatible = work > 0 and (not recipe or work > recipe.energy
            or recipe.signature ~= meta:get_string("assembly_recipe_signature"))
        local signature
        if recipe then signature = work_signature(recipe, a, b) end
        if work > 0 and not incompatible and (not match_a or (recipe.input_b and not match_b)
                or a:get_count() < recipe.input_a.count or (recipe.input_b and b:get_count() < recipe.input_b.count)
                or signature ~= meta:get_string("assembly_signature")) then
            work = 0
            if reconcile then clear_work(meta) end
        end

        local state = {
            meta = meta, inv = inv, a = a, b = b, dst = dst, recipe = recipe, selected_id = id,
            energy = energy, work = work, enabled = enabled, signature = signature, batches = 0,
        }
        if meta:get_int("assembly_recovery_required") ~= 0 or energy < 0 or energy > capacity or work < 0 then
            state.status = "recovery_required"
        elseif incompatible then state.status = "invalid_recipe"
        elseif not recipe then state.status = "no_recipe"
        elseif not enabled then state.status = "disabled"
        elseif (not a:is_empty() and not match_a) or (recipe.input_b and not b:is_empty() and not match_b) then
            state.status = "invalid_input"
        elseif a:is_empty() then state.status = "missing_input_a"
        elseif a:get_count() < recipe.input_a.count then state.status = "insufficient_a"
        elseif recipe.input_b and b:is_empty() then state.status = "missing_input_b"
        elseif recipe.input_b and b:get_count() < recipe.input_b.count then state.status = "insufficient_b"
        else
            local output = ItemStack(recipe.output)
            local preview = ItemStack(dst)
            if not dst:is_empty() and not dst:peek_item(1):equals(output:peek_item(1)) then
                state.status = "incompatible_output"
            elseif not preview:add_item(output):is_empty() then
                state.status = "output_full"
            elseif energy == 0 and work < recipe.energy then
                state.status = "no_energy"
            else
                state.status = "processing"
                state.batches = math.min(math.floor(a:get_count() / recipe.input_a.count),
                    recipe.input_b and math.floor(b:get_count() / recipe.input_b.count) or math.huge,
                    1 + math.floor(preview:get_free_space() / output:get_count()))
            end
        end
        return state
    end

    local active_effects, pending = {}, {}
    function processor.view(pos)
        local state = inspect(pos, false)
        local recent = active_effects[core.hash_node_position(pos)]
        return {
            selected_id = state.selected_id, recipe = state.recipe, a = state.a, b = state.b,
            work = state.work, energy = state.energy, capacity = capacity,
            status = state.status, enabled = state.enabled, recent = recent and recent.spent or 0,
            structure = mb.get_state(pos) or "unformed",
        }
    end

    local function advance(pos, seconds, context)
        local instance = mb.get_instance(pos)
        if not instance or instance.definition ~= config.id then return 0 end
        local uid = core.get_meta(pos):get_string("mb_uid")
        if context then
            -- Resume is called while the structure is suspended and endpoints are closed.
            if instance.state ~= "suspended" or instance.generation ~= context.generation
                    or not mb.validate(pos, {bindings = true, require_visuals = true}).valid then return 0 end
        elseif not mb.is_operational(pos) then
            return 0
        end
        local current = mb.get_instance(pos)
        if not current or current.id ~= instance.id or current.generation ~= instance.generation
                or uid == "" or uid ~= core.get_meta(pos):get_string("mb_uid") or not mb.get_controller(pos) then
            return 0
        end
        -- Read all balances from the verified controller immediately before planning
        -- and committing. There are no callbacks between this snapshot and the commit.
        local state = inspect(pos, true)
        if state.status ~= "processing" then return 0 end
        local cost = state.recipe.energy
        local budget = context and math.floor(math.min(seconds, max_catch_up) * rate) or rate
        local spent = math.min(budget, state.energy, state.batches * cost - state.work)
        local total = state.work + spent
        local completed, work = math.floor(total / cost), total % cost
        if spent == 0 and completed == 0 then return 0 end
        luantorio.commit_two_input_batch(state, completed, {
            energy = state.energy - spent,
            work_progress = work,
            assembly_recipe_signature = work > 0 and state.recipe.signature or "",
            assembly_signature = work > 0 and state.signature or "",
        }, "assembly_recovery_required")
        return spent
    end

    local function effects(pos, running, spent)
        local key = core.hash_node_position(pos)
        local loop = active_effects[key]
        mb.set_active(pos, running)
        if running then
            if not loop then
                loop = {sound = core.sound_play(config.sound, {
                    pos = pos, gain = 0.19, max_hear_distance = 9, loop = true,
                })}
                active_effects[key] = loop
            end
            if config.on_work then config.on_work(pos) end
            loop.spent = spent
        elseif loop then
            if loop.sound then core.sound_stop(loop.sound) end
            active_effects[key] = nil
        end
    end

    local function refresh_ui(pos)
        local key = core.hash_node_position(pos)
        if pending[key] then return end
        pending[key] = true
        core.after(0, function()
            pending[key] = nil
            processor.ui.refresh(pos)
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
        assert(core.get_meta(pos):get_int("assembly_recovery_required") == 0, "Processor balances require recovery")
        core.get_node_timer(pos):stop()
        synchronize(pos)
    end

    local function stop(pos)
        effects(pos, false)
        processor.ui.close(pos)
    end

    local function timer(pos)
        local spent = advance(pos, 1)
        local running = mb.get_state(pos) == "formed" and inspect(pos, false).status == "processing"
        effects(pos, running and spent > 0, spent)
        refresh_ui(pos)
        return running
    end

    function processor.select(pos, id)
        local state = inspect(pos, true)
        if state.selected_id == id then return end
        local selection = config.get_recipe(id)
        if not selection then return S("Invalid Recipe") end
        if state.work ~= 0 then return S("Cancel unfinished work before switching recipes.") end
        if (not state.a:is_empty() and not matches(selection, "src_a", state.a))
                or (selection.input_b and not state.b:is_empty() and not matches(selection, "src_b", state.b)) then
            return S("Remove incompatible ingredients before switching recipes.")
        end
        state.meta:set_string("recipe_id", id)
        core.get_node_timer(pos):stop()
        effects(pos, false)
        synchronize(pos)
    end

    function processor.enable(pos, enabled)
        local meta = core.get_meta(pos)
        local disabled = enabled and 0 or 1
        if meta:get_int("assembly_disabled") == disabled then return end
        meta:set_int("assembly_disabled", disabled)
        synchronize(pos)
    end

    function processor.cancel(pos)
        clear_work(core.get_meta(pos))
        core.get_node_timer(pos):stop()
        effects(pos, false)
        synchronize(pos)
    end

    core.register_node(controller, {
        description = config.description,
        paramtype2 = "facedir", groups = {cracky = 2},
        tiles = {
            "luantorio_reinforced_casing.png", "luantorio_industrial_casing.png",
            "luantorio_reinforced_casing.png", "luantorio_reinforced_casing.png",
            "luantorio_reinforced_casing.png", "luantorio_" .. config.id .. "_front.png",
        },
        on_construct = function(pos)
            local meta = core.get_meta(pos)
            local inv = meta:get_inventory()
            for _, list in ipairs({"src_a", "src_b", "dst"}) do inv:set_size(list, 1) end
            meta:set_string("recipe_id", config.initial_recipe)
            meta:set_string("infotext", config.title)
        end,
        on_timer = timer,
        on_destruct = stop,
        allow_metadata_inventory_put = function(pos, list, _, stack, player)
            return processor.ui.can_use(pos, player)
                and matches(config.get_recipe(core.get_meta(pos):get_string("recipe_id")), list, stack)
                and stack:get_count() or 0
        end,
        allow_metadata_inventory_take = function(pos, list, _, stack, player)
            return (lists[list] or list == "dst") and processor.ui.can_use(pos, player) and stack:get_count() or 0
        end,
        allow_metadata_inventory_move = function() return 0 end,
        on_metadata_inventory_put = synchronize,
        on_metadata_inventory_take = synchronize,
    })

    local modpath = core.get_modpath("luantorio")
    local geometry = dofile(modpath .. "/" .. config.id .. "_geometry.lua")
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

    processor.ui = luantorio.alloy_furnace_ui.register(processor, {
        title = config.title, form_prefix = "luantorio:" .. config.id .. "_", get_recipes = function()
            return config.catalog()
        end,
        rate = rate, intake = intake, show_recent_work = true,
        statuses = {
            processing = config.processing, idle = S("Idle"), no_recipe = S("No recipe selected"),
            missing_input_a = S("Missing Input A"), missing_input_b = S("Missing Input B"),
            insufficient_a = S("Insufficient Input A"), insufficient_b = S("Insufficient Input B"),
            invalid_input = S("Incompatible ingredients"), no_energy = S("No Energy"),
            output_full = S("Output Full"), incompatible_output = S("Incompatible Output"),
            disabled = S("Disabled"), invalid_recipe = S("Incompatible Work"),
            recovery_required = S("Recovery required"),
        },
    })

    mb.register_structure({
        id = config.id, version = 1, description = config.title,
        controller = controller,
        layers = config.layers, symbols = config.symbols,
        formed_variants = geometry.formed_variants,
        energy = {capacity = capacity, max_input = intake, max_output = 0},
        max_catch_up = max_catch_up, clock = "game",
        callbacks = {
            on_form = start, on_resume = start, on_catch_up = advance,
            on_invalidate = stop, on_suspend = stop, on_unform = stop,
            on_energy_received = synchronize, on_inventory_changed = synchronize,
            accept_item = function(pos, port, stack)
                return matches(config.get_recipe(core.get_meta(pos):get_string("recipe_id")), port.inventory, stack)
            end,
            open_ui = processor.ui.open, cancel_work = processor.cancel,
            can_dismantle = function(pos)
                return mb.get_state(pos) == "unformed" and core.get_meta(pos):get_int("assembly_recovery_required") == 0
            end,
            describe_resources = function(pos)
                local state = inspect(pos, false)
                return {
                    state.recipe and state.recipe.label or S("No recipe selected"),
                    S("Work: @1 / @2 FE", state.work, state.recipe and state.recipe.energy or 0),
                    state.enabled and S("Enabled") or S("Disabled"),
                    state.status == "recovery_required" and S("Recovery required") or nil,
                }
            end,
            recover_resources = function(pos, _, confirmed)
                local state = mb.get_state(pos)
                if state ~= "unformed" and state ~= "invalid" then return end
                local meta = core.get_meta(pos)
                local energy = meta:get_int("energy")
                if confirmed ~= energy or energy <= 0 then return end
                meta:set_int("energy", 0)
                return S("Discharged @1 FE.", energy)
            end,
        },
    })
    return processor
end
