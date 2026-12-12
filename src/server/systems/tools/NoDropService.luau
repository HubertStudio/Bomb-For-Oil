--!nonstrict

--[=[
	Nothing a player holds can be dropped (the user, 11-16: "any equiped item
	should not be dropable"). Every Tool that comes into a player's Backpack or
	character -- the bomb, the totem, the gun, whatever hands it out -- has
	CanBeDropped turned off, so Backspace does nothing with it.

	Done here for all of them rather than on each asset or wherever each one is
	handed out: the bombs and totems come out of Assets with it on (the guns
	already have it off), and whatever hands out a tool next is covered too.
]=]

local Observers = shared("Observers")

local NoDropService = {}

local function keep(child: Instance)
	if child:IsA("Tool") and child.CanBeDropped then
		child.CanBeDropped = false
	end
end

-- Every tool in `holder` now, and every one that comes into it
local function watch(holder: Instance): RBXScriptConnection
	for _, child in holder:GetChildren() do
		keep(child)
	end
	return holder.ChildAdded:Connect(keep)
end

function NoDropService:onInit() end

function NoDropService:onStart()
	Observers.observePlayer(function(player)
		-- A new Backpack comes with every spawn
		local backpack: RBXScriptConnection? = nil
		local function onChild(child: Instance)
			if child:IsA("Backpack") then
				if backpack then
					backpack:Disconnect()
				end
				backpack = watch(child)
			end
		end
		for _, child in player:GetChildren() do
			onChild(child)
		end
		local children = player.ChildAdded:Connect(onChild)

		return function()
			children:Disconnect()
			if backpack then
				backpack:Disconnect()
			end
		end
	end)

	Observers.observeCharacter(function(_player, character)
		local connection = watch(character)
		return function()
			connection:Disconnect()
		end
	end)
end

return NoDropService
