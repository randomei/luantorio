-- Disposable fixture registrations. No rolling stock items or crafts.
local function chassis()
    return {
        body_length = 0.70, body_width = 0.70, body_height = 0.66,
        axle_spacing = 0.84, body_offset_y = 0.65, preferred_pitch = 1.95,
        endpoint_reserve = 0.55,
        front_coupler = {x = 0, y = 0, z = 0.35},
        rear_coupler = {x = 0, y = 0, z = -0.35},
        wheel_box = {-0.33, -0.09, -0.07, 0.33, 0.09, 0.07},
        wheel_offset_y = 0.24,
    }
end

local passenger_chassis = chassis()
passenger_chassis.extra_boxes = {{-0.35, -0.33, -0.35, 0.35, -0.25, 0.35}}

return {
    locomotive = {
        id = "railway_fixture:locomotive", version = 1, role = "locomotive",
        geometry = chassis(), visuals = {texture = "default_copper_block.png"},
        propulsion = {
            capacity = 2048, units_per_node = 1,
            level = 8, uphill = 4, downhill = 4, curve = 4,
            acceleration = 4, braking = 8,
        },
    },
    freight = {
        id = "railway_fixture:freight", version = 1, role = "wagon",
        geometry = chassis(), visuals = {texture = "default_steel_block.png"},
        cargo = {capacity = 512},
    },
    passenger = {
        id = "railway_fixture:passenger", version = 1, role = "wagon",
        geometry = passenger_chassis, visuals = {texture = "default_wood.png"},
        seats = {
            seat_1 = {
                profile = "mtg_sit_v1", origin = {x = 0, y = -0.325, z = -0.20}, yaw = 0,
                -- Low seat cushion and footrest in the pitched wagon frame.
                furniture = {
                    {-0.18, 0.020, -0.150, 0.18, 0.090, 0.080},
                    {-0.20, -0.055, 0.390, 0.20, -0.035, 0.600},
                },
            },
        },
    },
}
