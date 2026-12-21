-- Temporary profiler of map-loading handlers (Events.LoadGridsquare and
-- MapObjects.OnLoadWithSprite). Server only, sandbox DelFix.LoadProfiler,
-- off by default. Off: once the server has read its sandbox file the original
-- Add/Remove/OnLoadWithSprite are put back and nothing is wrapped.
-- Remove this file (folder 00_LoadProf) to remove the profiler; the sandbox
-- option then does nothing.
--
-- It wraps only what is registered after this file runs: the folder name makes
-- it the first shared file of DelFix, so it sees DelFix itself, shared files of
-- mods below DelFix in the mod list, every server file, and anything added
-- later (OnInitGlobalModData etc). Shared files of mods above it are not seen.
-- The file has no dependencies on DelFix and can be moved into a tiny mod
-- placed first in the mod list to see everything.

if not isServer() then return end

local TAG = "[DelFix][LoadProf] "

local function optionOn()
	local so = getSandboxOptions and getSandboxOptions()
	local opt = so and so:getOptionByName("DelFix.LoadProfiler")
	return opt ~= nil and opt:getValue() == true
end

-- The server reads its sandbox file only in IsoWorld.init (SandboxOptions.load),
-- after all Lua files ran and before OnLoadedTileDefinitions; no square is
-- loaded before that. Until then the option still holds its default, so the
-- decision is taken there:
--   * Events.LoadGridsquare.Add passes straight through, the closures are only
--     remembered; if on, they are swapped for wrappers in the same order;
--   * MapObjects.OnLoadWithSprite has no Remove, so its calls are held back and
--     replayed in the same order, with the originals (off) or wrappers (on).
-- After the decision with the switch off both originals are put back: zero cost.

local decided = false
local on = false
local pendingLG = {}   -- closures added to LoadGridsquare before the decision
local pendingMO = {}   -- held MapObjects.OnLoadWithSprite calls
local recs = {}        -- every wrapped registration, in order
local byOrig = {}      -- original LoadGridsquare closure -> wrapper (for Remove)
local modDirs = nil    -- { {dir=lowercase path with /, id=...}, ... }
local squares = { n = 0 }
local lastReport = 0

