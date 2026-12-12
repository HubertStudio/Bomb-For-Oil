--!nonstrict

--[=[
	Brings the lobby's standing NPCs to life: every model tagged AnimNPC idles
	(NpcIdle, on a loop), and a shop's NPC turns to whoever walks up to it:

	  prompt shown    NpcIdleRotate once, then NpcRotate on a loop
	  prompt hidden   NpcRotateIdle once, then NpcIdle on a loop again

	Each one-off blends into its loop just before it ends, rather than the loop
	starting from a standstill after it. Changed mind halfway -- the player
	leaving while it is still turning -- it turns back from where it is.

	The shop's controller says when its prompt shows and hides
	(ShopPromptShown / ShopPromptHidden). Which shop an NPC answers to, and
	which four animations it plays, go by its tag (NPCS).

	Played on each client, so it costs the server nothing; every player sees
	their own copy of it. Picked up as the models stream in, and let go of as
	they stream out or are removed.
]=]

local ReplicatedStorage = shared("ReplicatedStorage")
local Observers = shared("Observers")
local Meteor = shared("Meteor")
local RunService = shared("RunService")

-- Every kind of NPC, by its tag: the shop whose prompt it answers to, and its
-- animations in Assets.Anims -- the two loops, and the one-off that leads into
-- each. (Both play the same four for now.)
local NPCS = {
	AnimNPC = {
		shop = "Guns",
		idle = "NpcIdle",
		rotate = "NpcRotate",
		toRotate = "NpcIdleRotate",
		toIdle = "NpcRotateIdle",
	},
	NpcAnim1 = {
		shop = "Bombs",
		idle = "NpcIdle",
		rotate = "NpcRotate",
		toRotate = "NpcIdleRotate",
		toIdle = "NpcRotateIdle",
		-- The bomb in its hand, by the name of its part, turning round and
		-- round on its own upright axis
		spin = "Handle",
	},
	-- The CLASSES stand's Noob: the same as the Bombs NPC, bomb in hand
	ClassesNPC = {
		shop = "Classes",
		idle = "NpcIdle",
		rotate = "NpcRotate",
		toRotate = "NpcIdleRotate",
		toIdle = "NpcRotateIdle",
		spin = "Handle",
	},
}

-- How fast a held bomb (`spin`) turns, in degrees a second
local SPIN_SPEED = 270
-- How quickly it gets up to that speed and back down to a standstill: the
-- share of the way it covers a second, eased
local SPIN_EASE = 4

-- Seconds to wait for what a tagged model needs to animate -- its Humanoid
-- (or AnimationController), and its idle -- before giving up on it
local WAIT = 10

-- Seconds every change blends over
local FADE = 0.2

local AnimNpcController = {
	-- [model] = its tracks by animation name, and which state it is headed for
	_npcs = {},
}

-- The Animator that moves `model`'s joints: in its Humanoid, or in an
-- AnimationController for a model without one. Made here when the model ships
-- with neither an Animator nor a server to make one for it.
local function animatorOf(model: Model): Animator?
	local driver = model:FindFirstChildOfClass("Humanoid") or model:FindFirstChildOfClass("AnimationController")
	if not driver then
		driver = model:WaitForChild("Humanoid", WAIT)
	end
	if not driver then
		return nil
	end

	local animator = driver:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = driver
	end
	return animator
end

--[=[
	Sets `held` -- the bomb in an NPC's Right Arm, a part or a model of parts --
	turning about its own upright axis through its middle, on this client.

	Every weld touching its pieces -- to the arm, or to each other, however
	the bomb was put together -- is switched off here. In their place its
	pieces are welded to one of them as they sit, and that one to the arm by a
	Weld centred on the bomb's middle, which is what turns.

	Still until told to turn (`set(true)`), and eased up to speed and back down
	to a standstill, where it stays at whatever angle it reached.

	Returns `set`, to have it turn or not, and `stop`, which puts back what
	held it.
]=]
type Spinner = { set: (boolean) -> (), stop: () -> () }
local NO_SPINNER: Spinner = { set = function() end, stop = function() end }

