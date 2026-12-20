-- ====================================================================
-- Delirium-Fix: Distillery & Biofuel Framework (DistilleryAndBiofuel,
-- Workshop 3721068590) no longer slows down map loading on the server
--
-- The mod runs IDBFS.getObjectType for every object of every square that
-- loads. For an object it has nothing to do with, that means reading the
-- sprite name seven times, creating an empty modData table and searching the
-- whole list of active mods for UsefulBarrelsMP. With players driving fast
-- this took most of the server's main thread (JFR, 2026-12-20).
--
-- 1. isModActive remembers its answer: the mod list is fixed once Lua runs.
-- 2. getObjectType returns nil at once for unrelated objects and calls the
--    original for everything that could be a press, barrel, still, etc.
--
-- The mod's behaviour and saved data stay the same. Its "New Worlds" branch
-- (another mod id) recognises drums differently and has its own fast check,
-- so it is left alone.
--
-- In server/ on purpose: shared/ of every mod is loaded by now, and no
-- square loads before Lua is done.
-- ====================================================================

if isClient() then return end

-- Corner sprite of the biofuel dispenser; IDBFS_Tiles.lua compares with the
-- same literal, it is not in IDBFS.Tiles.
local DISPENSER_ANCHOR = "industry_02_53"
local DISPENSER_MARKER = "biofuelDispenser"
local GROUPS = { "press", "barrel", "drum", "still", "tank", "tanker" }

local function isActive(id)
    local mods = getActivatedMods()
    return mods:contains(id) or mods:contains("\\" .. id)
end

local function install()
    if not IDBFS or not isActive("DistilleryAndBiofuel") or isActive("DistilleryAndBiofuelNewWorlds") then
        return
    end

    local compat = IDBFS.Compatibility
    local originalGetObjectType = IDBFS.getObjectType
    local getSpriteName = IDBFS.getSpriteName
    if not compat or not compat.isModActive or not originalGetObjectType or not getSpriteName or not IDBFS.Tiles then
        print("[DelFix] Distillery & Biofuel has changed, map loading patch NOT applied")
        return
    end
    -- Already wrapped (this file was reloaded).
    if IDBFS.DelFixGetObjectType == originalGetObjectType then return end

    -- Nothing in the mod changes IDBFS.Tiles after its file is loaded.
    local knownSprites = { [DISPENSER_ANCHOR] = true }
    for _, name in ipairs(GROUPS) do
        local group = IDBFS.Tiles[name]
        if not group then
            print("[DelFix] Distillery & Biofuel has no tile group " .. name .. ", map loading patch NOT applied")
            return
        end
        for sprite in pairs(group) do
            knownSprites[sprite] = true
        end
    end

    local originalIsModActive = compat.isModActive
    local activeById = {}
    compat.isModActive = function(modID)
        if not modID then return originalIsModActive(modID) end
        local known = activeById[modID]
        if known ~= nil then return known end
        local active = originalIsModActive(modID)
        -- The original also answers false when the mod list could not be read;
        -- that answer must not stick.
        if active or (getActivatedMods and pcall(getActivatedMods)) then
            activeById[modID] = active
        end
        return active
    end

    local function fastGetObjectType(obj)
        if not obj or not obj.hasModData then return originalGetObjectType(obj) end
        local sprite = getSpriteName(obj)
        if sprite and knownSprites[sprite] then return originalGetObjectType(obj) end
        -- Parts of a dispenser have ordinary sprites and are known by modData.
        -- hasModData first: getModData would create an empty table.
        if obj:hasModData() and obj:getModData().IDBFSCompositeMarker == DISPENSER_MARKER then
            return originalGetObjectType(obj)
        end
        return nil
    end
    IDBFS.getObjectType = fastGetObjectType
    IDBFS.DelFixGetObjectType = fastGetObjectType

    print("[DelFix] Distillery & Biofuel: map loading patch applied")
end

install()
