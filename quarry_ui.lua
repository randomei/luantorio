local quarry, regions, mb, loading = luantorio.quarry, luantorio.quarry_regions, luantorio.multiblock, luantorio.maploading
local machine = luantorio.machine_ui
local S = core.get_translator("luantorio")
local sessions, serial = {}, 0
local marker = "luantorio:quarry_marker"
local store=core.get_mod_storage()
local ui={}
quarry.ui=ui

local reasons={
    no_region=S("Link four markers to configure an area"), mining=S("Mining"), scanning=S("Scanning"),
    paused=S("Paused"), completed=S("Pass completed"), pending=S("Waiting for mapblocks"),
    ready=S("Ready"), waiting_activation=S("Waiting for activation"), not_generated=S("Generated terrain unavailable"),
    map_unavailable=S("Waiting for existing map data"), limit_reached=S("Mapblock limit reached"),
    engine_refused=S("Engine refused mapblock activation"), invalid_marker=S("Invalid or changed marker"),
    invalid_rectangle=S("Markers do not form the required rectangle"), invalid_depth=S("Enter a depth from 1 to 32"),
    invalid_structure=S("Structure changed or damaged"), overlap=S("Region overlaps an existing reservation or structure"),
    placed_geology=S("Player-placed geology"), claimed_target=S("Claimed target"),
    unsupported_node=S("Unsupported node"), protection_unverified=S("Protection cannot authorize autonomous work"),
    protected=S("Protected position"), owner_denied=S("Quarry owner authorization required"),
    unsafe_adapter=S("Unsafe excavation callback or metadata"), unsafe_drops=S("Unsupported mining products"),
    unsafe_neighbour=S("Adjacent attachment or pane"), unsafe_falling=S("Unsafe falling-node path"),
    output_blocked=S("Output blocked"), no_energy=S("Insufficient energy"), pause_first=S("Pause before changing the region"),
    recovery_required=S("Interrupted excavation needs inspection"), recovery_acknowledged=S("Interrupted pass abandoned"),
    reservation_limit=S("Too many configured Quarry regions"), target_changed=S("Target changed"),
    removal_failed=S("Node removal failed"), no_recovery=S("No interrupted excavation"),
}

local function token(pos,player)
    if not quarry.owns(pos,player) then return end
    local instance=mb.get_instance(pos)
    if not instance or instance.state~="formed" then return end
    return core.get_meta(pos):get_string("mb_uid")..":"..instance.id..":"..instance.generation
end

function ui.can_take(pos,player)
    local viewer=player and sessions[player:get_player_name()]
    return viewer and vector.equals(viewer.pos,pos) and token(pos,player)==viewer.token
end

local function bounds_effect(player,region)
    local name=player:get_player_name()
    local a,b=region.low,region.high
    core.chat_send_player(name,S("Quarry @1 × @2 × @3. Y @4 to @5.",region.width,region.length,region.depth,a.y,b.y))
    local function point(x,y,z)
        core.add_particle({pos=vector.new(x,y,z),velocity=vector.zero(),expirationtime=4,size=2.2,glow=8,
            texture="luantorio_quarry_boundary.png",playername=name})
    end
    for _,c in ipairs(regions.corners(region)) do point(c.x,c.y+.8,c.z) end
    for _,y in ipairs({b.y+.53,a.y-.45}) do
        for x=a.x-.5,b.x+.5 do point(x,y,a.z-.5);point(x,y,b.z+.5) end
        for z=a.z+.5,b.z-.5 do point(a.x-.5,y,z);point(b.x+.5,y,z) end
    end
end

