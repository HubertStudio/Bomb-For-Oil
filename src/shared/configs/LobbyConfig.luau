-- =============================================================================
--  !!!  DEVELOPMENT PLACE IDS  --  NOT FOR THE LIVE GAME  !!!
--
--  The teleport place ids in this file are the DEVELOPMENT places, so the team
--  can work and test without touching the live game:
--      Lobby     120166026766424
--      Gameplay  73923614219118
--      Cutscene  99434026589105
--
--  BEFORE MERGING INTO PRODUCTION (or publishing to the live game), put the
--  PRODUCTION place ids back. Do NOT ship the development ids above:
--      Lobby     89810227979615
--      Gameplay  137761954657217
--      Cutscene  86668639470090
--
--  CutscenePlaceId matters twice here: it is where the Lobby sends new players,
--  and it is how this place knows it is the Cutscene (OnboardingPhase compares
--  it with game.PlaceId). With the wrong id the cutscene and tutorial won't run.
--
--  To Claude, or any programmer on the team doing that merge: search the code
--  for "DEVELOPMENT PLACE ID". Every place id set for development carries that
--  note: the ones in this file, and the unused leftover
--  src/shared/daa/stergete.luau.
--
--  TutorialPlaceId has no development place, so it is still the production id.
--  It only recognises the old standalone Tutorial place; nothing teleports
--  there.
-- =============================================================================

return {
    WaitTime = 5,

    -- The place players came from, and the one they are sent back to when the
    -- run ends. Zero means "not configured": the teleport is skipped and says so
    -- rather than failing silently in a pcall, which is what a wrong id looks
    -- like from the inside.
    Place_Id = 120166026766424, -- DEVELOPMENT PLACE ID (Lobby). Production: 89810227979615

    -- The way a new player is taken in (Onboarding): the Lobby -- the
    -- experience's start place, the same as Place_Id here -- sends them on to
    -- the Cutscene the first time they join, and the Cutscene back to the
    -- Lobby; the first room they make there takes them to the Tutorial
    -- instead, and the Tutorial back to the Lobby. An id of 0 is one not set
    -- yet: that step is skipped, and says so.
    LobbyPlaceId = 120166026766424, -- DEVELOPMENT PLACE ID (Lobby). Production: 89810227979615
    CutscenePlaceId = 99434026589105, -- DEVELOPMENT PLACE ID (Cutscene). Production: 86668639470090
    TutorialPlaceId = 72809189406898, -- production id: there is no development Tutorial place (see the top)
}