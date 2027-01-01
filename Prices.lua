-- Craftonomics: prices from TradeSkillMaster or Auctionator, TSM prices another
-- character saved when TSM isn't loaded here (see SavedPrices.lua), or Craft
-- Profit's own scan of the auction house (see PriceScan.lua).
local ADDON_NAME, ns = ...

local Prices = {}
ns.Prices = Prices

-- Whether the Price addon option lets TSM's prices in.
local function wantsTSM()
	return ns.db.provider == "auto" or ns.db.provider == "tsm" or ns.db.provider == "fresh"
end

local function tsmAvailable()
	return wantsTSM() and TSM_API and TSM_API.GetCustomPriceValue
end

-- Whether TSM's prices come from another character's save: TSM isn't loaded here.
local function savedPrices()
	return wantsTSM() and not (TSM_API and TSM_API.GetCustomPriceValue) and ns.SavedPrices.InUse()
end

local function auctionatorAPI()
	if ns.db.provider ~= "auto" and ns.db.provider ~= "auctionator" and ns.db.provider ~= "fresh" then return end
	return Auctionator and Auctionator.API and Auctionator.API.v1
end

-- Craftonomics' own scan: the last one asked with Automatic, so it prices what
-- nobody else does, and the only one when it's the Price addon picked.
local function ownScan()
	if ns.db.provider == "auto" or ns.db.provider == "own" or ns.db.provider == "fresh" then return ns.PriceScan end
end

-- TSM's price type for the lowest auction right now. A scan of the auction
-- house gives the same kind of price, so only for this type can TSM and a scan
-- stand in for each other.
local LOWEST = "dbminbuyout"
local scanHistoryMarket -- defined with historyStats below

-- Applies the non-TSM scan sale price choice ("lowest" | "market" | "lower") to a
-- crafted item's buyout price from Auctionator or Craftonomics' own scan.
local function applyScanSaleMode(lowest, link, itemID)
	if not lowest then return end
	local mode = ns.db and ns.db.scanSalePrice
	if mode ~= "market" and mode ~= "lower" then return lowest end
	local market = scanHistoryMarket and scanHistoryMarket(link, itemID) or nil
	if not market then return lowest end
	if mode == "market" then return market end
	return math.min(lowest, market)
end

-- Short-TTL caches for expensive TSM API calls (`GetCustomPriceValue` and
-- `ToItemString`), wiped whenever prices may have changed or after 5 seconds.
local TSM_CACHE_TTL = 5
local TSM_CACHE_MAX = 40000
local tsmCache, tsmCacheCount, tsmCacheAt, tsmCacheFn = {}, 0, 0, nil
local tsmStringCache, tsmStringCount, tsmStringFn = {}, 0, nil

-- Other addons' APIs can change or throw on items they don't know, so every
-- call into them is guarded. A failed lookup is just "no price".
local function tsmValue(source, itemString)
	local fn = TSM_API and TSM_API.GetCustomPriceValue
	if not fn then return end
	local now = GetTime and GetTime() or 0
	if tsmCacheFn ~= fn or (now - tsmCacheAt) >= TSM_CACHE_TTL or tsmCacheCount >= TSM_CACHE_MAX then
		wipe(tsmCache)
		tsmCacheCount, tsmCacheAt, tsmCacheFn = 0, now, fn
	end
	local cacheKey = source .. "\0" .. itemString
	local cached = tsmCache[cacheKey]
	if cached ~= nil then return cached or nil end
	local ok, value = pcall(fn, source, itemString)
	local result = (ok and value and value > 0) and value or false
	tsmCache[cacheKey] = result
	tsmCacheCount = tsmCacheCount + 1
	return result or nil
end

local function tsmItemString(link)
	if not link then return end
	local fn = TSM_API and TSM_API.ToItemString
	if not fn then return end
	if tsmStringFn ~= fn or tsmStringCount >= TSM_CACHE_MAX then
		wipe(tsmStringCache)
		tsmStringCount, tsmStringFn = 0, fn
	end
	local cached = tsmStringCache[link]
	if cached ~= nil then return cached or nil end
	local ok, itemString = pcall(fn, link)
	local result = (ok and itemString) and itemString or false
	tsmStringCache[link] = result
	tsmStringCount = tsmStringCount + 1
	return result or nil
end

local function auctionatorValue(fn, arg)
	if not fn then return end
	local ok, value = pcall(fn, ADDON_NAME, arg)
	if ok and value and value > 0 then return value end
end

-- Where Auctionator keeps the times of its scans: in its own saved state, not its
-- API, so a change on its side just means no answer.
local AUCTIONATOR_SCANS = { "TimeOfLastReplicateScan", "TimeOfLastBrowseScan", "TimeOfLastGetAllScan" }

-- When Auctionator last scanned the auction house (seconds since 1970), or nil.
local function auctionatorScanned()
	local state = Auctionator and Auctionator.SavedState
	if type(state) ~= "table" then return nil end
	local last = 0
	for _, key in ipairs(AUCTIONATOR_SCANS) do
		if type(state[key]) == "number" and state[key] > last then last = state[key] end
	end
	return last > 0 and last or nil
end

---------------------------------------------------------------------------
-- The freshest prices
---------------------------------------------------------------------------

-- What each source is called in the footer (full and compact).
local FRESH_NAMES = { tsm = "TSM", saved = "Saved TSM", own = "Craftonomics' scan", auctionator = "Auctionator's scan" }
local FRESH_COMPACT = { tsm = "TSM", saved = "Saved TSM", own = "Scan", auctionator = "Auctionator" }
-- The sources newest first, and when that was worked out (see freshest).
local freshList, freshAt
local historyCache, historyCacheStamp
-- Item dbKey -> time() when Auctionator last recorded a live scan/search price.
local auctionatorSeenAt = {}
local auctionatorHooked, auctionatorRefreshDue = false, false
-- ItemID -> time() explicitly refreshed at the AH via Refresh AH prices (wins over
-- stale TSM/Auctionator prices for up to LIVE_REFRESH_TTL seconds, even after leaving the AH).
local LIVE_REFRESH_TTL = 900
local liveRefreshed = {}

-- Marks `itemID` as freshly checked on the live AH so its live PriceScan price
-- immediately takes effect regardless of the chosen Price addon.
function Prices.MarkLiveRefresh(itemID)
	if not itemID then return end
	liveRefreshed[itemID] = time()
	Prices.ClearCache()
end

local function liveRefreshStillFresh(itemID)
	local at = itemID and liveRefreshed[itemID]
	if not (at and time() - at <= LIVE_REFRESH_TTL) then return false end
	local auctSeen = auctionatorSeenAt[tostring(itemID)]
	if auctSeen and auctSeen > at then return false end
	local auctScan = auctionatorScanned()
	if auctScan and auctScan > at then return false end
	return true
end

local function liveRefreshMaterial(itemID)
	if not liveRefreshStillFresh(itemID) then return end
	local value = ns.PriceScan and ns.PriceScan.Material and ns.PriceScan.Material(itemID)
	if value then return value, "own" end
end

local function liveRefreshSale(link, itemID)
	local id = itemID or (type(link) == "string" and tonumber(link:match("item:(%d+)")))
	if not liveRefreshStillFresh(id) then return end
	local value = ns.PriceScan and ns.PriceScan.Sale and ns.PriceScan.Sale(link, itemID)
	if value then return value, "own" end
end

-- Clears cached TSM lookups, history stats and freshness.
function Prices.ClearCache()
	wipe(tsmCache)
	tsmCacheCount, tsmCacheAt, tsmCacheFn = 0, 0, nil
	wipe(tsmStringCache)
	tsmStringCount, tsmStringFn = 0, nil
	freshAt, freshList = nil, nil
	historyCache, historyCacheStamp = nil, nil
end

-- Clears cached history/freshness and redraws open windows after Auctionator writes new prices.
local function refreshFromAuctionator()
	auctionatorRefreshDue = false
	Prices.ClearCache()
	if not ns.db then return end
	if ns.Planner and ns.Planner.Reset then ns.Planner.Reset() end
	if ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
	if ns.BestCrafts and ns.BestCrafts.Reprice then ns.BestCrafts.Reprice(true) end
	if ns.BestCraftsList and ns.BestCraftsList.Refresh then ns.BestCraftsList.Refresh() end
	if ns.AllRecipesWindow and ns.AllRecipesWindow.RefreshPrices then ns.AllRecipesWindow.RefreshPrices() end
	if ns.RecipeProfit and ns.RecipeProfit.Refresh then ns.RecipeProfit.Refresh() end
	if ns.ShoppingList and ns.ShoppingList.Refresh then ns.ShoppingList.Refresh() end
	if ns.Sell and ns.Sell.Redraw then ns.Sell.Redraw() end
	if ns.API and ns.API.NotifyPricesChanged then ns.API.NotifyPricesChanged() end
end

