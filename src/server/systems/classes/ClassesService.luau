--!nonstrict
local Net = shared("Net")
local Classes = shared("Classes")

local ns = Net.Server("Classes")
local buyClassRpc = ns:Rpc("BuyClass")
local equipClassRpc = ns:Rpc("EquipClass")

local ClassesService = {}

function ClassesService:onInit() end

function ClassesService:onStart()
	buyClassRpc:OnRequest(function(player, classId)
		local user = player
		if not user then return false end

		local owned = user:get("OwnedClasses")
		if table.find(owned, classId) then
			return false
		end

		local classData = Classes[classId]
		if not classData then return false end

		local tickets = user:get("Tickets")
		if tickets < classData.Price then return false end

		user:take("Tickets", classData.Price)
		user:push("OwnedClasses", classId)
		return true
	end)

	equipClassRpc:OnRequest(function(player, classId)
		-- player is the Aether wrapped user (Net resolves it via _userResolver)
		local user = player
		if not user then return false end

		local owned = user:get("OwnedClasses")
		if not table.find(owned, classId) then
			return false
		end

		user:set("EquippedClass", classId)

		return true
	end)

end

return ClassesService
