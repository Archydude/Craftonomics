-- Craftonomics: its own auction house prices, for when neither TSM nor
-- Auctionator prices here (see Prices.lua). A scan reads the lowest price of
-- everything on the auction house, and how many are up, and saves them for the
-- realm. What vendors sell is learned whenever you visit one. The Prices tab
-- (PricesTab.lua) starts a scan, and it can start by itself at the auction house.
--
-- A saved file only loads up to a limit of unique values, so each realm's prices
-- are saved as one string.
local _, ns = ...

local PriceScan = {}
ns.PriceScan = PriceScan

local format = string.format
local Search = ns.AuctionSearch

local OWNER = "scan" -- the scan's name in the line of auction house questions
local REFRESH_OWNER = "refresh" -- single-recipe live AH price refresh
-- A scan that found fewer than this share of the items the last full scan did
-- doesn't count as a full one: something cut it short.
local SHRINK_LIMIT = 0.5
-- So does one that found fewer items than this: the list it read wasn't the
-- whole auction house.
local MIN_FULL = 50
-- Prices of items no scan has seen for this many days are forgotten.
local KEEP_DAYS = 30
-- Daily lowest prices kept per item for Market Value, Historical Price, Trend, and Heatmap.
local HISTORY_DAYS = 60
-- A price this many days old or older has no age to show (see Prices.MaterialAge).
local OLD_DAYS = 21
-- The scan that starts by itself waits this long after the auction house opens,
-- for the window's own first search, and runs at most this often. In seconds.
local AUTO_DELAY, AUTO_EVERY = 2, 3600
-- Prices learned from looking one item up are shown this long after the last of
-- a burst of them, in seconds: My auctions looks up many in a row.
local CHECKED_WAIT = 0.5

