local S = core.get_translator("luantorio")
local energy = luantorio.energy
local name = "luantorio:cable_lv"

core.register_node(name, {
    description = S("LV Copper Cable"),
    drawtype = "nodebox",
    paramtype = "light",
    tiles = {"luantorio_cable_lv.png"},
    groups = {cracky = 3, oddly_breakable_by_hand = 1, luantorio_energy_lv = 1, luantorio_cable = 1},
    connects_to = {"group:luantorio_energy_lv"},
    node_box = {
        type = "connected",
        fixed = {-0.125, -0.125, -0.125, 0.125, 0.125, 0.125},
        connect_top = {-0.125, 0.125, -0.125, 0.125, 0.5, 0.125},
        connect_bottom = {-0.125, -0.5, -0.125, 0.125, -0.125, 0.125},
        connect_front = {-0.125, -0.125, -0.5, 0.125, 0.125, -0.125},
        connect_back = {-0.125, -0.125, 0.125, 0.125, 0.125, 0.5},
        connect_left = {-0.5, -0.125, -0.125, -0.125, 0.125, 0.125},
        connect_right = {0.125, -0.125, -0.125, 0.5, 0.125, 0.125},
    },
    after_place_node = function(pos) energy.on_node_placed(pos) end,
    after_dig_node = function(pos, _, oldmetadata) energy.on_node_removed(pos, oldmetadata) end,
    on_rightclick = function(pos, _, player, stack)
        if not player or not player:is_player() then return stack end
        local grid = energy.grids[core.get_meta(pos):get_string("energy_grid_id")]
        local message = S("Cable is not connected to an energy grid.")
        if grid then
            message = S("Grid @1 | Supply: @2 FE/s | Demand: @3 FE/s | Satisfaction: @4% | Stored: @5 / @6 FE",
                grid.id, grid.last_supply, grid.last_demand, math.floor(grid.satisfaction * 100 + 0.5),
                grid.total_stored, grid.total_storage_cap)
        end
        core.chat_send_player(player:get_player_name(), message)
        return stack
    end,
})

energy.register_node(name, {role = "cable", tier = 1, capacity = 0, max_input = 0, max_output = 0})
