local env = ...
local l, P = luantorio, "luantorio:"
local p,set,get = env.p, env.set, env.get
local function meta(pos) return core.get_meta(pos) end
local function inv(pos) return meta(pos):get_inventory() end
local function timer(pos) return core.registered_nodes[get(pos)].on_timer(pos,1) end
local function insert(pos, item, count)
    assert(l.storage.insert(pos,item,count) == 0, "could not load " .. item)
end
local function inventory_count(pos, item)
    local n = 0
    for _, stack in ipairs(inv(pos):get_list("main")) do
        if stack:get_name() == item then n = n + stack:get_count() end
    end
    return n
end
local west, east = vector.new(-1,0,0), vector.new(1,0,0)
local function port(pos, dir) return {pos = pos, direction = dir} end
local function outside(port, n) return vector.add(port.pos, vector.multiply(port.direction,n or 1)) end
local function box_route(port, input)
    local belt, box = outside(port), outside(port,2)
    set(box,P .. "strongbox")
    set(belt,P .. "conveyor",core.dir_to_facedir(input and port.direction or vector.multiply(port.direction,-1)))
    l.conveyor.rebuild_line_at(belt)
    return box
end
local function form(id, pos)
    set(pos,id)
    local ports = {}
    for _, member in ipairs(l.multiblock.validate(pos).members) do
        if member.role ~= "air" and member.role ~= "controller" then
            local rotation = member.direction and core.dir_to_facedir(vector.multiply(member.direction,-1))
            set(member.pos, member.nodes[1], rotation)
        end
        if member.port_id then ports[member.port_id] = member end
    end
    assert(l.multiblock.form(pos))
    return ports
end

local function build_basic(forge, generator, constructor, belt, cable)
    local stock = {["default:cobble"]=36}
    local function get_supply(name, amount) stock[name] = (stock[name] or 0) + amount end
    local function take(name, amount)
        assert((stock[name] or 0) >= amount, "missing " .. name)
        stock[name] = stock[name] - amount
    end
    for resource, n in pairs({iron=59,copper=20,tin=10,coal=50}) do
        local ore = "default:stone_with_" .. resource
        for _, name in ipairs(core.get_node_drops(ore)) do get_supply(name,n) end
    end
    for _, name in ipairs(core.get_node_drops(P .. "stone_with_lead")) do get_supply(name,20) end
    for _, input in ipairs({"default:iron_lump","default:copper_lump","default:tin_lump",P .. "lead_lump"}) do
        local out = core.get_craft_result({method="cooking", width=1, items={input}})
        assert(out.time > 0 and not out.item:is_empty(), input)
        local amount = stock[input]
        take(input,amount)
        get_supply(out.item:get_name(),amount*out.item:get_count())
    end
    local function craft(output)
        for _, row in ipairs(core.get_all_craft_recipes(output) or {}) do
            if row.method == "normal" then
                local resolved, counts = {}, {}
                for i, input in pairs(row.items) do
                    local name = input
                    if input:sub(1,6) == "group:" then
                        name = nil
                        for item, amount in pairs(stock) do
                            if amount > (counts[item] or 0) and core.get_item_group(item,input:sub(7)) > 0 then
                                name = item
                                break
                            end
                        end
                    end
                    if not name then break end
                    resolved[i] = name
                    if name ~= "" then counts[name] = (counts[name] or 0) + 1 end
                end
                local actual = env.craft(resolved,row.width)
                if actual:get_name() == output then
                    for name, count in pairs(counts) do take(name,count) end
                    get_supply(output,actual:get_count())
                    return
                end
            end
        end
        error("no ordinary craft for " .. output)
    end
    craft("default:furnace")
    craft(P .. "forge")
    take(P .. "forge",1)
    set(forge,P .. "forge")
    local stock_fuel = 3
    take("default:coal_lump",stock_fuel)
    inv(forge):set_stack("fuel",1,"default:coal_lump " .. stock_fuel)
    local second, original = core.get_gametime(), core.get_gametime
    local function produce()
        core.get_gametime = function() return second end
        local jobs = {{"iron_plate",12},{"iron_rod",2},{"iron_screw",2},{"iron_gear",4},
            {"lead_plate",4},{"copper_wire",4},{"tin_plate",1}}
        for _, job in ipairs(jobs) do
            local id, batches = unpack(job)
            local recipe = assert(l.recipes.get_forging(id),id)
            local input_count = recipe.input_count*batches
            take(recipe.input,input_count)
            inv(forge):set_stack("src",1,recipe.input .. " " .. input_count)
            meta(forge):set_string("recipe_id",id)
            timer(forge)
            second = second + recipe.time*batches
            timer(forge)
            local expected = ItemStack(recipe.output)
            local output = inv(forge):get_stack("dst",1)
            assert(output:get_name() == expected:get_name() and output:get_count() == expected:get_count()*batches,id)
            get_supply(output:get_name(),output:get_count())
            inv(forge):set_stack("dst",1,"")
        end
    end
    local ok, err = pcall(produce)
    core.get_gametime = original
    assert(ok,err)
    core.get_node_timer(forge):stop()
    craft("default:furnace")
    craft(P .. "solid_generator")
    craft(P .. "constructor")
    craft(P .. "cable_lv")
    craft(P .. "conveyor")
    for pos,id in pairs({[generator]="solid_generator",[constructor]="constructor",[belt]="conveyor",[cable]="cable_lv"}) do
        take(P .. id,1)
        set(pos,P .. id,id == "conveyor" and core.dir_to_facedir(west) or nil)
    end
    take("default:coal_lump",8)
    assert(l.insert_generator_fuel(generator,ItemStack("default:coal_lump 8")):is_empty())
    return stock
