--[=[
	The tutorial, step by step (TutorialService, TutorialController).

	Every step is one goal on the panel, Text: five words at most (the user,
	12-10: "one goal on screen, five words at most, with an arrow" -- players
	do not read panels), and an arrow to it -- a Spotlight's, over what to
	press, or, with a Target, the dotted path along the ground from the
	player to the middle of the thing it says to go to, with a ball over it:

	  Pocket      the oil pocket nearest the player that their bombs can dig
	              down to -- the tutorial's own (Pocket, below) or any other:
	              the path ending in the open air on top of whatever covers it
	              (the rock as dug so far, or the pocket once uncovered), the
	              ball over that -- never into the rock, nor through it;
	              walked to the edge of the mine beside it when out of sight;
	              from outside the mine, through its way in first: the part
	              tagged TutorialMineEntrance in the gate's passage, facing
	              in (TutorialController)
	  Tank        the oil tank
	  Barrel      the way to money: the tank, or with a barrel in hand the
	              train (TrainSell)

	TargetAfter holds the arrows back that many seconds from the step's
	start, and for good should the player have a barrel in hand by then: it
	is theirs to do (TutorialController). {Goal} in a step's words is the
	dollars the server has the goal at (TutorialGoal: "$240"), "money" with
	none.
	  Train       the platform on the train barrels are sold at, tagged
	              TrainSell, its Sell prompt on it (TrainController)
	  FencePad    the fence's upgrade panel, its button pressed to unlock it
	              (UpgradePanel); its marker while the panel is not out
	  FenceStand  the stand fences are picked up from
	  Grid        the grid defences are placed on
	  BuildSpot   the blueprint on the grid to build next (BuildSpot, below):
	              walked to, its pillar of light for a ball; the grid while
	              there is none
	  Zombie      the nearest zombie
	  Bone        the nearest bone lying on the ground
	  Calculator  the perk tree
	  PipesBoard  the hose machine's upgrade board, its button pressed for
	              one more pipe (ModelUpgradePanel): the nearer of its two,
	              walked to in front of it, the machine lit up till then

	Progress = "Bones" puts the player's bones against what Gun Tier 2 costs
	on the panel, and "PipePrice" their dollars against what one more pipe
	costs, while they are short of it. A Spotlight dims the whole screen but
	for one thing on it, pulsing, with what to press over it
	(tutorialSpotlight, TutorialController):

	  BombSlot     the bomb's slot in the hotbar
	  GunSlot      the gun's slot in the hotbar
	  NightButton  the Start Night button
	  DayButton    the Start Day button (none now: no step lights it)
	  SkipButton   the Skip Wave button, once it shows
	  GunTier2     Gun Tier 2 in the upgrade tree, while the tree is open
	  AimButton    the gun's AIM button, a touch screen's way to aim down the
	               sights -- lit only while the gun is out and not aimed
	  BarracksButton  the HUD's barracks button, which opens the barracks
	               map -- the arrow under it pointing up, nothing dimmed;
	               only while the map is shut
	  GridUpgrade  the map's UPGRADE BARRACKS button, more lines on the grid
	               -- only while the map is open
	  BaseArrow    the Base button, there while down in the mine, lit with
	               nothing dimmed -- for a step after the tutorial

	A Spotlight may be a list: the first of it whose moment it is.

	A touch screen with no mouse has a step's TouchText for its words and its
	TouchSpotlight for its spotlight, where the step has them: what it does
	another way than a click (the AIM button for the right click).

	Hands is what the player may hold and still use the step's target: "Empty",
	or "EmptyOrBomb" for a pocket. Come near the target holding anything else,
	and the spotlight goes on the slot of what is in hand instead, saying to put
	it away -- prompts are not usable with the wrong thing in hand
	(PromptHighlightController).

	Hold is for a step done by holding the click on its target. Whenever the
	dot is on the target, the screen dims but for a round hole at the dot,
	saying to hold the click -- till a hold has gone through on it.

	Gesture is a mouse shown beside the aim, once the step's words are out,
	doing what to do (tutorialGesture). For a step that places a defence,
	while one is in hand: "Click", a click, or "Drag", held and dragged along
	the grid for a line of them -- counted as the step being shown, for
	SlowMotion. For a step that teaches aiming down the sights, "AimDown":
	the right button held down (on a touch screen, the aim button tapped),
	while a gun is in hand and the sights are not up -- back each time they
	are let go -- till a zombie goes down. For a Hold step, "Hold": the left
	button held down (a finger, on a touch screen), while what Hands allows
	is in hand -- out of the way while a hold is going, and kept over the
	spotlight's dark. GuideAtOnce has a step's Gesture up from its start,
	its words still coming out: the hose's, the moment the pocket is found.

	OneAtATime holds placing to one defence at a time, the click's drag along
	the grid kept to its one cell (placementPreview), from the step's start --
	the line comes after.

	BuildSpot stands blueprints of the fences on the grid, from the step's
	start, where they are to go (tutorialBuildSpot): gold holograms of the
	very fence in hand, on a line of WallFences squares turned to make a
	wall, a pillar of light over the next to build. The line is picked once:
	at the part tagged TutorialBuildSpot in the map (the first square under
	it, the line on along its front), or else in front of the player, across
	their view, far enough off to be seen whole -- the first fence's square at
	its left end, the wall going on to the right of it -- and told to the
	server (TutorialService's BuildLine).

	The fences go nowhere else, and in order: the aim is drawn onto the next
	square of the line, and only that one (placementPreview's assist, strict);
	aimed anywhere else, there is nothing to place and a click says where to
	go. The server holds to it too (TutorialService:_mayPlace). Dragged from
	the next square, the line lays along the rest, as far as the drag goes;
	stopped short, it carries on from where it was left off (KEEP GOING).
	Once the step's words are out, with a fence in hand, a guide on the
	screen: a reticle round the next, dots from the aim over to it and the
	gesture under it -- AIM HERE, then CLICK, or HOLD & DRAG along chevrons
	to LET GO -- in place of the step's Gesture. With GuideAtOnce, from the
	step's start instead, its words still coming out: for a step that goes
	straight on from the last -- the wall, from the first fence's click, with
	no wait between. A blueprint goes as a fence lands on it, with sparks and
	words (NICE!, 2/14, WALL BUILT!). It counts as the step being shown too,
	for SlowMotion, with a fence in hand.

	  "One"   the line's first square
	  "Line"  every square of it still free

	While they are up the grid's own lines are a small pool round the aim.

	Zone shows, from the step's start, the zone the thing tagged so opens in,
	glowing in the world (tutorialZone): "Calculator", the upgrade tree's --
	walked into, whatever is in hand, it opens the tree (UpgradeTreeController).
	Out of the way while the player stands in it.

	SlowMotion is for a moment worth stopping the world for: while the step is
	being shown -- its words coming out, its spotlight up -- the world runs in
	slow motion (SlowMotionScale), so nothing gets the player while they read
	and look. Everything in the world goes that much slower -- the zombies
	walking, swinging, hitting and dying, the player's own character and gun,
	the bones, the particles (worldClock, tutorialSlowMotion) -- and the colour
	drains out of it. The panel and the rest of the interface keep their own
	time.

	  true           with its own sound: a breath, then a heartbeat, the rest
	                 of the sound gone quiet under it
	  "Silent"       without that sound: the rest only slowed with the world
	  "UntilAiming"  with its sound, and on after the step is shown for as
	                 long as the player is not aiming down the sights: off
	                 while they aim, back -- the heartbeat, without the breath
	                 -- each time they let go; off for good once a zombie
	                 goes down after the step came

	It starts the moment the step does, the server slowing the world as it
	goes on to it. SlowMotionInstant drops it into slow motion all at once,
	rather than on the spring: not a moment at full speed to walk off in.

	TypeSpeed is how many times faster than the rest a step's words come up
	(TutorialController): for a moment that is over quickly -- the way out of
	the mine, the world held slowed till its words are out.

	Reveal is what of the HUD the step brings back. While the tutorial runs the
	HUD is put away, all but the hotbar and the aim dot, and comes back a piece
	at a time: each from the first step that needs it, for the rest of the
	tutorial (TutorialController):

	  Petrol      the oil in the tank, with its icon
	  BarrelFill  the bar that fills while a barrel does
	  Dollars     the player's dollars
	  DayNight    the Day/Night bar and its buttons
	  Health      the player's health
	  Armour      the player's armour
	  Informator  the zombie aimed at, and its health
	  Bones       the player's bones
	  GoToBase    the Day/Night bar's Base button alone, there while down
	              in the mine
	  DefenceDrop the button that drops a carried defence, selling it back --
	              held back till the step that brings it (DropDefence), its X
	              key selling nothing either, so no fence is sold off before
	              the wall is up (TutorialController, DefenceController)

	THE STEPS A, B AND C (the user, 12-10), each with a mission:
	  A  EquipBomb .. ConnectHose guided -- EquipBomb passed by, the bomb put
	     in their hand; FindOil passed by, the first bomb down the mine
	     opening the oil -- and the pocket connected ends it: straight on to
	     the night (the user, 12-11: "remove the sell oil phase after the
	     connect oil pocket, start directly the night"). SecondPocket,
	     MorePipes and BackToOil, A's mission once, are gone to only from
	     free play now: the pipes come after the tutorial (UpgradePipes).
	  B  StartNight, EquipGun, then the mission: ClearWave1, UpgradeGun (the
	     NEXT GUN card), ReachWave3, ClearWave3 -- named for wave 3, waiting
	     for wave 5 now; CallDay passed by: the night is waves 1 to 5, and
	     Day comes by itself once wave 5 is down (the user, 12-11)
	  The oil sold once the night is over, the arrows on each step:
	     GoToBase (passed by at base), FillBarrel, SellBarrel (the user, 12-11)
	     -- FillBarrel, SellBarrel again, round after round, till there is
	     the money for C, "$120 / $250" under them (the user, 12-11)
	  FreePlay, passed by with that money; never the pipes from here
	  C  UpgradeGrid, UnlockFence, then the mission BuildRow; then Done

	FullHud: from the night on, the whole HUD is there and every
	button let go but what the step holds (TutorialService), and a spotlight
	dims nothing. Hidden: no panel at all, the run the player's own.
	Progress = "Mission" puts the mission's count under its goal -- the
	server's TutorialProgress on the player: "Oil pockets: 1 / 2",
	"Wave 2 / 5", "Fences: 5 / 14".

	More spotlights, for these:
	  GunUnlock    the NEXT GUN card's UNLOCK, once there are the bones
	  FenceRow     the fence's row in the barracks map's list of defences
	  FenceUnlock  a defence's card's UNLOCK / UPGRADE button in the map

	What finishes each step is the server's business, by Id (TutorialService).
	A goal met is a small win on the panel, before the next goal comes: a
	tick at its end, with a sound -- or, for a step whose Win is "Cash", the
	dollars it made, "+$40" (TutorialService:_tellWin, TutorialPanel; the
	user, 12-10: "make each goal feel like a win: a sound and a small tick or
	+$. One effect, kept calm").

	After marks a step that is no part of the run: it comes once the tutorial
	is over, on its own, while the moment calls for it (TutorialService), the
	HUD all there and the run the player's own meanwhile -- never gone on to
	from the step before it. One at a time: the pipes' before the grid's,
	which waits its turn (TutorialService's AFTER_ORDER).
]=]

return {
	Steps = {
		-- ── Step A: the oil ────────────────────────────────────────────
		{
			Id = "EquipBomb",
			Text = "Equip your bomb",
			Spotlight = "BombSlot",
		},
		{
			Id = "ThrowBomb",
			-- How, in the words (the user, 12-10: "show them how to throw
			-- bombs"), and after a while still holding it, the THROW button or
			-- the aim dot lit (TutorialController's ThrowHelp)
			-- (five words at most; the arrows show where. A phone's THROW is the
			-- round button with the bomb on it: UiTouchButton, art "bomb")
			Text = "Click to throw the bomb",
			TouchText = "Tap the bomb to throw",
			Target = "Pocket",
			Spotlight = "ThrowHelp",
			-- The mouse clicking, THROW, from the step's start (tutorialGesture)
			Gesture = "Throw",
			GuideAtOnce = true,
		},
		{
			Id = "FindOil",
			Text = "Keep digging for oil",
			Target = "Pocket",
		},
		{
			Id = "ConnectHose",
			-- One click, with the bomb in hand or nothing (PressOnClick on the
			-- pocket's prompt; the user, 12-10), so no hold to teach and
			-- nothing dimmed
			Text = "Click the oil",
			TouchText = "Tap the oil",
			Target = "Pocket",
			Hands = "EmptyOrBomb",
			GuideAtOnce = true,
		},
		-- Connected: A is over, the night next (TutorialService's afterA). Its
		-- old mission, a second pocket, gone to only from free play: held on
		-- oil with their one pipe on other oil, the board for one more -- FREE
		-- -- and back to that oil. The oil is sold after the night, below
		-- ClearWave3.
		{
			Id = "SecondPocket",
			Text = "Connect another oil pocket",
			Target = "Pocket",
			-- Not lit up through the rock: theirs to find (the user, 12-10: "i
			-- shouldnt have the highlight on the petrol pocket, i want to let the
			-- player discover it"); the arrows still lead there
			Glow = false,
			Hands = "EmptyOrBomb",
			Progress = "Mission",
			FullHud = true,
		},
		{
			Id = "MorePipes",
			Text = "Get a FREE pipe",
			Target = "PipesBoard",
			Spotlight = "BaseArrow",
			Progress = "Mission",
			FullHud = true,
		},
		{
			Id = "BackToOil",
			Text = "Click the oil",
			TouchText = "Tap the oil",
			Target = "Pocket",
			Hands = "EmptyOrBomb",
			Progress = "Mission",
			FullHud = true,
		},
		-- ── Step B: the night ──────────────────────────────────────────
		{
			Id = "StartNight",
			Text = "Start the night",
			Spotlight = "NightButton",
			FullHud = true,
		},
		{
			Id = "EquipGun",
			Text = "Equip your gun",
			Spotlight = "GunSlot",
			FullHud = true,
		},
		{
			Id = "ClearWave1",
			Text = "Shoot the zombies",
			Target = "Zombie",
			Progress = "Mission",
			FullHud = true,
		},
		-- Wave 1's bones buy Gun Tier 2 on the NEXT GUN card (no more upgrade
		-- tree step; the user, 12-10)
		{
			Id = "UpgradeGun",
			Text = "Upgrade your gun",
			Target = "Bone",
			Spotlight = "GunUnlock",
			Progress = "Bones",
			FullHud = true,
		},
		{
			Id = "ReachWave3",
			Text = "Reach wave 5",
			Target = "Zombie",
			Progress = "Mission",
			FullHud = true,
		},
		{
			Id = "CallDay",
			-- Passed by, never shown (TutorialService): there is no START DAY
			-- now, and the tutorial's night ends by itself once wave 5 is down
			-- (the user, 12-11). Kept so the steps keep their places.
			Text = "Start the day",
			Target = "Zombie",
			Spotlight = "DayButton",
			Progress = "Mission",
			FullHud = true,
		},
		{
			Id = "ClearWave3",
			Text = "Clear the last wave",
			Target = "Zombie",
			Progress = "Mission",
			FullHud = true,
		},
		-- ── After the night: the oil sold, guided ──────────────────────
		-- Taught once the night is over, the tank filled from the pocket all
		-- night (the user, 12-11: "you anyways show to the player to sell oil
		-- after the night, so teach him directly with the arrows how to sell
		-- it after the night"). The whole HUD there by now (FullHud), but the
		-- stacker and the night held till it is sold (TutorialService's
		-- SELL_HOLDS): straight onto the train, the day's clock standing still.
		{
			Id = "GoToBase",
			Text = "Go back to base",
			-- Passed by when up there already, as after the night they mostly
			-- are (TutorialService). Lit with nothing dimmed, and the world at
			-- its own pace (the user, 12-10: "remove the slowmotion when you
			-- have to press back to base, also dont blacken the screen so you
			-- can see the button")
			Spotlight = "BaseButton",
			-- And the arrows up to the tank meanwhile (the user, 12-10: "show him
			-- back to base button meanwhile you show the arrows towards the
			-- petrol tank")
			Target = "Tank",
			TypeSpeed = 3,
			Reveal = { "GoToBase" },
			FullHud = true,
		},
		-- Fill a barrel, Sell oil at the train, round after round till there is
		-- the money for Step C (the user, 12-11: "show again the player the tank
		-- oil to start filling a barrel again and go to the train to sell it
		-- until he makes 250$"): the dollars against it under the words
		{
			Id = "FillBarrel",
			Text = "Fill a barrel",
			Progress = "Mission",
			-- No Hands: no "put it away" first -- a hold with anything in hand
			-- puts it away itself (PromptHighlightController; the user, 12-10)
			Target = "Tank",
			-- Down the mine: BACK TO BASE lit beside the arrows, while it is
			-- out; at the tank, the hold's own
			Spotlight = "BaseArrow",
			Hold = true,
			Reveal = { "Petrol", "BarrelFill" },
			FullHud = true,
		},
		-- Straight onto the train, sold at its platform (TrainSell): no stacker
		-- till then (the user, 12-02: "no more stack barrels on tutorial, i
		-- want to go directly for sale")
		{
			Id = "SellBarrel",
			Text = "Sell oil at the train",
			Progress = "Mission",
			Target = "Train",
			Hold = true,
			Reveal = { "Dollars" },
			-- Its win the dollars the sale made, "+$40"
			Win = "Cash",
			FullHud = true,
		},
		-- The run the player's own, no panel, till there is the money for
		-- Step C (the user, 12-10: "let the player enjoy the game freely ...
		-- once he got the money, start step C")
		-- Not hidden any more: a goal on the panel, the dollars Step C costs (the
		-- user, 12-10, half the players gone here with nothing on screen: "tell the
		-- player that he has mission to get x $ ... if he doesnt get a barrel in the
		-- first 10 seconds, you also show the arrows")
		-- The arrows on from the start now, and for as long as the money is short
		-- (the user, 12-11: "show them the arrow again if they do not get enough
		-- money to buy the upgrade grid ... to fill the barrel and sell it"): to
		-- the tank, and with a barrel in hand to the train, sale after sale. No
		-- TargetAfter -- it hid them for good once a barrel was in hand.
		{
			Id = "FreePlay",
			Text = "Earn {Goal} by selling oil",
			Progress = "Mission",
			Target = "Barrel",
			FullHud = true,
		},
		-- ── Step C: the wall, on the barracks map ──────────────────────
		-- (The panel is out of sight under the map: there the spotlight's
		-- words say it, and a goal met is its sound alone.)
		{
			Id = "UpgradeGrid",
			Text = "Upgrade the barracks",
			Spotlight = { "GridUpgrade", "BarracksButton" },
			FullHud = true,
		},
		{
			Id = "UnlockFence",
			Text = "Unlock the fence",
			Spotlight = { "FenceUnlock", "FenceRow", "BarracksButton" },
			FullHud = true,
		},
		{
			Id = "BuildRow",
			Text = "Fill a row with fences",
			Spotlight = { "FenceRow", "FenceDrag", "BarracksButton" },
			Progress = "Mission",
			FullHud = true,
		},
		{
			Id = "Done",
			Text = "You're ready. Good luck!",
			-- Built on the map: its X, to come back to the panel saying so
			Spotlight = { "MapClose" },
			FullHud = true,
		},
		-- Once the tutorial is over, held on oil with the one pipe they start
		-- with on other oil already (the user, 12-09): the path to the hose
		-- machine's board, the pipe FREE, and once bought, back to that oil.
		-- Only should they finish the tutorial with the one pipe.
		{
			Id = "UpgradePipes",
			Text = "Get a FREE pipe",
			Target = "PipesBoard",
			Spotlight = "BaseArrow",
			After = true,
		},
		{
			Id = "ConnectPipe",
			-- One click, hands empty or not (the user, 12-10)
			Text = "Click the oil",
			TouchText = "Tap the oil",
			Target = "Pocket",
			After = true,
		},
	},

	-- Seconds the last panel stays up before the run is the player's own
	DoneSeconds = 8,

	-- Tickets for getting through the tutorial, however it ends -- its last
	-- step reached, or dying or the tank falling first -- paid once, as it is
	-- marked done (TutorialService:MarkDone; the user, 11-23: "no matter what
	-- you should give to the player 80 tickets at the end"; 12-09: "make the
	-- tutorial give you 160"): the price of the first gun the Lobby's guide
	-- sends them to buy (G2T1) -- keep the two in step
	DoneTickets = 160,

	-- How fast the world runs in a SlowMotion step's slow motion: a tenth
	SlowMotionScale = 0.1,

	-- Out of the mine, back at base: at or above this height -- the ground
	-- round the mine and the spawn are. (MiningController's Base button shows
	-- inside the mine's own zone, up to 10 studs over its first layer.)
	BaseAbove = -50,

	-- Fences down for the wall to be built: the first, clicked down, and a
	-- line of the rest dragged out to the right of it -- the squares of the
	-- line (tutorialBuildSpot), fewer only on a grid too small for them (the
	-- user, 12-02: "place 14 fences on the ground instead of 13")
	WallFences = 14,

	-- Fences the player starts with for nothing (BarracksService:GiveFree),
	-- taken before any money, so the wall never waits on the oil sold: one for
	-- every square of the wall (the user, 12-02: "i need one more free fence
	-- on the tutorial", then "not just giving 14 free fences, also place 14").
	-- The one bought again as the wall's last goes down, to be dropped
	-- (DropDefence), is paid for -- the money for it handed over if it is
	-- short (TutorialService's fencesCost).
	FreeFences = 0,

	-- Zombies down in the night before the panel moves on from the next wave
	-- coming (FightOn) to taking down the rest of it (ClearWave)
	AimAfterKills = 3,

	-- The tutorial's oil pocket: at the part tagged TutorialPocket in the map,
	-- or at Position when there is none -- near the top of the mine, on the
	-- side facing the tank. Volume is enough for a few barrels.
	Pocket = {
		Size = 4,
		Volume = 400,
		Position = Vector3.new(110, -62, 79),
	},

	-- The five waves of Step B's night, by enemy name. They
	-- come out of the part tagged TutorialZombieSpawn, or the ordinary
	-- ZombieParts when there is none. Each zombie in them drops bones for
	-- certain in wave 1 -- what Gun Tier 2 costs, all told, rounded up -- and
	-- as they would in the others (TutorialService).
	Waves = {
		-- 3, 5, 7, 10 and 10 (the user, 12-11: "make it easier with the
		-- zombies, first wave 3 zombies, second wave 5, third 7, 4th 10, 5th
		-- 10"); were 5, 10 and 20, in a night of three waves
		[1] = table.create(3, "Blime"),
		[2] = table.create(5, "Blime"),
		[3] = table.create(7, "Blime"),
		[4] = table.create(10, "Blime"),
		[5] = table.create(10, "Blime"),
	},
	-- The waves' zombies, soft (the user, 12-10: "damn easy to kill them
	-- and very little damage"): each one's Health and Damage -- the game's
	-- own, ServerStorage.Enemies -- times these. A Blime, 100 and 10, comes
	-- out with 30, one shot of the first gun (35), and hits for 2.
	ZombieHealth = 0.3,
	ZombieDamage = 0.2,
}
