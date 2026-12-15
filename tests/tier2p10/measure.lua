local env = ...
local ag = luantorio.agriculture
local function summary(samples)
    table.sort(samples)
    local sum = 0
    for _, value in ipairs(samples) do sum = sum + value end
    return sum / #samples, samples[math.ceil(#samples * .5)], samples[math.ceil(#samples * .95)]
end

if env.natural then
    -- All cohorts start with real stage-one timers sampled by seed germination.
    -- No time compression or manual timer dispatch occurs during measurement.
    core.set_timeofday(0)
    env.setup_map(env.p(0,0,992), env.p(63,31,1023))
    local cohorts, start, early, steps = {}, core.get_us_time(), {}, {}
    for level = 0, 3 do
        local group = {samples={}, plots={}, drained=0}
        cohorts[level] = group
        local origin = level * 16
        assert(core.forceload_block(env.p(origin + 7,7), true))
        for i = 0, 11 do
            local x,z = origin + 2 + i % 4 * 3, 3 + math.floor(i / 4) * 3
            local soil = env.p(x,z)
            local plant = env.up(soil)
            env.set(env.p(x+1,z), "default:cobble")
            env.set(env.p(x+1,z,1001), "default:meselamp")
            env.set(env.p(x-1,z), "default:water_source")
            if level == 0 then env.set(soil,"farming:soil_wet")
            else env.fertile(soil,env.tiers[level],"soil_wet") end
            local species = i % 2 == 0 and "wheat" or "cotton"
            env.set(plant,"farming:seed_" .. species)
            env.run_timer(plant,226)
            local timeout = core.get_node_timer(plant):get_timeout()
            assert(env.get(plant) == "farming:" .. species .. "_1" and timeout >= 55)
            start = core.get_us_time()
            group.plots[#group.plots+1] = {soil=soil, plant=plant, name=env.get(plant),
                prior=ag.get_fertility(soil).amount, at=start, timeout=timeout}
        end
    end
    core.registered_globalsteps[#core.registered_globalsteps+1] = function(dtime)
        if core.get_us_time() - start > 10000000 then steps[#steps+1] = dtime * 1000 end
    end
    local function sample()
        local remaining = 0
        for level=0,3 do
            local group = cohorts[level]
            for i,plot in pairs(group.plots) do
                local light = core.get_node_light(plot.plant)
                local def = core.registered_nodes[plot.name]
                assert(light and light >= def.minlight and light <= def.maxlight, "uncontrolled plot light " .. tostring(light))
                if env.get(plot.plant) ~= plot.name then
                    group.samples[#group.samples+1] = (core.get_us_time() - plot.at)/1000000
                    group.drained = group.drained + plot.prior - ag.get_fertility(plot.soil).amount
                    group.plots[i] = nil
                else
                    remaining = remaining + 1
                    if not early[plot] and core.get_us_time()-plot.at > (plot.timeout+2)*1000000 then
                        early[plot] = true
                        group.failed = (group.failed or 0) + 1
                    end
                end
            end
        end
        if remaining > 0 then
            assert(core.get_us_time()-start < 310000000, "natural growth deadline")
            core.after(.1, sample)
            return
        end
        local baseline = summary(cohorts[0].samples)
        for level=0,3 do
            local group=cohorts[level]
            local mean, median, p95=summary(group.samples)
            assert(group.drained == (level == 0 and 0 or 12))
            env.msg("MEASURE", ("natural level=%d n=%d mean_s=%.2f median_s=%.2f p95_s=%.2f ratio=%.3f debit=%d late=%d")
                :format(level,#group.samples,mean,median,p95,baseline/mean,group.drained,group.failed or 0))
        end
        local _, median, p95=summary(steps)
        env.msg("MEASURE", ("natural duration_s=%.2f four forceloaded blocks, warmup=10s server_dtime_ms median=%.2f p95=%.2f n=%d")
            :format((core.get_us_time()-start)/1000000,median,p95,#steps))
        env.done()
    end
    core.after(2,sample)
    return
end

local stock_light = core.get_node_light
core.get_node_light = function() return 14 end
local vm = VoxelManip()
vm:read_from_map(env.p(0,0,992),env.p(110,110,1023))
local function bench(count, level)
    local soil_nodes, positions = {}, {}
    local original = level == -1 and farming.grow_plant or nil
    math.randomseed(7654)
    for i=1,count do
        local x,z = ((i-1)%100) + 3, math.floor((i-1)/100)+3
        local pos=env.p(x,z)
        if level <= 0 then env.set(pos,"farming:soil_wet")
        else env.fertile(pos,env.tiers[level],"soil_wet") end
        positions[i],soil_nodes[i]=env.up(pos),pos
        env.set(positions[i], "farming:seed_wheat")
        env.run_timer(positions[i],226,original)
    end
    local samples, times, consumed, started = {}, {}, 0, core.get_us_time()
    for i, pos in ipairs(positions) do
        times[i] = 0
        for _=1,7 do
            local timeout=core.get_node_timer(pos):get_timeout()
            local at=core.get_us_time()
            env.run_timer(pos,timeout,original)
            samples[#samples+1]=core.get_us_time()-at
            times[i]=times[i]+timeout
        end
        assert(env.get(pos)=="farming:wheat_8")
        if level > 0 then consumed=consumed+env.tiers[level][4]-ag.get_fertility(soil_nodes[i]).amount end
    end
    local mean, median=summary(times)
    local _, med_us, p95_us=summary(samples)
    env.msg("MEASURE", ("callback level=%d crops=%d transitions=%d mean_scheduled_maturation_s=%.2f median_s=%.2f callback_us_median=%d p95=%d total_ms=%.2f debit=%d mem_kib=%.0f")
        :format(level,count,#samples,mean,median,med_us,p95_us,(core.get_us_time()-started)/1000,consumed,collectgarbage("count")))
    assert(consumed == (level<=0 and 0 or count*7))
end
for _, count in ipairs({100,1000,10000}) do
    for level=-1,3 do bench(count,level) end
end
core.get_node_light=stock_light
env.done()
