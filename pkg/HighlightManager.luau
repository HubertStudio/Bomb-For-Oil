local RunService = game:GetService("RunService")
local Profiler = shared("Profiler")
local Players = game:GetService("Players")

local HighlightManager = {}
HighlightManager.__index = HighlightManager

export type Config = {
	Object: Instance,
	MaxDistance: number?,
	MinDistance: number?,
	FillColor: Color3?,
	OutlineColor: Color3?,
	DepthMode: Enum.HighlightDepthMode?,

	FlashStartDistance: number?,
	FlashSpeed: number?,
	FlashStrength: number?,
}

function HighlightManager.new(config: Config)
	config = config or {}

	local self = setmetatable({}, HighlightManager)

	self.Object = config.Object
	self.MinDistance = config.MinDistance or 5
	self.MaxDistance = config.MaxDistance or 30
	self.FillColor = config.FillColor or Color3.fromRGB(255, 255, 0)
	self.OutlineColor = config.OutlineColor or Color3.fromRGB(255, 255, 255)
	self.DepthMode = config.DepthMode or Enum.HighlightDepthMode.Occluded

	-- clamp instead of asserting, so bad config can never crash construction
	if self.MaxDistance <= self.MinDistance then
		self.MaxDistance = self.MinDistance + 1
	end

	self.FlashStartDistance = config.FlashStartDistance or (self.MaxDistance * 0.6)
	self.FlashSpeed = config.FlashSpeed or 1.5
	self.FlashStrength = config.FlashStrength or 0.6

	self.Highlight = nil
	self.Connection = nil
	self.Enabled = false
	self._time = 0
	self._destroyed = false

	self:_makeHighlight(true)

	return self
end

--- The Highlight itself, made under the local player's PlayerGui -- and made again by `_update`
--- whenever it has been taken away. A respawn clears PlayerGui of everything but the screens
--- kept on spawning, and the outline went with it for good: in the Cutscene place, whose switch
--- to the tutorial gives everyone a new character, nothing looked at in the tutorial was
--- outlined (the user, 12-08: "the highlight on the highlight/proximity doesnt work"). The one
--- taken away hands on how it was drawn.
---
--- Making it is wrapped: WaitForChild / Instance.new can throw (no LocalPlayer on server,
--- PlayerGui missing, etc.) and we never want construction to error. Only construction waits
--- for PlayerGui; made again from `_update`, it never yields.
function HighlightManager:_makeHighlight(canWait: boolean?, previous: Highlight?)
	pcall(function()
		local localPlayer = Players.LocalPlayer
		if not localPlayer then
			return
		end

		local playerGui = localPlayer:FindFirstChildOfClass("PlayerGui")
		if not playerGui and canWait then
			playerGui = localPlayer:WaitForChild("PlayerGui", 10)
		end
		if not playerGui then
			return
		end

		local highlight = Instance.new("Highlight")
		highlight.Name = "ProximityHighlight"
		highlight.FillColor = self.FillColor
		highlight.OutlineColor = self.OutlineColor
		highlight.FillTransparency = 1
		highlight.OutlineTransparency = 1
		highlight.DepthMode = self.DepthMode
		if previous then
			-- whatever was set on it since (PromptHighlightController draws some through walls)
			pcall(function()
				highlight.FillColor = previous.FillColor
				highlight.OutlineColor = previous.OutlineColor
				highlight.DepthMode = previous.DepthMode
			end)
		end
		highlight.Adornee = self.Object
		highlight.Parent = playerGui

		self.Highlight = highlight
		if previous then
			pcall(function()
				previous:Destroy()
			end)
		end
	end)
end

-- Safe property setter: never throws even if Highlight is gone/destroyed.
function HighlightManager:_set(prop: string, value: any)
	local highlight = self.Highlight
	if not highlight then
		return
	end
	pcall(function()
		highlight[prop] = value
	end)
end

function HighlightManager:_getObjectPosition(): Vector3?
	local object = self.Object
	if not object then
		return nil
	end

	-- Destroyed/unparented instances read Parent as nil; this is safe.
	local ok, parent = pcall(function()
		return object.Parent
	end)
	if not ok or not parent then
		return nil
	end

	local okPos, pos = pcall(function()
		if object:IsA("BasePart") then
			return object.Position
		elseif object:IsA("Model") then
			local primary = object.PrimaryPart
			if primary then
				return primary.Position
			end
			return object:GetPivot().Position
		end
		return nil
	end)

	if okPos then
		return pos
	end
	return nil
end

function HighlightManager:_getCharacterPosition(): Vector3?
	local ok, pos = pcall(function()
		local localPlayer = Players.LocalPlayer
		if not localPlayer then
			return nil
		end
		local character = localPlayer.Character
		if not character then
			return nil
		end
		local hrp = character:FindFirstChild("HumanoidRootPart")
		if not hrp or not hrp:IsA("BasePart") then
			return nil
		end
		return hrp.Position
	end)

	if ok then
		return pos
	end
	return nil
end

