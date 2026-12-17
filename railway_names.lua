return function(name)
    if type(name) ~= "string" or #name > 96 then return end
    name = name:match("^ *(.-) *$")
    if name == "" or name:find("[%z\1-\31\127]") then return end
    local i = 1
    while i <= #name do
        local first = name:byte(i)
        local length, low, high = 1, 128, 191
        if first >= 194 and first <= 223 then
            length = 2
        elseif first >= 224 and first <= 239 then
            length = 3
            if first == 224 then low = 160 elseif first == 237 then high = 159 end
        elseif first >= 240 and first <= 244 then
            length = 4
            if first == 240 then low = 144 elseif first == 244 then high = 143 end
        elseif first >= 128 then
            return
        end
        for j = 1, length - 1 do
            local byte = name:byte(i + j)
            if not byte or byte < low or byte > high then return end
            low, high = 128, 191
        end
        i = i + length
    end
    return name
end
