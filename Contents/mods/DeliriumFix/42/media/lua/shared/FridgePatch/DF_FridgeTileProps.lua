-- Delirium-Fix: clear IsFridge on fridge tiles so "fridgeoff" stops cooling.
-- ItemContainer.isFridge() (42.21, javap) returns true for type "fridge", and
-- otherwise for any container whose object's sprite has IsFridge. IsFridge
-- has no other reader in the engine and none in vanilla Lua; on a tile that
-- also says container = fridge it is never reached while the fridge is
-- plugged in. Sprite properties are not saved: once per boot, on the same
-- events as vanilla shared/Util/CustomTileProps.lua.

require "FridgePatch/DF_FridgeCore"

local F = DelFixFridge

-- Vanilla tiles with both IsFridge and container = fridge (list from Nick's
-- Turn Off Fridges, 42.19). clearFridgeProperty re-checks both, so a tile
-- that changes in an update is skipped.
local TILES = {
    "location_trailer_02_10", "location_trailer_02_11",
    "location_trailer_02_16", "location_trailer_02_17",
}
for _, i in ipairs({ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19,
        22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37,
        40, 41, 42, 43, 44, 45, 46, 47 }) do
    TILES[#TILES + 1] = "appliances_refrigeration_01_" .. i
end

local function sweep()
    local cleared = 0
    for _, name in ipairs(TILES) do
        -- getSprite creates an empty sprite for an unknown name; the property
        -- check then skips it.
        local sprite = IsoSpriteManager.instance:getSprite(name)
        if sprite and F.clearFridgeProperty(sprite:getProperties()) then
            cleared = cleared + 1
        end
    end
    print("[DelFix] fridge tiles: IsFridge cleared on " .. cleared .. "/" .. #TILES)
end

Events.OnGameStart.Add(sweep)
Events.OnServerStarted.Add(sweep)