--- Distance from `from` to the object's SURFACE, not its centre.
---
--- A farm plot is tens of studs across, so centre distance reports "far away" while you are
--- standing on top of it — and on a large adornee that alone is enough to flatten the whole
--- fade into a narrow band. Clamping the point into the object's own box and measuring from
--- there makes the fade track how far you are from the THING, which is what proximity means.
---
--- Falls back to plain centre distance for anything without a box.
function HighlightManager:_surfaceDistance(from: Vector3): number?
	local object = self.Object
	if not object then
		return nil
	end

	local ok, distance = pcall(function()
		local cframe: CFrame, size: Vector3
		if object:IsA("BasePart") then
			cframe, size = object.CFrame, object.Size
		elseif object:IsA("Model") then
			cframe, size = object:GetBoundingBox()
		else
			return nil
		end

		-- Distance from a point to an axis-aligned box, done in the box's own space so a
		-- rotated adornee measures correctly. Zero on every axis the point is inside.
		local local_ = cframe:PointToObjectSpace(from)
		local half = size / 2
		local outside = Vector3.new(
			math.max(math.abs(local_.X) - half.X, 0),
			math.max(math.abs(local_.Y) - half.Y, 0),
			math.max(math.abs(local_.Z) - half.Z, 0)
		)
		return outside.Magnitude
	end)

	if ok and distance then
		return distance
	end

	local centre = self:_getObjectPosition()
	return centre and (from - centre).Magnitude or nil
end

function HighlightManager:_calculateBaseAlpha(distance: number): number
	if distance <= self.MinDistance then
		return 1
	elseif distance >= self.MaxDistance then
		return 0
	end

	local t = (distance - self.MinDistance) / (self.MaxDistance - self.MinDistance)
	return 1 - t
end

--- How much the pulse DIMS the highlight this frame: 0 (untouched) up to FlashStrength.
---
--- Dimming rather than brightening is the whole point. This used to be ADDED to the distance
--- alpha, and because it also grows with distance it cancelled the fade almost exactly — a far
--- object pulsed back up to roughly the brightness of a near one, so nothing appeared to change
--- with distance at all. As a multiplier it can only ever subtract, which keeps the brightness
--- envelope strictly falling as you walk away while still drawing the eye.
function HighlightManager:_calculateFlash(distance: number): number
	if distance < self.FlashStartDistance then
		return 0
	end

	local denom = self.MaxDistance - self.FlashStartDistance
	if denom <= 0 then
		return 0
	end

	local pulse = (math.cos(self._time * self.FlashSpeed * math.pi * 2) + 1) * 0.5 -- 0..1
	local farT = math.clamp((distance - self.FlashStartDistance) / denom, 0, 1)

	return (1 - pulse) * self.FlashStrength * farT
end

function HighlightManager:_update(dt: number)
	if self._destroyed then
		return
	end

	-- taken away from under it (a respawn's clear-out of PlayerGui): made again (_makeHighlight)
	local current = self.Highlight
	if not current or not current.Parent then
		self:_makeHighlight(false, current)
		if not self.Highlight or self.Highlight == current then
			return
		end
	end

	self._time += (dt or 0)

	-- adornee destroyed or unparented: clear and bail
	local object = self.Object
	if object then
		local ok, parent = pcall(function()
			return object.Parent
		end)
		if not ok or not parent then
			self:_set("Adornee", nil)
			self:_set("Enabled", false)
			return
		end
	end

	local objectPos = self:_getObjectPosition()
	local characterPos = self:_getCharacterPosition()

	if not objectPos or not characterPos then
		self:_set("FillTransparency", 1)
		self:_set("OutlineTransparency", 1)
		self:_set("Enabled", false)
		return
	end

	local distance = self:_surfaceDistance(characterPos) or (characterPos - objectPos).Magnitude
	local baseAlpha = self:_calculateBaseAlpha(distance)
	local dim = self:_calculateFlash(distance)
	-- Multiplied, not added: the pulse rides INSIDE the distance envelope, so it can shimmer
	-- but can never make a distant highlight as bright as a close one.
	local finalAlpha = math.clamp(baseAlpha * (1 - dim), 0, 1)

	self:_set("Enabled", finalAlpha > 0.001)
	self:_set("FillTransparency", 1 - (finalAlpha * 0.75))
	self:_set("OutlineTransparency", 1 - finalAlpha)
end

function HighlightManager:Start()
	if self._destroyed or self.Enabled then
		return
	end

	self._time = 0
	self.Enabled = true

	-- final safety net: even if _update somehow throws, it can never
	-- bubble out of the Heartbeat callback.
	self.Connection = RunService.Heartbeat:Connect(Profiler.wrap("HighlightManager", function(dt)
		local ok, err = pcall(function()
			self:_update(dt)
		end)
		if not ok then
			warn("[HighlightManager] _update error:", err)
		end
	end))
end

function HighlightManager:SetObject(object: Instance?)
	if self._destroyed then
		return
	end

	self.Object = object
	self:_set("Adornee", object)
	self:_set("Enabled", object ~= nil)
end

function HighlightManager:Stop()
	if not self.Enabled then
		return
	end

	self.Enabled = false

	if self.Connection then
		pcall(function()
			self.Connection:Disconnect()
		end)
		self.Connection = nil
	end

	self:_set("FillTransparency", 1)
	self:_set("OutlineTransparency", 1)
	self:_set("Enabled", false)
end

function HighlightManager:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true

	self:Stop()

	if self.Highlight then
		pcall(function()
			self.Highlight:Destroy()
		end)
		self.Highlight = nil
	end

	self.Object = nil
end

return HighlightManager