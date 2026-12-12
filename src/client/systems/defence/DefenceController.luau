--!nonstrict

local CollectionService = game:GetService("CollectionService")

local isLocalPlayerDead = shared("isLocalPlayerDead")
local notifyError = shared("notifyError")
local Observers = shared("Observers")
local Players = shared("Players")
local UserInputService = game:GetService("UserInputService")
local Trove = shared("Trove")
local Net = shared("Net")
local GameHud = shared("GameHud")
local placementPreview = shared("placementPreview")
local playPickup = shared("playPickup")
local playThrow = shared("playThrow")
local pickupStands = shared("pickupStands")
local PlacedDefenceController = shared("PlacedDefenceController")
local TotemConfig = shared("TotemConfig")

local ns = Net.Client("Defence")
local dropDefence = ns:Rpc("DropDefence")
-- The same purchase the barracks' Pick up prompt makes (pickupDefence)
local pickupDefence = ns:Rpc("PickupDefence")

-- Defences that, once one is placed, are bought again straight away and put
-- back over the player's head -- so a run of them goes down click after click
-- without walking back to the barracks. By the pickup model's name. A failed
-- purchase (not enough money) just leaves the hands empty.
--
-- Every defence bought with dollars. Not the tesla tower -- it comes out of a
-- stock bought with Robux, which a rebuy would spend without asking -- and not
-- totems, which are tools rather than barracks pickups.
local AUTO_REBUY = {
	FenceModel = true,
	TrapModel = true,
	ArcherModel = true,
	CanonModel = true,
	MortarModel = true,
	MachineGunModel = true,
}

local LocalPlayer = Players.LocalPlayer

-- Longest a rebuy waits for an answer before it settles on what the server's
-- Defence attribute says, in seconds: the reply does not always arrive
local REBUY_SETTLE_TIME = 2

-- Local-only player attribute: true while the Drop button is held back -- not
-- shown, and its X key selling nothing -- by the tutorial, till the first
-- fences are all down (TutorialController). The X key still calls a line off.
local DROP_HELD_ATTRIBUTE = "DefenceDropHeld"

-- How long the local player's carry may be on the server with nothing over
-- their head here before it is built anyway, in seconds (_recarry): whatever
-- picked it up builds it well within this, unless its reply went missing
local RECONCILE_WAIT = 2

-- The tag the pickup models carry. What the player carries is a clone of the
-- tagged model itself, so there is no separate template asset to keep in sync
-- with what is actually placed in the world.
local DEFENCE_TAG = "Defence"

-- Workspace folder the carried clones are parented into, so they are not loose
-- children of workspace
local CARRY_FOLDER_NAME = "CarriedDefences"

-- Surfaces defences can be built on. Same tag PlacementGrid keys off; named
-- here rather than reached through it, since this only cares about the visual.
local PLACEBLE_TAG = "Placeble"

-- How long a Placeble model may take to bring its PrimaryPart in before it is
-- reported as having none, in seconds
local PRIMARY_PART_WAIT = 10

-- Studs above the head the model floats
local CARRY_HEIGHT = 1.2

-- Another player's pickup flies from a stand of its kind this near them: the
-- prompt's reach, and some over for their walking off while it replicates
local STAND_REACH = shared("PromptConfig").MaxDistance + 10

-- A defence carried this soon after the last one went down was bought again
-- on its own (AUTO_REBUY), not taken off a stand: it only appears overhead
local REBUY_WINDOW = 1.5

-- Big amounts are shortened past this, with one decimal: 1534 is 1.5K
local ABBREVIATIONS = {
	{ value = 1e9, suffix = "B" },
	{ value = 1e6, suffix = "M" },
	{ value = 1e3, suffix = "K" },
}

