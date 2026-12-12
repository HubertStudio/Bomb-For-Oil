--[[
	Aether.Input  (client-only)  — device-agnostic action input

	Bind semantic actions, not devices. Touch / mouse / keyboard / gamepad all feed
	the same actions, plus a unified movement vector and reactive device detection.
	Access with shared("Input"). This is a logic layer: it wires the on-screen
	controls you build (bindButton/bindThumbstick) but never creates or styles UI.

	  Input.define({ Jump = { keyboard = Enum.KeyCode.Space, gamepad = Enum.KeyCode.ButtonA }, ... })
	  Input:onPressed(action, fn) / Input:onReleased(action, fn)   -> disconnect
	  Input:observe(action, fn)          -- fn(isDown) on change; returns disconnect
	  Input:isDown(action)               -> boolean
	  Input:getMovement()                -> Vector2 (WASD / thumbstick / touch joystick)
	  Input:observeMovement(fn)          -- fn(dir) on change; returns disconnect
	  Input:getDevice()                  -> "touch" | "gamepad" | "keyboard"
	  Input:isTouch()
	  Input:observeDevice(fn)            -- fn(device) on change; returns disconnect
	  Input:bindButton(guiButton, action)     -- a GuiButton drives an action
	  Input:bindThumbstick(frame, knob)        -- a frame+knob feeds getMovement()
	  Input:setContext(name?)            -- only actions with a matching/absent context are active
	  Input:rebind(action, input, device?)     -- runtime rebind
	  Input:getBinding(action, device)   -> the effective EnumItem binding
]]

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

assert(not RunService:IsServer(), "Aether.Input can only be used on the client")

local GAMEPAD_DEADZONE = 0.15
local MOVE_EPSILON = 0.02

-- ── state ────────────────────────────────────────────────────────

local _actions: { [string]: any } = {}
local _rebinds: { [string]: { [string]: EnumItem } } = {}
local _index: { [EnumItem]: { string } } = {} -- binding EnumItem → actions
local _down: { [string]: boolean } = {}
local _context: string? = nil

local _pressedObs: { [string]: { () -> () } } = {}
local _releasedObs: { [string]: { () -> () } } = {}
local _changeObs: { [string]: { (down: boolean) -> () } } = {}

local _device: "touch" | "gamepad" | "keyboard" = "keyboard"
local _deviceObs: { (device: string) -> () } = {}

local _movement = Vector2.zero
local _movementObs: { (dir: Vector2) -> () } = {}
local _kbHeld: { [Enum.KeyCode]: boolean } = {}
local _gamepadVector = Vector2.zero
local _touchVector = Vector2.zero

local Input = {}

-- ── binding resolution ───────────────────────────────────────────

local DEVICES = { "keyboard", "mouse", "gamepad" }

local function effectiveBinding(action: string, device: string): EnumItem?
	local override = _rebinds[action] and _rebinds[action][device]
	if override then
		return override
	end
	local def = _actions[action]
	return def and def[device]
end

local function rebuildIndex()
	table.clear(_index)
	for action in _actions do
		for _, device in DEVICES do
			local binding = effectiveBinding(action, device)
			if binding then
				local list = _index[binding]
				if not list then
					list = {}
					_index[binding] = list
				end
				table.insert(list, action)
			end
		end
	end
end

-- The comparable EnumItem for an input: KeyCode for keyboard/gamepad, else the
-- UserInputType (mouse buttons).
local function signalOf(input: InputObject): EnumItem
	local t = input.UserInputType
	if t == Enum.UserInputType.Keyboard or string.match(t.Name, "^Gamepad") then
		return input.KeyCode
	end
	return t
end

local function contextActive(action: string): boolean
	local ctx = _actions[action] and _actions[action].context
	return ctx == nil or ctx == _context
end

-- ── action state ─────────────────────────────────────────────────

