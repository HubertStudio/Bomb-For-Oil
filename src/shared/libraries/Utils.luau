-- Module: Utils
-- Date: 2024-12-19
-- Author: DevCrut

local Import = require(game.ReplicatedStorage.Shared.Import)

--------------------------------------------------------------------------------
--// Module Utils //--
--------------------------------------------------------------------------------

local Utils = {}

function Utils:PickFartSound()
	local sounds = {
		"Fart1",
		"Fart2",
		"Fart3",
		"Fart4",
	}

	return sounds[math.random(1, #sounds)]
end

function Utils:PickSplatSound()
	local sounds = {
		"Splat1",
		"Splat2",
		"Splat3",
		"Splat4",
		"Splat5",
		"Splat6",
		"Splat7",
		"Splat8",
	}
	
	return sounds[math.random(1, #sounds)]
end

function Utils:PickShortScreamSound()
	local sounds = {
		"Scream_Short_1",
		"Scream_Short_2"
	}

	return sounds[math.random(1, #sounds)]
end

function Utils:PickLongScreamSound()
	local sounds = {
		"Scream_Long_1",
		"Scream_Long_2",
		"Scream_Long_3",
	}

	return sounds[math.random(1, #sounds)]
end

function Utils:PickConfettiSound()
	local sounds = {
		"Confetti_1",
		"Confetti_2",
		"Confetti_3",
		"Confetti_4",
		"Confetti_5",
	}
	
	return sounds[math.random(1, #sounds)]
end

function Utils:PickCoinsSound()
	local sounds = {
		"Coins_Few_00",
		"Coins_Few_01",
		"Coins_Few_02",
		"Coins_Few_03",
		"Coins_Few_04",
		"Coins_Few_05",
	}

	return sounds[math.random(1, #sounds)]
end

function Utils:PickPopupSound()
	local sounds = {
		"Popup1",
		"Popup2",
		"Popup3",
		"Popup4",
	}
	
	return sounds[math.random(1, #sounds)]
end

function Utils:PickUnpopupSound()
	local sounds = {
		"Unpop1",
	}

	return sounds[math.random(1, #sounds)]
end

function Utils:PickClickSound()
	local sounds = {
		"ButtonClick1",
		"ButtonClick2",
		"ButtonClick3",
	}
	
	return sounds[math.random(1, #sounds)]
end

function Utils:PickImpactSound()
	local sounds = {
		"Impact1",
		"Impact2",
		"Impact3",
	}
	
	return sounds[math.random(1, #sounds)]
end

function Utils:PickGooberIntro()
	local sounds = {
		"GooberIntro1",
		"GooberIntro2",
	}
	
	return sounds[math.random(1, #sounds)]
end

function Utils:PickGooberPress()
	local sounds = {
		"GooberPress1",
		"GooberPress2",
		"GooberPress3",
	}
	
	return sounds[math.random(1, #sounds)]
end

function Utils:PickGooberTalk()
	local sounds = {
		"GooberTalk1",
		"GooberTalk2",
		"GooberTalk3",
	}
	
	return sounds[math.random(1, #sounds)]
end

function Utils:PickGooberThinking()
	local sounds = {
		"GooberThinking1",
		"GooberThinking2",
	}
	
	return sounds[math.random(1, #sounds)]
end

function Utils:PickGooberEurika()
	local sounds = {
		"GooberEurika"
	}
	
	return sounds[math.random(1, #sounds)]
end

function Utils:DiminishingReturns(n: number)
	return 2 - (1 / (2 ^ (n - 1)))
end

function Utils:CapitalizeWords(str: string): string
	return str:gsub("%S+", function(word)
		return word:sub(1, 1):upper() .. word:sub(2):lower()
	end)
end

function Utils:DeepCopy(original, seen)
	seen = seen or {}
	if type(original) ~= "table" then
		return original
	end

	-- Handle cyclic references
	if seen[original] then
		return seen[original]
	end

	local copy = {}
	seen[original] = copy

	for key, value in pairs(original) do
		local newKey = self:DeepCopy(key, seen)
		local newValue = self:DeepCopy(value, seen)
		copy[newKey] = newValue
	end

	return setmetatable(copy, getmetatable(original))
end

function Utils:Lerp(a, b, alpha)
	return a + (b - a) * alpha
end

function Utils:WeldTo(a, b)
	local weld = Instance.new("Weld")
	weld.C0 = a.CFrame:ToObjectSpace(b.CFrame)
	weld.Part0 = a
	weld.Part1 = b
	weld.Parent = b

	return weld
end

function Utils:FormatNumber(num: number)
	local sign = math.sign(num)
	num = math.abs(num)
	
	local result = tostring(num)
	if num >= 1e12 then
		result = string.format("%.2fT", num / 1e12)
	elseif num >= 1e9 then
		result = string.format("%.2fB", num / 1e9)
	elseif num >= 1e6 then
		result = string.format("%.2fM", num / 1e6)
	elseif num >= 1e3 then
		result = string.format("%.2fK", num / 1e3)
	end
	
	if sign == -1 then
		return "-" .. result
	else
		return result
	end
end

function Utils:FormatNumberCommas(n: number): string
	local str = tostring(math.floor(n))

	-- Handle negative numbers
	local isNegative = str:sub(1, 1) == "-"
	if isNegative then
		str = str:sub(2)
	end

	-- Insert commas
	str = str:reverse():gsub("(%d%d%d)", "%1,"):reverse()

	-- Remove leading comma if it exists
	if str:sub(1, 1) == "," then
		str = str:sub(2)
	end

	return isNegative and ("-" .. str) or str
end

function Utils:FormatTimeHHMMSS(seconds: number): string
	seconds = math.max(0, math.floor(seconds))

	local hours = math.floor(seconds / 3600)
	local minutes = math.floor((seconds % 3600) / 60)
	local secs = seconds % 60

	return string.format("%02d:%02d:%02d", hours, minutes, secs)
end

return Utils