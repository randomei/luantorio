local quarry,regions=luantorio.quarry,luantorio.quarry_regions
local visuals, sets={}, {}
quarry.visuals=visuals

local kinds={
    {mesh="luantorio_quarry_frame.obj", texture="luantorio_quarry_steel.png"},
    {texture="luantorio_quarry_carriage.png"},
    {texture="luantorio_quarry_carriage.png"},
    {texture="luantorio_quarry_steel.png"},
    {mesh="luantorio_quarry_bit.obj", texture="luantorio_quarry_bit.png"},
}
local name="luantorio:quarry_visual"
core.register_entity(name,{
    initial_properties={physical=false,pointable=false,collide_with_objects=false,static_save=false,
        visual="cube",textures={"luantorio_quarry_steel.png"},visual_size={x=1,y=1,z=1}},
    on_activate=function(self)
        self.object:set_armor_groups({immortal=1})
        self.angle=0
    end,
    on_step=function(self,step)
        local state=self.key and sets[self.key]
        if not state or state.token~=self.token or state.objects[self.index]~=self.object then
            self.object:remove()
            return
        end
        if self.index==5 and state.running then
            self.angle=(self.angle+step*8)% (2*math.pi)
            self.object:set_yaw(self.angle)
        end
    end,
})

function visuals.stop(pos)
    local key=core.hash_node_position(pos)
    local state=sets[key]
    if not state then return end
    sets[key]=nil
    for _,object in pairs(state.objects) do if object:is_valid() then object:remove() end end
    if state.sound then core.sound_stop(state.sound) end
end

function visuals.update(pos,job,region,target,running)
    if not running or not target then return visuals.stop(pos) end
    local observed=false
    local min,max=vector.offset(pos,-32,-32,-32),vector.offset(pos,32,32,32)
    local examined=0
    for object in core.objects_in_area(min,max) do
        if object:is_player() and vector.distance(object:get_pos(),pos)<=32 then observed=true;break end
        examined=examined+1
        if examined>=64 then break end
    end
    if not observed then return visuals.stop(pos) end
    local key=core.hash_node_position(pos)
    local state=sets[key]
    if state and state.token~=job.lease then visuals.stop(pos);state=nil end
    if not state then
        state={objects={},scales={},token=job.lease}
        state.sound=core.sound_play("luantorio_sawmill_work",{pos=pos,gain=.16,loop=true,max_hear_distance=20})
        sets[key]=state
    end
    state.running=true
    local local_target=luantorio.multiblock.rotate_offset(vector.subtract(target,pos),(4-region.rotation)%4)
    local angle=core.dir_to_yaw(luantorio.multiblock.rotate_face("back",region.rotation))
    local center=(region.xmin+region.xmax)/2
    local zcenter=(region.zmin-2)/2
    local bridge_y=2.40
    local depth=math.max(.25,bridge_y-local_target.y-.34)
    local function entity(i,where,scale,yaw)
        local object=state.objects[i]
        if not object or not object:is_valid() then
            if not core.get_node_or_nil(vector.round(where)) then return end
            object=core.add_entity(where,name)
            if not object then return end
            state.objects[i]=object
            state.scales[i]=nil
            local lua=object:get_luaentity()
            lua.key,lua.token,lua.index=key,state.token,i
            local model=kinds[i]
            local texture=model.texture
            local textures=model.mesh and {texture} or {texture,texture,texture,texture,texture,texture}
            object:set_properties({visual=model.mesh and "mesh" or "cube",mesh=model.mesh,textures=textures})
        end
        if not state.scales[i] or not vector.equals(state.scales[i],scale) then
            object:set_properties({visual_size=scale})
            state.scales[i]=scale
        end
        if i~=5 then object:set_yaw(yaw) end
        object:move_to(where,true)
    end
    entity(1,regions.position(region,center,1.22,zcenter),{x=region.width+1,y=2.48,z=region.length+1},angle)
    entity(2,regions.position(region,center,bridge_y,local_target.z),{x=region.width+1.12,y=.29,z=.4},angle)
    entity(3,regions.position(region,local_target.x,bridge_y+.08,local_target.z),{x=.76,y=.45,z=.65},angle)
    entity(4,regions.position(region,local_target.x,bridge_y-depth/2,local_target.z),{x=.16,y=depth,z=.16},angle)
    entity(5,regions.position(region,local_target.x,local_target.y+.45,local_target.z),{x=.75,y=.75,z=.75},0)
    core.add_particle({pos=vector.offset(target,0,.51,0),velocity=vector.new(0,.35,0),
        expirationtime=.4,size=2,texture="luantorio_sawmill_dust.png"})
end

core.register_on_shutdown(function()
    for key in pairs(sets) do visuals.stop(core.get_position_from_hash(key)) end
end)
