--!nonstrict

--[=[
	A gun's own screens -- its ammo box, its crosshair, a touch screen's Shoot
	and Aim buttons -- never left up with the gun out of the hands (the user,
	12-02: "the ui for the blaster is on while i have no blaster equipped").

	Each gun's controller (BlasterController, TeslaGunController) puts them up
	and away as its tool says it was equipped and unequipped, heard by the
	gun's own script inside the tool. Should that ever go unheard, the
	screens stay up for good: they live in PlayerGui, not in the tool. A gun
	tier bought with the gun out does it (the user, 12-02: "wasnt because i
	bought a new blaster in the upgrade tree whiule having it equipped?"):
	GunsService destroys the gun in the hands, its script with it, before a
	deferred Unequipped comes round to that script.

	So this, run by the game's own client rather than by any tool, checks
	every gun's controller as a tool leaves the hands, and every SWEEP
	seconds besides: one whose gun is not in the character's hands is put
	away as unequipping does, its screens shut whatever that left of them;
	one whose gun is in the hands but was never drawn is drawn.
]=]

local Players = game:GetService("Players")

local BlasterController = shared("BlasterController")
local TeslaGunController = shared("TeslaGunController")
local ThirdPersonAimController = shared("ThirdPersonAimController")

local LocalPlayer = Players.LocalPlayer

-- Seconds between checks with nothing having left the hands
local SWEEP = 0.5

local BlasterUiController = {}

function BlasterUiController:onInit() end

-- Whether `controller`'s gun is in this player's character's hands
local function held(controller): boolean
	local character = LocalPlayer.Character
	local tool = controller.blaster
	return character ~= nil and tool ~= nil and tool.Parent == character
end

-- `controller`'s gun not in the hands: unequipped as the tool's own Unequipped
-- would have, and its screens shut whatever that left of them
local function putAway(controller)
	if controller.equipped then
		local ok, err = pcall(controller.unequip, controller)
		if not ok then
			warn("[BlasterUi] putting a gun away failed:", err)
		end
	end
	local gui = controller.guiController
	if gui and gui.enabled then
		gui:disable()
	end
	local touch = controller.touchInputController
	if touch and touch.enabled then
		touch:disable()
	end
end

-- `controller`'s gun in the hands but never drawn: drawn, as the tool's own
-- Equipped would have -- a gun handed straight into the hands (a tier bought
-- with the old one out: GunsService) can get there before its script listens
local function drawOut(controller)
	local ok, err = pcall(controller.equip, controller)
	if not ok then
		warn("[BlasterUi] drawing a gun failed:", err)
	end
end

-- Every gun out of the hands put away before any in them is drawn: a gun put
-- away after the next was drawn took the new one's aim with it (the user,
-- 12-07; BlasterController.draw) -- the blasters' list comes first, so the
-- Tesla gun was put away only after the blaster it was swapped for was drawn
function BlasterUiController:_check()
	local toDraw = {}
	for _, list in { BlasterController.all(), TeslaGunController.all() } do
		for _, controller in list do
			if not held(controller) then
				putAway(controller)
			elseif not controller.equipped then
				table.insert(toDraw, controller)
			end
		end
	end
	for _, controller in toDraw do
		drawOut(controller)
	end
end

function BlasterUiController:onStart()
	-- The gun camera's over-the-shoulder step kept from here, a script that
	-- stays: bound from a gun's own, it went with that gun when it was
	-- destroyed (a new tier, the next gun unlocked), and no gun after it went
	-- over the shoulder -- the reticle on the head (the user, 12-10, from the
	-- Cutscene place's fix; ThirdPersonAimController)
	ThirdPersonAimController.start()

	local function watch(character: Model)
		character.ChildRemoved:Connect(function(child)
			if child:IsA("Tool") then
				self:_check()
			end
		end)
	end
	LocalPlayer.CharacterAdded:Connect(watch)
	if LocalPlayer.Character then
		watch(LocalPlayer.Character)
	end

	task.spawn(function()
		while true do
			task.wait(SWEEP)
			self:_check()
		end
	end)
end

return BlasterUiController
