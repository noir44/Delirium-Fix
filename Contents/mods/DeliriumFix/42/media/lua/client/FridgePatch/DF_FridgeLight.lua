-- Delirium-Fix: light of unplugged glass-door coolers, plus the auto-unplug poll.
--
-- Display coolers cast light and draw a lit "_on_" overlay sprite; both
-- follow square electricity, not the container type, so the rename does not
-- reach them (Nick's Turn Off Fridges, checked on 42.19). This file takes
-- both down by hand. Neither survives a reload (addToWorld rebuilds the light,
-- the first render re-installs the overlay), so a sweep near the player
-- re-applies them every ~2 s. The same sweep drives F.autoTick, so a fridge
-- emptied by crafting or by another player is noticed too.
--
-- Nulling the object's light source is the stable way:
-- checkLightSourceActive returns early on a null source.

if isServer() then return end

require "FridgePatch/DF_FridgeCore"

local F = DelFixFridge

-- What addLightSourceToWorld reads from the sprite properties.
local function lightProps(obj)
    local p = obj:getProperties()
    if not p or not (p:has("lightR") and p:has("lightG") and p:has("lightB")) then return nil end
    local r, g, b = tonumber(p:get("lightR")), tonumber(p:get("lightG")), tonumber(p:get("lightB"))
    if not (r and g and b) then return nil end
    local radius = 10
    if p:has("LightRadius") then
        local n = tonumber(p:get("LightRadius"))
        if n and n > 0 then radius = n end
    end
    return { r = r / 255, g = g / 255, b = b / 255, radius = radius }
end

local function near(a, b) return math.abs(a - b) < 0.02 end

-- A placed (moved) cooler may not hold a reference to the light on its
-- square. Drop lights there whose radius and colour match this sprite's own;
-- a ceiling lamp differs in both. Handled lights have radius 0 and no longer match.
local function removeMatchingSquareLight(obj)
    local props = lightProps(obj)
    local cell = getCell()
    local sq = obj:getSquare()
    if not props or not cell or not sq then return end
    local x, y, z = sq:getX(), sq:getY(), sq:getZ()
    for _ = 1, 4 do
        local ls = cell:getLightSourceAt(x, y, z)
        if not ls or ls:getRadius() ~= props.radius
                or not (near(ls:getR(), props.r) and near(ls:getG(), props.g) and near(ls:getB(), props.b)) then
            return
        end
        ls:setRadius(0)
        ls:setActive(false)
        cell:removeLamppost(x, y, z)
    end
end

local function removeLight(obj)
    local ls = obj:getLightSource()
    local cell = getCell()
    if ls and cell then
        local x, y, z = ls:getX(), ls:getY(), ls:getZ()
        -- Radius 0 casts nothing even if the source outlives the removal.
        ls:setRadius(0)
        ls:setActive(false)
        if cell:getLightSourceAt(x, y, z) == ls then
            cell:removeLamppost(x, y, z)
        else
            cell:removeLamppost(ls)
        end
        obj:setLightSource(nil)
    end
    removeMatchingSquareLight(obj)
end

local function addLight(obj)
    if obj:getLightSource() then return end
    local props = lightProps(obj)
    local cell = getCell()
    local sq = obj:getSquare()
    if not props or not cell or not sq then return end
    local ls = IsoLightSource.new(sq:getX(), sq:getY(), sq:getZ(), props.r, props.g, props.b, props.radius)
    ls:setActive(obj:checkObjectPowered())
    cell:addLamppost(ls)
    obj:setLightSource(ls)
end

-- The glow is a second sprite in the overlay slot; the engine fills the slot
-- only when it is empty. Occupy it with the object's own sprite at alpha 0 and
-- scale 0 (renderprep may restore alpha, never scale). Scale 0 also marks
-- "already done", so the sweep does not take a new instance every pass.
local function suppressOverlay(obj)
    local inst = obj:getOnOverlay()
    if inst and inst:getScaleX() == 0 then return end
    local sp = obj:getSprite()
    if not sp then return end
    obj:clearOnOverlay()
    inst = IsoSpriteInstance.get(sp)
    inst:SetAlpha(0)
    inst:SetTargetAlpha(0)
    inst:setScale(0, 0)
    obj:setOnOverlay(inst)
end

function F.applyLight(obj, unplugged)
    if unplugged then
        removeLight(obj)
        suppressOverlay(obj)
    else
        obj:clearOnOverlay()
        addLight(obj)
    end
end

local RADIUS = 15        -- squares around each local player
local noFridge = {}      -- "no fridge here", reset every minute (placed fridges)
local noFridgeSweeps = 0

local function sweepSquare(x, y, z)
    local key = x .. "," .. y .. "," .. z
    if noFridge[key] then return end
    local sq = getSquare(x, y, z)
    if not sq then return end -- not loaded yet: do not cache
    local objs = sq:getObjects()
    local found = false
    for i = 0, objs:size() - 1 do
        local o = objs:get(i)
        if F.isFridgeObject(o) then
            found = true
            if F.autoTick then F.autoTick(o) end
            if F.isUnplugged(o) then
                removeLight(o)
                suppressOverlay(o)
            end
        end
    end
    if not found then noFridge[key] = true end
end

local function sweep()
    noFridgeSweeps = noFridgeSweeps + 1
    if noFridgeSweeps >= 30 then
        noFridge = {}
        noFridgeSweeps = 0
    end
    for i = 0, getNumActivePlayers() - 1 do
        local p = getSpecificPlayer(i)
        if p then
            local px, py, pz = math.floor(p:getX()), math.floor(p:getY()), math.floor(p:getZ())
            for x = px - RADIUS, px + RADIUS do
                for y = py - RADIUS, py + RADIUS do
                    sweepSquare(x, y, pz)
                end
            end
        end
    end
end

-- Periodic: on LoadChunk the objects may not be in the world yet. LoadChunk
-- only makes the next pass come sooner.
local INTERVAL = 120 -- ticks, ~2 s
local counter = 0
local pending = false
local broken = false

-- A failing sweep is reported once and then stopped, not every 2 s.
Events.OnTick.Add(function()
    if broken then return end
    counter = counter + 1
    if not pending and counter < INTERVAL then return end
    counter = 0
    pending = false
    local ok, err = pcall(sweep)
    if not ok then
        broken = true
        print("[DelFix] fridge light sweep failed, stopped: " .. tostring(err))
    end
end)

Events.LoadChunk.Add(function() pending = true end)
