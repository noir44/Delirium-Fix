-- Delirium-Fix: unplug fridges and freezers so they draw no generator fuel.
-- Same idea as "Nick's Turn Off Fridges" by Nick (Workshop 3778868211,
-- NicksTurnOffFridges), rewritten here; do not enable both.
--
-- The plug state IS the container type (checked with javap on 42.21):
--   * IsoObject.getGeneratorPowerConsumption / couldBePoweredByGenerator and
--     IsoGenerator.updateFridgeFreezerItems look for "fridge"/"freezer";
--   * ItemContainer.isFreezer() is a plain string compare;
--   * ItemContainer.isFridge() falls back to the tile property IsFridge when
--     the type is not "fridge" - DF_FridgeTileProps clears that property on
--     tiles that also say container = fridge, where it is otherwise unreachable;
--   * ItemContainer.save/load write and read the type, and the MP object
--     stream uses the same code, so the rename persists and reaches clients.
-- So unplugging renames fridge -> fridgeoff, freezer -> freezeroff.
--
-- The chunk keeps a list of objects a generator can power, filled at load
-- from couldBePoweredByGenerator(). A fridge saved unplugged never enters it,
-- so plugging back in must add it there, otherwise no generator sees it until
-- the chunk reloads.
--
-- The auto-unplug policy is the only thing kept in object modData.

DelFixFridge = DelFixFridge or {}
local F = DelFixFridge

F.MODULE = "DelFixFridge"
F.OFF = { fridge = "fridgeoff", freezer = "freezeroff" }
F.ON = { fridgeoff = "fridge", freezeroff = "freezer" }
F.AUTO_KEY = "DelFix_FridgeAuto"
F.REACH = 3 -- tiles between player and fridge, checked on the server

local function containerType(obj, i)
    local c = obj:getContainerByIndex(i)
    return c and c:getType() or nil
end

function F.isFridgeObject(obj)
    if not obj then return false end
    for i = 0, obj:getContainerCount() - 1 do
        local t = containerType(obj, i)
        if t and (F.OFF[t] or F.ON[t]) then return true end
    end
    return false
end

function F.isUnplugged(obj)
    for i = 0, obj:getContainerCount() - 1 do
        local t = containerType(obj, i)
        if t and F.ON[t] then return true end
    end
    return false
end

-- Combo units have both a fridge and a freezer container.
function F.hasFridgePart(obj)
    for i = 0, obj:getContainerCount() - 1 do
        local t = containerType(obj, i)
        if t == "fridge" or t == "fridgeoff" then return true end
    end
    return false
end

-- Only where IsFridge cannot matter: a tile with container = fridge matches
-- the type string first. Butcher display cases (displaycasebutcher) are cold
-- only through IsFridge and are left alone.
function F.clearFridgeProperty(props)
    if not props then return false end
    if not props:has("IsFridge") then return false end
    if props:get("container") ~= "fridge" then return false end
    props:unset("IsFridge")
    return true
end

function F.applyObject(obj, unplugged)
    -- A modded fridge tile not in the boot list.
    F.clearFridgeProperty(obj:getProperties())
    local changed = false
    for i = 0, obj:getContainerCount() - 1 do
        local c = obj:getContainerByIndex(i)
        if c then
            local t = c:getType()
            if unplugged and F.OFF[t] then
                c:setType(F.OFF[t]); changed = true
            elseif not unplugged and F.ON[t] then
                c:setType(F.ON[t]); changed = true
            end
        end
    end
    -- Before the `changed` check: an MP client may get the renamed container
    -- from the object stream before the echo, the light still has to follow.
    if F.applyLight then F.applyLight(obj, unplugged) end
    if not changed then return false end

    local chunk = obj:getChunk()
    if chunk then
        if unplugged then
            chunk:removeObjectPoweredByGenerator(obj)
        else
            chunk:addObjectPoweredByGenerator(obj)
        end
    end
    return true
