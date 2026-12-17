return function(api, env)
    local geometry, store, defs = env.geometry, env.store, env.definitions
    local riders, seats, visuals = {}, {}, {}
    local pending, paused, handoffs = {}, {}, {}
    local total = 0
    local statistics = {attachment_checks = 0, restore_attempts = 0, restored = 0, activation_requests = 0}
    local loading = luantorio.maploading
    local exits = dofile(core.get_modpath("luantorio") .. "/railway_passenger_exit.lua")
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
            if core.is_player(player) and player:get_attach() == self.object
                    and luantorio.locomotive.open_passenger(player) then return end
            if luantorio.minecarts
                    and luantorio.minecarts.use_projection(player, vehicle.id, group.generation, self.object) then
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

    local function wagon(g, v, def, pose)
        local parts = visuals[g.id] or {}
        local parent = parts[v.id]
        if not live(parent) then
            if not core.compare_block_status(vector.round(pose.position), "active") then return nil end
            parent = core.add_entity(pose.position, body_name)
            if not parent then return nil end
            local geom = def.geometry
            local w, h, l = geom.body_width * .5, geom.body_height * .5, geom.body_length * .5
            local selection = {-w, -h, -l, w, h, l, rotate = true}
            for _, bounds in ipairs(geom.extra_boxes) do
                for axis = 1, 3 do
                    selection[axis] = math.min(selection[axis], bounds[axis])
                    selection[axis + 3] = math.max(selection[axis + 3], bounds[axis + 3])
                end
            end
            parent:set_properties({
                visual = "mesh", mesh = def.visuals.mesh or "luantorio_railway_deck.obj",
                textures = {def.visuals.texture}, visual_size = vector.new(1, 1, 1),
                pointable = def.interaction ~= nil, selectionbox = selection,
            })
            local entity = parent:get_luaentity()
            entity.vehicle, entity.consist, entity.generation = v.id, g.id, g.generation
            parts[v.id], visuals[g.id] = parent, parts
            env.show_cargo(v, parent)
        end
        parent:move_to(pose.position, true)
        parent:set_rotation(pose.rotation)
        return parent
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
                local ticket = seats[key(v.id, id)]
                if ticket and riders[ticket.player] then held = true; break end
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

    local visible_cursor = ""
    local function step(poll, quarantine)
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

    local function resolve(ticket)
        local v, g = env.lookup(ticket.vehicle)
        local def = v and defs[v.type]
        local seat = def and def.seats[ticket.seat]
        return v, g, def, seat
    end

    local function pose_for(v, g, def)
        local path = env.path(g)
        if path and def then return geometry.pose(path, g.distance + v.offset, def, v.orientation) end
    end

    local function index(ticket)
        if not ticket.local_only then seats[key(ticket.vehicle, ticket.seat)] = ticket end
    end

    local function unindex(ticket)
        local seat_key = key(ticket.vehicle, ticket.seat)
        if seats[seat_key] == ticket then seats[seat_key] = nil end
    end

    local function change_ticket(name, replacement)
        local previous = store.tickets[name]
        store.tickets[name] = replacement
        local ok, reason = env.commit()
        if not ok then store.tickets[name] = previous; return nil, reason end
        if previous then unindex(previous); total = total - 1 end
        if replacement then index(replacement); total = total + 1 end
        return true
    end

    local function load_reservations()
        local migrated = false
        for name, old in pairs(store.tickets) do
            if type(name) ~= "string" or not name:match("^[%w_-]+$") or #name > 32
                    or type(old) ~= "table" or old.player ~= name or type(old.vehicle) ~= "string"
                    or not old.vehicle:match("^[%w_]+$") or type(old.seat) ~= "string"
                    or #old.seat > 48 or not old.seat:match("^[%w_]+$")
                    or (old.local_only ~= nil and type(old.local_only) ~= "boolean") then
                return nil, "invalid_passenger_reservation"
            end
            local fallback = old.fallback or old.anchor
            if fallback then
                if type(fallback) ~= "table" then return nil, "invalid_passenger_reservation" end
                for _, axis in ipairs({"x", "y", "z"}) do
                    local n = fallback[axis]
                    if not (type(n) == "number" and n >= -30915 and n <= 30915) then
                        return nil, "invalid_passenger_reservation"
                    end
                end
            end
            if not old.local_only and seats[key(old.vehicle, old.seat)] then
                return nil, "duplicate_passenger_seat"
            end
            local ticket = {player = name, vehicle = old.vehicle, seat = old.seat,
                local_only = old.local_only or nil, fallback = fallback and vector.new(fallback)}
            store.tickets[name] = ticket
            index(ticket)
            total = total + 1
            if old.consist or old.anchor then migrated = true end
        end
        return true, migrated
    end

    local function animation(player)
        local frames, speed, blend, loop = player:get_animation()
        return {frames = frames, speed = speed, blend = blend, loop = loop}
    end

    local function same_animation(a, b)
        return a.frames and b.frames and a.frames.x == b.frames.x and a.frames.y == b.frames.y
            and a.speed == b.speed and a.blend == b.blend and a.loop == b.loop
    end

    local function same_local_animation(a, b)
        for i = 1, 4 do
            if a[i].x ~= b[i].x or a[i].y ~= b[i].y then return false end
        end
        return a[5] == b[5]
    end

    local function same_box(a, b)
        for i = 1, 6 do
            if a[i] ~= b[i] then return false end
        end
        return true
    end

    local function foreign(player, name)
        return player:get_attach() or (mtg and mtg.player_attached[name])
    end

    local function attach(player, ticket, g, seat, parent)
        local name = ticket.player
        if foreign(player, name) then return nil, "external_attachment" end
        player:set_attach(parent, "", vector.multiply(seat.origin, 10), vector.new(0, seat.yaw, 0))
        if player:get_attach() ~= parent then return nil, "attachment_failed" end
        local claim = {ticket = ticket, parent = parent, group = g.id, input = {}}
        if mtg then
            claim.old_attached = mtg.player_attached[name]
            mtg.player_attached[name] = true
            local anim = mtg.get_animation(player)
            local model = anim and mtg.registered_models[anim.model]
            if model and model.animations.sit then
                claim.before = player:get_properties()
                claim.model = anim.model
                mtg.set_animation(player, "sit")
                claim.sitting = player:get_properties()
                claim.animation = animation(player)
                claim.local_animation = {player:get_local_animation()}
            end
        end
        riders[name] = claim
        return true
    end

    local function restore_player(name, claim, player, leaving)
        if not player then return true end
        local parent = player:get_attach()
        if parent and parent ~= claim.parent then return false end
        if parent then player:set_detach() end
        if not mtg then return true end
        if mtg.player_attached[name] == true then mtg.player_attached[name] = claim.old_attached end
        if leaving or not claim.sitting then return true end
        local props, anim = player:get_properties(), mtg.get_animation(player)
        local change = {
            collisionbox = same_box(props.collisionbox, claim.sitting.collisionbox)
                and claim.before.collisionbox or props.collisionbox,
            eye_height = props.eye_height == claim.sitting.eye_height and claim.before.eye_height or props.eye_height,
        }
        if anim and anim.model == claim.model and anim.animation == "sit"
                and same_animation(animation(player), claim.animation) then
            local local_animation = {player:get_local_animation()}
            mtg.set_animation(player, "stand")
            if not same_local_animation(local_animation, claim.local_animation) then
                player:set_local_animation(unpack(local_animation))
            end
        end
        player:set_properties(change)
        return true
    end

    local function release_runtime(name, player, leaving)
        local claim = riders[name]
        riders[name] = nil
        local ui = luantorio.locomotive
        if ui then ui.close_passenger(name) end
        if claim and not restore_player(name, claim, player, leaving) and not leaving then
            -- Let a foreign attachment keep control until it detaches.
            handoffs[name] = claim
        end
    end

    local function finish_handoffs()
        for name, claim in pairs(handoffs) do
            if restore_player(name, claim, core.get_player_by_name(name)) then handoffs[name] = nil end
        end
    end

    local function current(player, claim)
        return player and player:get_hp() > 0 and live(claim.parent)
            and player:get_attach() == claim.parent
            and (visuals[claim.group] or {})[claim.ticket.vehicle] == claim.parent
    end

    local function live_seat(player, name)
        local claim = riders[name]
        if not claim or store.tickets[name] ~= claim.ticket or not current(player, claim) then return end
        local v, g, def, seat = resolve(claim.ticket)
        if seat and g.id == claim.group then return claim, v, g, def, seat end
    end

    local function connected_name(player)
        if not core.is_player(player) then return end
        local name = player:get_player_name()
        if core.get_player_by_name(name) == player then return name end
    end

    function api.get_passenger_seat(player)
        local name = connected_name(player)
        if not name or not env.available() then return nil, "access_denied" end
        local _, v, g = live_seat(player, name)
        if v then return v.id, api.get_consist(g.id) end
        return nil, "no_passenger_claim"
    end

    function api.board(player, vehicle_id, seat_id, context)
        local name = env.actor(context)
        if not name or context.player ~= player or player:get_hp() <= 0 then return nil, "access_denied" end
        local v, g = env.lookup(vehicle_id)
        if not v then return nil, "unknown_vehicle" end
        local route, reason = env.guard(g, context, true, true)
        if not route then return nil, reason end
        local def = defs[v.type]
        local seat = def.seats[seat_id]
        if not seat then return nil, "unknown_seat" end
        if store.tickets[name] or seats[key(v.id, seat_id)] then return nil, "seat_claimed" end
        if foreign(player, name) then return nil, "external_attachment" end
        if total >= 256 then return nil, "passenger_limit" end
        local pose
        pose, reason = pose_for(v, g, def)
        if not pose then return nil, reason end
        local anchor = geometry.seat_pose(pose, seat)
        if vector.distance(player:get_pos(), anchor) > 3.2
                or not env.authorized(vector.round(anchor), name, false) then return nil, "boarding_range" end
        local parent = wagon(g, v, def, pose)
        if not parent then return nil, "station_loading" end
        local ticket = {player = name, vehicle = v.id, seat = seat_id}
        local ok
        ok, reason = attach(player, ticket, g, seat, parent)
        if not ok then return nil, reason end
        ok, reason = change_ticket(name, ticket)
        if not ok then release_runtime(name, player); return nil, reason end
        return true
    end

    local function authorization(name)
        return function(pos) return loading.valid_position(pos) and not core.is_protected(pos, name) end
    end

    local frozen = {speed = 0, jump = 0, gravity = 0}
    local function finish_restore(name, request, player, message, keep_position)
        pending[name] = nil
        local id = request.group.id
        local pause = paused[id]
        pause.count = pause.count - 1
        if pause.count == 0 then
            paused[id] = nil
            env.reset_clock(request.group)
        end
        loading.cancel_data(request.key)
        loading.release_all(request.key)
        if not player then return end
        if request.physics then
            local current_physics = player:get_physics_override()
            local restore = {}
            for field in pairs(frozen) do
                if current_physics[field] == 0 then restore[field] = request.physics[field] end
            end
            player:set_physics_override(restore)
        end
        local current_pos = request.origin and player:get_pos()
        if current_pos and not keep_position and player:get_hp() > 0 and not player:get_attach()
                and vector.distance(current_pos, request.staging) < 1
                and exits.standing(request.origin, player:get_properties().collisionbox, authorization(name)) then
            player:set_pos(request.origin)
        end
        if message then core.chat_send_player(name, message) end
    end

    local function start_restore(player)
        local name = player:get_player_name()
        local ticket = store.tickets[name]
        if not env.available() or not ticket or ticket.local_only or pending[name] then return end
        local v, g, def, seat = resolve(ticket)
        if not (seat and env.restorable(g) and env.actor({player = player})) then
            core.chat_send_player(name, S("Your railway seat is unavailable. Use /rail_exit to release it."))
            return
        end
        local pose = pose_for(v, g, def)
        if not pose then
            core.chat_send_player(name, S("Your railway seat is unavailable. Use /rail_exit to release it."))
            return
        end
        local now = core.get_us_time()
        local pause = paused[g.id] or {count = 0, deadline = now + 8000000}
        pause.count = pause.count + 1
        paused[g.id] = pause
        pending[name] = {player = player, ticket = ticket, group = g, block = vector.round(pose.position),
            key = "railway-rider:" .. name, deadline = pause.deadline, lease_after = now + 1000000, next_poll = now}
        g.speed = 0
        statistics.restore_attempts = statistics.restore_attempts + 1
    end

    local function restore_step(name, request, now)
        local player = core.get_player_by_name(name)
        if player ~= request.player then finish_restore(name, request); return end
        if player:get_hp() <= 0 or store.tickets[name] ~= request.ticket then
            finish_restore(name, request, player)
            return
        end
        local v, g, def, seat = resolve(request.ticket)
        if not seat or g ~= request.group or not env.restorable(g) or foreign(player, name)
                or not env.actor({player = player}) then
            finish_restore(name, request, player, S("Railway seat restoration was interrupted."))
            return
        end
        if now >= request.deadline then
            finish_restore(name, request, player, S("Railway seat restoration timed out. Reconnect to retry or use /rail_exit."))
            return
        end
        if now < request.next_poll then return end
        request.next_poll = now + 100000
        if loading.request_data(request.key, request.block) ~= "readable" then return end
        loading.cancel_data(request.key)
        local pose = pose_for(v, g, def)
        if not pose or not vector.equals(vector.round(pose.position), request.block) then
            finish_restore(name, request, player, S("Railway seat restoration was interrupted."))
            return
        end
        local anchor = geometry.seat_pose(pose, seat)
        if not env.authorized(vector.round(anchor), name, false) then
            finish_restore(name, request, player, S("Your railway seat is unavailable. Use /rail_exit to release it."))
            return
        end
        if not request.relocated then
            request.relocated = true
            -- Ordinary activation can begin from a nearby standing position.
            -- If the wagon is in a tight tunnel, wait for the lease instead.
            local box = player:get_properties().collisionbox
            local allow = authorization(name)
            local pos = exits.standing(pose.position, box, allow) and pose.position or exits.beside(pose, box, allow)
            if pos then
                request.origin, request.staging = player:get_pos(), pos
                request.physics = player:get_physics_override()
                player:set_physics_override(frozen)
                player:set_pos(pos)
                player:add_velocity(vector.multiply(player:get_velocity(), -1))
                return
            end
        end
        if not core.compare_block_status(request.block, "active") then
            if now >= request.lease_after and not request.leased then
                loading.request(request.key, {request.block})
                request.leased = true
                statistics.activation_requests = statistics.activation_requests + 1
            end
            return
        end
        local parent = wagon(g, v, def, pose)
        if not parent then return end
        if attach(player, request.ticket, g, seat, parent) then
            statistics.restored = statistics.restored + 1
            finish_restore(name, request, player, nil, true)
        end
    end

    function api.request_exit(player, context)
        local name = connected_name(player)
        if not name or type(context) ~= "table" or context.player ~= player
                or player:get_hp() <= 0 or not env.available() then
            return nil, "access_denied"
        end
        local ticket = store.tickets[name]
        if not ticket then return nil, "no_passenger_claim" end
        local claim, v, g, def = live_seat(player, name)
        if player:get_attach() and not claim then return nil, "external_attachment" end
        if handoffs[name] and restore_player(name, handoffs[name], player) then handoffs[name] = nil end
        local box = player:get_properties().collisionbox
        if claim and claim.sitting and same_box(box, claim.sitting.collisionbox) then box = claim.before.collisionbox end
        local allow, pos = authorization(name)
        if claim then
            local pose = pose_for(v, g, def)
            pos = pose and exits.beside(pose, box, allow)
        else
            local here = player:get_pos()
            v, g, def = resolve(ticket)
            local pose = not ticket.local_only and v and env.restorable(g) and pose_for(v, g, def)
            if pose and vector.distance(here, pose.position) <= 3.2 then
                pos = exits.beside(pose, box, allow)
            end
            if not pos and ticket.fallback and vector.distance(here, ticket.fallback) <= 3.2
                    and exits.standing(ticket.fallback, box, allow) then pos = ticket.fallback end
            if not pos and exits.standing(here, box, allow) then pos = here end
        end
        if not pos then return nil, "no_safe_exit" end
        if claim and live_seat(player, name) ~= claim then return nil, "attachment_lost" end
        local ok, reason = change_ticket(name, nil)
        if not ok then return nil, reason end
        if pending[name] then
            finish_restore(name, pending[name], player, nil, true)
        end
        release_runtime(name, player)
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
        if not ticket or ticket.local_only or core.get_player_by_name(name) or riders[name] or pending[name] then
            return nil, "passenger_present"
        end
        local v, group, def = resolve(ticket)
        if group ~= g then return nil, "no_passenger_claim" end
        local pose = pose_for(v, g, def)
        return change_ticket(name, {player = name, vehicle = ticket.vehicle, seat = ticket.seat,
            local_only = true, fallback = pose and pose.position or ticket.fallback})
    end

    local function handle_controls(player, claim, now)
        local control, input = player:get_player_control(), claim.input
        if control.aux1 then
            input.aux = true
            if control.jump then
                input.combined = true
                if not input.attempted then
                    input.held = input.held or now
                    if now - input.held >= 500000 then
                        input.attempted = true
                        local ok, reason = api.request_exit(player, {player = player})
                        if not ok then
                            core.chat_send_player(claim.ticket.player, luantorio.locomotive.reason_text(reason))
                        end
                    end
                end
            else
                input.held = nil
            end
        else
            if input.aux and not input.combined then luantorio.locomotive.open_passenger(player) end
            input.aux, input.held, input.combined = nil, nil, nil
            if not control.jump then input.attempted = nil end
        end
    end

    local function update()
        finish_handoffs()
        local now = core.get_us_time()
        for name, request in pairs(pending) do restore_step(name, request, now) end
        for name, claim in pairs(riders) do
            local player = core.get_player_by_name(name)
            statistics.attachment_checks = statistics.attachment_checks + 1
            local _, _, g = live_seat(player, name)
            if g then
                handle_controls(player, claim, now)
            else
                release_runtime(name, player)
                if player and player:get_hp() > 0 then
                    local _, group = resolve(claim.ticket)
                    if group then env.stopped(group, "recovery", "attachment_lost"); env.commit() end
                end
            end
        end
    end

    local function interrupted(player, death)
        local name = player:get_player_name()
        if pending[name] then finish_restore(name, pending[name], player) end
        local claim = riders[name]
        release_runtime(name, player, not death)
        if not death then handoffs[name] = nil end
        local ticket = store.tickets[name]
        if death and ticket then
            if claim then
                local _, g = resolve(ticket)
                if g then env.stopped(g, "recovery", "passenger_death") end
            end
            unindex(ticket)
            store.tickets[name] = nil
            total = total - 1
            env.changed()
            env.commit()
        end
    end

    core.register_on_joinplayer(start_restore)
    core.register_on_leaveplayer(function(player) interrupted(player, false) end)
    core.register_on_dieplayer(function(player) interrupted(player, true) end)
    core.register_on_respawnplayer(function(player) interrupted(player, true) end)

    local function cleanup()
        for name, request in pairs(pending) do finish_restore(name, request, core.get_player_by_name(name)) end
        for name in pairs(riders) do release_runtime(name, core.get_player_by_name(name)) end
        finish_handoffs()
    end
    core.register_on_shutdown(cleanup)

    local function command(name, param, run)
        if param ~= "" then return false, S("This command takes no arguments.") end
        local player = core.get_player_by_name(name)
        if not player then return false end
        local ok, reason = run(player)
        return ok == true, not ok and luantorio.locomotive.reason_text(reason) or nil
    end

    if not core.registered_chatcommands.train then
        core.register_chatcommand("train", {description = S("Open the passenger menu"), func = function(name, param)
            return command(name, param, luantorio.locomotive.open_passenger)
        end})
    end
    if not core.registered_chatcommands.rail_exit then
        core.register_chatcommand("rail_exit", {description = S("Leave your railway seat"), func = function(name, param)
            return command(name, param, function(player) return api.request_exit(player, {player = player}) end)
        end})
    end

    return {
        load = load_reservations, update = update, cleanup = cleanup, step = step, clear_visuals = clear_visuals,
        paused = function(id) return paused[id] ~= nil end,
        seated_in = function(player, wagon, group)
            local _, vehicle, consist = live_seat(player, player:get_player_name())
            return vehicle and vehicle.id == wagon and consist == group
        end,
        reserved = function(v)
            for seat in pairs(defs[v.type].seats) do
                if seats[key(v.id, seat)] then return true end
            end
            return false
        end,
        occupied = function(g)
            if paused[g.id] then return true end
            for _, v in ipairs(g.vehicles) do
                for seat in pairs(defs[v.type].seats) do
                    local ticket = seats[key(v.id, seat)]
                    if ticket and riders[ticket.player] then return true end
                end
            end
            return false
        end,
        get_projection = function(group, id)
            local ref = (visuals[group] or {})[id]
            if live(ref) then return ref end
        end,
        is_projection = function(entity) return entity.name == body_name end,
        entity_count = function()
            local count = 0
            for _, parts in pairs(visuals) do
                for _, ref in pairs(parts) do if live(ref) then count = count + 1 end end
            end
            return count
        end,
        statistics = function()
            local copy = table.copy(statistics)
            copy.reservations, copy.restoring = total, 0
            for _ in pairs(pending) do copy.restoring = copy.restoring + 1 end
            return copy
        end,
    }
end
