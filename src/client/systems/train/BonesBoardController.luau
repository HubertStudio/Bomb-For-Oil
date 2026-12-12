--!nonstrict

--[=[
	The board over the bones' platform on the last train, tagged BonesSell (the
	user, 12-02: "add some billboard on top of the bones selling platform with
	the price and everything"), in the SELL OIL board's look
	(SellOilPanelController: Merriweather, white, a thick dark outline):

	  SELL BONES
	  Price : $3 per bone         what one pays this player: the train's
	                              price a bone (TrainConfig.bonePrice) with
	                              their class's and the totems' bonus, as
	                              TrainService pays it

	Those two lines and no more (the user, 12-02: "this are just enough
	informations, dont need the other ones" -- the bones held and what they
	would pay are gone).

	Just over the platform, and no bigger than it (the user, 12-02: "it should
	be just above the platform, and not be bigger than the platform" -- the
	first stood 12 studs wide, 3 over it): BOARD_SHARE of the narrower side of
	the floor the sacks stand on (TrainCargoController:BonesFloor -- 7.9 by
	9.3 studs on the last train, 12-02), its bottom MIN_LIFT over that floor --
	or PILE_GAP over the sacks once they are piled there (TrainBoneCargo,
	SACKS_PER_LAYER a layer), rising as the pile does. Out of sight until that
	floor is measured. Only on the train drawn (trainSell.isLive): it comes and
	goes with it. Words alone, in the world: nothing on it takes a click, so
	the platform's Sell Bones prompt is pressed through it.
]=]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Classes = shared("Classes")
local Observers = shared("Observers")
local TrainConfig = shared("TrainConfig")
local UiDraw = shared("UiDraw")
local trainSell = shared("trainSell")

local LocalPlayer = Players.LocalPlayer

local TAG = "BonesSell"

-- The sacks piled on it (TrainCargoController): how many there are, how many
-- make a layer (its 2 rows of 3), and how tall one is when there is no sack
-- to measure (Assets.Bones.BoneSack)
local SACK_COUNT = "TrainBoneCargo"
local SACKS_PER_LAYER = 6
local SACK_HEIGHT = 2.9

-- The board: as wide as this share of the floor's narrower side, as tall as
-- this share of its width; its bottom MIN_LIFT over the floor, PILE_GAP over
-- the top of the sacks
local BOARD_SHARE = 0.85
local BOARD_ASPECT = 0.32
local MIN_LIFT = 0.3
local PILE_GAP = 0.3
local MAX_DISTANCE = 150

-- The SELL OIL board's type and colours (SellOilPanelController)
local FAMILY = "rbxasset://fonts/families/Merriweather.json"
local TITLE_FONT = Font.new(FAMILY, Enum.FontWeight.Heavy)
local BOLD_FONT = Font.new(FAMILY, Enum.FontWeight.Bold)
local WHITE = Color3.fromRGB(255, 255, 255)
local INK = Color3.fromRGB(38, 20, 12)
-- Outlines, as a share of each line's height
local TITLE_OUTLINE, LINE_OUTLINE = 0.09, 0.1

-- Where each line goes, in shares of the board: x, y, w, h
local TITLE = { 0, 0, 1, 0.58 }
local PRICE = { 0, 0.62, 1, 0.38 }

-- How often the price, the size and the height are brought up to date
local REFRESH = 0.25

-- ---------------------------------------------------------------------------- sums

-- The entrepreneur's multiplier if this player is one, 1 otherwise
local function dollarsMultiplier(): number
	if LocalPlayer:GetAttribute("ClassEffect") ~= "Dollars" then
		return 1
	end
	local class = Classes[LocalPlayer:GetAttribute("Class")]
	local multiplier = class and class.Multiplicator
	return if type(multiplier) == "number" and multiplier > 0 then multiplier else 1
end

-- What a bone pays this player now: the price with the class's and every
-- placed totem's bonus, to the cent as TrainService:SellBones pays
local function perBone(): number
	local totems = workspace:GetAttribute("TotemDollars")
	local totemMultiplier = if type(totems) == "number" then 1 + totems / 100 else 1
	return math.floor(TrainConfig.bonePrice * dollarsMultiplier() * totemMultiplier * 100) / 100
