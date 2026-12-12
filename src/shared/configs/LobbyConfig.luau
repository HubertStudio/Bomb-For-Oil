return {
    ReadyTime = 5,
    -- The Gameplay place a party is sent to from here
    Place_Id = 137761954657217,

    -- The way a new player is taken in (Onboarding, LobbyOnboarding): this
    -- place -- the experience's start place, where Roblox puts everyone --
    -- sends them on to the Cutscene the first time they join, and the
    -- Cutscene back here; the first room they make here takes them to the
    -- Tutorial instead, and the Tutorial back here. An id of 0 is one not set
    -- yet: that step is skipped.
    LobbyPlaceId = 89810227979615,
    CutscenePlaceId = 86668639470090,
    TutorialPlaceId = 72809189406898,
}