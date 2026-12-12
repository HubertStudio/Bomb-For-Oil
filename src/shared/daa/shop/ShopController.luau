--!nonstrict

local Observers = shared("Observers")
local UIController = shared("UIController")
local ShopConfig = shared("ShopConfig")
local ButtonsController = shared("ButtonsController")
local AnimationBasic = shared("AnimationBasic")
local Store = shared("Store")
local Me = shared("Data")
local Shop = shared("Shop")

local Trove = shared("Trove")
local BlurController = shared("BlurController")
local FOVController = shared("FOVController")
local Meteor = shared("Meteor")

local Net = shared("Net")

local ShopController = {}

function ShopController:setupGamepasses(trove)
	--[[ local gamepasses = self._shop.Store.ScrollingFrame.Passes

	local template = gamepasses.Template

	for i, elem in ShopConfig.Gamepasses do
		local newTemplate = template:Clone()
		newTemplate.Parent = gamepasses

		newTemplate.Main.Desc.Text = elem.Description
		newTemplate.Main.Title.Text = elem.Title
		newTemplate.Main.Icon.Image = elem.Icon
		newTemplate.Main.Buy.Move.Price.Text = "" .. elem.Price
		newTemplate.Main.UIGradient.Color = elem.Color
		newTemplate.Name = i

		trove[i] = Trove.new()

		ButtonsController:AnimateUIButton(newTemplate.Main.Buy, AnimationBasic)

		trove[i]:Connect(newTemplate.Main.Buy.MouseButton1Down, function()
			--apeleaza mtx
		end)
	end

	template:Destroy() ]]
end

function ShopController:setupTickets(trove)
	local tickets = self._shop.Store.ScrollingFrame.Cash

	local template = tickets.Template
	-- print("enters ShopController")

	Shop:observe("main", function(items)
		for i, v in tickets:GetChildren() do
			if v:IsA("Frame") and v.Name ~= "Template" then
				v:Destroy()
			end
		end

		for i, v in trove do
			v:Destroy()
		end
		warn(items)
		for i, elem in items.items do

			local newTemplate = template:Clone()
			newTemplate.Parent = tickets

			newTemplate.Main.Amount.Text = ShopConfig.Tickets[elem.name].Amount
			newTemplate.Main.Title.Text = elem.name
			newTemplate.Main.Icon.Image = elem.icon
			newTemplate.Main.Buy.Move.Price.Text = "" .. elem.price
			newTemplate.Name = i

			trove[i] = Trove.new()

			ButtonsController:AnimateUIButton(newTemplate.Main.Buy, AnimationBasic)

			trove[i]:Connect(newTemplate.Main.Buy.MouseButton1Down, function()
				--apeleaza mtx
				Store:promptProduct(elem.productId)
			end)
		end
	end)

	template.Parent = nil
end

function ShopController:setupPack(trove)
	--[[ local template = self._shop.Store.ScrollingFrame.ProPack

	for i, elem in ShopConfig.Packs do
		local newTemplate = template:Clone()
		newTemplate.Parent = self._shop.Store.ScrollingFrame

		newTemplate.Main.Desc.Text = elem.Description
		newTemplate.Main.Title.Text = elem.Title
		newTemplate.Main.TitleUp.Text = elem.Title
		newTemplate.Main.Buy.Move.Price.Text = "" .. elem.Price
		newTemplate.Name = i

		trove[i] = Trove.new()

		ButtonsController:AnimateUIButton(newTemplate.Main.Buy, AnimationBasic)

		trove[i]:Connect(newTemplate.Main.Buy.MouseButton1Down, function()
			--apeleaza mtx
		end)
	end

	template:Destroy() ]]
end

function ShopController:onInit() end

function ShopController:onStart()
	self._shop = UIController:GetUI("Shop")
	self._shop.Visible = false
	local close = self._shop.Store.Top.Main.Close
	local trove = {}
	trove["Tickets"] = {}
	self:setupPack(trove["Packs"])
	self:setupTickets(trove["Tickets"])
	self:setupGamepasses(trove["Passes"])

	trove["Close"] = Trove.new()
	ButtonsController:AnimateUIButton(close, AnimationBasic)

	trove["Close"]:Connect(close.MouseButton1Down, function()
		self._shop.Visible = false
	end)
end

return ShopController