end

-- ---------------------------------------------------------------------------- words

-- "$3", "$3.60"
local function money(amount: number): string
	local cents = math.floor(amount * 100 + 0.5)
	local whole, part = cents // 100, cents % 100
	if part == 0 then
		return UiDraw.Currency .. UiDraw.commas(whole)
	end
	return ("%s%s.%02d"):format(UiDraw.Currency, UiDraw.commas(whole), part)
end

local function rect(spec): (UDim2, UDim2)
	return UDim2.fromScale(spec[1], spec[2]), UDim2.fromScale(spec[3], spec[4])
end

-- A line of words scaled to its box, white with a dark outline that keeps
-- `share` of its height however near or far the board is
local function words(parent: Instance, name: string, spec, font: Font, share: number): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Position, label.Size = rect(spec)
	label.FontFace = font
	label.TextColor3 = WHITE
	label.TextScaled = true
	label.Text = ""
	label.Parent = parent
	local stroke = Instance.new("UIStroke")
	stroke.Color = INK
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Parent = label
	local function fit()
		stroke.Thickness = math.clamp(label.AbsoluteSize.Y * share, 1, 14)
	end
	label:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	return label
end

-- How tall a sack of bones stands (Assets.Bones.BoneSack)
local function sackHeight(): number
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local bones = assets and assets:FindFirstChild("Bones")
	local sack = bones and bones:FindFirstChild("BoneSack")
	if sack and sack:IsA("Model") then
		return sack:GetExtentsSize().Y
	elseif sack and sack:IsA("BasePart") then
		return sack.Size.Y
	end
	return SACK_HEIGHT
end

-- ---------------------------------------------------------------------------- the board

local BonesBoardController = {}

-- The board over the bones' platform on the train drawn, kept up to date
-- while it is there
function BonesBoardController:_build(): () -> ()
	-- Where it hangs: on the train's root, over the floor's middle, moved
	-- there as the pile grows -- and carried along with the train between
	local anchor = Instance.new("Attachment")
	anchor.Name = "BonesBoardAnchor"

	local board = Instance.new("BillboardGui")
	board.Name = "BonesBoard"
	board.Adornee = anchor
	board.Active = false
	board.LightInfluence = 0
	board.MaxDistance = MAX_DISTANCE
	board.Enabled = false
	board.Parent = anchor

	local title = words(board, "Title", TITLE, TITLE_FONT, TITLE_OUTLINE)
	title.Text = "SELL BONES"
	local price = words(board, "Price", PRICE, BOLD_FONT, LINE_OUTLINE)

	local tall = sackHeight()
	local alive = true
	local function refresh()
		price.Text = ("Price : %s per bone"):format(money(perBone()))

		-- The floor the sacks stand on (looked up here, not at load:
		-- TrainCargoController needs trainSell as this does)
		local cargo = shared("TrainCargoController")
		if type(cargo.BonesFloor) ~= "function" then
			board.Enabled = false
			return
		end
		local frame, size, root = cargo:BonesFloor()
		if not (frame and size and root) then
			board.Enabled = false
			return
		end
		if anchor.Parent ~= root then
			anchor.Parent = root
		end
		local width = math.min(size.X, size.Y) * BOARD_SHARE
		local height = width * BOARD_ASPECT
		board.Size = UDim2.fromScale(width, height)

		-- Just over the floor, or over the pile however high it has grown
		local sacks = math.max(0, tonumber(workspace:GetAttribute(SACK_COUNT)) or 0)
		local pile = math.ceil(sacks / SACKS_PER_LAYER) * tall
		local lift = if pile > 0 then pile + PILE_GAP else MIN_LIFT
		anchor.WorldPosition = frame.Position + Vector3.yAxis * (lift + height / 2)
		board.Enabled = true
	end
	refresh()
	task.spawn(function()
		while alive do
			task.wait(REFRESH)
			if alive then
				refresh()
			end
		end
	end)

	return function()
		alive = false
		anchor:Destroy()
	end
end

function BonesBoardController:onStart()
	Observers.observeTag(TAG, function(platform: Instance)
		if not trainSell.isLive(platform) then
			return nil
		end
		return self:_build()
	end, { workspace })
end

return BonesBoardController
