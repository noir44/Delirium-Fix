-- Delirium-Fix: fridge buttons in the loot window, like the stove's Turn On/Off
-- (vanilla client/ISUI/LootWindow/Handlers/StoveToggle.lua). Two buttons on
-- the right of the controls bar under the container: Turn On/Off and
-- Auto-off. The controls bar re-arranges every frame, so titles follow the
-- state on their own. A gamepad gets the same two entries in its menu.

if isServer() then return end

require "ISUI/LootWindow/ISLootWindowObjectControlHandler"
require "ISUI/LootWindow/ISLootWindowContainerControls"
require "FridgePatch/DF_FridgeCore"
require "FridgePatch/DF_FridgeAction"

local F = DelFixFridge

local function isFridgeContainer(container)
    local t = container and container:getType()
    return t ~= nil and (F.OFF[t] ~= nil or F.ON[t] ~= nil)
end

local function visible(handler)
    if getCore():getGameMode() == "Tutorial" then return false end
    return isFridgeContainer(handler.container) and F.isFridgeObject(handler.object)
end

local function queue(handler, mode, value)
    local sq = handler.object:getSquare()
    if sq and luautils.walkAdj(handler.playerObj, sq) then
        ISTimedActionQueue.add(DFFridgeAction:new(handler.playerObj, handler.object, mode, value))
    end
end

-- Turn On / Turn Off: vanilla strings, as on the stove.
DFFridgeLootToggle = ISLootWindowObjectControlHandler:derive("DFFridgeLootToggle")

local function toggleTitle(obj)
    return getText(F.isUnplugged(obj) and "ContextMenu_Turn_On" or "ContextMenu_Turn_Off")
end

function DFFridgeLootToggle:shouldBeVisible()
    return visible(self)
end

function DFFridgeLootToggle:getControl()
    self.control = self:getButtonControl(toggleTitle(self.object))
    return self.control
end

function DFFridgeLootToggle:handleJoypadContextMenu(context)
    local option = self:addJoypadContextMenuOption(context, toggleTitle(self.object))
    option.iconTexture = ContainerButtonIcons[self.container:getType()]
end

function DFFridgeLootToggle:perform()
    queue(self, "toggle", not F.isUnplugged(self.object))
end

function DFFridgeLootToggle:new()
    local o = ISLootWindowObjectControlHandler.new(self)
    o.altColor = true
    return o
end

-- Auto-off: on / off.
DFFridgeLootAuto = ISLootWindowObjectControlHandler:derive("DFFridgeLootAuto")

local function autoTitle(obj)
    return getText(F.isAuto(obj) and "IGUI_DelFix_FridgeAutoOn" or "IGUI_DelFix_FridgeAutoOff")
end

function DFFridgeLootAuto:shouldBeVisible()
    return visible(self)
end

function DFFridgeLootAuto:getControl()
    self.control = self:getButtonControl(autoTitle(self.object))
    self.control:setTooltip(getText("IGUI_DelFix_FridgeAuto_Tip"))
    return self.control
end

function DFFridgeLootAuto:handleJoypadContextMenu(context)
    self:addJoypadContextMenuOption(context, autoTitle(self.object))
end

function DFFridgeLootAuto:perform()
    queue(self, "auto", not F.isAuto(self.object))
end

function DFFridgeLootAuto:new()
    local o = ISLootWindowObjectControlHandler.new(self)
    o.altColor = true
    return o
end

-- Right-side buttons are laid out right to left: Turn On/Off ends up rightmost.
ISLootWindowContainerControls.AddHandler(DFFridgeLootToggle, true)
ISLootWindowContainerControls.AddHandler(DFFridgeLootAuto, true)
