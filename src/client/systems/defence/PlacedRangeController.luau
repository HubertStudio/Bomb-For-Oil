--!nonstrict

--[=[
	A placed defence's reach, shown while it is selected (the user, 11-16:
	"when i am selecting an already placed defence i should see the range of
	it"): looked at with the dot and outlined, its prompt up -- its model marked
	LookedAt (PromptHighlightController). The same disc the preview draws while
	placing (defenceRangeRing), on the ground round the defence, out to the
	Range the server stood it with and holed at its DeadRange (a mortar).

	One disc, moved to whichever defence is selected. A defence with no reach
	(a fence, a totem) shows none.
]=]

local Observers = shared("Observers")
local defenceRangeRing = shared("defenceRangeRing")
local PlacedDefenceController = shared("PlacedDefenceController")

-- The tag BarracksService puts on placed defence parts
local PLACED_TAG = "PlacedDefence"

-- Set on the model the look highlight is on (PromptHighlightController)
local LOOKED_AT_ATTRIBUTE = "LookedAt"

-- How long to wait for a placed part's model, in seconds. One whose model
-- asset is missing never gets one, and so is never outlined either.
local MODEL_WAIT = 5

local PlacedRangeController = {
	_ring = nil,
	-- The part whose reach is shown, or nil
	_shown = nil :: BasePart?,
}

-- Shows `part`'s reach, or puts the disc away for nil
function PlacedRangeController:_show(part: BasePart?)
	self._shown = part
	if not part then
		self._ring:place(nil)
		return
	end
	-- On what it stands on: the part fills the defence's volume, resting on its
	-- cell's top face
	local ground = part.CFrame * CFrame.new(0, -part.Size.Y / 2, 0)
	self._ring:place(ground, part:GetAttribute("Range"), part:GetAttribute("DeadRange"))
end

function PlacedRangeController:onInit() end

function PlacedRangeController:onStart()
	self._ring = defenceRangeRing.new("SelectedDefenceRange")

	Observers.observeTag(PLACED_TAG, function(part)
		if not part:IsA("BasePart") then
			return function() end
		end

		local alive = true
		local connections = {}

		local function refresh(model: Model)
			if model:GetAttribute(LOOKED_AT_ATTRIBUTE) == true then
				self:_show(part)
			elseif self._shown == part then
				self:_show(nil)
			end
		end

		-- Its model is built by PlacedDefenceController for the same tag, so it
		-- may come a moment after this
		task.spawn(function()
			local deadline = os.clock() + MODEL_WAIT
			while alive do
				local model = PlacedDefenceController:GetModel(part)
				if model then
					table.insert(
						connections,
						model:GetAttributeChangedSignal(LOOKED_AT_ATTRIBUTE):Connect(function()
							refresh(model)
						end)
					)
					-- Its reach changing while shown is redrawn
					for _, attribute in { "Range", "DeadRange" } do
						table.insert(
							connections,
							part:GetAttributeChangedSignal(attribute):Connect(function()
								if self._shown == part then
									self:_show(part)
								end
							end)
						)
					end
					refresh(model)
					return
				end
				if os.clock() >= deadline then
					return
				end
				task.wait(0.1)
			end
		end)

		return function()
			alive = false
			for _, connection in connections do
				connection:Disconnect()
			end
			if self._shown == part then
				self:_show(nil)
			end
		end
	end)
end

return PlacedRangeController
