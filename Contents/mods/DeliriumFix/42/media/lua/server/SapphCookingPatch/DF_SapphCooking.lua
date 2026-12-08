-- Delirium-Fix: Sapph's Cooking (SapphCooking_B42, Workshop 3409143790), versions 42.20.0+.
--
-- Replaces some OnCreate functions of server/SapphCooking_recipecodes.lua.
-- OnCreate runs on the server (ISHandcraftAction:performRecipe), after the
-- outputs are made and before the engine uses up the ingredients
-- (processDestroyAndUsedItems).
--
-- 1. The engine never uses up a fluid container (bowl, jar, bucket, saucepan,
--    wok) that is a plain recipe input: processDestroyAndUsedItems skips items
--    with a FluidContainer unless the input has flags[ItemCount]. Twelve Sapph
--    recipes (CONTAINER_RECIPES) take the empty container that way, so it stayed
--    and the filled one was made too. Sapph's own SapphCreatePrep removed every
--    consumed fluid container with character:getInventory():Remove(item): not
--    from bags or counters (dupe), with no message to the client (ghost item),
--    and also the bottle a recipe only pours milk or water from.
--    Now: for those twelve recipes only, the item applied to such a container
--    input is removed from wherever it is, synced (removeUsedContainers);
--    nothing else is removed. MakeBowlofJello has no OnCreate of its own, it
--    gets DF_SapphJelloOnCreate from scripts/DF_SapphCooking_recipes.txt.
--    The recipes themselves are not copied: a second craftRecipe block with the
--    same name does not replace the first one, it adds its inputs to it
--    (CraftRecipe has no reset()), and a duplicated container input stopped the
--    server from starting (d421b73, reverted).
-- 2. SapphBrewCoffee and SapphCottonCandy added items on the server without
--    sendAddItemToContainer: the item showed up only after relogging.

-- Called by name from the Jello recipe on both sides; it only works on the server.
function DF_SapphJelloOnCreate(craftRecipeData, character)
	if DF_SapphRemoveUsedContainers then
		DF_SapphRemoveUsedContainers(craftRecipeData, character)
	end
end

if isClient() then return end

local CONTAINER_RECIPES = {
	["Make Jar of Eggs"] = true,
	["Prepare Pickles"] = true,
	["Make Jar of Kimchi"] = true,
	["MakeBowlofJello"] = true,
	["Prepare Ceviche"] = true,
	["PrepareCeviche"] = true,
	["Make Bucket of Fried Bird"] = true,
	["Make Bucket of Popcorn"] = true,
	["Prepare Yakisoba in Wok Pan"] = true,
	["Prepare Cacio e Pepe"] = true,
	["Prepare Stroganoff"] = true,
	["Prepare Fried Rice"] = true,
}

local function recipeKey(recipe)
	local name = recipe and recipe:getName()
	if not name then return nil end
	return (string.gsub(name, "^SapphCooking ", ""))
end

-- An input the engine leaves alone: a plain item input, not keep/destroy,
-- not counted, not pouring from or into the item, not "any item".
local function isPlainItemInput(input)
	if input:isKeep() or input:isDestroy() or input:isItemCount() then return false end
	if input:isAcceptsAnyItem() then return false end
	if input:hasConsumeFromItem() or input:hasCreateToItem() then return false end
	return true
end

-- What ItemUser.RemoveItem does for a destroyed input, as far as Lua reaches it.
local function destroyItem(character, item)
	local worldItem = item:getWorldItem()
	if worldItem and worldItem:getSquare() then
		worldItem:getSquare():transmitRemoveItemFromSquare(worldItem)
		item:setWorldItem(nil)
	end
	local container = item:getContainer()
	if not container then return worldItem ~= nil end
	if character and character:isEquipped(item) then
		character:removeFromHands(item)
	end
	container:DoRemoveItem(item)
	if isServer() then
		sendRemoveItemFromContainer(container, item)
	end
	return true
end

local function removeUsedContainers(craftRecipeData, character)
	local recipe = craftRecipeData:getRecipe()
	local key = recipeKey(recipe)
	if not key or not CONTAINER_RECIPES[key] then return end
	local inputs = recipe:getInputs()
	for i = 0, inputs:size() - 1 do
		local input = inputs:get(i)
		if isPlainItemInput(input) then
			local data = craftRecipeData:getDataForInputScript(input)
			local n = data and data:getAppliedItemsCount() or 0
			for j = 0, n - 1 do
				local item = data:getAppliedItem(j)
				if item and item:hasComponent(ComponentType.FluidContainer) then
					local ok = destroyItem(character, item)
					print(string.format("[DelFix] Sapph's Cooking: %s used up %s%s",
						key, item:getFullType(), ok and "" or " - NOT FOUND, not removed"))
				end
			end
		end
	end
end

DF_SapphRemoveUsedContainers = removeUsedContainers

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
	removeUsedContainers(craftRecipeData, character)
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
	removeUsedContainers(craftRecipeData, character)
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
	removeUsedContainers(craftRecipeData, character)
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
