-- Compute reachability from vanilla supplies and naturally mineable Luantorio ores.
-- Gate machine recipes on the machine, construction members and power tier.
return function()
    local l,P=luantorio,"luantorio:"
    local have,r={},l.recipes
    local crafts={}
    for name in pairs(core.registered_items) do
        if not name:match("^luantorio:") then have[name]=true
        elseif name:match("^luantorio:stone_with_") then
            have[name]=true
            for _,drop in ipairs(core.get_node_drops(name)) do have[ItemStack(drop):get_name()]=true end
        else
            crafts[name]=core.get_all_craft_recipes(name)
        end
    end
    have[""]=true
    local function known(name)
        if have[name] then return true end
        local group=name:match("^group:(.*)$")
        if group then
            for id in pairs(have) do
                local yes=true
                for g in group:gmatch("[^,]+") do yes=yes and core.get_item_group(id,g)>0 end
                if yes then return true end
            end
        end
    end
    local function formed(id)
        local def=l.multiblock.get_definition(id)
        if not def or not have[def.controller] then return false end
        for _,cell in ipairs(def.cells) do
            local symbol=cell.symbol
            if symbol.role~="air" and not have[symbol.nodes[1]] then return false end
        end
        return true
    end
    local function role(ingredient)
        if not ingredient then return true end
        for _,id in ipairs(ingredient.items) do if have[id] then return true end end
        return false
    end
    local changed
    local function unlock(stack)
        local id=ItemStack(stack):get_name()
        if not have[id] then changed=true;have[id]=true end
    end
    repeat
        changed=false
        for name,defs in pairs(crafts) do
            for _,def in ipairs(defs) do
                local ready=true
                for _,input in pairs(def.items) do ready=ready and known(input) end
                if ready then unlock(name);break end
            end
        end
        local lv=have[P.."solid_generator"] and have[P.."cable_lv"]
        local mv=formed("coal_power_plant") and have[P.."cable_mv"]
        for _,group in ipairs({
            {have[P.."forge"],r.forging}, {lv and have[P.."constructor"],r.constructing},
            {formed("coke_oven"),r.coking}, {lv and formed("alloy_furnace"),r.alloying},
            {mv and formed("assembler"),r.assembling}, {mv and formed("refractory_furnace"),r.refractory},
            {lv and formed("industrial_sieve"),r.sieving},
        }) do
            if group[1] then
                for _,recipe in ipairs(group[2]) do
                    if (not recipe.input or have[recipe.input]) and role(recipe.input_a) and role(recipe.input_b) then unlock(recipe.output) end
                end
            end
        end
        if lv then
            local available = {}
            for name in pairs(have) do available[#available + 1] = name end
            for _, name in ipairs(available) do
                local recipe=have[P.."electric_crusher"] and r.get_crushing(name)
                if recipe then unlock(recipe.output) end
                if have[P.."electric_smelter"] and r.smelting[name] then unlock(r.smelting[name].output) end
            end
        end
    until not changed
    for _,id in ipairs({"refractory_furnace_controller","molybdenum_steel_plate","molybdenum_steel_shaft",
        "molybdenum_steel_gear","tungsten_rod","tungsten_wire","carbide_cutting_insert","heavy_duty_bearing",
        "carbide_drill_head","tungsten_heating_element"}) do assert(have[P..id],"unreachable: "..id) end
end
