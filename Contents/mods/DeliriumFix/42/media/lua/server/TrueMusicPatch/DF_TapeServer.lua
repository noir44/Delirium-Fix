-- Delirium-Fix: server side of cassettes in radios (see shared/TrueMusicPatch/DF_Tape.lua).
-- Commands: insert (cassette from the player's inventory into the device),
-- eject (back into the inventory), play (play flag). Plus a list of radios
-- with a tape playing in somebody's hands, kept for the other clients, since
-- whether a held radio is switched on is known only to its owner.
-- Loaded in SP too (isClient() false): T.request calls T.handleCommand directly.

if isClient() then return end

require "TrueMusicPatch/DF_Tape"

local T = DelFixTape

local function log(msg) print("[DelFix] tape: " .. tostring(msg)) end

local function playerName(player)
    return player and tostring(player:getUsername()) or "?"
end

local function findFloorRadio(sq, args)
    local objs = sq:getObjects()
    if args.rid then
        for i = 0, objs:size() - 1 do
            local o = objs:get(i)
            if instanceof(o, "IsoWaveSignal") and o:getModData().RadioItemID == args.rid then return o end
        end
        return nil
    end
    local index = args.index
    if index and index >= 0 and index < objs:size() then
        local o = objs:get(index)
        if instanceof(o, "IsoWaveSignal") then return o end
    end
    return nil
end

local function nearSquare(player, sq)
    if math.floor(player:getZ()) ~= sq:getZ() then return false end
    local dx = player:getX() - (sq:getX() + 0.5)
    local dy = player:getY() - (sq:getY() + 0.5)
    return dx * dx + dy * dy <= T.REACH * T.REACH
end

-- Finds the device and returns a small handle: where to read, write and sync.
local function resolve(player, args)
    if args.k == "inv" then
        local radio = player:getInventory():getItemWithIDRecursiv(args.id)
        if not radio or not instanceof(radio, "Radio") then return nil, "no radio item " .. tostring(args.id) end
        return {
            deviceType = "InventoryItem", device = radio,
            write = function(tape, on)
                local md = radio:getModData()
                md[T.KEY_TAPE] = tape
                md[T.KEY_ON] = on or nil
            end,
            sync = function()
                if isServer() then syncItemModData(player, radio) end
            end,
        }
    elseif args.k == "obj" then
        local sq = getSquare(args.x, args.y, args.z)
        if not sq then return nil, "square not loaded" end
        local obj = findFloorRadio(sq, args)
        if not obj then return nil, "no radio at " .. args.x .. "," .. args.y .. "," .. args.z end
        if not nearSquare(player, sq) then return nil, "too far" end
        if not SafeHouse.isSafehouseAllowLoot(sq, player) then return nil, "safehouse" end
        return {
            deviceType = "IsoObject", device = obj,
            write = function(tape, on)
                -- The mirror keeps false for "empty", see DF_Tape.lua.
                local md = obj:getModData()
                md[T.KEY_TAPE] = tape or false
                md[T.KEY_ON] = on or false
                local item = T.linkedWorldItem(obj)
                if item then
                    local imd = item:getModData()
                    imd[T.KEY_TAPE] = tape
                    imd[T.KEY_ON] = on or nil
                end
            end,
            sync = function()
                if isServer() then obj:transmitModData() end
            end,
        }
    elseif args.k == "veh" then
        local vehicle = getVehicleById(args.vid)
        if not vehicle then return nil, "no vehicle " .. tostring(args.vid) end
        local part = vehicle:getPartById(args.part or "Radio")
        if not part or not part:getDeviceData() then return nil, "no radio part" end
        if player:getVehicle() ~= vehicle then
            local dx, dy = player:getX() - vehicle:getX(), player:getY() - vehicle:getY()
            if dx * dx + dy * dy > 25 then return nil, "too far from vehicle" end
        end
        return {
            deviceType = "VehiclePart", device = part,
            write = function(tape, on)
                local md = part:getModData()
                md[T.KEY_TAPE] = tape
                md[T.KEY_ON] = on or nil
            end,
            sync = function()
                if isServer() then vehicle:transmitPartModData(part) end
            end,
        }
    end
    return nil, "bad device kind " .. tostring(args.k)
end

local function doInsert(player, h, args)
    local tape = T.readState(h.deviceType, h.device)
    if tape then return "already has a tape" end
    if not T.isCapable(h.deviceType, h.device) then return "device takes no tapes" end
    local inv = player:getInventory()
    local cassette = inv:getItemWithIDRecursiv(args.item)
    if not T.isCassette(cassette) then return "not a cassette: " .. tostring(args.item) end
    if player:isEquipped(cassette) then return "cassette is equipped" end
    local fullType = cassette:getFullType()
    local container = cassette:getContainer()
    container:DoRemoveItem(cassette)
    sendRemoveItemFromContainer(container, cassette)
    h.write(fullType, true)
    h.sync()
    log(playerName(player) .. " inserted " .. fullType .. " (" .. h.deviceType .. ")")
end

local function doEject(player, h)
    local tape = T.readState(h.deviceType, h.device)
    if not tape then return "no tape" end
    h.write(nil, false)
    h.sync()
    local item = instanceItem(tape)
    if item then
        local inv = player:getInventory()
        inv:AddItem(item)
        sendAddItemToContainer(inv, item)
    else
        log("cannot create " .. tape .. ", tape lost")
    end
    log(playerName(player) .. " ejected " .. tape .. " (" .. h.deviceType .. ")")
end

local function doPlay(player, h, args)
    local tape, on = T.readState(h.deviceType, h.device)
    if not tape then return "no tape" end
    local want = args.on == true
    if on == want then return end
    h.write(tape, want)
    h.sync()
end

function T.handleCommand(player, command, args)
    if type(args) ~= "table" then return end
    local h, err = resolve(player, args)
    if not h then
        log(command .. " from " .. playerName(player) .. ": " .. tostring(err))
        return
    end
    if command == "insert" then
        err = doInsert(player, h, args)
    elseif command == "eject" then
        err = doEject(player, h)
    elseif command == "play" then
        err = doPlay(player, h, args)
    end
    if err then log(command .. " from " .. playerName(player) .. ": " .. err) end
end

-- Held radios: onlineID -> { t = tape full type, v = volume }. Only in MP.
local held = {}

local function sendHeld(id, entry)
    sendServerCommand(T.MODULE, "held", { id = id, t = entry and entry.t or nil, v = entry and entry.v or nil })
end

local function onClientCommand(module, command, player, args)
    if module ~= T.MODULE then return end
    if command == "insert" or command == "eject" or command == "play" then
        T.handleCommand(player, command, args)
    elseif command == "held" then
        -- Only the sender's own entry: the id comes from the connection, not from args.
        local id = player:getOnlineID()
        local entry = nil
        if type(args) == "table" and type(args.t) == "string" then
            entry = { t = args.t, v = tonumber(args.v) or 0.5 }
        end
        held[id] = entry
        sendHeld(id, entry)
    elseif command == "heldall" then
        sendServerCommand(player, T.MODULE, "heldall", { list = held })
    end
end

-- Owners that left without saying so.
local function prune()
    local online = {}
    local players = getOnlinePlayers()
    for i = 0, players:size() - 1 do
        online[players:get(i):getOnlineID()] = true
    end
    for id in pairs(held) do
        if not online[id] then
            held[id] = nil
            sendHeld(id, nil)
        end
    end
end

if isServer() then
    Events.OnClientCommand.Add(onClientCommand)
    Events.EveryOneMinute.Add(prune)
end
