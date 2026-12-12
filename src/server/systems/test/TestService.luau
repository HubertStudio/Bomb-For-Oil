local Trove = shared("Trove")
local newTrove = Trove.new()


local TestService = {}

function TestService:onStart()
    print("adios")
end

return TestService