--!nonstrict

--[=[
	Marks a tree button as bought.

	Pulled out of each upgrade function because it runs inside a promise's
	andThen, where a wrong instance path does not throw where you can see it: it
	rejects the promise instead, and the catch reports it as "Request failed" --
	so an upgrade that was paid for and applied on the server looks, on screen,
	exactly like one that never happened.

	Here the path is checked rather than assumed. If the button is not shaped the
	way this expects, the Owned attribute is still set and the reason is named,
	instead of the purchase silently disappearing.
]=]

local OWNED_COLOR = Color3.new(0.113725, 1, 0.015686)

return function(element, label: string): boolean
	local instance = element and element._button and element._button._instance

	if not instance then
		warn(("[%s] bought, but the tree element has no _button._instance to mark")
			:format(label))
		return false
	end

	-- Marked first, so the record of the purchase survives a button that is not
	-- built the way the colouring below needs
	instance:SetAttribute("Owned", true)

	local backdrop = instance:FindFirstChild("BackdropFrame")
	local icon = backdrop and backdrop:FindFirstChild("BackdropIcon")

	if not icon then
		warn(("[%s] bought, but the button has no BackdropFrame.BackdropIcon -- it is %s")
			:format(label, backdrop and "missing the icon" or "missing BackdropFrame"))
		return false
	end

	--icon.ImageColor3 = OWNED_COLOR

	return true
end