local function setDown(action: string, down: boolean)
	if _down[action] == down then
		return
	end
	_down[action] = down
	local changed = down and _pressedObs[action] or _releasedObs[action]
	if changed then
		for _, fn in changed do
			task.spawn(fn)
		end
	end
	local obs = _changeObs[action]
	if obs then
		for _, fn in obs do
			task.spawn(fn, down)
		end
	end
end

-- ── movement ─────────────────────────────────────────────────────

local function keyboardVector(): Vector2
	local x = (if _kbHeld[Enum.KeyCode.D] then 1 else 0) - (if _kbHeld[Enum.KeyCode.A] then 1 else 0)
	local y = (if _kbHeld[Enum.KeyCode.W] then 1 else 0) - (if _kbHeld[Enum.KeyCode.S] then 1 else 0)
	local v = Vector2.new(x, y)
	return if v.Magnitude > 1 then v.Unit else v
end

local function updateMovement()
	local source = _touchVector
	if source.Magnitude < 0.05 then
		source = _gamepadVector
	end
	if source.Magnitude < 0.05 then
		source = keyboardVector()
	end
	if source.Magnitude > 1 then
		source = source.Unit
	end
	if (source - _movement).Magnitude >= MOVE_EPSILON then
		_movement = source
		for _, fn in _movementObs do
			task.spawn(fn, source)
		end
	end
end

-- ── device detection ─────────────────────────────────────────────

local function deviceFor(inputType: Enum.UserInputType): string
	if inputType == Enum.UserInputType.Touch then
		return "touch"
	elseif string.match(inputType.Name, "^Gamepad") then
		return "gamepad"
	end
	return "keyboard"
end

local function setDevice(device: string)
	if _device == device then
		return
	end
	_device = device :: any
	for _, fn in _deviceObs do
		task.spawn(fn, device)
	end
end

-- ── public API ───────────────────────────────────────────────────

function Input.define(actions: { [string]: any })
	for name, def in actions do
		_actions[name] = def
	end
	rebuildIndex()
end

local function register(store: { [string]: { any } }, action: string, fn: any): () -> ()
	local list = store[action]
	if not list then
		list = {}
		store[action] = list
	end
	table.insert(list, fn)
	return function()
		local index = table.find(list, fn)
		if index then
			table.remove(list, index)
		end
	end
end

function Input:onPressed(action: string, fn: () -> ()): () -> ()
	return register(_pressedObs, action, fn)
end

function Input:onReleased(action: string, fn: () -> ()): () -> ()
	return register(_releasedObs, action, fn)
end

function Input:observe(action: string, fn: (down: boolean) -> ()): () -> ()
	task.spawn(fn, _down[action] == true)
	return register(_changeObs, action, fn)
end

function Input:isDown(action: string): boolean
	return _down[action] == true
end

function Input:getMovement(): Vector2
	return _movement
end

function Input:observeMovement(fn: (dir: Vector2) -> ()): () -> ()
	task.spawn(fn, _movement)
	table.insert(_movementObs, fn)
	return function()
		local index = table.find(_movementObs, fn)
		if index then
			table.remove(_movementObs, index)
		end
	end
end

function Input:getDevice(): string
	return _device
end

function Input:isTouch(): boolean
	return _device == "touch"
end

function Input:observeDevice(fn: (device: string) -> ()): () -> ()
	task.spawn(fn, _device)
	table.insert(_deviceObs, fn)
	return function()
		local index = table.find(_deviceObs, fn)
		if index then
			table.remove(_deviceObs, index)
		end
	end
end

function Input:setContext(name: string?)
	_context = name
	-- release any action that is no longer active so it can't stick
	for action, isDown in _down do
		if isDown and not contextActive(action) then
			setDown(action, false)
		end
	end
end

