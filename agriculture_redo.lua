local redo = {}
local schedule = "luantorio:redo_crop_schedule"

local function from(callback, path)
    return type(callback) == "function" and debug.getinfo(callback,"S").source == "@" .. path
end

function redo.detect()
    local path = core.get_modpath("farming")
    if not farming or not path or type(farming.plant_stages) ~= "table"
        or not from(farming.plant_growth_timer,path .. "/init.lua")
        or not from(farming.can_grow,path .. "/init.lua")
        or not from(farming.place_seed,path .. "/init.lua")
        or not from(farming.hoe_on_use,path .. "/hoes.lua") then return end
    for level, name in ipairs({"default:dirt","farming:soil","farming:soil_wet"}) do
        local def = core.registered_nodes[name]
        if not def or core.get_item_group(name,"soil") ~= level
            or not def.soil or def.soil.base ~= "default:dirt" or def.soil.dry ~= "farming:soil"
            or def.soil.wet ~= "farming:soil_wet" then return end
    end
    for _, abm in ipairs(core.registered_abms) do
        if abm.label == "Soil changes" and abm.mod_origin == "farming" and abm.interval == 15
            and abm.chance == 4 and from(abm.action,path .. "/soil.lua") then return abm,path end
    end
end

local function below(pos)
    return vector.offset(pos,0,-1,0)
end

local function allowed(player, pos, above)
    if not core.is_player(player) then return false end
    local name = player:get_player_name()
    if not core.check_player_privs(name,"interact") then return false end
    if core.is_protected(pos,name) then core.record_protection_violation(pos,name); return false end
    if core.is_protected(above,name) then core.record_protection_violation(above,name); return false end
    return true
end

local function install_tilling(agriculture, path)
    local original = farming.hoe_on_use
    local toolranks_installed = core.get_modpath("toolranks") ~= nil
    farming.hoe_on_use = function(stack, player, pointed, uses)
        local pos = pointed and pointed.type == "node" and pointed.under
        local node = pos and core.get_node_or_nil(pos)
        local fertile = node and agriculture.is_fertile_node(node.name)
        if not node or (not fertile and not agriculture.is_marked(pos,node)) then
            return original(stack,player,pointed,uses)
        end
        local above = vector.offset(pos,0,1,0)
        local soil = core.registered_nodes[node.name].soil
        if not vector.equals(pointed.above,above) or not allowed(player,pos,above)
            or not soil or core.get_item_group(node.name,"soil") ~= 1 or core.get_node(above).name ~= "air" then
            return stack
        end
        if fertile then
            if not agriculture.transition(pos,node,"dry") then return stack end
        else
            agriculture.swap_marked(pos,node,soil.dry)
        end
        core.sound_play("default_dig_crumbly",{pos=pos,gain=.5},true)
        local def = stack:get_definition()
        local wear = 65535 / (uses-1)
        if farming.is_creative(player:get_player_name()) then wear = toolranks_installed and 1 or 0 end
        if toolranks_installed then
            stack = toolranks.new_afteruse(stack,player,node,{wear=wear})
        else
            stack:add_wear(wear)
        end
        if stack:is_empty() and def.sound and def.sound.breaks then
            core.sound_play(def.sound.breaks,{pos=above,gain=.5},true)
        end
        return stack
    end

    local bomb = core.registered_items["farming:hoe_bomb"]
    local entity = core.registered_entities["farming:hoebomb_entity"]
    if not bomb or not entity or not from(bomb.on_use,path .. "/hoes.lua")
        or not from(entity.on_step,path .. "/hoes.lua") then return end
    local function hoe_area(pos, player)
        if not core.is_player(player) or not allowed(player,pos,vector.offset(pos,0,1,0)) then return end
        local min = vector.offset(pos,-5,-1,-5)
        local max = vector.offset(pos,5,1,5)
        for _, plant in ipairs(core.find_nodes_in_area(min,max,{"group:flora","group:grass",
            "group:dry_grass","default:dry_shrub","farming:weed"})) do
            if not core.is_protected(plant,player:get_player_name()) then core.remove_node(plant) end
        end
        for _, cell in ipairs(core.find_nodes_in_area_under_air(min,vector.offset(max,0,1,0),
            {"group:soil","ethereal:dry_dirt"})) do
            local old = core.get_node(cell)
            if allowed(player,cell,vector.offset(cell,0,1,0)) then
                if agriculture.is_fertile_node(old.name) then
                    agriculture.transition(cell,old,"dry")
                else
                    agriculture.swap_marked(cell,old,"farming:soil")
                end
            end
        end
    end
    local on_use, on_step = bomb.on_use, entity.on_step
    core.override_item("farming:hoe_bomb",{on_use=function(stack,player,pointed)
        if pointed and pointed.type == "node" and core.is_player(player) then
            hoe_area(pointed.under,player)
            if not farming.is_creative(player:get_player_name()) then stack:take_item(1) end
            return stack
        end
        return on_use(stack,player,pointed)
    end})
    entity.on_step = function(self,dtime,result)
        if self.player and result and result.collides then
            hoe_area(below(vector.round(self.object:get_pos())),self.player)
            self.object:remove()
        else
            return on_step(self,dtime,result)
        end
    end
end

