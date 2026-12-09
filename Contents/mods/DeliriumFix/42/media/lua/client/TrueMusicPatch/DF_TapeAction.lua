-- Delirium-Fix: timed action for cassettes in radios. No complete(): a client
-- timer whose perform() sends the request (server/TrueMusicPatch/DF_TapeServer.lua
-- decides; in SP it is applied directly). command: insert / eject / play.

if isServer() then return end

require "TimedActions/ISBaseTimedAction"
require "TrueMusicPatch/DF_Tape"

local T = DelFixTape

DFTapeAction = ISBaseTimedAction:derive("DFTapeAction")

function DFTapeAction:isValid()
    local tape, on = T.readState(self.deviceType, self.device)
    if self.command == "insert" then
        return tape == nil and self.cassette ~= nil
            and self.cassette:getContainer() == self.character:getInventory()
    elseif self.command == "eject" then
        return tape ~= nil
    elseif self.command == "play" then
        return tape ~= nil and on ~= self.on
    end
    return false
end

function DFTapeAction:update()
    if self.deviceType == "IsoObject" then
        self.character:faceThisObject(self.device)
    end
end

function DFTapeAction:start()
    if self.command ~= "play" then
        self:setActionAnim("Loot")
        self:setAnimVariable("LootPosition", "Mid")
    end
end

function DFTapeAction:stop()
    ISBaseTimedAction.stop(self)
end

function DFTapeAction:perform()
    local extra
    if self.command == "insert" then
        extra = { item = self.cassette:getID() }
    elseif self.command == "play" then
        extra = { on = self.on }
    end
    T.request(self.character, self.command, self.deviceType, self.device, extra)
    ISBaseTimedAction.perform(self)
end

-- arg: the cassette for insert, the wanted play flag for play.
function DFTapeAction:new(character, deviceType, device, command, arg)
    local o = ISBaseTimedAction.new(self, character)
    o.deviceType = deviceType
    o.device = device
    o.command = command
    if command == "insert" then o.cassette = arg end
    if command == "play" then o.on = arg == true end
    o.stopOnWalk = false
    o.stopOnRun = true
    o.ignoreHandsWounds = true
    if character:isTimedActionInstant() then
        o.maxTime = 1
    else
        o.maxTime = command == "play" and 10 or 30
    end
    return o
end
