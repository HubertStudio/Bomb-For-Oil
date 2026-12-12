local Constants = {
	-- Server log line whenever a shot, or a hit in one, does no damage, and why.
	-- Turn off once guns are working on live servers.
	DEBUG_SHOTS = false,
	RAY_EXCLUDE_TAG = "RayExclude",
	NON_STATIC_TAG = "NonStatic",
	FIRE_MODE = {
		SEMI = "Semi",
		AUTO = "Auto",
	},
	AMMO_ATTRIBUTE = "_ammo",
	RELOADING_ATTRIBUTE = "_reloading",
	DAMAGE_ATTRIBUTE = "damage",
	FIRE_MODE_ATTRIBUTE = "fireMode",
	MAGAZINE_SIZE_ATTRIBUTE = "magazineSize",
	RANGE_ATTRIBUTE = "range",
	RATE_OF_FIRE_ATTRIBUTE = "rateOfFire",
	RELOAD_TIME_ATTRIBUTE = "reloadTime",
	RAYS_PER_SHOT_ATTRIBUTE = "raysPerShot",
	RAY_RADIUS_ATTRIBUTE = "rayRadius",
	SPREAD_ATTRIBUTE = "spread",
	VIEW_MODEL_ATTRIBUTE = "viewModel",
	RECOIL_MIN_ATTRIBUTE = "recoilMin",
	RECOIL_MAX_ATTRIBUTE = "recoilMax",
	-- How hard the camera is pulled back against a shot's recoil: the higher,
	-- the less a burst climbs and the sooner it is home (CameraRecoiler)
	ANTI_RECOIL_ATTRIBUTE = "antiRecoil",
	-- How much of its Shoot animation's lift the gun itself kicks up with on
	-- each shot, 0 to 1 (1 when it has none): below 1, the rest of the way it
	-- stays where it idles. Recoil only ever moves the camera.
	SHOOT_KICK_ATTRIBUTE = "shootKick",
	UNANCHORED_IMPULSE_FORCE_ATTRIBUTE = "unanchoredImpulseForce",
	AIM_ASSIST_RANGE_ATTRIBUTE = "aimAssistRange",
	AIM_ASSIST_FOV_ATTRIBUTE = "aimAssistFov",
	AIM_ASSIST_FRICTION_STRENGTH_ATTRIBUTE = "aimAssistFrictionStrength",
	AIM_ASSIST_TRACKING_STRENGTH_ATTRIBUTE = "aimAssistTrackingStrength",
	AIM_ASSIST_CENTERING_STRENGTH_ATTRIBUTE = "aimAssistCenteringStrength",

	KEYBOARD_RELOAD_KEY_CODE = Enum.KeyCode.R,
	GAMEPAD_RELOAD_KEY_CODE = Enum.KeyCode.ButtonX,

	-- Pixel size under which a screen is considered 'small'. This is the same threshold used by the default touch UI.
	UI_SMALL_SCREEN_THRESHOLD = 500,
	-- Amount to scale the UI when on a small screen
	UI_SMALL_SCREEN_SCALE = 0.6,

	HITMARKER_SOUND_DELAY = 0.1,

	-- Aim assist
	AIM_ASSIST_BIND_NAME_START = "AimAssistStart",
	AIM_ASSIST_BIND_NAME_APPLY = "AimAssistApply",
	AIM_ASSIST_TARGET_TAG = "Target",

	AIM_ASSIST_DEADZONE = 0.1,
	-- On a touch screen the aim assist is stronger than a gun asks -- at the
	-- least these -- and helps the whole time the gun is firing, not only while
	-- the camera is turned: a phone's auto aim (the user, 11-14: "can we make
	-- the autoaim stronger?"). How hard it pulls the aim onto a zombie
	-- (Centering, 0 to 1: 0.75 gets there in about a quarter of a second) and
	-- keeps it on one that moves (Tracking); how wide the cone round the
	-- crosshair it finds one in, in degrees across (the guns' own is 20); and how
	-- near one may be and still be helped onto, in studs (AIM_ASSIST_MIN_RANGE
	-- off a touch screen)
	AIM_ASSIST_TOUCH_CENTERING = 0.75,
	AIM_ASSIST_TOUCH_TRACKING = 0.75,
	AIM_ASSIST_TOUCH_FOV = 30,
	AIM_ASSIST_TOUCH_MIN_RANGE = 4,
	AIM_ASSIST_INACTIVITY = 0.1,
	AIM_ASSIST_MIN_RANGE = 10,

	-- View model
	VIEW_MODEL_BIND_NAME = "BlasterViewModel",
	-- Tuned at a 70 degree field of view, then pushed out for first person's 60
	-- (CameraFovController): a narrower view draws the gun bigger, and further
	-- out by tan(35) / tan(30) it is back to the size and place on screen it had
	VIEW_MODEL_OFFSET = CFrame.new(0.9, -1.3, -1.82),
	VIEW_MODEL_BOBBING_SPEED = 0.4,
	VIEW_MODEL_BOBBING_AMOUNT = 0.05,
	VIEW_MODEL_BOBBING_TRANSITION_SPEED = 10,
	VIEW_MODEL_RELOAD_FADE_TIME = 0.1,
	-- A gun's animations that play once each time, in first person and third:
	-- never looped, whatever Looping the asset was published with -- a reload
	-- left looping goes round and round
	ONE_SHOT_ANIMATIONS = { Equip = true, Shoot = true, Reload = true },
	-- Aiming down the sights, first person only -- held from third, the camera
	-- goes in for it and back out after (BlasterController:holdFirstPerson):
	-- held on ADS_MOUSE_BUTTON (or ADS_GAMEPAD_KEY), the gun is eased into the
	-- middle of the screen -- the share of the way it closes a second,
	-- ADS_SPEED -- its top ADS_SIGHT_DROP studs under the middle of the view,
	-- so the view runs along it, and ADS_PULL studs nearer the eye. The view
	-- zooms to ADS_ZOOM of its field of view (the mouse slowed to match), and
	-- the gun's bob drops to ADS_BOBBING of itself.
	ADS_MOUSE_BUTTON = Enum.UserInputType.MouseButton2,
	ADS_GAMEPAD_KEY = Enum.KeyCode.ButtonL2,
	ADS_SPEED = 14,
	ADS_SIGHT_DROP = 0.035,
	ADS_PULL = 0.25,
	-- A gun with its sight marked -- an Attachment named ADS_MARK in its Body
	-- part -- is aimed by that point instead of its measured top, laid
	-- ADS_MARK_DROP studs under the middle of the view: on it
	ADS_MARK = "Aim",
	ADS_MARK_DROP = 0,
	ADS_ZOOM = 0.82,
	ADS_BOBBING = 0.15,
	-- Aimed, the walk slows to ADS_WALK_SPEED of itself and each shot kicks the
	-- camera ADS_RECOIL as far (BlasterController)
	ADS_WALK_SPEED = 0.7,
	ADS_RECOIL = 0.5,
	-- Seconds over which the top of the gun is followed as it moves in the
	-- hands: slow enough that each shot's kick still shows
	ADS_SIGHT_SMOOTHING = 0.2,
	-- Recoil
	RECOIL_BIND_NAME = "Recoiler",
	RECOIL_STOP_SPEED = 10,
	RECOIL_ZOOM_RETURN_SPEED = 20,
	RECOIL_DEFAULT_FOV = 70,
	-- Damage
	-- How far a hit's damage may stray from the gun's, as a share of it, either
	-- way: 0.03 is +-3%, so a 100 damage shot lands anywhere from 97 to 103.
	-- Rolled per hit, server side. 0 makes every hit exact.
	DAMAGE_VARIANCE = 0.03,
	-- Headshots on NPCs: a ray that lands on the rig's part named
	-- HEADSHOT_PART_NAME does HEADSHOT_MULTIPLIER times the damage. Any other
	-- part of the rig -- its Hitbox part included -- is an ordinary hit.
	HEADSHOT_PART_NAME = "HitboxHeadshot",
	HEADSHOT_MULTIPLIER = 2,
	-- Set on an NPC model by the shooter's client when it headshots it, read by
	-- RenderDamage to colour the number that hit produces
	HEADSHOT_MARK_ATTRIBUTE = "_headshotAt",
	-- VFX: how fast a shot's tracer flies, in studs a second (laserBeamEffect)
	LASER_BEAM_VISUAL_SPEED = 500,
}

return Constants