local function spinHeld(model: Model, held: Instance, arm: BasePart?): Spinner
	-- The bomb's own parts
	local pieces = {}
	if held:IsA("BasePart") then
		table.insert(pieces, held)
	end
	for _, piece in held:GetDescendants() do
		if piece:IsA("BasePart") then
			table.insert(pieces, piece)
		end
	end
	local isPiece = {}
	for _, piece in pieces do
		isPiece[piece] = true
	end
	if #pieces == 0 then
		warn(("[AnimNPC] %s in %s has no parts to spin"):format(held.Name, model.Name))
		return NO_SPINNER
	end

	-- The body part it is held to: the arm carrying it, or any of the NPC's own
	-- parts -- not another piece of the bomb
	local function isBody(other: Instance?): boolean
		return other ~= nil and not isPiece[other] and (other == arm or other.Parent == model)
	end

	-- Every weld on its pieces, and the body part it is held to
	local originals = {}
	local holdPiece, body = nil, nil
	for _, holder in model:GetDescendants() do
		if (holder:IsA("WeldConstraint") or holder:IsA("JointInstance")) and holder.Enabled then
			local a, b = holder.Part0, holder.Part1
			if isPiece[a] or isPiece[b] then
				table.insert(originals, holder)
				if not body and isPiece[a] and isBody(b) then
					holdPiece, body = a, b
				elseif not body and isPiece[b] and isBody(a) then
					holdPiece, body = b, a
				end
			end
		end
	end
	-- Held to nothing, only placed inside the arm: held to it where it is
	if not body then
		holdPiece, body = pieces[1], arm or (if held.Parent and held.Parent:IsA("BasePart") then held.Parent else nil)
	end
	if not (holdPiece and body) then
		warn(("[AnimNPC] nothing holds %s to %s's Right Arm: it cannot be spun"):format(held.Name, model.Name))
		return NO_SPINNER
	end

	-- Anchored pieces stay put whatever holds them
	for _, piece in pieces do
		piece.Anchored = false
	end

	-- The middle it turns about, upright as the bomb stands
	local middle
	if held:IsA("Model") then
		middle = CFrame.new((held:GetBoundingBox()).Position) * held:GetPivot().Rotation
	else
		middle = (held :: BasePart).CFrame
	end

	-- Its own welds off; its pieces held to one another as they sit, and the
	-- whole to the arm through the one that turns
	for _, holder in originals do
		holder.Enabled = false
	end
	local made = {}
	for _, piece in pieces do
		if piece ~= holdPiece then
			local together = Instance.new("Weld")
			together.Name = "SpinPieceWeld"
			together.Part0 = holdPiece
			together.Part1 = piece
			together.C0 = holdPiece.CFrame:Inverse() * piece.CFrame
			together.Parent = piece
			table.insert(made, together)
		end
	end
	local weld = Instance.new("Weld")
	weld.Name = "SpinWeld"
	weld.Part0 = body
	weld.Part1 = holdPiece
	weld.C0 = body.CFrame:Inverse() * middle
	weld.C1 = holdPiece.CFrame:Inverse() * middle
	weld.Parent = holdPiece
	table.insert(made, weld)

	local base = weld.C0
	local angle = 0
	-- Degrees a second right now, and what it is easing toward
	local speed, target = 0, 0
	local connection = RunService.RenderStepped:Connect(function(dt)
		speed += (target - speed) * math.min(dt * SPIN_EASE, 1)
		if target == 0 and speed < 0.5 then
			speed = 0
		end
		if speed == 0 then
			return
		end
		angle = (angle + math.rad(speed) * dt) % (math.pi * 2)
		weld.C0 = base * CFrame.Angles(0, angle, 0)
	end)

	return {
		set = function(on: boolean)
			target = if on then SPIN_SPEED else 0
		end,
		stop = function()
			connection:Disconnect()
			for _, joint in made do
				joint:Destroy()
			end
			for _, holder in originals do
				if holder.Parent then
					holder.Enabled = true
				end
			end
		end,
	}
end

-- The first of `names` anywhere inside `root`, waited for up to WAIT seconds:
-- with streaming, a model's parts reach the client a few at a time, and the
-- one wanted can come after the model itself was seen
local function waitForDescendant(root: Instance, names: { string }): Instance?
	local function find(): Instance?
		for _, name in names do
			local found = root:FindFirstChild(name, true)
			if found then
				return found
			end
		end
		return nil
	end

	local found = find()
	local deadline = os.clock() + WAIT
	while not found and root.Parent and os.clock() < deadline do
		task.wait(0.25)
		found = find()
	end
	return found
end

-- The NPCs that answer to `shop`'s prompt
function AnimNpcController:_npcsFor(shop: string): { Model }
	local found = {}
	for model, npc in self._npcs do
		if npc.kind.shop == shop then
			table.insert(found, model)
		end
	end
	return found
end