local function render(player,viewer,reason)
    local pos=viewer.pos
    local meta=core.get_meta(pos)
    local region=quarry.region(pos)
    local instance=mb.get_instance(pos)
    local name=player:get_player_name()
    local uid=meta:get_string("mb_uid")
    local stats=loading.get_statistics(uid..":"..instance.id..":"..instance.generation)
    local esc=core.formspec_escape
    local location=("nodemeta:%d,%d,%d"):format(pos.x,pos.y,pos.z)
    local state=meta:get_string("quarry_status")
    if meta:get_string("quarry_journal")~="" or meta:get_int("quarry_work_recovery")==1 then state="recovery_required" end
    local total=region and region.width*region.length*region.depth or 0
    local done=math.min(total,meta:get_int("quarry_cursor"))
    local layer=region and math.min(region.depth,math.floor(done/(region.width*region.length))+1) or 0
    local plan=meta:get_string("quarry_plan")
    plan=plan~="" and core.parse_json(plan) or nil
    local parts={"formspec_version[8]size[14.15,15.10]",
        "box[.28,.82;13.55,3.8;#222B30F0]",
        machine.label(.35,.38,S("MV Gantry Quarry")),
        machine.label(8.9,.38,mb.describe(instance.state)),
        machine.label(.52,1.08,S("Owner: @1",instance.owner)),
        machine.label(.52,1.53,S("Request: @1",meta:get_int("quarry_running")==1 and S("Run") or S("Paused"))),
        machine.label(.52,2.0,reasons[state] or state),
        machine.label(.52,2.47,S("Markers selected: @1/4",viewer.linking and #viewer.markers or region and 4 or 0)),
        machine.label(.52,2.95,region and S("Area: @1 × @2 × @3",region.width,region.length,region.depth) or S("No configured area")),
        machine.label(.52,3.42,S("Layer: @1 · Processed: @2/@3",layer,done,total)),
        machine.label(.52,3.89,S("Mined: @1 · Skipped: @2",meta:get_int("quarry_mined"),meta:get_int("quarry_skipped"))),
        machine.label(7.10,1.08,S("Target: @1",meta:get_string("quarry_target"))),
        machine.label(7.10,1.53,machine.item_name(meta:get_string("quarry_material"))),
        machine.label(7.10,2.00,S("Work: @1 / @2 FE",meta:get_int("work_progress"),plan and plan.energy or 0)),
        machine.label(7.10,2.47,S("Recent work: @1 FE/s",meta:get_int("quarry_rate"))),
        machine.label(7.10,2.95,S("@1 / @2 FE",meta:get_int("energy"),16000)),
        machine.label(7.10,3.42,S("Active leases: @1/9",stats.held)),
        machine.label(7.10,3.89,S("Mapblocks: @1",reasons[stats.status] or stats.status or "—")),
        machine.label(.48,4.87,reasons[reason] or reason or (viewer.linking and S("Right-click each physical marker with the Factory Wrench.") or "")),
        "field[.48,5.85;1.4,.70;depth;"..esc(S("Depth"))..";"..viewer.depth.."]",
        ("list[%s;dst;3.85,7.77;8,2;]listring[%s;dst]listring[current_player;main]"):format(location,location),
        machine.label(3.85,7.47,S("Output")),machine.label(3.85,10.06,S("Player inventory")),
        "list[current_player;main;3.85,10.32;8,4;]",
    }
    local function button(x,y,w,field,label)
        parts[#parts+1]=("button[%.2f,%.2f;%.2f,.66;%s;%s]"):format(x,y,w,field,esc(label))
    end
    button(2.07,5.86,2.8,"link",S("Link Markers"))
    button(5.01,5.86,2.64,"configure",S("Configure Depth"))
    button(7.80,5.86,2.78,"boundary",S("Show Boundaries"))
    button(10.74,5.86,2.48,"start",S("Start"))
    button(.48,6.53,2.36,"pause",S("Pause"))
    button(2.99,6.53,2.80,"rescan",S("Rescan Area"))
    button(5.94,6.53,3.05,"release",S("Release Area"))
    button(9.14,6.53,2.78,"maintenance",S("Maintenance"))
    if viewer.confirm then button(.48,7.50,2.94,"confirm",S("Confirm")) end
    if state=="recovery_required" then button(.48,8.35,3.15,"recover",S("Abandon Pass")) end
    local form=table.concat(parts)
    if viewer.last~=form then
        viewer.last=form
        core.show_formspec(name,viewer.form,form)
    end
end

function ui.open(pos,player)
    local identity=token(pos,player)
    if not identity then return false end
    serial=serial+1
    local region=quarry.region(pos)
    local viewer={pos=vector.copy(pos),token=identity,form="luantorio:quarry_"..serial,
        depth=region and region.depth or 1,markers={}}
    sessions[player:get_player_name()]=viewer
    render(player,viewer)
    return true
end

function quarry.pick_marker(pos,player)
    local name=player:get_player_name()
    local viewer=sessions[name]
    if not viewer or not viewer.linking or viewer.token~=token(viewer.pos,player)
            or not player:get_pos() or vector.distance(player:get_pos(),pos)>8 then return false end
    local entry=regions.marker(pos)
    if not entry or entry.owner~=name or core.is_protected(pos,name) then
        core.chat_send_player(name,reasons.invalid_marker)
        return true
    end
    for _,other in ipairs(viewer.markers) do
        if vector.equals(pos,other.pos) then core.chat_send_player(name,reasons.invalid_marker); return true end
    end
    if #viewer.markers>=4 then return true end
    viewer.markers[#viewer.markers+1]=entry
    if #viewer.markers<4 then
        core.chat_send_player(name,S("Markers selected: @1/4",#viewer.markers))
    else
        local instance=mb.get_instance(viewer.pos)
        local uid=core.get_meta(viewer.pos):get_string("mb_uid")
        local region,reason=regions.plan(viewer.pos,instance.rotation,viewer.depth,viewer.markers,name,uid)
        viewer.linking=false
        serial=serial+1
        viewer.form="luantorio:quarry_"..serial
        viewer.confirm=region and "link" or nil
        local label=region and S("Confirm the @1 × @2 × @3 excavation area.",region.width,region.length,region.depth)
        viewer.last=nil
        render(player,viewer,label or reason)
    end
    return true
end

core.register_on_player_receive_fields(function(player,form,fields)
    local name=player:get_player_name()
    local viewer=sessions[name]
    if not viewer or form~=viewer.form then return end
    if viewer.token~=token(viewer.pos,player) then sessions[name]=nil;return true end
    if fields.quit then if not viewer.linking then sessions[name]=nil end; return true end
    local pos=viewer.pos
    local requested=tonumber(fields.depth)
    local ok,reason
    if fields.link or fields.configure then
        if not requested or requested%1~=0 or requested<1 or requested>32 then
            reason="invalid_depth"
        elseif core.get_meta(pos):get_int("quarry_running")~=0 then
            reason="pause_first"
        else
            viewer.depth=requested
            if fields.link then
                viewer.markers,viewer.linking,viewer.confirm={},true,nil
                core.close_formspec(name,form)
                core.chat_send_player(name,S("Right-click each physical marker with the Factory Wrench."))
                return true
            end
            viewer.confirm="depth"
        end
    elseif fields.pause then ok,reason=quarry.pause(pos,player)
    elseif fields.start then ok,reason=quarry.start(pos,player)
    elseif fields.boundary then local region=quarry.region(pos); if region then bounds_effect(player,region) end
    elseif fields.rescan or fields.release or fields.recover then
        viewer.confirm=fields.rescan and "rescan" or fields.release and "release" or "recover"
    elseif fields.confirm and viewer.confirm then
        local action=viewer.confirm
        viewer.confirm=nil
        if action=="rescan" then ok,reason=quarry.start(pos,player,true)
        elseif action=="release" then ok,reason=quarry.release(pos,player)
        elseif action=="recover" then ok,reason=quarry.recover(pos,player)
        else
            local region=quarry.region(pos)
            local markers=action=="link" and viewer.markers or region and region.markers
            if markers then ok,reason=quarry.configure(pos,player,markers,viewer.depth) else reason="no_region" end
        end
    elseif fields.maintenance then
        sessions[name]=nil
        mb.ui.open(pos,player,true)
        return true
    end
    if viewer.confirm and not reason then reason=S("Confirm to apply the selected change.") end
    render(player,viewer,reason)
    return true
end)

local ui_elapsed=0
loading.register_service(function()
    ui_elapsed=ui_elapsed+.25
    if ui_elapsed<1 then return end
    ui_elapsed=0
    for name,viewer in pairs(sessions) do
        local player=core.get_player_by_name(name)
        if not player or viewer.token~=token(viewer.pos,player) then
            sessions[name]=nil
            if player then core.close_formspec(name,viewer.form) end
        elseif not viewer.linking and not viewer.confirm then render(player,viewer) end
    end
end)

core.register_on_leaveplayer(function(player) sessions[player:get_player_name()]=nil end)

local marker_def={
    description=S("Quarry Marker"), drawtype="nodebox", paramtype="light", groups={cracky=2},
    tiles={"luantorio_quarry_marker.png"},
    node_box={type="fixed",fixed={{-.27,-.5,-.27,.27,-.34,.27},{-.07,-.34,-.07,.07,.29,.07},{-.15,.19,-.15,.15,.45,.15}}},
    on_construct=function(pos)
        local meta=core.get_meta(pos)
        local uid=store:get_int("quarry_marker_serial")+1
        store:set_int("quarry_marker_serial",uid)
        meta:set_string("marker_uid",tostring(uid))
        meta:set_string("infotext",S("Quarry Marker"))
    end,
    on_place=function(stack,player,pointed)
        if pointed.type=="node" and not regions.reserved_at(luantorio.logistics.placement_pos(pointed)) then
            return core.item_place(stack,player,pointed)
        end
        return stack
    end,
    after_place_node=function(pos,player)
        if core.is_player(player) then core.get_meta(pos):set_string("marker_owner",player:get_player_name()) end
    end,
    on_destruct=quarry.marker_removed,
}
core.register_node(marker,marker_def)
local bound_def=table.copy(marker_def)
bound_def.tiles={"luantorio_quarry_marker_bound.png"}
bound_def.groups.not_in_creative_inventory=1
bound_def.drop=marker
core.register_node(marker.."_bound",bound_def)
core.register_lbm({
    name="luantorio:quarry_marker_visual",nodenames={marker,marker.."_bound"},run_at_every_load=true,
    action=function(pos)
        local uid=regions.marker_controller(pos)
        local bound=uid and core.get_meta(pos):get_string("quarry_uid")==uid
        regions.marker_visual(pos,bound)
    end,
})
core.register_craft({output=marker.." 4",recipe={{"luantorio:iron_rod"},{"luantorio:copper_wire"},{"luantorio:iron_plate"}}})
