-- Delirium-Fix: client side of fridge unplugging - context menu, server echo,
-- auto-unplug trigger. See shared/FridgePatch/DF_FridgeCore.lua.

if isServer() then return end

require "Definitions/ContainerButtonIcons"
require "TimedActions/ISInventoryTransferAction"
require "FridgePatch/DF_FridgeCore"
require "FridgePatch/DF_FridgeAction"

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

-- Context menu: one entry pair per unit, not per tile.
local function isSameUnit(a, b)
    return a == b or a:isConnectedSpriteGridObject(b)
end

local function findUnits(worldobjects)
    local seen, units = {}, {}
    for _, wo in ipairs(worldobjects) do
        local sq = wo:getSquare()
        if sq and not seen[sq] then
            seen[sq] = true
            local objs = sq:getObjects()
            for i = 0, objs:size() - 1 do
                local o = objs:get(i)
                if F.isFridgeObject(o) then
                    local dup = false
                    for _, u in ipairs(units) do
                        if isSameUnit(u, o) then dup = true break end
                    end
                    if not dup then units[#units + 1] = o end
                end
            end
        end
    end
    return units
end

local function queue(playerObj, obj, mode, value)
    local sq = obj:getSquare()
    if sq and luautils.walkAdj(playerObj, sq) then
        ISTimedActionQueue.add(DFFridgeAction:new(playerObj, obj, mode, value))
    end
end

local function onToggle(worldobjects, obj, player)
    local playerObj = getSpecificPlayer(player)
    if playerObj then queue(playerObj, obj, "toggle", not F.isUnplugged(obj)) end
end

local function onSetAuto(worldobjects, obj, player)
    local playerObj = getSpecificPlayer(player)
    if playerObj then queue(playerObj, obj, "auto", not F.isAuto(obj)) end
end

local function onFillWorldObjectContextMenu(player, context, worldobjects, test)
    if test and ISWorldObjectContextMenu.Test then return true end
    local playerObj = getSpecificPlayer(player)
    if not playerObj or playerObj:getVehicle() then return end

    local units = findUnits(worldobjects)
    if isClient() then
        for i = #units, 1, -1 do
            if not SafeHouse.isSafehouseAllowLoot(units[i]:getSquare(), playerObj) then
                table.remove(units, i)
            end
        end
    end
    if #units == 0 then return end
    if test then return ISWorldObjectContextMenu.setTest() end

    for _, obj in ipairs(units) do
        local fridge = F.hasFridgePart(obj)
        local key
        if F.isUnplugged(obj) then
            key = fridge and "ContextMenu_DelFix_FridgePlugIn" or "ContextMenu_DelFix_FreezerPlugIn"
        else
            key = fridge and "ContextMenu_DelFix_FridgeUnplug" or "ContextMenu_DelFix_FreezerUnplug"
        end
        local opt = context:addOption(getText(key), worldobjects, onToggle, obj, player)
        opt.iconTexture = fridge and ContainerButtonIcons.fridge or ContainerButtonIcons.freezer

        -- No icon: the checkmark is drawn in the icon slot.
        local autoOpt = context:addOption(getText(fridge and "ContextMenu_DelFix_FridgeAuto"
            or "ContextMenu_DelFix_FreezerAuto"), worldobjects, onSetAuto, obj, player)
        local tip = ISWorldObjectContextMenu.addToolTip()
        tip.description = getText("ContextMenu_DelFix_FridgeAuto_Tip")
        autoOpt.toolTip = tip
        if F.isAuto(obj) then context:setOptionChecked(autoOpt, true) end
    end
end
Events.OnFillWorldObjectContextMenu.Add(onFillWorldObjectContextMenu)
