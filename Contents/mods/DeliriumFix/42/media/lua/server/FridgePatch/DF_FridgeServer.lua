-- Delirium-Fix: server side of fridge unplugging (see shared/FridgePatch/DF_FridgeCore.lua).
-- The client sends what it wants; the server checks reach and safehouse
-- access, changes the world and tells every client the resulting state.

if not isServer() then return end

require "FridgePatch/DF_FridgeCore"

local F = DelFixFridge

local function log(msg) print("[DelFix] fridge: " .. tostring(msg)) end

local function resolve(command, args)
    local sq = getSquare(args.x, args.y, args.z)
    if not sq then
        log(command .. ": square not loaded " .. tostring(args.x) .. "," .. tostring(args.y) .. "," .. tostring(args.z))
        return nil
    end
    local obj = F.findFridgeObject(sq, args.index)
    if not obj then
        log(command .. ": no fridge at " .. tostring(args.x) .. "," .. tostring(args.y) .. "," .. tostring(args.z))
        return nil
    end
    return obj, sq
end

-- Same rule as looting: close enough and allowed in the safehouse.
local function allowed(player, sq)
    if math.floor(player:getZ()) ~= sq:getZ() then return false end
    local dx = player:getX() - (sq:getX() + 0.5)
    local dy = player:getY() - (sq:getY() + 0.5)
    if dx * dx + dy * dy > F.REACH * F.REACH then return false end
    return SafeHouse.isSafehouseAllowLoot(sq, player)
end

local function echo(args, obj)
    sendServerCommand(F.MODULE, "apply", {
        x = args.x, y = args.y, z = args.z, index = args.index,
        unplugged = F.isUnplugged(obj),
    })
end

local function onClientCommand(module, command, player, args)
    if module ~= F.MODULE then return end
    if command ~= "toggle" and command ~= "setauto" and command ~= "autoeval" then return end
    local obj, sq = resolve(command, args)
    if not obj then return end

    if command == "autoeval" then
        -- No choice made by the player: the server re-checks the rule itself.
        if F.evaluateAuto(obj) then echo(args, obj) end
        return
    end

    if not allowed(player, sq) then
        log(command .. " denied for " .. tostring(player:getUsername()) .. " at " .. sq:getX() .. "," .. sq:getY() .. "," .. sq:getZ())
        return
    end
    if command == "toggle" then
        if F.manualToggle(obj, args.unplugged == true) then echo(args, obj) end
    else
        F.setAutoUnit(obj, args.auto == true)
        F.evaluateAuto(obj)
        -- Always echo: the checkmark has to update even if the plug did not move.
        echo(args, obj)
    end
end

Events.OnClientCommand.Add(onClientCommand)
