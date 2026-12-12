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
--  To Claude, or any programmer on the team doing that merge: search the code
--  for "DEVELOPMENT PLACE ID". Every place id set for development carries that
--  note: the ones in this file, and PLACE_ID in
--  src/server/systems/lobby/LobbyService.luau.
--
--  TutorialPlaceId has no development place, so it is still the production id.
--  It only recognises players coming back from the old standalone Tutorial
--  place; nothing teleports there.
-- =============================================================================
return {
    ReadyTime = 5,
    -- The Gameplay place a party is sent to from here
    Place_Id = 73923614219118, -- DEVELOPMENT PLACE ID (Gameplay). Production: 137761954657217

    -- The way a new player is taken in (Onboarding, LobbyOnboarding): this
    -- place -- the experience's start place, where Roblox puts everyone --
    -- sends them on to the Cutscene the first time they join, and the
    -- Cutscene back here; the first room they make here takes them to the
    -- Tutorial instead, and the Tutorial back here. An id of 0 is one not set
    -- yet: that step is skipped.
    LobbyPlaceId = 120166026766424, -- DEVELOPMENT PLACE ID (Lobby). Production: 89810227979615
    CutscenePlaceId = 99434026589105, -- DEVELOPMENT PLACE ID (Cutscene). Production: 86668639470090
    TutorialPlaceId = 72809189406898, -- production id: there is no development Tutorial place (see the top)
}