--[=[
	A dollar amount as the Drop button shows it: one decimal, with K, M or B past
	a thousand -- 1534 is "1.5K", 250 is "250", 12.75 is "12.7". A trailing ".0"
	is dropped, so a round price does not read as "250.0".

	Rounded down, not to nearest, so an amount never rounds up into the next
	unit or promises more than the sale pays: 999999 is "999.9K".
]=]
local function formatDollars(amount: number): string
	local value, suffix = amount, ""
	for _, unit in ABBREVIATIONS do
		if amount >= unit.value then
			value, suffix = amount / unit.value, unit.suffix
			break
		end
	end

	local text = ("%.1f"):format(math.floor(value * 10) / 10):gsub("%.0$", "")
	return text .. suffix
end

local DefenceController = {
	_carried = {}, -- [player] = model

	-- When each player's last carry went, by os.clock(): another player's
	-- defence carried again moments later was bought again, not picked up
	_droppedAt = {},

	-- The dollar amounts the Drop button shows, for anything else that shows
	-- one the same way
	FormatDollars = formatDollars,

	-- Totem tools hidden in another player's hand while the copy over their head
	-- stands in for it, with the transparency each part had: [player] = { [part] = number }
	_hiddenTools = {},
	_defenceUI = nil,
	_stopPreview = nil,

	-- Unparented copy of what the local player picked up, kept alive for as long
	-- as they are carrying it. Everything shown or built comes from this rather
	-- than from the world model, which an upgrade can shrink away underneath us.
	_source = nil,
}

--[=[
	Strips everything that made the source a pickup.

	Clone() copies CollectionService tags along with the instances, so a raw
	clone is itself tagged Defence -- observeTag fires for it, a prompt gets built
	on the model floating above the player's head, and findPickup can even match
	it as a valid pickup. The prompts inside come along for the ride too.
]=]
local function stripPickup(model: Model)
	if CollectionService:HasTag(model, DEFENCE_TAG) then
		CollectionService:RemoveTag(model, DEFENCE_TAG)
	end

	for _, descendant in model:GetDescendants() do
		if descendant:IsA("ProximityPrompt") then
			descendant:Destroy()
		elseif CollectionService:HasTag(descendant, DEFENCE_TAG) then
			CollectionService:RemoveTag(descendant, DEFENCE_TAG)
		end
	end
end

