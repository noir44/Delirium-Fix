-- Delirium-Fix: timed action for fridge unplugging. No complete(): a client
-- timer whose perform() sends the request (the server decides, see
-- server/FridgePatch/DF_FridgeServer.lua; in SP it applies directly).
-- mode "toggle": value = wanted unplugged state; mode "auto": value = wanted
-- auto flag. A state that is already there makes the action invalid, so two
-- players clicking the same fridge do not undo each other.

if isServer() then return end

require "TimedActions/ISBaseTimedAction"
require "FridgePatch/DF_FridgeCore"

local F = DelFixFridge

DFFridgeAction = ISBaseTimedAction:derive("DFFridgeAction")

function DFFridgeAction:isValid()
    if self.object:getObjectIndex() == -1 or not F.isFridgeObject(self.object) then return false end
    if self.mode == "auto" then return F.isAuto(self.object) ~= self.value end
    return F.isUnplugged(self.object) ~= self.value
end

function DFFridgeAction:update()
    self.character:faceThisObject(self.object)
end

function DFFridgeAction:start()
end

function DFFridgeAction:stop()
    ISBaseTimedAction.stop(self)
end

function DFFridgeAction:perform()
    if self.mode == "auto" then
        F.requestSetAuto(self.character, self.object, self.value)
    else
        F.requestToggle(self.character, self.object, self.value)
    end
    ISInventoryPage.dirtyUI()
    ISBaseTimedAction.perform(self)
end

function DFFridgeAction:new(character, object, mode, value)
    local o = ISBaseTimedAction.new(self, character)
    o.object = object
    o.mode = mode
    o.value = value
    o.maxTime = character:isTimedActionInstant() and 1 or 15
    return o
end
