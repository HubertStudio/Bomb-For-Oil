--!nonstrict

--[=[
	A sign on the upgrade marker of every defence that may not be bought yet:
	the tycoon's own sign (UpgradePanel), where its sign goes, drawn locked
	(upgradeBoardFace's info.locked) -- dark, a lock, and which defence to
	unlock first (the user, 12-04: "i need a panel for the locked defences
	(you should put it where ) the upgrade panel is (the tycoon upgrade
	button) and you should have a lock icon and telling the player to unlock
	the previous defence first").

	The defences are bought in BarrackConfig.Unlocks' order, each once the
	one before it is (BarracksService). Until then its marker in
	workspace.Buttons ("Upgrade" .. defence) stands there untagged; the
	server tags it TycoonButton the moment it may be bought, the tycoon's
	sign goes up on it then (TycoonController), and this one comes down. The
	first in the order is tagged from the start, so it never has one.

	Pressed, it says the same in a toast. The marker's see-through pad is out
	of sight under it, as under the tycoon's sign, and left so when this one
	comes down: the tycoon's sign takes the marker over, and shows the pad
	again itself if it ever comes down.
]=]

local CollectionService = game:GetService("CollectionService")

local BarrackConfig = shared("BarrackConfig")
local UpgradePanel = shared("UpgradePanel")
local notifyError = shared("notifyError")
local upgradeBenefits = shared("upgradeBenefits")

local BUTTONS_FOLDER = "Buttons"
-- The server's mark on a marker that may be bought (BarracksService)
local BUTTON_TAG = "TycoonButton"
local WAIT_FOR_BUTTONS = 30

-- "ARCHER TOWER" -> "Archer Tower", for the toast
local function titleCase(words: string): string
	return (string.gsub(string.lower(words), "(%a)(%w*)", function(first, rest)
		return string.upper(first) .. rest
	end))
end

--[=[
	One marker looked after: its sign while it is up, or what waits for the
	marker's first part to stand it on (streamed in after the marker).
]=]
type Watch = {
	panel: any?,
	waiting: RBXScriptConnection?,
}

local LockedDefencePanelController = {}

function LockedDefencePanelController:onStart()
	-- [marker name] = the defence before it in the order ("UpgradeTrap" =
	-- "Fence")
	local previous: { [string]: string } = {}
	local unlocks = BarrackConfig.Unlocks or {}
	for index = 2, #unlocks do
		local defence, before = unlocks[index].unclock, unlocks[index - 1].unclock
		if type(defence) == "string" and type(before) == "string" then
			previous["Upgrade" .. defence] = before
		end
	end

	local watched: { [Instance]: Watch } = {}
	local buttons: Instance? = nil

	local function takeDown(watch: Watch)
		if watch.waiting then
			watch.waiting:Disconnect()
			watch.waiting = nil
		end
		if watch.panel then
			watch.panel:Destroy()
			watch.panel = nil
		end
	end

	-- `marker`'s sign up while it is untagged, down once it is tagged
	local function refresh(marker: Instance)
		local watch = watched[marker]
		if not (watch and buttons and marker:IsDescendantOf(buttons)) then
			return
		end
		if CollectionService:HasTag(marker, BUTTON_TAG) then
			takeDown(watch)
			return
		end
		if watch.panel or watch.waiting then
			return
		end

		local function putUp(): boolean
			local pad = marker.PrimaryPart or marker:FindFirstChildWhichIsA("BasePart", true)
			if not pad then
				return false
			end
			pad.LocalTransparencyModifier = 1
			local before = upgradeBenefits.title("Upgrade" .. previous[marker.Name])
			local panel = UpgradePanel.new(marker, function()
				notifyError(("Unlock the %s first!"):format(titleCase(before)))
			end)
			panel:SetInfo({
				title = upgradeBenefits.title(marker.Name),
				chip = false,
				glyph = "g_lock",
				locked = true,
				message = ("UNLOCK %s FIRST"):format(before),
			})
			watch.panel = panel
			return true
		end

		if not putUp() then
			watch.waiting = marker.DescendantAdded:Connect(function(descendant)
				if watched[marker] ~= watch or watch.panel or not descendant:IsA("BasePart") then
					return
				end
				if CollectionService:HasTag(marker, BUTTON_TAG) or putUp() then
					if watch.waiting then
						watch.waiting:Disconnect()
						watch.waiting = nil
					end
				end
			end)
		end
	end

	-- A locked defence's marker: named for one after the first, and the
	-- outermost of that name, the one the server tags (BarracksService
	-- tagButtons)
	local function isMarker(instance: Instance): boolean
		local name = instance.Name
		if not (previous[name] and buttons) then
			return false
		end
		local outer = instance:FindFirstAncestor(name)
		return not (outer and outer:IsDescendantOf(buttons))
	end

	local function add(instance: Instance)
		if watched[instance] or not isMarker(instance) then
			return
		end
		if not instance:IsA("Model") then
			warn(("LockedDefencePanelController: '%s' is not a Model, so it gets no sign"):format(instance:GetFullName()))
			return
		end
		watched[instance] = {}
		refresh(instance)
	end

	local function remove(instance: Instance)
		local watch = watched[instance]
		if watch then
			watched[instance] = nil
			takeDown(watch)
		end
	end

	-- Unlocked: the tycoon's sign takes over. Locked again: back up, after
	-- the tycoon's sign has come down and shown the pad again
	CollectionService:GetInstanceAddedSignal(BUTTON_TAG):Connect(function(instance)
		if watched[instance] then
			refresh(instance)
		end
	end)
	CollectionService:GetInstanceRemovedSignal(BUTTON_TAG):Connect(function(instance)
		if watched[instance] then
			task.defer(refresh, instance)
		end
	end)

	task.spawn(function()
		local folder = workspace:WaitForChild(BUTTONS_FOLDER, WAIT_FOR_BUTTONS)
		if not folder then
			warn(("LockedDefencePanelController: no workspace.%s for the locked defences' signs"):format(BUTTONS_FOLDER))
			return
		end
		buttons = folder
		for _, descendant in folder:GetDescendants() do
			add(descendant)
		end
		folder.DescendantAdded:Connect(add)
		folder.DescendantRemoving:Connect(remove)
	end)
end

return LockedDefencePanelController
