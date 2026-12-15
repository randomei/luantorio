local S = core.get_translator("luantorio")
local machine, fluid, mb = luantorio.machine_ui, luantorio.fluids, luantorio.multiblock
local escape = core.formspec_escape

local status = {
    ready = S("Ready"), waiting = S("Waiting for input"), invalid_input = S("Incompatible input"),
    disabled = S("Disabled"), no_energy = S("No Power"), no_water = S("Not enough Water"),
    ethanol_full = S("Ethanol Tank Full"), residue_full = S("Output Full"),
    incompatible_output = S("Incompatible output"), incompatible_work = S("Incompatible work"),
    recovery_required = S("Recovery required"), waiting_fluid = S("Waiting for compatible fluid"),
    blocked_fluid = S("Fluid buffer blocked"),
}

return function(spec)
    return machine.register({
        title=spec.title, form_prefix=spec.id .. "_ui_", recipes={},
        view=spec.view, can_use=spec.can_use, identity=spec.identity,
        render=function(pos, view)
            local location = ("nodemeta:%d,%d,%d"):format(pos.x,pos.y,pos.z)
            local recipe = view.recipe
            local required = recipe and recipe.energy or 0
            local parts = {
                "formspec_version[8]size[12.2,11.8]box[0.35,0.87;7,4.14;#252622EA]",
                "box[7.55,0.87;4.3,4.14;#19242AE8]",
                machine.label(.48,.46,spec.title),
                machine.label(7.7,.46,status[view.status] or view.status or S("Idle")),
                machine.label(.65,1.27,S("Input")), machine.label(5.76,1.27,S("Output")),
                ("list[%s;src;.65,1.55;1,1;]list[%s;%s;5.76,1.55;1,1;]")
                    :format(location,location,spec.output),
                machine.label(2.03,1.35,S("@1 / @2 FE",view.work,required)),
                machine.bar(2.03,1.82,3.35,required > 0 and math.floor(100*view.work/required) or 0),
                machine.label(.65,2.88,S("Buffer @1 / @2 FE",view.energy,view.capacity)),
                machine.label(4.04,2.88,S("Rate @1 / @2 FE/s",view.recent or 0,40)),
                ("listring[%s;src]listring[current_player;main]listring[%s;%s]listring[current_player;main]")
                    :format(location,location,spec.output),
                "list[current_player;main;1.22,6.53;8,4;]",
            }
            if recipe then
                parts[#parts+1] = machine.label(.65,3.43,recipe.label)
                if spec.details then parts[#parts+1] = machine.label(.65,3.98,spec.details(recipe)) end
            end
            if view.mode then
                local mode = view.mode == "fill" and S("Filling mode") or S("Draining mode")
                parts[#parts+1] = machine.label(.65,4.52,mode)
            end
            for i, id in ipairs(spec.tanks) do
                local tank = fluid.get_tank(pos,id)
                local x = 7.72 + (i-1)*2.03
                local info = tank and fluid.get_fluid(tank.fluid_id or tank.filter)
                parts[#parts+1] = machine.label(x,1.23,info and info.description or S("Empty"))
                if tank then
                    fluid.ui.gauge(parts,x+.25,1.54,1.15,2.5,tank)
                    parts[#parts+1] = machine.label(x,4.51,S("@1 / @2 L",tank.amount,tank.capacity))
                end
            end
            local controls = spec.controls(view)
            controls[#controls+1] = {"cancel", S("Cancel Progress")}
            controls[#controls+1] = {"maintenance", S("Fluid maintenance")}
            for i, item in ipairs(controls) do
                parts[#parts+1] = ("button[%.2f,5.25;%.2f,.65;%s;%s]")
                    :format(.4+(i-1)*3.65,3.5,item[1],escape(item[2]))
            end
            return table.concat(parts)
        end,
        action=function(pos, player, fields)
            if fields.maintenance then fluid.ui.open(pos,player,spec.multiblock); return true end
            return spec.action(pos, fields)
        end,
    })
end
