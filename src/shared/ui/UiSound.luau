--!nonstrict

--[=[
	The lobby kit's UI sounds, played with the game's own: the lobby has a
	pack of its own (src/ui/Sound.luau), the game keeps every sound in its
	SoundCatalog, picked by ear, and those are the ones heard here.

	  tick     a button hovered        the look-at whoosh (UIHoverSounds.select)
	  leave    a button left           its pair (UIHoverSounds.deselect)
	  press    a button going down     one of the three button clicks
	  switch   a toggle flipped        a button click, pitched by `speed`
	  open     a window opening        MenuOpen
	  close    a window closing        MenuClose
	  denied   not allowed             the error sound (NotificationController)

	Looked up as they play, never at load: the kit is required from systems
	that load before the sound ones have started.
]=]

local UiSound = {}

local CLICK_GAP = 0.03
local MENU_GAP = 0.1

local function soundController()
	return shared("SoundController")
end

function UiSound.play(name: string, speed: number?, button: Instance?)
	if name == "tick" then
		shared("UIHoverSounds").select()
	elseif name == "leave" then
		if button then
			shared("UIHoverSounds").deselect(button)
		end
	elseif name == "press" or name == "switch" then
		soundController():Play(shared("Utils"):PickClickSound(), nil, {
			gap = CLICK_GAP,
			speed = speed,
		})
	elseif name == "open" then
		soundController():Play("MenuOpen", nil, { gap = MENU_GAP })
	elseif name == "close" then
		soundController():Play("MenuClose", nil, { gap = MENU_GAP })
	elseif name == "denied" then
		shared("NotificationController"):playErrorSound()
	end
end

return UiSound
