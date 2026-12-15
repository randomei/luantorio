local S = core.get_translator("luantorio")
local fuel = {capacity=4000, per_liter=400, canister=2000, wood=10, foliage=1}
luantorio.tool_fuel = fuel

local containers = luantorio.fluid_containers
local full, empty = "luantorio:ethanol_canister", "luantorio:empty_fuel_canister"
local in_progress = {}

local function canisters(inv)
    local candidates, total = {}, 0
    for i=1,math.min(256,inv:get_size("main")) do
        local stack = inv:get_stack("main",i)
        if stack:get_name() == full and luantorio.storage.is_plain_stack(stack) then
            candidates[#candidates+1] = {index=i,stack=stack}
            total = total + stack:get_count()
        end
    end
    return candidates,total
end

function fuel.stock(inv)
    local _, count = canisters(inv)
    return count
end

function fuel.line(state)
    return S("Ethanol: @1 / 10 L (@2%)", ("%.3f"):format(state.biofuel/fuel.per_liter),
        math.floor(100*state.biofuel/fuel.capacity))
end

function fuel.auto_line(state)
    return state.auto_refuel and S("Auto-refuel on") or S("Auto-refuel off")
end

local function plan(inv, count)
    local rows, total = canisters(inv)
    if total < count then return nil, "missing" end
    table.sort(rows, function(a,b)
        if a.stack:get_count() ~= b.stack:get_count() then return a.stack:get_count() < b.stack:get_count() end
        return a.index < b.index
    end)
    local changes = {}
    local left = count
    for _, row in ipairs(rows) do
        local after = ItemStack(row.stack)
        left = left - after:take_item(left):get_count()
        changes[#changes+1] = {list="main",index=row.index,before=row.stack,after=after}
        if left == 0 then break end
    end
    if not containers.plan_return(inv,changes,ItemStack(empty .. " " .. count)) then return nil,"return_space" end
    return changes
end

function fuel.can_supply(inv, state, required)
    if state.biofuel >= required then return true end
    if not state.auto_refuel or required > fuel.capacity then return false end
    local count = math.ceil((required-state.biofuel)/fuel.canister)
    if not plan(inv,count) then return false end
    -- A two-canister stack can return both empties in its vacated slot when
    -- loading both at once fits. Otherwise the first refill must stand alone.
    return state.biofuel + count*fuel.canister <= fuel.capacity or plan(inv,1) ~= nil
end

local messages = {
    missing=S("No Ethanol Canister available"),
    return_space=S("No room for the empty canister"),
    tank_space=S("A full canister needs 5 L of free space"),
    stale=S("The held tool changed"),
}

local function refill(player, stack, read, write, count)
    local state, tool = read(stack)
    if not state or tool.tier ~= 2 then return nil,messages.stale end
    if state.biofuel + count*fuel.canister > fuel.capacity then return nil,messages.tank_space end
    local inv, list, index = player:get_inventory(),player:get_wield_list(),player:get_wield_index()
    if not player:get_wielded_item():equals(stack) then return nil,messages.stale end
    local changes, failure = plan(inv,count)
    if not changes then return nil,messages[failure] end
    state.biofuel = state.biofuel + count*fuel.canister
    local updated = write(stack,state)
    if not updated then return nil,messages.stale end
    changes[#changes+1] = {list=list,index=index,before=stack,after=updated}
    if not luantorio.drills.commit_slots(inv,changes) then return nil,messages.stale end
    return updated
end

function fuel.refill(player, stack, read, write, count)
    if not core.is_player(player) or not core.check_player_privs(player:get_player_name(),"interact") then return end
    if count ~= nil and count ~= 1 and count ~= 2 then return end
    local name = player:get_player_name()
    if in_progress[name] then return nil,messages.stale end
    in_progress[name] = true
    local ok, updated, reason = pcall(refill,player,stack,read,write,count or 1)
    in_progress[name] = nil
    if not ok then error(updated,0) end
    return updated,reason
end

function fuel.ensure_for_cut(op, state, cost, read, write)
    if state.biofuel >= cost then return state end
    if not state.auto_refuel then return nil,S("Insufficient Ethanol") end
    local updated, reason = fuel.refill(op.player,op.stack,read,write)
    if not updated and op.biofuel_required and op.biofuel_required > fuel.canister
        and state.biofuel == 0 then
        updated, reason = fuel.refill(op.player,op.stack,read,write,2)
    end
    if not updated then return nil,reason end
    op.stack = updated
    return read(updated)
end
