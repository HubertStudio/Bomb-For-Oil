

return {
    WaitTime = 5,

    -- The place players came from, and the one they are sent back to when the
    -- run ends. Zero means "not configured": the teleport is skipped and says so
    -- rather than failing silently in a pcall, which is what a wrong id looks
    -- like from the inside.
    Place_Id = 89810227979615,

    -- The way a new player is taken in (Onboarding): the Lobby -- the
    -- experience's start place, the same as Place_Id here -- sends them on to
    -- the Cutscene the first time they join, and the Cutscene back to the
    -- Lobby; the first room they make there takes them to the Tutorial
    -- instead, and the Tutorial back to the Lobby. An id of 0 is one not set
    -- yet: that step is skipped, and says so.
    LobbyPlaceId = 89810227979615,
    CutscenePlaceId = 86668639470090,
    TutorialPlaceId = 72809189406898,
}