end

-- Multi-tile units are linked objects, each one draws power: toggle them all.
local function unitMembers(obj)
    local list = obj:getSpriteGridObjectsIncludingSelf(ArrayList.new())
    if not list or list:size() == 0 then return { obj } end
    local out = {}
    for i = 0, list:size() - 1 do out[#out + 1] = list:get(i) end
    return out
end
F.unitMembers = unitMembers

function F.toggleUnit(obj, unplugged)
    local changed = false
    for _, m in ipairs(unitMembers(obj)) do
        if F.isFridgeObject(m) then
            changed = F.applyObject(m, unplugged) or changed
        end
    end
    if changed then
        -- Generators in range recount the load now, not on their next pass.
        local sq = obj:getSquare()
        if sq then IsoGenerator.updateGenerator(sq) end
    end
    return changed
end

function F.isAuto(obj)
    if not obj or not obj:hasModData() then return false end
    return obj:getModData()[F.AUTO_KEY] == true
end

-- Kept on every member of the unit, so any of them answers.
function F.setAutoUnit(obj, auto)
    for _, m in ipairs(unitMembers(obj)) do
        -- Only on a change: a manual toggle calls this every time.
        if F.isFridgeObject(m) and F.isAuto(m) ~= auto then
            local md = m:getModData()
            if auto then md[F.AUTO_KEY] = true else md[F.AUTO_KEY] = nil end
            if isServer() then m:transmitModData() end
        end
    end
end

-- Only fridge/freezer containers count.
function F.isUnitEmpty(obj)
    for _, m in ipairs(unitMembers(obj)) do
        for i = 0, m:getContainerCount() - 1 do
            local c = m:getContainerByIndex(i)
            local t = c and c:getType()
            if t and (F.OFF[t] or F.ON[t]) and not c:isEmpty() then return false end
        end
    end
    return true
end

-- Decided only where the world is owned (server, or SP). A client's view only
-- triggers the check.
function F.evaluateAuto(obj)
    if not F.isAuto(obj) then return false end
    local want = F.isUnitEmpty(obj)
    if F.isUnplugged(obj) == want then return false end
    return F.toggleUnit(obj, want)
end

-- A manual toggle turns auto off.
function F.manualToggle(obj, unplugged)
    F.setAutoUnit(obj, false)
    return F.toggleUnit(obj, unplugged)
end

local function where(obj)
    local sq = obj:getSquare()
    if not sq then return nil end
    return { x = sq:getX(), y = sq:getY(), z = sq:getZ(), index = obj:getObjectIndex() }
end

function F.requestToggle(playerObj, obj, unplugged)
    local args = where(obj)
    if not args then return end
    if isClient() then
        args.unplugged = unplugged
        sendClientCommand(playerObj, F.MODULE, "toggle", args)
    else
        F.manualToggle(obj, unplugged)
    end
end

function F.requestSetAuto(playerObj, obj, auto)
    local args = where(obj)
    if not args then return end
    if isClient() then
        args.auto = auto
        sendClientCommand(playerObj, F.MODULE, "setauto", args)
    else
        F.setAutoUnit(obj, auto)
        F.evaluateAuto(obj)
    end
end

function F.requestAutoEval(playerObj, obj)
    local args = where(obj)
    if not args then return end
    if isClient() then
        sendClientCommand(playerObj, F.MODULE, "autoeval", args)
    else
        F.evaluateAuto(obj)
    end
end

-- index is a hint: the square's object list can shift between send and receive.
function F.findFridgeObject(square, index)
    if not square then return nil end
    local objs = square:getObjects()
    if index and index >= 0 and index < objs:size() then
        local o = objs:get(index)
        if F.isFridgeObject(o) then return o end
    end
    for i = 0, objs:size() - 1 do
        local o = objs:get(i)
        if F.isFridgeObject(o) then return o end
    end
    return nil
end

return F
