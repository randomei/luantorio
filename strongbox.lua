-- strongbox.lua
local S = core.get_translator("luantorio")

-- Formspec layout for an 8x4 inventory GUI
local STRONGBOX_FORMSPEC =
    "size[8,9]" ..
    "list[context;main;0,0;8,4;]" ..
    "list[current_player;main;0,5;8,4;]" ..
    "listring[context;main]" ..
    "listring[current_player;main]"

core.register_node("luantorio:strongbox", {
    description = S("Strongbox"),
    tiles = {
        "luantorio_strongbox.png", "luantorio_strongbox.png",
        "luantorio_strongbox.png", "luantorio_strongbox.png",
        "luantorio_strongbox.png", "luantorio_strongbox_front.png",
    },
    paramtype2 = "facedir",
    groups = {cracky = 2},

    on_construct = function(pos)
        local meta = core.get_meta(pos)
        meta:set_string("formspec", STRONGBOX_FORMSPEC)
        meta:set_string("infotext", S("Strongbox"))
        local inv = meta:get_inventory()
        inv:set_size("main", 8 * 4) -- 32 slots total
    end,

    after_place_node = function(pos, placer, itemstack, pointed_thing)
        if luantorio.conveyor then
            luantorio.conveyor.update_adjacent(pos)
        end
    end,

    after_dig_node = function(pos, oldnode, oldmetadata, digger)
        if luantorio.conveyor then
            luantorio.conveyor.update_adjacent(pos)
        end
    end,

    allow_metadata_inventory_move = function(pos, from_list, from_index, to_list, to_index, count, player)
        local player_name = player and player:get_player_name() or ""
        if core.is_protected(pos, player_name) then
            core.record_protection_violation(pos, player_name)
            return 0
        end
        return count
    end,

    allow_metadata_inventory_put = function(pos, listname, index, stack, player)
        local player_name = player and player:get_player_name() or ""
        if core.is_protected(pos, player_name) then
            core.record_protection_violation(pos, player_name)
            return 0
        end
        return stack:get_count()
    end,

    allow_metadata_inventory_take = function(pos, listname, index, stack, player)
        local player_name = player and player:get_player_name() or ""
        if core.is_protected(pos, player_name) then
            core.record_protection_violation(pos, player_name)
            return 0
        end
        return stack:get_count()
    end,

    -- ALLOWS MINING ONLY IF: The strongbox is empty, unprotected, AND using a capable tool
    can_dig = function(pos, player)
        if not player or not player:is_player() then return false end

        local player_name = player:get_player_name()
        if core.is_protected(pos, player_name) then
            core.record_protection_violation(pos, player_name)
            return false
        end

        local meta = core.get_meta(pos)
        local inv = meta:get_inventory()
        if not inv:is_empty("main") then
            return false
        end

        local wielded = player:get_wielded_item()
        local toolcaps = wielded:get_tool_capabilities()
        if toolcaps and toolcaps.groupcaps and toolcaps.groupcaps.cracky then
            return true
        end

        return false
    end,
})
