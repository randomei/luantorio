local S = core.get_translator("luantorio")
local l = luantorio
local fluid, mb = l.fluids, l.multiblock
local controller = "luantorio:fermenter_controller"
local machine
local register_ui = dofile(core.get_modpath("luantorio") .. "/biofuel_machine_ui.lua")

fluid.register_storage(controller, {
    tanks = {
        water={capacity=50, max_input=4, max_output=0, filter="water"},
        ethanol={capacity=50, max_input=0, max_output=4, filter="ethanol"},
    },
    update_visual=function(pos)
        if machine and mb.get_state(pos) == "formed" then machine.resources_changed(pos) end
    end,
})

machine = l.register_single_input_multiblock({
    id="fermenter", metadata_prefix="fermenter", controller=controller,
    description=S("Fermenter"), controller_label=S("Fermenter Controller"), front="luantorio_fermenter_front.png",
    layers={{"SSS","SSS"},{"ICO","WEP"}},
    symbols={
        S={node="luantorio:industrial_casing",role="casing"},
        I={node="luantorio:item_input_port",role="item_input",port_id="input",inventory="src",face="left"},
        O={node="luantorio:item_output_port",role="item_output",port_id="residue",inventory="dst_residue",face="right"},
        W={node="luantorio:fluid_input_port",role="fluid_input",port_id="water",tank_id="water",face="left",max_transfer=4},
        E={node="luantorio:energy_port_lv",role="energy_input",port_id="power",tier=1,face="back"},
        P={node="luantorio:fluid_output_port",role="fluid_output",port_id="ethanol",tank_id="ethanol",face="right",max_transfer=4},
    },
    recipe=l.recipes.get_fermenting_for_input, outputs={{list="dst_residue",role="residue"}},
    rate=40, capacity=4000, intake=80, work_sound="luantorio_smelter_work",
    fluid_capacity=function(pos, recipe)
        local water, ethanol = fluid.get_tank(pos,"water"), fluid.get_tank(pos,"ethanol")
        if not water or not ethanol or water.state ~= "ready" or ethanol.state ~= "ready" then
            return 0,"recovery_required"
        end
        local input = math.floor(fluid.available(water,"water") / recipe.fluid_input.amount)
        local output = math.floor(fluid.space(ethanol,"ethanol") / recipe.fluid_output.amount)
        return math.min(input,output), input == 0 and "no_water" or "ethanol_full"
    end,
    fluid_fields=function(pos, recipe, count, fields)
        return fluid.batch_fields(pos,{
            {tank="water",fluid="water",amount=-recipe.fluid_input.amount*count},
            {tank="ethanol",fluid="ethanol",amount=recipe.fluid_output.amount*count},
        },fields)
    end,
    can_dismantle=function(pos) return not fluid.has_contents(pos) end,
    register_ui=function(adapter)
        return register_ui({
            id=controller, title=S("Fermenter"), view=adapter.view, output="dst_residue",
            tanks={"water","ethanol"}, multiblock=true,
            can_use=function(pos, player) return mb.get_state(pos) == "formed" and mb.can_access(pos,player) end,
            identity=function(pos)
                local instance = mb.get_instance(pos)
                return instance and instance.id .. ":" .. instance.generation
            end,
            details=function(recipe)
                local byproduct = recipe.byproduct and ItemStack(recipe.byproduct):get_short_description()
                return S("@1 items + @2 L Water → @3 L Ethanol",recipe.input_count,recipe.fluid_input.amount,
                    recipe.fluid_output.amount) .. (byproduct and " + " .. byproduct or "")
            end,
            controls=function(view)
                return {view.enabled and {"disable", S("Disable")} or {"enable", S("Enable")}}
            end,
            action=function(pos, fields)
                if not mb.is_operational(pos) then return true end
                if fields.cancel then adapter.cancel(pos)
                elseif fields.enable or fields.disable then adapter.enable(pos,fields.enable ~= nil) end
            end,
        })
    end,
})
l.fermenter = machine
