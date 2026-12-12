--!nonstrict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local PetrolService = shared("PetrolService")
local TrainService = shared("TrainService")
local ClassService = shared("ClassService")
local Signal = shared("Signal")
local SpeedPassService = shared("SpeedPassService")
local NoBarrelFillPassService = shared("NoBarrelFillPassService")
local ns = Net.Server("Barrel")
local pickupBarrel = ns:Rpc("PickupBarrel")
local putdownBarrel = ns:Rpc("PutdownBarrel")
local sellBarrel = ns:Rpc("SellBarrel")
local stackBarrel = ns:Rpc("StackBarrel")
local sellStack = ns:Rpc("SellStack")
local BarrelConfig = shared("BarrelConfig")

local increaseBarrels  = shared("increaseBarrels")
local increaseBarrelReload  = shared("increaseBarrelReload")
local BarrelReloadConfig = shared("BarrelReloadConfig")

-- How near the stacker someone has to stand to put barrels on it: its
-- prompt's reach and a good deal over, for lag
local STACK_REACH = 45
-- The stacker in the map
local STACKER_TAG = "Stacker"
-- How often, in seconds, a fill under way looks at whether it has been called
-- off by an item taken out
local FILL_CHECK = 0.05

local BarrelService = {
    _barrelQuantity = {},

    -- The stacker by the train: the petrol in each barrel on it, the first
    -- put there first. One for everybody, as the tank and the dollars are.
    _stack = {},
    -- The map's Stacker model, once found (_mapStacker)
    _mapStackerModel = nil,

    -- Each player's own Barrel Size and Barrel Reload, bought in their upgrade
    -- tree like every perk there (the user, 11-11: "everything inside the
    -- upgrade tree is per player"): [player] = the level bought, and what it
    -- gives -- the petrol each of their barrels takes, the seconds a fill
    -- holds them at the tank. None bought: the configs' Init.
    _barrelLevel = {},
    _barrelAmount = {},
    _barrelReloadLevel = {},
    _barrelReloadTime = {},

    -- [player] = true while they are standing at the tank filling a barrel
    _reloading = {},
    -- [player] = what lets them go from the tank (_hold), while they are held
    _releases = {},

    -- Fired (player, payout, stacked) when a player sells at the train:
    -- `stacked`, how many barrels off the stacker went with the sale
    Sold = Signal.new(),
}

-- The petrol each of `player`'s barrels takes from the tank
function BarrelService:GetBarrelAmount(player: Player): number
    return self._barrelAmount[player] or BarrelConfig.Init
end

-- How long `player` stands at the tank filling a barrel, in seconds
function BarrelService:GetBarrelReloadTime(player: Player): number
    return self._barrelReloadTime[player] or BarrelReloadConfig.Init
end

--[=[
	Puts `player`'s barrel perks on them, for the clients: BarrelSize (the
	petrol a barrel takes) and BarrelReload (the seconds a fill takes) -- for
	the fill everyone sees them play, the bar over their hotbar, their tree's
	stats.
]=]
function BarrelService:_publish(player: Player)
    if player.Parent then
        player:SetAttribute("BarrelSize", self:GetBarrelAmount(player))
        player:SetAttribute("BarrelReload", self:GetBarrelReloadTime(player))
    end
end

-- The petrol on the stacker, all of it
function BarrelService:_stackedPetrol(): number
    local petrol = 0
    for _, amount in self._stack do
        petrol += amount
    end
    return petrol
end

