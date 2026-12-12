local CollectionService = game:GetService("CollectionService")

local NetworkSettings = shared("NetworkSettings")

local NPC_TAG = NetworkSettings.NPC_TAG

--[=[
	The network id of the NPC a ray hit, or nil if it did not hit one.

	NPCs are the one thing in this game a ray cannot resolve the ordinary way.
	Everything else the blaster damages is a character with a Humanoid the server
	can look at; an NPC has no Humanoid on the client and no parts at all on the
	server, so a hit has to be reported by id and taken on trust.

	The id is the model's name, which the client sets from the network id when it
	builds the rig. The tag is what says the name means that -- without it this
	would be reading an id out of whatever model happened to be in the way.

	The model is returned too, for anything that wants to measure where on the
	NPC the ray landed.
]=]
local function taggedNpcFromRay(instance: Instance?): (number?, Model?)
	-- Walked all the way up rather than stopping at the first Model. A rig with
	-- any nested model in it -- an accessory, a weapon, anything the artist
	-- grouped -- would otherwise hand back that inner model, which carries no
	-- tag, and every shot at that enemy would silently miss.
	local node = instance

	while node do
		if node:IsA("Model") and CollectionService:HasTag(node, NPC_TAG) then
			return tonumber(node.Name), node
		end

		node = node.Parent
	end

	return nil
end

return taggedNpcFromRay
