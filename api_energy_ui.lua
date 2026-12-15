local S = core.get_translator("luantorio")
local energy, machine = luantorio.energy, luantorio.machine_ui

local function render(_, view)
    local grid = view.grid
    local label = machine.label
    local form = {"formspec_version[8]size[12.4,7.4]", label(0.45, 0.42, S("Electrical Grid"))}
    if not grid then
        form[#form + 1] = label(0.45, 1.24, S("Cable is not connected to an energy grid."))
        return table.concat(form)
    end
    local tier = grid.tier == 1 and S("Low Voltage") or grid.tier == 2 and S("Medium Voltage")
    form[#form + 1] = label(0.45, 1.02, S("Grid @1 · Tier @2", grid.id, grid.tier))
    if tier then form[#form + 1] = label(6.45, 1.02, tier) end
    if grid.blocked then form[#form + 1] = label(0.45, 1.58, S("Network Unavailable")) end
    form[#form + 1] = "box[0.35,1.94;5.7,4.0;#231F1BE8]box[6.28,1.94;5.76,4.0;#231F1BE8]"
    local rows = {
        {S("Available supply: @1 FE/s", grid.last_supply + (grid.last_storage_supply or 0)), S("Cables: @1", grid.cable_count)},
        {S("Eligible demand: @1 FE/s", grid.last_demand), S("Generators: @1", grid.generator_count or 0)},
        {S("Allocated: @1 FE/s", grid.last_allocated or 0), S("Consumers: @1", grid.consumer_count or 0)},
        {S("Satisfaction: @1%", math.floor(grid.satisfaction * 100 + 0.5)),
            S("Storage devices: @1", grid.storage_count or 0)},
        {S("Transformer supply: @1 FE/s", grid.last_transformer_supply or 0),
            S("Transformer inputs: @1", grid.transformer_inputs or 0)},
        {S("Reported generation: @1 FE/s", grid.last_generation or 0),
            S("Transformer outputs: @1", grid.transformer_outputs or 0)},
    }
    for i, row in ipairs(rows) do
        form[#form + 1] = label(0.57, 2.26 + (i - 1) * 0.60, row[1])
        form[#form + 1] = label(6.51, 2.26 + (i - 1) * 0.60, row[2])
    end
    form[#form + 1] = label(0.45, 6.46, S("Grid storage: @1 / @2 FE", grid.total_stored, grid.total_storage_cap))
    return table.concat(form)
end

energy.ui = machine.register({
    form_prefix = "luantorio:energy_grid_", recipes = {},
    render = render,
    view = function(pos) return {grid = energy.get_grid(pos)} end,
    can_use = function(pos, player)
        local at = player and player:get_pos()
        return at and vector.distance(at, pos) <= 8 and core.get_item_group(core.get_node(pos).name, "luantorio_cable") > 0
    end,
})
energy.register_after_cycle(energy.ui.refresh)