--[=[
    Puts the stacker on workspace, for the clients: StackedPetrol, then
    StackedBarrels -- the count last, as it is what they draw from, the
    petrol already there for the sell prompt's price.
]=]
function BarrelService:_publishStack()
    workspace:SetAttribute("StackedPetrol", self:_stackedPetrol())
    workspace:SetAttribute("StackedBarrels", #self._stack)
end

--[=[
    The map's stacker: the model tagged Stacker in it -- else the model named
    Stacker in it, as the tag may sit on another copy (12-02: it was on
    Assets.TrainPanel.Stacker, the map's Base.Stacker had none), the same as
    every client finds it (StackerController). Kept once found, while it
    stays in the map.
]=]
function BarrelService:_mapStacker(): Model?
    local known = self._mapStackerModel
    if known and known:IsDescendantOf(workspace) then
        return known
    end
    local found = nil
    for _, stacker in CollectionService:GetTagged(STACKER_TAG) do
        if stacker:IsA("Model") and stacker:IsDescendantOf(workspace) then
            found = stacker
            break
        end
    end
    if not found then
        local named = workspace:FindFirstChild(STACKER_TAG, true)
        if named and named:IsA("Model") then
            found = named
        end
    end
    self._mapStackerModel = found
    return found
end

--[=[
    Where the stacker stands: the map's model tagged Stacker (the user, 12-02:
    "now the Stacker model is on the map and has Stacker tag"), the middle of
    it -- or, without one, under the TrainSell marker, or where
    Assets.TrainPanel has it. Nil with no stacker at all.
]=]
function BarrelService:_stackerPosition(): Vector3?
    local mapStacker = self:_mapStacker()
    if mapStacker then
        return (mapStacker:GetBoundingBox()).Position
    end
    for _, marker in CollectionService:GetTagged("TrainSell") do
        local own = marker:FindFirstChild("Stacker")
        if own and own:IsA("Model") then
            return own:GetPivot().Position
        end
    end
    local assets = ReplicatedStorage:FindFirstChild("Assets")
    local panel = assets and assets:FindFirstChild("TrainPanel")
    local stacker = panel and panel:FindFirstChild("Stacker")
    if stacker and stacker:IsA("Model") then
        return stacker:GetPivot().Position
    end
    return nil
end

-- Whether there is a stacker to put barrels on at all (the tutorial's stack
-- step is passed by without one): one in the map, the only kind every
-- client builds (StackerController) -- never Assets.TrainPanel's, which
-- nothing puts out since 12-02
function BarrelService:HasStacker(): boolean
    return self:_mapStacker() ~= nil
end

function BarrelService:IncreaseBarrels()
increaseBarrels(self)
end

function BarrelService:IncreaseBarrelReload()
    increaseBarrelReload(self)
end

--[=[
	Holds a player still, and gives back the function that releases them.

	Filling a barrel takes time and the player spends it standing at the tank, so
	the wait costs them the walk they would otherwise be making. Done on the
	server: a client that simply declined to freeze itself would otherwise get
	the barrel for nothing.
]=]
function BarrelService:_hold(player, humanoid: Humanoid)
    humanoid.WalkSpeed = 0
    humanoid.JumpPower = 0
    humanoid.UseJumpPower = true

    -- Every client shows them holding an empty barrel out in front while it
    -- fills, and lifts it overhead once it is full
    player:SetAttribute("BarrelFilling", true)

    local released = false
    local function release()
        if released then
            return
        end
        released = true
        if self._releases[player] == release then
            self._releases[player] = nil
        end
        self._reloading[player] = nil
        player:SetAttribute("BarrelFilling", nil)

        if not humanoid.Parent or humanoid.Health <= 0 then
            return
        end

        -- Restored from the perks rather than from what it was a moment ago:
        -- a Speed or Jump upgrade bought while standing here should not be
        -- undone by the release, and the attributes are what those perks set
        local speed = player:GetAttribute("Speed")
        local jump = player:GetAttribute("Jump")

        -- With the 2x Speed pass's doubled base under it, times the athletic
        -- class, the same way the perk is applied elsewhere (UpgradeTreeService)
        humanoid.WalkSpeed = ((if type(speed) == "number" then speed else 16) + SpeedPassService:BaseBonus(player))
            * ClassService:GetMultiplier(player, "Speed")
        humanoid.JumpPower = if type(jump) == "number" then jump else 50
    end
    -- Kept, so a fill that goes wrong part way still lets them go (onStart)
    self._releases[player] = release
    return release
end

function BarrelService:onInit()
    -- Keyed by player, so they have to be dropped with them or they hold the
    -- instance for the life of the server
    Players.PlayerRemoving:Connect(function(player)
        self._reloading[player] = nil
        self._releases[player] = nil
        self._barrelQuantity[player] = nil
        self._barrelLevel[player] = nil
        self._barrelAmount[player] = nil
        self._barrelReloadLevel[player] = nil
        self._barrelReloadTime[player] = nil
    end)

    -- The stacker, empty, so no client reads it as nil
    self:_publishStack()

    -- Everyone's starting barrel, on them as they join, so no client reads
    -- it as nil
for _, player in Players:GetPlayers() do
        self:_publish(player)
    end
    Players.PlayerAdded:Connect(function(player)
        self:_publish(player)
    end)
end

function BarrelService:onStart()
    -- A fill that errors part way must never leave them held at the tank with
    -- BarrelFilling on and _reloading set -- every fill after it refused, the
    -- tank shut on their screen for good (the user, 12-11: "suddenly i
    -- couldnt fill the barrels anymore ... This should never happen again!").
    -- So it runs protected, and is let go of whatever happened.
    local fillBarrel
    pickupBarrel:OnRequest(function(user)
        local ok, result = pcall(fillBarrel, user)
        if ok then
            return result
        end
        warn("BarrelService: a barrel fill went wrong:", result)
        local player = toPlayer(user)
        if player then
            local release = self._releases[player]
            if release then
                pcall(release)
            end
            self._reloading[player] = nil
            player:SetAttribute("BarrelFilling", nil)
        end
        return false
    end)

    fillBarrel = function(user)
        local player = toPlayer(user)
        if not player then return false end

        -- A refusal, named where it is made: the client only hears "no"
        local function refuse(_reason: string): boolean
            return false
        end

        if player:GetAttribute("Barrel") then return refuse("already carrying a barrel") end

        -- Already filling one. Without this, spamming the prompt would start
        -- several fills at once and each would hand over a barrel.
        if self._reloading[player] then return refuse("already filling one") end

        local character = player.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if not humanoid or humanoid.Health <= 0 then return refuse("no living character") end

        -- The hands go on the barrel, so none is filled with an item in them.
        -- The prompt is only offered with empty hands (PromptHighlightController);
        -- this is for whatever gets past it.
        if character:FindFirstChildOfClass("Tool") then return refuse("an item in hand") end

        -- An empty tank is refused up front, before the player is held still
        -- for a fill that could never give them anything. Checked again after
        -- the wait, since someone else may empty it meanwhile.
        if (workspace:GetAttribute("TankPetrol") or 0) <= 0 then
            return refuse("the tank is empty")
        end

        -- With the No Barrel Fill pass there is no fill: no standing at the
        -- tank, no wait -- the barrel is over their head the moment they ask.
        -- Nothing below yields for them, so a second ask finds it in hand.
        local release = function() end
        if not NoBarrelFillPassService:Owns(player) then
            self._reloading[player] = true
            release = self:_hold(player, humanoid)

            -- Taking an item out calls the fill off at once: no barrel, and
            -- no oil taken from the tank (the user, 12-04, asked for it over
            -- the barrel arriving with the item still in hand). Only equipping
            -- a hotbar item puts a Tool in a character.
            local calledOff = false
            local handsWatch = character.ChildAdded:Connect(function(child)
                if child:IsA("Tool") then
                    calledOff = true
                end
            end)

            -- The reply is what the client waits on: it re-enables the prompt and
            -- shows the barrel only when this returns, so the fill time is felt
            -- rather than merely counted
            local remaining = self:GetBarrelReloadTime(player)
            while remaining > 0 and not calledOff do
                remaining -= task.wait(math.min(remaining, FILL_CHECK))
            end
            handsWatch:Disconnect()

            -- The player's own doing, so nothing is warned
            if calledOff then
                release()
                return false
            end
        end

        -- Everything is checked again on the far side of the wait. Several
        -- seconds is long enough to die, leave, or be handed a barrel another
        -- way -- and the tank may have been emptied by someone else meanwhile.
        if not player.Parent or not humanoid.Parent or humanoid.Health <= 0 then
            release()
            return refuse("left or died while it filled")
        end

        if player:GetAttribute("Barrel") then
            release()
            return refuse("was handed a barrel while it filled")
        end

        -- The strong man lifts several whole barrels at once: Class3's
        -- Multiplicator is how many (2 = two barrels, each a normal barrel full)
        local count = math.max(1, math.floor(ClassService:GetMultiplier(player, "Barrels")))

        -- Taken last, so a fill that is refused here does not drain the tank.
        -- Each barrel takes this player's own Barrel Size.
        local amount = self:GetBarrelAmount(player)
        local petrol = PetrolService:RemovePetrol(amount * count)
        if petrol == nil then
            release()
            return refuse(("the tank has no petrol to give (wanted %s, tank holds %s)"):format(
                tostring(amount * count),
                tostring(workspace:GetAttribute("TankPetrol"))
            ))
        end

        -- A tank too low to fill them all only fills as many as it can
        if amount > 0 then
            count = math.clamp(math.ceil(petrol / amount), 1, count)
        end

        self._barrelQuantity[player] = petrol

        -- Whatever of theirs was stacked or sold before, this one was not:
        -- only a barrel stacked (StackBarrel) or sold (SellBarrel) has these,
        -- when it goes
        player:SetAttribute("BarrelStackedTo", nil)
        player:SetAttribute("BarrelSoldTo", nil)

        -- Set before Barrel, so it has arrived by the time clients see Barrel and
        -- build the stack over the player's head
player:SetAttribute("BarrelCount", count)
        -- How much petrol is in hand, so clients can show what selling it pays
        player:SetAttribute("BarrelPetrol", petrol)
        player:SetAttribute("Barrel", true)
        -- Hands full: read by anything that needs to know the player is carrying
        -- something, whatever it happens to be
        player:SetAttribute("Carry", true)

        release()

        return true
    end

    putdownBarrel:OnRequest(function(user)
        local player = toPlayer(user)
        if not player or not player:GetAttribute("Barrel") then return false end
        -- A barrel in hand always goes down, whatever it holds: one with no
        -- petrol on record was refused before and stuck in hand for good,
        -- the tank shut for them (_refreshFill on the client)
        local petrol = self._barrelQuantity[player] or 0
        if petrol > 0 then
            PetrolService:AddPetrol(petrol)
        end

        

        self._barrelQuantity[player] = 0

        player:SetAttribute("Barrel", false)
        player:SetAttribute("BarrelCount", nil)
        player:SetAttribute("BarrelPetrol", nil)
        player:SetAttribute("Carry", nil)


        return true
    end)

    --[=[
        The barrels in hand sold, at the train's Sell prompt: onto the train,
        on its next free slots (TrainService:AddCargo). The stacker's are
        sold by its own button now (SellStack; the user, 12-02: "all this
        selling ... should happen only after the button is pressed").
    ]=]
    sellBarrel:OnRequest(function(user)
        local player = toPlayer(user)
        if not player then return end

        local carried = if player:GetAttribute("Barrel") then (self._barrelQuantity[player] or 0) else 0
        if carried <= 0 then return end

        local payout = TrainService:SellPetrol(carried, player)
        if payout == nil then
            return
        end

        local count = math.max(1, math.floor(tonumber(player:GetAttribute("BarrelCount")) or 1))
        self._barrelQuantity[player] = 0
        -- Where on the train they went, before the barrels go, so every client
        -- throws them onto those slots (cleared at their next fill)
        player:SetAttribute("BarrelStackedTo", nil)
        player:SetAttribute("BarrelSoldTo", TrainService:GetCargo() + 1)
        player:SetAttribute("Barrel", false)
        player:SetAttribute("BarrelCount", nil)
        player:SetAttribute("BarrelPetrol", nil)
        player:SetAttribute("Carry", nil)
        TrainService:AddCargo(count)
        -- The tutorial's sale steps (TutorialService): the barrels in hand
        -- alone, none of the stacker's with them
        self.Sold:Fire(player, payout, 0)
        return payout
    end)

    --[=[
        The stacker's barrels sold, at its SELL button: every one, onto the
        train's next free slots (TrainService:AddCargo). Nil when there are
        none, or no train in to buy them.
    ]=]
    sellStack:OnRequest(function(user)
        local player = toPlayer(user)
        if not player then return end

        local count = #self._stack
        if count <= 0 then return end

        local payout = TrainService:SellPetrol(self:_stackedPetrol(), player)
        if payout == nil then
            return
        end

        -- Who sold them and where on the train they went, before they go, for
        -- the clients to show it: risen into those slots, the seller's "+$"
        workspace:SetAttribute("StackSoldBy", player.UserId)
        workspace:SetAttribute("StackSoldTo", TrainService:GetCargo() + 1)
        table.clear(self._stack)
        self:_publishStack()
        TrainService:AddCargo(count)
        -- The tutorial's sale step (TutorialService): a sale with the stacker's
        -- barrels in it
        self.Sold:Fire(player, payout, count)
        return payout
    end)

    --[=[
        The barrels in hand put on the stacker: each its share of their
        petrol, on the next free places -- as many as anyone likes (the user,
        12-02: "let the player stack as many barrel on it"). False when
        refused.
    ]=]
    stackBarrel:OnRequest(function(user)
        local player = toPlayer(user)
        if not player then return false end

        local function refuse(_reason: string): boolean
            return false
        end

        -- None through the tutorial (TutorialService): its barrels go straight
        -- onto the train (the user, 12-02)
        if workspace:GetAttribute("TutorialLockStack") == true then return refuse("held back by the tutorial") end
        if player:GetAttribute("Barrel") ~= true then return refuse("no barrel in hand") end
        local petrol = self._barrelQuantity[player] or 0
        if petrol <= 0 then return refuse("the barrel is empty") end

        local count = math.max(1, math.floor(tonumber(player:GetAttribute("BarrelCount")) or 1))

        local character = player.Character
        local root = character and character.PrimaryPart
        local stacker = self:_stackerPosition()
        if stacker and root and (root.Position - stacker).Magnitude > STACK_REACH then
            return refuse("too far from the stacker")
        end

        local first = #self._stack + 1
        for _ = 1, count do
            table.insert(self._stack, petrol / count)
        end
        self._barrelQuantity[player] = 0

        -- Where they went, before the barrels go, so every client throws them
        -- onto those places (cleared at their next fill)
        player:SetAttribute("BarrelSoldTo", nil)
        player:SetAttribute("BarrelStackedTo", first)
        player:SetAttribute("Barrel", false)
        player:SetAttribute("BarrelCount", nil)
        player:SetAttribute("BarrelPetrol", nil)
        player:SetAttribute("Carry", nil)

        self:_publishStack()
        return true
    end)
end

return BarrelService