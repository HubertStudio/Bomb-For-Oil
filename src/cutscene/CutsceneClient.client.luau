--[[
	CutsceneClient

	Fetches the cutscene data from the server and plays it. Handles the presentation around the
	playback: fade in/out, letterbox bars, the Skip button, hiding the HUD and locking the player's
	controls.

	In this game it plays as the player arrives in the Cutscene place: the moment the black they
	come in under starts to lift, ReplicatedFirst.Cutscene sets their CutsceneRunning attribute,
	and the cutscene takes over from it. (The server firing CutsceneRemotes.Play still plays it
	too.) Around the playback, for this game:

	  * The scene is put in for it and taken out after. The cutscene's rigs, props and lights live
	    in ReplicatedStorage.CutsceneScene -- its Workspace folder goes into workspace, its Map
	    folder into workspace.Map -- and stand nowhere in the world the rest of the time.
	  * The hero is the player: the scene's stand-ins (STAND_INS, one for each part of it) dressed
	    as their own character -- its skin, clothes, packages and accessories, read off it before it
	    is hidden. Each keeps everything the cutscene animates on it: its joints, what it holds, and
	    its face (FACE_NAME), whose expressions are keyed shot by shot -- on the head that face was
	    made for, whatever head the player has (dressAs). The expressions load as it plays
	    (loadFaces).
	  * The gun in the hero's hands is the player's own (STARTER_GUN, the game's copy of the one
	    CutsceneService hands them), in place of the scene's rifle (SCENE_GUN): carried where the
	    cutscene moves the rifle, shown when it is, and come to rest in the right hand the way the
	    game holds it (holdStarterGun).
	  * The light it was made under (CutsceneScene.Lighting: Lighting's properties as attributes,
	    and its effects' in folders named by their class) while it plays, over the game's own -- the
	    night's setup, which the server puts in (DayNightLighting) -- with an effect of it the game
	    has none of made for it (applyLight); the game's back after.
	  * The player's own character out of sight, gun and all, and every other screen -- the HUD,
	    the aiming dot, the look-at line -- put away; all of it back after. The screens shrunk
	    away rather than switched off, so each comes back as the game has it by then (hideScreens).
	  * A few seconds before the end (ZOMBIES_LEAD), the player's CutsceneEnding attribute: the
	    game's first zombies come out, held at their spawn, lifted out of the shots with the base's
	    props -- and come down with them under the black (bringPropsBack), there as it lifts.
	  * A Skip button (SKIP_SCREEN_NAME), from a moment into the first shot until the picture fades
	    out by itself: the picture and its sound faded out together, and the cutscene over as it is
	    at its own end -- the game's first zombies called out then, should they not be out yet, and
	    the black held until they have come (waitForZombies), so they stand at the spawn as it lifts
	    all the same (the user, 12-09: "allow the player to skip the cutscene ... keep in mind that
	    now you are prerendering some zombies").
	  * Over -- finished, skipped, or never able to start -- the player's CutsceneRunning attribute
	    goes false, and the game goes on: the horde, then the night (CutsceneController,
	    CutsceneService).
	  * The place goes on to the tutorial on the same server once the cutscene's night ends
	    (CutsceneService:ToTutorial), the screen black for it first (the player's TutorialSwitch
	    attribute). A cutscene still playing then -- a player who came in late, the switch
	    brought on by someone else -- is stopped where it is, its sound with it, and everything
	    put back at once under that black, before the tutorial's intro puts the screens away for
	    itself.
	  * The world is the tutorial's: its map in workspace.mao, and a TemplateR6 of its own
	    standing in it. The scene's own copies are what the cutscene's paths find
	    (CutscenePlayer's roots), and its map props go into a workspace.Map of their own.
]]

local CollectionService = game:GetService("CollectionService")
local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("CutsceneRemotes")
local CutscenePlayer = require(ReplicatedStorage:WaitForChild("CutscenePlayer"))

local FADE_TIME = 0.6
-- The map along the cutscene's camera path, asked of the server (prestream), each place on it for
-- STREAM_TIMEOUT at most: only the first shot's waited for under the black, STREAM_FIRST_WAIT at
-- most, the rest streaming in while it plays (the user, 12-11: "Start the cinematic sooner")
local STREAM_TIMEOUT = 6
local STREAM_FIRST_WAIT = 3

-- Set true by ReplicatedFirst.Cutscene as the black the player arrives under lifts; set false
-- here once the cutscene is over
local RUNNING_ATTRIBUTE = "CutsceneRunning"
-- Set true here ZOMBIES_LEAD seconds before the cutscene's end: the game's first zombies come out
-- then, held at their spawn and lifted out of its shots with the props, to be there as the black
-- lifts (CutsceneController, propLift)
local ENDING_ATTRIBUTE = "CutsceneEnding"
local ZOMBIES_LEAD = 5
-- The Skip button, on a screen of its own (buildGui): shown SKIP_SHOW_AFTER into the first shot --
-- so a tap still meant for the black before it does not land on it -- and faded in and out over
-- SKIP_SHOW_FADE, its background to SKIP_BACKGROUND. Pressed: the picture and its sound faded out
-- over SKIP_FADE, and the black held until the game's first zombies have come -- their models
-- built in ZOMBIES_FOLDER (the client's NPCSystem) -- SKIP_ZOMBIES_WAIT at most from the moment
-- they were called out (waitForZombies)
local SKIP_SCREEN_NAME = "CutsceneSkip"
local SKIP_SHOW_AFTER = 1
local SKIP_SHOW_FADE = 0.25
-- Near solid, with a gold rim, to stand out on any shot it sits over (the user, 12-10: "i want
-- to make sure that the players can see it"); 0.35 and no rim before
local SKIP_BACKGROUND = 0.12
local SKIP_RIM_COLOR = Color3.fromRGB(226, 168, 67)
local SKIP_RIM_THICKNESS = 2
local SKIP_FADE = 0.35
local SKIP_ZOMBIES_WAIT = 3
-- The letterbox bars, open: this much of the screen's height each
local BAR_SHARE = 0.1
-- The Skip button on the picture, sat just over the bottom bar (placeSkip): this much of the
-- screen's height tall, within these pixels, this many times as wide as tall, this far off the
-- right edge and above the bar
local SKIP_SCREEN_SHARE = 0.09
local SKIP_MIN_HEIGHT, SKIP_MAX_HEIGHT = 32, 56
local SKIP_ASPECT = 3
local SKIP_EDGE = 24
local SKIP_ABOVE_BAR = 12
local ZOMBIES_FOLDER = "Zombies"
-- Screens left on while it plays: its own, and the blacks over everything (ReplicatedFirst.Cutscene
-- puts its screens at 10000)
local SCREEN_NAME = "CutsceneGui"
local COVER_ORDER = 10000
-- What every other screen is shrunk away by while it plays (hideScreens) -- and the gun's own
-- screens, switched off instead: its ammo box, its reticle, a phone's Shoot and Aim (GuiController,
-- TouchInputController)
local HIDE_SCALE = "CutsceneHide"
local GUN_SCREENS = { "BlasterGui", "ReticleGui", "BlasterTouchGui" }
-- On the player while the screen is black for the switch to the tutorial (CutsceneService)
local SWITCH_ATTRIBUTE = "TutorialSwitch"

-- The scene's rigs standing in for the player, each dressed as them (dressStandIns): the hero of
-- its first part, and of its second -- and the longest their character's appearance is waited
-- for, should it still be loading as the cutscene starts
local STAND_INS = { "N4Animationw", "TemplateR6" }
local APPEARANCE_WAIT = 5
-- An R6 body's parts: what takes the player's skin, and where their accessories are looked for
local BODY_PARTS = { "Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg", "HumanoidRootPart" }
-- Where a BodyColors keeps each one's colour: the player's skin as Roblox has it, whatever head they
-- wear (captureLook)
local BODY_COLORS = {
	Head = "HeadColor3",
	Torso = "TorsoColor3",
	["Left Arm"] = "LeftArmColor3",
	["Right Arm"] = "RightArmColor3",
	["Left Leg"] = "LeftLegColor3",
	["Right Leg"] = "RightLegColor3",
}
-- A stand-in's face: a see-through head over its own, welded to it, wearing the cutscene's
-- expressions -- Decals, the one shown keyed shot by shot (CutscenePlayer). Made to sit on the
-- classic head the stand-in has, which is the head it keeps (dressAs).
local FACE_NAME = "FH"
-- The player's accessories that are a face's own features, by their AccessoryType's name -- a
-- dynamic head's eyebrows and eyelashes -- left off the stand-ins (captureLook): made for that
-- head, on the classic one they would stand off it, over the expressions
local FACE_FEATURES = { Eyebrow = true, Eyelash = true }

-- The rifle a stand-in holds in the scene (its Handle is what the cutscene moves and shows), and the
-- gun put in its place: the gun the player really has (CutsceneService hands it out from
-- ServerStorage, out of sight here: the game's own copy of it is drawn, starterGun)
local SCENE_GUN = "Assault Rifle"
local STARTER_GUN = "G3T4"
-- What R6 welds a tool into the right hand with (RightGrip's C0), the tool's Grip on the other side
local RIGHT_GRIP_C0 = CFrame.new(0, -1, 0) * CFrame.Angles(-math.pi / 2, 0, 0)

-- The view the game starts from once it is over (startView): first person -- the zoom that is,
-- held a moment for Roblox's camera to take it -- looking out at where the zombies come from,
-- their spawn pads (NPCService's): the cutscene's own strip of them, where this place had its
-- pad before the tutorial's map came in, or with none, the ZombiePart pads
local FIRST_PERSON_ZOOM = 0.5
local ZOOM_HOLD = 0.1
local CUTSCENE_SPAWN_TAG = "CutsceneZombieSpawn"
local ZOMBIE_SPAWN_TAG = "ZombiePart"

-- Kept looking at the zombies as the game goes on (pullToZombies): not locked, but the camera
-- drawn back towards them every frame -- the user, 12-10: players turned the camera about, ended
-- up looking at the base and were lost. From the view's start, through the black lifting, to
-- LOOK_PULL_SECONDS after the player has their controls, then eased off to nothing over
-- LOOK_EASE_SECONDS. LOOK_PULL_STRENGTH: how hard, as the share of the way closed a second
-- (1 - e^-s); the tilt drawn only to within LOOK_PITCH_MIN..MAX (radians) of level.
local LOOK_PULL_SECONDS = 3
local LOOK_EASE_SECONDS = 1
-- Walking off on their own: the pull over this long after the controls came back, easing included
-- (the user, 12-10: "if the player moved ... you dont need to lock the screen towards the zombies
-- for 3 seconds, 1 second is enough")
local LOOK_MOVED_SECONDS = 1
-- 3.5 at first: "it fells too hard" (the user, 12-10)
local LOOK_PULL_STRENGTH = 1.4
local LOOK_PITCH_MIN = math.rad(-25)
local LOOK_PITCH_MAX = math.rad(10)
local LOOK_PULL_BIND = "CutsceneLookAtZombies"

-- The cutscene's own sound (cutsceneSound): from the moment it starts, to its own end. In no
-- SoundGroup, so the game's hush while the cutscene runs (CutsceneController, SoundController:Hush,
-- which mutes the groups) leaves it be. Loading from the moment the cutscene is asked for -- while
-- its data comes from the server and the map streams in -- and not waited for: the picture starts
-- without it, and it joins the picture where that has got to once it has loaded, eased in over
-- SOUND_JOIN_FADE when that is more than SOUND_JOIN_LATE in. Kept to the picture as it plays,
-- looked at every SOUND_SYNC_EVERY: put back where the picture is once it is found more than
-- SOUND_SYNC_TOLERANCE seconds off SOUND_SYNC_MISSES looks in a row -- never within
-- SOUND_SYNC_SETTLE of being started or put back, while it takes its place.
local CUTSCENE_SOUND_ID = "rbxassetid://73308404383184"
local CUTSCENE_SOUND_VOLUME = 0.5
local SOUND_JOIN_LATE = 0.2
local SOUND_JOIN_FADE = 0.4
local SOUND_SYNC_EVERY = 0.25
local SOUND_SYNC_TOLERANCE = 0.15
local SOUND_SYNC_MISSES = 2
local SOUND_SYNC_SETTLE = 0.5

local data = nil
local dataReady = Instance.new("BindableEvent")
task.spawn(function()
	data = remotes:WaitForChild("GetData"):InvokeServer()
	dataReady:Fire()
end)

------------------------------------------------------------------------
-- UI
------------------------------------------------------------------------
-- The cutscene's screens: its bars and its black over the whole screen, edge to edge -- a phone's
-- notch and rounded corners included, which Roblox otherwise keeps a screen clear of -- and the
-- Skip button on a screen of its own that does keep clear of them, so it is never cut off or
-- under the notch (SKIP_SCREEN_NAME), unseen until it is shown (showSkip)
local function buildGui()
	local gui = Instance.new("ScreenGui")
	gui.Name = SCREEN_NAME
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 100

	local skipGui = Instance.new("ScreenGui")
	skipGui.Name = SKIP_SCREEN_NAME
	skipGui.IgnoreGuiInset = true
	skipGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	skipGui.ResetOnSpawn = false
	skipGui.DisplayOrder = gui.DisplayOrder + 1

	local function bar(name, anchorY, posY)
		local f = Instance.new("Frame")
		f.Name = name
		f.BackgroundColor3 = Color3.new(0, 0, 0)
		f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(0, anchorY)
		f.Position = UDim2.fromScale(0, posY)
		f.Size = UDim2.fromScale(1, 0)
		f.Parent = gui
		return f
	end
	local top = bar("TopBar", 0, 0)
	local bottom = bar("BottomBar", 1, 1)

	local fade = Instance.new("Frame")
	fade.Name = "Fade"
	fade.BackgroundColor3 = Color3.new(0, 0, 0)
	fade.BorderSizePixel = 0
	fade.Size = UDim2.fromScale(1, 1)
	fade.BackgroundTransparency = 0
	fade.ZIndex = 10
	fade.Parent = gui

	local skip = Instance.new("TextButton")
	skip.Name = "Skip"
	skip.AnchorPoint = Vector2.new(1, 1)
	skip.Position = UDim2.new(1, -24, 1, -24)
	-- Bigger (the user, 12-10: "make the skip button bigger"): was 110 x 36, 16 pt
	skip.Size = UDim2.fromOffset(170, 56)
	skip.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	skip.BackgroundTransparency = 1
	skip.TextColor3 = Color3.new(1, 1, 1)
	skip.TextTransparency = 1
	skip.Font = Enum.Font.GothamBold
	skip.TextSize = 24
	skip.Text = "SKIP  >>"
	skip.AutoButtonColor = true
	skip.ZIndex = 5
	skip.Visible = false
	skip.Parent = skipGui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = skip
	local rim = Instance.new("UIStroke")
	rim.Name = "Rim"
	rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rim.Color = SKIP_RIM_COLOR
	rim.Thickness = SKIP_RIM_THICKNESS
	rim.Transparency = 1
	rim.Parent = skip

	-- On the picture, sat just over the bottom bar, never on it (the user, 12-10: "it should
	-- always be above the black screen cinematic cut", then "i want it over the picture, not over
	-- the black bar"): kept off the right edge. Worked out from the bar's height once open
	-- (BAR_SHARE), so it is there before the bar has grown in; its own screen keeps clear of a
	-- notch, the bars' does not, so measured across the two
	local function placeSkip()
		local full = gui.AbsoluteSize
		if full.Y <= 0 then
			return
		end
		local barHeight = full.Y * BAR_SHARE
		local height = math.clamp(full.Y * SKIP_SCREEN_SHARE, SKIP_MIN_HEIGHT, SKIP_MAX_HEIGHT)
		local barTop = gui.AbsolutePosition.Y + full.Y - barHeight - skipGui.AbsolutePosition.Y
		skip.AnchorPoint = Vector2.new(1, 1)
		skip.Size = UDim2.fromOffset(math.floor(height * SKIP_ASPECT), math.floor(height))
		skip.Position = UDim2.new(1, -SKIP_EDGE, 0, math.floor(barTop - SKIP_ABOVE_BAR))
		skip.TextSize = math.floor(height * 0.43)
		corner.CornerRadius = UDim.new(0, math.floor(height * 0.22))
	end
	for _, screen in { gui, skipGui } do
		screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeSkip)
		screen:GetPropertyChangedSignal("AbsolutePosition"):Connect(placeSkip)
	end
	task.defer(placeSkip)

	local playerGui = player:WaitForChild("PlayerGui")
	skipGui.Parent = playerGui
	gui.Parent = playerGui
	return gui, top, bottom, fade, skip, skipGui
end

local function tween(inst, props, t)
	local tw = TweenService:Create(inst, TweenInfo.new(t or FADE_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), props)
	tw:Play()
	return tw
end

-- The Skip button faded in, or faded out and then out of the way (buildGui). Whether a press is
-- taken is play()'s to say
local function showSkip(skip: TextButton, shown: boolean)
	if shown then
		skip.Visible = true
	end
	local fading = tween(skip, {
		BackgroundTransparency = if shown then SKIP_BACKGROUND else 1,
		TextTransparency = if shown then 0 else 1,
	}, SKIP_SHOW_FADE)
	local rim = skip:FindFirstChild("Rim")
	if rim then
		tween(rim, { Transparency = if shown then 0 else 1 }, SKIP_SHOW_FADE)
	end
	if not shown then
		fading.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed then
				skip.Visible = false
			end
		end)
	end
end

------------------------------------------------------------------------
-- Controls / HUD
------------------------------------------------------------------------
local function getControls()
	local ok, controls = pcall(function()
		local module = player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule", 2)
		return module and require(module):GetControls()
	end)
	return ok and controls or nil
end

local function setCoreGui(enabled: boolean, saved)
	for _, t in Enum.CoreGuiType:GetEnumItems() do
		if t ~= Enum.CoreGuiType.All then
			if enabled then
				-- Never Roblox's own hotbar: the game keeps it off for good (CutsceneController),
				-- and a tap on it put the gun away
				if saved[t] ~= nil and t ~= Enum.CoreGuiType.Backpack then
					pcall(StarterGui.SetCoreGuiEnabled, StarterGui, t, saved[t])
				end
			else
				saved[t] = StarterGui:GetCoreGuiEnabled(t)
				pcall(StarterGui.SetCoreGuiEnabled, StarterGui, t, false)
			end
		end
	end
end

--[=[
	Every other screen put away while it plays -- the game's HUD, its aiming dot, its look-at line,
	whatever comes up meanwhile: all but `keep`, the cutscene's own, and the blacks over everything
	(COVER_ORDER). Returns what puts them all back.

	Shrunk to nothing by a UIScale put on each (HIDE_SCALE), as the tutorial's intro does
	(SpawnIntroController) -- never switched off, so whatever the game switches on or off meanwhile
	holds, and each comes back exactly as the game has it. Switched off, and switched back on after
	when it had been on at any point meanwhile, screens the game had put away since came back: the
	upgrade tree's (PerkTreeUI), which the game switches on at join and straight off again --
	taken for the tree opened, it put the HUD away (health, the ammo box's card, the hotbar) and
	freed the mouse, on into the tutorial (the user, 12-08: "the mouse is broken, the ui is broken,
	i cannot see my life") -- and a phone's touch screens on a computer.

	The gun's own screens (GUN_SCREENS) are switched off still: its ammo box is sized and placed by
	its screen's own UIScale (GuiController), and the gun keeper puts them back as the gun is, after
	(readyGun). Any other screen with a UIScale of its own has that one turned down, and back to
	what it was.
]=]
local function hideScreens(keep: { ScreenGui })
	local playerGui = player:WaitForChild("PlayerGui")
	-- [screen] = { scale = the UIScale put on it } | { own = its own UIScale, was = its Scale }
	-- | { wanted = Enabled to go back to, connection } (the gun's)
	local hidden = {}
	local function hide(screen: Instance)
		if not screen:IsA("LayerCollector") or table.find(keep, screen :: any) or hidden[screen] then
			return
		end
		if screen:IsA("ScreenGui") and screen.DisplayOrder >= COVER_ORDER then
			return
		end
		if table.find(GUN_SCREENS, screen.Name) then
			local gui: any = screen -- a LayerCollector of whatever kind: each has Enabled
			local entry = { wanted = gui.Enabled }
			gui.Enabled = false
			entry.connection = gui:GetPropertyChangedSignal("Enabled"):Connect(function()
				if gui.Enabled then
					entry.wanted = true
					gui.Enabled = false
				end
			end)
			hidden[screen] = entry
			return
		end
		local own = screen:FindFirstChildOfClass("UIScale")
		if own then
			hidden[screen] = { own = own, was = own.Scale }
			own.Scale = 0
			return
		end
		local scale = Instance.new("UIScale")
		scale.Name = HIDE_SCALE
		scale.Scale = 0
		scale.Parent = screen
		hidden[screen] = { scale = scale }
	end
	for _, screen in playerGui:GetChildren() do
		hide(screen)
	end
	local added = playerGui.ChildAdded:Connect(hide)
	return function()
		added:Disconnect()
		for screen, entry in hidden do
			if entry.scale then
				entry.scale:Destroy()
			elseif entry.own then
				entry.own.Scale = entry.was
			else
				entry.connection:Disconnect()
				if screen.Parent then
					(screen :: any).Enabled = entry.wanted
				end
			end
		end
		table.clear(hidden)
	end
end

-- The player's own character out of sight while it plays, the gun in its hands too (the cutscene has
-- its own actors). By Transparency, not LocalTransparencyModifier: the game's blaster writes that on
-- the gun every frame. Returns what shows it again, and what each part or decal hidden had for its
-- Transparency (captureLook reads the player's look through it, while they are dressed again:
-- redressLate).
local function hideCharacter()
	local character = player.Character
	if not character then
		return function() end, {}
	end
	local hidden = {} -- [part or decal] = Transparency before
	local function hide(instance: Instance)
		if (instance:IsA("BasePart") or instance:IsA("Decal")) and hidden[instance] == nil then
			local item: any = instance -- a part or a decal: each has Transparency
			hidden[instance] = item.Transparency
			item.Transparency = 1
		end
	end
	for _, d in character:GetDescendants() do
		hide(d)
	end
	local added = character.DescendantAdded:Connect(hide)
	return function()
		added:Disconnect()
		for instance, transparency in hidden do
			if instance.Parent then
				instance.Transparency = transparency
			end
		end
	end, hidden
end

------------------------------------------------------------------------
-- The stand-ins, dressed as the player
------------------------------------------------------------------------
-- What the player looks like: copies of what dresses their character -- its clothes, packages,
-- accessories and the print on its torso -- and the colour of each body part, the head's too. Not
-- the head itself, nor what is made for it alone (a package's head, a dynamic head's eyebrows and
-- eyelashes): the stand-ins keep their own (dressAs). Kept out of the world, as patterns: each
-- stand-in is dressed in copies of them (dressAs). Taken before hideCharacter makes it all
-- see-through, and once their appearance has loaded -- waited for a little, under the black
-- (`waitForIt`). Nil with no character. Taken again while they are see-through, through `seeThrough`
-- (hideCharacter's): what each hidden part or decal had, for the copies.
local function captureLook(waitForIt: boolean?, seeThrough: { [Instance]: number }?)
	local character = player.Character
	if not character then
		return nil
	end
	if waitForIt and not player:HasAppearanceLoaded() then
		local deadline = os.clock() + APPEARANCE_WAIT
		while not player:HasAppearanceLoaded() and os.clock() < deadline do
			task.wait()
		end
	end

	local look = { wear = {}, accessories = {}, torsoDecals = {}, colors = {} }
	local function keep(list, instance: Instance)
		-- Copied as it looked before it was hidden, and hidden again
		local shown = {}
		local function asBefore(d: Instance)
			local before = seeThrough and seeThrough[d]
			if before ~= nil then
				local item: any = d
				shown[d] = item.Transparency
				item.Transparency = before
			end
		end
		asBefore(instance)
		for _, d in instance:GetDescendants() do
			asBefore(d)
		end
		local copy = instance:Clone()
		for d, transparency in shown do
			local item: any = d
			item.Transparency = transparency
		end
		if copy then
			table.insert(list, copy)
		end
	end
	for _, child in character:GetChildren() do
		if child:IsA("Clothing") or child:IsA("ShirtGraphic") then
			keep(look.wear, child)
		elseif child:IsA("CharacterMesh") then
			-- A package's body parts, but never its head: the stand-ins keep their own (dressAs)
			if child.BodyPart ~= Enum.BodyPart.Head then
				keep(look.wear, child)
			end
		elseif child:IsA("Accoutrement") then
			-- All but a face's own features (FACE_FEATURES)
			if not (child:IsA("Accessory") and FACE_FEATURES[child.AccessoryType.Name]) then
				keep(look.accessories, child)
			end
		end
	end
	-- Their skin, as Roblox keeps it in their BodyColors -- or, with none, each body part's colour
	local bodyColors = character:FindFirstChildOfClass("BodyColors")
	for _, name in BODY_PARTS do
		local part = character:FindFirstChild(name)
		local property = BODY_COLORS[name]
		if bodyColors and property then
			look.colors[name] = (bodyColors :: any)[property]
		elseif part and part:IsA("BasePart") then
			look.colors[name] = part.Color
		end
	end
	local torso = character:FindFirstChild("Torso")
	if torso then
		for _, decal in torso:GetChildren() do
			if decal:IsA("Decal") then
				keep(look.torsoDecals, decal)
			end
		end
	end
	return look
end

-- The patterns `look` holds, done with
local function dropLook(look)
	for _, list in { look.wear, look.accessories, look.torsoDecals } do
		for _, pattern in list do
			pattern:Destroy()
		end
	end
end

-- `look` as a line of text: the same text, the same look -- each pattern by its class, its name and
-- what it shows, and every colour
local function lookKey(look): string
	local parts = {}
	local function add(kind: string, pattern: Instance)
		local item: any = pattern
		local shows: any = ""
		if pattern:IsA("Shirt") then
			shows = item.ShirtTemplate
		elseif pattern:IsA("Pants") then
			shows = item.PantsTemplate
		elseif pattern:IsA("ShirtGraphic") then
			shows = item.Graphic
		elseif pattern:IsA("CharacterMesh") then
			shows = tostring(item.MeshId) .. "/" .. item.BodyPart.Name
		elseif pattern:IsA("Decal") then
			shows = item.Texture
		end
		table.insert(parts, kind .. pattern.ClassName .. ":" .. pattern.Name .. ":" .. tostring(shows))
	end
	for _, pattern in look.wear do
		add("w", pattern)
	end
	for _, pattern in look.accessories do
		add("a", pattern)
	end
	for _, pattern in look.torsoDecals do
		add("t", pattern)
	end
	for name, color in look.colors do
		table.insert(parts, "c" .. name .. ":" .. color:ToHex())
	end
	table.sort(parts)
	return table.concat(parts, "|")
end

-- The attachment on `rig`'s body named `name`: where an accessory carrying one of that name goes
local function bodyAttachment(rig: Model, name: string): Attachment?
	for _, partName in BODY_PARTS do
		local part = rig:FindFirstChild(partName)
		local attachment = part and part:FindFirstChild(name)
		if attachment and attachment:IsA("Attachment") then
			return attachment
		end
	end
	return nil
end

-- `accessory` (a copy of one of the player's) worn by `rig`: welded on by the attachment it
-- shares with the body, as Roblox wears it -- or, an old hat with none, on top of the head by its
-- AttachmentPoint. What held it to the player's own character is let go first.
local function wear(rig: Model, accessory: Accoutrement)
	local handle = accessory:FindFirstChild("Handle")
	if not (handle and handle:IsA("BasePart")) then
		accessory:Destroy()
		return
	end
	for _, d in accessory:GetDescendants() do
		if d:IsA("JointInstance") or d:IsA("WeldConstraint") or d:IsA("LuaSourceContainer") then
			d:Destroy()
		end
	end
	handle.Anchored = false
	handle.CanCollide = false
	handle.CanQuery = false
	handle.CanTouch = false
	handle.Massless = true

	local weld = Instance.new("Weld")
	weld.Name = "AccessoryWeld"
	local own = handle:FindFirstChildWhichIsA("Attachment")
	local onBody = own and bodyAttachment(rig, own.Name)
	if own and onBody then
		weld.Part0 = onBody.Parent :: BasePart
		weld.C0 = onBody.CFrame
		weld.C1 = own.CFrame
	else
		local head = rig:FindFirstChild("Head")
		if not (head and head:IsA("BasePart")) then
			accessory:Destroy()
			return
		end
		weld.Part0 = head
		weld.C0 = CFrame.new(0, head.Size.Y / 2, 0)
		weld.C1 = accessory.AttachmentPoint
	end
	weld.Part1 = handle
	handle.CFrame = weld.Part0.CFrame * weld.C0 * weld.C1:Inverse()
	weld.Parent = handle
	accessory.Parent = rig
end

-- `rig` dressed as `look` (captureLook), in copies of its patterns: its own clothes, accessories,
-- body colours and torso print off, the player's on, and their skin on its body, its head included.
-- Its face (FACE_NAME) stays -- the cutscene changes its expression from shot to shot -- and so do
-- whatever it holds and its classic head, the one that face was made to sit on: the player's own
-- head would bury the expressions or leave them floating (a dynamic head -- most players' now, its
-- face drawn on -- another shape, Headless), so whoever plays, the hero's face works.
local function dressAs(rig: Model, look)
	for _, child in rig:GetChildren() do
		if
			child:IsA("Clothing")
			or child:IsA("ShirtGraphic")
			or child:IsA("CharacterMesh")
			or child:IsA("BodyColors")
			or child:IsA("Accoutrement")
		then
			child:Destroy()
		end
	end

	for name, color in look.colors do
		local part = rig:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			part.Color = color
		end
	end
	for _, pattern in look.wear do
		pattern:Clone().Parent = rig
	end

	local torso = rig:FindFirstChild("Torso")
	if torso then
		for _, decal in torso:GetChildren() do
			if decal:IsA("Decal") then
				decal:Destroy()
			end
		end
		for _, pattern in look.torsoDecals do
			pattern:Clone().Parent = torso
		end
	end

	for _, pattern in look.accessories do
		wear(rig, pattern:Clone())
	end
end

-- Every stand-in among the scene's copies (mountScene) dressed as the player
local function dressStandIns(mounted: { Instance }, look)
	if not look then
		return
	end
	for _, name in STAND_INS do
		local rig = nil
		for _, instance in mounted do
			if instance.Name == name and instance:IsA("Model") then
				rig = instance
				break
			end
		end
		if rig then
			dressAs(rig, look)
		else
			warn(("[Cutscene] no %s in the scene to dress as the player"):format(name))
		end
	end
	dropLook(look)
end

-- How long the player's look is left to settle -- an appearance arrives piece by piece -- before the
-- stand-ins are dressed in it again (redressLate)
local REDRESS_SETTLE = 0.25
-- What a character's look is made of (captureLook)
local LOOK_CLASSES = { "Clothing", "ShirtGraphic", "CharacterMesh", "Accoutrement", "BodyColors" }

--[=[
	The stand-ins dressed again as the player whenever their look changes while the cutscene plays.
	An appearance still loading as it starts -- a slow phone, the avatar service slow to answer:
	captureLook waits for it APPEARANCE_WAIT at most -- arrives piece by piece after, and the hero
	was left in whatever was there by then (the user, 12-07: "make sure that my character always
	load"). `worn`: the look they were dressed in (lookKey), so the same look is never put on twice.
	Returns what stops it.
]=]
local function redressLate(mounted: { Instance }, seeThrough: { [Instance]: number }, worn: string?)
	local character = player.Character
	if not character then
		return function() end
	end
	local stopped = false
	local queued = false
	local function redress()
		queued = false
		if stopped or player.Character ~= character then
			return
		end
		local look = captureLook(false, seeThrough)
		if not look then
			return
		end
		local key = lookKey(look)
		if key == worn then
			dropLook(look)
			return
		end
		worn = key
		dressStandIns(mounted, look)
	end
	local function soon()
		if not queued and not stopped then
			queued = true
			task.delay(REDRESS_SETTLE, redress)
		end
	end
	local function changed(child: Instance)
		for _, class in LOOK_CLASSES do
			if child:IsA(class) then
				soon()
				return
			end
		end
	end
	local connections = {
		character.ChildAdded:Connect(changed),
		character.ChildRemoved:Connect(changed),
		player.CharacterAppearanceLoaded:Connect(soon),
	}
	-- Whatever came between the look being taken and now
	soon()
	return function()
		stopped = true
		for _, connection in connections do
			connection:Disconnect()
		end
	end
end

--[=[
	The expressions on the faces of the scene's stand-ins -- each one's FACE_NAME -- loading from now:
	`rigs`, the scene's own in ReplicatedStorage.CutsceneScene, whose copies (mountScene) show them.
	Called as the cutscene is asked for, so they load while the player's look is waited for and the
	map streams in -- and not waited for themselves: none shows before its third shot, 2.8 s in (the
	user, 12-11: "Start the cinematic sooner"). One not loaded by its shot leaves that face blank till
	it is.
]=]
local function loadFaces(rigs: { Instance })
	local decals = {}
	for _, rig in rigs do
		local face = rig:FindFirstChild(FACE_NAME)
		if face then
			for _, decal in face:GetDescendants() do
				if decal:IsA("Decal") then
					table.insert(decals, decal)
				end
			end
		end
	end
	if #decals > 0 then
		task.spawn(function()
			pcall(ContentProvider.PreloadAsync, ContentProvider, decals)
		end)
	end
end

------------------------------------------------------------------------
-- The player's gun, in place of the scene's rifle
------------------------------------------------------------------------
-- The player's gun (STARTER_GUN) as a model to put in a hand: its parts, all held to its handle, and
-- nothing in it that runs or makes a sound -- with its handle, and the Grip the game holds it by.
-- Drawn from the game's own copy of it (ReplicatedStorage.Assets.Guns): the one the player is handed
-- is the server's (ServerStorage.CutsceneGun), out of sight here. Nil when there is none.
local function starterGun(): (Model?, BasePart?, CFrame?)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local guns = assets and assets:FindFirstChild("Guns")
	local tool = guns and guns:FindFirstChild(STARTER_GUN, true)
	if not (tool and tool:IsA("Tool")) then
		warn(("[Cutscene] no Tool %s in ReplicatedStorage.Assets.Guns: the cutscene keeps its own rifle"):format(STARTER_GUN))
		return nil, nil, nil
	end
	local handle = tool:FindFirstChild("Handle")
	if not (handle and handle:IsA("BasePart")) then
		warn(("[Cutscene] %s has no Handle: the cutscene keeps its own rifle"):format(STARTER_GUN))
		return nil, nil, nil
	end

	local copy = tool:Clone()
	local model = Instance.new("Model")
	model.Name = STARTER_GUN
	for _, child in copy:GetChildren() do
		if child:IsA("BasePart") or child:IsA("Model") then
			child.Parent = model
		end
	end
	copy:Destroy()

	local gunHandle = model:FindFirstChild("Handle") :: BasePart
	-- Not "Handle": the cutscene finds the rifle's joint by that name
	gunHandle.Name = "GunHandle"
	for _, d in model:GetDescendants() do
		if d:IsA("LuaSourceContainer") or d:IsA("Sound") or d:IsA("AudioPlayer") or d:IsA("AudioEmitter") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.Anchored = false
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Massless = true
			-- Held where it is against the handle, whatever joined it there in the tool
			if d ~= gunHandle then
				local hold = Instance.new("WeldConstraint")
				hold.Part0 = gunHandle
				hold.Part1 = d
				hold.Parent = d
			end
		end
	end
	return model, gunHandle, tool.Grip
end

-- The cutscene's track for `motor` among `tracks` ({ hier, track }), matched as CutscenePlayer
-- matches them: the joint's last part, and the one before it if named
local function trackFor(tracks, motor: Motor6D)
	for _, entry in tracks do
		local parts = string.split(entry.hier, ".")
		local part0Name = parts[#parts - 1]
		if
			motor.Part1
			and parts[#parts] == motor.Part1.Name
			and (part0Name == nil or (motor.Part0 and motor.Part0.Name == part0Name))
		then
			return entry.track
		end
	end
	return nil
end

-- Where `part` of `rig` stands in its HumanoidRootPart's space at `frame` of the cutscene: down the
-- joints from the root, each posed as CutscenePlayer poses it (Transform = key:Inverse() * C1, so
-- Part1 sits at Part0 * C0 * key:Inverse()); a joint it does not move, at rest. Nil when the chain
-- does not reach the root.
local function poseInRoot(rig: Model, tracks, part: BasePart, frame: number): CFrame?
	if part.Name == "HumanoidRootPart" then
		return CFrame.identity
	end
	local motor = nil
	for _, d in rig:GetDescendants() do
		if d:IsA("Motor6D") and d.Part1 == part then
			motor = d
			break
		end
	end
	local above = motor and motor.Part0 and poseInRoot(rig, tracks, motor.Part0, frame)
	if not above then
		return nil
	end
	local track = trackFor(tracks, motor)
	local joint = if track then motor.C0 * CutscenePlayer.sample(track, frame):Inverse() else motor.C0 * motor.C1:Inverse()
	return above * joint
end

-- The stand-in holding the scene's rifle given the player's gun in its place: welded to the rifle's
-- handle -- what the cutscene moves -- so it goes wherever the rifle goes, shown whenever the rifle
-- is, and the rifle itself never seen. Placed so that on the cutscene's last frame, once the hold
-- has settled, it is in the right hand exactly as the game holds it (RightGrip, the tool's Grip).
-- Should any of that be missing, the scene keeps its rifle.
local function holdStarterGun(mounted: { Instance })
	local rig, rifle = nil, nil
	for _, instance in mounted do
		local held = instance:IsA("Model") and table.find(STAND_INS, instance.Name) and instance:FindFirstChild(SCENE_GUN)
		if held then
			rig, rifle = instance, held
			break
		end
	end
	local rifleHandle = rifle and rifle:FindFirstChild("Handle")
	local arm = rig and rig:FindFirstChild("Right Arm")
	if not (rifleHandle and rifleHandle:IsA("BasePart") and arm and arm:IsA("BasePart")) then
		return
	end

	local tracks = {}
	for _, item in data.items do
		if item.kind == "Rig" and item.path[#item.path] == rig.Name then
			tracks = item.joints
			break
		end
	end
	local armPose = poseInRoot(rig, tracks, arm, data.length)
	local riflePose = poseInRoot(rig, tracks, rifleHandle, data.length)
	if not (armPose and riflePose) then
		warn("[Cutscene] could not follow the rifle to the hand: the cutscene keeps its own rifle")
		return
	end

	local gun, gunHandle, grip = starterGun()
	if not (gun and gunHandle and grip) then
		return
	end
	-- The gun's handle against the rifle's: the game's hold in the arm, taken back through where the
	-- rifle sits against the arm on that last frame
	local held = RIGHT_GRIP_C0 * grip:Inverse()
	local offset = (armPose:Inverse() * riflePose):Inverse() * held

	gun:PivotTo((rifleHandle.CFrame * offset) * gunHandle.CFrame:ToObjectSpace(gun:GetPivot()))
	gun.Parent = rig
	local weld = Instance.new("Weld")
	weld.Name = "StarterGunWeld"
	weld.Part0 = rifleHandle
	weld.Part1 = gunHandle
	weld.C0 = offset
	weld.Parent = gunHandle

	-- The rifle never seen, whatever the cutscene does with its parts; the gun seen as its handle is
	for _, d in rifle:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = 1
		end
	end
	local gunParts = {}
	for _, d in gun:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(gunParts, d)
		end
	end
	local function follow()
		for _, part in gunParts do
			part.LocalTransparencyModifier = rifleHandle.Transparency
		end
	end
	rifleHandle:GetPropertyChangedSignal("Transparency"):Connect(follow)
	follow()
end

------------------------------------------------------------------------
-- The scene and its light
------------------------------------------------------------------------
-- The cutscene's rigs, props and lights put in where it plays them (CutsceneScene). Returns them, to
-- be taken out again after, and the workspace's names it put in, each to its own copy -- what the
-- cutscene's paths into the workspace find first (CutscenePlayer's roots).
local function mountScene(): ({ Instance }, { [string]: Instance })
	local mounted, roots = {}, {}
	local scene = ReplicatedStorage:FindFirstChild("CutsceneScene")
	if not scene then
		warn("[Cutscene] no ReplicatedStorage.CutsceneScene: the cutscene plays without its scene")
		return mounted, roots
	end
	local inWorkspace = scene:FindFirstChild("Workspace")
	if inWorkspace then
		for _, child in inWorkspace:GetChildren() do
			local copy = child:Clone()
			copy.Parent = workspace
			table.insert(mounted, copy)
			roots[copy.Name] = copy
		end
	end
	local inMap = scene:FindFirstChild("Map")
	if inMap then
		-- Where its markers look for them: workspace.Map. The world's map is workspace.mao here, so
		-- a Map of the scene's own, taken out with the rest
		local map = workspace:FindFirstChild("Map")
		if not map then
			map = Instance.new("Folder")
			map.Name = "Map"
			map.Parent = workspace
			table.insert(mounted, map)
		end
		roots.Map = map
		for _, child in inMap:GetChildren() do
			local copy = child:Clone()
			copy.Parent = map
			table.insert(mounted, copy)
		end
	end
	return mounted, roots
end

-- The light the cutscene was made under, for as long as it plays, over the game's own (the night's
-- setup, DayNightLighting): its values on the game's effects, and an effect the game has none of
-- (its depth of field) made for it, and gone after. Returns what was there, to put back.
local function applyLight()
	-- What to put back: a value, { target, name, value } -- or an effect made for it, { made }
	local saved: { any } = {}
	local scene = ReplicatedStorage:FindFirstChild("CutsceneScene")
	local look = scene and scene:FindFirstChild("Lighting")
	if not look then
		return saved
	end
	local function set(target: Instance, values: { [string]: any })
		for name, value in values do
			local ok, before = pcall(function()
				return (target :: any)[name]
			end)
			if ok and pcall(function()
				(target :: any)[name] = value
			end) then
				table.insert(saved, { target = target, name = name, value = before })
			end
		end
	end
	set(Lighting, look:GetAttributes())
	-- Its effects: a folder each, named by the class of the game's effect it sets -- or, the game
	-- having none of that class, of the one made for it (not for one the cutscene has off)
	for _, effect in look:GetChildren() do
		local values = effect:GetAttributes()
		local target = Lighting:FindFirstChildOfClass(effect.Name)
		if target then
			set(target, values)
		elseif values.Enabled ~= false then
			local ok, made = pcall(Instance.new, effect.Name)
			if ok and (made:IsA("PostEffect") or made:IsA("Atmosphere")) then
				for name, value in values do
					pcall(function()
						(made :: any)[name] = value
					end)
				end
				made.Parent = Lighting
				table.insert(saved, { made = made })
			elseif ok then
				made:Destroy()
			end
		end
	end
	return saved
end

local function restoreLight(saved)
	for i = #saved, 1, -1 do
		local entry = saved[i]
		if entry.made then
			entry.made:Destroy()
		else
			pcall(function()
				(entry.target :: any)[entry.name] = entry.value
			end)
		end
	end
end

--[=[
	The map along the cutscene's camera path asked of the server, each place on it for STREAM_TIMEOUT
	at most: the first shot's waited for, STREAM_FIRST_WAIT at most, under the black -- and the rest
	asked for once that is in, to stream in while the cinematic plays (the user, 12-11: "Start the
	cinematic sooner"). The first shot's place asked for alone first, so that it comes in first.
]=]
local function prestream(cutscene)
	local positions = cutscene:GetCameraPositions(90)
	if #positions == 0 then
		return
	end
	local firstIn = false
	task.spawn(function()
		pcall(player.RequestStreamAroundAsync, player, positions[1], STREAM_TIMEOUT)
		firstIn = true
	end)
	local deadline = os.clock() + STREAM_FIRST_WAIT
	while not firstIn and os.clock() < deadline do
		task.wait()
	end
	for i = 2, #positions do
		local position = positions[i]
		task.spawn(function()
			pcall(player.RequestStreamAroundAsync, player, position, STREAM_TIMEOUT)
		end)
	end
end

--[=[
	The cutscene's sound (CUTSCENE_SOUND_ID), made now and loading.

	  sound.follow(cutscene)  -- kept to the picture from now
	  sound.drop()            -- not wanted after all
	  sound.fadeOut(seconds)  -- faded out with the picture, and gone: the cutscene skipped

	Kept to the picture, rather than started beside it (the user, 12-07: "the sound of the cutscene
	should be synced also in roblox player, not only on studio"). In Studio the sound is at hand at
	once, so the two start together. In the Roblox Player it comes over the network: one not there as
	the picture started was once started from its beginning whenever it did arrive -- behind the
	picture by however long that took, and on past its end into the game. So it starts where the
	picture has got to as soon as it has loaded -- eased in over SOUND_JOIN_FADE when that is a moment
	in, the picture no longer waiting for it (the user, 12-11: "Start the cinematic sooner") -- and is
	put back there whenever the two drift apart -- a hitch, a phone putting the game in the
	background a moment -- until the picture ends; from there it plays out to its own end, as it
	always did. Not loaded by then, it is not played at all. Gone by itself once it has played to its
	end.
]=]
local function cutsceneSound()
	local sound = Instance.new("Sound")
	sound.Name = "CutsceneSound"
	sound.SoundId = CUTSCENE_SOUND_ID
	sound.Volume = CUTSCENE_SOUND_VOLUME
	sound.Parent = SoundService

	-- Once it is fading out (fadeOut): left to that, no longer kept to the picture
	local fadingOut = false
	task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, { sound })
	end)
	sound.Ended:Connect(function()
		sound:Destroy()
	end)

	-- Whether it can play: loaded, and its length known
	local function loaded(): boolean
		return sound.IsLoaded and sound.TimeLength > 0
	end

	local handle = {}
	function handle.follow(cutscene)
		task.spawn(function()
			local settled = -math.huge -- when it was last started or put back
			local off = 0 -- looks in a row that found it off the picture
			while cutscene.playing and sound.Parent and not fadingOut do
				local now = os.clock()
				-- Where the picture is, in seconds
				local at = cutscene:GetFrame() / cutscene.fps
				if loaded() and at < sound.TimeLength then
					if not sound.Playing then
						sound.TimePosition = at
						-- Joining a picture a moment in, still loading as it started: eased in, not cut in
						if at > SOUND_JOIN_LATE then
							sound.Volume = 0
							local easeIn = TweenInfo.new(SOUND_JOIN_FADE)
							TweenService:Create(sound, easeIn, { Volume = CUTSCENE_SOUND_VOLUME }):Play()
						end
						sound:Play()
						settled, off = now, 0
					elseif now - settled >= SOUND_SYNC_SETTLE then
						if math.abs(sound.TimePosition - at) > SOUND_SYNC_TOLERANCE then
							off += 1
							if off >= SOUND_SYNC_MISSES then
								sound.TimePosition = at
								settled, off = now, 0
							end
						else
							off = 0
						end
					end
				end
				task.wait(SOUND_SYNC_EVERY)
			end
			-- The picture over before it could start: not played over the game after it
			if sound.Parent and not sound.Playing then
				sound:Destroy()
			end
		end)
	end
	function handle.drop()
		sound:Destroy()
	end
	function handle.fadeOut(seconds: number)
		if fadingOut or not sound.Parent then
			return
		end
		fadingOut = true
		local fading = TweenService:Create(sound, TweenInfo.new(seconds), { Volume = 0 })
		fading.Completed:Connect(function()
			sound:Destroy()
		end)
		fading:Play()
	end
	return handle
end

------------------------------------------------------------------------
-- Play
------------------------------------------------------------------------
local playing = false

------------------------------------------------------------------------
-- The view the game starts from
------------------------------------------------------------------------
-- Where the zombies come from: the middle of their spawn pads -- the cutscene's own
-- (CUTSCENE_SPAWN_TAG) if it has any -- by each one's pivot, which a model has even before its
-- parts have streamed in. Nil with none.
local function zombieSpawn(): Vector3?
	for _, tag in { CUTSCENE_SPAWN_TAG, ZOMBIE_SPAWN_TAG } do
		local sum, count = Vector3.zero, 0
		for _, pad in CollectionService:GetTagged(tag) do
			if pad:IsA("PVInstance") then
				sum += (pad :: any):GetPivot().Position
				count += 1
			end
		end
		if count > 0 then
			return sum / count
		end
	end
	return nil
end

-- The camera `distance` studs back, held there ZOOM_HOLD and then free to scroll again: through
-- the game's own zoomCameraTo, as RealismHelper starts each life, so the two never fight over the
-- zoom limits -- or, the game's modules not being there, by closing the limits itself
local function zoomTo(distance: number)
	local ok, zoomCameraTo = pcall(function()
		return shared("zoomCameraTo")
	end)
	if ok and type(zoomCameraTo) == "function" then
		zoomCameraTo(distance, ZOOM_HOLD)
		return
	end
	local minZoom, maxZoom = player.CameraMinZoomDistance, player.CameraMaxZoomDistance
	player.CameraMinZoomDistance = math.max(distance, 0)
	player.CameraMaxZoomDistance = math.max(distance, 0)
	task.delay(ZOOM_HOLD, function()
		player.CameraMinZoomDistance = minZoom
		player.CameraMaxZoomDistance = maxZoom
	end)
end

--[=[
	The view the game starts from, as the cutscene hands the camera back: first person (free to
	scroll out of after), looking level out at where the zombies come from -- the character turned
	to face them too, so the first step is towards them. Set under the black, before it lifts, so
	the camera is never seen turning: once now, and again as Roblox's camera takes up the new zoom.
]=]
local function startView()
	zoomTo(FIRST_PERSON_ZOOM)

	local target = zombieSpawn()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not (target and root and root:IsA("BasePart")) then
		return
	end
	local flat = Vector3.new(target.X - root.Position.X, 0, target.Z - root.Position.Z)
	if flat.Magnitude < 1e-3 then
		return
	end
	local look = flat.Unit
	root.CFrame = CFrame.lookAt(root.Position, root.Position + look)

	local function aim()
		local camera = workspace.CurrentCamera
		local from = camera.CFrame.Position
		camera.CFrame = CFrame.lookAt(from, from + look)
	end
	aim()
	RunService.RenderStepped:Wait()
	aim()
end

-- Where the zombies are: the middle of those come out so far (ZOMBIES_FOLDER), by each one's
-- pivot -- or where they come from (zombieSpawn), with none out yet
local function zombiesAt(): Vector3?
	local folder = workspace:FindFirstChild(ZOMBIES_FOLDER)
	if folder then
		local sum, count = Vector3.zero, 0
		for _, child in folder:GetChildren() do
			if child:IsA("Model") then
				sum += child:GetPivot().Position
				count += 1
			end
		end
		if count > 0 then
			return sum / count
		end
	end
	return zombieSpawn()
end

-- `cframe` turned by `turn` about the point `pivot`
local function turnAbout(cframe: CFrame, pivot: Vector3, turn: CFrame): CFrame
	return CFrame.new(pivot) * turn * CFrame.new(-pivot) * cframe
end

-- Facing and tilt of a direction, as CFrame.fromEulerAnglesYXZ takes them
local function facingOf(direction: Vector3): (number, number)
	local unit = direction.Unit
	return math.atan2(-unit.X, -unit.Z), math.asin(math.clamp(unit.Y, -1, 1))
end

--[=[
	The camera drawn towards the zombies (zombiesAt) every frame, after Roblox's camera has moved
	it (so the player's own turning still counts, and is only pulled back): turned about its focus,
	as the player's own turning turns it, so the zoom and the shoulder stay as they are. Returns the
	pull's end: called, it keeps on LOOK_PULL_SECONDS from then, eases off over LOOK_EASE_SECONDS
	and lets go. Gone at once at the switch to the tutorial.
]=]
local function pullToZombies(): () -> ()
	local endAt = math.huge
	local releasedAt: number? = nil
	RunService:UnbindFromRenderStep(LOOK_PULL_BIND)
	RunService:BindToRenderStep(LOOK_PULL_BIND, Enum.RenderPriority.Camera.Value + 2, function(dt: number)
		-- On the move: cut short to LOOK_MOVED_SECONDS from the controls coming back
		if releasedAt then
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.MoveDirection.Magnitude > 0.1 then
				endAt = math.min(endAt, math.max(releasedAt + LOOK_MOVED_SECONDS, os.clock()))
			end
		end
		local left = endAt - os.clock()
		if left <= 0 or player:GetAttribute(SWITCH_ATTRIBUTE) then
			RunService:UnbindFromRenderStep(LOOK_PULL_BIND)
			return
		end
		local target = zombiesAt()
		local camera = workspace.CurrentCamera
		if not (target and camera) or camera.CameraType == Enum.CameraType.Scriptable then
			return
		end
		local pivot = camera.Focus.Position
		local want = target - pivot
		if want.Magnitude < 2 then
			return
		end

		local strength = LOOK_PULL_STRENGTH * math.clamp(left / LOOK_EASE_SECONDS, 0, 1)
		local share = 1 - math.exp(-strength * math.min(dt, 0.1))
		local cframe = camera.CFrame
		local yaw, pitch = facingOf(cframe.LookVector)
		local wantYaw, wantPitch = facingOf(want)
		wantPitch = math.clamp(wantPitch, LOOK_PITCH_MIN, LOOK_PITCH_MAX)
		local yawOff = (wantYaw - yaw + math.pi) % (2 * math.pi) - math.pi

		cframe = turnAbout(cframe, pivot, CFrame.fromAxisAngle(Vector3.yAxis, yawOff * share))
		cframe = turnAbout(cframe, pivot, CFrame.fromAxisAngle(cframe.RightVector, (wantPitch - pitch) * share))
		camera.CFrame = cframe
	end)
	return function()
		releasedAt = os.clock()
		endAt = os.clock() + LOOK_PULL_SECONDS + LOOK_EASE_SECONDS
	end
end

--[=[
	Under the black, after a skip: held until the game's first zombies have come on this side -- as
	many models in their folder (ZOMBIES_FOLDER, the client's NPCSystem) as come out as the
	cutscene ends (WaveConfig.CutsceneStart; one, should that not be known) -- or until `deadline`
	(os.clock). Called out at the skip (CutsceneEnding), they have a moment where they would have
	had ZOMBIES_LEAD; built lifted with the props meanwhile (propLift), they come down with them
	(bringPropsBack), standing at the spawn as the black lifts.
]=]
local function waitForZombies(deadline: number)
	local ok, config = pcall(function()
		return shared("WaveConfig")
	end)
	local wanted = 1
	local start = if ok and type(config) == "table" then rawget(config, "CutsceneStart") else nil
	if type(start) == "number" then
		wanted = start
	end
	if wanted <= 0 then
		return
	end
	while os.clock() < deadline do
		local folder = workspace:FindFirstChild(ZOMBIES_FOLDER)
		if folder then
			local come = 0
			for _, child in folder:GetChildren() do
				if child:IsA("Model") then
					come += 1
				end
			end
			if come >= wanted then
				return
			end
		end
		task.wait()
	end
end

-- The drill, its hoses and the petrol tank, lifted out of the cutscene's way while it played
-- (propLift, CutsceneController), back down where they were built -- under the black, as it ends
-- or is skipped.
-- Through the game's own propLift, its controllers moving each. The game's first zombies, out since
-- ZOMBIES_LEAD before the end, come down with them, at their spawn, and go.
local function bringPropsBack()
	local ok, propLift = pcall(function()
		return shared("propLift")
	end)
	if ok and type(propLift) == "table" and propLift.set then
		propLift.set(Vector3.zero)
	end
end

-- The gun ready in the hands as the game goes on: the game's gun keeper (BlasterUiController) looks
-- at it now, not at its next look -- drawn if it is not, drawn again if a part of it went missing
-- while the cutscene played, its screens as the gun is
local function readyGun()
	local ok, keeper = pcall(function()
		return shared("BlasterUiController")
	end)
	if
		ok
		and type(keeper) == "table"
		and not rawget(keeper, "IsFakeModule")
		and type(rawget(keeper, "checkNow")) == "function"
	then
		keeper.checkNow(true)
	end
end

--[=[
	The fight's first words, as the black lifts on it: how to shoot (the user, 12-10: "bring some
	instruction on how to shoot", then "for pc ... like a mouse showing how to click ... for
	mobile ... too much text, just Shoot"). A plate low in the middle: SHOOT, after a mouse with
	its left button clicking on a mouse, R2 on a gamepad, alone on a touch screen -- where a gold
	ring pulses round the gun's Shoot button instead. Gone once FIGHT_HINT_SHOTS shots are off
	(FIGHT_HINT_AFTER_SHOTS after the last), after FIGHT_HINT_LONGEST whatever, or at a death.
]=]
local FIGHT_HINT_NAME = "CutsceneFightHint"
local FIGHT_HINT_SHOTS = 3
local FIGHT_HINT_AFTER_SHOTS = 1.2
local FIGHT_HINT_LONGEST = 10
local FIGHT_HINT_FADE = 0.35
local FIGHT_HINT_GOLD = Color3.fromRGB(226, 168, 67)
local FIGHT_HINT_CREAM = Color3.fromRGB(255, 244, 222)
--[=[
	A loading sign while the screen is all black between the fight and the wake-up (the user,
	12-10: "while the screen is black on blinking i would need some loading so the player knows is
	not a bug"): a turning ring and LOADING, small, low on the right, over every black. Up
	`after` seconds from the call -- once the black is whole -- unless the wake-up has begun by
	then; away once its eyes start to open (SpawnIntroController's WakeOpening), or after
	LOADING_LONGEST whatever happens.
]=]
local LOADING_NAME = "CutsceneLoading"
local LOADING_ATTRIBUTE = "WakeOpening"
local LOADING_LONGEST = 20
local LOADING_CREAM = Color3.fromRGB(255, 244, 222)
-- Kept up this long after the wake-up begins: its eyes come apart from shut a moment after
local LOADING_AFTER_WAKE = 0.45
-- Bumped by a hide, calling off a show still to come; and when the show to come is due
local loadingToken = 0
local loadingDue: number? = nil

local function hideLoading()
	loadingToken += 1
	loadingDue = nil
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	local gui = playerGui and playerGui:FindFirstChild(LOADING_NAME)
	if not gui then
		return
	end
	gui.Name = LOADING_NAME .. "Going"
	for _, d in gui:GetDescendants() do
		if d:IsA("TextLabel") then
			TweenService:Create(d, TweenInfo.new(0.25), { TextTransparency = 1 }):Play()
		elseif d:IsA("UIStroke") then
			TweenService:Create(d, TweenInfo.new(0.25), { Transparency = 1 }):Play()
		end
	end
	task.delay(0.3, function()
		gui:Destroy()
	end)
end

-- The sign itself: a turning ring and LOADING, in the middle across, 80% down the screen
local function buildLoading(playerGui: PlayerGui)
	local small = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize.Y < 500
	local gui = Instance.new("ScreenGui")
	gui.Name = LOADING_NAME
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	-- Over every black: the cutscene's, the win's, a death's and the wake-up's (all COVER_ORDER)
	gui.DisplayOrder = COVER_ORDER + 50
	local holder = Instance.new("Frame")
	-- In the middle across, low: 80% down the screen (the user, 12-10)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.8)
	holder.AutomaticSize = Enum.AutomaticSize.XY
	holder.Size = UDim2.fromOffset(0, 0)
	holder.BackgroundTransparency = 1
	holder.Parent = gui
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 10)
	list.Parent = holder
	-- The ring: a round edge, bright along a part of it only, that part turning
	local size = if small then 16 else 20
	local ring = Instance.new("Frame")
	ring.Size = UDim2.fromOffset(size, size)
	ring.BackgroundTransparency = 1
	ring.LayoutOrder = 1
	ring.Parent = holder
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0.5, 0)
	round.Parent = ring
	local edge = Instance.new("UIStroke")
	edge.Color = LOADING_CREAM
	edge.Thickness = if small then 2.5 else 3
	edge.Transparency = 1
	edge.Parent = ring
	local arc = Instance.new("UIGradient")
	arc.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.45, 0.1),
		NumberSequenceKeypoint.new(0.55, 0.85),
		NumberSequenceKeypoint.new(1, 0.85),
	})
	arc.Parent = edge
	local label = Instance.new("TextLabel")
	label.AutomaticSize = Enum.AutomaticSize.XY
	label.Size = UDim2.fromOffset(0, 0)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = if small then 13 else 16
	label.TextColor3 = LOADING_CREAM
	label.TextTransparency = 1
	label.Text = "LOADING"
	label.LayoutOrder = 2
	label.Parent = holder
	gui.Parent = playerGui
	TweenService:Create(edge, TweenInfo.new(0.2), { Transparency = 0 }):Play()
	TweenService:Create(label, TweenInfo.new(0.2), { TextTransparency = 0.15 }):Play()
	local spin
	spin = RunService.RenderStepped:Connect(function(dt)
		if not gui.Parent then
			spin:Disconnect()
			return
		end
		arc.Rotation = (arc.Rotation + dt * 360) % 360
	end)
end

--[=[
	The loading sign up `after` seconds from now -- once the black is whole -- unless it is up
	already, or the wake-up has begun by then. A show due sooner stands: the switch's black
	coming on top of a death's does not put the sign off again (the user, 12-10: "i cannot see
	the loading anymore (at least not when zombies killed me)"). Away as the wake-up's eyes open
	(WakeOpening), or after LOADING_LONGEST whatever happens.
]=]
local function showLoading(after: number)
	-- A wake-up from here on is a new one
	player:SetAttribute(LOADING_ATTRIBUTE, nil)
	local due = os.clock() + after
	if loadingDue and loadingDue <= due then
		return
	end
	loadingDue = due
	local token = loadingToken
	task.delay(after, function()
		if token ~= loadingToken or loadingDue ~= due then
			return
		end
		loadingDue = nil
		local playerGui = player:FindFirstChildOfClass("PlayerGui")
		if not playerGui or player:GetAttribute(LOADING_ATTRIBUTE) or playerGui:FindFirstChild(LOADING_NAME) then
			return
		end
		buildLoading(playerGui)
		task.delay(LOADING_LONGEST, function()
			if token == loadingToken then
				hideLoading()
			end
		end)
	end)
end

-- Away a moment after the eyes start to open (SpawnIntroController), and up under the switch's
-- black too, should nothing have put it up yet
player:GetAttributeChangedSignal(LOADING_ATTRIBUTE):Connect(function()
	if player:GetAttribute(LOADING_ATTRIBUTE) then
		local token = loadingToken
		task.delay(LOADING_AFTER_WAKE, function()
			if token == loadingToken and player:GetAttribute(LOADING_ATTRIBUTE) then
				hideLoading()
			end
		end)
	end
end)
player:GetAttributeChangedSignal(SWITCH_ATTRIBUTE):Connect(function()
	if player:GetAttribute(SWITCH_ATTRIBUTE) then
		showLoading(0.3)
	end
end)

-- How long the shooting hint stays after the first shot, so the shot is seen to take it away
local FIGHT_HINT_AFTER_SHOT = 0.25

-- The Shoot button of a touch screen's gun screen, while it is up
local function shootButton(): GuiObject?
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	for _, screen in if playerGui then playerGui:GetChildren() else {} do
		if screen.Name == "BlasterTouchGui" and screen:IsA("ScreenGui") and screen.Enabled then
			local buttons = screen:FindFirstChild("Buttons")
			local shoot = buttons and buttons:FindFirstChild("ShootButton")
			if shoot and shoot:IsA("GuiObject") then
				return shoot
			end
		end
	end
	return nil
end

--[=[
	`onShot` once, at the player's first shot: the gun fired (its Tool's Activated), the left
	button or R2 pressed, or the Shoot button of a touch screen pressed. Returns what stops the
	watching.
]=]
local function watchFirstShot(character: Model, onShot: () -> ()): () -> ()
	local connections: { RBXScriptConnection } = {}
	local done = false
	local function stopWatching()
		done = true
		for _, connection in connections do
			connection:Disconnect()
		end
		table.clear(connections)
	end
	local function shot()
		if done then
			return
		end
		stopWatching()
		onShot()
	end
	local function watchTool(tool: Instance)
		if tool:IsA("Tool") then
			table.insert(connections, tool.Activated:Connect(shot))
		end
	end
	for _, child in character:GetChildren() do
		watchTool(child)
	end
	table.insert(connections, character.ChildAdded:Connect(watchTool))
	table.insert(connections, UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if input.UserInputType == Enum.UserInputType.MouseButton1 and not processed then
			shot()
		elseif input.KeyCode == Enum.KeyCode.ButtonR2 then
			shot()
		end
	end))
	-- The Shoot button comes out with the gun: looked for a while
	task.spawn(function()
		for _ = 1, 40 do
			if done then
				return
			end
			local button = shootButton()
			if button then
				table.insert(connections, button.InputBegan:Connect(function(input: InputObject)
					if
						input.UserInputType == Enum.UserInputType.Touch
						or input.UserInputType == Enum.UserInputType.MouseButton1
					then
						shot()
					end
				end))
				return
			end
			task.wait(0.25)
		end
	end)
	return stopWatching
end

--[=[
	On a computer, the tutorial's own mouse tile (tutorialGesture, as it shows how to place a
	defence) clicking, with SHOOT (the user, 12-10: "we had a version for the mouse clicking
	before today's update that was very good, i would use that"). Away as the plate is: after
	FIGHT_HINT_SHOTS shots, FIGHT_HINT_LONGEST, a death or the win.
]=]
local function showFightGesture(gesture, character: Model, humanoid: Humanoid)
	gesture.show("Shoot")
	local connections = {}
	local gone = false
	local shots = 0
	local function finish()
		if gone then
			return
		end
		gone = true
		for _, connection in connections do
			connection:Disconnect()
		end
		gesture.hide()
	end
	-- Gone at the first shot, as it is taken (the user, 12-10: "it should fade-out once i click
	-- (same for mobile)")
	local stopWatching = watchFirstShot(character, function()
		task.delay(FIGHT_HINT_AFTER_SHOT, finish)
	end)
	table.insert(connections, { Disconnect = stopWatching })
	table.insert(connections, humanoid.Died:Connect(finish))
	table.insert(connections, workspace:GetAttributeChangedSignal("FightWon"):Connect(finish))
	task.delay(FIGHT_HINT_LONGEST, finish)
end

local function showFightHint()
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (playerGui and humanoid) or playerGui:FindFirstChild(FIGHT_HINT_NAME) then
		return
	end
	local touch = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
	local pad = not touch and UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled
	if not touch and not pad then
		local ok, gesture = pcall(shared, "tutorialGesture")
		if ok and type(gesture) == "table" and gesture.show then
			showFightGesture(gesture, character, humanoid)
			return
		end
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = FIGHT_HINT_NAME
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 90
	local plate = Instance.new("Frame")
	plate.Name = "Plate"
	plate.AnchorPoint = Vector2.new(0.5, 0)
	plate.Position = UDim2.fromScale(0.5, 0.62)
	plate.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	plate.BackgroundTransparency = 1
	plate.AutomaticSize = Enum.AutomaticSize.XY
	plate.Size = UDim2.fromOffset(0, 0)
	plate.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = plate
	local rim = Instance.new("UIStroke")
	rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rim.Color = FIGHT_HINT_GOLD
	rim.Thickness = 2
	rim.Transparency = 1
	rim.Parent = plate
	local pad2 = Instance.new("UIPadding")
	pad2.PaddingLeft, pad2.PaddingRight = UDim.new(0, 22), UDim.new(0, 22)
	pad2.PaddingTop, pad2.PaddingBottom = UDim.new(0, 10), UDim.new(0, 12)
	pad2.Parent = plate
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 14)
	list.Parent = plate
	-- Smaller on a small screen
	local small = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize.Y < 500
	local function line(text: string, size: number, color: Color3, order: number): TextLabel
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.AutomaticSize = Enum.AutomaticSize.XY
		label.Size = UDim2.fromOffset(0, 0)
		label.Font = Enum.Font.GothamBlack
		label.TextSize = if small then math.floor(size * 0.7) else size
		label.TextColor3 = color
		label.TextTransparency = 1
		label.Text = text
		label.LayoutOrder = order
		label.Parent = plate
		return label
	end
	-- What fades in and out with the plate: { instance, property, shown value }
	local faders = {}
	local function fades(instance: Instance, property: string, shown: number)
		table.insert(faders, { instance, property, shown })
	end

	-- A mouse, drawn: its body, the line between its buttons, its left button -- clicking,
	-- flashing gold as it goes down (clicks)
	local scale = if small then 0.75 else 1
	local clicks: { Tween } = {}
	if not touch and not pad then
		local body = Instance.new("Frame")
		body.Name = "Mouse"
		body.LayoutOrder = 1
		body.Size = UDim2.fromOffset(math.floor(30 * scale), math.floor(44 * scale))
		body.BackgroundColor3 = FIGHT_HINT_CREAM
		body.BackgroundTransparency = 1
		body.Parent = plate
		local bodyCorner = Instance.new("UICorner")
		bodyCorner.CornerRadius = UDim.new(0.5, 0)
		bodyCorner.Parent = body
		fades(body, "BackgroundTransparency", 0)
		local left = Instance.new("Frame")
		left.Name = "Left"
		left.Size = UDim2.fromScale(0.5, 0.42)
		left.BackgroundColor3 = FIGHT_HINT_GOLD
		left.BackgroundTransparency = 1
		left.BorderSizePixel = 0
		left.Parent = body
		local leftCorner = Instance.new("UICorner")
		leftCorner.CornerRadius = UDim.new(0.5, 0)
		leftCorner.Parent = left
		-- Out with the rest (its click tween, started after, has it while shown)
		fades(left, "BackgroundTransparency", 1)
		local split = Instance.new("Frame")
		split.Name = "Split"
		split.AnchorPoint = Vector2.new(0.5, 0)
		split.Position = UDim2.fromScale(0.5, 0)
		split.Size = UDim2.new(0, 2, 0.42, 0)
		split.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
		split.BackgroundTransparency = 1
		split.BorderSizePixel = 0
		split.Parent = body
		fades(split, "BackgroundTransparency", 0)
		local across = Instance.new("Frame")
		across.Name = "Across"
		across.Position = UDim2.fromScale(0, 0.42)
		across.Size = UDim2.new(1, 0, 0, 2)
		across.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
		across.BackgroundTransparency = 1
		across.BorderSizePixel = 0
		across.Parent = body
		fades(across, "BackgroundTransparency", 0)
		-- The click: the left button lit, again and again
		table.insert(
			clicks,
			TweenService:Create(
				left,
				TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, -1, true, 0.25),
				{ BackgroundTransparency = 0 }
			)
		)
	elseif pad then
		local key = line("R2", 26, FIGHT_HINT_GOLD, 1)
		fades(key, "TextTransparency", 0)
	end
	local words = line("SHOOT", 30, FIGHT_HINT_CREAM, 2)
	fades(words, "TextTransparency", 0)
	fades(plate, "BackgroundTransparency", 0.12)
	fades(rim, "Transparency", 0)
	gui.Parent = playerGui

	local info = TweenInfo.new(FIGHT_HINT_FADE, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local function fadeTo(shown: boolean)
		for _, fader in faders do
			TweenService:Create(fader[1], info, { [fader[2]] = if shown then fader[3] else 1 }):Play()
		end
		for _, click in clicks do
			if shown then
				click:Play()
			else
				click:Cancel()
			end
		end
	end
	fadeTo(true)

	-- A touch screen's Shoot button ringed, pulsing
	local ring: Frame? = nil
	local pulse: Tween? = nil
	local function ringShoot()
		if ring or not touch then
			return
		end
		for _, screen in playerGui:GetChildren() do
			if screen.Name == "BlasterTouchGui" and screen:IsA("ScreenGui") and screen.Enabled then
				local buttons = screen:FindFirstChild("Buttons")
				local shoot = buttons and buttons:FindFirstChild("ShootButton")
				if shoot and shoot:IsA("GuiObject") then
					local r = Instance.new("Frame")
					r.Name = "FightHintRing"
					r.AnchorPoint = Vector2.new(0.5, 0.5)
					r.Position = UDim2.fromScale(0.5, 0.5)
					r.Size = UDim2.fromScale(1.08, 1.08)
					r.BackgroundTransparency = 1
					r.ZIndex = shoot.ZIndex + 1
					local round = Instance.new("UICorner")
					round.CornerRadius = UDim.new(0.5, 0)
					round.Parent = r
					local stroke = Instance.new("UIStroke")
					stroke.Color = FIGHT_HINT_GOLD
					stroke.Thickness = 4
					stroke.Parent = r
					r.Parent = shoot
					ring = r
					pulse = TweenService:Create(
						r,
						TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
						{ Size = UDim2.fromScale(1.3, 1.3) }
					)
					pulse:Play()
					return
				end
			end
		end
	end

	local connections = {}
	local gone = false
	local shots = 0
	local function finish()
		if gone then
			return
		end
		gone = true
		for _, connection in connections do
			connection:Disconnect()
		 end
		if pulse then
			pulse:Cancel()
		end
		if ring then
			ring:Destroy()
		end
		fadeTo(false)
		task.delay(FIGHT_HINT_FADE, function()
			gui:Destroy()
		end)
	end
	-- Gone at the first shot, as it is taken (the user, 12-10: "it should fade-out once i click
	-- (same for mobile)")
	local stopWatching = watchFirstShot(character, function()
		task.delay(FIGHT_HINT_AFTER_SHOT, finish)
	end)
	table.insert(connections, { Disconnect = stopWatching })
	table.insert(connections, humanoid.Died:Connect(finish))
	task.delay(FIGHT_HINT_LONGEST, finish)
	-- The Shoot button comes out with the gun: looked for a while
	task.spawn(function()
		for _ = 1, 20 do
			if gone or ring then
				return
			end
			ringShoot()
			task.wait(0.25)
		end
	end)
end

--[=[
	The fight's goal reached (NPCService's FightWon, RESIST_SECONDS in): the win, then the black the
	wake-up's blinking comes out of (the user, 12-10: "after you held the line start the blinking,
	and make it look better!"). The world dimmed behind it; a gold rule drawn out from the middle
	each way, YOU HELD THE LINE! rising into place between them in the game's title face, and
	under it what was done; the tutorial's goal sound. FIGHT_WIN_BLACK in, the screen goes black
	over FIGHT_WIN_FADE -- the server knocks the character out under it (WIN_HOLD), on to the
	tutorial -- and the black stays until the death's own has taken over. Once a fight.
]=]
local FIGHT_WIN_NAME = "CutsceneFightWin"
local FIGHT_WIN_BLACK = 2.2
local FIGHT_WIN_FADE = 0.8
local FIGHT_WIN_FONT = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Heavy)
local FIGHT_WIN_SUB_FONT = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)
local function showFightWin()
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if not playerGui or playerGui:FindFirstChild(FIGHT_WIN_NAME) then
		return
	end
	-- The how-to-shoot plate, should it still be up
	local hint = playerGui:FindFirstChild(FIGHT_HINT_NAME)
	if hint then
		hint:Destroy()
	end
	local small = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize.Y < 500

	local gui = Instance.new("ScreenGui")
	gui.Name = FIGHT_WIN_NAME
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.ResetOnSpawn = false
	-- Over the game's screens, under the place's own blacks (COVER_ORDER)
	gui.DisplayOrder = COVER_ORDER - 10

	-- A dark band across the middle, soft top and bottom, for the words to stand on whatever is
	-- behind -- the world a little dimmed all over too
	local dim = Instance.new("Frame")
	dim.Name = "Dim"
	dim.Size = UDim2.fromScale(1, 1)
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	dim.BackgroundTransparency = 1
	dim.BorderSizePixel = 0
	dim.Parent = gui
	local band = Instance.new("Frame")
	band.Name = "Band"
	band.AnchorPoint = Vector2.new(0.5, 0.5)
	band.Position = UDim2.fromScale(0.5, 0.44)
	band.Size = UDim2.fromScale(1, 0)
	band.BackgroundColor3 = Color3.fromRGB(12, 7, 2)
	band.BorderSizePixel = 0
	band.Parent = gui
	local bandSoft = Instance.new("UIGradient")
	bandSoft.Rotation = 90
	bandSoft.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.28, 0.2),
		NumberSequenceKeypoint.new(0.72, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	bandSoft.Parent = band

	local middle = Instance.new("Frame")
	middle.Name = "Middle"
	middle.AnchorPoint = Vector2.new(0.5, 0.5)
	middle.Position = UDim2.fromScale(0.5, 0.42)
	middle.Size = UDim2.fromScale(1, 0.3)
	middle.BackgroundTransparency = 1
	middle.Parent = gui

	-- The title: cream to gold, a dark edge, and a shadow under it
	local function titleLabel(name: string): TextLabel
		local label = Instance.new("TextLabel")
		label.Name = name
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Position = UDim2.fromScale(0.5, 0.47)
		label.Size = UDim2.fromScale(0.9, 0.46)
		label.BackgroundTransparency = 1
		label.FontFace = FIGHT_WIN_FONT
		label.TextScaled = true
		label.TextTransparency = 1
		label.Text = "YOU HELD THE LINE!"
		local size = Instance.new("UITextSizeConstraint")
		size.MaxTextSize = if small then 44 else 82
		size.Parent = label
		label.Parent = middle
		return label
	end
	local shadow = titleLabel("Shadow")
	shadow.TextColor3 = Color3.new(0, 0, 0)
	shadow.Position = UDim2.new(0.5, 0, 0.47, if small then 3 else 5)
	local title = titleLabel("Title")
	title.TextColor3 = Color3.new(1, 1, 1)
	local titleStroke = Instance.new("UIStroke")
	titleStroke.Color = Color3.fromRGB(58, 30, 6)
	titleStroke.Thickness = if small then 2.5 else 4
	titleStroke.Transparency = 1
	titleStroke.Parent = title
	local shine = Instance.new("UIGradient")
	shine.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 249, 220)),
		ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 214, 110)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(232, 160, 48)),
	})
	shine.Rotation = 90
	shine.Parent = title
	local rise = Instance.new("UIScale")
	rise.Scale = 1.18
	rise.Parent = title
	local shadowRise = Instance.new("UIScale")
	shadowRise.Scale = 1.18
	shadowRise.Parent = shadow

	local sub = Instance.new("TextLabel")
	sub.Name = "Sub"
	sub.AnchorPoint = Vector2.new(0.5, 0)
	sub.Position = UDim2.fromScale(0.5, 0.82)
	sub.Size = UDim2.fromScale(0.8, 0.13)
	sub.BackgroundTransparency = 1
	sub.FontFace = FIGHT_WIN_SUB_FONT
	sub.TextScaled = true
	sub.TextColor3 = Color3.fromRGB(246, 214, 150)
	sub.TextTransparency = 1
	sub.Text = "60  SECONDS  SURVIVED"
	sub.Parent = middle
	local subSize = Instance.new("UITextSizeConstraint")
	subSize.MaxTextSize = if small then 15 else 21
	subSize.Parent = sub

	-- The rules over and under the title, drawn out from the middle each way, a gold diamond on
	-- each at its middle
	local rules, diamonds = {}, {}
	for _, y in { 0.13, 0.76 } do
		local rule = Instance.new("Frame")
		rule.AnchorPoint = Vector2.new(0.5, 0.5)
		rule.Position = UDim2.fromScale(0.5, y)
		rule.Size = UDim2.new(0, 0, 0, 2)
		rule.BackgroundColor3 = FIGHT_HINT_GOLD
		rule.BorderSizePixel = 0
		rule.Parent = middle
		local fadeEnds = Instance.new("UIGradient")
		fadeEnds.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(1, 1),
		})
		fadeEnds.Parent = rule
		table.insert(rules, rule)
		local diamond = Instance.new("Frame")
		diamond.AnchorPoint = Vector2.new(0.5, 0.5)
		diamond.Position = UDim2.fromScale(0.5, y)
		diamond.Size = UDim2.fromOffset(0, 0)
		diamond.Rotation = 45
		diamond.BackgroundColor3 = Color3.fromRGB(255, 214, 110)
		diamond.BorderSizePixel = 0
		diamond.Parent = middle
		local edge = Instance.new("UIStroke")
		edge.Color = Color3.fromRGB(58, 30, 6)
		edge.Thickness = 2
		edge.Parent = diamond
		table.insert(diamonds, diamond)
	end

	-- The black over it all, last
	local black = Instance.new("Frame")
	black.Name = "Black"
	black.Size = UDim2.fromScale(1, 1)
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BackgroundTransparency = 1
	black.BorderSizePixel = 0
	black.ZIndex = 10
	black.Parent = gui
	gui.Parent = playerGui

	-- In: the world dimmed and the band opening, the title settling down into place as it comes
	-- clear, the rules drawn out and their diamonds, then the line under it
	local quint = TweenInfo.new(0.55, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	TweenService:Create(dim, TweenInfo.new(0.6), { BackgroundTransparency = 0.6 }):Play()
	TweenService:Create(band, quint, { Size = UDim2.fromScale(1, 0.5) }):Play()
	for _, label in { title, shadow } do
		TweenService:Create(label, quint, { TextTransparency = if label == shadow then 0.55 else 0 }):Play()
	end
	TweenService:Create(titleStroke, quint, { Transparency = 0 }):Play()
	for _, scale in { rise, shadowRise } do
		TweenService:Create(scale, quint, { Scale = 1 }):Play()
	end
	task.delay(0.15, function()
		for _, rule in rules do
			TweenService:Create(rule, TweenInfo.new(0.8, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
				Size = UDim2.new(0.6, 0, 0, 2),
			}):Play()
		end
		local size = if small then 8 else 11
		for _, diamond in diamonds do
			TweenService:Create(diamond, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				Size = UDim2.fromOffset(size, size),
			}):Play()
		end
	end)
	task.delay(0.4, function()
		TweenService:Create(sub, quint, { TextTransparency = 0 }):Play()
	end)
	pcall(function()
		-- The game's own, as the tutorial's goals play it (TutorialPanel)
		shared("SoundController"):Play("GoalDone")
	end)

	-- Then the black, and kept until the death's own black has it -- the loading sign on it
	showLoading(FIGHT_WIN_BLACK + FIGHT_WIN_FADE)
	task.delay(FIGHT_WIN_BLACK, function()
		TweenService:Create(black, TweenInfo.new(FIGHT_WIN_FADE, Enum.EasingStyle.Sine, Enum.EasingDirection.In), {
			BackgroundTransparency = 0,
		}):Play()
	end)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local function away()
		if gui.Parent then
			gui:Destroy()
		end
	end
	if humanoid then
		humanoid.Died:Connect(function()
			task.delay(0.5, away)
		end)
	end
	-- And never left up, whatever happens
	task.delay(10, away)
