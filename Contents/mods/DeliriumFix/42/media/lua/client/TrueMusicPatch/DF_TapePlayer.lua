-- Delirium-Fix: plays cassettes on this client (see shared/TrueMusicPatch/DF_Tape.lua).
-- Every client finds playing decks near its player and plays them itself:
--   * car radios: vehicles of the cell, part "Radio";
--   * radios on the floor and map radios: the cell's static updater list,
--     where every IsoWaveSignal registers itself (IsoWaveSignal.addToWorld);
--   * radios in the hands / on the back of local players;
--   * radios held by other players: list from the server, because only the
--     owner knows whether his radio is switched on (the owner announces it).
-- A deck plays while it has a tape, the play flag is set and the radio is on
-- (vanilla turns radios off without power / batteries). The tape loops
-- (auto-reverse); a listener who walks up hears it from the start.
-- Sound: own emitter, not 3D, volume = radio volume x distance falloff, like
-- the jukebox does (shared/Jukebox/Sound.lua). The radio's own static/speech
-- is muted while the tape plays.

if isServer() then return end

require "TrueMusicPatch/DF_Tape"

local T = DelFixTape

local RANGE = 20           -- tiles at which a tape fades out
local CAR_OUTSIDE = 0.6    -- a car deck heard from outside the car
local SCAN_TICKS = 30      -- rescan the world twice a second or so
local START_GRACE = 120    -- ticks before a silent new sound counts as ended

local sources = {}         -- key -> source, from the last scan
local playing = {}         -- key -> { emitter, id, tape, dd }
local remoteHeld = {}      -- onlineID -> { t = tape, v = volume }
local lastAnnounce = {}    -- local player index -> "tape|volume" sent to the server
local badTape = {}         -- tapes with no sound, reported once
local tick = 0

local function sourcePos(src)
    local o = src.obj
    if src.kind == "obj" then
        local sq = o:getSquare()
        if not sq then return nil end
        return sq:getX() + 0.5, sq:getY() + 0.5, sq:getZ()
    end
    return o:getX(), o:getY(), o:getZ()
end

local function near(x, y, lx, ly)
    local dx, dy = x - lx, y - ly
    return dx * dx + dy * dy < (RANGE + 5) * (RANGE + 5)
end

local function heldRadio(player)
    -- Same places the vanilla radio window accepts (ISRadioWindow:update).
    local slots = { player:getPrimaryHandItem(), player:getSecondaryHandItem(), player:getClothingItem_Back() }
    for i = 1, 3 do
        local item = slots[i] -- may be nil: no ipairs here
        if item and instanceof(item, "Radio") then
            local dd = item:getDeviceData()
            local tape, on = T.readState("InventoryItem", item)
            if tape and on and dd and dd:getIsTurnedOn() and T.isCapable("InventoryItem", item) then
                return item, tape, dd
            end
        end
    end
    return nil
end

-- MP: tell the server what the local players hold, on change only.
local function announce(pn, tape, volume)
    if not isClient() then return end
    local v = volume and math.floor(volume * 10 + 0.5) / 10 or nil
    local key = tape and (tape .. "|" .. tostring(v)) or ""
    if lastAnnounce[pn] == key then return end
    lastAnnounce[pn] = key
    local player = getSpecificPlayer(pn)
    if not player then return end
    sendClientCommand(player, T.MODULE, "held", { t = tape, v = v })
end

local function scan()
    local found = {}
    local listener = getSpecificPlayer(0)
    if not listener then return found end
    local lx, ly = listener:getX(), listener:getY()

    -- Car radios.
    local vehicles = getCell():getVehicles():toArray()
    for _, vehicle in ipairs(vehicles) do
        if near(vehicle:getX(), vehicle:getY(), lx, ly) then
            local part = vehicle:getPartById("Radio")
            local dd = part and part:getDeviceData()
            if dd and dd:getIsTurnedOn() then
                local tape, on = T.readState("VehiclePart", part)
                if tape and on and T.isCapable("VehiclePart", part) then
                    found["v" .. vehicle:getId()] = { kind = "veh", obj = vehicle, tape = tape, dd = dd, vehicle = vehicle }
                end
            end
        end
    end

    -- Radios standing in the world.
    local objects = getCell():getStaticUpdaterObjectList()
    for i = 0, objects:size() - 1 do
        local o = objects:get(i)
        if instanceof(o, "IsoWaveSignal") and near(o:getX(), o:getY(), lx, ly) then
            local dd = o:getDeviceData()
            local sq = o:getSquare()
            if dd and sq and dd:getIsTurnedOn() then
                local tape, on = T.readState("IsoObject", o)
                if tape and on and T.isCapable("IsoObject", o) then
                    found["o" .. sq:getX() .. "," .. sq:getY() .. "," .. sq:getZ() .. "," .. tostring(o:getModData().RadioItemID)] =
                        { kind = "obj", obj = o, tape = tape, dd = dd }
                end
            end
        end
    end

    -- In the hands of local players.
    for pn = 0, getNumActivePlayers() - 1 do
        local player = getSpecificPlayer(pn)
        local item, tape, dd = nil, nil, nil
        if player and not player:isDead() then
            item, tape, dd = heldRadio(player)
        end
        if item then
            found["p" .. pn] = { kind = "player", obj = player, tape = tape, dd = dd }
            announce(pn, tape, dd:getDeviceVolume())
        else
            announce(pn, nil)
        end
    end

    -- In the hands of other players.
    for id, entry in pairs(remoteHeld) do
        local player = getPlayerByOnlineID(id)
        if player and not player:isLocalPlayer() and not player:isDead()
            and near(player:getX(), player:getY(), lx, ly) then
            found["r" .. tostring(id)] = { kind = "player", obj = player, tape = entry.t, volume = entry.v }
        end
    end
    return found
