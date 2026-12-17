-- Slot strings encode name, count, wear and sorted base64 metadata fields.
-- Native itemstrings can reorder metadata across a serialization round trip.
-- Empty strings keep interior and trailing empty slots explicit in JSON.
local inventory = {}

function inventory.empty(size)
    local slots = {}
    for i = 1, size do slots[i] = "" end
    return slots
end

function inventory.encode(stack)
    if stack:is_empty() then return "" end
    local fields = stack:get_meta():to_table().fields
    local keys = {}
    for key in pairs(fields) do keys[#keys + 1] = key end
    table.sort(keys)
    local parts = {stack:get_name(), stack:get_count(), stack:get_wear()}
    for _, key in ipairs(keys) do
        parts[#parts + 1] = core.encode_base64(key) .. ":" .. core.encode_base64(fields[key])
    end
    return table.concat(parts, " ")
end

local function decode(encoded)
    if type(encoded) ~= "string" then return nil end
    if encoded == "" then return ItemStack("") end
    local name, count, wear, metadata = encoded:match("^([^ ]+) (%d+) (%d+)(.*)$")
    if not name or not core.registered_items[name] then return nil end
    count, wear = tonumber(count), tonumber(wear)
    if not count or count < 1 or count > 65535 or not wear or wear > 65535 then return nil end
    local stack = ItemStack({name = name, count = count, wear = wear})
    if stack:get_count() ~= count or count > stack:get_stack_max() then return nil end
    local fields = stack:get_meta()
    for entry in metadata:gmatch(" ([^ ]+)") do
        local key, value = entry:match("^([%w+/=]*):([%w+/=]*)$")
        if not key then return nil end
        local ok, decoded_key = pcall(core.decode_base64, key)
        local valid, decoded_value = pcall(core.decode_base64, value)
        if not ok or not valid or not decoded_key or not decoded_value then return nil end
        fields:set_string(decoded_key, decoded_value)
    end
    if inventory.encode(stack) ~= encoded then return nil end
    return stack
end

function inventory.decode(slots, size)
    if type(slots) ~= "table" or #slots ~= size then return nil end
    for i in pairs(slots) do
        if type(i) ~= "number" or i % 1 ~= 0 or i < 1 or i > size then return nil end
    end
    local stacks = {}
    for i = 1, size do
        stacks[i] = decode(slots[i])
        if not stacks[i] then return nil end
    end
    return stacks
end

function inventory.same(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end

function inventory.is_empty(slots)
    for _, slot in ipairs(slots) do
        if slot ~= "" then return false end
    end
    return true
end

function inventory.insert(slots, source)
    local result, remaining = table.copy(slots), ItemStack(source)
    for _, empty_pass in ipairs({false, true}) do
        for i, encoded in ipairs(result) do
            if (encoded == "") == empty_pass then
                local stack = decode(encoded)
                remaining = stack:add_item(remaining)
                result[i] = inventory.encode(stack)
                if remaining:is_empty() then return result, remaining end
            end
        end
    end
    return result, remaining
end

function inventory.insert_plain(slots, item, amount)
    local result, left = table.copy(slots), amount
    local source = ItemStack(item)
    for _, empty_pass in ipairs({false, true}) do
        for i, encoded in ipairs(result) do
            if (encoded == "") == empty_pass then
                local stack = decode(encoded)
                if stack:is_empty() or (stack:get_name() == item and luantorio.storage.is_plain_stack(stack)) then
                    source:set_count(math.min(left, source:get_stack_max()))
                    left = left - source:get_count() + stack:add_item(source):get_count()
                    result[i] = inventory.encode(stack)
                    if left == 0 then return result, amount end
                end
            end
        end
    end
    return result, amount - left
end

function inventory.extract_plain(slots, item, amount)
    local result, left = table.copy(slots), amount
    for i, encoded in ipairs(slots) do
        local stack = decode(encoded)
        if stack:get_name() == item and luantorio.storage.is_plain_stack(stack) then
            left = left - stack:take_item(math.min(stack:get_count(), left)):get_count()
            result[i] = inventory.encode(stack)
            if left == 0 then break end
        end
    end
    return result, amount - left
end

function inventory.counts(slots, plain_only)
    local counts, names, special = {}, {}, false
    for _, encoded in ipairs(slots) do
        local stack = decode(encoded)
        if not stack:is_empty() and (not plain_only or luantorio.storage.is_plain_stack(stack)) then
            local name = stack:get_name()
            if not counts[name] then names[#names + 1] = name end
            counts[name] = (counts[name] or 0) + stack:get_count()
        elseif not stack:is_empty() then
            special = true
        end
    end
    return counts, names, special
end

return inventory
