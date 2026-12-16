return function(api, env)
    local geometry, store, defs = env.geometry, env.store, env.definitions
    local riders, seats, visuals, recovery = {}, {}, {}, {}
    local S = core.get_translator("luantorio")
    local body_name = "luantorio:railway_projection"
    local mtg = rawget(_G, "player_api")
    core.register_entity(body_name, {
        initial_properties = {
            visual = "cube", textures = {"blank.png"}, physical = false, collide_with_objects = false,
            pointable = false, static_save = false, use_texture_alpha = true,
            visual_size = vector.new(1, 1, 1),
        },
        on_activate = function(self)
            self.object:set_armor_groups({immortal = 1})
        end,
        on_rightclick = function(self, player)
            if not self.vehicle then return end
            local vehicle, group = env.lookup(self.vehicle)
            if not vehicle or group.id ~= self.consist or group.generation ~= self.generation
                    or (visuals[group.id] or {})[vehicle.id] ~= self.object then return end
            if luantorio.minecarts and luantorio.minecarts.use_projection(player, vehicle.id, group.generation) then
                return
            end
            local callback = defs[vehicle.type].interaction
            if callback then callback(player, vehicle.id, group.generation) end
        end,
        on_punch = function(self, player)
            if self.vehicle and visuals[self.consist] and visuals[self.consist][self.vehicle] == self.object then
                api.push_vehicle(self.vehicle, {player = player, generation = self.generation})
            end
            return true
        end,
        on_deactivate = function(self)
            if self.vehicle then env.hide_cargo(self.vehicle, self.object) end
        end,
    })

    local function live(ref)
        return ref and ref:get_pos()
    end

    local function remove(ref)
        if live(ref) then ref:remove() end
    end

    local function key(vehicle, seat)
        return vehicle .. ":" .. seat
    end

    local function box_equal(a, b)
        if type(a) ~= "table" or type(b) ~= "table" then return false end
        for i = 1, 6 do
            if type(a[i]) ~= "number" or type(b[i]) ~= "number" or math.abs(a[i] - b[i]) > 1e-5 then return false end
        end
        return true
    end

    local function audited_mesh(player, props, seat)
        local size = props.visual_size
        local first, third, front = player:get_eye_offset()
        return props.visual == "mesh" and props.mesh == seat.mesh and size and
            size.x == 1 and size.y == 1 and size.z == 1 and next(player:get_bone_overrides()) == nil and
            vector.length(first) == 0 and vector.length(third) == 0 and (not front or vector.length(front) == 0)
    end

    local function seated(claim, player)
        if not player or not live(claim.parent) or player:get_hp() <= 0 then return false end
        local parent, bone, offset, rotation = player:get_attach()
        if parent ~= claim.parent or bone ~= "" or vector.distance(offset, claim.offset) > 1e-5
                or vector.distance(rotation, claim.rotation) > 1e-5 then
            return false
        end
        local parent_size = parent:get_properties().visual_size
        if parent_size.x ~= 1 or parent_size.y ~= 1 or parent_size.z ~= 1 or parent:get_attach() then return false end
        local props, frames = player:get_properties(), player:get_animation()
        return audited_mesh(player, props, claim.seat) and frames and frames.x == claim.seat.frame and
            frames.y == claim.seat.frame and box_equal(props.collisionbox, claim.seat.collisionbox) and
            math.abs(props.eye_height - claim.seat.eye_height) < 1e-5
    end

    local function restore_player(claim, player)
        local parent = player:get_attach()
        if parent and parent ~= claim.parent then return end
        if parent then player:set_detach() end
        if mtg.player_attached[claim.name] == true then mtg.player_attached[claim.name] = claim.old_attached end
        local props, frames = player:get_properties(), player:get_animation()
        local box_owned = box_equal(props.collisionbox, claim.seat.collisionbox)
        local eye_owned = math.abs(props.eye_height - claim.seat.eye_height) < 1e-5
        local anim = mtg.get_animation(player)
        if anim.animation == "sit" and frames and frames.x == claim.seat.frame and frames.y == claim.seat.frame then
            mtg.set_animation(player, claim.old_animation, claim.old_speed, claim.old_loop)
            -- The MTG animation API also sets these properties. Preserve
            -- any field the attachment no longer owns.
            player:set_properties({
                collisionbox = box_owned and claim.old_box or props.collisionbox,
                eye_height = eye_owned and claim.old_eye or props.eye_height,
            })
        else
            local change = {}
            if box_owned then change.collisionbox = claim.old_box end
            if eye_owned then change.eye_height = claim.old_eye end
            player:set_properties(change)
        end
    end

    local function release(claim, player)
        if player then restore_player(claim, player) end
        riders[claim.name], seats[claim.key] = nil, nil
    end

    local function occupants(g, omit)
        local result = {}
        for _, v in ipairs(g.vehicles) do
            local def = defs[v.type]
            for id in pairs(def and def.seats or {}) do
                local claim = seats[key(v.id, id)]
                if claim and claim ~= omit then
                    result[v.id] = result[v.id] or {}
                    result[v.id][id] = true
                end
            end
        end
        return result
    end

    local function live_claim(g, name, ticket)
        local claim = riders[name]
        return claim and seats[claim.key] == claim and claim.consist == g.id and
            g.generation == ticket.generation and g.route == ticket.route and g.revision == ticket.revision and
            claim.vehicle == ticket.vehicle and claim.seat.id == ticket.seat and seated(claim, core.get_player_by_name(name))
    end

    local function check(g)
        for name, ticket in pairs(store.tickets) do
            if ticket.consist == g.id and not ticket.local_only and not live_claim(g, name, ticket) then
                local claim, player = riders[name], core.get_player_by_name(name)
                local foreign = claim and player and player:get_attach() and player:get_attach() ~= claim.parent
                if foreign then
                    release(claim, nil)
                    recovery[name] = claim
                    ticket.local_only = true
                    env.commit()
                end
                return nil, claim and "attachment_lost" or "passenger_recovery"
            end
        end
        return occupants(g)
    end

    local function wagon(g, v, def, pose)
        local parts = visuals[g.id] or {}
        local parent = parts[v.id]
        if not live(parent) then
            for id in pairs(def.seats) do
                if seats[key(v.id, id)] then return nil end
            end
            if not core.compare_block_status(vector.round(pose.position), "active") then return nil end
            parent = core.add_entity(pose.position, body_name)
            if not parent then return nil end
            local geom = def.geometry
            local w, h, l = geom.body_width * .5, geom.body_height * .5, geom.body_length * .5
            parent:set_properties({
                visual = "mesh", mesh = def.visuals.mesh or "luantorio_railway_deck.obj",
                textures = {def.visuals.texture}, visual_size = vector.new(1, 1, 1),
                pointable = def.interaction ~= nil, selectionbox = {-w, -h, -l, w, h, l, rotate = true},
            })
            if def.interaction then
                local entity = parent:get_luaentity()
                entity.vehicle, entity.consist, entity.generation = v.id, g.id, g.generation
            end
            parts[v.id], visuals[g.id] = parent, parts
            env.show_cargo(v, parent)
        end
        parent:move_to(pose.position, true)
        parent:set_rotation(pose.rotation)
        return parent
    end

    function api.board(player, vehicle_id, seat_id, context)
        if not mtg then return nil, "passenger_model_unavailable" end
        local name = env.actor(context)
        if not name or context.player ~= player or player:get_hp() <= 0 then return nil, "access_denied" end
        local v, g = env.lookup(vehicle_id)
        if g and not g.route then return nil, "route_required" end
        if not v then return nil, "unknown_vehicle" end
        local route, reason = env.guard(g, context, true, true)
        if not route then return nil, reason end
        local def = defs[v.type]
        local seat = def.seats[seat_id]
        if not seat then return nil, "unknown_seat" end
        local seat_key = key(v.id, seat.id)
        if seats[seat_key] or riders[name] or player:get_attach() or mtg.player_attached[name] then
            return nil, "seat_claimed"
        end
        local ticket = store.tickets[name]
        if ticket and (ticket.local_only or ticket.consist ~= g.id or ticket.generation ~= g.generation or
                ticket.vehicle ~= v.id or ticket.seat ~= seat.id or ticket.route ~= g.route or
                ticket.revision ~= g.revision or math.abs(ticket.distance - g.distance) > .05) then
            return nil, "stale_ticket"
        end
        if not ticket then
            local n = 0
            for _ in pairs(store.tickets) do n = n + 1 end
            if n >= 256 then return nil, "passenger_limit" end
        end
        for other, pending in pairs(store.tickets) do
            if other ~= name and not pending.local_only and pending.vehicle == v.id and pending.seat == seat.id then
                return nil, "seat_claimed"
            end
        end
        local pose
        pose, reason = geometry.pose(route, g.distance + v.offset, def, v.orientation)
        if not pose then return nil, reason end
        local anchor = geometry.seat_pose(pose, seat)
        if vector.distance(player:get_pos(), anchor) > 3.2 or
                (ticket and vector.distance(player:get_pos(), ticket.anchor) > 3.2) or
                not env.authorized(vector.round(anchor), name, false) then return nil, "boarding_range" end
        if not core.compare_block_status(vector.round(anchor), "active") then return nil, "station_loading" end
        local props, anim = player:get_properties(), mtg.get_animation(player)
        if not anim.animation or not audited_mesh(player, props, seat) then return nil, "unaudited_player_model" end
        local assigned = occupants(g)
        assigned[v.id] = assigned[v.id] or {}
        assigned[v.id][seat.id] = true
        local ok
        ok, reason = env.verify_placement(g, route, assigned)
        if not ok then return nil, reason end
        local parent = wagon(g, v, def, pose)
        if not parent then return nil, "station_loading" end
        local offset = vector.multiply(seat.origin, 10)
        local rotation = vector.new(0, seat.yaw, 0)
        local claim = {name = name, key = seat_key, vehicle = v.id, consist = g.id, seat = seat, parent = parent,
            offset = offset, rotation = rotation,
            old_box = props.collisionbox, old_eye = props.eye_height, old_animation = anim.animation,
            old_speed = anim.animation_speed, old_loop = anim.animation_loop, old_attached = mtg.player_attached[name]}
        player:set_attach(parent, "", offset, rotation)
        if player:get_attach() ~= parent then return nil, "attachment_failed" end
        mtg.player_attached[name] = true
        mtg.set_animation(player, "sit")
        player:set_animation({x = seat.frame, y = seat.frame}, 1, 0, false)
        if not seated(claim, player) then release(claim, player); return nil, "unsupported_sit" end
        store.tickets[name] = {player = name, consist = g.id, generation = g.generation, route = g.route,
            revision = g.revision, vehicle = v.id, seat = seat.id, distance = g.distance, anchor = anchor,
            standing_box = props.collisionbox}
        ok, reason = env.commit()
        if not ok then store.tickets[name] = ticket; release(claim, player); return nil, reason end
        riders[name], seats[seat_key], recovery[name] = claim, claim, nil
        return true
    end

    local function exit_position(g, route, anchor, box, name, omitted, player)
        local base = vector.round(anchor)
        local candidates = {}
        for x = -2, 2 do
            for z = -2, 2 do
                for _, y in ipairs({0, -1, 1}) do
                    local pos = vector.offset(base, x, y - .5 - box[2], z)
                    local distance = vector.distance(pos, anchor)
                    if distance <= 3.1 then candidates[#candidates + 1] = {pos = pos, distance = distance} end
                end
            end
        end
        table.sort(candidates, function(a, b) return a.distance < b.distance end)
        local assigned = occupants(g, omitted)
        local read = env.reader(g, true)
        local budget = {remaining = geometry.default_budget}
        for _, candidate in ipairs(candidates) do
            local pos = candidate.pos
            local low = vector.offset(pos, box[1], box[2], box[3])
            local high = vector.offset(pos, box[4], box[5], box[6])
            local allowed = vector.distance(pos, player:get_pos()) <= 3.2
            for x = math.floor(low.x + .5), math.floor(high.x + .5) do
                for y = math.floor(low.y - .1 + .5), math.floor(high.y + .5) do
                    for z = math.floor(low.z + .5), math.floor(high.z + .5) do
                        allowed = allowed and env.authorized(vector.new(x, y, z), name, false)
                    end
                end
            end
            if allowed then
                for object in core.objects_in_area(vector.offset(low, -.5, -.8, -.5), vector.offset(high, .5, .5, .5)) do
                    local ent = object:get_luaentity()
                    if object ~= player and (object:is_player() or (ent and object:get_properties().physical)) then
                        allowed = false
                        break
                    end
                end
            end
            if allowed and geometry.verify_exit(pos, box, route, g.distance, g.vehicles, defs, read, assigned, budget)
                    and env.other_exit_clear(g, pos, box, budget) then
                return pos
            end
        end
    end

    function api.request_exit(player, context)
        local name = env.actor(context)
        if not name or context.player ~= player then return nil, "access_denied" end
        local ticket = store.tickets[name]
        if not ticket then return nil, "no_passenger_claim" end
        local g = store.groups[ticket.consist]
        if not ticket.local_only and (not g or not env.stationary(g)) then return nil, "stop_required" end
        local claim = riders[name] or recovery[name]
        local parent = player:get_attach()
        if parent and (not claim or parent ~= claim.parent) then return nil, "external_attachment" end
        local route = g and env.path(g)
        if not route or not defs[g.vehicles[1].type] then
            if not ticket.local_only then return nil, "passenger_recovery" end
            g = {id = ticket.consist, distance = 0, vehicles = {}}
        end
        local current_box = player:get_properties().collisionbox
        local box = current_box
        if claim and box_equal(current_box, claim.seat.collisionbox) then
            box = claim.old_box
        elseif not claim and ticket.standing_box and current_box[5] < ticket.standing_box[5] then
            box = ticket.standing_box
        end
        if type(box) ~= "table" or #box ~= 6 then return nil, "invalid_exit_box" end
        for _, n in ipairs(box) do
            if type(n) ~= "number" or n ~= n or math.abs(n) > 2 then return nil, "invalid_exit_box" end
        end
        if vector.distance(player:get_pos(), ticket.anchor) > 3.3 then return nil, "recovery_range" end
        local pos = exit_position(g, route, ticket.anchor, box, name, claim, player)
        if not pos then
            if store.groups[g.id] == g and env.stationary(g) then
                env.stopped(g, "recovery", "no_safe_exit")
                env.commit()
            end
            core.chat_send_player(name, S("No safe railway exit nearby. Clear a local platform and try again."))
            return nil, "no_safe_exit"
        end
        store.tickets[name] = nil
        local ok, reason = env.commit()
        if not ok then store.tickets[name] = ticket; return nil, reason end
        if claim then release(claim, player) end
        recovery[name] = nil
        player:set_pos(pos)
        return true
    end

    function api.set_rider_access(id, name, allow, context)
        local g = store.groups[id]
        local route, reason = env.guard(g, context, true)
        if not route then return nil, reason end
        if type(name) ~= "string" or #name > 32 or not name:match("^[%w_-]+$") or type(allow) ~= "boolean" then
            return nil, "invalid_player"
        end
        local access = g.rider_access or {}
        local entries = 0
        for _ in pairs(access) do entries = entries + 1 end
        if allow and not access[name] and entries >= 32 then return nil, "access_limit" end
        local previous = access[name]
        access[name], g.rider_access = allow or nil, access
        local ok
        ok, reason = env.commit()
        if not ok then access[name] = previous; return nil, reason end
        return true
    end

    function api.abandon_passenger(id, name, context)
        local g, ticket = store.groups[id], store.tickets[name]
        local route, reason = env.guard(g, context, true)
        if not route then return nil, reason end
        if not ticket or ticket.consist ~= id or core.get_player_by_name(name) or riders[name] then
            return nil, "passenger_present"
        end
        ticket.local_only = true
        local ok
        ok, reason = env.commit()
        if not ok then ticket.local_only = nil; return nil, reason end
        return true
    end

    local function project(ref, pos, rotation, size, texture)
        if not live(ref) then
            if not core.compare_block_status(vector.round(pos), "active") then return nil end
            ref = core.add_entity(pos, body_name)
            if not ref then return nil end
            local tiles = {texture, texture, texture, texture, texture, texture}
            ref:set_properties({visual_size = size, textures = tiles})
        end
        ref:move_to(pos, true)
        ref:set_rotation(rotation)
        return ref
    end

    local function clear_visuals(g)
        for _, ref in pairs(visuals[g.id] or {}) do remove(ref) end
        visuals[g.id] = nil
    end

    local function draw(g, players, poll)
        local route = env.path(g)
        local visible, parts = {}, visuals[g.id] or {}
        local prev
        for _, v in ipairs(g.vehicles) do
            local def = defs[v.type]
            local pose = geometry.pose(route, g.distance + v.offset, def, v.orientation)
            if not pose then clear_visuals(g); return end
            local show = false
            for _, p in ipairs(players) do
                local pos = p:get_pos()
                if pos and vector.distance(pos, pose.position) < 34 then show = true; break end
            end
            local held = false
            for id in pairs(def.seats) do
                if seats[key(v.id, id)] then held = true; break end
            end
            if show or held then
                local geom, texture = def.geometry, def.visuals.texture
                local id = v.id
                if def.visuals.mesh or next(def.seats) then
                    if parts[id] or poll or held then
                        visuals[g.id] = parts
                        parts[id] = wagon(g, v, def, pose)
                    end
                elseif parts[id] or poll then
                    local size = vector.new(geom.body_width, geom.body_height, geom.body_length)
                    parts[id] = project(parts[id], pose.position, pose.rotation, size, texture)
                end
                visible[id] = true
                if not def.visuals.integrated_wheels then
                    for index, axle in ipairs({pose.front_axle, pose.rear_axle}) do
                        local axle_id = id .. ":axle" .. index
                        local axle_pos = vector.offset(axle, 0, geom.wheel_offset_y, 0)
                        if parts[axle_id] or poll then
                            parts[axle_id] = project(parts[axle_id], axle_pos, pose.rotation,
                                vector.new(.66, .18, .14), texture)
                        end
                        visible[axle_id] = true
                    end
                end
                if prev then
                    local pivot = v.orientation == 1 and pose.rear_coupler or pose.front_coupler
                    local chord = vector.subtract(pivot, prev)
                    local link_id = id .. ":link"
                    local middle = vector.multiply(vector.add(pivot, prev), .5)
                    local rotation = vector.dir_to_rotation(vector.normalize(chord))
                    if parts[link_id] or poll then
                        parts[link_id] = project(parts[link_id], middle, rotation,
                            vector.new(.055, .055, vector.length(chord)), texture)
                        if parts[link_id] then
                            parts[link_id]:set_properties({visual_size = vector.new(.055, .055, vector.length(chord))})
                        end
                    end
                    visible[link_id] = true
                end
            end
            prev = v.orientation == 1 and pose.front_coupler or pose.rear_coupler
        end
        for id, ref in pairs(parts) do
            if not visible[id] then remove(ref); parts[id] = nil end
        end
        visuals[g.id] = next(parts) and parts or nil
    end

    local function update_claims()
        for name, claim in pairs(riders) do
            local ticket = store.tickets[name]
            local v, g = env.lookup(claim.vehicle)
            if not g or not ticket then
                local player = core.get_player_by_name(name)
                if player and player:get_attach() == claim.parent then player:set_detach() end
                release(claim, player)
            elseif live_claim(g, name, ticket) then
                if ticket.distance ~= g.distance then
                    local route = env.path(g)
                    local pose = geometry.pose(route, g.distance + v.offset, defs[v.type], v.orientation)
                    if pose then
                        local anchor = geometry.seat_pose(pose, claim.seat)
                        claim.parent:move_to(pose.position, true)
                        claim.parent:set_rotation(pose.rotation)
                        ticket.anchor, ticket.distance = anchor, g.distance
                    end
                end
            elseif g.state ~= "recovery" then
                env.stopped(g, "recovery", "attachment_lost")
                env.commit()
            end
        end
    end

    local visible_cursor = ""
    local function step(poll, quarantine)
        update_claims()
        local players = core.get_connected_players()
        if #players == 0 then
            for id in pairs(visuals) do clear_visuals({id = id}) end
            return
        end
        for id in pairs(visuals) do
            local g = store.groups[id]
            if g and not quarantine[id] then draw(g, players, false) else clear_visuals({id = id}) end
        end
        if not poll then return end
        local candidates = {}
        for id, g in pairs(store.groups) do
            if not quarantine[id] and env.path(g) then candidates[#candidates + 1] = id end
        end
        table.sort(candidates)
        if #candidates == 0 then return end
        local first = 1
        while first <= #candidates and candidates[first] <= visible_cursor do first = first + 1 end
        for i = 0, math.min(8, #candidates) - 1 do
            local id = candidates[(first + i - 1) % #candidates + 1]
            draw(store.groups[id], players, true)
            visible_cursor = id
        end
    end

    local function interrupted(player, death)
        local name = player:get_player_name()
        local claim = riders[name]
        local ticket = store.tickets[name]
        recovery[name] = nil
        if death then store.tickets[name] = nil end
        if claim then
            local g = store.groups[claim.consist]
            if g then env.stopped(g, "recovery", death and "passenger_death" or "passenger_recovery") end
            release(claim, death and player or nil)
        end
        if ticket and (death or claim) then env.commit() end
    end

    core.register_on_leaveplayer(function(player) interrupted(player, false) end)
    core.register_on_dieplayer(function(player) interrupted(player, true) end)
    core.register_on_respawnplayer(function(player) interrupted(player, true) end)

    return {
        check = check, occupants = occupants, clear_visuals = clear_visuals, step = step,
        get_projection = function(group, id)
            local ref = (visuals[group] or {})[id]
            if live(ref) then return ref end
        end,
        is_projection = function(entity) return entity.name == body_name end,
        entity_count = function()
            local total = 0
            for _, parts in pairs(visuals) do
                for _, ref in pairs(parts) do if live(ref) then total = total + 1 end end
            end
            return total
        end,
    }
end
