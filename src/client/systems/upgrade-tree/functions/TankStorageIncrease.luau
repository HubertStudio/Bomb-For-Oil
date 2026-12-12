local Net = shared("Net")
local ns = Net.Client("TankStorageIncrease")
local increaseTankStorage = ns:Rpc("IncreaseTankStorage")

return function(id, element)
    if workspace:GetAttribute("Dollars") >= tonumber(element._info.cost.amount) then
        --increasePipes()
        increaseTankStorage:Request(id)
					:andThen(function(success)
						if success then
							-- print("Bomb purchased!")
                            element._button._instance.BackdropFrame.BackdropIcon.ImageColor3 = Color3.new(0.113725, 1, 0.015686)
                            element._button._instance:SetAttribute("Owned", true)
                        else
							-- print("Not enough money")
						end
					end)
					:catch(function(err)
						warn("Request failed:", err)
					end)
    else
        -- print("no Money Baby")
    end
end