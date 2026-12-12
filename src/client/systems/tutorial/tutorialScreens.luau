--!nonstrict

--[=[
	The rest of the HUD put away while the tutorial's panel is up: only what
	is kept stays -- the panel, the aim dot, whatever a step needs on screen --
	and the hotbar, which is Satchel's own screen, not one of UIController's.

	The HUD is one ScreenGui holding nearly everything -- the dot, the
	Day/Night bar, health, dollars, notifications -- so it is put away a piece
	at a time rather than a screen at a time (UIController:HideScreens): every
	GuiObject in it that is neither kept nor on the way to something kept is
	shrunk away to nothing by a UIScale -- its own turned down, if it has one --
	and everything inside a kept one is left to its own code.

	Shrunk, never made invisible, as SpawnIntroController puts the UI away for
	the intro: whatever the HUD's own code shows or hides meanwhile -- a
	notification, the bar of a barrel filling -- it does to the piece itself,
	so the piece comes back exactly as its code has it by then. Hiding them
	and remembering what their code wanted instead missed every hide of a
	piece already hidden, and, signals being deferred, took this module's own
	hides for theirs: nothing came back at all.

	A piece with a UIScale of its own is shrunk by that one -- a GuiObject
	heeds only one -- and its own code may turn it up again while it is away:
	a button's springs own its scale, and snap it back to full as the button
	hides (UiButton), so one shown and hidden by its controller -- the Drop
	button, with every fence carried -- came straight back. Held at nothing
	all the same, whatever turns it up; what it was turned to kept, for when
	it comes back.

	  tutorialScreens.only(keep)   keep: { GuiObject } -- the rest put away;
	                               again with another keep, it follows
	  tutorialScreens.release()    everything back as its own code has it
]=]

local UIController = shared("UIController")

local tutorialScreens = {}

local HIDE_NAME = "TutorialHide"
-- At or under this a scale is this module's own holding a piece away --
-- whatever the engine keeps of the 0 it was set to -- never a size the piece's
-- own code gave it: not taken for what it was turned to, and never put back
-- (held). Taken for one once, the Start Night button came back at that, all
-- but nothing: there by its size, for the spotlight, and not to be seen.
local AWAY = 0.05

-- [put away] = { scale = what shrinks it, was = what that scale was -- or was
-- last turned to by the piece's own code -- when it is the piece's own, and
-- held = what keeps it at nothing meanwhile }
local hidden: { [GuiObject]: { scale: UIScale, was: number?, held: RBXScriptConnection? } } = {}

local function hide(gui: GuiObject)
	if hidden[gui] then
		return
	end
	local scale = gui:FindFirstChildOfClass("UIScale")
	if scale then
		local entry = { scale = scale, was = scale.Scale }
		-- Its own, so its own code may turn it up while it is away: held at
		-- nothing, what it was turned to kept for when it comes back -- not
		-- this module's own 0 seen coming round again (AWAY)
		entry.held = scale:GetPropertyChangedSignal("Scale"):Connect(function()
			if hidden[gui] == entry and scale.Scale > AWAY then
				entry.was = scale.Scale
				scale.Scale = 0
			end
		end)
		hidden[gui] = entry
	else
		scale = Instance.new("UIScale")
		scale.Name = HIDE_NAME
		hidden[gui] = { scale = scale }
	end
	scale.Scale = 0
	scale.Parent = gui
end

local function show(gui: GuiObject)
	local entry = hidden[gui]
	if not entry then
		return
	end
	hidden[gui] = nil
	if entry.held then
		entry.held:Disconnect()
	end
	if entry.was then
		-- Never back at all but nothing: full size, rather than gone for good
		entry.scale.Scale = if entry.was > AWAY then entry.was else 1
	else
		entry.scale:Destroy()
	end
end

-- Whether `gui` is inside one of `keep`
local function inside(gui: Instance, keep: { [Instance]: boolean }): boolean
	local at = gui.Parent
	while at do
		if keep[at] then
			return true
		end
		at = at.Parent
	end
	return false
end

-- Everything in `container` put away but what is kept and the way to it
local function hideAround(container: Instance, keep: { [Instance]: boolean }, onTheWay: { [Instance]: boolean })
	for _, child in container:GetChildren() do
		if not child:IsA("GuiObject") or keep[child] then
			continue
		end
		if onTheWay[child] then
			hideAround(child, keep, onTheWay)
		else
			hide(child)
		end
	end
end

-- Only `list`, and the way to each of them, left of UIController's screens
function tutorialScreens.only(list: { GuiObject })
	local keep, onTheWay = {}, {}
	for _, gui in list do
		keep[gui] = true
		local at = gui.Parent
		while at and not at:IsA("LayerCollector") do
			onTheWay[at] = true
			at = at.Parent
		end
	end

	-- Kept now, on the way to something kept, or inside it: back as it was
	for gui in hidden do
		if keep[gui] or onTheWay[gui] or inside(gui, keep) then
			show(gui)
		end
	end
	for _, screen in UIController:GetScreenGuis() do
		hideAround(screen, keep, onTheWay)
	end
end

-- Everything put away back as its own code has it
function tutorialScreens.release()
	for gui in hidden do
		show(gui)
	end
end

return tutorialScreens