end

local forge, generator, constructor = p(3,3), p(9,1), p(9,3)
local belt, cable, target = p(10,3), p(9,2), p(11,3)
local stock = build_basic(forge,generator,constructor,belt,cable)
set(target,P .. "strongbox")
l.conveyor.rebuild_line_at(belt)
local steps = {}
for _, step in ipairs(core.registered_globalsteps) do
    local name = debug.getinfo(step,"S").source:match("([^/]+)%.lua$")
    if name == "api_energy" or name == "api_transport" then steps[name]=step end
end
assert(steps.api_energy and steps.api_transport)
l.energy.on_node_placed(cable)
assert(l.energy.get_grid(generator) == l.energy.get_grid(constructor))
local real_clock = core.get_us_time
local now, simulated = real_clock(), 0
local function step(machines)
    simulated=simulated+1
    timer(generator)
    for i=1,20 do
        now=now+50000
        if i%10==0 then steps.api_energy(.5) end
        steps.api_transport(.05)
    end
    for _, pos in ipairs(machines) do timer(pos) end
end
local function until_count(pos, item, count, machines, max)
    for _=1,max do
        step(machines)
        if inventory_count(pos,item)==count then return end
    end
    error(("expected %d %s at %s, got %d"):format(count,item,core.pos_to_string(pos),inventory_count(pos,item)))
end

