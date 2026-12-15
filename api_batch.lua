-- Commit planned production using the controller's snapshots. The
-- caller validates structure identity and eligibility before entering this code.
local function write_stack(inv, list, expected)
    inv:set_stack(list, 1, expected)
    assert(inv:get_stack(list, 1):equals(expected), "Batch inventory write failed: " .. list)
end

local function write_field(meta, key, value)
    if type(value) == "number" then
        meta:set_int(key, value)
        assert(meta:get_int(key) == value, "Batch metadata write failed: " .. key)
    else
        meta:set_string(key, value)
        assert(meta:get_string(key) == value, "Batch metadata write failed: " .. key)
    end
end

function luantorio.commit_inventory_batch(state, changes, fields, recovery_field)
    local meta, inv = state.meta, state.inv
    local saved = {}
    for key in pairs(fields) do saved[key] = meta:get_string(key) end

    local ok, err = pcall(function()
        for _, entry in ipairs(changes) do write_stack(inv, entry.list, entry.after) end
        for key, value in pairs(fields) do write_field(meta, key, value) end
    end)
    if ok then return end

    -- Attempt every restoration even if one write is still failing.
    local function restore(fn, ...)
        local restored, detail = pcall(fn, ...)
        if not restored then
            core.log("error", "[Luantorio] Batch rollback failed: " .. tostring(detail))
        end
        return restored
    end
    local restored = true
    for _, entry in ipairs(changes) do
        restored = restore(write_stack, inv, entry.list, entry.before) and restored
    end
    for key, value in pairs(saved) do
        restored = restore(write_field, meta, key, value) and restored
    end
    if not restored then meta:set_int(recovery_field, 1) end
    error(tostring(err))
end

function luantorio.batch_output_capacity(existing, result)
    if not existing:is_empty() and not existing:peek_item(1):equals(result:peek_item(1)) then
        return 0, true
    end
    return math.max(0, math.floor((result:get_stack_max() - existing:get_count()) / result:get_count()))
end

function luantorio.commit_single_input_batch(state, completed, fields, recovery_field)
    local changes = {}
    if completed > 0 then
        local src = ItemStack(state.src)
        local count = state.recipe.input_count * completed
        assert(src:take_item(count):get_count() == count, "Planned input is no longer available")
        changes[1] = {list = "src", before = state.src, after = src}
        for _, entry in ipairs(state.outputs) do
            local result, dst = ItemStack(entry.result), ItemStack(entry.stack)
            result:set_count(result:get_count() * completed)
            assert(dst:add_item(result):is_empty(), "Planned output no longer fits: " .. entry.list)
            changes[#changes + 1] = {list = entry.list, before = entry.stack, after = dst}
        end
    end
    luantorio.commit_inventory_batch(state, changes, fields, recovery_field)
end

function luantorio.commit_two_input_batch(state, completed, fields, recovery_field)
    local changes = {}
    if completed > 0 then
        local recipe = state.recipe
        local a, b, dst = ItemStack(state.a), ItemStack(state.b), ItemStack(state.dst)
        local output = ItemStack(recipe.output)
        output:set_count(output:get_count() * completed)
        local count_a = recipe.input_a.count * completed
        assert(a:take_item(count_a):get_count() == count_a and dst:add_item(output):is_empty(),
            "Planned batch no longer fits")
        changes[1] = {list = "src_a", before = state.a, after = a}
        if recipe.input_b then
            local count_b = recipe.input_b.count * completed
            assert(b:take_item(count_b):get_count() == count_b, "Required second ingredient is missing")
            changes[#changes + 1] = {list = "src_b", before = state.b, after = b}
        end
        changes[#changes + 1] = {list = "dst", before = state.dst, after = dst}
    end
    luantorio.commit_inventory_batch(state, changes, fields, recovery_field)
end
