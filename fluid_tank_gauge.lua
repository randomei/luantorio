local fluid = luantorio.fluids
local gauge = {}
fluid.tank_gauge = gauge

local tank = "luantorio:fluid_tank"
local entity = "luantorio:fluid_tank_gauge"
local mask = "luantorio_fluid_tank_gauge.png"
local transparent = mask .. "^[verticalframe:9:0"
local gauges = {}
local hash = core.hash_node_position

function gauge.remove(pos)
    local key = hash(pos)
    local object = gauges[key]
    if object then
        gauges[key] = nil
        object:remove()
    end
end

function gauge.refresh(pos)
    local node = core.get_node_or_nil(pos)
    if not node or node.name == "ignore" then return end
    if node.name ~= tank then
        gauge.remove(pos)
        return
    end
    if not core.compare_block_status(pos, "active") then return end
    local contents = fluid.get_tank(pos, "main")
    local def = contents.state == "ready" and fluid.get_fluid(contents.fluid_id)
    if not def or contents.amount == 0 then
        gauge.remove(pos)
        return
    end

    local level = 8
    if contents.amount < contents.capacity then
        level = math.max(1, math.min(7, math.floor(8 * contents.amount / contents.capacity + 0.5)))
    end
    local texture = mask .. "^[verticalframe:9:" .. level .. "^[multiply:" .. def.color
    local key = hash(pos)
    local object = gauges[key]
    if not object then
        object = core.add_entity(pos, entity)
        if not object then return end
        gauges[key] = object
        local state = object:get_luaentity()
        state.tank_pos = vector.copy(pos)
        state.tank_key = key
    end
    local state = object:get_luaentity()
    if state.texture ~= texture then
        state.texture = texture
        object:set_properties({textures = {transparent, transparent, texture, texture, texture, texture}})
    end
end

core.register_entity(entity, {
    initial_properties = {
        visual = "cube",
        visual_size = {x = 1.004, y = 1.004, z = 1.004},
        use_texture_alpha = true,
        textures = {transparent, transparent, transparent, transparent, transparent, transparent},
        physical = false,
        pointable = false,
        static_save = false,
    },
    on_step = function(self, dtime)
        self.elapsed = (self.elapsed or 0) + dtime
        if self.elapsed < 2 then return end
        self.elapsed = 0
        if self.tank_pos then gauge.refresh(self.tank_pos) end
    end,
    on_deactivate = function(self)
        if self.tank_key and gauges[self.tank_key] == self.object then
            gauges[self.tank_key] = nil
        end
    end,
})

core.register_lbm({
    name = "luantorio:restore_fluid_tank_gauge",
    nodenames = {tank},
    run_at_every_load = true,
    action = function(pos) core.after(0, gauge.refresh, vector.copy(pos)) end,
})
