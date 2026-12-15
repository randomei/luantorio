-- Shared finalization for recipe families that accept exact items or one item group.
local index_api = {}

function index_api.integer(value, minimum, maximum)
    return type(value) == "number" and value >= minimum and value <= maximum and value % 1 == 0
end

function index_api.group_name(value)
    return type(value) == "string" and value:match("^[%w_]+$") ~= nil
end

function index_api.validate_selector(selector)
    assert(type(selector) == "string", "Expected an exact item or group selector")
    local group = selector:match("^group:(.*)$")
    if group then
        assert(index_api.group_name(group), "Invalid recipe group selector: " .. selector)
    else
        assert(selector:match("^[%w_]+:[%w_]+$"), "Invalid exact recipe selector: " .. selector)
    end
    return group
end

function index_api.new(family, resolve)
    local exact, groups, resolved = {}, {}, {}
    local finalized = false
    local index = {}

    function index.add(def, replace)
        assert(not finalized, family .. " recipes must register during mod loading, before on_mods_loaded")
        local group = index_api.validate_selector(def.input)
        if group then
            local entries = groups[group]
            if not entries then
                entries = {}
                groups[group] = entries
            end
            if replace then entries[1] = def
            else entries[#entries + 1] = def end
        else
            assert(replace or not exact[def.input], "Ambiguous exact " .. family .. " input: " .. def.input)
            exact[def.input] = def
        end
    end

    function index.lookup(name)
        if finalized then return table.copy(resolved[name]) end
        return table.copy(exact[name])
    end

    function index.finalize(names)
        local started = core.get_us_time()
        local group_names = {}
        local grouped, count = 0, 0
        for group, definitions in pairs(groups) do
            group_names[#group_names + 1] = group
            grouped = grouped + #definitions
        end
        table.sort(group_names)
        for name in pairs(exact) do
            if not rawget(core.registered_items, name) then
                core.log("warning", ("[Luantorio] %s input %s is unregistered; use the actual registered item ID."):format(
                    family, name))
            end
        end
        for _, name in ipairs(names) do
            local def = exact[name]
            if not def then
                local matches, priority = {}, -math.huge
                for _, group in ipairs(group_names) do
                    if core.get_item_group(name, group) > 0 then
                        for _, candidate in ipairs(groups[group]) do
                            if candidate.priority > priority then
                                matches, priority = {candidate}, candidate.priority
                            elseif candidate.priority == priority then
                                matches[#matches + 1] = candidate
                            end
                        end
                    end
                end
                if #matches == 1 then
                    def = matches[1]
                elseif #matches > 1 then
                    local definitions = {}
                    for i, recipe in ipairs(matches) do
                        definitions[i] = recipe.id and (recipe.id .. " (" .. recipe.input .. ")") or recipe.input
                    end
                    table.sort(definitions)
                    core.log("warning", ("[Luantorio] Ambiguous %s input %s at priority %d: %s. " ..
                        "Add an exact recipe or distinguish the priorities."):format(
                        family, name, priority, table.concat(definitions, ", ")))
                end
            end
            if def then
                local recipe, reason = resolve(def, name)
                if recipe then
                    resolved[name] = recipe
                    count = count + 1
                else
                    core.log("warning", ("[Luantorio] %s input %s (%s): %s"):format(
                        family, name, def.id or def.input, reason))
                end
            end
        end
        finalized = true
        core.log("action", ("[Luantorio] %s index: %d items examined, %d group definitions, %d resolved recipes, %d us"):format(
            family, #names, grouped, count, core.get_us_time() - started))
    end

    return index
end

return index_api