local function industry()
    core.get_us_time=function() return now end
    local first = l.recipes.get_constructing("iron_plate")
    assert(first.input_count <= stock[first.input])
    inv(constructor):set_stack("src",1,first.input .. " " .. first.input_count)
    meta(constructor):set_string("recipe_id",first.id)
    until_count(target,ItemStack(first.output):get_name(),ItemStack(first.output):get_count(),{constructor},40)
    env.msg("MEASURE",("basic ordinary ore drops, smelting and crafting -> Forge -> LV -> Constructor -> T1 Strongbox in %d controlled grid seconds"):format(simulated))
    l.storage.extract(target,ItemStack(first.output):get_name(),ItemStack(first.output):get_count())

    local saw, crusher = p(9,10), p(18,10)
    local saw_ports = form(P .. "sawmill_controller",saw)
    set(crusher,P .. "electric_crusher")
    local source, crushed = box_route(port(crusher,west),true), box_route(port(crusher,east),false)
    local log_input = box_route(saw_ports.input,true)
    local planks = box_route(saw_ports.product,false)
    local dust = box_route(saw_ports.sawdust,false)
    local bark = box_route(saw_ports.bark,false)
    local power = outside(saw_ports.power)
    local function power_cable(pos)
        if get(pos) == P .. "cable_lv" then return end
        set(pos,P .. "cable_lv")
        l.energy.on_node_placed(pos)
    end
    for _, contact in ipairs({cable,power,p(18,11)}) do
        for y=contact.y,1004 do power_cable(p(contact.x,contact.z,y)) end
        for z=contact.z,16 do power_cable(p(contact.x,z,1004)) end
    end
    for x=math.min(power.x,9),18 do power_cable(p(x,16,1004)) end
    local function grid_at(pos)
        local grid=l.energy.get_grid(pos)
        return core.pos_to_string(pos) .. "=" .. get(pos) .. "/" .. (grid and grid.id or "?")
    end
    assert(l.energy.get_grid(generator)==l.energy.get_grid(saw_ports.power.pos),
        grid_at(generator) .. " " .. grid_at(cable) .. " " .. grid_at(power) .. " " .. grid_at(saw_ports.power.pos)
        .. " " .. grid_at(p(9,16,1004)))
    assert(l.energy.get_grid(generator)==l.energy.get_grid(crusher))
    local machines={constructor,saw,crusher}
    local logs, leaves = env.logs or 8, env.leaves or 8
    insert(log_input,"default:tree",logs)
    until_count(planks,"default:wood",6*logs,machines,120)
    until_count(dust,P .. "sawdust",logs,machines,20)
    until_count(bark,P .. "bark",logs,machines,20)

    local mulch_total=0
    for _, input in ipairs({{P.."sawdust",logs,dust,1},{P.."bark",logs,bark,2},{"default:leaves",leaves,nil,1}}) do
        if input[3] then assert(l.storage.extract(input[3],input[1],input[2])==input[2]) end
        insert(source,input[1],input[2])
        mulch_total=mulch_total+input[2]*input[4]
        until_count(crushed,P.."mulch",mulch_total,machines,200)
    end
    local mulch_budget = 20 + 4
    local organic_count = mulch_budget/4
    assert(mulch_total >= mulch_budget + 4 and l.storage.extract(crushed,P.."mulch",mulch_budget)==mulch_budget)
    meta(constructor):set_string("recipe_id","organic_fertilizer")
    local constructor_input = box_route(port(constructor,west),true)
    insert(constructor_input,P .. "mulch",mulch_budget)
    until_count(target,P .. "organic_fertilizer",organic_count,machines,140)
    assert(l.storage.extract(target,P .. "organic_fertilizer",6)==6)
    assert(l.storage.extract(crushed,P .. "mulch",4)==4)
    local enriched = env.craft({P.."organic_fertilizer",P.."organic_fertilizer",P.."saltpeter_dust"})
    assert(enriched:get_count()==2 and enriched:get_name()==P.."enriched_fertilizer")
    local cuts = {
        {P.."mulch",4,"mulched"},
        {P.."organic_fertilizer",2,"fertilized"},
        {P.."enriched_fertilizer",4,"enriched"},
    }
    local soils = {}
    for _, row in ipairs(cuts) do
        local inputs={"default:dirt"}
        for _=1,row[2] do inputs[#inputs+1]=row[1] end
        local product = env.craft(inputs)
        assert(product:get_name()==P..row[3].."_dirt")
        soils[row[3]] = product
    end
    local soil_box = p(13,3)
    set(soil_box,P.."cache")
    set(p(12,3),P.."conveyor",core.dir_to_facedir(west))
    l.conveyor.rebuild_line_at(p(12,3))
    insert(target,P.."enriched_dirt",1)
    for _=1,5 do step(machines) end
    local _, item, count=l.storage.get_cache_network(soil_box)
    assert(item==P.."enriched_dirt" and count==1)
    env.msg("MEASURE",("organic %d logs + %d foliage -> %d planks, %d Mulch, %d Organic Fertilizer and all soil recipes in %d controlled grid seconds")
        :format(logs,leaves,6*logs,mulch_total,organic_count,simulated))
    if env.final_plot then
        assert(l.storage.extract(crushed,P.."mulch",4)==4)
        env.final_plot(soils,ItemStack(P.."mulch 4"))
    end
end
local ok, err=pcall(industry)
core.get_us_time=real_clock
assert(ok,err)
env.done()
