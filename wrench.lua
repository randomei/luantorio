local S = core.get_translator("luantorio")
local conveyor = luantorio.conveyor
local forge = luantorio.forge
local multiblock = luantorio.multiblock
local fluids = luantorio.fluids

local function target(user, pointed)
    if not user or not user:is_player() or not pointed or pointed.type ~= "node" then return end
    local pos = pointed.under
    local node = core.get_node(pos)
    if not conveyor.is_conveyor(node.name) and not conveyor.machine_ports[node.name]
            and not forge.is_forge(node.name) and not luantorio.lifts.is_lift(node.name)
            and not (luantorio.quarry_regions and luantorio.quarry_regions.is_marker(node.name))
            and not multiblock.node_kind(node.name) and not fluids.device_kind(node.name) then return end
    local name = user:get_player_name()
    if core.is_protected(pos, name) then
        core.record_protection_violation(pos, name)
        return
    end
    return pos, node, name
end

core.register_tool("luantorio:wrench", {
    description = S("Factory Wrench"),
    inventory_image = "luantorio_wrench.png",

    on_use = function(stack, user, pointed)
        local pos, node, name = target(user, pointed)
        if not pos then return stack end
        if luantorio.lifts.is_lift(node.name) then
            local direction = luantorio.lifts.reverse_at(pos, name)
            if direction then
                core.chat_send_player(name, direction == 1 and S("Conveyor Lift direction: Up")
                    or S("Conveyor Lift direction: Down"))
            end
        elseif conveyor.is_conveyor(node.name) and conveyor.reverse_line_at(pos, name) then
            core.chat_send_player(name, S("Conveyor line direction reversed."))
        end
        return stack
    end,

    on_place = function(stack, user, pointed)
        if luantorio.locomotive and luantorio.locomotive.use_wrench(user, pointed) then
            return stack
        end
        local pos, node, name = target(user, pointed)
        if not pos then return stack end
        if node.name == "luantorio:railway_station_t1" or node.name == "luantorio:railway_station_t2" then
            local ok, reason = luantorio.railway.rotate_station(pos, user)
            if not ok then core.chat_send_player(name, luantorio.railway.describe_station_error(reason)) end
            return stack
        end
        if luantorio.quarry_regions and luantorio.quarry_regions.is_marker(node.name) then
            luantorio.quarry.pick_marker(pos, user)
            return stack
        end
        if fluids.device_kind(node.name) then
            fluids.rotate_device(pos, user, user:get_player_control().sneak)
            return stack
        end
        local kind = multiblock.node_kind(node.name)
        if kind == "controller" then
            local ok, code
            if user:get_player_control().sneak then
                ok, code = multiblock.unform(pos, user)
            else
                ok, code = multiblock.form(pos, user)
            end
            core.chat_send_player(name, multiblock.describe(code))
            if not ok then multiblock.ui.open(pos, user) end
            return stack
        elseif kind == "port" then
            local instance = multiblock.get_instance(pos)
            if instance then
                for _, port in ipairs(multiblock.get_ports(pos)) do
                    if vector.equals(port.pos, pos) then
                        core.chat_send_player(name, S("@1 @2 · @3",
                            multiblock.describe("controller"), core.pos_to_string(instance.pos),
                            multiblock.describe(port.role)))
                        return stack
                    end
                end
                core.chat_send_player(name, multiblock.describe("already_claimed"))
            else
                local ok, code = multiblock.rotate(pos, user)
                if not ok then core.chat_send_player(name, multiblock.describe(code)) end
            end
            return stack
        end
        if luantorio.lifts.is_lift(node.name) then
            luantorio.lifts.rotate_port(pos, node)
            return stack
        end

        node.param2 = (node.param2 + 1) % 4
        core.swap_node(pos, node)
        if luantorio.fluid_filler and luantorio.fluid_filler.is_node(node.name) then
            luantorio.fluid_network.refresh_endpoint(pos)
            luantorio.fluid_transfer.touch(pos)
        end
        if forge.is_forge(node.name) then return stack end
        if conveyor.is_conveyor(node.name) then conveyor.rebuild_line_at(pos) end
        conveyor.update_adjacent(pos)
        return stack
    end,
})
