-- Delirium-Fix: hand fridges unplugged by the old DelFix feature over to vanilla.
--
-- Until 42.23 DelFix unplugged a fridge by renaming its container
-- (fridge -> fridgeoff, freezer -> freezeroff), and that is saved with the
-- world. 42.23 has its own flag, IsoObject.setIsUnplugged, offered only on
-- objects with a "fridge"/"freezer" container, so a renamed one would stay
-- dead forever. Rename it back on load and set the vanilla flag.
--
-- Runs on the client as well: it may receive a chunk saved before the server
-- converted it. Needed as long as the world has chunks nobody visited since.

local ON = { fridgeoff = "fridge", freezeroff = "freezer" }
local AUTO_KEY = "DelFix_FridgeAuto"

local function convert(obj)
	local found = false
	for i = 0, obj:getContainerCount() - 1 do
		local c = obj:getContainerByIndex(i)
		local on = c and ON[c:getType()]
		if on then
			c:setType(on)
			found = true
		end
	end
	if not found then return end
	if obj:hasModData() then obj:getModData()[AUTO_KEY] = nil end
	-- The chunk lists generator consumers before this event, by container type.
	local chunk = obj:getChunk()
	if chunk then chunk:addObjectPoweredByGenerator(obj) end
	obj:setIsUnplugged(true)
	local sq = obj:getSquare()
	print("[DelFix] fridge converted to vanilla unplugged at "
		.. sq:getX() .. "," .. sq:getY() .. "," .. sq:getZ())
end

Events.LoadGridsquare.Add(function(sq)
	local objs = sq:getObjects()
	for i = 0, objs:size() - 1 do
		local obj = objs:get(i)
		if obj:getContainerCount() > 0 then convert(obj) end
	end
end)
