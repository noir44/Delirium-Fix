-- Delirium-Fix: ISReloadWeaponAction.setReloadSpeed without the nil strap crash.
--
-- Vanilla 42.22 enters the ammo-strap block when the character wears an item
-- tagged reloadfastmagazines (ALICE webbing, chest rig), then for a shotgun or
-- a revolver calls strap:getClothingItemName() with no ammo strap worn:
-- "attempted index: getClothingItemName of non-table: null", and the reload or
-- rack action dies on the server. Same idea as "Reload Those Weapons Again"
-- (Workshop 3837229266, ReloadBackAgain), rewritten here.
--
-- The function is replaced whole: the bug is inside it, a wrapper cannot reach
-- it. Logic is vanilla 42.22 plus two guards:
--   * strap is checked for nil before getClothingItemName();
--   * getMagazineType() only on a HandWeapon (the primary item can be a
--     magazine while loading/unloading bullets).
-- Re-check against vanilla shared/TimedActions/ISReloadWeaponAction.lua after
-- every game update.

require "TimedActions/ISReloadWeaponAction"

function ISReloadWeaponAction.setReloadSpeed(character, rack)
	local baseReloadSpeed = 0.8
	if rack then
		-- reloading skill has less impact on racking, panic does nothing
		baseReloadSpeed = baseReloadSpeed + (character:getPerkLevel(Perks.Reloading) * 0.04)
	else
		baseReloadSpeed = baseReloadSpeed + (character:getPerkLevel(Perks.Reloading) * 0.10)
		baseReloadSpeed = baseReloadSpeed - (character:getMoodles():getMoodleLevel(MoodleType.PANIC) * 0.05)
	end

	-- check for ammo straps
	local gun = character:getPrimaryHandItem()
	local strap = character:getWornItem(ItemBodyLocation.AMMO_STRAP)
	local reloadFast = character:hasEquippedTag(ItemTag.RELOAD_FAST_SHELLS)
		or character:hasEquippedTag(ItemTag.RELOAD_FAST_BULLETS)
		or character:hasEquippedTag(ItemTag.RELOAD_FAST_MAGAZINES)
	local strapFound = false
	if gun and (reloadFast or character:hasWornTag(ItemTag.RELOAD_FAST_MAGAZINES)
			or (strap and strap:getClothingItem())) then
		local shell = false
		local magazine = false
		if gun:getAmmoType() == AmmoType.SHOTGUN_SHELLS then
			shell = true
		elseif instanceof(gun, "HandWeapon") and gun:getMagazineType() then
			magazine = true
		end
		local strapName = strap and strap:getClothingItemName() or nil
		if magazine then
			if character:hasEquippedTag(ItemTag.RELOAD_FAST_MAGAZINES)
					or character:hasWornTag(ItemTag.RELOAD_FAST_MAGAZINES) then
				strapFound = true
			end
		elseif shell then
			if character:hasEquippedTag(ItemTag.RELOAD_FAST_SHELLS)
					or character:hasWornTag(ItemTag.RELOAD_FAST_SHELLS)
					or strapName == "AmmoStrap_Shells" then
				strapFound = true
			end
		else
			if character:hasEquippedTag(ItemTag.RELOAD_FAST_BULLETS)
					or character:hasWornTag(ItemTag.RELOAD_FAST_BULLETS)
					or strapName == "AmmoStrap_Bullets" then
				strapFound = true
			end
		end
	end
	if strapFound then
		baseReloadSpeed = baseReloadSpeed * 1.15
	end
	-- vehicles driver take bit longer to reload their weapon
	if character:getVehicle() and character:getVehicle():getDriver() == character then
		baseReloadSpeed = baseReloadSpeed * 0.8
	end
	character:setVariable("ReloadSpeed", baseReloadSpeed)
end