-- CraftonomicsDB.scanPrices[realm] = {
--   time = when the last full scan ended, count = how many items it found,
--   prices = "key,price,listed,day;..." with the lowest price in copper, how many
--     were up in the last full scan (0 when it didn't see the item), and the day
--     the item was last seen (days since 1970),
--   historyBase = earliest day number in `history`,
--   history = "key=off:price,off:price;..." with daily lowest prices over HISTORY_DAYS,
-- }
-- A key is the itemID, "itemID@itemLevel" for gear (as SavedPrices.SaleKey), or
-- "p" and the species for a caged battle pet.
-- CraftonomicsDB.vendorSeen[itemID] = what a vendor sells one for, in copper.
-- Separate buckets keep faction AH ("<Realm>-<Faction>") isolated from Goblin Neutral AH
-- ("<Realm>-Neutral"): visiting or scanning Booty Bay/Gadgetzan/Everlook never overwrites
-- faction crafting prices.
local buckets = {} -- "faction" | "neutral" -> { kind, realm, save, prices, counts, days, history, checkedAt, unsaved }
local historyVersion = 0
-- The scan that's running: { items, rows, pages, seen, today, auto, disturbed, bucket, neutral }.
-- `rows` is how many lines of the auction house's list it has read, `items` how
-- many different items those were.
local state
-- Active single-recipe live AH refresh: { label, total, done, updated, onUpdate }.
local refreshState
-- What the last scan had to say, for the Prices tab.
local lastMessage
-- Whether a faction redraw from single-item lookups is already scheduled.
local redrawDue = false
-- Who to tell when a scan starts, moves on or ends.
local listeners = {}

local function today()
	return math.floor(time() / 86400)
end

local function isNeutralAH()
	return Search ~= nil and Search.IsNeutral ~= nil and Search.IsNeutral() or false
end

local function bucketKind(isNeutral)
	return (not ns.QUALITY_CRAFTING and isNeutral) and "neutral" or "faction"
end

-- WoW Forever (regional unique names) has no classic realm names; its auction
-- houses are partitioned by ruleset + faction instead of realm + faction.
local function foreverRuleset()
	local rules = C_GameRules and C_GameRules.IsGameRuleActive
	local ids = Enum and Enum.GameRule
	if rules and ids then
		local function active(id) return id ~= nil and rules(id) end
		local rp, pvp = active(ids.RPRuleset), active(ids.PvPRuleset)
		if active(ids.HardcoreRuleset) then return "Hardcore" end
		if rp and pvp then return "RoleplayPvP" end
		if rp then return "Roleplay" end
		if pvp then return "PvP" end
	end
	return "Normal"
end

-- This realm's name for the save: connected realms share an auction house, so
-- they share the first of their names. Where factions have their own auction
-- house (not Retail), the faction or "Neutral" is part of it. On WoW Forever,
-- where GetNormalizedRealmName/GetRealmName are empty, the active ruleset is
-- used so Normal, PvP, RP, and Hardcore scans stay cleanly separated.
local function realmName(isNeutral)
	local here = GetNormalizedRealmName()
	if not here or here == "" then here = (GetRealmName() or ""):gsub("[%s%-]", "") end
	local isForever = not ns.QUALITY_CRAFTING
		and ((WOW_PROJECT_CAMELOT and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT) or here == "")
	local first
	if isForever then
		first = foreverRuleset()
	else
		if not here or here == "" then return end
		first = here
		for _, name in ipairs(GetAutoCompleteRealms() or {}) do
			name = name:gsub("[%s%-]", "")
			if name ~= "" and name < first then first = name end
		end
	end
	if not ns.QUALITY_CRAFTING then
		local suffix = isNeutral and "Neutral" or (UnitFactionGroup("player") or "")
		if suffix == "" then return end
		first = first .. "-" .. suffix
	end
	return first
end

local function recordHistory(b, key, day, price)
	if not (b and key and day and price and price > 0) then return end
	b.history = b.history or {}
	local byDay = b.history[key]
	if not byDay then
		byDay = {}
		b.history[key] = byDay
	end
	if not byDay[day] or price < byDay[day] then
		byDay[day] = price
		if b.kind == "faction" then historyVersion = historyVersion + 1 end
	end
end

-- Unpacks a realm bucket's saved prices, the first time they're needed.
local function loadBucket(isNeutral)
	local kind = bucketKind(isNeutral)
	local b = buckets[kind]
	if b and b.prices then return b end
	local realm = b and b.realm or realmName(kind == "neutral")
	if not realm then return nil end
	CraftonomicsDB.scanPrices = CraftonomicsDB.scanPrices or {}
	local save = CraftonomicsDB.scanPrices[realm]
	if not save and not ns.QUALITY_CRAFTING then
		local suffix = kind == "neutral" and "Neutral" or (UnitFactionGroup("player") or "")
		local legacyKey = suffix ~= "" and ("-" .. suffix) or nil
		if legacyKey and CraftonomicsDB.scanPrices[legacyKey] then
			save = CraftonomicsDB.scanPrices[legacyKey]
			CraftonomicsDB.scanPrices[realm] = save
			CraftonomicsDB.scanPrices[legacyKey] = nil
		end
	end
	local prices, counts, days, history = {}, {}, {}, {}
	if save and type(save.prices) == "string" then
		for key, price, listed, day in save.prices:gmatch("([^,;]+),(%d+),(%d+),(%d+)") do
			prices[key], counts[key], days[key] = tonumber(price), tonumber(listed), tonumber(day)
		end
	end
	b = {
		kind = kind,
		realm = realm,
		save = save,
		prices = prices,
		counts = counts,
		days = days,
		history = history,
		checkedAt = b and b.checkedAt or {},
		scannedAt = b and b.scannedAt or {},
		unsaved = false,
	}
	buckets[kind] = b
	local cutoff = today() - HISTORY_DAYS + 1
	if save and type(save.history) == "string" then
		local base = tonumber(save.historyBase) or 0
		for key, entries in save.history:gmatch("([^=;]+)=([^;]+)") do
			local byDay
			for off, price in entries:gmatch("(%d+):(%d+)") do
				local day, p = base + tonumber(off), tonumber(price)
				if p and p > 0 and day >= cutoff then
					byDay = byDay or {}
					if not byDay[day] or p < byDay[day] then byDay[day] = p end
				end
			end
			if byDay then history[key] = byDay end
		end
	else
		for key, price in pairs(prices) do
			local day = days[key]
			if day and day >= cutoff then recordHistory(b, key, day, price) end
		end
	end
	if kind == "faction" then historyVersion = historyVersion + 1 end
	return b
end

local function packBucket(b)
	if not (b and b.realm and b.prices) then return end
	local lines = {}
	for key, price in pairs(b.prices) do
		lines[#lines + 1] = format("%s,%.0f,%.0f,%.0f", key, price, b.counts[key] or 0, b.days[key] or 0)
	end
	local save = b.save or {}
	b.save = save
	save.prices = table.concat(lines, ";")
	local cutoff = today() - HISTORY_DAYS + 1
	local minDay
	for key, byDay in pairs(b.history or {}) do
		local kept = false
		for day in pairs(byDay) do
			if day >= cutoff then
				kept = true
				if not minDay or day < minDay then minDay = day end
			else
				byDay[day] = nil
			end
		end
		if not kept then b.history[key] = nil end
	end
	if minDay then
		local histLines = {}
		for key, byDay in pairs(b.history) do
			local dayList = {}
			for day in pairs(byDay) do dayList[#dayList + 1] = day end
			table.sort(dayList)
			for i, day in ipairs(dayList) do
				dayList[i] = format("%.0f:%.0f", day - minDay, byDay[day])
			end
			histLines[#histLines + 1] = key .. "=" .. table.concat(dayList, ",")
		end
		save.historyBase = minDay
		save.history = table.concat(histLines, ";")
	else
		save.history, save.historyBase = nil, nil
	end
	CraftonomicsDB.scanPrices[b.realm] = save
	b.unsaved = false
end

local function tell()
	for _, listener in ipairs(listeners) do listener() end
end

-- Prices changed: everything that shows one draws again, and the lists that keep
-- the prices they asked for ask again.
local function redraw()
	if ns.Prices and ns.Prices.ClearCache then ns.Prices.ClearCache() end
	ns.Planner.Reset()
	ns.Panel.Refresh()
	ns.BestCrafts.Reprice(true)
	ns.BestCraftsList.Refresh()
	if ns.AllRecipesWindow and ns.AllRecipesWindow.RefreshPrices then ns.AllRecipesWindow.RefreshPrices() end
	if ns.RecipeProfit then ns.RecipeProfit.Refresh() end
	ns.ShoppingList.Refresh()
	if ns.Sell and ns.Sell.Redraw then ns.Sell.Redraw() end
	if ns.PriceBrowser and ns.PriceBrowser.RefreshPrices then ns.PriceBrowser.RefreshPrices() end
	if ns.API and ns.API.NotifyPricesChanged then ns.API.NotifyPricesChanged() end
end

---------------------------------------------------------------------------
-- Reading prices (always from the faction AH bucket for crafting/pricing)
---------------------------------------------------------------------------

-- Whether a scan has ever saved prices for this realm.
function PriceScan.HasPrices()
	local b = loadBucket(false)
	return b ~= nil and next(b.prices) ~= nil
end

-- Read-only access to the realm bucket's unpacked tables (key -> price, listed,
-- lastSeenDay) and last full scan timestamp, for the Offline AH browser.
function PriceScan.Entries(neutral)
	local b = loadBucket(neutral == true)
	if not (b and b.prices and next(b.prices) ~= nil) then return nil end
	return b.prices, b.counts, b.days, b.save and b.save.time or nil
end

-- What a material is listed for, in copper (nil when no scan has seen it).
function PriceScan.Material(itemID)
	local b = loadBucket(false)
	return b and b.prices[tostring(itemID)] or nil
end

-- Key for a sale lookup: uses SaleKey (id or id@ilvl), falling back to base
-- itemID when gear item level isn't cached yet or on WoW Forever where browse
-- results can carry itemLevel 0 for non-scaled gear.
local function saleLookupKey(b, link, itemID)
	if type(link) == "string" then
		local species = tonumber(link:match("battlepet:(%d+)"))
		if species and b.prices["p" .. species] ~= nil then return "p" .. species end
	end
	local key = ns.SavedPrices.SaleKey(link, itemID)
	if key and b.prices[key] ~= nil then return key end
	local id = itemID or (type(link) == "string" and tonumber(link:match("item:(%d+)")))
	if not id then return key end
	local idKey = tostring(id)
	if (not key or not ns.QUALITY_CRAFTING) and b.prices[idKey] ~= nil then return idKey end
	return key
end

-- What a crafted item is listed for, in copper: gear by its item level.
function PriceScan.Sale(link, itemID)
	local b = loadBucket(false)
	if not b then return end
	local key = saleLookupKey(b, link, itemID)
	return key and b.prices[key] or nil
end

-- Live lowest price observed during this session (from a Craftonomics AH scan or
-- single-item lookup) on the currently open AH (faction or neutral), and when it
-- was observed (unix timestamp). Nil when not seen this session.
function PriceScan.SessionSale(link, itemID)
	local b = loadBucket(isNeutralAH())
	if not b then return end
	local key = saleLookupKey(b, link, itemID)
	local at = key and b.scannedAt and b.scannedAt[key]
	local price = at and b.prices[key]
	if price then return price, at end
end

-- What a vendor sells one for, in copper, from the vendors you've visited.
function PriceScan.Vendor(itemID)
	local seen = CraftonomicsDB.vendorSeen
	return seen and seen[itemID] or nil
end

-- Whether the last full scan saw the material up for sale. Only then is its
-- price as new as that scan: an item nobody had up keeps the price of the last
-- time it was seen.
function PriceScan.MaterialInLastScan(itemID)
	local b = loadBucket(false)
	return b ~= nil and (b.counts[tostring(itemID)] or 0) > 0 or false
end

-- The same for a crafted item.
function PriceScan.SaleInLastScan(link, itemID)
	local b = loadBucket(false)
	if not b then return false end
	local key = saleLookupKey(b, link, itemID)
	return key ~= nil and (b.counts[key] or 0) > 0
end

local function checkedSeconds(key)
	local b = loadBucket(false)
	local at = b and key and b.checkedAt[key]
	return at and math.max(time() - at, 0) or nil
end

-- How many seconds ago the auction house was asked about just this material,
-- since you logged in, or nil when it wasn't: its price is that new.
function PriceScan.MaterialChecked(itemID)
	return checkedSeconds(tostring(itemID))
end

-- The same for a crafted item.
function PriceScan.SaleChecked(link, itemID)
	local b = loadBucket(false)
	if not b then return end
	return checkedSeconds(saleLookupKey(b, link, itemID))
end

-- How many seconds ago the last full scan ended, or nil when there never was one.
-- Pass `neutral = true` to inspect the Goblin Neutral AH bucket.
function PriceScan.Seconds(neutral)
	local b = loadBucket(neutral)
	if not (b and b.save and b.save.time) then return end
	return math.max(time() - b.save.time, 0)
end

-- How many days ago the last full scan ended (0 is within a day), or false when
-- there never was one.
function PriceScan.Age()
	local seconds = PriceScan.Seconds()
	return seconds and math.floor(seconds / 86400) or false
end

-- How many items the last full scan found. Pass `neutral = true` for Neutral AH.
function PriceScan.Count(neutral)
	local b = loadBucket(neutral)
	return b and b.save and b.save.count or 0
end

local function keyAge(key)
	local b = loadBucket(false)
	local day = b and key and b.days[key]
	if not day then return false end
	local age = today() - day
	return age < OLD_DAYS and math.max(age, 0) or false
end

-- How many days ago a scan last saw the material (0 is today), or false when
-- that's over three weeks or never.
function PriceScan.MaterialAge(itemID)
	return keyAge(tostring(itemID))
end

-- The same for a crafted item.
function PriceScan.SaleAge(link)
	return keyAge(ns.SavedPrices.SaleKey(link))
end

-- How many of an item were up in the last full scan, and how many days ago that
-- was; nil when no scan has seen it.
function PriceScan.Listed(link)
	local b = loadBucket(false)
	if not b then return end
	local key = ns.SavedPrices.SaleKey(link)
	if not (key and b.days[key]) then return end
	return b.counts[key] or 0, PriceScan.Age() or 0
end

function PriceScan.HistoryVersion()
	return historyVersion
end

-- Whether any daily price history is stored for this realm.
function PriceScan.HasHistory()
	local b = loadBucket(false)
	return b ~= nil and next(b.history) ~= nil
end

-- How many distinct days of price history are recorded for this realm (or Neutral AH).
function PriceScan.HistoryDays(neutral)
	local b = loadBucket(neutral)
	if not b then return 0 end
	local cutoff = today() - HISTORY_DAYS + 1
	local seen, count = {}, 0
	for _, byDay in pairs(b.history) do
		for day in pairs(byDay) do
			if day >= cutoff and not seen[day] then
				seen[day] = true
				count = count + 1
			end
		end
	end
	return count
end

-- Map of day -> lowest price (in copper) for a crafted item or material, plus today's day index.
function PriceScan.History(link, itemID)
	local b = loadBucket(false)
	if not b then return end
	local key = link and ns.SavedPrices and ns.SavedPrices.SaleKey(link, itemID)
		or (itemID and tostring(itemID))
		or (link and link:match("item:(%d+)"))
	return key and b.history[key] or nil, today()
end

-- Map of day -> lowest price (in copper) for a material itemID, plus today's day index.
function PriceScan.MaterialHistory(itemID)
	local b = loadBucket(false)
	if not (b and itemID) then return end
	return b.history[tostring(itemID)] or nil, today()
end

---------------------------------------------------------------------------
-- Scanning
---------------------------------------------------------------------------

-- Notes one price under a key: the lowest of everything seen under it this scan.
local function note(key, price, listed)
	local b = state.bucket
	if state.seen[key] then
		if price < b.prices[key] then b.prices[key] = price end
		b.counts[key] = b.counts[key] + listed
	else
		state.seen[key] = true
		-- Gear is counted once, by its own ID, not once more for each item level.
		if not key:find("@", 1, true) then state.items = state.items + 1 end
		b.prices[key], b.counts[key], b.days[key] = price, listed, state.today
	end
	b.scannedAt[key] = time()
end

-- Reads one page of the auction house's list, from its line `from` on.
local function read(results, from)
	state.pages = state.pages + 1
	for index = from or 1, #results do
		local result = results[index]
		state.rows = state.rows + 1
		local itemKey, price = result.itemKey, result.minPrice
		if itemKey and price and price > 0 then
			local listed = result.totalQuantity or 0
			if (itemKey.battlePetSpeciesID or 0) > 0 then
				note("p" .. itemKey.battlePetSpeciesID, price, listed)
			else
				-- Gear has a price for each item level. The item's own ID gets the lowest of
				-- them, which is what a material lookup asks for.
				if (itemKey.itemLevel or 0) > 0 then note(itemKey.itemID .. "@" .. itemKey.itemLevel, price, listed) end
				note(tostring(itemKey.itemID), price, listed)
			end
		end
	end
	tell()
end

-- Ends the scan. A full one replaces how many of everything are up, forgets
-- prices nobody has listed for a month, and is the one scans are dated by.
-- `problem` is why it isn't full, when it isn't.
local function finish(problem)
	if not state then return end
	local done = state
	local b = done.bucket
	state = nil
	Search.Drop(OWNER)
	Search.onBrowseAdded, Search.onBrowseReplaced = nil, nil
	if not problem and done.disturbed then
		problem = "Another search got in the way, so some items were missed. Scan again for the rest."
	end
	-- Neutral AH frequently has fewer than MIN_FULL items and volatile counts; accept
	-- any undisturbed scan there without shrinking/minimum rejections.
	if not done.neutral then
		if not problem and done.items < SHRINK_LIMIT * (b.save and b.save.count or 0) then
			problem = "The scan found far fewer items than the last one, so it wasn't counted. Scan again."
		elseif not problem and done.items < MIN_FULL then
			problem = "The scan found very few items, so it wasn't counted. Scan again."
		end
	end
	if not problem then
		for key, day in pairs(b.days) do
			if not done.seen[key] then
				if done.today - day > KEEP_DAYS then
					b.prices[key], b.counts[key], b.days[key], b.scannedAt[key], b.checkedAt[key] = nil, nil, nil, nil, nil
				else
					b.counts[key] = 0
				end
			end
		end
		b.save = b.save or {}
		b.save.time, b.save.count = time(), done.items
	end
	if done.items > 0 or (not problem and done.neutral) then
		local finishedAt = time()
		for key in pairs(done.seen) do
			b.scannedAt[key] = finishedAt
			recordHistory(b, key, done.today, b.prices[key])
		end
		packBucket(b)
	end
	if done.neutral then
		lastMessage = problem or format("Neutral AH scan done: %s items (saved separately).",
			BreakUpLargeNumbers(done.items))
		if done.auto or not problem then
			ns.Shopping.Say(problem and ns.Color("warning", "Neutral AH price scan: " .. problem)
				or format("Neutral AH price scan done: %s items (saved separately).", BreakUpLargeNumbers(done.items)))
		end
		if ns.Sell and ns.Sell.Redraw then ns.Sell.Redraw() end
	else
		lastMessage = problem or format("Scan done: %s items.", BreakUpLargeNumbers(done.items))
		if done.auto or not problem then
			ns.Shopping.Say(problem and ns.Color("warning", "Price scan: " .. problem)
				or format("Price scan done: %s items.", BreakUpLargeNumbers(done.items)))
		end
		redraw()
	end
	tell()
end

-- The auction house answered a question about one item (you picked it on the
-- Sell tab, My auctions checked it, the game's own window listed it): `rows` are
-- its listings, cheapest first. The lowest is the item's price from now on, as
-- if a scan had just seen it, and everything that shows a price draws again.
-- Gear has a price for each item level; its own ID only gets one when the
-- listings were of every level (`allLevels`).
local function learned(itemKey, rows, allLevels)
	local isNeutral = isNeutralAH()
	local b = itemKey and rows[1] and loadBucket(isNeutral)
	if not b then return end
	local now, day, changed = time(), today(), false
	local function set(key, price, listed)
		if b.prices[key] ~= price or not b.scannedAt[key] then changed = true end
		b.prices[key], b.days[key], b.checkedAt[key], b.scannedAt[key] = price, day, now, now
		-- Only the cheapest listings were read, so a higher count from a scan stays.
		b.counts[key] = math.max(b.counts[key] or 0, listed, 1)
		recordHistory(b, key, day, price)
	end
	local lowest, total, byLevel = nil, 0, {}
	for _, row in ipairs(rows) do
		local qty = row.qty or 1
		total = total + qty
		if not lowest or row.price < lowest then lowest = row.price end
		local level = row.itemLevel or 0
		if level > 0 then
			local seen = byLevel[level]
			if not seen then
				seen = { price = row.price, listed = 0 }
				byLevel[level] = seen
			end
			if row.price < seen.price then seen.price = row.price end
			seen.listed = seen.listed + qty
		end
	end
	if not (lowest and lowest > 0) then return end
	if (itemKey.battlePetSpeciesID or 0) > 0 then
		set("p" .. itemKey.battlePetSpeciesID, lowest, total)
	else
		for level, seen in pairs(byLevel) do set(itemKey.itemID .. "@" .. level, seen.price, seen.listed) end
		if allLevels or next(byLevel) == nil then set(tostring(itemKey.itemID), lowest, total) end
	end
	b.unsaved = true
	if not changed then return end
	if isNeutral then
		if ns.Sell and ns.Sell.Redraw and not redrawDue then
			redrawDue = true
			C_Timer.After(CHECKED_WAIT, function()
				redrawDue = false
				if ns.Sell and ns.Sell.Redraw then ns.Sell.Redraw() end
			end)
		end
		return
	end
	if redrawDue then return end
	redrawDue = true
	C_Timer.After(CHECKED_WAIT, function()
		redrawDue = false
		redraw()
	end)
end
Search.onListings = learned

local nextPage

local function onPage(arrived)
	if not state then return end
	if arrived then return nextPage() end
	-- No page came: either that was all of it, or the auction house stopped answering.
	if C_AuctionHouse.HasFullBrowseResults() then finish() else finish("The auction house stopped answering.") end
end

nextPage = function()
	if C_AuctionHouse.HasFullBrowseResults() then return finish() end
	Search.Browse(OWNER, true, onPage)
end

-- The auction house's list was replaced while the scan ran. If the game says so
-- when the same list only grew, the new lines are read; a shorter list is
-- another search, and the scan can't be a full one any more.
local function onReplaced()
	if not state then return end
	local results = C_AuctionHouse.GetBrowseResults()
	if #results < state.rows then
		state.disturbed = true
		state.rows = 0
		read(results)
	elseif #results > state.rows then
		read(results, state.rows + 1)
	end
end

-- Starts a scan. Returns whether it did, and why not otherwise. `auto` is the
-- scan that starts by itself.
function PriceScan.Start(auto)
	if state then return false, "A scan is already running." end
	if not Search.IsOpen() then return false, "Open the auction house to scan." end
	if ns.Sniper and ns.Sniper.IsScanning and ns.Sniper.IsScanning() then
		if auto then return false, "Sniper is currently scanning." end
		ns.Sniper.Stop()
	end
	local isNeutral = isNeutralAH()
	local b = loadBucket(isNeutral)
	if not b then return false, "The game hasn't said which realm this is yet. Try again in a moment." end
	state = { items = 0, rows = 0, pages = 0, seen = {}, today = today(), auto = auto or false,
		disturbed = false, bucket = b, neutral = isNeutral }
	lastMessage = nil
	Search.Browse(OWNER, false, function(results)
		if not state then return end
		if not results then return finish("The auction house didn't answer.") end
		-- From here on every page of the list is read, whoever asked for it.
		Search.onBrowseReplaced = onReplaced
		Search.onBrowseAdded = function(added)
			if state then read(added) end
		end
		read(results)
		nextPage()
	end)
	if auto then ns.Shopping.Say("Scanning the auction house for prices...") end
	tell()
	return true
end

-- Stops the scan that's running. The prices it read so far are kept.
function PriceScan.Stop()
	if state then finish("The scan was stopped. The prices it read so far are kept.") end
end

-- Queries the live auction house for a single recipe's materials and output(s)
-- without switching AH tabs, updating PriceScan + live override prices and
-- redrawing My crafts, All recipes, and the crafting panel when done.
function PriceScan.RefreshItems(itemIDs, label, onUpdate)
	if not (Search and Search.IsOpen and Search.IsOpen()) then
		return false, "Open the auction house to refresh prices."
	end
	if state then return false, "A full price scan is already running." end
	if isNeutralAH() then return false, "Neutral AH prices don't update crafting prices." end
	local list, seen = {}, {}
	for _, id in ipairs(itemIDs or {}) do
		if type(id) == "number" and id > 0 and not seen[id] then
			seen[id] = true
			local skipBound = ns.Prices and ns.Prices.IsBoundMaterial and ns.Prices.IsBoundMaterial(id)
			local skipVendor = ns.Prices and ns.Prices.BuysAtVendor and ns.Prices.BuysAtVendor(id)
			if not skipBound and not skipVendor then
				list[#list + 1] = id
			end
		end
	end
	if #list == 0 then return false, "Nothing on the auction house to refresh for this recipe." end
	Search.Drop(REFRESH_OWNER)
	local cur = { label = label or "recipe", total = #list, done = 0, updated = 0, onUpdate = onUpdate }
	refreshState = cur
	if onUpdate then onUpdate(cur, false) end
	tell()
	for _, id in ipairs(list) do
		local itemKey = { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
		local info = C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(itemKey)
		local commodity = info and info.isCommodity
		Search.Request(REFRESH_OWNER, itemKey, "auto", function(results)
			if refreshState ~= cur then return end
			cur.done = cur.done + 1
			if results and results.rows and results.rows[1] then
				cur.updated = cur.updated + 1
				if ns.Prices and ns.Prices.MarkLiveRefresh then ns.Prices.MarkLiveRefresh(id) end
			end
			if cur.done >= cur.total then
				refreshState = nil
				redraw()
				if cur.onUpdate then cur.onUpdate(cur, true) end
			elseif cur.onUpdate then
				cur.onUpdate(cur, false)
			end
			tell()
		end, commodity)
	end
	return true
end

function PriceScan.Refreshing()
	return refreshState
end

-- The scan that's running, as { items, pages }, or nil; and what the last one said.
function PriceScan.State()
	return state, lastMessage
end

-- `listener` is called when a scan starts, reads a page or ends.
function PriceScan.Watch(listener)
	listeners[#listeners + 1] = listener
end

-- Whether the scan that starts by itself is due: the option is on, scanning is
-- Craftonomics' to do (see Prices.ScansItself), we're not at a Neutral AH, and
-- the last one is old enough.
local function autoDue()
	if isNeutralAH() then return false end
	if not ns.db.autoScan or not ns.Prices.ScansItself() then return false end
	local seconds = PriceScan.Seconds()
	return not seconds or seconds >= AUTO_EVERY
end

-- Testing: where the scan stands.
function PriceScan.Explain()
	local say = ns.Shopping.Say
	local b = loadBucket(false)
	local known = 0
	for _ in pairs(b and b.prices or {}) do known = known + 1 end
	say(format("Testing: realm %s, %d prices known, last full scan %s (%s items). Price source: %s.",
		tostring(b and b.realm), known, tostring(b and b.save and b.save.time and date("%Y-%m-%d %H:%M", b.save.time)),
		tostring(b and b.save and b.save.count), tostring(ns.Prices.Scanner())))
	if isNeutralAH() or buckets.neutral then
		local nb = loadBucket(true)
		local nKnown = 0
		for _ in pairs(nb and nb.prices or {}) do nKnown = nKnown + 1 end
		say(format("  Neutral AH: realm %s, %d prices known, last scan %s (%s items).",
			tostring(nb and nb.realm), nKnown,
			tostring(nb and nb.save and nb.save.time and date("%Y-%m-%d %H:%M", nb.save.time)),
			tostring(nb and nb.save and nb.save.count)))
	end
	if state then
		say(format("  Scanning: %d items, %d lines in %d pages, disturbed %s, neutral %s.", state.items, state.rows,
			state.pages, tostring(state.disturbed), tostring(state.neutral)))
	end
	say(format("  Last message: %s. Last problem: %s.", tostring(lastMessage), tostring(Search.lastProblem)))
end

---------------------------------------------------------------------------
-- Vendors
---------------------------------------------------------------------------

-- Notes what the vendor you're at sells for gold, with no limit on how many.
local function readVendor()
	CraftonomicsDB.vendorSeen = CraftonomicsDB.vendorSeen or {}
	local seen = CraftonomicsDB.vendorSeen
	for index = 1, GetMerchantNumItems() do
		local info = C_MerchantFrame.GetItemInfo(index)
		local link = GetMerchantItemLink(index)
		local itemID = link and C_Item.GetItemInfoInstant(link)
		if info and itemID and not info.hasExtendedCost and (info.price or 0) > 0 and info.numAvailable == -1 then
			seen[itemID] = math.floor(info.price / math.max(info.stackCount or 1, 1) + 0.5)
		end
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("MERCHANT_SHOW")
events:SetScript("OnEvent", function(_, event)
	if event == "MERCHANT_SHOW" then
		readVendor()
	elseif event == "AUCTION_HOUSE_CLOSED" then
		if refreshState then
			refreshState = nil
			Search.Drop(REFRESH_OWNER)
		end
		if state then finish("The scan stopped when the auction house closed. The prices it read so far are kept.") end
		-- The prices looked up one by one go into their own bucket's save.
		for _, b in pairs(buckets) do
			if b.unsaved and b.prices then packBucket(b) end
		end
	else
		C_Timer.After(AUTO_DELAY, function()
			if Search.IsOpen() and not state and ns.db and autoDue() then PriceScan.Start(true) end
		end)
	end
end)
