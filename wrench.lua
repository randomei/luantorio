local S = core.get_translator("luantorio")
local conveyor = luantorio.conveyor

local function target(user, pointed)
    if not user or not user:is_player() or not pointed or pointed.type ~= "node" then return end
    local pos = pointed.under
    local node = core.get_node(pos)
    if not conveyor.is_conveyor(node.name) and not conveyor.machine_ports[node.name]
            and not luantorio.lifts.is_lift(node.name) then return end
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
        local pos, node = target(user, pointed)
        if not pos then return stack end
        if luantorio.lifts.is_lift(node.name) then
            luantorio.lifts.rotate_port(pos, node)
            return stack
        end

        node.param2 = (node.param2 + 1) % 4
        core.swap_node(pos, node)
        if conveyor.is_conveyor(node.name) then conveyor.rebuild_line_at(pos) end
        conveyor.update_adjacent(pos)
        return stack
    end,
})
