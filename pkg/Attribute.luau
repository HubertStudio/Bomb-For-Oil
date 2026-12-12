--!nonstrict
-- Attribute.lua
local Attribute = {}

function Attribute.new(instance, name, default)
    if instance:GetAttribute(name) == nil then
        instance:SetAttribute(name, default)
    end

    local self = {
        _instance = instance,
        _name = name,
    }

    return setmetatable(self, Attribute)
end

function Attribute:Get()
    return self._instance:GetAttribute(self._name)
end

function Attribute:Set(value)
    self._instance:SetAttribute(self._name, value)
end

function Attribute:Changed(callback)
    return self._instance:GetAttributeChangedSignal(self._name):Connect(function()
        callback(self:Get())
    end)
end

function Attribute:Update(callback)
    self:Set(callback(self:Get()))
end

Attribute.__index = function(self, key)
    if key == "Value" then
        return self._instance:GetAttribute(self._name)
    end

    return rawget(Attribute, key)
end

Attribute.__newindex = function(self, key, value)
    if key == "Value" then
        self._instance:SetAttribute(self._name, value)
        return
    end

    rawset(self, key, value)
end

return Attribute