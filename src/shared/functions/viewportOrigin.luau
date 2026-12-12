--!nonstrict

--[=[
	Where the top left of the camera's view is on `screen`, in that screen's
	own pixels: what to take off a point in the view's pixels --
	Camera:WorldToViewportPoint, UserInputService:GetMouseLocation -- to draw
	there on the screen, round what it is in the world.

	The two are not the same everywhere. On a computer a screen laid over the
	whole window (ScreenInsets None) starts where the view does; on a phone
	with a notch it need not, and what was drawn at the view's pixels landed
	a notch's width beside what it was round (the user, 11-17: the tutorial's
	square off its grid square). So it is read off the camera rather than
	assumed: one point as the view has it and as GUI positions have it
	(WorldToScreenPoint, "in the same terms as GUI positions"), and where the
	screen stands among those (AbsolutePosition).

	  viewportOrigin(screen) -> Vector2
	  -- drawn at: viewPoint - viewportOrigin(screen)
]=]

return function(screen: GuiBase2d): Vector2
	local camera = workspace.CurrentCamera
	if not camera then
		return Vector2.zero
	end
	-- Any point in front of the camera: the two differ by the same everywhere
	local probe = camera.CFrame * Vector3.new(0, 0, -10)
	local view = camera:WorldToViewportPoint(probe)
	local gui = camera:WorldToScreenPoint(probe)
	return Vector2.new(view.X - gui.X, view.Y - gui.Y) + screen.AbsolutePosition
end
