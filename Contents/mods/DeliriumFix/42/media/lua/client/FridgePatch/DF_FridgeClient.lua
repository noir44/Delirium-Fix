-- Delirium-Fix: client side of fridge unplugging - server echo,
-- auto-unplug trigger. Buttons: DF_FridgeLootButtons.lua. See shared/FridgePatch/DF_FridgeCore.lua.

if isServer() then return end

require "Definitions/ContainerButtonIcons"
require "TimedActions/ISInventoryTransferAction"
require "FridgePatch/DF_FridgeCore"

local F = DelFixFridge

-- Loot panel icons for the renamed types (titles: IGUI_ContainerTitle_<type>).
ContainerButtonIcons.fridgeoff = ContainerButtonIcons.fridgeoff or ContainerButtonIcons.fridge
ContainerButtonIcons.freezeroff = ContainerButtonIcons.freezeroff or ContainerButtonIcons.freezer

-- The server already changed the world; repeating it here re-titles an open
-- loot panel at once and fixes the light. Clients that load the chunk later
-- get the type from the object stream.
local function onServerCommand(module, command, args)
    if module ~= F.MODULE or command ~= "apply" then return end
    local sq = getSquare(args.x, args.y, args.z)
    if not sq then return end
    local obj = F.findFridgeObject(sq, args.index)
    if not obj then return end
    F.toggleUnit(obj, args.unplugged == true)
    ISInventoryPage.dirtyUI()
end
Events.OnServerCommand.Add(onServerCommand)

-- Auto-unplug: when "auto" and "empty" disagree with the plug state, ask the
-- server to re-check. The same unanswered ask is repeated at most every 10 s.
local ASK_INTERVAL = 10000
local asked = {}

function F.autoTick(obj)
    if not F.isAuto(obj) then return end
    local want = F.isUnitEmpty(obj)
    if F.isUnplugged(obj) == want then return end
    local sq = obj:getSquare()
    if not sq then return end
    local key = sq:getX() .. "," .. sq:getY() .. "," .. sq:getZ()
    local now = getTimestampMs()
    local prev = asked[key]
    if prev and prev.want == want and now - prev.at < ASK_INTERVAL then return end
    asked[key] = { want = want, at = now }
    F.requestAutoEval(getSpecificPlayer(0), obj)
end

-- Faster reaction when a player moves items by hand. Not the only path (crafting
-- from nearby containers, other players): the sweep in DF_FridgeLight covers the rest.
local originalPerform = ISInventoryTransferAction.perform
function ISInventoryTransferAction:perform()
    local src = self.srcContainer and self.srcContainer:getParent()
    local dst = self.destContainer and self.destContainer:getParent()
    originalPerform(self)
    if src and F.isFridgeObject(src) then F.autoTick(src) end
    if dst and dst ~= src and F.isFridgeObject(dst) then F.autoTick(dst) end
end
