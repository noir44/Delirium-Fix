-- Delirium-Fix: Sapph's Cooking (SapphCooking_B42, Workshop 3409143790), versions 42.20.0+.
--
-- Replaces some OnCreate functions of server/SapphCooking_recipecodes.lua.
-- OnCreate runs on the server (ISHandcraftAction:performRecipe), before the
-- engine uses up the ingredients (processDestroyAndUsedItems).
--
-- 1. SapphCreatePrep / SapphCreatePrepCooked / SapphCreatePrepThree removed every
--    consumed item with a FluidContainer from the main inventory by hand:
--    character:getInventory():Remove(item). That call does not look into bags
--    and does not tell the client, and the consumed list also holds the bottle a
--    recipe only pours milk or water from (item 1 [*] + -fluid). Result: a
--    container in a bag or on a counter stayed and the filled one was created
--    (dupe), a bottle in the main inventory vanished on the server while the
--    client still showed it. The container inputs these recipes meant to use up
--    have mode:destroy now (scripts/DF_SapphCooking_recipes.txt), the engine
--    removes them itself and syncs it, so the copies below skip the removal.
--    The food sums are the original ones.
-- 2. SapphBrewCoffee and SapphCottonCandy added items on the server without
--    sendAddItemToContainer: the item showed up only after relogging.

if isClient() then return end

local function giveItem(character, fullType)
	local inv = character:getInventory()
	local item = instanceItem(fullType)
	if not item then return end
	inv:AddItem(item)
	if isServer() then
		sendAddItemToContainer(inv, item)
	end
end

local function isUnhappyFixType(item)
	local t = item:getType()
	return t == "Butter" or t == "Pasta" or t == "MacandcheesePowder"
end

local function sumFood(items, startCalories, unhappyFix)
	local s = { hunger = 0, hungerChange = 0, thirst = 0, unhappy = 0.3, carbs = 0,
		lipids = 0, proteins = 0, calories = startCalories, weight = 0 }
	for i = 0, items:size() - 1 do
		local item = items:get(i)
		if instanceof(item, "Food") then
			s.hunger = s.hunger + item:getBaseHunger()
			s.hungerChange = s.hungerChange + item:getHungChange()
			if unhappyFix and isUnhappyFixType(item) then
				s.unhappy = s.unhappy - item:getUnhappyChangeUnmodified()
			end
			s.unhappy = s.unhappy + item:getUnhappyChangeUnmodified()
			s.carbs = s.carbs + item:getCarbohydrates()
			s.lipids = s.lipids + item:getLipids()
			s.proteins = s.proteins + item:getProteins()
			s.calories = s.calories + item:getCalories()
			s.weight = s.weight + item:getWeight()
		end
	end
	return s
end

local function DF_SapphCreatePrep(craftRecipeData, character)
	local results = craftRecipeData:getAllCreatedItems()
	local s = sumFood(craftRecipeData:getAllConsumedItems(), 70, true)
	for j = 0, results:size() - 1 do
		local result = results:get(j)
		if instanceof(result, "Food") then
			result:setBaseHunger(s.hunger)
			result:setHungChange(s.hungerChange)
			result:setThirstChange(s.thirst)
			result:setUnhappyChange(s.unhappy)
			result:setCarbohydrates(s.carbs)
			result:setLipids(s.lipids)
			result:setProteins(s.proteins)
			result:setCalories(s.calories)
			result:setAge(0)
		end
	end
end

local function DF_SapphCreatePrepCooked(craftRecipeData, character)
	local results = craftRecipeData:getAllCreatedItems()
	local s = sumFood(craftRecipeData:getAllConsumedItems(), 70, true)
	for j = 0, results:size() - 1 do
		local result = results:get(j)
		if instanceof(result, "Food") then
			result:setBaseHunger(s.hunger)
			result:setHungChange(s.hungerChange)
			result:setThirstChange(s.thirst)
			result:setUnhappyChange(s.unhappy)
			result:setCarbohydrates(s.carbs)
			result:setLipids(s.lipids)
			result:setProteins(s.proteins)
			result:setCalories(s.calories)
			result:setCooked(true)
			result:setHeat(2.5)
			result:setAge(0)
		end
	end
end

local function DF_SapphCreatePrepThree(craftRecipeData, character)
	local results = craftRecipeData:getAllCreatedItems()
	local s = sumFood(craftRecipeData:getAllConsumedItems(), 55, false)
	for j = 0, results:size() - 1 do
		local result = results:get(j)
		if instanceof(result, "Food") then
			result:setBaseHunger(s.hunger / 3)
			result:setHungChange(s.hungerChange / 3)
			result:setThirstChange(s.thirst / 3)
			result:setUnhappyChange(s.unhappy / 3)
			result:setCarbohydrates(s.carbs / 3)
			result:setLipids(s.lipids / 3)
			result:setProteins(s.proteins / 3)
			result:setCalories(s.calories / 3)
			result:setCustomWeight(true)
			result:setActualWeight(s.weight / 3)
			result:setWeight(s.weight / 3)
			result:setAge(0)
		end
	end
end

local function DF_SapphBrewCoffee(craftRecipeData, character)
	local items = craftRecipeData:getAllConsumedItems()
	for i = 0, items:size() - 1 do
		local t = items:get(i):getType()
		if t == "ClothFilter" then
			giveItem(character, "SapphCooking.DirtyClothFilter")
		elseif t == "CheeseCloth" then
			giveItem(character, "Base.CheeseCloth")
		end
	end
end

local COTTON_CANDY = {
	"SapphCooking.CottonCandy_White",
	"SapphCooking.CottonCandy_Pink",
	"SapphCooking.CottonCandy_Blue",
	"SapphCooking.CottonCandy_Purple",
	"SapphCooking.CottonCandy_Green",
	"SapphCooking.CottonCandy_Red",
	"SapphCooking.CottonCandy_Yellow",
	"SapphCooking.CottonCandy_Orange",
}

local function DF_SapphCottonCandy(craftRecipeData, character)
	giveItem(character, COTTON_CANDY[ZombRand(1, #COTTON_CANDY + 1)])
end

local installed = false

-- Sapph's file may load after this one (same folder, path order), so install
-- again on events; only when the mod defined the originals.
local function install()
	if type(SapphCreatePrep) ~= "function" then return end
	SapphCreatePrep = DF_SapphCreatePrep
	SapphCreatePrepCooked = DF_SapphCreatePrepCooked
	SapphCreatePrepThree = DF_SapphCreatePrepThree
	SapphBrewCoffee = DF_SapphBrewCoffee
	SapphCottonCandy = DF_SapphCottonCandy
	if not installed then
		installed = true
		print("[DelFix] Sapph's Cooking: OnCreate functions replaced")
	end
end

install()
Events.OnGameBoot.Add(install)
Events.OnInitGlobalModData.Add(install)
