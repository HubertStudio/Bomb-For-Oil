--!nonstrict

--[=[
	Whether `gui` is on screen: it and everything it sits in shown, all the way
	up to the PlayerGui -- a menu found by its UI tag, say, which its screen
	shows and hides by itself or by any of its frames above it.
]=]
return function(gui: Instance): boolean
	local node = gui
	while node and not node:IsA("PlayerGui") do
		if node:IsA("GuiObject") and not node.Visible then
			return false
		end
		if node:IsA("LayerCollector") and not node.Enabled then
			return false
		end
		node = node.Parent
	end
	return node ~= nil
end
