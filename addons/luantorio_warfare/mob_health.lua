local bar_name = "luantorio_warfare:mob_health_bar"
local view_range = 24
local update_interval = 0.25
local bar_width = 32
local mob_types = {monster = true, animal = true, npc = true}
-- Unscaled mesh heights above the mob origin, including animated poses.
local mesh_tops = {
    ["mobs_tree_monster.b3d"] = 1.26,
    ["zmobs_lava_flan.b3d"] = 1.34,
}
local bars = {}

local textures = {}
local background = "[fill:34x6:#151922^[fill:32x4:1,1:#51282D"
for width = 1, bar_width do
    local color = width <= 8 and "#F25E60" or width <= 16 and "#FFCA55" or "#63DD7C"
    textures[width] = {background .. ("^[fill:%dx4:1,1:%s"):format(width, color)}
end

core.register_entity(bar_name, {
    initial_properties = {
        physical = false,
        collide_with_objects = false,
        pointable = false,
        static_save = false,
        visual = "sprite",
        visual_size = {x = 0.90, y = 0.16},
        textures = textures[bar_width],
        glow = 14,
    },
})

local function update_bar(object)
    local mob = object:get_luaentity()
    if not mob or not (mob_types[mob.type] or mob._cmi_is_mob == true or mob.is_mob == true) then
        return false
    end

    local properties = object:get_properties()
    -- Mobs Redo tracks damage separately from the engine's object HP.
    local hp = mob._cmi_is_mob and tonumber(mob.health) or object:get_hp()
    if not properties.is_visible or hp <= 0 or properties.hp_max <= 0 then return false end

    local scale = properties.visual == "mesh" and properties.visual_size.y or 1
    if scale <= 0 then return false end
    local top = math.max(properties.collisionbox[5], properties.selectionbox[5])
    local mesh_top = mesh_tops[properties.mesh]
    if mesh_top then top = math.max(top, mesh_top * scale) end

    -- The mesh scene node also scales the attached bar's offset on clients.
    local height = (top + 0.24) * 10 / scale
    local width = math.ceil(math.min(hp / properties.hp_max, 1) * bar_width)
    local bar = bars[object]
    if not bar or not bar.sprite:is_valid() then
        local sprite = core.add_entity(object:get_pos(), bar_name)
        if not sprite then return false end
        bar = {sprite = sprite}
        bars[object] = bar
    end

    if bar.height ~= height then
        bar.sprite:set_attach(object, "", vector.new(0, height, 0))
        bar.height = height
    end
    if bar.width ~= width then
        bar.sprite:set_properties({textures = textures[width]})
        bar.width = width
    end
    return true
end

local elapsed = 0
core.register_globalstep(function(dtime)
    elapsed = elapsed + dtime
    if elapsed < update_interval then return end
    elapsed = elapsed % update_interval

    local seen = {}
    for _, player in ipairs(core.get_connected_players()) do
        local pos = player:get_pos()
        if pos then
            for object in core.objects_inside_radius(pos, view_range) do
                if seen[object] == nil then seen[object] = update_bar(object) end
            end
        end
    end

    for object, bar in pairs(bars) do
        if not seen[object] then
            if bar.sprite:is_valid() then bar.sprite:remove() end
            bars[object] = nil
        end
    end
end)
