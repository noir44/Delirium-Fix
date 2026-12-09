-- Delirium-Fix: True Music cassettes in radios (boombox) and car radios.
-- The server has only True Music Jukebox and cassette packs, the original
-- True Music (boomboxes, car decks) is not installed, so cassettes played only
-- in the jukebox. Rewritten here small, nothing copied from True Music.
--
-- Which devices take a cassette: those with the vanilla media slot for CDs
-- (DeviceData mediaType 0) that are not a TV and not the CD player. In vanilla
-- that is the "Premium Technologies" radio (Base.RadioRed). Cars get it in
-- about half the cases and always on Modern/Luxury models (server/Vehicles/
-- Vehicles.lua, createPartInventoryItem_Radio), so only some car radios play
-- tapes; swapping the radio with a screwdriver gives the car a deck.
--
-- Where the cassette is kept (full item type + play flag):
--   * radio item (in hands, in a bag): item modData;
--   * radio on the floor: vanilla puts a hidden IsoRadio next to the world
--     item (modData.RadioItemID). Kept on the item (it survives pickup) and
--     mirrored on the IsoRadio (transmitModData reaches clients; a world
--     item's modData does not). The mirror stores false for "empty", so it
--     wins over a stale client copy of the item;
--   * car radio: VehiclePart modData (transmitPartModData).
-- The server changes it (server/TrueMusicPatch/DF_TapeServer.lua), clients
-- play the sound themselves (client/TrueMusicPatch/DF_TapePlayer.lua).

DelFixTape = DelFixTape or {}
local T = DelFixTape

T.MODULE = "DelFixTape"
T.KEY_TAPE = "DFTape"
T.KEY_ON = "DFTapeOn"
T.REACH = 3 -- tiles from the player to a radio on the floor, checked on the server

-- Same rule as the jukebox (shared/Jukebox/Utility.lua, 42.20): the type has
-- "cassette" in it, is not a True Music device (TC*) and not packaging.
local NOT_A_TRACK = {
    CassetteStack = true, CassetteBox = true, CassetteCache = true, BlankCassette = true,
}

function T.isCassette(item)
    if not item or not instanceof(item, "InventoryItem") then return false end
    local t = item:getType()
    if not t or NOT_A_TRACK[t] or string.sub(t, 1, 2) == "TC" then return false end
    local simple = string.lower(t):gsub("%s+", ""):gsub("%-+", "")
    return string.find(simple, "cassette", 1, true) ~= nil
end

-- Sound name = item type without the module (the jukebox looks it up the same way).
function T.soundName(fullType)
    if not fullType then return nil end
    local dot = string.find(fullType, ".", 1, true)
    return dot and string.sub(fullType, dot + 1) or fullType
end

function T.hasSound(fullType)
    local name = T.soundName(fullType)
    return name ~= nil and GameSounds.getSound(name) ~= nil
end

function T.tapeName(fullType)
    if not fullType then return "" end
    return getItemNameFromFullType(fullType) or fullType
end

local function capableDeviceData(dd)
    return dd ~= nil and not dd:getIsTelevision() and dd:getMediaType() == 0
end

-- The world item a floor radio belongs to.
function T.linkedWorldItem(obj)
    local id = obj:getModData().RadioItemID
    local sq = obj:getSquare()
    if not id or not sq then return nil end
    local list = sq:getWorldObjects()
    for i = 0, list:size() - 1 do
        local wo = list:get(i)
        local item = wo:getItem()
        if item and item:getID() == id then return item end
    end
    return nil
end

-- The radio item behind any device, if there is one.
function T.deviceItem(deviceType, device)
    if deviceType == "InventoryItem" then return device end
    if deviceType == "IsoObject" then return T.linkedWorldItem(device) end
    if deviceType == "VehiclePart" then return device:getInventoryItem() end
    return nil
end

function T.isCapable(deviceType, device)
    if not device then return false end
    if deviceType == "VehiclePart" and not device:getInventoryItem() then return false end
    if not capableDeviceData(device:getDeviceData()) then return false end
    local item = T.deviceItem(deviceType, device)
    return not (item and item:getFullType() == "Base.CDplayer")
end

-- Returns tape full type (or nil) and the play flag.
function T.readState(deviceType, device)
    if not device then return nil, false end
    local md
    if deviceType == "IsoObject" then
        md = device:getModData()
        if md[T.KEY_TAPE] == nil then
            local item = T.linkedWorldItem(device)
            md = item and item:getModData() or nil
        end
    elseif deviceType == "InventoryItem" or deviceType == "VehiclePart" then
        md = device:getModData()
    end
    if not md then return nil, false end
    local tape = md[T.KEY_TAPE]
    if type(tape) ~= "string" or tape == "" then return nil, false end
    return tape, md[T.KEY_ON] == true
end

-- What to send the server so it finds the same device.
function T.deviceArgs(deviceType, device)
    if deviceType == "InventoryItem" then
        return { k = "inv", id = device:getID() }
    elseif deviceType == "IsoObject" then
        local sq = device:getSquare()
        if not sq then return nil end
        return {
            k = "obj", x = sq:getX(), y = sq:getY(), z = sq:getZ(),
            rid = device:getModData().RadioItemID, index = device:getObjectIndex(),
        }
    elseif deviceType == "VehiclePart" then
        local vehicle = device:getVehicle()
        if not vehicle then return nil end
        return { k = "veh", vid = vehicle:getId(), part = device:getId() }
    end
    return nil
end

-- Client side: ask for insert / eject / play. In SP the server file is loaded
-- in the same Lua and handles it directly.
function T.request(player, command, deviceType, device, extra)
    local args = T.deviceArgs(deviceType, device)
    if not args then return end
    if extra then
        for k, v in pairs(extra) do args[k] = v end
    end
    if isClient() then
        sendClientCommand(player, T.MODULE, command, args)
    elseif T.handleCommand then
        T.handleCommand(player, command, args)
    end
end

return T
