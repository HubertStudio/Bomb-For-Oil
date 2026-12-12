return {
	["Tickets"] = {
		["CashPack1"] = {
			Title = "SmallPack",
			Icon = "rbxassetid://93076076489323",
			Amount = 5,
			Price = 10,
			ProductId = 3610125283, -- replace with real Developer Product ID
		},
		["CashPack2"] = {
			Title = "MediumPack",
			Icon = "rbxassetid://93076076489323",
			Amount = 10,
			Price = 10,
			ProductId = 3610125322, -- replace with real Developer Product ID
		},
		["CashPack3"] = {
			Title = "BigPack",
			Icon = "rbxassetid://93076076489323",
			Amount = 50,
			Price = 10,
			ProductId = 3610125332, -- replace with real Developer Product ID
		},
	},

	["Packs"] = {
        ["Pack1"] = {
            Title = "ProPack",
			Description = "lalalala",
			Price = 10,
        }
    },

	["Gamepasses"] = {
		["Gamepass1"] = {
			Title = "Gamepass1",
			Icon = "rbxassetid://93076076489323",
			Description = "lalalala",
			Price = 10,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(151, 144, 144)), -- start: red
				ColorSequenceKeypoint.new(0.5, Color3.fromRGB(164, 92, 92)), -- middle: green
				ColorSequenceKeypoint.new(1, Color3.fromRGB(178, 31, 31)), -- end: blue
			}),
		},
		["Gamepass2"] = {
			Title = "Gamepass2",
			Icon = "rbxassetid://93076076489323",
			Description = "lalalala",
			Price = 10,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(174, 182, 153)), -- start: red
				ColorSequenceKeypoint.new(0.5, Color3.fromRGB(155, 174, 79)), -- middle: green
				ColorSequenceKeypoint.new(1, Color3.fromRGB(209, 195, 4)), -- end: blue
			}),
		},
		["Gamepass3"] = {
			Title = "Gamepass3",
			Icon = "rbxassetid://93076076489323",
			Description = "lalalala",
			Price = 10,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(151, 186, 186)), -- start: red
				ColorSequenceKeypoint.new(0.5, Color3.fromRGB(43, 107, 186)), -- middle: green
				ColorSequenceKeypoint.new(1, Color3.fromRGB(0, 0, 255)), -- end: blue
			}),
		},
	},
}
