-- Reload All Magazines (ReloadAllMagazines) + Gunworks-gang (SWMG), Brita Gunworks
-- Compat registers into SWMG's tables. For a magazine of an SWMG ammo family the
-- SWMG doMagazineMenu does not call the previous builder, so RAM's options vanish
-- when RAM loads first; when RAM loads last its option loads only the magazine's
-- current AmmoType. Installed on OnGameBoot, i.e. outside both wrappers.

-- B42 ids may come with a leading backslash ("\SWMG").
local function hasMod(mods, id)
    return mods:contains(id) or mods:contains("\\" .. id)
end

local function install()
    local menu = ISInventoryPaneContextMenu
    local mods = getActivatedMods()
    if not hasMod(mods, "SWMG") or not hasMod(mods, "ReloadAllMagazines")
        or not menu or not menu.doMagazineMenu
        or not menu.onLoadBulletsInAllMagazines then return end

    local Ammo = require("WeaponSystems/Utils/Ammo")
    if type(Ammo) ~= "table" or not Ammo.GetFamilyForItem or not Ammo.GetBulletTypesForFamily then return end
    local previous = menu.doMagazineMenu

    local function loadAll(player, selected, key)
        local family = Ammo.GetFamilyForItem(selected)
        if not family then return end
        local allowed = false
        for _, bullet in ipairs(Ammo.GetBulletTypesForFamily(family) or {}) do
            if bullet == key then allowed = true end
        end
        if not allowed then return end

        local inv = player:getInventory()
        local mags = inv:getAllTypeRecurse(selected:getFullType())
        local rounds = inv:getAllTypeRecurse(key)
        local index = 0
        for i = 0, mags:size() - 1 do
            if index >= rounds:size() then break end
            local mag = mags:get(i)
            local free = mag:getMaxAmmo() - mag:getCurrentAmmoCount()
            if free > 0 and Ammo.GetFamilyForItem(mag) == family then
                local count = math.min(free, rounds:size() - index)
                menu.transferIfNeeded(player, mag)
                -- Distinct rounds per magazine, so nothing is transferred twice.
                for j = index, index + count - 1 do
                    menu.transferIfNeeded(player, rounds:get(j))
                end
                index = index + count
                -- Same label update as SWMG's own "load" option.
                if Ammo.MagazineAmmoProfileSetter then Ammo.MagazineAmmoProfileSetter(mag, key) end
                -- SWMG's 5th argument: server removes exactly this bullet type.
                -- No ammoLimit (4th): on the server start() is skipped, ammoCountStart
                -- stays nil and a half-full magazine would stop early. Every magazine
                -- but the last gets enough rounds to fill it, so none is needed.
                ISTimedActionQueue.add(ISLoadBulletsInMagazine:new(player, mag, count, nil, key))
            end
        end
    end

    menu.doMagazineMenu = function(player, mag, context)
        local first = context.numOptions
        previous(player, mag, context)
        local family = Ammo.GetFamilyForItem(mag)
        if not family then return end

        -- RAM wraps SWMG or not, depending on mod order.
        local option, unload
        for i = first, context.numOptions - 1 do
            local entry = context.options[i]
            if entry then
                if entry.onSelect == menu.onLoadBulletsInAllMagazines then option = entry end
                if entry.onSelect == menu.onUnloadBulletsFromAllMagazines then unload = entry end
            end
        end
        if not option then
            option = context:addOption(getText("ContextMenu_ReloadAllMagazines_LoadAllMagazines", mag:getName()))
        end
        if not unload and menu.onUnloadBulletsFromAllMagazines then
            context:addOption(getText("ContextMenu_ReloadAllMagazines_UnloadAllMagazines", mag:getName()),
                player, menu.onUnloadBulletsFromAllMagazines, mag)
        end
        if not option then return end
        option.onSelect = nil
        local sub
        for _, key in ipairs(Ammo.GetBulletTypesForFamily(family) or {}) do
            local items = player:getInventory():getSomeTypeRecurse(key, 1)
            if items:size() > 0 then
                if not sub then
                    sub = ISContextMenu:getNew(context)
                    context:addSubMenu(option, sub)
                end
                sub:addOption(items:get(0):getName(), player, loadAll, mag, key)
            end
        end
        option.notAvailable = not sub
    end
end

Events.OnGameBoot.Add(install)
