--!nonstrict

--[=[
	The oil tank's health bar: the defences' own (defenceHealthBar) over the
	tank (the user, 12-03: "take the hp bar that defences have and put it into
	the tank oil also but consider the height difference between levels of
	tank oil"). Left off it until then (the user, 11-21: "the oil tank should
	not have this, only defences").

	Every level's tank is a model of its own (Assets.Tank.<level>.PetrolTank),
	and they stand 16 to 30 studs tall: their tops 15.9, 16.6, 18.9, 25.3 and
	29.4 studs over where they stand, levels 0 to 4 (measured 12-03). So each
	tank built (PetrolController.onTankBuilt) gets a bar of its own, CLEARANCE
	over that model's highest visible part -- measured from the model, not
	kept in a table, so a level added or reshaped later is right too. The bar
	hangs off the tank's Glass and goes with its model.

	As a defence's: hidden, filled from the tank's hitpoints (workspace
	CurrentHP of MaxHP), and up for a moment whenever they drop -- not as they
	regenerate or the tank is rebuilt. But wider, higher over it, and drawn
	over everything, the tank too (the user, 12-03: "make it widther and put
	it a bit higher, i cant see it if i am close to the tank"): up close, the
	tank's own lid and beam stand between the eye and anything just over it.
	And sized in the world, not on the screen (the user, 12-03: "keep the same
	size for the hp bar no matter the distance of the player from it ... or
	the camera distance"): WIDTH_SHARE of its glass across, so nearer it is
	bigger and further off smaller, as the tank is -- and a bigger level's
	tank has a bigger bar.

	  tankHealthBar.attach(model)   a bar over this tank, the last one's taken away
]=]

local defenceHealthBar = shared("defenceHealthBar")

-- Studs between the top of the tank and its bar (a defence's: 1.5)
local CLEARANCE = 3
-- Its shape in design pixels (a defence's: 66 by 10)
local SIZE = Vector2.new(120, 12)
-- How wide it is in the world: this much of its glass's width, studs (8.6
-- across and 0.86 thick over the first tank's 9.59-stud glass)
local WIDTH_SHARE = 0.9

-- The bar over the tank standing now
local current: { bar: any }? = nil
local watching = false

-- The tank's hitpoints, as a share of its most, or nil before the server has
-- said
local function share(): number?
	local hp = tonumber(workspace:GetAttribute("CurrentHP"))
	local most = tonumber(workspace:GetAttribute("MaxHP"))
	if not hp or not most or most <= 0 then
		return nil
	end
	return math.clamp(hp / most, 0, 1)
end

-- How high the model's visible parts reach, in world studs
local function topOf(model: Model): number?
	local top: number? = nil
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Transparency < 1 then
			local frame, size = part.CFrame, part.Size
			local reach = 0.5
				* (
					math.abs(frame.XVector.Y) * size.X
					+ math.abs(frame.YVector.Y) * size.Y
					+ math.abs(frame.ZVector.Y) * size.Z
				)
			local y = frame.Position.Y + reach
			if not top or y > top then
				top = y
			end
		end
	end
	return top
end

-- The tank's hitpoints followed, once, into whichever bar is up
local function watch()
	if watching then
		return
	end
	watching = true
	local last = tonumber(workspace:GetAttribute("CurrentHP"))
	workspace:GetAttributeChangedSignal("CurrentHP"):Connect(function()
		local hp = tonumber(workspace:GetAttribute("CurrentHP"))
		local before = last
		last = hp
		if not current then
			return
		end
		local now = share()
		if now then
			current.bar.set(now)
		end
		-- Only on the way down: a heal or a rebuild is not a hit
		if hp and before and hp < before then
			current.bar.flash()
		end
	end)
	workspace:GetAttributeChangedSignal("MaxHP"):Connect(function()
		local now = share()
		if current and now then
			current.bar.set(now)
		end
	end)
end

local tankHealthBar = {}

function tankHealthBar.attach(model: Model)
	watch()
	if current then
		current.bar.destroy()
		current = nil
	end

	local glass = model:FindFirstChild("Glass", true)
	local top = topOf(model)
	if not (glass and glass:IsA("BasePart") and top) then
		warn("[tankHealthBar] the tank model has no Glass: no health bar over it")
		return
	end

	local bar = defenceHealthBar.new(glass, {
		above = top - glass.Position.Y + CLEARANCE,
		size = SIZE,
		studs = glass.Size.X * WIDTH_SHARE,
		onTop = true,
	})
	bar.set(share() or 1, true)
	local entry = { bar = bar }
	current = entry
	-- Gone with its tank (a level-up's old one spinning away)
	glass.Destroying:Connect(function()
		if current == entry then
			current = nil
		end
		bar.destroy()
	end)
end

-- The bar over the tank gone, before the tank is: the tank falling, its
-- pieces carried down without it (PetrolController:BreakTank)
function tankHealthBar.remove()
	if current then
		current.bar.destroy()
		current = nil
	end
end

return tankHealthBar