-- Watches Auctionator's database writes so single-item scans update "Freshest prices"
-- and trigger a debounced UI refresh. Safe to call repeatedly.
function Prices.HookAuctionator()
	if auctionatorHooked then return end
	local db = Auctionator and Auctionator.Database
	if not (hooksecurefunc and db and db.SetPrice) then return end
	auctionatorHooked = true
	hooksecurefunc(db, "SetPrice", function(_, dbKey)
		if dbKey ~= nil and not (ns.AuctionSearch and ns.AuctionSearch.IsNeutral and ns.AuctionSearch.IsNeutral()) then
			auctionatorSeenAt[tostring(dbKey)] = time()
		end
		freshAt = nil
		historyCache, historyCacheStamp = nil, nil
		if not auctionatorRefreshDue and C_Timer and C_Timer.After then
			auctionatorRefreshDue = true
			C_Timer.After(0.5, refreshFromAuctionator)
		end
	end)
end

local hookEvents = CreateFrame("Frame")
hookEvents:RegisterEvent("PLAYER_LOGIN")
hookEvents:RegisterEvent("ADDON_LOADED")
hookEvents:RegisterEvent("AUCTION_HOUSE_SHOW")
hookEvents:RegisterEvent("AUCTION_HOUSE_CLOSED")
hookEvents:SetScript("OnEvent", function(_, event, arg1)
	if event == "AUCTION_HOUSE_SHOW" or event == "AUCTION_HOUSE_CLOSED" then
		if event == "AUCTION_HOUSE_SHOW" then Prices.HookAuctionator() end
		Prices.ClearCache()
	elseif event == "PLAYER_LOGIN" or arg1 == "Auctionator" then
		Prices.HookAuctionator()
	end
end)

