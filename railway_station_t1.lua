return function(station, def, tier)
    local conveyor = luantorio.conveyor
    local id = def.node
    local media = "luantorio_railway_station_t" .. tier
    local ui = station.ui

    core.register_node(id, {
        description = def.title,
        drawtype = "mesh",
        mesh = media .. ".obj",
        tiles = {media .. ".png"},
        inventory_image = media .. "_item.png",
        wield_image = media .. "_item.png",
        paramtype = "light",
        paramtype2 = "facedir",
        node_dig_prediction = "",
        node_placement_prediction = "",
        on_rotate = false,
        groups = {cracky = 2, luantorio_fluid_endpoint = tier == 2 and 1 or nil},
        sounds = default and default.node_sound_metal_defaults and default.node_sound_metal_defaults(),
        collision_box = {type = "fixed", fixed = {-.47, -.5, -.47, tier == 2 and .5 or .47, .45, .47}},
        selection_box = {type = "fixed", fixed = {-.48, -.5, -.49, tier == 2 and .5 or .48, .46, .49}},

        on_place = function(stack, player, pointed)
            if not core.is_player(player) or not pointed or pointed.type ~= "node" then return stack end
            local under = core.get_node_or_nil(pointed.under)
            local def = under and core.registered_nodes[under.name]
            local pos = def and def.buildable_to and pointed.under or pointed.above
            local old = core.get_node_or_nil(pos)
            if not old or old.name == "ignore" then return stack end
            local old_meta = core.get_meta(pos):to_table()
            local direction = core.dir_to_facedir(vector.subtract(pos, player:get_pos()))
            local before = ItemStack(stack)
            local result, placed = core.item_place(stack, player, pointed, direction)
            if not placed then return result end
            local current = core.get_node_or_nil(placed)
            if current and current.name == id and current.param2 == direction
                    and core.get_meta(placed):get_string("railway_station_id") == "" then
                local ok, reason = station.place(placed, player, tier)
                if ok then
                    conveyor.update_adjacent(placed)
                    if tier == 2 then luantorio.fluid_transfer.touch(placed) end
                else
                    core.set_node(placed, old)
                    if old_meta then core.get_meta(placed):from_table(old_meta) end
                    conveyor.update_adjacent(placed)
                    core.chat_send_player(player:get_player_name(), ui.describe(reason))
                    return before
                end
            end
            return result
        end,

        on_rightclick = function(pos, _, player, stack)
            ui.open(pos, player)
            return stack
        end,

        can_dig = station.can_dig,
        on_dig = station.dig,
        on_destruct = station.destroyed,
        after_destruct = function(pos)
            conveyor.update_adjacent(pos)
            if tier == 2 then luantorio.fluid_transfer.forget(pos) end
        end,
    })

    conveyor.register_machine_ports(id, {inputs = {back = true}})
    luantorio.logistics.inserters[id] = station.automate
end
