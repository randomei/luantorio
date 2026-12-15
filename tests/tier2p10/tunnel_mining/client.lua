local drills = luantorio.drills
local templates = {
    horizontal = {x=8, mode="tunnel_horizontal", step=0, bottom=-1},
    up = {x=16, mode="tunnel_up", step=1, bottom=0},
    down = {x=24, mode="tunnel_down", step=-1, bottom=-2},
}
local sessions = {}
local base_y = 1000
local function signal(text) core.log("action", "TUNNEL CLIENT " .. text) end
local function p(x,y,z) return vector.new(x,y,z) end
local function set(x,y,z,name) core.set_node(p(x,y,z),{name=name}) end
local function look(player,target)
    local eye=vector.offset(player:get_pos(),0,player:get_properties().eye_height,0)
    local dir=vector.direction(eye,target)
    player:set_look_horizontal(core.dir_to_yaw(dir))
    player:set_look_vertical(-math.asin(dir.y))
end
local function give(player,mode)
    local state=drills.new_state(false)
    state.mode,state.biofuel,state.auto_refuel=mode,4000,true
    player:get_inventory():set_stack("main",1,assert(drills.write(ItemStack("luantorio:drill_t2"),state)))
end
local function target(s,i) return p(s.x,base_y+s.step*(i-1),i+1) end
local function floor(s,i) return base_y+s.step*(i-1)+s.bottom-1 end
local function aim(player,s)
    local pos=target(s,s.next)
    look(player,vector.offset(pos,.18,0,0))
end
local function build(s)
    for z=-4,7 do
        local cut=z-1
        local floor_y=floor(s,math.max(0,cut))
        for x=s.x-1,s.x+3 do
            for y=base_y-7,base_y+8 do
                local opening=x>=s.x and x<=s.x+1 and y>floor_y and y<=floor_y+3
                set(x,y,z,opening and z<=1 and "air" or "default:stone")
            end
        end
    end
    for z=-3,1 do
        local floor_y=floor(s,0)
        set(s.x-1,floor_y+2,z,"air")
        set(s.x-1,floor_y+2,z,"default:torch")
    end
    for i=1,4 do
        local z=i+1
        local floor_y=floor(s,i)
        set(s.x+2,floor_y+2,z,"default:torch")
    end
end
local function hud_preview(player)
    for _, elem in pairs(player:hud_get_all()) do
        if elem.name=="Luantorio tunnel preview" then return elem end
    end
end
core.register_on_joinplayer(function(player)
    core.set_player_privs(player:get_player_name(),{interact=true,shout=true})
    core.emerge_area(p(-8,980,-12),p(39,1021,18),function(_,_,left)
        if left~=0 then return end
        core.after(.25,function()
            player:set_pos(p(4,1001,0))
            signal("ready")
        end)
    end)
end)
core.register_on_dignode(function(pos,_,player)
    local s=sessions[player:get_player_name()]
    if not s or not vector.equals(pos,target(s,s.next)) then return end
    local i=s.next
    core.after(0,function()
        local y0=floor(s,i)+1
        for y=y0,y0+2 do
            for x=s.x,s.x+1 do assert(core.get_node(p(x,y,i+1)).name=="air") end
        end
        assert(core.get_node(p(s.x,y0-1,i+1)).name=="default:stone")
        assert(core.get_node(p(s.x,y0+3,i+1)).name=="default:stone")
        assert(drills.read(player:get_wielded_item()).biofuel==4000-60*i)
        signal("cut "..s.id.." "..i)
    end)
end)
core.register_chatcommand("tunnel_fixture", {
    func=function(name,param)
        local player=core.get_player_by_name(name)
        local s=sessions[name]
        if templates[param] then
            s=table.copy(templates[param])
            s.id,s.next=param,1
            sessions[name]=s
            build(s)
            give(player,s.mode)
            player:set_pos(p(s.x+.17,floor(s,0)+.5,.75))
            player:add_velocity(vector.multiply(player:get_velocity(),-1))
            core.after(.4,function() aim(player,s) end)
            core.after(.95,function()
                local preview=assert(hud_preview(player),"missing cross-section HUD")
                assert(preview.text:find("preview_clear",1,true))
                local stack=player:get_wielded_item()
                local state,tool=drills.read(stack)
                local plan=assert(drills.tunnel_preview(player,stack,state,tool))
                assert(vector.equals(plan.cells[1].pos,target(s,1)),("Looked at %s from %s with %s"):format(
                    core.pos_to_string(plan.cells[1].pos),core.pos_to_string(player:get_pos()),
                    core.pos_to_string(player:get_look_dir())))
                signal("aim "..s.id.." 1")
            end)
        elseif param=="next" then
            local foot=player:get_pos()
            assert(foot.z>=s.next+0.65 and math.abs(foot.y-(floor(s,s.next)+.5))<.25,
                ("Failed traversal %s %d: %s expected y=%.1f"):format(s.id,s.next,core.pos_to_string(foot),floor(s,s.next)+.5))
            signal("walk "..s.id.." "..s.next)
            s.next=s.next+1
            if s.next<=3 then
                aim(player,s)
                core.after(.45,function() signal("aim "..s.id.." "..s.next) end)
            else
                player:set_pos(p(s.x+.45,floor(s,0)+.5,-1.7))
                look(player,p(s.x+.48,base_y+1,2.4))
                core.after(.7,function() signal("photo "..s.id) end)
            end
        elseif param=="maintenance" then
            give(player,"1x3")
            drills.show_maintenance(player)
            signal("maintenance")
            local function selected()
                local state=drills.read(player:get_wielded_item())
                if state.mode=="tunnel_up" then signal("selected")
                else core.after(.1,selected) end
            end
            core.after(.1,selected)
        elseif param=="cleanup" then
            player:set_look_vertical(-math.pi/2)
            core.after(.6,function()
                assert(not hud_preview(player),"preview remained on the ceiling")
                signal("invalid aim cleanup")
            end)
        elseif param=="unwield" then
            local inv=player:get_inventory()
            inv:set_stack("main",1,"default:stick")
            core.after(.6,function()
                assert(not hud_preview(player),"stale preview")
                signal("cleanup")
            end)
        end
        return true
    end,
})
