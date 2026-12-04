-- luantorio/init.lua
local modname = core.get_current_modname()
local modpath = core.get_modpath(modname)

-- Initialize global table
luantorio = {}

-- Load API and Storage Nodes
dofile(modpath .. "/api_storage.lua")
dofile(modpath .. "/api_conveyor.lua")
dofile(modpath .. "/api_energy.lua")
dofile(modpath .. "/api_recipes.lua")
dofile(modpath .. "/ores.lua")
dofile(modpath .. "/components.lua")
dofile(modpath .. "/cache.lua")
dofile(modpath .. "/strongbox.lua")
dofile(modpath .. "/conveyor.lua")
dofile(modpath .. "/wrench.lua")
dofile(modpath .. "/splitter_merger.lua")
dofile(modpath .. "/conveyor_lift.lua")
dofile(modpath .. "/cable.lua")
dofile(modpath .. "/solid_generator.lua")
dofile(modpath .. "/api_machines.lua")
dofile(modpath .. "/electric_crusher.lua")
dofile(modpath .. "/electric_smelter.lua")
dofile(modpath .. "/constructor.lua")
dofile(modpath .. "/crafts.lua")

core.log("action", "[Luantorio] loaded successfully!")