local function getCarryFolder(): Folder
	local folder = workspace:FindFirstChild(CARRY_FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = CARRY_FOLDER_NAME
		folder.Parent = workspace
	end
	return folder
end

-- Same shape as PetrolController:PickUpBarrel -- the model is welded to the
-- head, positioned from the head/root offset so it sits above them.
--
-- Taken off `stand`, it is flown there from the stand first (playPickup) and
-- welded once it lands; otherwise it is simply put there.
function DefenceController:_carry(player: Player, model: Model, stand: Model?)
	task.spawn(function()
		local character = player.Character or player.CharacterAdded:Wait()
		local head = character:FindFirstChild("Head")
		local root = character.PrimaryPart

		if not head or not root then
			return
		end

		-- Any part will do to hang the model from. A model with no PrimaryPart
		-- set used to bail here, which left the whole thing standing wherever it
		-- was cloned rather than over anyone's head.
		local primary = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
		if not primary then
			warn(("DefenceController: '%s' has no BasePart to weld"):format(model.Name))
			return
		end

		-- The point the model hangs from: an attachment literally called
		-- "Attachment", the same marker the level-swap controllers align by.
		--
		-- Only that name. A rigged model carries attachments for its own jobs --
		-- Shooting at the muzzle, Rotate1 and Rotate2 at the mount -- and
		-- hanging a tower off any of those dangles it by the end of its barrel.
		-- With none to be found the model is centred instead, which is right far
		-- more often than an arbitrary attachment is.
		local anchor = primary:FindFirstChild("Attachment")
			or model:FindFirstChild("Attachment", true)

		local offset = head.Position.Y - root.Position.Y + CARRY_HEIGHT
		local target = root.CFrame * CFrame.new(0, offset, 0)

		-- Where it is carried, worked out without moving it yet, so a pickup
		-- can fly it there from its stand first
		local shift
		if anchor and anchor:IsA("Attachment") then
			-- Slid, not reoriented: the model keeps the rotation it was authored
			-- with and simply moves until the attachment sits on the target.
			--
			-- Matching the attachment's full CFrame instead looks equivalent and
			-- is not -- an attachment carries an orientation of its own, and
			-- honouring it tips the whole model over, which puts the body
			-- somewhere other than above the head even though the marker landed
			-- exactly right. Same translate the level-swap controllers use.
			shift = target.Position - anchor.WorldPosition
		else
			-- No marker, so the model is centred on the target rather than hung
			-- from its pivot. A pivot can sit anywhere -- often at a corner, or
			-- at the base of a tower -- and a model held by one of those is not
			-- over the head in any way a player would recognise.
			local boundingCFrame = model:GetBoundingBox()
			shift = target.Position - boundingCFrame.Position
		end

		-- Lifted clear of the head if the alignment left it low.
		--
		-- An Attachment marks a point on the model, not the model's underside,
		-- and there is no saying where an author put it -- one sitting three
		-- studs above the model's centre lands the marker over the head and the
		-- tower itself around the player's ears. This raises the model until
		-- nothing hangs below the carry height, and does nothing at all when the
		-- marker was already near the base.
		local boxCFrame, boxSize = model:GetBoundingBox()
		local lowest = boxCFrame.Position.Y + shift.Y - boxSize.Y / 2

		if lowest < target.Position.Y then
			shift += Vector3.new(0, target.Position.Y - lowest, 0)
		end

		local carried = model:GetPivot() + shift

		-- Massless is the important one. Welding a model to the head puts it in
		-- the character's assembly, and a rigged defence weighs enough to throw
		-- the player around when it gets there. Weightless, it rides along
		-- without touching how the character moves.
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.CanCollide = false
				descendant.Massless = true
			end
		end

		-- Keeps the carried model from being chosen as the assembly root, which
		-- would let it drag the character around
		primary.RootPriority = -127

		local function attach(pivot: CFrame)
			-- Dropped or placed while it was on its way
			if not model.Parent then
				return
			end
			model:PivotTo(pivot)

			-- Every other part joins the carried one. A single-part fence never
			-- needed this, but a rigged defence is a FixPart and a MobilePart:
			-- weld only the primary and the other half stays anchored in the air
			-- while the first half follows the player.
			--
			-- Joined while everything is still anchored and already positioned,
			-- so each constraint records the offset the model was built with.
			for _, descendant in model:GetDescendants() do
				if descendant:IsA("BasePart") and descendant ~= primary then
					local join = Instance.new("WeldConstraint")
					join.Name = "CarryWeld"
					join.Part0 = primary
					join.Part1 = descendant
					join.Parent = descendant
				end
			end

			local weld = Instance.new("WeldConstraint")
			weld.Name = "Weld"
			weld.Part0 = head
			weld.Part1 = primary
			weld.Parent = primary

			-- One frame for the constraints to bind before anything is let go.
			-- Unanchoring in the same frame the welds are made drops the parts
			-- loose for a step -- they fall away from where they were just
			-- placed, and the joint then holds them wherever they landed.
			task.wait()

			-- Dropped or placed while that frame passed
			if not model.Parent then
				return
			end

			-- Unanchored last, once every joint exists and has taken hold
			for _, descendant in model:GetDescendants() do
				if descendant:IsA("BasePart") then
					descendant.Anchored = false
				end
			end

			-- Settled over the head: what placing it throws
			playThrow.track(player, model)
		end

		-- Off a stand: pulled from it into the hands, and welded where it lands
		if stand and stand.Parent and playPickup(player, model, stand, carried, {
			materialize = player ~= LocalPlayer,
			onLanded = attach,
		}) then
			return
		end

		-- Bought again straight after the last one was thrown: popped into the
		-- hands, and welded once it is there
		if playThrow.refill(player, model, carried, attach) then
			return
		end

		attach(carried)
	end)
end

--[=[
	Carries a clone of `template` above the player's head.

	The model is passed in by whichever prompt was triggered, rather than looked
	up: several pickups share a name -- one per level -- so a name cannot pick out
	the one that was actually touched.

	A template standing in the world is the stand it was picked up from (a Pick
	up prompt's model): it is pulled off it to the hands, and the stand is left
	as a ghost on this screen until the carry ends. A rebuy's snapshot or a
	lifted tower's template is not in the world, and simply appears overhead.
]=]
function DefenceController:CarryModel(template: Model)
	self:_drop(LocalPlayer)

	local stand = if template:IsDescendantOf(workspace) then template else nil

	-- Snapshot the pickup up front, and work from the copy from here on.
	--
	-- The world model is not ours and does not last: upgrading a defence while
	-- it is being carried shrinks that model to 0.001 scale and then destroys
	-- it. Cloning it later -- for the preview, or for what finally gets built --
	-- produced a speck, which read as the placement having silently failed.
	local source = template:Clone()
	stripPickup(source)

	-- Solid, whatever the stand looked like on this screen: it may still be
	-- filling back in from the last carry
	for _, descendant in source:GetDescendants() do
		if descendant:IsA("BasePart") or descendant:IsA("Decal") or descendant:IsA("Texture") then
			descendant.LocalTransparencyModifier = 0
		end
	end

	-- Picked up from a model shown at other than its real size -- the tycoon's
	-- archer tower stands at half -- it is carried, previewed and placed at its
	-- real size. Measured at half, the placement built its part half as tall
	-- and the full-size tower stood half sunk in the ground.
	local displayScale = source:GetAttribute("DisplayScale")
	if type(displayScale) == "number" and displayScale > 0 and displayScale ~= 1 then
		source:ScaleTo(source:GetScale() / displayScale)
	end
	source:SetAttribute("DisplayScale", nil)

	self._source = source

	local model = source:Clone()

	-- Frozen before it is ever in the world. Parenting an unanchored model into
	-- workspace starts simulating it immediately, and the positioning in _carry
	-- runs a moment later -- so the model would be falling while being placed,
	-- and the weld would capture whatever offset physics had reached by then.
	-- That race is why this worked or failed depending on timing.
	--
	-- _carry unanchors everything again once it is positioned and welded.
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
		end
	end

	model.Parent = getCarryFolder()

	self._carried[LocalPlayer] = model
	self:_carry(LocalPlayer, model, stand)

	-- The stand it came off, taken until this carry ends (_drop)
	if stand then
		pickupStands.ghost(stand.Name)
	end

	-- A defence that is bought again once placed keeps a copy of its own to
	-- carry next time: the snapshot goes with this carry, which the placement
	-- ends before the next one is bought
	local rebuyFrom = if AUTO_REBUY[source.Name] then source:Clone() else nil

	-- Snapped preview follows the cursor for as long as this is carried. Built
	-- from the snapshot rather than the carried clone, which is welded to the
	-- head and has already been moved.
	self._stopPreview = placementPreview(source, if rebuyFrom
		then function()
			self:_rebuy(rebuyFrom)
		end
		else nil)

	if self._defenceUI then
		self._defenceUI.setCarrying(true)
	end
end

--[=[
	Buys `template` again and carries it, straight after the last one was
	placed (AUTO_REBUY). Asked of the server exactly as the Pick up prompt asks:
	it charges, and refuses if the player cannot pay or already has their hands
	full -- in which case nothing happens.
]=]
function DefenceController:_rebuy(template: Model)
	-- Set by the placement preview as the click went out, so the hands count as
	-- full in between; answered either way, they no longer do
	local function settled()
		LocalPlayer:SetAttribute("AwaitingRebuy", nil)
	end

	if isLocalPlayerDead() then
		settled()
		return
	end

	--[=[
		Settled by whichever comes first: the server's Defence going on (it
		bought it -- set before it answers), the reply, or REBUY_SETTLE_TIME
		passing. The reply alone cannot be waited on: it does not always arrive,
		and when it went missing the defence was paid for and carried on the
		server while nothing showed over the head here and AwaitingRebuy was
		left set for good, shutting off every placed defence's prompt.

		Carried once, however it settles.
	]=]
	local done = false
	local defenceSet: RBXScriptConnection? = nil

	local function finish(replied: boolean?)
		if done then
			return
		end
		done = true
		if defenceSet then
			defenceSet:Disconnect()
			defenceSet = nil
		end

		local bought = replied == true or LocalPlayer:GetAttribute("Defence") ~= nil
		-- Settled before it is carried: should carrying it throw, AwaitingRebuy
		-- must not be left set for good, hiding every placed defence's Sell
		-- prompt for the rest of the session (the user, 11-17: "i can't sell
		-- anything right now"). Bought, the hands still count as full: the
		-- server set Carry before it answered.
		settled()
		if bought and not isLocalPlayerDead() and not self._carried[LocalPlayer] then
			self:CarryModel(template)
		end
	end

	defenceSet = LocalPlayer:GetAttributeChangedSignal("Defence"):Connect(function()
		if LocalPlayer:GetAttribute("Defence") ~= nil then
			finish()
		end
	end)
	task.delay(REBUY_SETTLE_TIME, function()
		finish()
	end)

	pickupDefence
		:Request(template.Name)
		:andThen(function(success)
			finish(success == true)
		end)
		:catch(function(err)
			warn("Request failed:", err)
			finish()
		end)
end

--[=[
	Builds what another player is carrying over their head, on this client.

	The carrier's own client builds theirs from the exact model they picked up,
	and nothing it makes replicates. Everyone else builds it here, from what the
	server publishes: Defence is the name, DefenceLevel the level -- looked up the
	same way a lifted defence finds its model, so it is the same asset.

	A totem is its tool regrouped into a model. The carrier hides the tool in
	their hand so only the copy overhead shows; it is hidden here too, or every
	other player would see both.
]=]
function DefenceController:_carryForOther(player: Player, name: string)
	self:_drop(player)

	local level = player:GetAttribute("DefenceLevel")
	local template, reason = PlacedDefenceController:GetTemplate(name, if type(level) == "number" then level else 1)
	if not template then
		warn(("DefenceController: cannot show %s carrying '%s' -- %s"):format(player.Name, name, tostring(reason)))
		return
	end

	local model = template:Clone()
	stripPickup(model)

	-- Frozen until _carry has positioned and welded it, as for the local carry
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
		end
	end

	local isTotem = TotemConfig[name] ~= nil
	local character = player.Character
	local root = character and character.PrimaryPart

	-- Squared to the character, the way the carrier's own client holds a totem
	if isTotem and root then
		model:PivotTo(root.CFrame.Rotation + model:GetPivot().Position)
	end

	-- Taken off a stand near them: pulled from it, as on their own screen. Not
	-- one bought again straight after the last went down (AUTO_REBUY), which
	-- only appears over their head there too.
	local stand = nil
	local dropped = self._droppedAt[player]
	if root and not isTotem and not (dropped and os.clock() - dropped < REBUY_WINDOW) then
		stand = pickupStands.find(template.Name, root.Position, STAND_REACH)
	end

	model.Parent = getCarryFolder()
	self._carried[player] = model
	self:_carry(player, model, stand)

	if isTotem and character then
		local tool = character:FindFirstChildWhichIsA("Tool")
		if tool and tool:GetAttribute("IsTotem") then
			local hidden = {}
			for _, descendant in tool:GetDescendants() do
				if descendant:IsA("BasePart") or descendant:IsA("Decal") then
					hidden[descendant] = descendant.Transparency
					descendant.Transparency = 1
				end
			end
			self._hiddenTools[player] = hidden
		end
	end
end

function DefenceController:_drop(player: Player)
	local model = self._carried[player]

	-- Put down where a placement of theirs has just appeared: a copy of it is
	-- thrown there (playThrow) before this one goes
	playThrow.carryEnded(player, model)

	if model then
		model:Destroy()
		self._carried[player] = nil
		self._droppedAt[player] = os.clock()
	end

	-- Another player's totem tool, shown again now it is no longer overhead
	local hidden = self._hiddenTools[player]
	if hidden then
		for part, transparency in hidden do
			if part.Parent then
				part.Transparency = transparency
			end
		end
		self._hiddenTools[player] = nil
	end

	-- The preview, the snapshot and the stand shown as taken belong to the
	-- local carry, so they end with it -- whether that was a drop, a placement,
	-- or dying while holding one
	if player == LocalPlayer then
		pickupStands.unghost()

		if self._stopPreview then
			self._stopPreview()
			self._stopPreview = nil
		end

		if self._source then
			self._source:Destroy()
			self._source = nil
		end
	end
end

-- Whether `player`'s carry is over their head on this screen: a model built
-- for it, still in the world
function DefenceController:IsCarryShown(player: Player): boolean
	local model = self._carried[player]
	return model ~= nil and model.Parent ~= nil
end

--[=[
	What `player` carries on the server, put back over `character`'s head when
	nothing shows it here (the user, 11-16: "on client it shows the hands up
	animation, but i have no defence above head"). Two ways it goes missing:
	the server keeps a carry through a respawn, while the model was welded to
	the old character's head and went with it; and the local player's own
	pickup is built on its reply, which does not always arrive.

	The local carry is rebuilt from the copy kept of what was picked up, so it
	is the same model, or else from its asset, as anyone else's is. A totem is
	carried as its tool, which the server hands out, and is left be.
]=]
function DefenceController:_recarry(player: Player, character: Model?)
	task.spawn(function()
		local name = player:GetAttribute("Defence")
		if type(name) ~= "string" or TotemConfig[name] ~= nil or not character then
			return
		end
		-- Something to hang it from
		if not (character:WaitForChild("Head", 10) and character:WaitForChild("HumanoidRootPart", 10)) then
			return
		end
		if player.Character ~= character or player:GetAttribute("Defence") ~= name then
			return
		end

		if player ~= LocalPlayer then
			self:_carryForOther(player, name)
			return
		end

		local template = if self._source then self._source:Clone() else nil
		if not template then
			local level = player:GetAttribute("DefenceLevel")
			template = PlacedDefenceController:GetTemplate(name, if type(level) == "number" then level else 1)
		end
		if template then
			self:CarryModel(template)
		else
			warn(("DefenceController: cannot show the carried '%s' again -- no asset for it"):format(name))
		end
	end)
end

function DefenceController:onInit() end

function DefenceController:onStart()
	placementPreview.preload()

	do
		-- Dropping what is carried: a defence is sold for its value, a
		-- tesla tower or a totem put down. The Drop button, or the X key.
		local function dropCarried()
			dropDefence
				:Request()
				:andThen(function(success)
					if not success then
						notifyError("You can't drop this right now!")
					end
				end)
				:catch(function(err)
					warn("Request failed:", err)
				end)
		end

		-- The Drop button, among the X key's actions under the world bar
		-- (GameHud): up while carrying. The server clears the attribute; the observer below
		-- is what actually removes the model, so this does not touch the visual
		-- itself.
		local dropButton = GameHud.get().World.addAction("DropDefence", {
			-- red, Drop and Sell alike, like the barrel's Drop
			style = "Red",
			text = "DROP",
			glyph = "g_chevron",
			key = "X",
			onClick = function()
				-- The button is only meant to be reachable while carrying. If it
				-- is clickable without the attribute, the UI is visible when it
				-- should not be -- worth saying, rather than sending a request the
				-- server is bound to refuse.
				local carrying = LocalPlayer:GetAttribute("Defence")
				if not carrying then
					warn("DefenceController: Drop clicked while not carrying -- the Drop button is showing when it should be hidden")
					return
				end

				-- A line of them being dragged out or going down: called off, as
				-- the X key does, and the defence in the hands stays there
				-- (placementPreview) -- the only way to on a touch screen
				if placementPreview.lining() then
					local controls = placementPreview.controls()
					if controls then
						controls.callOff()
					end
					return
				end

				dropCarried()
			end,
		})

		-- No Drop for a carry that cannot be dropped -- a tesla tower lifted
		-- back off the grid has to be placed again, not sold. The server sets
		-- DefenceNoDrop on the player for exactly that carry. Nor while the
		-- tutorial holds it back (DROP_HELD_ATTRIBUTE).
		local carrying = false
		local function refreshDrop()
			dropButton.setVisible(
				carrying
					and not LocalPlayer:GetAttribute("DefenceNoDrop")
					and not LocalPlayer:GetAttribute(DROP_HELD_ATTRIBUTE)
			)
		end
		self._defenceUI = {
			setCarrying = function(value: boolean)
				carrying = value
				refreshDrop()
			end,
		}
		refreshDrop()
		LocalPlayer:GetAttributeChangedSignal("DefenceNoDrop"):Connect(refreshDrop)
		LocalPlayer:GetAttributeChangedSignal(DROP_HELD_ATTRIBUTE):Connect(refreshDrop)

		-- "SELL FOR $30", from what the server says dropping this carry pays. No
		-- value (a tesla tower going back to its stock, a totem) is a plain
		-- DROP. Red either way; the key that does the same is on the button.
		-- Short enough for the button at its full size: whole dollars under a
		-- thousand ($999, not $999.9), then K ($1K, $1.2K), rounded down as the
		-- price always is, so it never promises more than the sale pays.
		local function refreshSellLabel()
			local value = LocalPlayer:GetAttribute("DefenceSellValue")
			if type(value) == "number" then
				dropButton.setText(("SELL FOR $%s"):format(formatDollars(math.floor(value))))
				dropButton.setStyle("Red")
			else
				dropButton.setText("DROP")
				dropButton.setStyle("Red")
			end
		end
		refreshSellLabel()
		LocalPlayer:GetAttributeChangedSignal("DefenceSellValue"):Connect(refreshSellLabel)

		self._uiTrove = Trove.new()

		-- The X key is the Drop button: only while carrying, and never for a
		-- carry the button would not offer -- a tesla tower lifted off the
		-- grid has to be placed again. Not while typing in chat or a text box.
		self._uiTrove:Connect(UserInputService.InputBegan, function(input, processed)
			if processed or input.KeyCode ~= Enum.KeyCode.X then
				return
			end
			-- Nothing from the respawn screen
			if isLocalPlayerDead() then
				return
			end
			if not LocalPlayer:GetAttribute("Defence") or LocalPlayer:GetAttribute("DefenceNoDrop") then
				return
			end
			-- A line of them being dragged out or going down: the key calls
			-- that off instead (placementPreview), and the defence stays
			if placementPreview.lining() then
				return
			end
			-- Held back by the tutorial, with the button (DROP_HELD_ATTRIBUTE)
			if LocalPlayer:GetAttribute(DROP_HELD_ATTRIBUTE) then
				return
			end
			if dropButton.Button.Visible then
				dropButton.Press()
			end
			dropCarried()
		end)
	end

	-- Taking an item out sells the defence overhead, as the Drop button would:
	-- the hands cannot hold both. Not a carry the Drop button would not offer
	-- (a tesla tower lifted off the grid has to be placed again), and not a
	-- totem -- holding the totem's tool is how a totem is carried.
	local function sellOnEquip(character: Model)
		character.ChildAdded:Connect(function(child)
			if not child:IsA("Tool") then
				return
			end
			local carrying = LocalPlayer:GetAttribute("Defence")
			if not carrying or LocalPlayer:GetAttribute("DefenceNoDrop") or TotemConfig[carrying] ~= nil then
				return
			end
			if isLocalPlayerDead() then
				return
			end
			dropDefence
				:Request()
				:andThen(function(success)
					if success == false then
						notifyError("You can't sell what you're carrying right now!")
					end
				end)
				:catch(function(err)
					warn("Request failed:", err)
				end)
		end)
	end
	LocalPlayer.CharacterAdded:Connect(sellOnEquip)
	if LocalPlayer.Character then
		sellOnEquip(LocalPlayer.Character)
	end

	-- Placeble platforms are a placement zone, not scenery: they stay invisible
	-- until there is a grid on them. gridOverlay is what reveals the one being
	-- aimed at, and it restores whatever it found -- which is this.
	Observers.observeTag(PLACEBLE_TAG, function(surface)
		local part, original = nil, nil
		local alive = true

		local function hide(found: BasePart)
			if part or not alive then
				return
			end
			part = found
			original = found.Transparency
			found.Transparency = 1
		end

		if surface:IsA("BasePart") then
			hide(surface)
		elseif surface.PrimaryPart then
			hide(surface.PrimaryPart)
		else
			-- The model can reach this client before its PrimaryPart does -- with
			-- streaming, at the start, it usually does -- so it is waited for
			-- rather than given up on. Only a model that still has none after
			-- that is really missing one.
			task.spawn(function()
				local deadline = os.clock() + PRIMARY_PART_WAIT
				while alive and not surface.PrimaryPart and os.clock() < deadline do
					task.wait(0.1)
				end
				if not alive then
					return
				end
				if surface.PrimaryPart then
					hide(surface.PrimaryPart)
				else
					warn(("DefenceController: Placeble '%s' has no PrimaryPart to hide"):format(surface:GetFullName()))
				end
			end)
		end

		return function()
			alive = false
			if part and part.Parent then
				part.Transparency = original
			end
		end
	end)

	Observers.observePlayer(function(player)
		-- The server sets this to the name of whatever was picked up, or clears
		-- it on drop. Attributes replicate, so every client builds the visual for
		-- every player without any extra networking: the local player's own carry
		-- is built by whatever picked it up (CarryModel, the totem controller),
		-- everyone else's here.
		-- observeAttribute never calls back with nil: clearing the attribute runs
		-- the cleanup this returns instead. So the teardown has to live there --
		-- putting it in the callback body behind an `if not value` check made it
		-- dead code, and dropping did nothing.
		Observers.observeAttribute(player, "Defence", function(value)
			if player ~= LocalPlayer and type(value) == "string" then
				self:_carryForOther(player, value)
			elseif player == LocalPlayer and type(value) == "string" then
				-- Still carried on the server a moment on, and still nothing over
				-- the head here: whatever picked it up never heard back
				task.delay(RECONCILE_WAIT, function()
					if LocalPlayer:GetAttribute("Defence") == value and not self:IsCarryShown(LocalPlayer) then
						self:_recarry(LocalPlayer, LocalPlayer.Character)
					end
				end)
			end

			return function()
				self:_drop(player)

				if player == LocalPlayer and self._defenceUI then
					self._defenceUI.setCarrying(false)
				end
			end
		end)

		-- A respawn with the carry kept: back over the new head
		local respawned = player.CharacterAdded:Connect(function(character)
			self:_recarry(player, character)
		end)

		return function()
			respawned:Disconnect()
			self:_drop(player)
		end
	end)
end

return DefenceController