--[=[
	Takes `model` to its `loopKey` loop ("idle" or "rotate") by way of its
	`leadKey` one-off into it: whatever it is playing blends out, the one-off
	plays once, and the loop blends in as the one-off ends. Without the
	one-off, straight into the loop.
]=]
function AnimNpcController:_goTo(model: Model, leadKey: string, loopKey: string)
	local npc = self._npcs[model]
	if not npc then
		return
	end
	local lead, loop = npc.kind[leadKey], npc.kind[loopKey]
	if npc.headed == loop then
		return
	end
	npc.headed = loop
	-- Every change takes over from the last: a turn still under way when the
	-- player leaves does not go on to start its loop afterwards
	npc.change += 1
	local change = npc.change

	-- The held bomb turns from the moment the NPC starts turning to the player
	-- (NpcIdleRotate) and all through NpcRotate, winding down as soon as it
	-- turns back
	if npc.spinner then
		npc.spinner.set(loopKey == "rotate")
	end
	local function startLoop(track: AnimationTrack?)
		if track then
			track:Play(FADE)
		end
	end

	local tracks = npc.tracks
	local leadTrack, loopTrack = tracks[lead], tracks[loop]
	for name, track in tracks do
		if name ~= lead and track.IsPlaying then
			track:Stop(FADE)
		end
	end

	if not leadTrack then
		startLoop(loopTrack)
		return
	end

	leadTrack:Play(FADE)
	task.spawn(function()
		-- Until it is a fade away from its end -- or stopped, or overtaken
		while leadTrack.Length <= 0 and npc.change == change and leadTrack.IsPlaying do
			task.wait()
		end
		while npc.change == change and leadTrack.IsPlaying and leadTrack.TimePosition < leadTrack.Length - FADE do
			task.wait()
		end
		if npc.change ~= change or self._npcs[model] ~= npc then
			return
		end
		startLoop(loopTrack)
		leadTrack:Stop(FADE)
	end)
end

function AnimNpcController:onInit() end

function AnimNpcController:onStart()
	local anims = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Anims")

	for tag, kind in NPCS do
		Observers.observeTag(tag, function(model)
			local tracks = {}
			local stopped = false
			local stopSpin = nil

			task.spawn(function()
				if not anims:WaitForChild(kind.idle, WAIT) then
					warn(("[%s] no Assets.Anims.%s to play on %s"):format(tag, kind.idle, model:GetFullName()))
					return
				end

				local animator = animatorOf(model)
				if not animator then
					warn(("[%s] %s has no Humanoid or AnimationController to animate"):format(tag, model:GetFullName()))
					return
				end
				if stopped then
					return
				end

				-- All four, all above anything a default Animate script might
				-- play. Only the idle is needed: an NPC without the rest just goes
				-- on idling.
				for _, name in { kind.idle, kind.rotate, kind.toRotate, kind.toIdle } do
					local animation = anims:FindFirstChild(name)
					if animation and animation:IsA("Animation") then
						local track = animator:LoadAnimation(animation)
						track.Looped = name == kind.idle or name == kind.rotate
						track.Priority = Enum.AnimationPriority.Action
						tracks[name] = track
					elseif name ~= kind.idle then
						warn(("[%s] no Assets.Anims.%s: %s skips that part"):format(tag, name, model:GetFullName()))
					end
				end

				-- Idling to begin with, from a random point, so NPCs side by side
				-- do not breathe in step with one another
				local idle = tracks[kind.idle]
				idle:Play()
				idle.TimePosition = math.random() * math.max(idle.Length, 0)

				self._npcs[model] = { kind = kind, tracks = tracks, headed = kind.idle, change = 0 }

				-- The bomb in its hand, turning. Looked for in its Right Arm first:
				-- an accessory's part is called Handle too, and a hat came first.
				if kind.spin then
					local arm = waitForDescendant(model, { "Right Arm", "RightHand" })
					local held = if arm then waitForDescendant(arm, { kind.spin }) else nil
					held = held or model:FindFirstChild(kind.spin, true)
					if stopped then
						return
					end
					if held and (held:IsA("BasePart") or held:IsA("Model")) then
						local spinner = spinHeld(model, held, if arm and arm:IsA("BasePart") then arm else nil)
						stopSpin = spinner.stop
						local npc = self._npcs[model]
						if npc then
							npc.spinner = spinner
							-- Already turning to the player by the time the bomb arrived
							if npc.headed == kind.rotate then
								spinner.set(true)
							end
						end
					else
						-- What is there instead, so the right name can be seen
						local inside = {}
						for _, child in (arm or model):GetChildren() do
							table.insert(inside, ("%s (%s)"):format(child.Name, child.ClassName))
						end
						warn(("[%s] no %s in %s to spin; %s holds: %s"):format(
							tag, kind.spin, model:GetFullName(), if arm then arm.Name else "the model",
							if #inside > 0 then table.concat(inside, ", ") else "nothing"))
					end
				end
			end)

			return function()
				stopped = true
				self._npcs[model] = nil
				if stopSpin then
					stopSpin()
				end
				for _, track in tracks do
					track:Stop()
					track:Destroy()
				end
			end
		end)
	end

	-- A shop's prompt has shown: its NPC turns to whoever walked up
	Meteor:Subscribe("ShopPromptShown", function(shop: string)
		for _, model in self:_npcsFor(shop) do
			self:_goTo(model, "toRotate", "rotate")
		end
	end)

	-- And hidden again, the player gone: back to idling
	Meteor:Subscribe("ShopPromptHidden", function(shop: string)
		for _, model in self:_npcsFor(shop) do
			self:_goTo(model, "toIdle", "idle")
		end
	end)
end

return AnimNpcController
