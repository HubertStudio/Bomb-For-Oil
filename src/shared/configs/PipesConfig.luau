-- What each pipes level costs, in order: every level puts one more hose out,
-- so Init plus one per level here -- 1 + 15 = 16 hoses at the top
local PRICES = {
    50,
    200,
    400,
    850, --4
    1200,
    2000,
    2950,
    4150, --8
    6500,
    8800,
    11150,
    25000, --12
    55000,
    95000,
    150000,
}

local PipesConfig = {
    -- Hoses out from the start, before any level is bought
    Init = 1,
    Capacity = {},
    MaxLevel = #PRICES,
    Dictionary = {
        ["Hose1"] = 1,
        ["Hose2"] = 2,
        ["Hose3"] = 3,
    },
    Title = "Update Pipes"
}

for level, price in PRICES do
    PipesConfig.Capacity[level] = {amount = PipesConfig.Init + level, price = price}
end

return PipesConfig
