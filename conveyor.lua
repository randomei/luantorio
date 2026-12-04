-- conveyor.lua
local S = core.get_translator("luantorio")

local conveyor = luantorio.conveyor

local function can_access(pos, player)
    local name = player and player:get_player_name() or ""
    if not core.is_protected(pos, name) then return true end
    core.record_protection_violation(pos, name)
    return false
end

core.register_entity("luantorio:visual_item", {
    initial_properties = {
        visual = "wielditem",
        visual_size = {x = 0.35, y = 0.35, z = 0.35},
        physical = false,
        collide_with_objects = false,
        pointable = false,
        static_save = false,
    },

    on_activate = function(self, staticdata)
        local data = staticdata ~= "" and core.parse_json(staticdata)
        if data and data.item then self.object:set_properties({wield_item = data.item}) end
    end,

    on_step = function(self)
        if not self.waypoints or self.lines[self.line_id] ~= self.line then
            self.object:remove()
            return
        end

        local now = core.get_us_time()
        local seconds = (now - self.last_step) / 1000000
        self.last_step = now
        local distance = self.distance + self.speed * seconds
        local index = self.wp_index
        local start, target = self.waypoints[index], self.waypoints[index + 1]
        local length = vector.distance(start, target)
        while distance >= length do
            distance = distance - length
            index = index + 1
            start, target = target, self.waypoints[index + 1]
            if not target then
                self.object:remove()
                return
            end
            length = vector.distance(start, target)
        end
        if index ~= self.wp_index then
            local dir = vector.normalize(vector.subtract(target, start))
            self.object:set_pos(vector.add(start, vector.multiply(dir, distance)))
            self.object:set_velocity(vector.multiply(dir, self.speed))
        end
        self.distance = distance
        self.wp_index = index
    end,
})

function conveyor.show_jammed_inventory(prefix, id, lines, player, title, mark_dirty)
    local line = lines[id]
    if not line or not can_access(line.entry_pos or line.tail_pos, player) then return end

    local inv_name = prefix .. id
    local inv = core.get_inventory({type = "detached", name = inv_name})
    if not inv then
        inv = core.create_detached_inventory(inv_name, {
            allow_move = function() return 0 end,
            allow_put = function() return 0 end,
            allow_take = function(_, _, _, stack, clicker)
                local current = lines[id]
                if not current or not clicker or not can_access(current.entry_pos or current.tail_pos, clicker) then
                    return 0
                end
                return stack:get_count()
            end,
            on_take = function(detached)
                local current = lines[id]
                if not current then return end

                local counts = {}
                for _, stack in ipairs(detached:get_list("main")) do
                    if not stack:is_empty() then
                        local name = stack:get_name()
                        counts[name] = (counts[name] or 0) + stack:get_count()
                    end
                end
                local queue = {}
                for _, item in ipairs(current.queue) do
                    local keep = math.min(item.count, counts[item.name] or 0)
                    if keep > 0 then
                        counts[item.name] = counts[item.name] - keep
                        item.count = keep
                        queue[#queue + 1] = item
                    end
                end
                current.queue = queue
                if #queue == 0 then current.jammed = false end
                mark_dirty()
            end,
        })
    end

    conveyor.sync_queue_inventory(inv_name, line)
    local rows = math.max(1, math.ceil(inv:get_size("main") / 8))
    local formspec = "size[8," .. (rows + 5.5) .. "]" ..
        "label[0,0;" .. core.formspec_escape(title) .. "]" ..
        "list[detached:" .. inv_name .. ";main;0,0.5;8," .. rows .. ";]" ..
        "list[current_player;main;0," .. (rows + 1) .. ";8,4;]" ..
        "listring[detached:" .. inv_name .. ";main]" ..
        "listring[current_player;main]"
    core.show_formspec(player:get_player_name(), "luantorio:conveyor_inv", formspec)
end

local definition = {
    description = S("Conveyor Belt"),
    tiles = {
        {
            name = "luantorio_conveyor_top_animated.png",
            animation = {
                type = "vertical_frames",
                aspect_w = 32,
                aspect_h = 32,
                length = 0.5,
            },
        },
        "luantorio_conveyor_bottom.png",
        "luantorio_conveyor_side.png",
        "luantorio_conveyor_side.png",
        "luantorio_conveyor_side.png",
        "luantorio_conveyor_side.png"
    },
    drawtype = "nodebox",
    paramtype = "light",
    paramtype2 = "facedir",
    groups = {cracky = 3, oddly_breakable_by_hand = 1, luantorio_conveyor = 1},

    node_box = {
        type = "fixed",
        fixed = {-0.5, -0.5, -0.5, 0.5, -0.375, 0.5}
    },

    on_place = conveyor.place,

    after_place_node = conveyor.on_placed,

    can_dig = can_access,

    after_dig_node = function(pos, _, oldmetadata)
        conveyor.remove_at(pos, oldmetadata)
    end,

    on_rotate = function(pos, node, player, _, new_param2)
        if not can_access(pos, player) then return false end
        node.param2 = new_param2
        core.swap_node(pos, node)
        conveyor.rebuild_line_at(pos)
        return true
    end,

    on_rightclick = function(pos, node, clicker, itemstack, pointed_thing)
        if not clicker or not clicker:is_player() then return itemstack end

        if not can_access(pos, clicker) then return itemstack end
        local player_name = clicker:get_player_name()
        local line_id = conveyor.node_to_line[core.hash_node_position(pos)]
        local line = conveyor.lines[line_id]

        if not line then return itemstack end

        if line.jammed then
            conveyor.show_jammed_inventory("luantorio_line_", line_id, conveyor.lines, clicker,
                S("Conveyor Line (Jammed)"), conveyor.mark_dirty)
        else
            core.chat_send_player(player_name, S("Conveyor is running smoothly. Total Length: @1", line.length))
        end
        return itemstack
    end,
}
core.register_node("luantorio:conveyor", table.copy(definition))

for _, turn in ipairs({"left", "right"}) do
    local corner = table.copy(definition)
    corner.groups.not_in_creative_inventory = 1
    corner.drop = "luantorio:conveyor"
    corner.drawtype = "mesh"
    corner.mesh = "luantorio_conveyor_turn_" .. turn .. ".obj"
    -- Both ports use the full width of the same animated strip as straight belts.
    corner.tiles = {corner.tiles[1], corner.tiles[2], corner.tiles[3]}
    corner.collision_box = corner.node_box
    corner.selection_box = corner.node_box
    core.register_node("luantorio:conveyor_turn_" .. turn, corner)
end

core.register_lbm({
    name = "luantorio:restore_conveyor_polyline",
    nodenames = {"group:luantorio_conveyor"},
    run_at_every_load = true,
    action = conveyor.restore,
})
