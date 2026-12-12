--!nonstrict

--[=[
	Every item's still picture, by its tool's name: the hotbar and the
	blaster's gun box show these (itemViewport.still) rather than a live 3D
	view, which costs the GPU about 2 ms a frame (12-09). Shot in Studio from
	itemViewport's own framing and light, 256 px square, transparent round the
	item (claudelucra/icons/hotbar: cutout.py, upload.py). Rect is the item
	alone in that square (x, y, width, height), for a slot it should fill.
	An item missing here keeps its 3D view.
]=]

return {
	B1 = { Id = "rbxassetid://121139261177555", Rect = { 74, 44, 105, 162 } },
	B2 = { Id = "rbxassetid://114299932027314", Rect = { 98, 23, 62, 212 } },
	B3 = { Id = "rbxassetid://86654082962429", Rect = { 68, 63, 122, 137 } },
	B4 = { Id = "rbxassetid://101672734935524", Rect = { 75, 45, 105, 173 } },
	B5 = { Id = "rbxassetid://73395825226644", Rect = { 73, 47, 109, 169 } },
	B6 = { Id = "rbxassetid://77712107459221", Rect = { 73, 45, 109, 176 } },
	B7 = { Id = "rbxassetid://76401023798875", Rect = { 77, 41, 101, 183 } },
	B8 = { Id = "rbxassetid://129301425890579", Rect = { 62, 46, 131, 171 } },
	G10T1 = { Id = "rbxassetid://72544332362159", Rect = { 42, 73, 182, 105 } },
	G1T1 = { Id = "rbxassetid://106130383043532", Rect = { 44, 76, 175, 96 } },
	G1T2 = { Id = "rbxassetid://136631634122613", Rect = { 41, 82, 191, 84 } },
	G1T3 = { Id = "rbxassetid://82946095367968", Rect = { 36, 101, 201, 45 } },
	G1T4 = { Id = "rbxassetid://130759272973527", Rect = { 36, 87, 195, 72 } },
	G1T5 = { Id = "rbxassetid://76528272584423", Rect = { 34, 87, 197, 78 } },
	G2T1 = { Id = "rbxassetid://81807047969790", Rect = { 63, 77, 158, 97 } },
	G2T2 = { Id = "rbxassetid://129599649699849", Rect = { 37, 74, 191, 102 } },
	G2T3 = { Id = "rbxassetid://101604526296414", Rect = { 35, 101, 203, 46 } },
	G2T4 = { Id = "rbxassetid://95609939991265", Rect = { 38, 92, 196, 67 } },
	G2T5 = { Id = "rbxassetid://94495396586160", Rect = { 32, 98, 205, 45 } },
	G3T1 = { Id = "rbxassetid://101892205686047", Rect = { 54, 73, 171, 97 } },
	G3T2 = { Id = "rbxassetid://115743828964763", Rect = { 43, 83, 188, 88 } },
	G3T3 = { Id = "rbxassetid://116641764706151", Rect = { 36, 94, 200, 63 } },
	G3T4 = { Id = "rbxassetid://102416787320021", Rect = { 38, 89, 196, 70 } },
	G3T5 = { Id = "rbxassetid://123002692053770", Rect = { 38, 93, 197, 74 } },
	G4T1 = { Id = "rbxassetid://108221540260080", Rect = { 62, 57, 151, 127 } },
	G4T2 = { Id = "rbxassetid://78035023315201", Rect = { 46, 63, 175, 122 } },
	G4T3 = { Id = "rbxassetid://84448394048177", Rect = { 35, 102, 201, 53 } },
	G4T4 = { Id = "rbxassetid://116262392090532", Rect = { 38, 87, 194, 78 } },
	G4T5 = { Id = "rbxassetid://107397341422236", Rect = { 31, 100, 205, 54 } },
	G5T1 = { Id = "rbxassetid://87731279774412", Rect = { 52, 66, 168, 113 } },
	G5T2 = { Id = "rbxassetid://80017308746671", Rect = { 32, 75, 197, 98 } },
	G5T3 = { Id = "rbxassetid://100158226111997", Rect = { 38, 92, 195, 77 } },
	G5T4 = { Id = "rbxassetid://113500215859067", Rect = { 38, 86, 194, 89 } },
	G5T5 = { Id = "rbxassetid://114749262674033", Rect = { 35, 97, 201, 63 } },
	G6T1 = { Id = "rbxassetid://72226252103115", Rect = { 51, 52, 161, 146 } },
	G6T3 = { Id = "rbxassetid://120956445375256", Rect = { 36, 92, 198, 58 } },
	G6T4 = { Id = "rbxassetid://91720876291565", Rect = { 37, 93, 198, 68 } },
	G7T1 = { Id = "rbxassetid://102995765006790", Rect = { 55, 62, 166, 127 } },
	G7T4 = { Id = "rbxassetid://139019829306587", Rect = { 36, 92, 197, 69 } },
	G8T1 = { Id = "rbxassetid://137921293378447", Rect = { 62, 59, 155, 136 } },
	G8T4 = { Id = "rbxassetid://122580211174121", Rect = { 36, 100, 200, 55 } },
	G9T1 = { Id = "rbxassetid://92387472234611", Rect = { 39, 82, 190, 91 } },
	TeslaGun = { Id = "rbxassetid://99519763206618", Rect = { 49, 67, 170, 113 } },
	Totem1 = { Id = "rbxassetid://74678864590725", Rect = { 74, 36, 108, 195 } },
	Totem2 = { Id = "rbxassetid://124967290618865", Rect = { 80, 42, 94, 196 } },
	Totem3 = { Id = "rbxassetid://134388142566491", Rect = { 85, 34, 95, 197 } },
	Totem4 = { Id = "rbxassetid://138674978651090", Rect = { 86, 31, 91, 202 } },
	Totem5 = { Id = "rbxassetid://91093499898507", Rect = { 86, 42, 90, 193 } },
	Totem6 = { Id = "rbxassetid://114478786310931", Rect = { 84, 26, 86, 211 } },
	Totem7 = { Id = "rbxassetid://113706909648843", Rect = { 77, 35, 103, 197 } },
	Totem8 = { Id = "rbxassetid://131624372263963", Rect = { 76, 37, 108, 191 } },
}