local function install_crops(agriculture, path)
    local api = luantorio.agriculture
    local original = farming.plant_growth_timer
    local stock_can_grow = farming.can_grow
    local native_period = tonumber(core.settings:get("farming_stage_length")) or 200
    if native_period < 1 or native_period > 86400 then return end
    local verified = {}
    local base_crops = {"wheat","cotton","corn","potato","beetroot","barley","oat","rye","rice"}
    for _, id in ipairs(base_crops) do
        local crop = "farming:" .. id
        local declared = farming.registered_plants[crop] or farming.registered_plants[id]
        if declared and declared.steps and not declared.trellis and not declared.stake then
            verified[crop] = declared.steps
        end
    end
    local function stage(name)
        local row = farming.plant_stages[name]
        local def = row and core.registered_nodes[name]
        if not def or not verified[row.plant_name] or row.stage < 1
            or row.stage + #row.stages_left ~= verified[row.plant_name] or #row.stages_left == 0
            or def.drawtype ~= "plantlike" or def.growth_check or def.can_grow
            or farming.can_grow ~= stock_can_grow or def.next_plant ~= row.stages_left[1] then return end
        return row
    end

    local function shorten(pos)
        local name = core.get_node(pos).name
        if not stage(name) then return false end
        local rate = api.get_growth_multiplier(below(pos))
        local timer = core.get_node_timer(pos)
        if rate <= 1 or not timer:is_started() then return false end
        local timeout, elapsed = timer:get_timeout(),timer:get_elapsed()
        if timeout < native_period*.49 or timeout > native_period*3.01 then return false end
        core.get_meta(pos):set_string(schedule,core.write_json({name,timeout,elapsed,rate}))
        timer:set(timeout/rate,elapsed/rate)
        return true
    end
    local in_callback = {}
    local function growth(pos, elapsed, name)
        local current = core.get_node(pos)
        local row = current.name == name and stage(name)
        if not row then return original(pos,elapsed,name) end
        local meta = core.get_meta(pos)
        local raw = meta:get_string(schedule)
        local tag = raw ~= "" and core.parse_json(raw)
        local rate = api.get_growth_multiplier(below(pos))
        if raw ~= "" then meta:set_string(schedule,"") end
        if type(tag) == "table" and tag[1] == name and type(tag[2]) == "number"
            and tag[2] >= native_period*.49 and tag[2] <= native_period*3.01
            and type(tag[3]) == "number" and (tag[4] == 1.5 or tag[4] == 2 or tag[4] == 3) then
            local ordinary_elapsed = elapsed + tag[3] - tag[3]/tag[4]
            if rate < tag[4] then
                if ordinary_elapsed < tag[2] then
                    core.get_node_timer(pos):set(tag[2],ordinary_elapsed)
                    return false
                end
                elapsed = ordinary_elapsed
            else
                local next_node = row.stages_left[1]
                local saved = meta:to_table()
                local retry
                local function advance()
                    -- Redo's native callback applies light and soil checks. Supplying
                    -- one native stage bounds eligible elapsed-time growth to one debit.
                    retry = original(pos,math.min(native_period,tag[2]),name)
                    if core.get_node(pos).name == next_node then
                        local updated = meta:to_table()
                        for k,v in pairs(saved.fields or {}) do
                            if not updated.fields[k] then meta:set_string(k,v) end
                        end
                    end
                end
                if agriculture.commit_growth(pos,current,next_node,below(pos),advance,
                    math.max(1,tag[2]-ordinary_elapsed)) then
                    shorten(pos)
                elseif retry and not core.get_node_timer(pos):is_started() then
                    core.get_node_timer(pos):start(tag[2])
                end
                return false
            end
        end
        local repeat_timer = original(pos,elapsed,name)
        if core.get_node(pos).name ~= name and shorten(pos) then return false end
        return repeat_timer
    end

    farming.plant_growth_timer = function(pos,elapsed,name)
        local key = core.hash_node_position(pos)
        if in_callback[key] then return false end
        in_callback[key] = true
        local ok,result = pcall(growth,pos,elapsed,name)
        in_callback[key] = nil
        if not ok then error(result,0) end
        return result
    end
    -- Compatibility/Bonemeal entry points use the original stock callback and
    -- do not claim a pending natural-growth debit.
    if from(farming.grow_plant,path .. "/init.lua") then
        farming.grow_plant = function(pos,elapsed)
            original(pos,elapsed or native_period,core.get_node(pos).name)
        end
    end

    local original_place = farming.place_seed
    farming.place_seed = function(stack, player, pointed, plant)
        if pointed and pointed.type == "node" then
            local under = core.get_node_or_nil(pointed.under)
            if under and agriculture.is_fertile_node(under.name)
                and not allowed(player,pointed.under,pointed.above) then return stack end
        end
        return original_place(stack,player,pointed,plant)
    end
    for _, id in ipairs(base_crops) do
        local seed = "farming:seed_" .. id
        local def = core.registered_nodes[seed]
        local callback = def and def.on_timer
        if from(callback,path .. "/crops/" .. id .. ".lua") or from(callback,path .. "/init.lua") then
            core.override_item(seed,{on_timer=function(pos,elapsed)
                local result = callback(pos,elapsed)
                if core.get_node(pos).name == "farming:" .. id .. "_1" then shorten(pos) end
                return result
            end})
        end
    end
end

function redo.install(agriculture, standard, abm, path)
    standard.install_hydration(agriculture,abm,true)
    standard.preserve_grass_provenance(agriculture)
    install_tilling(agriculture,path)
    install_crops(agriculture,path)
    local full = core.registered_items["farming:bottle_ethanol"] and "farming:bottle_ethanol" or "farming:ethanol"
    local empty = "vessels:glass_bottle"
    if core.registered_items[full] and core.registered_items[empty] then
        local result, remainder = core.get_craft_result({method="fuel",width=1,items={ItemStack(full)}})
        local glass = remainder.items[1]:get_name() == empty
        for _, replacement in ipairs(result.replacements or {}) do
            glass = glass or ItemStack(replacement):get_name() == empty
        end
        if result.time > 0 and glass then
            luantorio.fluid_containers.register({id="farming_redo_ethanol",empty=empty,filled=full,
                fluid="ethanol",capacity=1})
        end
    end
end

return redo
