local S = core.get_translator("luantorio")
local mb, loading, mining, regions = luantorio.multiblock, luantorio.maploading, luantorio.mining, luantorio.quarry_regions
local quarry = {}
luantorio.quarry = quarry
local storage = core.get_mod_storage()
local controller = "luantorio:quarry_controller"
local capacity = 16000
local jobs, order, rotation = {}, {}, 1

local function decode(value)
    if value ~= "" then return core.parse_json(value) end
end

local function save_jobs()
    local saved = {}
    for uid, job in pairs(jobs) do
        saved[uid] = {pos=job.pos,id=job.id,generation=job.generation}
    end
    storage:set_string("quarry_discovery_v1",core.write_json(saved))
end

local function add(uid, pos, id, generation)
    local job = {uid = uid, pos = vector.copy(pos), id = id, generation = generation,
        lease = uid .. ":" .. id .. ":" .. generation}
    jobs[uid] = job
    order[#order+1] = uid
    return job
end

for uid, record in pairs(decode(storage:get_string("quarry_discovery_v1")) or {}) do
    if #order < 256 and type(record)=="table" and loading.valid_position(record.pos)
            and type(uid)=="string" and type(record.id)=="string" and type(record.generation)=="number" then
        add(uid,record.pos,record.id,record.generation)
    end
end

local function forget(uid)
    local job=jobs[uid]
    if not job then return end
    loading.release_all(job.lease)
    jobs[uid]=nil
    local i=table.indexof(order,uid)
    if i~=-1 then table.remove(order,i) end
    save_jobs()
end

local function clear_work(meta)
    meta:set_int("work_progress",0)
    meta:set_string("quarry_plan","")
end

local function status(meta, code)
    if meta:get_string("quarry_status") ~= code then meta:set_string("quarry_status",code) end
end

local function stop_effects(pos)
    mb.set_active(pos,false)
    if quarry.visuals then quarry.visuals.stop(pos) end
end

local function pause(pos, code, clear)
    local meta=core.get_meta(pos)
    meta:set_int("quarry_running",0)
    meta:set_int("quarry_rate",0)
    if clear then clear_work(meta) end
    status(meta,code)
    forget(meta:get_string("mb_uid"))
    core.get_node_timer(pos):stop()
    stop_effects(pos)
end

local function owns(pos, player)
    local instance=mb.get_instance(pos)
    return instance and instance.definition=="mv_quarry" and vector.equals(instance.pos,pos)
        and mb.can_access(pos,player) and instance.owner~=""
        and instance.owner==player:get_player_name() and core.check_player_privs(instance.owner,"interact")
end
quarry.owns=owns

function quarry.region(pos)
    return decode(core.get_meta(pos):get_string("quarry_region"))
end

local function reset(meta)
    meta:set_int("quarry_cursor",0)
    meta:set_int("quarry_mined",0)
    meta:set_int("quarry_skipped",0)
    clear_work(meta)
end

function quarry.configure(pos,player,markers,depth)
    local meta=core.get_meta(pos)
    if not owns(pos,player) or not mb.is_operational(pos) or meta:get_int("quarry_running")~=0
            or meta:get_string("quarry_journal")~="" or meta:get_int("quarry_work_recovery")==1 then
        return false,"owner_denied"
    end
    local instance,uid=mb.get_instance(pos),meta:get_string("mb_uid")
    local region,reason=regions.plan(pos,instance.rotation,depth,markers,instance.owner,uid)
    if not region then return false,reason end
    regions.commit(uid,region)
    meta:set_string("quarry_owner",instance.owner)
    meta:set_string("quarry_region",core.write_json(region))
    reset(meta)
    status(meta,"paused")
    return true
end

function quarry.pause(pos,player)
    if not owns(pos,player) then return false,"owner_denied" end
    pause(pos,"paused")
    return true
end

function quarry.release(pos,player)
    if not owns(pos,player) then return false,"owner_denied" end
    pause(pos,"no_region",true)
    local meta=core.get_meta(pos)
    regions.release(meta:get_string("mb_uid"))
    meta:set_string("quarry_region","")
    reset(meta)
    return true
end

function quarry.recover(pos,player)
    if not owns(pos,player) then return false,"owner_denied" end
    local meta=core.get_meta(pos)
    if meta:get_string("quarry_journal")=="" and meta:get_int("quarry_work_recovery")==0 then
        return false,"no_recovery"
    end
    -- Resolve ambiguity by abandoning this pass. Reconfiguration or rescan
    -- is explicit and rechecks the present terrain rather than replaying a drop.
    pause(pos,"recovery_acknowledged",true)
    meta:set_string("quarry_journal","")
    meta:set_int("quarry_work_recovery",0)
    local region=quarry.region(pos)
    if region then meta:set_int("quarry_cursor",region.width*region.length*region.depth) end
    return true
end

function quarry.start(pos,player,rescan)
    local meta=core.get_meta(pos)
    if not owns(pos,player) or not mb.is_operational(pos) then return false,"owner_denied" end
    if meta:get_string("quarry_journal")~="" or meta:get_int("quarry_work_recovery")==1 then
        return false,"recovery_required"
    end
    local uid,instance=meta:get_string("mb_uid"),mb.get_instance(pos)
    local region=quarry.region(pos)
    if not region or not regions.matches(uid,region) then return false,"no_region" end
    if rescan then
        if meta:get_int("quarry_running")~=0 then return false,"pause_first" end
    elseif meta:get_int("quarry_cursor")>=region.width*region.length*region.depth then return false,"completed" end
    local valid,reason=regions.check_markers(uid,region,instance.owner)
    if not valid then return false,reason end
    if not jobs[uid] then
        if #order>=256 then return false,"reservation_limit" end
        add(uid,pos,instance.id,instance.generation)
    end
    if rescan then reset(meta) end
    meta:set_int("quarry_running",1)
    status(meta,"pending")
    save_jobs()
    return true
end

function quarry.marker_removed(pos)
    local uid, origin=regions.marker_controller(pos)
    if not uid then return end
    local node=core.get_node_or_nil(origin)
    if node and mb.base_node(node.name)==controller and core.get_meta(origin):get_string("mb_uid")==uid then
        pause(origin,"invalid_marker",true)
    else
        forget(uid)
    end
end

local function stationary(job)
    if job.stationary then return job.stationary end
    local result,seen={},{}
    for _, member in ipairs(mb.get_members(job.pos)) do
        local key=loading.block(member.pos)
        if not seen[key] then result[#result+1]=member.pos; seen[key]=true end
    end
    if #result==0 or #result>8 then return end
    job.stationary=result
    return result
end

local function request(job,pos,ahead)
    local members=stationary(job)
    if not members then return "invalid_structure" end
    local desired={unpack(members)}
    if pos then desired[#desired+1]=pos end
    job.excavation=pos and loading.block(pos)
    return loading.request(job.lease,desired,ahead and loading.valid_position(ahead) and ahead or nil)
end

local function next_position(region,cursor,job)
    local area=region.width*region.length
    if cursor>=area*region.depth then return end
    local layer=math.floor(cursor/area)
    if job.layer~=layer then
        job.layer=layer
        job.points=regions.layer(region,layer)
    end
    return job.points[cursor%area+1]
end

local function following_block(region,cursor,job,key)
    local area=region.width*region.length
    for i=cursor+1,math.min(cursor+area,area*region.depth-1) do
        local layer=math.floor(i/area)
        local points=layer==job.layer and job.points or job.next_points
        if not points or (layer~=job.layer and job.next_layer~=layer) then
            points=regions.layer(region,layer)
            job.next_points,job.next_layer=points,layer
        end
        local next_pos=points[i%area+1]
        if loading.block(next_pos)~=key then return next_pos end
    end
end

local function view_output(inv, drops)
    local before, after = inv:get_list("dst"), {}
    if not before or #before ~= 16 then return end
    for i, stack in ipairs(before) do after[i]=ItemStack(stack) end
    for _, item in ipairs(drops) do
        local stack=ItemStack(item)
        for i=1,16 do
            if not after[i]:is_empty() then stack=after[i]:add_item(stack) end
            if stack:is_empty() then break end
        end
        for i=1,16 do
            if stack:is_empty() then break end
            if after[i]:is_empty() then
                local offered=math.min(stack:get_count(),stack:get_stack_max())
                after[i]=stack:take_item(offered)
            end
        end
        if not stack:is_empty() then return end
    end
    return after,before
end

local function still_bound(job)
    local pos=job.pos
    local instance=mb.get_instance(pos)
    local meta=core.get_meta(pos)
    return instance and instance.id==job.id and instance.generation==job.generation and instance.state=="formed"
        and meta:get_string("mb_uid")==job.uid and meta:get_int("quarry_running")==1
end

local function excavate(job,meta,region,plan,context,output,before,stored,spend,cursor)
    if not still_bound(job) or not mb.is_operational(job.pos) then return false,"invalid_structure" end
    if not regions.matches(job.uid,region) then return false,"no_region" end
    local valid,code,missing=regions.check_markers(job.uid,region,context.owner)
    if not valid then return false,code,missing end
    local journal=core.write_json({cursor=cursor,target=plan.pos,node=plan.name})
    meta:set_string("quarry_journal",journal)
    assert(meta:get_string("quarry_journal")==journal,"Quarry interruption record write failed")
    local dug,reason,unavailable=mining.execute(plan,context)
    if not dug then
        if reason~="uncertain_removal" then meta:set_string("quarry_journal","") end
        return false,reason,unavailable
    end
    if not still_bound(job) then error("Quarry identity changed during excavation") end
    local inv=meta:get_inventory()
    assert(meta:get_int("energy")==stored and meta:get_int("quarry_cursor")==cursor,
        "Quarry accounting changed during excavation")
    for i, stack in ipairs(before) do
        assert(inv:get_stack("dst",i):equals(stack),"Quarry output changed during excavation")
    end
    inv:set_list("dst",output)
    for i,stack in ipairs(output) do assert(inv:get_stack("dst",i):equals(stack),"Quarry output write failed") end
    local energy=stored-spend
    assert(energy>=0,"Quarry FE balance changed during excavation")
    meta:set_int("energy",energy)
    meta:set_int("quarry_cursor",cursor+1)
    local mined=meta:get_int("quarry_mined")+1
    meta:set_int("quarry_mined",mined)
    assert(meta:get_int("energy")==energy and meta:get_int("quarry_cursor")==cursor+1
        and meta:get_int("quarry_mined")==mined,"Quarry accounting write failed")
    clear_work(meta)
    meta:set_string("quarry_journal","")
    return true
end

local function wait(job,meta,code,missing)
    status(meta,code)
    job.retry_at=core.get_us_time()+5000000
    request(job,nil,missing)
end

local function run(pos)
    local meta=core.get_meta(pos)
    local uid=meta:get_string("mb_uid")
    local job=jobs[uid]
    if not job or not still_bound(job) then return false end
    if meta:get_string("quarry_journal")~="" or meta:get_int("quarry_work_recovery")==1 then
        pause(pos,"recovery_required")
        return false
    end
    if job.retry_at and core.get_us_time()<job.retry_at then
        meta:set_int("quarry_rate",0)
        return true
    end
    for _, p in ipairs(stationary(job) or {}) do
        if not loading.has_lease(job.lease,p) or not loading.is_ready(p) then status(meta,"pending"); return true end
    end
    local region,instance=quarry.region(pos),mb.get_instance(pos)
    if not region or not regions.matches(uid,region) or region.rotation~=instance.rotation then
        pause(pos,"no_region",true)
        return false
    end
    local allowed,reason= mining.authorized(pos,{owner=instance.owner})
    if not allowed then
        wait(job,meta,reason); stop_effects(pos); return true
    end
    local markers,missing
    markers,reason,missing=regions.check_markers(uid,region,instance.owner)
    if not markers then
        if reason=="invalid_marker" then pause(pos,reason,true); return false end
        wait(job,meta,reason,missing); stop_effects(pos); return true
    end

    local current=meta:get_int("quarry_cursor")
    local context={owner=instance.owner}
    local inv,remaining,spent=meta:get_inventory(),160,0
    local did_work, target
    for _=1,32 do
        target=next_position(region,current,job)
        if not target then pause(pos,"completed"); return false end
        local key=loading.block(target)
        if job.excavation~=key then
            request(job,target,following_block(region,current,job,key))
        end
        if not loading.has_lease(job.lease,target) or not loading.is_ready(target) then
            local lease_status=loading.get_statistics(job.lease).status
            status(meta,lease_status=="ready" and "waiting_activation" or lease_status or "pending")
            break
        end
        meta:set_string("quarry_target",core.pos_to_string(target))
        local node=core.get_node(target)
        meta:set_string("quarry_material",node.name)
        local previous=decode(meta:get_string("quarry_plan"))
        if previous and (previous.name~=node.name or previous.param2~=node.param2) then
            clear_work(meta); previous=nil
        end
        local plan, code, unavailable=mining.prepare(target,context,previous)
        if not plan then wait(job,meta,code,unavailable); break end
        if plan.skip then
            clear_work(meta)
            current=current+1
            meta:set_int("quarry_cursor",current)
            meta:set_int("quarry_skipped",meta:get_int("quarry_skipped")+1)
            status(meta,"scanning")
        else
            if code~="compatible" then
                clear_work(meta)
                meta:set_string("quarry_plan",core.write_json(plan))
            end
            if plan.error then wait(job,meta,plan.error); break end
            local output,before=view_output(inv,plan.drops or {})
            if not output then wait(job,meta,"output_blocked"); break end
            local work,stored=meta:get_int("work_progress"),meta:get_int("energy")
            if work<0 or work>=plan.energy or stored<0 or stored>capacity then
                pause(pos,"recovery_required"); return false
            end
            if stored==0 then wait(job,meta,"no_energy"); break end
            if remaining==0 then break end
            local debit=math.min(remaining,stored,plan.energy-work)
            if work+debit<plan.energy then
                luantorio.commit_inventory_batch({meta=meta,inv=inv},{},{
                    energy=stored-debit,work_progress=work+debit,
                },"quarry_work_recovery")
            else
                local dug, why, at=excavate(job,meta,region,plan,context,output,before,stored,debit,current)
                if not dug then
                    if meta:get_string("quarry_journal")~="" or meta:get_int("quarry_work_recovery")==1 then
        pause(pos,"recovery_required")
        return false
    end
                    wait(job,meta,why,at); break
                end
                current=current+1
            end
            remaining,spent,did_work=remaining-debit,spent+debit,true
            status(meta,"mining")
            if work+debit<plan.energy then break end
        end
    end
    meta:set_int("quarry_rate",spent)
    if current>=region.width*region.length*region.depth then pause(pos,"completed"); return false end
    local active=did_work and meta:get_string("quarry_status")=="mining"
    mb.set_active(pos,active==true)
    if quarry.visuals then quarry.visuals.update(pos,job,region,target,active) end
    return true
end

local function service()
    for _=1,math.min(8,#order) do
        if rotation>#order then rotation=1 end
        local uid=order[rotation]
        local job=jobs[uid]
        rotation=rotation+1
        if job then
            local pos=job.pos
            local node=core.get_node_or_nil(pos)
            local now=core.get_us_time()
            if (not node or node.name=="ignore") and now>=(job.probe_at or 0) and loading.discover(pos) then
                node=core.get_node_or_nil(pos)
                job.probe_at=now+5000000
            end
            if node and node.name~="ignore" then
                local meta,instance=core.get_meta(pos),mb.get_instance(pos)
                if mb.base_node(node.name)~=controller or meta:get_string("mb_uid")~=uid then
                    forget(uid); regions.release(uid)
                elseif meta:get_int("quarry_running")~=1 or not instance or instance.id~=job.id
                        or instance.generation~=job.generation or instance.state=="invalid" then
                    pause(pos,"invalid_structure")
                else
                    if not job.requested then
                        request(job)
                        job.requested=true
                    end
                    if loading.is_ready(pos) and mb.refresh(pos)=="formed" and not core.get_node_timer(pos):is_started() then
                        core.get_node_timer(pos):start(1)
                    end
                end
            end
        end
    end
end
loading.register_service(service)

core.register_lbm({
    name="luantorio:quarry_discover", nodenames={controller,controller.."_formed",controller.."_active"},
    run_at_every_load=true,
    action=function(pos)
        -- Discard the engine's restored timer phase. The manager schedules a
        -- fresh live second after identity and leases have been revalidated.
        core.get_node_timer(pos):stop()
        local meta,instance=core.get_meta(pos),mb.get_instance(pos)
        local uid=meta:get_string("mb_uid")
        if #order<256 and not jobs[uid] and meta:get_int("quarry_running")==1 and instance
                and (instance.state=="formed" or instance.state=="suspended") then
            add(uid,pos,instance.id,instance.generation)
            save_jobs()
        end
    end,
})

local function released(pos)
    pause(pos,"no_region",true)
    local meta=core.get_meta(pos)
    regions.release(meta:get_string("mb_uid"))
    meta:set_string("quarry_region","")
    reset(meta)
end

core.register_node(controller,{
    description=S("MV Gantry Quarry Controller"), groups={cracky=2}, paramtype2="facedir",
    tiles={"luantorio_industrial_casing.png","luantorio_industrial_casing.png","luantorio_reinforced_casing.png",
        "luantorio_reinforced_casing.png","luantorio_reinforced_casing.png","luantorio_mv_quarry_front.png"},
    on_construct=function(pos)
        local meta=core.get_meta(pos)
        meta:get_inventory():set_size("dst",16)
        status(meta,"no_region")
    end,
    on_timer=run, on_destruct=released,
    allow_metadata_inventory_take=function(pos,list,_,stack,player)
        return list=="dst" and quarry.ui.can_take(pos,player) and stack:get_count() or 0
    end,
})

local modpath=core.get_modpath("luantorio")
local geometry=dofile(modpath.."/mv_quarry_geometry.lua")
local function mesh(name,part,texture,light)
    core.register_node(name,{
        drawtype="mesh",mesh=part.mesh,tiles={texture},paramtype="light",paramtype2="facedir", light_source=light,
        collision_box={type="fixed",fixed=part.collision}, selection_box={type="fixed",fixed=part.selection},
    })
end
for _,part in ipairs(geometry) do
    mesh(part.formed_node,part,part.texture,0)
    if part.active_node then mesh(part.active_node,part,part.active_texture,5) end
end

mb.register_structure({
    id="mv_quarry",version=1,description=S("MV Gantry Quarry"),controller=controller,
    construction_hint=S("Place the four markers at controller height, one node outside the excavation corners.")
        .."\n"..S("The nearest markers are one row in front. Center the 3–9 node wide pit on the controller."),
    layers={{"SSSSS","SSSSS","SSSSS"},{"RRCRO","R...R","RRERR"},{"R...R","R...R","RRRRR"}},
    symbols={
        S={node="luantorio:industrial_casing",role="casing"},
        R={node="luantorio:reinforced_casing",role="casing"},
        O={node="luantorio:item_output_port",role="item_output",port_id="output",face="right",inventory="dst"},
        E={node="luantorio:energy_port_mv",role="energy_input",port_id="power",face="back",tier=2},
    },
    formed_variants=geometry.formed_variants, energy={capacity=capacity,max_input=320,max_output=0}, clock="game",
    callbacks={
        open_ui=function(pos,player) quarry.ui.open(pos,player) end,
        on_invalidate=function(pos) pause(pos,"invalid_structure") end,
        on_unform=released,
        on_suspend=function(pos)
            local job=jobs[core.get_meta(pos):get_string("mb_uid")]
            if job then loading.release_all(job.lease); job.requested,job.excavation=nil,nil end
            stop_effects(pos)
        end,
        describe_resources=function(pos) return {S("Excavated nodes: @1",core.get_meta(pos):get_int("quarry_mined"))} end,
        cancel_work=function(pos) clear_work(core.get_meta(pos)) end,
        can_dismantle=function(pos)
            local meta=core.get_meta(pos)
            return meta:get_string("quarry_journal")=="" and meta:get_int("quarry_work_recovery")==0
        end,
        recover_resources=function(pos,_,confirmed)
            local meta=core.get_meta(pos)
            local stored=meta:get_int("energy")
            if stored>0 and stored==confirmed then
                meta:set_int("energy",0)
                return S("Discharged @1 FE.",stored)
            end
        end,
    },
})

core.register_craftitem("luantorio:industrial_drill_bit",{
    description=S("Industrial Drill Bit"),inventory_image="luantorio_industrial_drill_bit.png",
})
luantorio.recipes.register_assembling({
    id="industrial_drill_bit",label=S("Industrial Drill Bit"),
    input_a={items={"luantorio:molybdenum_steel_shaft"},count=1},
    input_b={items={"luantorio:carbide_cutting_insert"},count=4},output="luantorio:industrial_drill_bit",energy=1920,
})
core.register_craft({output=controller,recipe={
    {"luantorio:molybdenum_steel_plate","luantorio:industrial_drill_bit","luantorio:molybdenum_steel_plate"},
    {"luantorio:heavy_duty_bearing","luantorio:reinforced_casing","luantorio:gearbox"},
    {"luantorio:servo_motor","luantorio:basic_control_circuit","luantorio:servo_motor"},
}})