-- With "Freshest prices" as the Price addon: who has prices, newest first:
-- { { name = "tsm" | "saved" | "own" | "auctionator", seconds = how old its prices are } ... }.
-- TSM's are as old as its desktop app's last download, saved TSM's as old as its
-- download/save, and a scan's as old as the scan. Worked out again at most once
-- a second. Nil when the choice isn't on. When TSM is loaded without a known
-- download time, scans still compare against each other and TSM remains fallback.
local function freshest()
	if ns.db.provider ~= "fresh" then return end
	local now = GetTime()
	if freshAt and now - freshAt < 1 then return freshList or nil end
	freshAt, freshList = now, false
	local list = {}
	if TSM_API and TSM_API.GetCustomPriceValue then
		local downloaded = ns.SavedPrices and ns.SavedPrices.TSMDownloaded and ns.SavedPrices.TSMDownloaded()
		if downloaded then
			list[#list + 1] = { name = "tsm", seconds = math.max(time() - downloaded, 0) }
		end
	elseif savedPrices() then
		local info = ns.SavedPrices and ns.SavedPrices.FreshInfo and ns.SavedPrices.FreshInfo()
		if info then
			list[#list + 1] = {
				name = "saved",
				seconds = info.seconds,
				matSource = info.matSource,
				saleSource = info.saleSource,
			}
		end
	end
	local scanned = ns.PriceScan.Seconds()
	if scanned then list[#list + 1] = { name = "own", seconds = scanned } end
	local auctionator = Auctionator and Auctionator.API and Auctionator.API.v1 and auctionatorScanned()
	if auctionator then list[#list + 1] = { name = "auctionator", seconds = math.max(time() - auctionator, 0), at = auctionator } end
	table.sort(list, function(a, b) return a.seconds < b.seconds end)
	freshList = list
	return list
end

-- That list for a price of TSM's type `source` (the one picked for materials, or
-- for crafted items). With TSM loaded, only its lowest auction is a price a scan
-- can stand in for; any other type prices as with Automatic. Saved TSM entries
-- only compete in the list when saved with Lowest auction; otherwise fresh scans
-- still compare and saved TSM stays as fallback.
local function freshFor(source, isSale)
	local list = freshest()
	if not list or #list == 0 then return end
	if TSM_API and TSM_API.GetCustomPriceValue and source ~= LOWEST then return end
	local out
	for i, entry in ipairs(list) do
		local skip = entry.name == "saved"
			and (isSale and entry.saleSource or entry.matSource) ~= LOWEST
		if skip then
			if not out then
				out = {}
				for j = 1, i - 1 do out[j] = list[j] end
			end
		elseif out then
			out[#out + 1] = entry
		end
	end
	local result = out or list
	return #result > 0 and result or nil
end

-- Whether Auctionator saw the item in its last scan, going by how many days ago
-- it last saw it (`ageOf` is its function for that) and when that scan ran.
-- Comparing day buckets avoids rejecting a fresh scan taken right before rollover.
local function auctionatorSaw(ageOf, arg, source)
	if not ageOf then return false end
	local ok, age = pcall(ageOf, ADDON_NAME, arg)
	if not (ok and type(age) == "number") then return false end
	local dayZero = Auctionator and Auctionator.Constants and Auctionator.Constants.SCAN_DAY_0
	if dayZero and source.at then
		local today = math.floor((time() - dayZero) / 86400)
		local scanDay = math.floor((source.at - dayZero) / 86400)
		return age <= math.max(today - scanDay, 0)
	end
	return age <= math.ceil(source.seconds / 86400)
end

local function auctionatorCheckedSeconds(itemID)
	local at = itemID and auctionatorSeenAt[tostring(itemID)]
	return at and math.max(time() - at, 0) or nil
end

local function fresherLiveLookup(itemID, ownChecked, ownFn, auctFn, limit)
	local auctChecked = auctionatorCheckedSeconds(itemID)
	if not (ownChecked and ownChecked <= limit) then ownChecked = nil end
	if not (auctChecked and auctChecked <= limit) then auctChecked = nil end
	if not (ownChecked or auctChecked) then return end
	local preferOwn = ownChecked and (not auctChecked or ownChecked < auctChecked)
	if preferOwn then
		local v = ownFn()
		if v then return v, "own" end
		if auctChecked then
			v = auctFn()
			if v then return v, "auctionator" end
		end
	else
		local v = auctFn()
		if v then return v, "auctionator" end
		if ownChecked then
			v = ownFn()
			if v then return v, "own" end
		end
	end
end

-- Fresh Auctionator price for a link/itemID: checks link age first so gear item
-- levels match, and falls back to itemID when the link isn't cached or keyed.
local function auctionatorFreshSale(api, link, id, source)
	if not api then return end
	if api.GetAuctionAgeByItemLink then
		local ok, age = pcall(api.GetAuctionAgeByItemLink, ADDON_NAME, link)
		if ok and type(age) == "number" then
			if not auctionatorSaw(api.GetAuctionAgeByItemLink, link, source) then return end
			return auctionatorValue(api.GetAuctionPriceByItemLink, link)
				or (id and auctionatorValue(api.GetAuctionPriceByItemID, id))
		end
	end
	if id and auctionatorSaw(api.GetAuctionAgeByItemID, id, source) then
		return auctionatorValue(api.GetAuctionPriceByItemLink, link)
			or auctionatorValue(api.GetAuctionPriceByItemID, id)
	end
end

-- A material's price from the freshest source that has it, and which that is. A
-- scan only counts for what it saw up for sale: an item nobody had up keeps an
-- older price there. Nil when none has it that fresh.
local function freshMaterial(itemID)
	local list = freshFor(ns.db.matSource, false)
	if not list then return end
	-- Single-item lookups since the newest scan: nothing is fresher than those.
	local api = auctionatorAPI()
	local live, liveFrom = fresherLiveLookup(
		itemID,
		ns.PriceScan.MaterialChecked(itemID),
		function() return ns.PriceScan.Material(itemID) end,
		function() return api and auctionatorValue(api.GetAuctionPriceByItemID, itemID) end,
		list[1].seconds
	)
	if live then return live, liveFrom end
	for _, source in ipairs(list) do
		local value
		if source.name == "tsm" then
			value = tsmValue(ns.db.matSource, "i:" .. itemID)
		elseif source.name == "saved" then
			value = ns.SavedPrices.Material(itemID)
		elseif source.name == "own" then
			value = ns.PriceScan.MaterialInLastScan(itemID) and ns.PriceScan.Material(itemID)
		else
			value = api and auctionatorSaw(api.GetAuctionAgeByItemID, itemID, source)
				and auctionatorValue(api.GetAuctionPriceByItemID, itemID)
		end
		if value then return value, source.name end
	end
end

-- The same for a crafted item, by its link. `tsmSource` is TSM's price type to
-- go by: the one picked for crafted items unless given.
local function freshSale(link, itemID, tsmSource)
	local rawLowest = tsmSource == LOWEST
	tsmSource = tsmSource or ns.db.saleSource
	local list = freshFor(tsmSource, true)
	if not list then return end
	local id = itemID or (type(link) == "string" and tonumber(link:match("item:(%d+)")))
	local api = auctionatorAPI()
	local live, liveFrom = fresherLiveLookup(
		id,
		ns.PriceScan.SaleChecked(link, itemID),
		function() return ns.PriceScan.Sale(link, itemID) end,
		function()
			if not api then return end
			return auctionatorValue(api.GetAuctionPriceByItemLink, link)
				or (id and auctionatorValue(api.GetAuctionPriceByItemID, id))
		end,
		list[1].seconds
	)
	if live then return rawLowest and live or applyScanSaleMode(live, link, id), liveFrom end
	for _, source in ipairs(list) do
		local value
		if source.name == "tsm" then
			local itemString = tsmItemString(link)
			value = itemString and tsmValue(tsmSource, itemString)
		elseif source.name == "saved" then
			value = ns.SavedPrices.Sale(link, itemID)
		elseif source.name == "own" then
			value = ns.PriceScan.SaleInLastScan(link, itemID) and ns.PriceScan.Sale(link, itemID)
			if value and not rawLowest then value = applyScanSaleMode(value, link, id) end
		else
			value = auctionatorFreshSale(api, link, id, source)
			if value and not rawLowest then value = applyScanSaleMode(value, link, id) end
		end
		if value then return value, source.name end
	end
end

-- What a vendor sells an item for, in copper (nil if no vendor sells it, or
-- nobody knows). On WoW Forever, common reagents (thread, flux, vials...) are
-- known before a price addon has seen a vendor sell them (Data\Forever.lua).
function Prices.Vendor(itemID)
	local api, own = auctionatorAPI(), ownScan()
	return (tsmAvailable() and tsmValue("vendorbuy", "i:" .. itemID))
		or (savedPrices() and ns.SavedPrices.Vendor(itemID))
		or (api and auctionatorValue(api.GetVendorPriceByItemID, itemID))
		or (own and own.Vendor(itemID))
		or (ns.VENDOR_PRICES and ns.VENDOR_PRICES[itemID])
		-- Price addons may not know vellums, and a vendor always has them.
		or (itemID == ns.VELLUM_ITEM and ns.VELLUM_PRICE or nil)
end

-- Whether Craftonomics' own scan or a live AH lookup during this session saw
-- `itemID`/`link` more recently than Auctionator, so Automatic mode doesn't
-- serve a stale Auctionator price over a fresher faction AH scan or lookup.
local function ownFresherThanAuctionator(api, own, itemID, link)
	if not (api and own) then return false end
	local id = itemID or (type(link) == "string" and tonumber(link:match("item:(%d+)")))
	local auctAgeDays, ageFn, ageArg
	if link and api.GetAuctionAgeByItemLink then
		local ok, age = pcall(api.GetAuctionAgeByItemLink, ADDON_NAME, link)
		if ok and type(age) == "number" then auctAgeDays, ageFn, ageArg = age, api.GetAuctionAgeByItemLink, link end
	end
	if auctAgeDays == nil and id and api.GetAuctionAgeByItemID then
		local ok, age = pcall(api.GetAuctionAgeByItemID, ADDON_NAME, id)
		if ok and type(age) == "number" then auctAgeDays, ageFn, ageArg = age, api.GetAuctionAgeByItemID, id end
	end
	local auctChecked = auctionatorCheckedSeconds(id)
	local auctScanAt = auctionatorScanned()
	local auctScanSec = auctScanAt and math.max(time() - auctScanAt, 0) or nil
	local auctSawInScan = auctScanAt ~= nil and ageFn ~= nil
		and auctionatorSaw(ageFn, ageArg, { at = auctScanAt, seconds = auctScanSec })

	-- 1. Live single-item faction AH lookup during this session.
	local ownChecked
	if link then
		ownChecked = own.SaleChecked and own.SaleChecked(link, id) or nil
	else
		ownChecked = own.MaterialChecked and own.MaterialChecked(id) or nil
	end
	if type(ownChecked) == "number" then
		if (not auctChecked or ownChecked < auctChecked)
			and (not (auctSawInScan and auctScanSec) or ownChecked < auctScanSec) then
			return true
		end
	end

	-- 2. Verified full Craftonomics faction AH scan that saw this item.
	local ownScanSec = own.Seconds and own.Seconds()
	local ownInLast = false
	if type(ownScanSec) == "number" then
		if link then
			ownInLast = own.SaleInLastScan ~= nil and own.SaleInLastScan(link, id) == true
		else
			ownInLast = own.MaterialInLastScan ~= nil and own.MaterialInLastScan(id) == true
		end
	end
	if not ownInLast then return false end
	if auctChecked and auctChecked <= ownScanSec then return false end
	local rawOwnAge
	if link then
		rawOwnAge = own.SaleAge and own.SaleAge(link) or nil
	else
		rawOwnAge = own.MaterialAge and own.MaterialAge(id) or nil
	end
	local ownAgeDays = type(rawOwnAge) == "number" and rawOwnAge or math.floor(ownScanSec / 86400)

	if not auctScanSec or ownScanSec < auctScanSec then
		-- Yield if Auctionator passively saw the item on a strictly newer day
		-- (allowing 1 day for UTC vs Auctionator's local SCAN_DAY_0 rollover).
		if auctAgeDays ~= nil and (auctAgeDays + 1) < ownAgeDays then return false end
		return true
	end
	-- Auctionator scanned more recently, but did not see this item in that scan.
	if not auctSawInScan and (auctAgeDays == nil or ownAgeDays < auctAgeDays) then
		return true
	end
	return false
end

-- What a material costs on the auction house, in copper, and where that price came
-- from ("tsm" | "saved" | "auctionator" | "own"). Nil if nobody knows.
local function auctionPriceFrom(itemID)
	local live, liveFrom = liveRefreshMaterial(itemID)
	if live then return live, liveFrom end
	local api, own = auctionatorAPI(), ownScan()
	-- Freshest prices: the newest source that has it. Failing that, as with Automatic.
	local fresh, freshFrom = freshMaterial(itemID)
	if fresh then return fresh, freshFrom end
	if tsmAvailable() then
		local value = tsmValue(ns.db.matSource, "i:" .. itemID)
		if value then return value, "tsm" end
	elseif savedPrices() then
		local value = ns.SavedPrices.Material(itemID)
		if value then return value, "saved" end
	end
	if api and own and ns.db.provider == "auto" and ownFresherThanAuctionator(api, own, itemID) then
		local ownValue = own.Material(itemID)
		if ownValue then return ownValue, "own" end
	end
	local value = api and auctionatorValue(api.GetAuctionPriceByItemID, itemID)
	if value then return value, "auctionator" end
	value = own and own.Material(itemID)
	if value then return value, "own" end
end

-- What a material costs on the auction house, in copper (nil if nobody knows).
local function auctionPrice(itemID)
	return (auctionPriceFrom(itemID))
end

local function vendorMode()
	local mode = ns.db and ns.db.vendorBuy
	if mode == "vendor" or mode == "ah" or mode == "cheapest" then return mode end
	return (ns.db and ns.db.vendorOnAH) and "ah" or "vendor"
end

-- What a material costs you, in copper, and where that price came from:
-- "craft" | "vendor" | "tsm" | "saved" | "auctionator" | "own".
function Prices.MaterialFrom(itemID)
	local crafted = ns.Chains and ns.Chains.Cost and ns.Chains.Cost(itemID)
	if crafted then return crafted, "craft" end
	local vendor = Prices.Vendor(itemID)
	local mode = vendorMode()
	if vendor and mode == "vendor" then return vendor, "vendor" end
	local auction, from = auctionPriceFrom(itemID)
	if vendor and mode == "cheapest" then
		if auction and auction < vendor then return auction, from end
		return vendor, "vendor"
	end
	if auction then return auction, from end
	if vendor then return vendor, "vendor" end
end

-- What a material costs you, in copper (nil if nobody knows): what it costs to
-- buy, or what crafting it costs when the crafting strategy crafts it (WoW
-- Forever's Craft myself and Cheapest way, see Chains.lua).
function Prices.Material(itemID)
	return (Prices.MaterialFrom(itemID))
end

-- Human-readable name for a price source key returned by SaleFrom / MaterialFrom.
function Prices.SourceName(from, isMaterial)
	if from == "vendor" then return "Vendor" end
	if from == "tsm" then
		local key = isMaterial and ns.db.matSource or ns.db.saleSource
		return "TSM (" .. ns.TSMSourceText(key) .. ")"
	end
	if from == "saved" then return "Saved TSM" end
	if from == "auctionator" then return "Auctionator" end
	if from == "own" then return "Craftonomics' scan" end
	if from == "craft" then return "Crafted" end
end

-- Whether materials a vendor sells are bought from a vendor.
function Prices.BuysAtVendor(itemID)
	local vendor = Prices.Vendor(itemID)
	if not vendor then return false end
	local mode = vendorMode()
	if mode == "vendor" then return true end
	if mode == "cheapest" then
		local auction = auctionPrice(itemID)
		return not (auction and auction < vendor)
	end
	return false
end

-- What buying a material costs, in copper (nil if nobody knows), whatever the
-- crafting strategy.
function Prices.Buy(itemID)
	local vendor = Prices.Vendor(itemID)
	local mode = vendorMode()
	if vendor and mode == "vendor" then return vendor end
	local auction = auctionPrice(itemID)
	if vendor and mode == "cheapest" then
		if auction and auction < vendor then return auction end
		return vendor
	end
	return auction or vendor
end

-- Bind types that can be traded on the auction house (None, BoE, BoU).
local TRADEABLE_BINDS = { [0] = true, [2] = true, [3] = true }

-- Whether an item is bound (Bind on Pickup, quest, warbound) and therefore
-- cannot be sold on the auction house.
function Prices.IsBindOnPickup(link, itemID)
	local ref = link or itemID
	if not ref then return false end
	if itemID and ns.BOP_MATERIALS and ns.BOP_MATERIALS[itemID] then return true end
	if C_Item and C_Item.GetItemInfo then
		local bindType = select(14, C_Item.GetItemInfo(ref))
		if bindType ~= nil then return not TRADEABLE_BINDS[bindType] end
		if itemID and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
	end
	return false
end

-- Whether a reagent item is bound (BoP, quest, warbound) and therefore cannot
-- be bought on the auction house. Checks the Forever static set first so rows
-- price immediately before C_Item.GetItemInfo caches the item.
function Prices.IsBoundMaterial(itemID)
	return Prices.IsBindOnPickup(nil, itemID)
end

-- With "Buy from AH" on: when the auction house asks more for a material than a
-- vendor does, both prices. Nil otherwise.
function Prices.VendorCheaper(itemID)
	if vendorMode() ~= "ah" then return end
	local vendor = Prices.Vendor(itemID)
	local auction = vendor and auctionPrice(itemID)
	if auction and auction > vendor then return vendor, auction end
end

-- What a crafted item sells for, in copper, and where that price came from:
-- "tsm", "saved" (TSM prices saved for alts), "auctionator" or "own" (Craft
-- Profit's scan). Uses the full link so quality and item level count.
function Prices.SaleFrom(link, itemID)
	local live, liveFrom = liveRefreshSale(link, itemID)
	if live then return live, liveFrom end
	-- Freshest prices: the newest source that has it. Failing that, as with Automatic.
	local fresh, from = freshSale(link, itemID)
	if fresh then return fresh, from end
	if tsmAvailable() then
		local itemString = tsmItemString(link)
		local value = itemString and tsmValue(ns.db.saleSource, itemString)
		if value then return value, "tsm" end
	elseif savedPrices() then
		local value = ns.SavedPrices.Sale(link, itemID)
		if value then return value, "saved" end
	end
	local api, own = auctionatorAPI(), ownScan()
	if api and own and ns.db.provider == "auto" and ownFresherThanAuctionator(api, own, itemID, link) then
		local ownValue = own.Sale(link, itemID)
		if ownValue then return applyScanSaleMode(ownValue, link, itemID), "own" end
	end
	if api then
		local value = auctionatorValue(api.GetAuctionPriceByItemLink, link)
			or (itemID and auctionatorValue(api.GetAuctionPriceByItemID, itemID))
		if value then return applyScanSaleMode(value, link, itemID), "auctionator" end
	end
	local value = own and own.Sale(link, itemID)
	if value then return applyScanSaleMode(value, link, itemID), "own" end
end

-- What a crafted item sells for, in copper (see Prices.SaleFrom).
function Prices.Sale(link, itemID)
	return (Prices.SaleFrom(link, itemID))
end

-- Price shown for each item in Craftonomics' Sell tab. Prefers a live price
-- seen on the auction house during this session (from Craftonomics' scan or a
-- live item lookup, or a newer Auctionator scan/lookup at a faction AH) so
-- running a Craftonomics AH scan immediately updates every row on the Sell tab;
-- falls back to Prices.Sale otherwise.
function Prices.SellTabPrice(link, itemID)
	local isNeutral = ns.AuctionSearch and ns.AuctionSearch.IsNeutral and ns.AuctionSearch.IsNeutral() or false
	local ownPrice, ownAt
	if ns.PriceScan and ns.PriceScan.SessionSale then
		ownPrice, ownAt = ns.PriceScan.SessionSale(link, itemID)
	end
	if isNeutral then
		if ownPrice then return ownPrice end
		return Prices.Sale(link, itemID)
	end
	if ownAt then
		local api = Auctionator and Auctionator.API and Auctionator.API.v1
		if api then
			local id = itemID or (type(link) == "string" and tonumber(link:match("item:(%d+)")))
			local seenAt = id and auctionatorSeenAt[tostring(id)] or nil
			local scanAt = auctionatorScanned()
			local auctAt = (seenAt and scanAt) and math.max(seenAt, scanAt) or (seenAt or scanAt)
			if auctAt and auctAt > ownAt then
				local value = auctionatorValue(api.GetAuctionPriceByItemLink, link)
					or (id and auctionatorValue(api.GetAuctionPriceByItemID, id))
				if value then return value end
			end
		end
	end
	if ownPrice then return ownPrice end
	return Prices.Sale(link, itemID)
end

local COSMETIC_ARMOR = (Enum and Enum.ItemArmorSubclass and Enum.ItemArmorSubclass.Cosmetic) or 5
local FISHING_POLE = (Enum and Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Fishingpole) or 20

-- Whether an item can be disenchanted at all. Only uncommon to epic weapons and
-- armor qualify, excluding shirts, tabards, cosmetic armor, fishing poles, and
-- items the game flags as non-disenchantable (notably Enchanting-crafted wands).
local function canDisenchant(link)
	if not link then return false end
	local itemID, _, _, equipLoc, _, classID, subClassID = C_Item.GetItemInfoInstant(link)
	if classID ~= Enum.ItemClass.Weapon and classID ~= Enum.ItemClass.Armor then return false end
	if equipLoc == "INVTYPE_BODY" or equipLoc == "INVTYPE_TABARD" then return false end
	if classID == Enum.ItemClass.Armor and subClassID == COSMETIC_ARMOR then return false end
	if classID == Enum.ItemClass.Weapon and subClassID == FISHING_POLE then return false end
	if itemID and ns.NON_DISENCHANTABLE and ns.NON_DISENCHANTABLE[itemID] then return false end
	local quality = (C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(link))
		or select(3, C_Item.GetItemInfo(link))
	if not quality or quality < Enum.ItemQuality.Uncommon or quality > Enum.ItemQuality.Epic then return false end
	return true, classID, quality
end

-- What disenchanting an item gives on average, in copper, and whose number it
-- is: "tsm" or "auctionator". Only uncommon to epic weapons and armor can be
-- disenchanted (TSM's number for anything else is what milling or prospecting
-- it gives). Nil for the rest, without either addon, and when neither can price
-- what it gives. Uses the full link so the item's level counts.
function Prices.Disenchant(link)
	if not canDisenchant(link) then return end
	if tsmAvailable() then
		local itemString = tsmItemString(link)
		local value = itemString and tsmValue("destroy", itemString)
		if value then return value, "tsm" end
	end
	local api = auctionatorAPI()
	local value = api and auctionatorValue(api.GetDisenchantPriceByItemLink, link)
	if value then return value, "auctionator" end
end

-- What an item disenchants into, from Craftonomics' own table (ns.DISENCHANTS,
-- WoW Forever only), as lines like "80%  1-2 Strange Dust". Nil without a row for
-- the item's kind, quality and level.
local function ownDisenchants(link, classID, quality)
	local byQuality = ns.DISENCHANTS and classID and ns.DISENCHANTS[classID]
	local rows = byQuality and byQuality[quality or 0]
	local level = rows and (C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo)(link)
	if not level then return end
	for _, row in ipairs(rows) do
		if level >= row[1] and level <= row[2] then
			local lines = {}
			for index = 3, #row do
				local chance, fewest, most, itemID = unpack(row[index])
				local name = ns.Format.ItemName(itemID)
				if name then
					name = ns.Format.RarityColored(itemID, name)
				else
					C_Item.RequestLoadItemDataByID(itemID)
					name = "Loading..."
				end
				lines[#lines + 1] = string.format("|cffffffff%s%%|r  %s %s", tostring(chance),
					fewest == most and tostring(fewest) or (fewest .. "-" .. most), name)
			end
			return lines
		end
	end
end

-- What an item disenchants into, as lines like "80%  1-2 Strange Dust": the
-- chance of each material and how many it gives. From Craftonomics' own table on
-- WoW Forever; for what that doesn't have, from Auctionator, which lists it
-- where it shows it on its own tooltips. That isn't part of Auctionator's API,
-- so a change on its side just means no list. Nil when neither has it.
function Prices.DisenchantsInto(link)
	local ok, classID, quality = canDisenchant(link)
	if not ok then return end
	local own = ownDisenchants(link, classID, quality)
	if own then return own end
	local list = Auctionator and Auctionator.Enchant and Auctionator.Enchant.GetDisenchantBreakdown
	if not list then return end
	local info = { C_Item.GetItemInfo(link) }
	if #info == 0 then return end
	local okList, lines = pcall(list, link, info)
	if not okList or type(lines) ~= "table" then return end
	local found = {}
	for _, line in ipairs(lines) do
		if type(line) == "string" then found[#found + 1] = strtrim(line) end
	end
	return #found > 0 and found or nil
end

-- Caps each rank's sale price at the price of every rank above it: nobody pays
-- more for rank 3 than for a better rank 5, so a higher listing for rank 3 is one
-- that doesn't sell. `sales` is rank -> price (nil without a price). Returns
-- rank -> capped price, and rank -> the higher rank that set the cap, for the
-- ranks it lowered.
function Prices.CapRanks(sales, maxRank)
	local capped, cappedBy = {}, {}
	local lowest, lowestRank
	for rank = maxRank, 1, -1 do
		local price = sales[rank]
		if price then
			if lowest and lowest < price then
				capped[rank], cappedBy[rank] = lowest, lowestRank
			else
				capped[rank] = price
				lowest, lowestRank = price, rank
			end
		end
	end
	return capped, cappedBy
end

-- How many of an item were up for sale the last day Auctionator scanned it, and
-- how many days ago that was (0 is today); nil when it has no count. Falls back
-- to Craftonomics' scan when Auctionator isn't used or has no count.
function Prices.Listed(link)
	local own = ownScan()
	if Prices.Scanner() == "own" then return own and own.Listed(link) end
	local db = Auctionator and Auctionator.Database
	local utilities = db and Auctionator.Utilities
	if db and db.GetPriceHistory and utilities and Auctionator.Constants then
		local ok, count, age = pcall(function()
			local keys
			utilities.DBKeyFromLink(link, function(found) keys = found end)
			keys = keys or { utilities.BasicDBKeyFromLink(link) }
			local today = math.floor((time() - Auctionator.Constants.SCAN_DAY_0) / 86400)
			for _, key in ipairs(keys) do
				-- Newest day first.
				for _, day in ipairs(db:GetPriceHistory(key)) do
					if day.available then return day.available, today - tonumber(day.rawDay) end
				end
			end
		end)
		if ok and count then return count, age end
	end
	if own then return own.Listed(link) end
end

-- Standard auction house deposit share of an item's vendor sell price, by
-- duration index: Retail (12h/24h/48h) or WoW Forever (2h/8h/24h).
local DEPOSIT_RATES = ns.QUALITY_CRAFTING and { 0.15, 0.30, 0.60 } or { 0.05, 0.20, 0.60 }

-- What putting `qty` of an item on the auction house costs as a deposit, for the
-- game's duration number `duration`, in copper, or nil when the game won't say.
-- You get it back when the auction sells, and lose it when it runs out unsold.
function Prices.Deposit(itemID, duration, qty)
	if C_AuctionHouse and C_AuctionHouse.CalculateCommodityDeposit then
		local ok, deposit = pcall(C_AuctionHouse.CalculateCommodityDeposit, itemID, duration, qty)
		if ok and type(deposit) == "number" and deposit > 0 then return deposit end
	end
	-- Non-commodities (gear, tools) have no commodity deposit: fall back to the
	-- game's vendor-sell formula (at least 1s per auction on Retail).
	local rate = DEPOSIT_RATES[duration]
	local vendorSell = rate and itemID and select(11, C_Item.GetItemInfo(itemID))
	if vendorSell and vendorSell > 0 then
		local each = math.floor(vendorSell * rate)
		if ns.QUALITY_CRAFTING and each < 100 then each = 100 end
		local deposit = each * (qty or 1)
		if deposit > 0 then return deposit end
	end
end

-- Expected deposit copper lost before an item sells at `saleRate`: the final
-- successful sale refunds its deposit, leaving `deposit * (1/saleRate - 1)`.
function Prices.ExpectedDeposit(deposit, saleRate)
	if not (deposit and deposit > 0 and saleRate and saleRate > 0) then return nil end
	if saleRate >= 1 then return 0 end
	return math.floor(deposit * (1 - saleRate) / saleRate + 0.5)
end

-- What a vendor pays for one of `link` / `itemID`, or nil when unsellable to vendors.
function Prices.VendorSell(link, itemID)
	local sell = C_Item and C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(link or itemID))
	return (type(sell) == "number" and sell > 0) and sell or nil
end

-- Auction duration index (1..#AUCTION_DURATIONS) used when estimating expected deposits.
function Prices.DepositDuration()
	local durations = ns.AUCTION_DURATIONS or {}
	local choice = ns.db and ns.db.depositDuration
	local picked = (choice and choice ~= "sell") and tonumber(choice) or nil
	if picked and durations[picked] then return picked end
	local sellDuration = ns.db and ns.db.sellDuration
	if sellDuration and durations[sellDuration] then return sellDuration end
	return #durations
end

-- Expected lost AH deposit fee for `made` crafted items, along with sale rate metadata:
-- `fee, rate, rateFrom, duration, sold, total`, or nil when unavailable / untrusted.
function Prices.ExpectedDepositFee(link, itemID, made)
	made = made or 1
	local id = itemID or (type(link) == "string" and tonumber(link:match("item:(%d+)")))
	if not (id and made > 0) then return nil end
	if Prices.HasSaleRate and not Prices.HasSaleRate() then return nil end
	local rate, rateFrom, sold, total = Prices.SaleRate(link or ("item:" .. id), id)
	local minSamples = ns.Sales and ns.Sales.MIN_DECISION_SAMPLES or 3
	if not (rate and rate > 0 and (rateFrom == "tsm" or (total or 0) >= minSamples)) then return nil end
	local duration = Prices.DepositDuration()
	local deposit
	if made == math.floor(made) then
		deposit = Prices.Deposit(id, duration, made)
	else
		local each = Prices.Deposit(id, duration, 1)
		deposit = each and (each * made) or nil
	end
	if not deposit then return nil end
	local fee = Prices.ExpectedDeposit(deposit, rate)
	return fee, rate, rateFrom, duration, sold, total
end

-- Net proceeds for `made` items given per-unit `unitAHPrice`:
-- for Bind on Pickup items (`isBoP` or detected via item bind type), always uses
-- the vendor sell price with 0 AH fees since they cannot be listed on the AH.
-- Whether disenchant value may be used as a craft's sale price for this item.
-- Opt-in via `ns.db.disenchantFloor` (off by default); BoP items additionally
-- require the current character to know Disenchant.
local function disenchantProceedsFor(link, itemID, made, bop)
	if not (ns.db and ns.db.disenchantFloor == true and link and Prices.Disenchant) then return nil end
	if bop then
		local knows = ns.CraftMetrics and ns.CraftMetrics.KnowsDisenchant and ns.CraftMetrics.KnowsDisenchant()
		if not knows then return nil end
	end
	local each = Prices.Disenchant(link)
	if each and each > 0 then return each * made end
end

-- Net gold proceeds from crafting `made` of an item.
-- For Bind on Pickup items, uses the vendor sell price (or disenchant value when
-- disenchantFloor is enabled and the character knows Disenchant) with 0 AH fees.
-- For tradeable items, subtracts the 5% AH cut (when enabled) and expected AH
-- deposit (when enabled), then floors at vendor sell price (when vendorFloor is
-- on) and disenchant value (when disenchantFloor is on). Returns `nil` when unpriced.
function Prices.NetProceeds(link, itemID, unitAHPrice, made, isBoP)
	made = made or 1
	local bop = isBoP == true or Prices.IsBindOnPickup(link, itemID)
	local deProceeds = disenchantProceedsFor(link, itemID, made, bop)
	if bop then
		local vendorUnit = Prices.VendorSell(link, itemID)
		local vendorProceeds = (vendorUnit and vendorUnit > 0) and (vendorUnit * made) or nil
		if deProceeds and deProceeds > (vendorProceeds or 0) then
			return deProceeds, {
				gross = deProceeds,
				ahCut = 0,
				expectedDeposit = 0,
				ahNet = nil,
				rawAhCut = 0,
				rawExpectedDeposit = 0,
				vendorProceeds = vendorProceeds,
				disenchantProceeds = deProceeds,
				soldToVendor = false,
				soldToDisenchant = true,
				bop = true,
				net = deProceeds,
			}
		end
		if not vendorProceeds then return nil end
		return vendorProceeds, {
			gross = vendorProceeds,
			ahCut = 0,
			expectedDeposit = 0,
			ahNet = nil,
			rawAhCut = 0,
			rawExpectedDeposit = 0,
			vendorProceeds = vendorProceeds,
			disenchantProceeds = deProceeds,
			soldToVendor = true,
			soldToDisenchant = false,
			bop = true,
			net = vendorProceeds,
		}
	end
	local vendorUnit = (not ns.db or ns.db.vendorFloor ~= false) and Prices.VendorSell(link, itemID) or nil
	local vendorProceeds = (vendorUnit and vendorUnit > 0) and (vendorUnit * made) or nil
	if not (unitAHPrice and unitAHPrice > 0) then
		if deProceeds and deProceeds > 0 then
			local soldToVendor = vendorProceeds ~= nil and vendorProceeds > deProceeds
			local net = soldToVendor and vendorProceeds or deProceeds
			return net, {
				gross = net,
				ahCut = 0,
				expectedDeposit = 0,
				ahNet = nil,
				rawAhCut = 0,
				rawExpectedDeposit = 0,
				vendorProceeds = vendorProceeds,
				disenchantProceeds = deProceeds,
				soldToVendor = soldToVendor,
				soldToDisenchant = not soldToVendor,
				net = net,
			}
		end
		return nil
	end
	local gross = unitAHPrice * made
	local ahCut = (ns.db and ns.db.ahCut) and (gross * (ns.AH_CUT or 0.05)) or 0
	local expectedDeposit, saleRate, rateFrom, duration, rateSold, rateTotal = 0, nil, nil, nil, nil, nil
	if ns.db and ns.db.subtractExpectedDeposit then
		local fee, r, rf, dur, rs, rt = Prices.ExpectedDepositFee(link, itemID, made)
		if fee then
			expectedDeposit, saleRate, rateFrom, duration, rateSold, rateTotal = fee, r, rf, dur, rs, rt
		end
	end
	local ahNet = gross - ahCut - expectedDeposit
	local soldToDisenchant = deProceeds ~= nil and deProceeds > ahNet and (not vendorProceeds or deProceeds > vendorProceeds)
	local soldToVendor = (not soldToDisenchant) and vendorProceeds ~= nil and vendorProceeds > ahNet
	local net = soldToDisenchant and deProceeds or (soldToVendor and vendorProceeds or ahNet)
	local noAHFees = soldToDisenchant or soldToVendor
	local details = {
		gross = gross,
		ahCut = noAHFees and 0 or ahCut,
		expectedDeposit = noAHFees and 0 or expectedDeposit,
		ahNet = ahNet,
		rawAhCut = ahCut,
		rawExpectedDeposit = expectedDeposit,
		vendorProceeds = vendorProceeds,
		disenchantProceeds = deProceeds,
		soldToVendor = soldToVendor,
		soldToDisenchant = soldToDisenchant,
		net = net,
		saleRate = saleRate,
		rateFrom = rateFrom,
		duration = duration,
		rateSold = rateSold,
		rateTotal = rateTotal,
	}
	return net, details
end

-- Whether TSM is loaded, or another character's save of its prices is used here.
function Prices.TSMInstalled()
	return (TSM_API ~= nil and TSM_API.GetCustomPriceValue ~= nil)
		or (ns.SavedPrices.InUse() and ns.SavedPrices.Age() ~= nil)
end

-- Whether the Market metrics option allows TSM ("tsm", the default, allows it; "own" forces local metrics).
local function metricsWantsTSM()
	return not (ns.db and ns.db.metricsSource == "own")
end

-- Whether market metrics may use local scan history / personal sale rate.
local function metricsAllowsLocal()
	return (ns.db and ns.db.metricsSource == "own") or not (ns.db and ns.db.provider == "tsm")
end

-- Whether TSM is used for metrics (follows Market metrics choice).
function Prices.HasTSM()
	return metricsWantsTSM() and Prices.TSMInstalled()
end

-- Whose scan of the auction house the prices here are as old as: "auctionator",
-- "own" (Craftonomics'), or nil with TSM's prices, which need none.
function Prices.Scanner()
	if tsmAvailable() or Prices.SavedAge() then return nil end
	if auctionatorAPI() then return "auctionator" end
	if ownScan() then return "own" end
end

-- Whether Craftonomics' scan may start by itself: its prices are in use, TSM's
-- aren't (they need no scan), and scanning is Craftonomics' part, or its scan is
-- the only price addon picked.
function Prices.ScansItself()
	-- Freshest prices: the scan has to keep up, where scanning is Craftonomics' part
	-- (not Auctionator's) and a scan can price something: without TSM, or with TSM's
	-- lowest auction as a price type.
	if ns.db.provider == "fresh" then
		local tsm = TSM_API and TSM_API.GetCustomPriceValue
		return ns.UsesOwn("ahPrice")
			and (not tsm or ns.db.matSource == LOWEST or ns.db.saleSource == LOWEST)
	end
	if tsmAvailable() or Prices.SavedAge() or not ownScan() then return false end
	return ns.db.provider == "own" or ns.UsesOwn("ahPrice")
end

-- How many days ago the saved TSM prices used here were saved, and the name of
-- the character who saved them. Nil when prices don't come from a save.
function Prices.SavedAge()
	if not savedPrices() then return end
	local age, name = ns.SavedPrices.Age()
	return age, name
end

-- How many sell per day across the region, from TSM, or nil without TSM or a
-- number. TSM rounds to whole numbers, so it's asked for a thousand times the
-- number and divided back.
function Prices.SoldPerDay(link)
	if not Prices.HasTSM() then return end
	if not (TSM_API and TSM_API.GetCustomPriceValue) then return ns.SavedPrices.SoldPerDay(link) end
	local itemString = tsmItemString(link)
	if not itemString then return end
	local value = tsmValue("dbregionsoldperday*1000", itemString)
	if value then return value / 1000 end
	return tsmValue("dbregionsoldperday", itemString)
end

-- Whether TSM's region sale rate takes the place of Sells/day and Listed (in the
-- Best crafts list and on the panel): on WoW Forever, and only with TSM loaded.
-- There TSM's sale rate pools every ruleset of the region (Normal, PvP...) into one
-- number. Elsewhere the sale rate shows beside them (see Prices.HasSaleRate).
function Prices.ShowsSaleRate()
	return not ns.QUALITY_CRAFTING and metricsWantsTSM() and TSM_API ~= nil and TSM_API.GetCustomPriceValue ~= nil
end

-- Which source provides sale rate right now: "tsm", "personal", or nil.
function Prices.SaleRateSource()
	if metricsWantsTSM() and TSM_API ~= nil and TSM_API.GetCustomPriceValue ~= nil then return "tsm" end
	if metricsAllowsLocal() and ns.Sales and ns.Sales.HasSaleRate and ns.Sales.HasSaleRate() then return "personal" end
end

-- Whether sale rate can be shown (from TSM, or from your own auction mail history).
function Prices.HasSaleRate()
	return Prices.SaleRateSource() ~= nil
end

local function itemNameFromLink(link, itemID)
	local id = itemID or (type(link) == "string" and tonumber(link:match("item:(%d+)")))
	local name = id and C_Item.GetItemNameByID(id)
	if name and name ~= "" then return name end
	if link and C_Item.GetItemInfo then
		local ok, infoName = pcall(C_Item.GetItemInfo, link)
		if ok and infoName and infoName ~= "" then return infoName end
	end
	if type(link) == "string" then
		local bracketed = link:match("%[(.-)%]")
		if bracketed then
			bracketed = bracketed:gsub("|A.-|a", ""):gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
			bracketed = strtrim(bracketed)
			if bracketed ~= "" then return bracketed end
		end
	end
end

-- The share of an item's auctions that sell (0..1), plus source ("tsm" | "personal")
-- and (for personal) sold and total finished auction counts.
function Prices.SaleRate(link, itemID)
	if metricsWantsTSM() and TSM_API and TSM_API.GetCustomPriceValue then
		local itemString = tsmItemString(link)
		if not itemString then return end
		local value = tsmValue("dbregionsalerate*1000", itemString)
		if value then return value / 1000, "tsm" end
		return
	end
	if metricsAllowsLocal() and ns.Sales and ns.Sales.SaleRate then
		local name = itemNameFromLink(link, itemID)
		if name then
			local rate, sold, total = ns.Sales.SaleRate(name)
			if rate then return rate, "personal", sold, total end
		end
	end
end

-- Windows and outlier rejection thresholds for in-game Market Value & Historical Price.
local MARKET_DAYS = 14
local HISTORICAL_DAYS = 60
local OUTLIER_LOW, OUTLIER_HIGH = 0.25, 2.5

local function trimmedAverage(points, weighted)
	local n = #points
	if n == 0 then return end
	if n == 1 then return math.floor(points[1].price + 0.5) end
	local sorted = {}
	for i, point in ipairs(points) do sorted[i] = point.price end
	table.sort(sorted)
	local median = n % 2 == 1 and sorted[(n + 1) / 2] or (sorted[n / 2] + sorted[n / 2 + 1]) / 2
	local low, high = 0, math.huge
	if n >= 3 then
		low, high = median * OUTLIER_LOW, median * OUTLIER_HIGH
	end
	local sum, weightTotal = 0, 0
	for _, point in ipairs(points) do
		if point.price >= low and point.price <= high then
			local w = weighted and (MARKET_DAYS - point.age) or 1
			sum = sum + point.price * w
			weightTotal = weightTotal + w
		end
	end
	if weightTotal <= 0 then return math.max(math.floor(median + 0.5), 1) end
	return math.max(math.floor(sum / weightTotal + 0.5), 1)
end

-- Computes 14-day recency-weighted Market Value and 60-day Historical Price from day -> lowestPrice.
local function computeMarketAndHistorical(byDay, todayDay)
	if type(byDay) ~= "table" or not todayDay then return end
	local marketPoints, histPoints = {}, {}
	local minAge, maxAge
	for day, price in pairs(byDay) do
		if type(day) == "number" and type(price) == "number" and price > 0 then
			local age = todayDay - day
			if age >= 0 and age < HISTORICAL_DAYS then
				local point = { age = age, price = price }
				histPoints[#histPoints + 1] = point
				if not minAge or age < minAge then minAge = age end
				if not maxAge or age > maxAge then maxAge = age end
				if age < MARKET_DAYS then marketPoints[#marketPoints + 1] = point end
			end
		end
	end
	local hasHistorical = #histPoints >= 3 and (maxAge - minAge) >= 2
	local hasMarket = #marketPoints >= 2 or (#marketPoints >= 1 and hasHistorical)
	local market = hasMarket and trimmedAverage(marketPoints, true) or nil
	local historical = (market and hasHistorical) and trimmedAverage(histPoints, false) or nil
	return market, historical
end

local function metricsOwnScan()
	if ns.db and ns.db.metricsSource == "own" then return ns.PriceScan end
	return ownScan()
end

local function hasAuctionatorHistory()
	return (auctionatorAPI() ~= nil or (ns.db and ns.db.metricsSource == "own"))
		and Auctionator ~= nil
		and Auctionator.Database ~= nil
		and Auctionator.Database.GetPriceHistory ~= nil
		and Auctionator.Utilities ~= nil
		and Auctionator.Constants ~= nil
		and Auctionator.Constants.SCAN_DAY_0 ~= nil
end

local function auctionatorHistory(link, itemID)
	if not hasAuctionatorHistory() then return end
	local db, utilities = Auctionator.Database, Auctionator.Utilities
	local target = link or (itemID and ("item:" .. itemID))
	if not target then return end
	local ok, byDay, todayDay = pcall(function()
		local keys
		utilities.DBKeyFromLink(target, function(found) keys = found end)
		keys = keys or { utilities.BasicDBKeyFromLink(target) }
		if #keys == 0 and itemID then keys = { tostring(itemID) } end
		local today = math.floor((time() - Auctionator.Constants.SCAN_DAY_0) / 86400)
		for _, key in ipairs(keys) do
			local entries = db:GetPriceHistory(key)
			if type(entries) == "table" and #entries > 0 then
				local map = {}
				for _, entry in ipairs(entries) do
					local day = tonumber(entry.rawDay)
					local price = tonumber(entry.minSeen)
					if day and price and price > 0 then
						local age = today - day
						if age >= 0 and age < HISTORICAL_DAYS then
							if not map[day] or price < map[day] then map[day] = price end
						end
					end
				end
				if next(map) then return map, today end
			end
		end
	end)
	if ok and byDay then return byDay, todayDay end
end

local function historyStats(link, itemID)
	if not (link or itemID) then return end
	local own = metricsOwnScan()
	local stamp = string.format("%d:%s:%s:%s:%d:%s",
		math.floor(time() / 86400),
		tostring(ns.db.provider),
		tostring(ns.db.metricsSource),
		tostring(ns.db.ahPrice),
		ns.PriceScan and ns.PriceScan.HistoryVersion() or 0,
		tostring(auctionatorScanned() or 0))
	if historyCacheStamp ~= stamp or not historyCache then
		historyCacheStamp = stamp
		historyCache = {}
	end
	local cacheKey = link or ("i:" .. tostring(itemID))
	local cached = historyCache[cacheKey]
	if cached then
		return cached.market or nil, cached.historical or nil, cached.source or nil
	end

	local function tryOwn()
		if not (own and own.History) then return end
		local byDay, todayDay = own.History(link, itemID)
		if byDay then
			local m, h = computeMarketAndHistorical(byDay, todayDay)
			if m then return m, h, "own" end
		end
	end
	local function tryAuct()
		local byDay, todayDay = auctionatorHistory(link, itemID)
		if byDay then
			local m, h = computeMarketAndHistorical(byDay, todayDay)
			if m then return m, h, "auctionator" end
		end
	end

	local market, historical, source = tryAuct()
	if not market then market, historical, source = tryOwn() end
	historyCache[cacheKey] = {
		market = market or false,
		historical = historical or false,
		source = source or false,
	}
	return market, historical, source
end

-- 14-day outlier-trimmed market value strictly from Auctionator's or Craftonomics'
-- own scan history (used by `scanSalePrice` regardless of `metricsSource`).
scanHistoryMarket = function(link, itemID)
	local market = historyStats(link, itemID)
	if market then return market end
	if ns.PriceScan and ns.PriceScan.History then
		local byDay, todayDay = ns.PriceScan.History(link, itemID)
		if byDay then return (computeMarketAndHistorical(byDay, todayDay)) end
	end
end

local function currentLowest(link, itemID)
	local fresh, freshFrom = freshSale(link, itemID, LOWEST)
	if fresh then return fresh, freshFrom end
	local forceOwn = ns.db and ns.db.metricsSource == "own"
	local api = auctionatorAPI() or (forceOwn and Auctionator and Auctionator.API and Auctionator.API.v1)
	local own = metricsOwnScan()
	local function ownLowest()
		if own and (own.SaleInLastScan(link, itemID) or own.SaleChecked(link, itemID)) then
			return own.Sale(link, itemID), "own"
		end
	end
	local function auctLowest()
		if not api then return end
		local value = auctionatorValue(api.GetAuctionPriceByItemLink, link)
			or (itemID and auctionatorValue(api.GetAuctionPriceByItemID, itemID))
		if not value then return end
		local scanAt = auctionatorScanned()
		if scanAt then
			local src = { at = scanAt, seconds = math.max(time() - scanAt, 0) }
			if api.GetAuctionAgeByItemLink then
				local ok, age = pcall(api.GetAuctionAgeByItemLink, ADDON_NAME, link)
				if ok and type(age) == "number" then
					if not auctionatorSaw(api.GetAuctionAgeByItemLink, link, src) then return end
				elseif itemID and api.GetAuctionAgeByItemID then
					local okID, ageID = pcall(api.GetAuctionAgeByItemID, ADDON_NAME, itemID)
					if okID and type(ageID) == "number" and not auctionatorSaw(api.GetAuctionAgeByItemID, itemID, src) then return end
				end
			elseif itemID and api.GetAuctionAgeByItemID then
				local okID, ageID = pcall(api.GetAuctionAgeByItemID, ADDON_NAME, itemID)
				if okID and type(ageID) == "number" and not auctionatorSaw(api.GetAuctionAgeByItemID, itemID, src) then return end
			end
		end
		return value, "auctionator"
	end
	if api and own and ns.db.provider == "auto" and ownFresherThanAuctionator(api, own, itemID, link) then
		local ownValue, ownFrom = ownLowest()
		if ownValue then return ownValue, ownFrom end
	end
	local value, from = auctLowest()
	if value then return value, from end
	return ownLowest()
end

-- Which source provides Market Value and Trend right now: "tsm", "auctionator", "own", or nil.
function Prices.TrendSource()
	if metricsWantsTSM() and TSM_API ~= nil and TSM_API.GetCustomPriceValue ~= nil then return "tsm" end
	if not metricsAllowsLocal() then return end
	if hasAuctionatorHistory() then return "auctionator" end
	if metricsOwnScan() ~= nil and ns.PriceScan ~= nil and ns.PriceScan.HasHistory() then return "own" end
end

-- Whether trend / market value can be shown: with TSM, Auctionator history, or Craftonomics' scan history.
function Prices.HasTrend()
	return Prices.TrendSource() ~= nil
end

-- An item's 14-day Market Value, in copper, and its source ("tsm", "auctionator", or "own").
function Prices.MarketValue(link, itemID)
	if metricsWantsTSM() and TSM_API and TSM_API.GetCustomPriceValue then
		local itemString = tsmItemString(link)
		local market = itemString and tsmValue("dbmarket", itemString)
		if market then return market, "tsm" end
		if not metricsAllowsLocal() then return end
	end
	if not metricsAllowsLocal() then return end
	local market, _, source = historyStats(link, itemID)
	if market then return market, source end
end

-- How far an item's market value on your realm is from its historical price,
-- in whole percent (-20 for 20% below it), plus its source ("tsm", "auctionator", or "own").
function Prices.Trend(link, itemID)
	local market, historical, source = Prices.MarketAndHistorical(link, itemID)
	if not historical then return end
	return math.floor((market - historical) * 100 / historical + 0.5), source
end

-- An item's market value on your realm and its historical price, in copper, plus its source.
function Prices.MarketAndHistorical(link, itemID)
	if metricsWantsTSM() and TSM_API and TSM_API.GetCustomPriceValue then
		local itemString = tsmItemString(link)
		local market = itemString and tsmValue("dbmarket", itemString)
		local historical = market and tsmValue("dbhistorical", itemString)
		if historical then return market, historical, "tsm" end
		if not metricsAllowsLocal() then return end
	end
	if not metricsAllowsLocal() then return end
	local market, historical, source = historyStats(link, itemID)
	if market and historical then return market, historical, source end
end

-- How far an item's lowest auction on your realm is from its market value, in
-- whole percent (-18 for 18% below it), where the lowest auction came from
-- ("tsm", "own", or "auctionator"), where the market value came from, and the
-- lowest auction & market value copper amounts used.
function Prices.LowestVsMarket(link, itemID)
	if metricsWantsTSM() and TSM_API and TSM_API.GetCustomPriceValue then
		local itemString = tsmItemString(link)
		local market = itemString and tsmValue("dbmarket", itemString)
		if market then
			local lowest, from = freshSale(link, itemID, LOWEST)
			if not lowest then lowest, from = tsmValue(LOWEST, itemString), "tsm" end
			if not lowest then return end
			return math.floor((lowest - market) * 100 / market + 0.5), from, "tsm", lowest, market
		end
		if not metricsAllowsLocal() then return end
	end
	if not metricsAllowsLocal() then return end
	local market, marketFrom = Prices.MarketValue(link, itemID)
	if not market then return end
	local lowest, lowestFrom = currentLowest(link, itemID)
	if not lowest then return end
	return math.floor((lowest - market) * 100 / market + 0.5), lowestFrom, marketFrom, lowest, market
end

-- How many days ago Auctionator last saw an item on the auction house (0 is
-- today), or false when it's over three weeks or never. Nil when Auctionator
-- isn't available.
local function auctionAge(fnName, arg)
	local api = auctionatorAPI()
	local fn = api and api[fnName]
	if not fn then return end
	local ok, age = pcall(fn, ADDON_NAME, arg)
	if not ok then return end
	return type(age) == "number" and age or false
end

-- How many days ago the auction house was last scanned, by Auctionator (its full
-- scan or its automatic one) or by Craftonomics (0 is within the last day), or
-- false when it never was. Nil when prices come from neither (TSM keeps its own
-- up to date, and saved TSM prices have their own age, see Prices.SavedAge).
-- Auctionator keeps those times in its own saved state, not its API, so a change
-- on its side just means no answer.
function Prices.ScanAge()
	local scanner = Prices.Scanner()
	if scanner == "own" then return ns.PriceScan.Age() end
	if scanner ~= "auctionator" then return end
	if type(Auctionator.SavedState) ~= "table" then return end
	local last = auctionatorScanned()
	if not last then return false end
	return math.floor((time() - last) / 86400)
end

-- "yesterday", "3 days ago" or "never" for a scan age (see Prices.ScanAge).
function Prices.ScanAgeText(age)
	if age == false then return "never" end
	return Prices.AgeText(age)
end

-- A material's price age (see auctionAge), matching whichever source priced it.
function Prices.MaterialAge(itemID)
	local _, from = Prices.MaterialFrom(itemID)
	if from == "own" then return ns.PriceScan and ns.PriceScan.MaterialAge and ns.PriceScan.MaterialAge(itemID) end
	if from == "auctionator" then
		local seen = auctionatorCheckedSeconds(itemID)
		if seen then return math.floor(seen / 86400) end
		return auctionAge("GetAuctionAgeByItemID", itemID)
	end
end

-- A crafted item's price age (see auctionAge), matching whichever source priced it.
function Prices.SaleAge(link, itemID)
	local _, from = Prices.SaleFrom(link, itemID)
	if from == "own" then return ns.PriceScan and ns.PriceScan.SaleAge and ns.PriceScan.SaleAge(link) end
	if from == "auctionator" then
		local id = itemID or (type(link) == "string" and tonumber(link:match("item:(%d+)")))
		local seen = auctionatorCheckedSeconds(id)
		if seen then return math.floor(seen / 86400) end
		local age = auctionAge("GetAuctionAgeByItemLink", link)
		if age == false and id then
			local idAge = auctionAge("GetAuctionAgeByItemID", id)
			if idAge ~= nil then return idAge end
		end
		return age
	end
end

-- "today", "yesterday", "3 days ago" or "over 3 weeks ago" for a price age, or nil.
function Prices.AgeText(age)
	if age == nil then return end
	if age == false then return "over 3 weeks ago" end
	if age == 0 then return "today" end
	return age == 1 and "yesterday" or string.format("%d days ago", age)
end

-- "just now", "12 min ago", "3 hours ago" or "2 days ago" for a number of seconds.
function Prices.AgoText(seconds)
	if seconds < 60 then return "just now" end
	if seconds < 3600 then return string.format("%d min ago", math.floor(seconds / 60)) end
	if seconds < 86400 then
		local hours = math.floor(seconds / 3600)
		return hours == 1 and "1 hour ago" or string.format("%d hours ago", hours)
	end
	local days = math.floor(seconds / 86400)
	return days == 1 and "1 day ago" or string.format("%d days ago", days)
end

-- How many seconds ago `source` ("tsm" | "auctionator" | "own" | "saved") last
-- scanned/downloaded prices (preferring a live per-item check when fresher).
local function scanSecondsFor(source, link, itemID)
	if source == "own" then
		local checked = ns.PriceScan and ns.PriceScan.SaleChecked and ns.PriceScan.SaleChecked(link, itemID)
		local full = ns.PriceScan and ns.PriceScan.Seconds and ns.PriceScan.Seconds()
		if checked and (not full or checked < full) then return checked end
		return full
	elseif source == "auctionator" then
		local id = itemID or (type(link) == "string" and tonumber(link:match("item:(%d+)")))
		local checked = auctionatorCheckedSeconds(id)
		local scanAt = auctionatorScanned()
		local full = scanAt and math.max(time() - scanAt, 0) or nil
		if checked and (not full or checked < full) then return checked end
		return full
	elseif source == "tsm" then
		local downloaded = ns.SavedPrices and ns.SavedPrices.TSMDownloaded and ns.SavedPrices.TSMDownloaded()
		if downloaded then return math.max(time() - downloaded, 0) end
	elseif source == "saved" then
		local sec = ns.SavedPrices and ns.SavedPrices.Seconds and ns.SavedPrices.Seconds()
		if sec then return sec end
		local age = ns.SavedPrices and ns.SavedPrices.Age and ns.SavedPrices.Age()
		if age then return math.max(age, 0) * 86400 end
	end
end

-- Short scan-age text for the Craftonomics item tooltip header (e.g. "TSM, 12 min ago",
-- "Auctionator, 4 min ago", "Scanned 2 min ago"), plus seconds and whether it is stale.
-- Follows `preferredFrom` (which already reflects Freshest prices when enabled), or
-- falls back to the active price source when no item-specific source was used.
function Prices.TooltipScanInfo(link, itemID, preferredFrom)
	local source, seconds = preferredFrom, nil
	if source then
		seconds = scanSecondsFor(source, link, itemID)
	else
		local first = (freshFor(ns.db.saleSource) or freshFor(ns.db.matSource) or freshest() or {})[1]
		if first then
			source, seconds = first.name, first.seconds
		elseif tsmAvailable() then
			source, seconds = "tsm", scanSecondsFor("tsm", link, itemID)
		elseif savedPrices() then
			source, seconds = "saved", scanSecondsFor("saved", link, itemID)
		elseif auctionatorAPI() then
			source, seconds = "auctionator", scanSecondsFor("auctionator", link, itemID)
		elseif ownScan() then
			source, seconds = "own", scanSecondsFor("own", link, itemID)
		end
	end
	if not (source and seconds) then return end
	local ago = Prices.AgoText(seconds)
	local label
	if source == "tsm" then
		label = "TSM, " .. ago
	elseif source == "auctionator" then
		label = "Auctionator, " .. ago
	elseif source == "saved" then
		label = "Saved TSM, " .. ago
	else
		label = "Scanned " .. ago
	end
	local oldDays = ns.Reminder and ns.Reminder.OLD_DAYS or 3
	return label, seconds, seconds >= oldDays * 86400
end

-- Where prices currently come from, for the panel's footer. Saved TSM prices say
-- whose they are, and how old while that's recent (old ones say it in red after
-- this, see Reminder.FooterText).
function Prices.SourceLabel()
	-- Freshest prices: who prices first right now, and how old its prices are.
	local first = (freshFor(ns.db.matSource, false) or freshFor(ns.db.saleSource, true) or {})[1]
	if first then
		return string.format("Freshest: %s, %s%s", FRESH_NAMES[first.name], first.name == "tsm" and "downloaded " or "",
			Prices.AgoText(first.seconds))
	end
	if tsmAvailable() then
		return "TSM (" .. ns.TSMSourceText(ns.db.matSource) .. ")" .. (ns.SavedPrices.Saving() and ", saving for alts..." or "")
	end
	local age, name, source
	if savedPrices() then age, name, source = ns.SavedPrices.Age() end
	if age then
		local label = string.format("%s's TSM (%s)", name, ns.TSMSourceText(source))
		if age < ns.Reminder.OLD_DAYS then label = label .. ", saved " .. Prices.AgeText(age) end
		return label
	end
	local scanSuffix = ""
	if ns.db and ns.db.scanSalePrice == "market" then
		scanSuffix = " (market)"
	elseif ns.db and ns.db.scanSalePrice == "lower" then
		scanSuffix = " (lower of market & lowest)"
	end
	if auctionatorAPI() then return "Auctionator" .. scanSuffix end
	if ownScan() then
		return ns.PriceScan.HasPrices() and ("Craftonomics' scan" .. scanSuffix) or "none yet - scan at the auction house"
	end
	if ns.db.provider == "tsm" then return "TSM is not loaded" end
	return "Auctionator is not loaded"
end

-- Short source label for external addons (e.g. Hoard Value's footer).
function Prices.CompactSourceLabel()
	local first = (freshFor(ns.db.saleSource, true) or freshFor(ns.db.matSource, false) or {})[1]
	if first then
		return "Freshest: " .. (FRESH_COMPACT[first.name] or first.name)
	end
	if tsmAvailable() then return "TSM" end
	if savedPrices() and ns.SavedPrices.Age() then return "Saved TSM" end
	if auctionatorAPI() then return "Auctionator" end
	if ownScan() and ns.PriceScan.HasPrices() then return "Scan" end
end
