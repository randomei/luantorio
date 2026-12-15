local S = core.get_translator("luantorio")
local mb = luantorio.multiblock

-- Automatic multiblock processors with one source and independently bound outputs.
function luantorio.register_single_input_multiblock(config)
    local machine = {}
    local controller, description = config.controller, config.description
    local rate, capacity, intake, max_catch_up = config.rate, config.capacity, config.intake, 86400
    local signature_field = config.metadata_prefix .. "_signature"
    local disabled_field = config.metadata_prefix .. "_disabled"
    local recovery_field = config.metadata_prefix .. "_recovery_required"
    local inventory_lists = {src = true}
    for _, output in ipairs(config.outputs) do inventory_lists[output.list] = true end
    local effects, pending_refresh = {}, {}

    local function resolve(stack)
        if not stack:is_empty() and luantorio.storage.is_plain_stack(stack) then
            return config.recipe(stack:get_name())
        end
    end

    local function clear_work(meta)
        meta:set_int("work_progress", 0)
        meta:set_string(signature_field, "")
    end

    local function inspect(pos, reconcile)
        local meta = core.get_meta(pos)
        local inv = meta:get_inventory()
        local src = inv:get_stack("src", 1)
        local recipe = resolve(src)
        local energy, work = meta:get_int("energy"), meta:get_int("work_progress")
        local enabled = meta:get_int(disabled_field) == 0
        local recovery = meta:get_int(recovery_field) ~= 0 or energy < 0 or energy > capacity or work < 0
        local incompatible = work > 0 and (not recipe or recipe.signature ~= meta:get_string(signature_field)
            or work > recipe.energy or src:get_count() < recipe.input_count)
        if reconcile and not recovery then
            local id = recipe and recipe.id or ""
            if meta:get_string("recipe_id") ~= id then meta:set_string("recipe_id", id) end
            if incompatible then clear_work(meta) end
        end

        local state = {
            meta = meta, inv = inv, src = src, outputs = {},
            energy = energy, work = incompatible and 0 or work, recipe = recipe, enabled = enabled, batches = 0,
        }
        if recovery then state.status = "recovery_required"
        elseif incompatible and not reconcile then state.status = "incompatible_work"
        elseif not enabled then state.status = "disabled"
        elseif src:is_empty() then state.status = "waiting"
        elseif not recipe then state.status = "invalid_input"
        elseif src:get_count() < recipe.input_count then state.status = "waiting"
        else
            state.batches = math.floor(src:get_count() / recipe.input_count)
            if config.fluid_capacity then
                local limit, status = config.fluid_capacity(pos, recipe)
                if limit == 0 then state.status = status; return state end
                state.batches = math.min(state.batches, limit)
            end
            for _, output in ipairs(config.outputs) do
                local item = recipe.outputs[output.role]
                if item then
                    local result, stack = ItemStack(item), inv:get_stack(output.list, 1)
                    local limit, wrong_output = luantorio.batch_output_capacity(stack, result)
                    if wrong_output then
                        state.status = "incompatible_output"
                        return state
                    elseif limit == 0 then
                        state.status = output.blocked_status and output.blocked_status(result) or output.role .. "_full"
                        return state
                    end
                    state.batches = math.min(state.batches, limit)
                    state.outputs[#state.outputs + 1] = {list = output.list, stack = stack, result = result}
                end
            end
            state.status = energy == 0 and state.work < recipe.energy and "no_energy" or "ready"
        end
        return state
    end

    local function commit(pos, state, spent, completed, work)
        local fields = {
            energy = state.energy - spent,
            work_progress = work,
            [signature_field] = work > 0 and state.recipe.signature or "",
            recipe_id = completed > 0 and state.src:get_count() == completed * state.recipe.input_count
                and "" or state.recipe.id,
        }
        if completed > 0 and config.fluid_fields then
            assert(config.fluid_fields(pos, state.recipe, completed, fields), "Batch fluid snapshots changed")
        end
        luantorio.commit_single_input_batch(state, completed, fields, recovery_field)
    end

    local function advance(pos, seconds, context)
        local origin, instance = mb.get_controller(pos)
        if not instance or instance.definition ~= config.id or not vector.equals(pos, origin) then return 0 end
        if context then
            if instance.state ~= "suspended" or instance.generation ~= context.generation
                    or not mb.validate(pos, {bindings = true, require_visuals = true}).valid then return 0 end
        elseif not mb.is_operational(pos) then
            return 0
        end
        local _, current = mb.get_controller(pos)
        if not current or current.id ~= instance.id or current.generation ~= instance.generation then return 0 end

        -- No external callbacks run between these inventory snapshots and their commit.
        local state = inspect(pos, true)
        if state.status ~= "ready" then return 0 end
        local cost = state.recipe.energy
        local budget = context and math.floor(math.min(seconds, max_catch_up) * rate) or rate
        local spent = math.min(budget, state.energy, state.batches * cost - state.work)
        local total = state.work + spent
        local completed = math.floor(total / cost)
        if spent > 0 or completed > 0 then commit(pos, state, spent, completed, total % cost) end
        return spent
    end

    local function set_effects(pos, running, spent)
        local key = core.hash_node_position(pos)
        local effect = effects[key]
        mb.set_active(pos, running)
        if not running then
            if effect and effect.sound then core.sound_stop(effect.sound) end
            effects[key] = nil
            return
        end
        if not effect then
            effect = {sound = core.sound_play(config.work_sound, {
                pos = pos, gain = 0.19, max_hear_distance = 9, loop = true,
            })}
            effects[key] = effect
        end
        effect.spent = spent
        if not config.dust_offset then return end
        local rotation = mb.get_instance(pos).rotation
        for i = 1, 2 do
            local offset = vector.offset(config.dust_offset, i * 0.13, 0, 0)
            local dust = vector.add(pos, mb.rotate_offset(offset, rotation))
            core.add_particle({
                pos = dust, velocity = vector.new(0, 0.19 + i * 0.07, 0),
                acceleration = vector.new(0, -0.22, 0), expirationtime = 0.6,
                size = 0.66 + i * 0.25, texture = config.dust_texture,
            })
        end
    end

    local function refresh_ui(pos)
        local key = core.hash_node_position(pos)
        if pending_refresh[key] then return end
        pending_refresh[key] = true
        core.after(0, function()
            pending_refresh[key] = nil
            machine.ui.refresh(pos)
        end)
    end

    local function synchronize(pos)
        local previous = core.get_meta(pos):get_int("work_progress")
        local state = inspect(pos, true)
        local running = mb.get_state(pos) == "formed" and state.status == "ready"
        local timer = core.get_node_timer(pos)
        if previous > 0 and state.work == 0 then timer:stop() end
        if running then
            if not timer:is_started() then timer:start(1) end
        else
            timer:stop()
            set_effects(pos, false)
        end
        refresh_ui(pos)
    end

    local function start(pos)
        assert(inspect(pos, false).status ~= "recovery_required", config.id .. " balances require recovery")
        core.get_node_timer(pos):stop()
        synchronize(pos)
    end

    local function stop(pos)
        set_effects(pos, false)
        machine.ui.close(pos)
    end

    function machine.view(pos)
        local state = inspect(pos, false)
        local effect = effects[core.hash_node_position(pos)]
        return {
            recipe = state.recipe, work = state.work, energy = state.energy, capacity = capacity,
            rate = rate, intake = intake, recent = effect and effect.spent or 0, status = state.status,
            structure = mb.get_state(pos), enabled = state.enabled,
        }
    end

    function machine.enable(pos, enabled)
        local meta = core.get_meta(pos)
        local disabled = enabled and 0 or 1
        if meta:get_int(disabled_field) == disabled then return end
        meta:set_int(disabled_field, disabled)
        synchronize(pos)
    end

    machine.resources_changed = synchronize

    function machine.cancel(pos)
        local meta = core.get_meta(pos)
        if meta:get_int(recovery_field) ~= 0 then return end
        clear_work(meta)
        core.get_node_timer(pos):stop()
        set_effects(pos, false)
        synchronize(pos)
    end

    local side = "luantorio_industrial_casing.png"
    core.register_node(controller, {
        description = config.controller_label, paramtype2 = "facedir", groups = {cracky = 2},
        tiles = {side, side, side, side, side, config.front},
        on_construct = function(pos)
            local meta = core.get_meta(pos)
            local inv = meta:get_inventory()
            for list in pairs(inventory_lists) do inv:set_size(list, 1) end
            meta:set_string("infotext", description)
        end,
        on_timer = function(pos)
            local ok, spent = pcall(advance, pos, 1)
            if not ok then
                core.log("error", ("[Luantorio] %s batch failed at %s: %s")
                    :format(config.id, core.pos_to_string(pos), tostring(spent)))
                set_effects(pos, false)
                refresh_ui(pos)
                return false
            end
            local running = mb.get_state(pos) == "formed" and inspect(pos, false).status == "ready"
            set_effects(pos, running and spent > 0, spent)
            refresh_ui(pos)
            return running
        end,
        on_destruct = stop,
        allow_metadata_inventory_put = function(pos, list, _, stack, player)
            return list == "src" and machine.ui.can_use(pos, player) and resolve(stack) and stack:get_count() or 0
        end,
        allow_metadata_inventory_take = function(pos, list, _, stack, player)
            return inventory_lists[list] and machine.ui.can_use(pos, player) and stack:get_count() or 0
        end,
        allow_metadata_inventory_move = function() return 0 end,
        on_metadata_inventory_put = synchronize,
        on_metadata_inventory_take = synchronize,
    })

    local geometry = dofile(core.get_modpath("luantorio") .. "/" .. config.id .. "_geometry.lua")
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
        if part.active_node then register_mesh(part.active_node, part, part.active_texture, 4) end
    end

    machine.ui = config.register_ui(machine)
    mb.register_structure({
        id = config.id, version = 1, description = description, controller = controller,
        layers = config.layers, symbols = config.symbols,
        formed_variants = geometry.formed_variants,
        energy = {capacity = capacity, max_input = intake, max_output = 0},
        max_catch_up = max_catch_up, clock = "game",
        callbacks = {
            on_form = start, on_resume = start, on_catch_up = advance,
            on_invalidate = stop, on_suspend = stop, on_unform = stop,
            on_energy_received = synchronize, on_inventory_changed = synchronize,
            accept_item = function(_, port, stack)
                return port.inventory == "src" and resolve(stack) ~= nil
            end,
            open_ui = machine.ui.open, cancel_work = machine.cancel,
            can_dismantle = function(pos)
                return mb.get_state(pos) == "unformed" and core.get_meta(pos):get_int(recovery_field) == 0
                    and (not config.can_dismantle or config.can_dismantle(pos))
            end,
            describe_resources = function(pos)
                local view = machine.view(pos)
                return {
                    view.recipe and view.recipe.label or S("Waiting for input"),
                    S("Work: @1 / @2 FE", view.work, view.recipe and view.recipe.energy or 0),
                    view.enabled and S("Enabled") or S("Disabled"),
                    view.status == "recovery_required" and S("Recovery required") or nil,
                }
            end,
            recover_resources = function(pos, _, confirmed)
                local state = mb.get_state(pos)
                if state ~= "unformed" and state ~= "invalid" then return end
                local meta = core.get_meta(pos)
                local energy = meta:get_int("energy")
                if confirmed ~= energy or energy <= 0 or meta:get_int(recovery_field) ~= 0 then return end
                meta:set_int("energy", 0)
                return S("Discharged @1 FE.", energy)
            end,
        },
    })
    return machine
end