local function loadModDirs()
	modDirs = {}
	local ok, mods = pcall(getActivatedMods)
	if not ok or not mods then return end
	for i = 0, mods:size() - 1 do
		local id = mods:get(i)
		local info = getModInfoByID(id)
		local dir = info and info:getDir()
		if dir then
			dir = string.lower(string.gsub(tostring(dir), "\\", "/"))
			modDirs[#modDirs + 1] = { dir = dir, id = tostring(id) }
		end
	end
end

local function describe(fn)
	local file = getFilenameOfClosure and getFilenameOfClosure(fn) or nil
	local line = getFirstLineOfClosure and getFirstLineOfClosure(fn) or nil
	file = file and string.gsub(tostring(file), "\\", "/") or "?"
	local low = string.lower(file)
	if not modDirs then loadModDirs() end
	local owner, best = "vanilla", 0
	for i = 1, #modDirs do
		local d = modDirs[i].dir
		if #d > best and string.sub(low, 1, #d) == d then
			owner, best = modDirs[i].id, #d
		end
	end
	local short = string.match(file, "media/lua/(.*)$") or file
	return owner .. " " .. short .. (line and (":" .. tostring(line)) or "")
end

local function spriteLabel(sprites)
	if type(sprites) == "table" then
		return " [" .. tostring(sprites[1]) .. (#sprites > 1 and (" +" .. (#sprites - 1)) or "") .. "]"
	end
	return " [" .. tostring(sprites) .. "]"
end

local function newRec(kind, fn, extra)
	local rec = { kind = kind, label = describe(fn) .. (extra or ""), n = 0, sum = 0, max = 0 }
	recs[#recs + 1] = rec
	return rec
end

-- No pcall: an error in the handler propagates exactly as without the profiler
-- (that call is simply not counted).
local function wrap(fn, rec)
	return function(...)
		local t0 = getTimestampMs()
		fn(...)
		local dt = getTimestampMs() - t0
		rec.n = rec.n + 1
		rec.sum = rec.sum + dt
		if dt > rec.max then rec.max = dt end
	end
end

local ev = Events and Events.LoadGridsquare
local origAdd = ev and ev.Add
local origRemove = ev and ev.Remove
local mo = MapObjects
local origOLWS = mo and mo.OnLoadWithSprite

local function addLG(fn)
	if type(fn) ~= "function" then return origAdd(fn) end
	if not decided then
		pendingLG[#pendingLG + 1] = fn
		return origAdd(fn)
	end
	if byOrig[fn] then return origAdd(fn) end
	local w = wrap(fn, newRec("LG", fn))
	byOrig[fn] = w
	return origAdd(w)
end

local function removeLG(fn)
	if not decided then
		for i = #pendingLG, 1, -1 do
			if pendingLG[i] == fn then table.remove(pendingLG, i) end
		end
		return origRemove(fn)
	end
	local w = fn and byOrig[fn]
	if w then
		byOrig[fn] = nil
		return origRemove(w)
	end
	return origRemove(fn)
end

local function addMO(sprites, fn, priority)
	if not decided then
		pendingMO[#pendingMO + 1] = { sprites = sprites, fn = fn, priority = priority }
		return
	end
	if type(fn) ~= "function" then return origOLWS(sprites, fn, priority) end
	return origOLWS(sprites, wrap(fn, newRec("MO", fn, spriteLabel(sprites))), priority)
end

local report

local function decide(where)
	if decided then return end
	decided = true
	on = optionOn()
	if on then
		-- MapObjects first: replay held calls through the wrapping path.
		for i = 1, #pendingMO do
			local c = pendingMO[i]
			addMO(c.sprites, c.fn, c.priority)
		end
		if origAdd then
			for i = 1, #pendingLG do
				local fn = pendingLG[i]
				origRemove(fn)
				addLG(fn)
			end
			origAdd(function() squares.n = squares.n + 1 end)
		end
		lastReport = getTimestampMs()
		Events.EveryOneMinute.Add(report)
		print(TAG .. "ON (" .. where .. "): wrapped " .. #recs .. " handlers."
			.. " Not visible: LoadGridsquare handlers added before this file"
			.. " (vanilla shared, shared files of mods above this one in the mod list)")
	else
		if ev then ev.Add, ev.Remove = origAdd, origRemove end
		if mo then mo.OnLoadWithSprite = origOLWS end
		for i = 1, #pendingMO do
			local c = pendingMO[i]
			origOLWS(c.sprites, c.fn, c.priority)
		end
		print(TAG .. "off")
	end
	pendingLG, pendingMO = nil, nil
end

if ev and origAdd and origRemove then
	ev.Add = addLG
	ev.Remove = removeLG
else
	ev = nil
	print(TAG .. "Events.LoadGridsquare not found, its handlers are NOT profiled")
end
if mo and origOLWS then
	mo.OnLoadWithSprite = addMO
else
	mo = nil
	print(TAG .. "MapObjects.OnLoadWithSprite not found, sprite handlers are NOT profiled")
end

Events.OnLoadedTileDefinitions.Add(function() decide("OnLoadedTileDefinitions") end)
-- Safety nets, in case the event above ever stops firing on the server.
Events.OnInitGlobalModData.Add(function() decide("OnInitGlobalModData") end)
Events.OnServerStarted.Add(function() decide("OnServerStarted") end)

-- Report -----------------------------------------------------------------------
local function fmt(x)
	return string.format("%.0f", x)
end

report = function()
	local now = getTimestampMs()
	if now - lastReport < 60000 then return end
	local span = now - lastReport
	lastReport = now
	local list, total, calls = {}, 0, 0
	for i = 1, #recs do
		local r = recs[i]
		if r.n > 0 then
			list[#list + 1] = { label = r.label, kind = r.kind, n = r.n, sum = r.sum, max = r.max }
			total = total + r.sum
			calls = calls + r.n
			r.n, r.sum, r.max = 0, 0, 0
		end
	end
	local sq = squares.n
	squares.n = 0
	if #list == 0 then return end
	table.sort(list, function(a, b) return a.sum > b.sum end)
	for i = 1, #list do
		local r = list[i]
		print(TAG .. r.kind .. " | " .. r.label .. " | calls " .. r.n
			.. " | sum " .. fmt(r.sum) .. " ms | max " .. fmt(r.max) .. " ms")
	end
	print(TAG .. "TOTAL | handlers " .. #list .. " of " .. #recs .. " | calls " .. calls
		.. " | sum " .. fmt(total) .. " ms | squares " .. sq .. " | over " .. fmt(span / 1000) .. " s")
end