end

local function stop(key)
    local p = playing[key]
    playing[key] = nil
    if not p then return end
    p.emitter:stopSound(p.id)
    -- Radio sound was muted: drop its emitter, vanilla starts it again with the right volume.
    if p.dd and p.dd:getEmitter() then p.dd:cleanSoundsAndEmitter() end
end

local function start(src, x, y, z)
    local name = T.soundName(src.tape)
    local sound = name and GameSounds.getSound(name)
    local clip = sound and sound:getRandomClip()
    if not clip then
        if not badTape[src.tape] then
            badTape[src.tape] = true
            print("[DelFix] tape: no sound for " .. tostring(src.tape))
        end
        return nil
    end
    local emitter = IsoWorld.instance:getFreeEmitter(x, y, z)
    if not emitter then return nil end
    local id = emitter:playClip(clip, nil)
    if not id or id == 0 then return nil end
    emitter:set3D(id, false)
    emitter:setVolume(id, 0)
    emitter:tick()
    return { emitter = emitter, id = id, tape = src.tape, dd = src.dd, started = tick }
end

local function volumeFor(src, x, y, z, listener)
    local dv = src.dd and src.dd:getDeviceVolume() or src.volume or 0.5
    if src.vehicle and listener:getVehicle() == src.vehicle then return dv end
    local dx, dy = x - listener:getX(), y - listener:getY()
    local d = math.sqrt(dx * dx + dy * dy) + math.abs(z - listener:getZ()) * 4
    if d >= RANGE then return 0 end
    local f = (RANGE - d) / RANGE
    f = f * f
    if src.vehicle then f = f * CAR_OUTSIDE end
    return dv * f
end

local function onTick()
    tick = tick + 1
    if tick % SCAN_TICKS == 0 then sources = scan() end

    for key in pairs(playing) do
        if not sources[key] then stop(key) end
    end

    local listener = getSpecificPlayer(0)
    if not listener then return end
    for key, src in pairs(sources) do
        local x, y, z = sourcePos(src)
        if x then
            local p = playing[key]
            -- A fresh sound may not report playing for a moment (FMOD starts it later).
            local ended = p and tick - p.started > START_GRACE and not p.emitter:isPlaying(p.id)
            if p and (p.tape ~= src.tape or ended) then
                -- Other tape, or the end of the tape: start again.
                stop(key)
                p = nil
            end
            if not p then
                p = start(src, x, y, z)
                playing[key] = p
            end
            if p then
                p.emitter:setPos(x, y, z)
                p.emitter:setVolume(p.id, volumeFor(src, x, y, z, listener))
                p.emitter:tick()
                local radio = src.dd and src.dd:getEmitter()
                if radio then radio:setVolumeAll(0) end
            end
        end
    end
end
Events.OnTick.Add(onTick)

-- The list of held radios from the server. Asked again until it arrives
-- (a request sent too early at connect can get lost).
local gotList = not isClient()
local asks = 0

local function onServerCommand(module, command, args)
    if module ~= T.MODULE then return end
    if command == "held" then
        if args.id == nil then return end
        if type(args.t) == "string" then
            remoteHeld[args.id] = { t = args.t, v = tonumber(args.v) or 0.5 }
        else
            remoteHeld[args.id] = nil
        end
    elseif command == "heldall" then
        gotList = true
        remoteHeld = {}
        for id, entry in pairs(args.list or {}) do
            if type(entry) == "table" and type(entry.t) == "string" then
                remoteHeld[id] = { t = entry.t, v = tonumber(entry.v) or 0.5 }
            end
        end
    end
end
Events.OnServerCommand.Add(onServerCommand)

local function askList()
    if gotList or asks >= 12 then return end
    local player = getSpecificPlayer(0)
    if not player then return end
    asks = asks + 1
    sendClientCommand(player, T.MODULE, "heldall", {})
end
Events.OnGameStart.Add(askList)
Events.EveryOneMinute.Add(askList)
