--!nonstrict

--[=[
	All the game's UI out of sight while one screen takes the whole of it, and
	back exactly as it was afterwards (the user, 12-04: "when opening shop all
	the rest of the ui should be visible off, everything, only shop frame
	should be visible and turn visibility of the closed ui when shop is
	closed. be carefull so it never bugs the game!!!").

	  uiCurtain.hide("PassShop", { [shopGui] = true })   -- all but the shop
	  uiCurtain.show("PassShop")                         -- all back

	What goes, and how -- each way one that nothing else in the game uses, so
	whatever the game does to its UI meanwhile still holds once it is back:

	  - A gun in the hands: put away, as the player putting it away does, so
	    its own code takes its screens down -- its ammo box, its reticle, a
	    touch screen's Shoot and Aim -- and taken out again once all is back.
	    Its screens are never touched from outside: the ammo box's code sizes
	    it by its screen's own UIScale and measures where it drew, keeping
	    what it misses by for every gun after (GuiController: trim), and with
	    that UIScale turned down it lost its place (the user, 12-04: "it
	    breaks the blaster UI"). Only a gun: a totem's tool in the hands is
	    how a totem is carried, so it stays where it is.
	  - Every screen in PlayerGui (the HUD, the hotbar, prompts, the touch
	    thumbstick, messages; SurfaceGuis kept there): its contents shrunk to
	    nothing by a UIScale put on it, as the spawn shot does at every join
	    (SpawnIntroController) -- never switched off (Enabled): the game
	    switches its screens on and off itself. Not one with a UIScale of
	    its own: its code sizes it by that (the gun's screens, put away
	    above), so it is left alone.
	  - Every BillboardGui, in PlayerGui or the world: hidden from this
	    player (PlayerToHideFrom), which nothing else in the game sets.
	  - Roblox's own: chat, the player list, emotes and the rest -- not the
	    health bar or items bar, which the game keeps off for good -- and
	    the chat bubbles: only those that were on, and only those put back.
	  - Anything of these that turns up while hidden, the same way.

	By owner: something hidden by two comes back only once both let it go,
	so two never undo each other. Each thing is put away in a pcall of its
	own: one that cannot be never stops the rest, nor whoever asked.
]=]

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local TextChatService = game:GetService("TextChatService")

local isGunTool = shared("isGunTool")
local OnboardingPhase = shared("OnboardingPhase")

local LocalPlayer = Players.LocalPlayer

-- The UIScale put on a screen to shrink it away
local HIDE_NAME = "UiCurtainHide"
-- Roblox's own refuses while it is still starting: tried again this often,
-- this many times
local CORE_RETRY = 0.25
local CORE_TRIES = 40
-- A gun put away comes back to the hands this long after the UI is: once the
-- HUD its ammo box stands on has been laid out again
local BACK_IN_HAND = 0.1
-- The player carrying something (BarracksService, BarrelService): no gun taken
-- out then -- one taken out sells a defence carried overhead (DefenceController)
local CARRYING = { "Carry", "Defence", "Barrel" }
-- Who the gun keeper (BlasterUiController) puts the gun away for, while the
-- Cutscene place plays its cutscene. The gun is put away and back by it then,
-- the tool left in the hands: nothing moves in or out of them for anything
-- else to answer -- the cutscene's server puts the gun straight back in the
-- hand (CutsceneService), and the two fought over it. Any other time, the
-- tool goes to the Backpack and back.
local KEEPER_OWNER = "uiCurtain"

local uiCurtain = {}

-- [owner] = what it keeps in sight
local keeps: { [string]: { [Instance]: boolean } } = {}

-- [LayerCollector] = how it was put away, and by which owners
local hidden = {}
-- [CoreGuiType] = the owners that switched it off
local coreBy: { [Enum.CoreGuiType]: { [string]: boolean } } = {}
-- The chat bubbles, while switched off: by which owners
local bubblesBy: { [string]: boolean }? = nil
local bubbles: Instance? = nil

-- Looking out for new UI while anything is hidden
local watches: { RBXScriptConnection } = {}

-- The hands: the owners keeping guns out of them, the gun put away and whose
-- hands it was in, what puts away one taken out meanwhile, and a count bumped
-- each time they are taken or let go of -- a gun waiting to come back
-- (BACK_IN_HAND) comes back only if nothing has happened since
local handsBy: { [string]: boolean } = {}
local gunAway: Tool? = nil
local gunCharacter: Model? = nil
local handsWatch: RBXScriptConnection? = nil
local handsTurn = 0
-- The gun keeper the gun was put away with, while it is
local gunKept = nil

local function keptBy(owner: string, gui: Instance): boolean
	local keep = keeps[owner]
	if not keep then
		return true
	end
	for kept in keep do
		if gui == kept or gui:IsDescendantOf(kept) then
			return true
		end
	end
	return false
end

-- ---------------------------------------------------------------------------- the hands

-- The game's gun keeper (BlasterUiController), if it has a real one -- not the
-- framework's stand-in for a module it does not have -- and the cutscene is on
local function gunKeeper()
	if not OnboardingPhase.isCutscene() then
		return nil
	end
	local ok, keeper = pcall(function()
		return shared("BlasterUiController")
	end)
	if
		ok
		and type(keeper) == "table"
		and not rawget(keeper, "IsFakeModule")
		and type(rawget(keeper, "setAway")) == "function"
	then
		return keeper
	end
	return nil
end

-- The gun in `character`'s hands, if one is, put away -- and kept as the one to
-- come back
local function putGunAway(character: Model)
	local tool = character:FindFirstChildOfClass("Tool")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not (tool and humanoid and isGunTool(tool)) then
		return
	end
	gunAway, gunCharacter = tool, character
	humanoid:UnequipTools()
end

-- `tool` back in `character`'s hands, unless the moment for it has passed: a
-- new character, a dead one, something in the hands or carried, the gun gone
local function takeGunOut(tool: Tool, character: Model)
	if LocalPlayer.Character ~= character then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 or character:FindFirstChildOfClass("Tool") then
		return
	end
	local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
	if not backpack or tool.Parent ~= backpack then
		return
	end
	for _, attribute in CARRYING do
		if LocalPlayer:GetAttribute(attribute) then
			return
		end
	end
	humanoid:EquipTool(tool)
end

-- Guns out of the hands for `owner`: the one held put away, and any taken out
-- meanwhile put away too (that one is the one to come back, as the last wanted)
local function emptyHands(owner: string)
	local first = next(handsBy) == nil
	handsBy[owner] = true
	if not first then
		return
	end
	handsTurn += 1
	-- Put away by the gun keeper, if there is one (KEEPER_OWNER)
	local keeper = gunKeeper()
	if keeper then
		gunKept = keeper
		keeper.setAway(KEEPER_OWNER, true)
		return
	end
	-- A gun still waiting to come back stays the one to (gunAway), unless the
	-- character it was put away from is gone
	local character = LocalPlayer.Character
	if gunCharacter ~= character then
		gunAway, gunCharacter = nil, nil
	end
	if not character then
		return
	end
	putGunAway(character)
	handsWatch = character.ChildAdded:Connect(function(child)
		if not child:IsA("Tool") then
			return
		end
		-- Once it has finished arriving: never moved again mid-move
		task.defer(function()
			if next(handsBy) ~= nil and child.Parent == character then
				local ok, problem = pcall(putGunAway, character)
				if not ok then
					warn("[uiCurtain] could not put a gun away:", problem)
				end
			end
		end)
	end)
end

-- `owner` lets go of the hands: once nobody holds them, the gun put away back
-- in them, BACK_IN_HAND later
local function freeHands(owner: string)
	if not handsBy[owner] then
		return
	end
	handsBy[owner] = nil
	if next(handsBy) ~= nil then
		return
	end
	if handsWatch then
		handsWatch:Disconnect()
		handsWatch = nil
	end
	handsTurn += 1
	local turn = handsTurn
	-- Put away by the gun keeper: drawn again BACK_IN_HAND later, unless hidden
	-- again meanwhile
	local keeper = gunKept
	if keeper then
		gunKept = nil
		task.delay(BACK_IN_HAND, function()
			if turn == handsTurn then
				keeper.setAway(KEEPER_OWNER, false)
			end
		end)
		return
	end
	if not gunAway then
		return
	end
	task.delay(BACK_IN_HAND, function()
		-- Hidden again meanwhile: it waits for that to end
		if turn ~= handsTurn then
			return
		end
		local tool, character = gunAway, gunCharacter
		gunAway, gunCharacter = nil, nil
		if tool and character then
			local ok, problem = pcall(takeGunOut, tool, character)
			if not ok then
				warn("[uiCurtain] could not take the gun out again:", problem)
			end
		end
	end)
end

-- ---------------------------------------------------------------------------- the screens

local function forget(gui: Instance, entry)
	if hidden[gui] == entry then
		hidden[gui] = nil
	end
	if entry.gone then
		entry.gone:Disconnect()
	end
end

-- `gui` put away for `owner`, unless it keeps it, or the screen is sized by a
-- UIScale of its own
local function hideGui(gui: LayerCollector, owner: string)
	if keptBy(owner, gui) then
		return
	end
	local entry = hidden[gui]
	if entry then
		entry.by[owner] = true
		return
	end

	entry = { by = { [owner] = true } }
	if gui:IsA("BillboardGui") then
		entry.billboard = true
		entry.was = gui.PlayerToHideFrom
		gui.PlayerToHideFrom = LocalPlayer
	else
		local scale = gui:FindFirstChildOfClass("UIScale")
		if scale and scale.Name ~= HIDE_NAME then
			-- Its own: left alone (the gun's screens, put away with the gun)
			return
		end
		if not scale then
			scale = Instance.new("UIScale")
			scale.Name = HIDE_NAME
			scale.Archivable = false
		end
		scale.Scale = 0
		scale.Parent = gui
		entry.scale = scale
	end
	-- Gone while hidden: nothing to put back
	entry.gone = gui.Destroying:Connect(function()
		forget(gui, entry)
	end)
	hidden[gui] = entry
end

-- `gui` let go of by `owner`: back as it was once nobody holds it
local function showGui(gui: LayerCollector, entry, owner: string)
	if not entry.by[owner] then
		return
	end
	entry.by[owner] = nil
	if next(entry.by) ~= nil then
		return
	end
	forget(gui, entry)
	if entry.billboard then
		-- Unless something else has set it meanwhile (nothing in the game does)
		if gui.PlayerToHideFrom == LocalPlayer then
			gui.PlayerToHideFrom = entry.was
		end
	else
		entry.scale:Destroy()
	end
end

local function tryHide(gui: Instance, owner: string)
	local ok, problem = pcall(hideGui, gui, owner)
	if not ok then
		warn("[uiCurtain] could not hide", gui:GetFullName(), problem)
	end
end

-- Something new: put away for everyone hiding
local function arrived(gui: Instance)
	for owner in keeps do
		tryHide(gui, owner)
	end
end

local function watch()
	if #watches > 0 then
		return
	end
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if playerGui then
		table.insert(
			watches,
			playerGui.DescendantAdded:Connect(function(descendant)
				if next(keeps) ~= nil and descendant:IsA("LayerCollector") then
					arrived(descendant)
				end
			end)
		)
	end
	table.insert(
		watches,
		workspace.DescendantAdded:Connect(function(descendant)
			if next(keeps) ~= nil and descendant:IsA("BillboardGui") then
				arrived(descendant)
			end
		end)
	)
end

local function unwatch()
	for _, connection in watches do
		connection:Disconnect()
	end
	table.clear(watches)
end

-- ---------------------------------------------------------------------------- Roblox's own

-- Roblox's own, and the bubbles, switched off for `owner`: those that were on
local function hideCore(owner: string)
	task.spawn(function()
		local pending = {}
		for _, coreType in Enum.CoreGuiType:GetEnumItems() do
			if
				coreType ~= Enum.CoreGuiType.All
				and coreType ~= Enum.CoreGuiType.Health
				and coreType ~= Enum.CoreGuiType.Backpack
			then
				pending[coreType] = true
			end
		end
		for _ = 1, CORE_TRIES do
			if not keeps[owner] then
				return
			end
			for coreType in pending do
				local by = coreBy[coreType]
				if by then
					-- Already off for another: held for this one too
					by[owner] = true
					pending[coreType] = nil
					continue
				end
				local ok, enabled = pcall(StarterGui.GetCoreGuiEnabled, StarterGui, coreType)
				if ok and not enabled then
					-- Off already, by the game: not ours to switch back on
					pending[coreType] = nil
				elseif ok and pcall(StarterGui.SetCoreGuiEnabled, StarterGui, coreType, false) then
					coreBy[coreType] = { [owner] = true }
					pending[coreType] = nil
				end
			end
			if next(pending) == nil then
				return
			end
			task.wait(CORE_RETRY)
		end
	end)

	if bubblesBy then
		bubblesBy[owner] = true
	else
		local config = TextChatService:FindFirstChildOfClass("BubbleChatConfiguration")
		if config and config.Enabled then
			config.Enabled = false
			bubbles, bubblesBy = config, { [owner] = true }
		end
	end
end

local function showCore(owner: string)
	for coreType, by in coreBy do
		if by[owner] then
			by[owner] = nil
			if next(by) == nil then
				coreBy[coreType] = nil
				pcall(StarterGui.SetCoreGuiEnabled, StarterGui, coreType, true)
			end
		end
	end
	if bubblesBy and bubblesBy[owner] then
		bubblesBy[owner] = nil
		if next(bubblesBy) == nil then
			if bubbles and bubbles.Parent then
				bubbles.Enabled = true
			end
			bubbles, bubblesBy = nil, nil
		end
	end
end

-- ---------------------------------------------------------------------------- API

--[=[
	All UI but what `keep` holds -- those instances and everything in them --
	out of sight for `owner`, and any gun out of the hands, until show(owner).
	Again for an owner already hiding: nothing.
]=]
function uiCurtain.hide(owner: string, keep: { [Instance]: boolean }?)
	if keeps[owner] then
		return
	end
	keeps[owner] = keep or {}

	-- The gun first: its own code takes its screens down
	local ok, problem = pcall(emptyHands, owner)
	if not ok then
		warn("[uiCurtain] could not put the gun away:", problem)
	end

	watch()
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if playerGui then
		for _, descendant in playerGui:GetDescendants() do
			if descendant:IsA("LayerCollector") then
				tryHide(descendant, owner)
			end
		end
	end
	for _, descendant in workspace:GetDescendants() do
		if descendant:IsA("BillboardGui") then
			tryHide(descendant, owner)
		end
	end

	ok, problem = pcall(hideCore, owner)
	if not ok then
		warn("[uiCurtain] could not hide Roblox's own UI:", problem)
	end
end

-- Everything `owner` put away back as it was, but what another still holds
function uiCurtain.show(owner: string)
	if not keeps[owner] then
		return
	end
	keeps[owner] = nil
	if next(keeps) == nil then
		unwatch()
	end

	-- A copy: each one let go of is taken out of `hidden`
	for gui, entry in table.clone(hidden) do
		local ok, problem = pcall(showGui, gui, entry, owner)
		if not ok then
			warn("[uiCurtain] could not show", gui:GetFullName(), problem)
		end
	end

	local ok, problem = pcall(showCore, owner)
	if not ok then
		warn("[uiCurtain] could not show Roblox's own UI:", problem)
	end

	-- The gun last, once the screens it stands on are back
	ok, problem = pcall(freeHands, owner)
	if not ok then
		warn("[uiCurtain] could not give the gun back:", problem)
	end
end

-- Whether `owner` has everything put away now
function uiCurtain.isHiding(owner: string): boolean
	return keeps[owner] ~= nil
end

return uiCurtain