function Input:rebind(action: string, input: EnumItem, device: string?)
	local slot = device
	if not slot then
		if input.EnumType == Enum.UserInputType then
			slot = "mouse"
		elseif string.match(input.Name, "^Button") or string.match(input.Name, "^DPad") or string.match(input.Name, "^Thumbstick") then
			slot = "gamepad"
		else
			slot = "keyboard"
		end
	end
	local map = _rebinds[action]
	if not map then
		map = {}
		_rebinds[action] = map
	end
	map[slot] = input
	rebuildIndex()
end

function Input:getBinding(action: string, device: string): EnumItem?
	return effectiveBinding(action, device)
end

-- A GuiButton drives an action (touch-friendly). Releases on pointer-up and on the
-- pointer leaving the button so it can never stick.
function Input:bindButton(button: GuiButton, action: string): () -> ()
	local conns = {}
	table.insert(conns, button.MouseButton1Down:Connect(function()
		if contextActive(action) then
			setDown(action, true)
		end
	end))
	table.insert(conns, button.MouseButton1Up:Connect(function()
		setDown(action, false)
	end))
	table.insert(conns, button.MouseLeave:Connect(function()
		setDown(action, false)
	end))
	return function()
		for _, c in conns do
			c:Disconnect()
		end
		setDown(action, false)
	end
end

-- A frame + knob become a virtual thumbstick feeding getMovement(). The visuals are
-- yours; this only reads the drag and moves the knob within the frame's radius.
function Input:bindThumbstick(frame: GuiObject, knob: GuiObject): () -> ()
	local dragging: InputObject? = nil
	local conns = {}

	local function radius(): number
		return math.min(frame.AbsoluteSize.X, frame.AbsoluteSize.Y) / 2
	end
	local function center(): Vector2
		return frame.AbsolutePosition + frame.AbsoluteSize / 2
	end
	local function reset()
		dragging = nil
		_touchVector = Vector2.zero
		knob.Position = UDim2.fromScale(0.5, 0.5)
		updateMovement()
	end

	table.insert(conns, frame.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = input
		end
	end))
	table.insert(conns, UserInputService.InputChanged:Connect(function(input)
		if input ~= dragging then
			return
		end
		local delta = Vector2.new(input.Position.X, input.Position.Y) - center()
		local r = radius()
		local clamped = if delta.Magnitude > r then delta.Unit * r else delta
		knob.Position = UDim2.new(0.5, clamped.X, 0.5, clamped.Y)
		-- screen Y is inverted relative to movement Y
		_touchVector = Vector2.new(clamped.X / r, -clamped.Y / r)
		updateMovement()
	end))
	table.insert(conns, UserInputService.InputEnded:Connect(function(input)
		if input == dragging then
			reset()
		end
	end))

	return function()
		for _, c in conns do
			c:Disconnect()
		end
		reset()
	end
end

-- ── setup (called by Aether.Launch) ──────────────────────────────

function Input._setup()
	-- initial device guess
	if UserInputService.TouchEnabled and not UserInputService.MouseEnabled then
		setDevice("touch")
	elseif UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled then
		setDevice("gamepad")
	end

	UserInputService.LastInputTypeChanged:Connect(function(inputType)
		setDevice(deviceFor(inputType))
	end)

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then
			return
		end
		if input.UserInputType == Enum.UserInputType.Keyboard then
			_kbHeld[input.KeyCode] = true
		end
		local actions = _index[signalOf(input)]
		if actions then
			for _, action in actions do
				if contextActive(action) then
					setDown(action, true)
				end
			end
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Keyboard then
			_kbHeld[input.KeyCode] = nil
		end
		local actions = _index[signalOf(input)]
		if actions then
			for _, action in actions do
				setDown(action, false)
			end
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Thumbstick1 then
			local pos = Vector2.new(input.Position.X, input.Position.Y)
			_gamepadVector = if pos.Magnitude < GAMEPAD_DEADZONE then Vector2.zero else pos
		end
	end)

	RunService.RenderStepped:Connect(updateMovement)
end

return Input