end

-- The fight's win watched for, from its start: once -- and a death in it, whose black the loading
-- sign goes on too
local function watchFightWin()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.Died:Once(function()
			if workspace:GetAttribute("FightWon") ~= true then
				showLoading(0.35)
			end
		end)
	end
	if workspace:GetAttribute("FightWon") == true then
		showFightWin()
		return
	end
	local connection
	connection = workspace:GetAttributeChangedSignal("FightWon"):Connect(function()
		if workspace:GetAttribute("FightWon") == true then
			connection:Disconnect()
			showFightWin()
		end
	end)
end

-- The game goes on: the horde, then the night (CutsceneController)
local function over()
	player:SetAttribute(RUNNING_ATTRIBUTE, false)
end

local function play()
	if playing then
		return
	end
	playing = true

	-- Its sound and its faces loading from now: while the scene's data comes from the server, the
	-- player's look is waited for and the map streams in -- and on while it plays
	local sound = cutsceneSound()
	local scene = ReplicatedStorage:FindFirstChild("CutsceneScene")
	local sceneRigs = scene and scene:FindFirstChild("Workspace")
	if sceneRigs then
		loadFaces(sceneRigs:GetChildren())
	end

	if not data then
		dataReady.Event:Wait()
	end
	if not data then
		warn("[Cutscene] No cutscene data from server")
		sound.drop()
		playing = false
		bringPropsBack()
		startView()
		over()
		return
	end

	local gui, top, bottom, fade, skip, skipGui = buildGui()
	local showScreens = hideScreens({ gui, skipGui })
	local savedCore = {}
	setCoreGui(false, savedCore)
	local controls = getControls()
	if controls then
		controls:Disable()
	end
	-- Also freeze the character (covers places without the default PlayerModule).
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local savedMove = humanoid and { humanoid.WalkSpeed, humanoid.JumpPower, humanoid.JumpHeight }
	if humanoid then
		humanoid.WalkSpeed, humanoid.JumpPower, humanoid.JumpHeight = 0, 0, 0
	end
	-- How the player looks, read off their character before it goes see-through
	local look = captureLook(true)
	local worn = look and lookKey(look)
	local showCharacter, seeThrough = hideCharacter()

	-- Under the black: the scene in -- its heroes dressed as the player, and dressed again should
	-- their look still be arriving (redressLate) -- and its light on
	local mounted, roots = mountScene()
	dressStandIns(mounted, look)
	local stopDressing = redressLate(mounted, seeThrough, worn)
	holdStarterGun(mounted)
	local light = applyLight()

	local cutscene = CutscenePlayer.new(data, roots)
	-- Only the map around its first shot waited for: the rest of the map along its camera path, its
	-- faces and its sound come in while it plays (prestream, loadFaces, sound.follow)
	prestream(cutscene)

	-- The first shot, and the sound kept to it from there -- told to the arriving black's loading
	-- sign, which goes as the first shot comes up (ReplicatedFirst.Cutscene)
	player:SetAttribute("CutscenePlaying", true)
	cutscene:Play()
	sound.follow(cutscene)

	-- Cut short by the switch to the tutorial, come before it started or while it plays: stopped
	-- where it is, its sound with it
	local cutShort = false
	local function stopShort()
		if player:GetAttribute(SWITCH_ATTRIBUTE) and cutscene.playing then
			cutShort = true
			sound.drop()
			cutscene:Stop()
		end
	end
	local switchWatch = player:GetAttributeChangedSignal(SWITCH_ATTRIBUTE):Connect(stopShort)
	stopShort()
	tween(top, { Size = UDim2.fromScale(1, BAR_SHARE) })
	tween(bottom, { Size = UDim2.fromScale(1, BAR_SHARE) })
	tween(fade, { BackgroundTransparency = 1 })

	-- The game's first zombies called out (CutsceneEnding), once -- a little before the end, out of
	-- sight until the black, or at a skip -- and when (os.clock): what a skip's black waits on
	local calledAt: number? = nil
	local function callZombies()
		if not calledAt then
			calledAt = os.clock()
			player:SetAttribute(ENDING_ATTRIBUTE, true)
		end
	end

	-- Skipped: the button gone, the game's first zombies called out should they not be yet, and the
	-- picture and its sound faded out together -- then the cutscene stopped under the black, to end
	-- as it ends by itself. A press is taken only while the button is up (skipShown).
	local skipped = false
	local skipShown = false
	local closing = false
	skip.Activated:Connect(function()
		if skipped or not skipShown or not cutscene.playing then
			return
		end
		skipped, skipShown = true, false
		showSkip(skip, false)
		callZombies()
		sound.fadeOut(SKIP_FADE)
		tween(fade, { BackgroundTransparency = 0 }, SKIP_FADE).Completed:Wait()
		cutscene:Stop()
	end)
	task.delay(SKIP_SHOW_AFTER, function()
		if cutscene.playing and not (skipped or skipShown or closing) then
			skipShown = true
			showSkip(skip, true)
		end
	end)

	-- Fade to black just before the last frame -- the Skip button going with it, of no use by then
	local fadeOutAt = math.max(0, cutscene.length / cutscene.fps - FADE_TIME)
	task.delay(fadeOutAt, function()
		if cutscene.playing and not skipped then
			closing = true
			if skipShown then
				skipShown = false
				showSkip(skip, false)
			end
			tween(fade, { BackgroundTransparency = 0 })
		end
	end)
	-- The game's first zombies out a little before that, out of sight until the black
	task.delay(math.max(0, cutscene.length / cutscene.fps - ZOMBIES_LEAD), function()
		if cutscene.playing then
			callZombies()
		end
	end)

	-- Stopped already (stopShort), its Finished gone by
	if cutscene.playing then
		cutscene.Finished:Wait()
	end
	switchWatch:Disconnect()

	-- Back to gameplay -- under the black, the scene out, the game's light and the character back
	skip.Visible = false
	fade.BackgroundTransparency = 0
	stopDressing()
	for _, instance in mounted do
		instance:Destroy()
	end
	restoreLight(light)
	showCharacter()

	-- Cut short: the rest back at once, under the switch's black (ReplicatedFirst.Cutscene) -- the
	-- screens before the tutorial's intro puts them away for itself, so they come back after it
	-- (SpawnIntroController). No view to set: the tutorial starts with a character of its own
	if cutShort then
		bringPropsBack()
		gui:Destroy()
		skipGui:Destroy()
		showScreens()
		setCoreGui(true, savedCore)
		if controls then
			controls:Enable()
		end
		if humanoid and savedMove and humanoid.Parent then
			humanoid.WalkSpeed, humanoid.JumpPower, humanoid.JumpHeight = table.unpack(savedMove)
		end
		remotes:WaitForChild("Finished"):FireServer()
		playing = false
		over()
		return
	end
	-- Skipped: the game's first zombies, maybe only just called out, given until they have come
	-- (waitForZombies) -- there by now at the cutscene's own end
	if skipped and calledAt then
		waitForZombies(calledAt + SKIP_ZOMBIES_WAIT)
	end
	-- The base's props back where they belong, and first person looking out at the zombies, before
	-- the black lifts
	bringPropsBack()
	startView()
	local letGoOfLook = pullToZombies()
	readyGun()
	tween(top, { Size = UDim2.fromScale(1, 0) })
	tween(bottom, { Size = UDim2.fromScale(1, 0) })
	tween(fade, { BackgroundTransparency = 1 }).Completed:Wait()
	gui:Destroy()
	skipGui:Destroy()
	showScreens()
	-- The gun's screens as the gun is, whatever they were put back as
	readyGun()

	setCoreGui(true, savedCore)
	if controls then
		controls:Enable()
	end
	if humanoid and savedMove and humanoid.Parent then
		humanoid.WalkSpeed, humanoid.JumpPower, humanoid.JumpHeight = table.unpack(savedMove)
	end
	-- Theirs to look about from here: the pull eases off over the next seconds
	letGoOfLook()
	-- And how to shoot, as the fight starts -- and its win, when it comes
	showFightHint()
	watchFightWin()
	remotes:WaitForChild("Finished"):FireServer()
	playing = false
	over()
end

remotes:WaitForChild("Play").OnClientEvent:Connect(play)

-- This game: as the black the player arrives under lifts (ReplicatedFirst.Cutscene)
local function onRunning()
	if player:GetAttribute(RUNNING_ATTRIBUTE) == true then
		task.spawn(play)
	end
end
player:GetAttributeChangedSignal(RUNNING_ATTRIBUTE):Connect(onRunning)
onRunning()
