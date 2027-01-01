-- Craftonomics: Offline Auction House (Price Browser).
-- Search and browse cached auction house prices from anywhere in the world,
-- using Craftonomics' scans, Auctionator's database, and TSM's market data.
-- Organized like WoW's Auction House with expandable categories, quality and
-- market-vs-value filters, sortable columns, tooltips, and one-click actions to
-- add items to your Shopping list or jump straight to live listings at the AH.
local _, ns = ...

local PriceBrowser = {}
ns.PriceBrowser = PriceBrowser

local Color, Money = ns.Color, ns.Format.Money
local format = string.format

---------------------------------------------------------------------------
-- Constants
---------------------------------------------------------------------------

local C = {
	WIDTH = 980,
	HEIGHT = 580,
	MIN_WIDTH = 760,
	MIN_HEIGHT = 400,
	MAX_WIDTH = 1520,
	MAX_HEIGHT = 1020,
	SIDE = 12,
	TOP_BAR_Y = 30,
	BODY_TOP = 64,
	FOOTER_HEIGHT = 32,
	DETAIL_HEIGHT = 64,
	DETAIL_GAP = 6,
	CAT_WIDTH = 186,
	PANE_GAP = 6,
	INSET_PAD = 6,
	SCROLLBAR_ROOM = 20,
	HEADER_HEIGHT = 22,
	ROW_HEIGHT = 24,
	CAT_ROW_HEIGHT = 22,
	ICON_SIZE = 18,
	CELL_GAP = 8,

	FRAME_BUDGET = 4,     -- milliseconds per frame for catalog build & pricing slices
	MAX_RESULTS = 500,    -- cap rows rendered in the scroll list for instant sorting
	NAME_BATCH = 40,      -- max uncached itemIDs requested per tick while open
	NAME_TICK = 0.10,     -- seconds between name warming ticks
	NAME_RETRY_DELAY = 2, -- seconds before one retry pass for any dropped item loads
	SEARCH_DEBOUNCE = 0.15,
	NAME_REDRAW_DELAY = 0.25,
	ENRICH_REDRAW_INTERVAL = 0.2,

	-- High-priority AH classes warmed first so common mats/consumables/recipes are searchable within ~0.2s.
	WARM_PRIORITY_CLASSES = { [0] = true, [3] = true, [5] = true, [7] = true, [8] = true, [9] = true },

	RESIZE_UP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up",
	RESIZE_HIGHLIGHT = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight",
	RESIZE_DOWN = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down",
	QUESTION_ICON = 134400,
	BATTLEPET_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Battlepet) or 17,

	-- Preferred Auction House category display order (by Enum.ItemClass).
	CLASS_ORDER = {
		[2] = 1,   -- Weapon
		[4] = 2,   -- Armor
		[1] = 3,   -- Container
		[0] = 4,   -- Consumable
		[7] = 5,   -- Trade Goods
		[8] = 6,   -- Item Enhancement
		[9] = 7,   -- Recipe
		[3] = 8,   -- Gem
		[19] = 9,  -- Profession
		[5] = 10,  -- Reagent
		[17] = 11, -- Battle Pets
		[16] = 12, -- Glyph
		[15] = 13, -- Miscellaneous
		[12] = 14, -- Quest
	},

	QUALITY_OPTIONS = {
		{ nil, "Any quality" },
		{ 0, "Poor" },
		{ 1, "Common" },
		{ 2, "Uncommon" },
		{ 3, "Rare" },
		{ 4, "Epic" },
		{ 5, "Legendary" },
	},

	MARKET_FILTERS = {
		{ nil, "All prices" },
		{ "below80", "Below market (<= -20%)" },
		{ "below60", "Deep deals (<= -40%)" },
		{ "above120", "Above market (>= +20%)" },
	},

	SOURCE_LABELS = {
		tsm = "TSM",
		saved = "TSM (saved)",
		auctionator = "Auctionator",
		own = "Craftonomics",
	},

	EMPTY_CATALOG = "No cached auction house prices yet.\n\nVisit an auction house and run a Craftonomics scan "
		.. "(or load TSM / Auctionator with price data) to browse every item on your realm from anywhere.",
	EMPTY_MATCH = "No cached items match your search and filters.",
}

---------------------------------------------------------------------------
-- State & UI handles
---------------------------------------------------------------------------

local state = {
	catalog = {},          -- array of entries
	byKey = {},            -- key -> entry
	byItemID = {},         -- itemID -> array of entries (for ITEM_DATA_LOAD_RESULT updates)
	catalogBuilt = false,
	catalogBuilding = false,
	catalogGen = 0,
	catalogTotal = 0,
	catalogDone = 0,
	priceGen = 1,          -- incremented when prices change so entries re-enrich lazily

	selectedClass = nil,   -- nil = All Items, or numeric classID
	selectedSubClass = nil,
	expandedClasses = {},  -- classID -> true

	searchText = "",
	qualityFilter = nil,   -- nil = any, or 0..5
	marketFilter = nil,    -- nil | "below80" | "below60" | "above120"
	transmogFilter = "all", -- "all" | "uncollected" | "source" | "collected"
	usableOnly = false,
	listedOnly = false,
	pricedOnly = true,

	adHocLink = nil,       -- raw link Shift-clicked into search box (for uncatalogued items)
	adHocItemID = nil,
	adHocName = nil,

	sortCol = "price",     -- "name" | "price" | "market" | "vsMkt" | "listed" | "saleRate" | "seen"
	sortAsc = false,

	filtered = {},         -- entries matching category/search/quality/listed
	results = {},          -- final sorted & capped entries rendered in scrollBox
	selectedKey = nil,

	enriching = false,
	enrichGen = 0,
	enrichDone = 0,
	enrichTotal = 0,

	nameWarming = false,
	nameRequested = {},    -- itemID -> true (avoid re-requesting in same pass)
	warmQueue = nil,       -- priority-ordered unnamed itemIDs
	warmIndex = 1,
	warmPass = 0,
	warmGen = 0,
	nameRedrawDue = false,
	searchTimer = nil,
}

-- Compact persisted per-locale item name & quality cache (CraftonomicsDB.browserNames[locale]),
-- so every scanned item is searchable on millisecond 0 across reloads and restarts.
local nameCache, qualCache, namesLoaded, namesDirty = {}, {}, false, false

local function currentLocale()
	return (GetLocale and GetLocale()) or "enUS"
end

local function loadSavedNames()
	if namesLoaded then return end
	namesLoaded = true
	local store = ns.db and ns.db.browserNames
	local packed = type(store) == "table" and store[currentLocale()]
	if type(packed) ~= "string" or packed == "" then return end
	for idText, qText, name in packed:gmatch("(%d+)=(%-?%d+):([^;]+)") do
		local id = tonumber(idText)
		if id and name ~= "" and name ~= "?" then
			nameCache[id] = name
			local q = tonumber(qText)
			if q and q >= 0 then qualCache[id] = q end
		end
	end
end

local function rememberName(itemID, name, quality)
	if not (itemID and type(name) == "string" and name ~= "" and name ~= "?") then return end
	if nameCache[itemID] ~= name or (quality ~= nil and qualCache[itemID] ~= quality) then
		nameCache[itemID] = name
		if quality ~= nil then qualCache[itemID] = quality end
		namesDirty = true
	end
end

local function saveSavedNames()
	if not (namesDirty and ns.db) then return end
	namesDirty = false
	local parts = {}
	for id, name in pairs(nameCache) do
		local safe = name:gsub("[;=\r\n]", " ")
		local q = qualCache[id]
		parts[#parts + 1] = format("%d=%d:%s", id, q ~= nil and q or -1, safe)
	end
	ns.db.browserNames = ns.db.browserNames or {}
	ns.db.browserNames[currentLocale()] = table.concat(parts, ";")
end

function PriceBrowser.CachedNames()
	loadSavedNames()
	return nameCache
end

local ui = {
	headers = {},
	activeColumns = {},
}
local events

-- Forward declarations
local renderResults, renderCategories, renderDetail, updateFooter, runFilter, scheduleEnrich, startNameWarming

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function todayDay()
	return math.floor((time and time() or 0) / 86400)
end

local function trim(text)
	if type(text) ~= "string" then return "" end
	if strtrim then return strtrim(text) end
	return text:match("^%s*(.-)%s*$") or ""
end

local function qualityColored(quality, text)
	if quality and C_Item and C_Item.GetItemQualityColor then
		local _, _, _, hex = C_Item.GetItemQualityColor(quality)
		if hex and hex ~= "" then return "|c" .. hex .. text .. "|r" end
	end
	return text
end

local function petInfo(speciesID)
	local journal = _G.C_PetJournal
	if not (journal and journal.GetPetInfoBySpeciesID and speciesID) then return nil end
	local ok, name, icon, petType = pcall(journal.GetPetInfoBySpeciesID, speciesID)
	if ok and name and name ~= "" then return name, icon, petType end
end

local function className(classID)
	if classID == C.BATTLEPET_CLASS then
		local n = C_Item and C_Item.GetItemClassInfo and C_Item.GetItemClassInfo(classID)
		return (n and n ~= "") and n or "Battle Pets"
	end
	if C_Item and C_Item.GetItemClassInfo then
		local n = C_Item.GetItemClassInfo(classID)
		if n and n ~= "" then return n end
	end
	return "Other"
end

local function subClassName(classID, subClassID)
	if not (classID and subClassID) then return nil end
	if classID == C.BATTLEPET_CLASS then
		local key = "BATTLE_PET_NAME_" .. tostring(subClassID)
		return _G[key] or nil
	end
	if C_Item and C_Item.GetItemSubClassInfo then
		local n = C_Item.GetItemSubClassInfo(classID, subClassID)
		if n and n ~= "" then return n end
	end
end

local function entryLink(entry)
	if not entry then return nil end
	if entry.speciesID then
		local name = entry.name or ("Pet #" .. tostring(entry.speciesID))
		return format("|cff0070dd|Hbattlepet:%d:1:3:0:0:0:0000000000000000|h[%s]|h|r", entry.speciesID, name)
	end
	if entry.rawLink then return entry.rawLink end
	if entry.itemID and C_Item and C_Item.GetItemInfo then
		local _, fullLink = C_Item.GetItemInfo(entry.itemID)
		if fullLink then return fullLink end
	end
	return entry.link or (entry.itemID and ("item:" .. entry.itemID)) or nil
end

local function vsMktText(pct)
	if pct == nil then return Color("muted", "-") end
	local rounded = math.floor(pct + 0.5)
	local label = rounded == 0 and "0%" or format("%+d%%", rounded)
	if rounded <= -20 then return Color("cheap", label) end
	if rounded >= 20 then return Color("expensive", label) end
	return label
end

local function rateText(rate)
	if not rate then return Color("muted", "-") end
	local pct = math.floor(rate * 100 + 0.5)
	if rate >= 0.3 then return Color("profit", pct .. "%") end
	if rate >= 0.1 then return Color("heading", pct .. "%") end
	return Color("warning", pct .. "%")
end

local function seenText(ageDays)
	if ageDays == nil then return Color("muted", "-") end
	if ageDays <= 0 then return Color("good", "Today") end
	if ageDays == 1 then return "1d" end
	if ageDays <= 7 then return ageDays .. "d" end
	return Color("muted", ageDays .. "d")
end

local function plainMoney(copper)
	if not (copper and copper > 0) then return Color("muted", "-") end
	return Money(copper)
end

local function exactMoney(copper)
	if not (copper and copper > 0) then return Color("muted", "-") end
	if ns.Format and ns.Format.ExactMoney then return ns.Format.ExactMoney(copper) end
	return Money(copper)
end

local function showSaleRateCol()
	return ns.Prices and ns.Prices.ShowsSaleRate and ns.Prices.ShowsSaleRate() or false
end

local function atAuctionHouse()
	return ns.AuctionSearch and ns.AuctionSearch.IsOpen and ns.AuctionSearch.IsOpen() or false
end

local function addIndexEntry(entry)
	local existing = state.byKey[entry.key]
	if existing then
		-- Merge duplicate non-equipment keys (e.g. legacy "2589@5" into "2589"), keeping newest price & highest listed.
		if entry.lastDay and (not existing.lastDay or entry.lastDay > existing.lastDay) then
			existing.lastDay = entry.lastDay
			if entry.scanPrice then existing.scanPrice = entry.scanPrice end
		elseif not existing.scanPrice and entry.scanPrice then
			existing.scanPrice = entry.scanPrice
		end
		if entry.listed and (not existing.listed or entry.listed > existing.listed) then
			existing.listed = entry.listed
		end
		return
	end
	state.catalog[#state.catalog + 1] = entry
	state.byKey[entry.key] = entry
	if entry.itemID and not entry.speciesID then
		local list = state.byItemID[entry.itemID]
		if not list then
			list = {}
			state.byItemID[entry.itemID] = list
		end
		list[#list + 1] = entry
	end
end

local function makeEntry(key, itemID, ilvl, speciesID, scanPrice, listed, lastDay, rawLink)
	local classID, subClassID, icon, name, quality
	if speciesID then
		classID = C.BATTLEPET_CLASS
		local pName, pIcon, pType = petInfo(speciesID)
		name, icon, subClassID = pName, pIcon or C.QUESTION_ICON, pType or 0
		quality = 3
	else
		local id, _, _, equipLoc, instantIcon, cID, subID
		if C_Item and C_Item.GetItemInfoInstant then
			id, _, _, equipLoc, instantIcon, cID, subID = C_Item.GetItemInfoInstant(rawLink or itemID)
		end
		itemID = id or itemID
		if not itemID then return nil end
		-- Collapse legacy "itemID@ilvl" entries for non-equipment items (e.g. Linen Cloth "2589@5") back to "itemID".
		if ilvl and (equipLoc == "" or equipLoc == "INVTYPE_NON_EQUIP_IGNORE") then
			ilvl = nil
			key = tostring(itemID)
		end
		classID = cID
		subClassID = subID
		icon = instantIcon or C.QUESTION_ICON
		-- Local cache lookups only (never call GetItemInfo here: flooding thousands of server queries drops results).
		if C_Item and C_Item.GetItemNameByID then
			name = C_Item.GetItemNameByID(itemID)
		end
		if C_Item and C_Item.GetItemQualityByID then
			quality = C_Item.GetItemQualityByID(rawLink or itemID)
		end
		if name and name ~= "" then
			rememberName(itemID, name, quality)
		else
			local saved = nameCache[itemID]
			if saved and saved ~= "" and saved ~= "?" then
				name = saved
			elseif ns.Ledger and ns.Ledger.ItemName then
				local ledgerName = ns.Ledger.ItemName(itemID)
				if ledgerName and ledgerName ~= "" and ledgerName ~= "?" then name = ledgerName end
			end
			if quality == nil then quality = qualCache[itemID] end
		end
	end
	if name == "" then name = nil end
	local link = speciesID and format("battlepet:%d", speciesID) or (rawLink or ("item:" .. tostring(itemID)))
	return {
		key = key,
		itemID = itemID,
		ilvl = ilvl,
		speciesID = speciesID,
		link = link,
		rawLink = rawLink,
		classID = classID,
		subClassID = subClassID,
		icon = icon or C.QUESTION_ICON,
		name = name,
		nameLower = name and name:lower() or nil,
		quality = quality,
		scanPrice = (scanPrice and scanPrice > 0) and scanPrice or nil,
		listed = (listed and listed > 0) and listed or nil,
		lastDay = (lastDay and lastDay > 0) and lastDay or nil,
		pricedGen = 0,
		price = nil,
		priceFrom = nil,
		market = nil,
		vsMkt = nil,
		saleRate = nil,
		soldPerDay = nil,
		ageDays = nil,
	}
end

---------------------------------------------------------------------------
-- Multi-source catalog collection
---------------------------------------------------------------------------

-- Collects raw item descriptors `{ key, itemID, ilvl, speciesID, price, listed, day }`
-- from Craftonomics' PriceScan, Auctionator's realm DB, SavedPrices / TSM, and
-- known recipes as a fallback when no scan exists yet.
local function collectRawCatalog()
	local raw, seenKey, hasGearVariant = {}, {}, {}

	local function addRaw(key, itemID, ilvl, speciesID, price, listed, day)
		if not key or seenKey[key] then return end
		seenKey[key] = true
		if ilvl and itemID then hasGearVariant[itemID] = true end
		raw[#raw + 1] = { key, itemID, ilvl, speciesID, price, listed, day }
	end

	-- 1. Craftonomics' own full AH scan (richest metadata: price, listed count, last seen day).
	-- Process "itemID@ilvl" entries before bare "itemID" so gear items don't produce duplicate rows.
	if ns.PriceScan and ns.PriceScan.Entries then
		local prices, counts, days = ns.PriceScan.Entries(false)
		if prices then
			local bareList = {}
			for key, price in pairs(prices) do
				local petID = key:match("^p(%d+)$")
				if petID then
					addRaw(key, ns.PET_CAGE_ITEM or 82800, nil, tonumber(petID), price, counts and counts[key], days and days[key])
				else
					local idText, levelText = key:match("^(%d+)@(%d+)$")
					if idText then
						addRaw(key, tonumber(idText), tonumber(levelText), nil, price, counts and counts[key], days and days[key])
					else
						local id = tonumber(key)
						if id then bareList[#bareList + 1] = { key, id, price } end
					end
				end
			end
			for i = 1, #bareList do
				local b = bareList[i]
				local key, id, price = b[1], b[2], b[3]
				if not hasGearVariant[id] then
					addRaw(key, id, nil, nil, price, counts and counts[key], days and days[key])
				else
					-- Non-equipment items with a legacy "@ilvl" entry still want bare key's newer metadata merged in.
					local equipLoc = C_Item and C_Item.GetItemInfoInstant and select(4, C_Item.GetItemInfoInstant(id))
					if equipLoc == "" or equipLoc == "INVTYPE_NON_EQUIP_IGNORE" then
						addRaw(key, id, nil, nil, price, counts and counts[key], days and days[key])
					end
				end
			end
		end
	end

	-- 2. Auctionator's active realm database (when loaded).
	if Auctionator and Auctionator.Database and type(Auctionator.Database.db) == "table" then
		local scanDay0 = Auctionator.Constants and Auctionator.Constants.SCAN_DAY_0
		local baseDays = scanDay0 and math.floor(scanDay0 / 86400) or nil
		pcall(function()
			for dbKey, entry in pairs(Auctionator.Database.db) do
				if type(dbKey) == "string" and type(entry) == "table" then
					local price = tonumber(entry.m)
					local day = (baseDays and tonumber(entry.a)) and (baseDays + tonumber(entry.a)) or nil
					local bare = dbKey:match("^(%d+)$")
					if bare then
						local id = tonumber(bare)
						if id and not hasGearVariant[id] then
							addRaw(bare, id, nil, nil, price, nil, day)
						end
					else
						-- `g:<itemID>:<ilvl>` is Retail item-level gear; `gr:<itemID>:<suffix>` is Classic random-enchant
						-- suffixes (thousands of variants per base item), so collapse `gr:` to its base itemID.
						local gid, glvl = dbKey:match("^g:(%d+):(%d+)")
						if gid and glvl then
							addRaw(gid .. "@" .. glvl, tonumber(gid), tonumber(glvl), nil, price, nil, day)
						else
							local rid = dbKey:match("^gr:(%d+):")
							if rid then
								local id = tonumber(rid)
								if id and not hasGearVariant[id] then
									addRaw(rid, id, nil, nil, price, nil, day)
								end
							else
								local pid = dbKey:match("^p:(%d+)$")
								if pid then
									addRaw("p" .. pid, ns.PET_CAGE_ITEM or 82800, nil, tonumber(pid), price, nil, day)
								end
							end
						end
					end
				end
			end
		end)
	end

	-- 3. Saved TSM snapshot (characters without TSM loaded).
	if ns.SavedPrices and ns.SavedPrices.EachSavedEntry then
		ns.SavedPrices.EachSavedEntry(function(key, itemID, sale, mat)
			local levelText = key:match("^%d+@(%d+)$")
			if levelText then
				addRaw(key, itemID, tonumber(levelText), nil, sale or mat, nil, nil)
			elseif not hasGearVariant[itemID] then
				addRaw(tostring(itemID), itemID, nil, nil, sale or mat, nil, nil)
			end
		end)
	end

	-- 4. TSM's loaded realm/region auction catalog.
	if ns.SavedPrices and ns.SavedPrices.EachTSMItemID then
		ns.SavedPrices.EachTSMItemID(function(itemID)
			if itemID and not hasGearVariant[itemID] then
				addRaw(tostring(itemID), itemID, nil, nil, nil, nil, nil)
			end
		end)
	end

	-- 5. Fallback crafting & vendor items if no AH database has been scanned yet.
	if #raw == 0 then
		for _, recipes in pairs(ns.ALL_RECIPES or {}) do
			for _, line in ipairs(recipes) do
				local outID, mats = line:match("^%d+:(%d+):[^:]*:[^:]*:?(.*)$")
				local oid = tonumber(outID)
				if oid then addRaw(tostring(oid), oid) end
				if mats and mats ~= "" then
					for matID in mats:gmatch("(%d+)%.%d+") do
						local mid = tonumber(matID)
						if mid then addRaw(tostring(mid), mid) end
					end
				end
			end
		end
		if ns.Scans and ns.Scans.Entries then
			for _, scan in ipairs(ns.Scans.Entries()) do
				for _, output in pairs(scan.outputs or {}) do
					if output.itemID then addRaw(tostring(output.itemID), output.itemID) end
				end
				for _, slot in ipairs(scan.slots or {}) do
					for _, opt in ipairs(slot.options or {}) do
						if opt.itemID then addRaw(tostring(opt.itemID), opt.itemID) end
					end
				end
			end
		end
		for id in pairs(ns.db and ns.db.vendorSeen or {}) do
			local nid = tonumber(id)
			if nid then addRaw(tostring(nid), nid) end
		end
	end

	return raw
end

local function buildCatalog(sync)
	loadSavedNames()
	state.catalogGen = state.catalogGen + 1
	local gen = state.catalogGen
	wipe(state.catalog)
	wipe(state.byKey)
	wipe(state.byItemID)
	wipe(state.nameRequested)
	state.warmQueue = nil
	state.warmIndex = 1
	state.warmPass = 0
	state.warmGen = state.warmGen + 1
	state.nameWarming = false
	state.catalogBuilt = false
	state.catalogBuilding = true

	local raw = collectRawCatalog()
	state.catalogTotal = #raw
	state.catalogDone = 0

	if #raw == 0 then
		state.catalogBuilt = true
		state.catalogBuilding = false
		if ui.frame and ui.frame:IsShown() then
			renderCategories()
			runFilter(sync)
		end
		return
	end

	local idx = 1
	local function processSlice()
		if gen ~= state.catalogGen then return end
		local stop = (not sync and debugprofilestop) and (debugprofilestop() + C.FRAME_BUDGET) or nil
		while idx <= #raw do
			local r = raw[idx]
			idx = idx + 1
			local entry = makeEntry(r[1], r[2], r[3], r[4], r[5], r[6], r[7], nil)
			if entry then addIndexEntry(entry) end
			if stop and (idx % 32 == 0) and debugprofilestop() >= stop then
				state.catalogDone = idx - 1
				updateFooter()
				C_Timer.After(0, processSlice)
				return
			end
		end
		state.catalogDone = #raw
		state.catalogBuilt = true
		state.catalogBuilding = false
		if ui.frame and ui.frame:IsShown() then
			renderCategories()
			runFilter(sync)
			startNameWarming()
		end
	end

	processSlice()
end

---------------------------------------------------------------------------
-- Pricing enrichment (lazy, cached per priceGen)
---------------------------------------------------------------------------

local function enrichEntry(entry)
	if not entry or entry.pricedGen == state.priceGen then return end
	entry.pricedGen = state.priceGen
	local Prices = ns.Prices
	if not Prices then
		entry.price = entry.scanPrice
		return
	end

	local link = entry.link
	local itemID = entry.speciesID and nil or entry.itemID

	local price, from
	if Prices.SaleFrom then
		price, from = Prices.SaleFrom(link, itemID)
	elseif Prices.Sale then
		price = Prices.Sale(link, itemID)
	end
	if not price and itemID and Prices.MaterialFrom then
		price, from = Prices.MaterialFrom(itemID)
	end
	if not price and entry.scanPrice then
		price, from = entry.scanPrice, "own"
	end
	entry.price = (price and price > 0) and price or nil
	entry.priceFrom = from

	entry.market = Prices.MarketValue and Prices.MarketValue(link, itemID) or nil

	if Prices.LowestVsMarket then
		entry.vsMkt = Prices.LowestVsMarket(link, itemID)
	elseif entry.price and entry.market and entry.market > 0 then
		entry.vsMkt = math.floor((entry.price - entry.market) * 100 / entry.market + 0.5)
	else
		entry.vsMkt = nil
	end

	entry.saleRate = Prices.SaleRate and Prices.SaleRate(link, itemID) or nil
	entry.soldPerDay = Prices.SoldPerDay and Prices.SoldPerDay(link) or nil

	if not entry.listed and Prices.Listed then
		local listed = Prices.Listed(link)
		if listed and listed > 0 then entry.listed = listed end
	end

	local age
	if entry.lastDay then
		age = math.max(0, todayDay() - entry.lastDay)
	elseif Prices.SaleAge then
		age = Prices.SaleAge(link)
	elseif itemID and Prices.MaterialAge then
		age = Prices.MaterialAge(itemID)
	end
	entry.ageDays = age
end

---------------------------------------------------------------------------
-- Filtering & sorting
---------------------------------------------------------------------------

local function effectivePrice(entry)
	if entry.pricedGen == state.priceGen then return entry.price end
	return entry.scanPrice
end

local function effectiveAge(entry)
	if entry.pricedGen == state.priceGen then return entry.ageDays end
	if entry.lastDay then return math.max(0, todayDay() - entry.lastDay) end
end

local function matchesMarketFilter(entry)
	if not state.marketFilter then return true end
	local pct = entry.vsMkt
	if pct == nil then return false end
	if state.marketFilter == "below80" then return pct <= -20 end
	if state.marketFilter == "below60" then return pct <= -40 end
	if state.marketFilter == "above120" then return pct >= 20 end
	return true
end

local function compareEntries(a, b)
	local col = state.sortCol
	local asc = state.sortAsc
	local av, bv
	if col == "name" then
		av = a.nameLower or ("\255" .. tostring(a.itemID or 0))
		bv = b.nameLower or ("\255" .. tostring(b.itemID or 0))
		if av ~= bv then
			if asc then return av < bv else return av > bv end
		end
		return a.key < b.key
	elseif col == "price" then
		av, bv = effectivePrice(a), effectivePrice(b)
	elseif col == "market" then
		av, bv = a.market, b.market
	elseif col == "vsMkt" then
		av, bv = a.vsMkt, b.vsMkt
	elseif col == "listed" then
		av, bv = a.listed, b.listed
	elseif col == "saleRate" then
		av, bv = a.saleRate, b.saleRate
	elseif col == "seen" then
		av, bv = effectiveAge(a), effectiveAge(b)
	end
	if av == nil and bv == nil then
		return (a.nameLower or a.key) < (b.nameLower or b.key)
	end
	if av == nil then return false end
	if bv == nil then return true end
	if av ~= bv then
		if asc then return av < bv else return av > bv end
	end
	return (a.nameLower or a.key) < (b.nameLower or b.key)
end

local function needsFullEnrich(list)
	if state.marketFilter ~= nil then return true end
	if state.sortCol == "market" or state.sortCol == "vsMkt" or state.sortCol == "saleRate" then return true end
	if #list <= 300 then return true end
	if state.sortCol == "price" then
		local missing = 0
		local sample = math.min(#list, 20)
		for i = 1, sample do
			if not effectivePrice(list[i]) then missing = missing + 1 end
		end
		if missing >= sample / 2 then return true end
	end
	return false
end

local function finalizeResults(list)
	local out = {}
	for i = 1, #list do
		local e = list[i]
		if matchesMarketFilter(e) then
			if not state.pricedOnly or state.searchText ~= "" or effectivePrice(e) ~= nil or e.market ~= nil then
				out[#out + 1] = e
			end
		end
	end
	table.sort(out, compareEntries)
	if #out > C.MAX_RESULTS then
		for i = #out, C.MAX_RESULTS + 1, -1 do out[i] = nil end
	end
	state.results = out
	if state.selectedKey then
		local found = false
		for i = 1, #out do
			if out[i].key == state.selectedKey then found = true; break end
		end
		if not found then state.selectedKey = nil end
	end
	if renderResults then renderResults() end
	if renderDetail then renderDetail() end
	if updateFooter then updateFooter() end
end

scheduleEnrich = function(list, sync)
	state.enrichGen = state.enrichGen + 1
	local gen = state.enrichGen
	local full = needsFullEnrich(list)
	local workList
	if full then
		workList = list
	else
		workList = {}
		for i = 1, #list do
			local e = list[i]
			if not state.pricedOnly or state.searchText ~= "" or effectivePrice(e) ~= nil then
				workList[#workList + 1] = e
			end
		end
		table.sort(workList, compareEntries)
		if #workList > C.MAX_RESULTS then
			for i = #workList, C.MAX_RESULTS + 1, -1 do workList[i] = nil end
		end
	end

	state.enrichTotal = #workList
	state.enrichDone = 0
	if #workList == 0 then
		state.enriching = false
		finalizeResults(workList)
		return
	end

	state.enriching = true
	local idx = 1
	local lastDraw = GetTime and GetTime() or 0

	local function step()
		if gen ~= state.enrichGen then return end
		local stop = (not sync and debugprofilestop) and (debugprofilestop() + C.FRAME_BUDGET) or nil
		while idx <= #workList do
			enrichEntry(workList[idx])
			idx = idx + 1
			if stop and (idx % 16 == 0) and debugprofilestop() >= stop then
				state.enrichDone = idx - 1
				local now = GetTime and GetTime() or 0
				if now - lastDraw >= C.ENRICH_REDRAW_INTERVAL then
					lastDraw = now
					if not full then finalizeResults(workList) else updateFooter() end
				end
				C_Timer.After(0, step)
				return
			end
		end
		state.enrichDone = #workList
		state.enriching = false
		finalizeResults(workList)
	end

	step()
end

-- Builds an ad-hoc entry when the user searches a specific itemID or Shift-clicks
-- an item link that isn't in the scanned realm catalog.
local function resolveAdHocEntry(queryLower, numericID)
	local targetID, rawLink
	if numericID then
		targetID = numericID
	elseif state.adHocItemID and state.adHocName and queryLower == state.adHocName:lower() then
		targetID, rawLink = state.adHocItemID, state.adHocLink
	end
	if not targetID then return nil end
	local key = tostring(targetID)
	if state.byKey[key] or state.byItemID[targetID] then return nil end
	if C_Item and C_Item.GetItemInfoInstant and not C_Item.GetItemInfoInstant(rawLink or targetID) then return nil end
	local entry = makeEntry(key, targetID, nil, nil, nil, nil, nil, rawLink)
	if entry then enrichEntry(entry) end
	return entry
end

runFilter = function(sync)
	local query = trim(state.searchText)
	local queryLower = query:lower()
	local numericID = query:match("^%d+$") and tonumber(query) or nil

	local tokens
	if queryLower ~= "" and not numericID then
		tokens = {}
		for tok in queryLower:gmatch("%S+") do tokens[#tokens + 1] = tok end
	end

	local getName = C_Item and C_Item.GetItemNameByID
	local getQual = C_Item and C_Item.GetItemQualityByID
	local matched = {}
	for i = 1, #state.catalog do
		local e = state.catalog[i]
		-- Pick up any item whose name loaded into WoW's local cache since indexing.
		if not e.name and not e.speciesID and e.itemID and getName then
			local n = getName(e.itemID)
			if n and n ~= "" then
				e.name = n
				e.nameLower = n:lower()
				if e.quality == nil and getQual then e.quality = getQual(e.itemID) end
				rememberName(e.itemID, e.name, e.quality)
			end
		end
		local ok = true
		if state.selectedClass ~= nil then
			if e.classID ~= state.selectedClass then
				ok = false
			elseif state.selectedSubClass ~= nil and e.subClassID ~= state.selectedSubClass then
				ok = false
			end
		end
		if ok and state.qualityFilter ~= nil and e.quality ~= state.qualityFilter then
			ok = false
		end
		if ok and state.listedOnly and not (e.listed and e.listed > 0) then
			ok = false
		end
		if ok and state.transmogFilter and state.transmogFilter ~= "all" and ns.Transmog and ns.Transmog.MatchesFilter then
			if e.speciesID or not ns.Transmog.MatchesFilter(state.transmogFilter, entryLink(e) or e.itemID) then
				ok = false
			end
		end
		if ok and state.usableOnly and ns.Transmog and ns.Transmog.IsUsable then
			if not e.speciesID and not ns.Transmog.IsUsable(e.itemID, e.rawLink) then
				ok = false
			end
		end
		if ok and numericID then
			ok = (e.itemID == numericID or e.speciesID == numericID)
		elseif ok and tokens then
			if not e.nameLower then
				ok = false
			else
				for t = 1, #tokens do
					if not e.nameLower:find(tokens[t], 1, true) then
						ok = false
						break
					end
				end
			end
		end
		if ok then matched[#matched + 1] = e end
	end

	if queryLower ~= "" then
		local adHoc = resolveAdHocEntry(queryLower, numericID)
		if adHoc then
			local catOk = (state.selectedClass == nil or adHoc.classID == state.selectedClass)
				and (state.selectedSubClass == nil or adHoc.subClassID == state.selectedSubClass)
				and (state.qualityFilter == nil or adHoc.quality == state.qualityFilter)
			if catOk then matched[#matched + 1] = adHoc end
		end
	end

	state.filtered = matched
	scheduleEnrich(matched, sync)
end

---------------------------------------------------------------------------
-- Progressive item name warming (active only while window is shown)
---------------------------------------------------------------------------

local function countUnnamed()
	local n = 0
	for i = 1, #state.catalog do
		if not state.catalog[i].name then n = n + 1 end
	end
	return n
end

local function buildWarmQueue()
	local bestScore = {}
	for i = 1, #state.catalog do
		local e = state.catalog[i]
		if not e.name and not e.speciesID and e.itemID and not state.nameRequested[e.itemID] then
			local score = (e.listed or 0) + (e.scanPrice and 1 or 0)
			if state.selectedClass ~= nil and e.classID == state.selectedClass then
				score = score + 1000000000
			end
			if e.classID ~= nil and C.WARM_PRIORITY_CLASSES[e.classID] then
				score = score + 10000000
			end
			if not bestScore[e.itemID] or score > bestScore[e.itemID] then
				bestScore[e.itemID] = score
			end
		end
	end
	local ids = {}
	for id in pairs(bestScore) do ids[#ids + 1] = id end
	table.sort(ids, function(a, b)
		local sa, sb = bestScore[a], bestScore[b]
		if sa ~= sb then return sa > sb end
		return a < b
	end)
	state.warmQueue = ids
	state.warmIndex = 1
end

local function nameWarmTick(gen)
	if gen ~= state.warmGen or not (ui.frame and ui.frame:IsShown()) then
		state.nameWarming = false
		return
	end
	local req = C_Item and C_Item.RequestLoadItemDataByID
	if not req then
		state.nameWarming = false
		return
	end
	if not state.warmQueue then buildWarmQueue() end
	local queue = state.warmQueue
	local sent = 0
	while state.warmIndex <= #queue and sent < C.NAME_BATCH do
		local id = queue[state.warmIndex]
		state.warmIndex = state.warmIndex + 1
		local list = state.byItemID[id]
		if list and not list[1].name and not state.nameRequested[id] then
			state.nameRequested[id] = true
			pcall(req, id)
			sent = sent + 1
		end
	end
	if state.warmIndex <= #queue then
		if state.warmIndex % (C.NAME_BATCH * 4) < C.NAME_BATCH then updateFooter() end
		C_Timer.After(C.NAME_TICK, function() nameWarmTick(gen) end)
	elseif state.warmPass < 2 and countUnnamed() > 0 then
		-- One gentle retry pass for any items dropped by the server during the first pass.
		state.warmPass = state.warmPass + 1
		wipe(state.nameRequested)
		state.warmQueue = nil
		C_Timer.After(C.NAME_RETRY_DELAY, function() nameWarmTick(gen) end)
	else
		state.nameWarming = false
		updateFooter()
	end
end

startNameWarming = function(reprioritize)
	if not (ui.frame and ui.frame:IsShown()) then return end
	if countUnnamed() == 0 then
		state.nameWarming = false
		return
	end
	if reprioritize then state.warmQueue = nil end
	if state.nameWarming then return end
	state.warmPass = 1
	state.warmQueue = nil
	state.warmGen = state.warmGen + 1
	local gen = state.warmGen
	state.nameWarming = true
	C_Timer.After(0.05, function() nameWarmTick(gen) end)
end

local function onItemDataLoaded(itemID, success)
	if success == false or not itemID then return end
	local list = state.byItemID[itemID]
	if not list then return end
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
	local quality = C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(itemID)
	if (not name or name == "") and C_Item and C_Item.GetItemInfo then
		local n, _, q = C_Item.GetItemInfo(itemID)
		name, quality = n, quality or q
	end
	if not name or name == "" then return end
	rememberName(itemID, name, quality)
	local changed = false
	local lower = name:lower()
	for i = 1, #list do
		local e = list[i]
		if not e.name or e.quality == nil then
			e.name = name
			e.nameLower = lower
			e.quality = quality or e.quality
			changed = true
		end
	end
	if changed and ui.frame and ui.frame:IsShown() and not state.nameRedrawDue then
		state.nameRedrawDue = true
		C_Timer.After(C.NAME_REDRAW_DELAY, function()
			state.nameRedrawDue = false
			if ui.frame and ui.frame:IsShown() then runFilter(false) end
		end)
	end
end

---------------------------------------------------------------------------
-- Category tree building
---------------------------------------------------------------------------

local function buildCategoryRows()
	local byClass = {}
	for i = 1, #state.catalog do
		local e = state.catalog[i]
		local cID = e.classID
		if cID ~= nil then
			local group = byClass[cID]
			if not group then
				group = { classID = cID, count = 0, subs = {} }
				byClass[cID] = group
			end
			group.count = group.count + 1
			if e.subClassID ~= nil then
				group.subs[e.subClassID] = (group.subs[e.subClassID] or 0) + 1
			end
		end
	end

	local groups = {}
	for _, g in pairs(byClass) do
		g.label = className(g.classID)
		groups[#groups + 1] = g
	end
	table.sort(groups, function(a, b)
		local ao, bo = C.CLASS_ORDER[a.classID] or 999, C.CLASS_ORDER[b.classID] or 999
		if ao ~= bo then return ao < bo end
		return a.label < b.label
	end)

	local rows = {
		{ isAll = true, label = "All Items", count = #state.catalog },
	}
	for _, g in ipairs(groups) do
		local subList = {}
		for subID, cnt in pairs(g.subs) do
			local subLabel = subClassName(g.classID, subID)
			if subLabel then
				subList[#subList + 1] = { classID = g.classID, subClassID = subID, label = subLabel, count = cnt }
			end
		end
		table.sort(subList, function(a, b) return a.label < b.label end)
		local hasSubs = #subList > 1
		local expanded = hasSubs and state.expandedClasses[g.classID] == true
		rows[#rows + 1] = {
			classID = g.classID,
			label = g.label,
			count = g.count,
			hasSubs = hasSubs,
			expanded = expanded,
		}
		if expanded then
			for _, sub in ipairs(subList) do
				rows[#rows + 1] = {
					classID = sub.classID,
					subClassID = sub.subClassID,
					label = sub.label,
					count = sub.count,
					isSub = true,
				}
			end
		end
	end
	return rows
end

---------------------------------------------------------------------------
-- Columns & layout
---------------------------------------------------------------------------

local function computeColumns(totalWidth)
	local cols = {
		{ key = "name", label = "Item", left = true, defaultAsc = true, flex = true },
		{ key = "price", label = "Price", width = 96, defaultAsc = true },
		{ key = "market", label = "Market", width = 96, defaultAsc = false },
		{ key = "vsMkt", label = "vs Mkt", width = 60, defaultAsc = true },
		{ key = "listed", label = "Listed", width = 54, defaultAsc = false },
	}
	if showSaleRateCol() then
		cols[#cols + 1] = { key = "saleRate", label = "Sale rate", width = 66, defaultAsc = false }
	end
	cols[#cols + 1] = { key = "seen", label = "Seen", width = 56, defaultAsc = true }

	local fixed = C.CELL_GAP
	for _, col in ipairs(cols) do
		if not col.flex then fixed = fixed + col.width + C.CELL_GAP end
	end
	local flexW = math.max(150, totalWidth - fixed)
	local x = 4
	local placed = {}
	for _, col in ipairs(cols) do
		local w = col.flex and flexW or col.width
		placed[#placed + 1] = {
			key = col.key,
			label = col.label,
			left = col.left,
			defaultAsc = col.defaultAsc,
			x = x,
			w = w,
		}
		x = x + w + C.CELL_GAP
	end
	return placed
end

---------------------------------------------------------------------------
-- Actions (Shopping list, Live AH search, Chat link, Context menu)
---------------------------------------------------------------------------

local function addToShopping(entry, qty)
	if not (entry and entry.itemID) or entry.speciesID then return end
	if not (ns.Shopping and ns.Shopping.AddMissing) then return end
	qty = qty or 1
	local label = entry.name or ("Item #" .. tostring(entry.itemID))
	ns.Shopping.AddMissing({ { itemID = entry.itemID, qty = qty } },
		qty > 1 and format("%dx %s", qty, label) or label)
end

local function searchLiveAH(entry)
	if not (entry and atAuctionHouse()) then return end
	if not (ns.ShoppingList and ns.ShoppingList.BuyItem) then return end
	local itemKey
	if C_AuctionHouse and C_AuctionHouse.MakeItemKey then
		if entry.speciesID then
			itemKey = C_AuctionHouse.MakeItemKey(entry.itemID, 0, 0, entry.speciesID)
		elseif entry.ilvl then
			itemKey = C_AuctionHouse.MakeItemKey(entry.itemID, entry.ilvl)
		else
			itemKey = C_AuctionHouse.MakeItemKey(entry.itemID)
		end
	end
	ns.ShoppingList.BuyItem(entry.itemID, 1, itemKey)
end

local function linkInChat(entry)
	local link = entryLink(entry)
	if not link then return end
	local chatUtil = _G.ChatFrameUtil
	if chatUtil and chatUtil.InsertLink and chatUtil.InsertLink(link) then return end
	if ChatEdit_InsertLink and ChatEdit_InsertLink(link) then return end
end

local function popupEditBox(popup)
	return popup.GetEditBox and popup:GetEditBox() or popup.editBox
end

local function acceptShopQty(text, entry)
	local qty = tonumber(text)
	if not qty or qty < 1 then return end
	addToShopping(entry, math.floor(qty))
end

if StaticPopupDialogs then
	StaticPopupDialogs.CRAFTONOMICS_BROWSER_SHOP_QTY = {
		text = "Add how many %s to your Shopping list?",
		button1 = OKAY or "Okay",
		button2 = CANCEL or "Cancel",
		hasEditBox = true,
		maxLetters = 5,
		timeout = 0,
		whileDead = true,
		hideOnEscape = true,
		OnShow = function(self)
			local editBox = popupEditBox(self)
			if not editBox then return end
			editBox:SetNumeric(true)
			editBox:SetText("1")
			editBox:HighlightText()
			editBox:SetFocus()
		end,
		OnAccept = function(self, entry)
			local editBox = popupEditBox(self)
			if editBox then acceptShopQty(editBox:GetText(), entry) end
		end,
		EditBoxOnEnterPressed = function(editBox, entry)
			acceptShopQty(editBox:GetText(), entry)
			editBox:GetParent():Hide()
		end,
		EditBoxOnEscapePressed = function(editBox)
			editBox:GetParent():Hide()
		end,
	}
end

local function promptShoppingQty(entry)
	if not (entry and not entry.speciesID and StaticPopup_Show) then return end
	local display = entry.name and qualityColored(entry.quality, entry.name) or ("Item #" .. tostring(entry.itemID))
	StaticPopup_Show("CRAFTONOMICS_BROWSER_SHOP_QTY", display, nil, entry)
end

local function openRowMenu(owner, entry)
	if not (entry and MenuUtil and MenuUtil.CreateContextMenu) then return end
	MenuUtil.CreateContextMenu(owner, function(_, root)
		local display = entry.name and qualityColored(entry.quality, entry.name) or ("Item #" .. tostring(entry.itemID))
		root:CreateTitle(display)
		local liveBtn = root:CreateButton("Search live on AH", function() searchLiveAH(entry) end)
		if not atAuctionHouse() then
			liveBtn:SetEnabled(false)
			liveBtn:SetTooltip(function(tip)
				tip:SetText("Search live on AH")
				tip:AddLine("Open the auction house to view live listings for this item.", 1, 1, 1, true)
			end)
		end
		if not entry.speciesID and ns.Shopping and ns.Shopping.AddMissing then
			root:CreateButton("Add to Shopping list...", function() promptShoppingQty(entry) end)
		end
		if not entry.speciesID and ns.ShoppingList and ns.ShoppingList.AddPermanentMenuItems then
			ns.ShoppingList.AddPermanentMenuItems(root, entry.itemID)
		end
		if not entry.speciesID and ns.Transmog and ns.Transmog.IsDressable and ns.Transmog.IsDressable(entryLink(entry) or entry.itemID) then
			root:CreateButton("Preview on character", function()
				ns.Transmog.Preview(entryLink(entry) or entry.itemID)
			end)
		end
		root:CreateButton("Link in chat", function() linkInChat(entry) end)
		if entry.classID ~= nil then
			root:CreateDivider()
			root:CreateButton("Filter to " .. className(entry.classID), function()
				state.selectedClass = entry.classID
				state.selectedSubClass = nil
				state.expandedClasses[entry.classID] = true
				renderCategories()
				runFilter(false)
			end)
		end
	end)
end

---------------------------------------------------------------------------
-- Row & UI rendering
---------------------------------------------------------------------------

local function showEntryTooltip(owner, entry)
	if not (owner and entry) then return end
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if entry.speciesID then
		GameTooltip:SetText(qualityColored(3, entry.name or ("Battle Pet #" .. tostring(entry.speciesID))))
		if entry.price then GameTooltip:AddDoubleLine("Cached price", exactMoney(entry.price), 1, 0.82, 0, 1, 1, 1) end
		if entry.market then GameTooltip:AddDoubleLine("Market value", exactMoney(entry.market), 1, 0.82, 0, 1, 1, 1) end
		if entry.vsMkt then GameTooltip:AddDoubleLine("vs Market", vsMktText(entry.vsMkt), 1, 0.82, 0, 1, 1, 1) end
		if entry.listed then GameTooltip:AddDoubleLine("Listed (last scan)", BreakUpLargeNumbers(entry.listed), 1, 0.82, 0, 1, 1, 1) end
	else
		local link = entryLink(entry)
		if link and link:find("|H", 1, true) and GameTooltip.SetHyperlink then
			GameTooltip:SetHyperlink(link)
		elseif entry.itemID and GameTooltip.SetItemByID then
			GameTooltip:SetItemByID(entry.itemID)
		else
			GameTooltip:SetText(entry.name or ("Item #" .. tostring(entry.itemID or 0)))
		end
	end
	local tmogSt = (not entry.speciesID) and ns.Transmog and ns.Transmog.Status
		and ns.Transmog.Status(entryLink(entry) or entry.itemID)
	local tmogLine = tmogSt and ns.Transmog.TooltipLine and ns.Transmog.TooltipLine(tmogSt)
	if tmogLine then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(tmogLine)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Click: select  ·  Ctrl-click: preview  ·  Shift-click: link  ·  Right-click: actions", 0.55, 0.55, 0.55)
	GameTooltip:Show()
end

local function updateFilterButtonText()
	if not ui.filterDropdown then return end
	local active = 0
	if state.marketFilter then active = active + 1 end
	if state.transmogFilter and state.transmogFilter ~= "all" then active = active + 1 end
	if state.usableOnly then active = active + 1 end
	if state.listedOnly then active = active + 1 end
	if not state.pricedOnly then active = active + 1 end
	if ui.filterDropdown.OverrideText then
		ui.filterDropdown:OverrideText(active > 0 and format("Filter (%d)", active) or "Filter")
	end
end

local function updateHeaderArrows()
	for i, col in ipairs(ui.activeColumns) do
		local h = ui.headers[i]
		if h then
			local selected = col.key == state.sortCol
			h.label:SetTextColor(selected and 1 or 0.92, selected and 0.82 or 0.76, selected and 0 or 0.35)
			if selected then
				ns.UI.PositionSortArrow(h.arrow, state.sortAsc, h, h.label:GetStringWidth(), col.left, 4)
				h.arrow:Show()
			else
				h.arrow:Hide()
			end
		end
	end
end

local function rebuildHeaders()
	if not (ui.resInset and ui.scrollBox and ui.headerBar) then return end
	local listWidth = ui.scrollBox:GetWidth()
	if not listWidth or listWidth < 100 then
		listWidth = math.max(300, (ui.frame:GetWidth() or C.WIDTH) - C.CAT_WIDTH - C.PANE_GAP - C.SIDE * 2 - C.INSET_PAD - C.SCROLLBAR_ROOM)
	end
	ui.activeColumns = computeColumns(listWidth)
	for i, col in ipairs(ui.activeColumns) do
		local h = ui.headers[i]
		if not h then
			h = CreateFrame("Button", nil, ui.frame)
			h:SetHeight(C.HEADER_HEIGHT)
			h.label = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			h.arrow = ns.UI.CreateSortArrow(h, 10)
			h:SetScript("OnClick", function(self)
				local c = self._col
				if not c then return end
				if state.sortCol == c.key then
					state.sortAsc = not state.sortAsc
				else
					state.sortCol = c.key
					state.sortAsc = c.defaultAsc
				end
				updateHeaderArrows()
				scheduleEnrich(state.filtered, false)
			end)
			ui.headers[i] = h
		end
		h._col = col
		h:ClearAllPoints()
		h:SetPoint("BOTTOMLEFT", ui.scrollBox, "TOPLEFT", col.x, 0)
		h:SetWidth(col.w)
		h.label:ClearAllPoints()
		h.label:SetPoint(col.left and "LEFT" or "RIGHT", h, col.left and "LEFT" or "RIGHT", 0, 0)
		h.label:SetText(col.label)
		h:Show()
	end
	for i = #ui.activeColumns + 1, #ui.headers do
		ui.headers[i]:Hide()
	end
	updateHeaderArrows()
end

local function drawCategoryRow(row, data)
	if not row._built then
		row._built = true
		row:SetHeight(C.CAT_ROW_HEIGHT)
		row.bg = row:CreateTexture(nil, "BACKGROUND")
		row.bg:SetAllPoints()
		row.hl = row:CreateTexture(nil, "HIGHLIGHT")
		row.hl:SetAllPoints()
		row.hl:SetColorTexture(1, 1, 1, 0.08)
		row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		row.label:SetJustifyH("LEFT")
		row.label:SetWordWrap(false)
		row.count = row:CreateFontString(nil, "OVERLAY", "GameFontDisable")
		row.count:SetPoint("RIGHT", -6, 0)
		row.count:SetJustifyH("RIGHT")
		row.count:SetWordWrap(false)
		row:SetScript("OnClick", function(self)
			local d = self._data
			if not d then return end
			if d.isAll then
				state.selectedClass = nil
				state.selectedSubClass = nil
			elseif d.isSub then
				state.selectedClass = d.classID
				state.selectedSubClass = d.subClassID
			else
				local same = (state.selectedClass == d.classID and state.selectedSubClass == nil)
				state.selectedClass = d.classID
				state.selectedSubClass = nil
				if d.hasSubs then
					state.expandedClasses[d.classID] = not same or not state.expandedClasses[d.classID]
				end
			end
			renderCategories()
			runFilter(false)
			startNameWarming(true)
		end)
	end
	row._data = data
	local selected = (data.isAll and state.selectedClass == nil)
		or (not data.isAll and state.selectedClass == data.classID and state.selectedSubClass == data.subClassID)
	row.bg:SetColorTexture(selected and 0.75 or 0, selected and 0.58 or 0, selected and 0.14 or 0, selected and 0.30 or 0)
	local indent = data.isSub and 16 or 6
	local prefix = (data.hasSubs and not data.isSub) and (data.expanded and "- " or "+ ") or ""
	row.count:SetText(data.count and BreakUpLargeNumbers(data.count) or "")
	local countW = math.max(24, row.count:GetStringWidth() + 10)
	row.label:ClearAllPoints()
	row.label:SetPoint("LEFT", indent, 0)
	row.label:SetPoint("RIGHT", -countW, 0)
	row.label:SetText(prefix .. data.label)
	if selected then
		row.label:SetTextColor(1, 0.85, 0.2)
	elseif data.isSub then
		row.label:SetTextColor(0.82, 0.82, 0.82)
	else
		row.label:SetTextColor(1, 1, 1)
	end
end

local function drawResultRow(row, entry)
	if not row._built then
		row._built = true
		row:SetHeight(C.ROW_HEIGHT)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row.bg = row:CreateTexture(nil, "BACKGROUND")
		row.bg:SetAllPoints()
		row.hl = row:CreateTexture(nil, "HIGHLIGHT")
		row.hl:SetAllPoints()
		row.hl:SetColorTexture(1, 1, 1, 0.08)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(C.ICON_SIZE, C.ICON_SIZE)
		row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.cells = {}
		row:SetScript("OnClick", function(self, button)
			local d = self._entry
			if not d then return end
			if button == "RightButton" then
				state.selectedKey = d.key
				renderResults()
				renderDetail()
				openRowMenu(self, d)
				return
			end
			if IsModifiedClick and IsModifiedClick() then
				local link = entryLink(d) or (d.itemID and ("item:" .. d.itemID))
				if link and ns.UI and ns.UI.HandleModifiedItemClick then ns.UI.HandleModifiedItemClick(link) end
				return
			end
			state.selectedKey = d.key
			renderResults()
			renderDetail()
		end)
		row:SetScript("OnDoubleClick", function(self)
			local d = self._entry
			if d and atAuctionHouse() then searchLiveAH(d) end
		end)
		row:SetScript("OnEnter", function(self)
			if self._entry then showEntryTooltip(self, self._entry) end
		end)
		row:SetScript("OnLeave", GameTooltip_Hide)
	end

	row._entry = entry
	local selected = state.selectedKey == entry.key
	if selected then
		row.bg:SetColorTexture(0.75, 0.58, 0.14, 0.28)
	elseif (entry._rowIdx or 0) % 2 == 0 then
		row.bg:SetColorTexture(1, 1, 1, 0.03)
	else
		row.bg:SetColorTexture(0, 0, 0, 0)
	end

	for i, col in ipairs(ui.activeColumns) do
		local cell = row.cells[i]
		if not cell then
			cell = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			cell:SetWordWrap(false)
			row.cells[i] = cell
		end
		cell:ClearAllPoints()
		cell:SetJustifyH(col.left and "LEFT" or "RIGHT")
		if col.key == "name" then
			row.icon:ClearAllPoints()
			row.icon:SetPoint("LEFT", row, "LEFT", col.x, 0)
			row.icon:SetTexture(entry.icon or C.QUESTION_ICON)
			cell:SetPoint("LEFT", row, "LEFT", col.x + C.ICON_SIZE + 5, 0)
			cell:SetWidth(math.max(40, col.w - C.ICON_SIZE - 5))
		else
			cell:SetPoint("LEFT", row, "LEFT", col.x, 0)
			cell:SetWidth(col.w)
		end
		cell:Show()
	end
	for i = #ui.activeColumns + 1, #row.cells do
		row.cells[i]:Hide()
	end

	for i, col in ipairs(ui.activeColumns) do
		local cell = row.cells[i]
		if col.key == "name" then
			local display = entry.name and qualityColored(entry.quality, entry.name)
				or Color("muted", format("Loading #%d...", entry.itemID or 0))
			if not entry.speciesID and entry.itemID and ns.Transmog and ns.Transmog.Status then
				local st = ns.Transmog.Status(entry.rawLink or entry.itemID)
				local badge = st and ns.Transmog.Badge and ns.Transmog.Badge(st, state.transmogFilter == "source") or ""
				if badge ~= "" then display = badge .. " " .. display end
			end
			if entry.ilvl and ns.QUALITY_CRAFTING then
				display = display .. " " .. Color("muted", format("(i%d)", entry.ilvl))
			end
			if not entry.speciesID and entry.itemID and ns.Blizzard and ns.Blizzard.ReagentQualityMarkup then
				local rk = ns.Blizzard.ReagentQualityMarkup(entry.itemID)
				if rk then display = display .. " " .. rk end
			end
			cell:SetText(display)
		elseif col.key == "price" then
			cell:SetText(plainMoney(effectivePrice(entry)))
		elseif col.key == "market" then
			cell:SetText(plainMoney(entry.market))
		elseif col.key == "vsMkt" then
			cell:SetText(vsMktText(entry.vsMkt))
		elseif col.key == "listed" then
			cell:SetText(entry.listed and BreakUpLargeNumbers(entry.listed) or Color("muted", "-"))
		elseif col.key == "saleRate" then
			cell:SetText(rateText(entry.saleRate))
		elseif col.key == "seen" then
			cell:SetText(seenText(effectiveAge(entry)))
		end
	end
end

renderCategories = function()
	if not ui.catScrollBox then return end
	ui.catScrollBox:SetDataProvider(CreateDataProvider(buildCategoryRows()), ScrollBoxConstants.RetainScrollPosition)
end

renderResults = function()
	if not ui.scrollBox then return end
	for i = 1, #state.results do state.results[i]._rowIdx = i end
	ui.scrollBox:SetDataProvider(CreateDataProvider(state.results), ScrollBoxConstants.RetainScrollPosition)
	if ui.emptyText then
		if #state.results == 0 then
			if state.catalogBuilding then
				ui.emptyText:SetText(Color("muted", "Indexing cached auction house prices..."))
			elseif state.enriching then
				ui.emptyText:SetText(Color("muted", "Pricing items..."))
			elseif #state.catalog == 0 then
				ui.emptyText:SetText(Color("muted", C.EMPTY_CATALOG))
			elseif state.nameWarming and trim(state.searchText) ~= "" then
				ui.emptyText:SetText(Color("muted", format("No matches yet — loading remaining item names (%s left)...",
					BreakUpLargeNumbers(countUnnamed()))))
			else
				ui.emptyText:SetText(Color("muted", C.EMPTY_MATCH))
			end
			ui.emptyText:Show()
		else
			ui.emptyText:Hide()
		end
	end
end

local function findSelectedEntry()
	if not state.selectedKey then return nil end
	for i = 1, #state.results do
		if state.results[i].key == state.selectedKey then return state.results[i] end
	end
	return state.byKey[state.selectedKey]
end

renderDetail = function()
	if not ui.detailBox then return end
	local entry = findSelectedEntry()
	if not entry then
		ui.detailIcon:Hide()
		ui.detailTitle:ClearAllPoints()
		ui.detailTitle:SetPoint("LEFT", ui.detailBox, "LEFT", 12, 0)
		ui.detailTitle:SetPoint("RIGHT", ui.addShopBtn, "LEFT", -12, 0)
		ui.detailTitle:SetText(Color("muted", "Select an item to view price details or add it to your Shopping list."))
		ui.detailStats:SetText("")
		ui.addShopBtn:Disable()
		return
	end

	enrichEntry(entry)
	ui.detailIcon:SetTexture(entry.icon or C.QUESTION_ICON)
	ui.detailIcon:Show()
	ui.detailTitle:ClearAllPoints()
	ui.detailTitle:SetPoint("TOPLEFT", ui.detailIcon, "TOPRIGHT", 10, 2)
	ui.detailTitle:SetPoint("RIGHT", ui.addShopBtn, "LEFT", -12, 0)

	local name = entry.name and qualityColored(entry.quality, entry.name) or ("Item #" .. tostring(entry.itemID or 0))
	local tags = {}
	if entry.ilvl and ns.QUALITY_CRAFTING then tags[#tags + 1] = "ilvl " .. entry.ilvl end
	if entry.speciesID then
		tags[#tags + 1] = "Pet #" .. entry.speciesID
	elseif entry.itemID then
		tags[#tags + 1] = "ID " .. entry.itemID
	end
	if entry.priceFrom and C.SOURCE_LABELS[entry.priceFrom] then
		tags[#tags + 1] = C.SOURCE_LABELS[entry.priceFrom]
	end
	local detailTmog = (not entry.speciesID) and ns.Transmog and ns.Transmog.Status
		and ns.Transmog.Status(entryLink(entry) or entry.itemID)
	if detailTmog == "uncollected" then
		tags[#tags + 1] = "|cffff80ffUncollected transmog|r"
	elseif detailTmog == "source" then
		tags[#tags + 1] = Color("simulated", "New source")
	end
	ui.detailTitle:SetText(name .. "  " .. Color("muted", table.concat(tags, " · ")))

	local parts = {}
	if entry.price then parts[#parts + 1] = "Price: " .. exactMoney(entry.price) end
	if entry.market then parts[#parts + 1] = "Market: " .. exactMoney(entry.market) end
	if entry.vsMkt then parts[#parts + 1] = "vs Mkt: " .. vsMktText(entry.vsMkt) end
	if entry.soldPerDay and entry.soldPerDay > 0 then
		parts[#parts + 1] = format("Sold/day: %.1f", entry.soldPerDay)
	end
	if not entry.speciesID and entry.itemID and ns.Prices then
		local vSell = ns.Prices.VendorSell and ns.Prices.VendorSell(entry.link, entry.itemID)
		if vSell and vSell > 0 then parts[#parts + 1] = "Vendor: " .. exactMoney(vSell) end
		if ns.AllRecipes and ns.AllRecipes.CraftCost then
			local cost = ns.AllRecipes.CraftCost(entry.itemID)
			if cost and cost > 0 then parts[#parts + 1] = "Craft: " .. exactMoney(cost) end
		end
	end
	ui.detailStats:SetText(#parts > 0 and table.concat(parts, "  ·  ") or Color("muted", "No additional price details cached."))

	if not entry.speciesID and ns.Shopping and ns.Shopping.AddMissing then
		ui.addShopBtn:Enable()
	else
		ui.addShopBtn:Disable()
	end
end

updateFooter = function()
	if not ui.footerText then return end
	if state.catalogBuilding then
		ui.footerText:SetText(Color("muted", format("Indexing %s / %s cached items...",
			BreakUpLargeNumbers(state.catalogDone), BreakUpLargeNumbers(state.catalogTotal))))
		return
	end
	if state.enriching then
		ui.footerText:SetText(Color("muted", format("Pricing %s / %s items...",
			BreakUpLargeNumbers(state.enrichDone), BreakUpLargeNumbers(state.enrichTotal))))
		return
	end
	local shown, matched, total = #state.results, #state.filtered, #state.catalog
	local countPart = matched > shown
		and format("Showing top %s of %s matches (%s cached)", BreakUpLargeNumbers(shown), BreakUpLargeNumbers(matched), BreakUpLargeNumbers(total))
		or format("Showing %s of %s cached items", BreakUpLargeNumbers(shown), BreakUpLargeNumbers(total))
	local srcLabel = ns.Prices and ns.Prices.SourceLabel and ns.Prices.SourceLabel() or "Cached"
	local scanAge = ns.Prices and ns.Prices.ScanAge and ns.Prices.ScanAge()
	local ageText = scanAge and ns.Prices.ScanAgeText and ns.Prices.ScanAgeText(scanAge) or nil
	local srcPart = ageText and format("Prices: %s (%s)", srcLabel, ageText) or ("Prices: " .. srcLabel)
	local unnamed = state.nameWarming and countUnnamed() or 0
	local extra = unnamed > 0 and format("  ·  Loading names (%s left)...", BreakUpLargeNumbers(unnamed)) or ""
	ui.footerText:SetText(Color("muted", countPart .. "  ·  " .. srcPart .. extra))
end

---------------------------------------------------------------------------
-- Layout persistence & window construction
---------------------------------------------------------------------------

local function saveLayout()
	if not (ui.frame and ns.db) then return end
	local w, h = math.floor(ui.frame:GetWidth() + 0.5), math.floor(ui.frame:GetHeight() + 0.5)
	local point, _, relPoint, x, y = ui.frame:GetPoint(1)
	ns.db.browserWindow = { width = w, height = h, point = point, relPoint = relPoint, x = x, y = y }
end

local function applyLayout()
	if not ui.frame then return end
	local saved = ns.db and ns.db.browserWindow
	if saved and saved.width and saved.height then
		ui.frame:SetSize(
			math.max(C.MIN_WIDTH, math.min(C.MAX_WIDTH, saved.width)),
			math.max(C.MIN_HEIGHT, math.min(C.MAX_HEIGHT, saved.height)))
		if saved.point and saved.x and saved.y then
			ui.frame:ClearAllPoints()
			ui.frame:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, saved.x, saved.y)
		end
	end
	rebuildHeaders()
	renderResults()
	renderDetail()
end

local function resetFilters()
	state.selectedClass = nil
	state.selectedSubClass = nil
	state.searchText = ""
	state.qualityFilter = nil
	state.marketFilter = nil
	state.transmogFilter = "all"
	state.usableOnly = false
	state.listedOnly = false
	state.pricedOnly = true
	state.adHocLink = nil
	state.adHocItemID = nil
	state.adHocName = nil
	if ui.searchBox then ui.searchBox:SetText("") end
	if ui.qualityDropdown and ui.qualityDropdown.GenerateMenu then ui.qualityDropdown:GenerateMenu() end
	updateFilterButtonText()
	renderCategories()
	runFilter(false)
end

local function createTopBar(parent)
	local box = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate")
	if ns.UI and ns.UI.RegisterSearchBox then
		ns.UI.RegisterSearchBox(box, function(rawLink, cleanName)
			state.adHocLink = rawLink
			state.adHocItemID = rawLink and tonumber(rawLink:match("item:(%d+)")) or nil
			state.adHocName = cleanName
		end)
	end
	box:SetSize(280, 22)
	box:SetPoint("TOPLEFT", C.SIDE + 6, -C.TOP_BAR_Y)
	box:SetAutoFocus(false)
	box:SetFontObject("GameFontHighlight")
	if box.Instructions then
		box.Instructions:SetFontObject("GameFontDisable")
		box.Instructions:SetText("Search item, ID, or Shift-click...")
	end
	box:HookScript("OnTextChanged", function(self)
		local text = self:GetText() or ""
		if text == state.searchText then return end
		state.searchText = text
		if state.searchTimer and state.searchTimer.Cancel then state.searchTimer:Cancel() end
		if C_Timer and C_Timer.NewTimer then
			state.searchTimer = C_Timer.NewTimer(C.SEARCH_DEBOUNCE, function()
				state.searchTimer = nil
				if ui.frame and ui.frame:IsShown() then runFilter(false) end
			end)
		else
			runFilter(false)
		end
	end)
	box:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
		if state.searchTimer and state.searchTimer.Cancel then
			state.searchTimer:Cancel()
			state.searchTimer = nil
		end
		runFilter(false)
	end)
	ui.searchBox = box

	local qDrop = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	qDrop:SetWidth(134)
	qDrop:SetPoint("LEFT", box, "RIGHT", 10, 0)
	qDrop:SetupMenu(function(_, root)
		for _, opt in ipairs(C.QUALITY_OPTIONS) do
			local val, label = opt[1], opt[2]
			local display = val ~= nil and qualityColored(val, label) or label
			root:CreateRadio(display, function() return state.qualityFilter == val end, function()
				state.qualityFilter = val
				runFilter(false)
			end)
		end
	end)
	ui.qualityDropdown = qDrop

	local fDrop = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	fDrop:SetWidth(116)
	fDrop:SetPoint("LEFT", qDrop, "RIGHT", 6, 0)
	fDrop:SetupMenu(function(_, root)
		root:CreateTitle("Market comparison")
		for _, opt in ipairs(C.MARKET_FILTERS) do
			local val, label = opt[1], opt[2]
			root:CreateRadio(label, function() return state.marketFilter == val end, function()
				state.marketFilter = val
				updateFilterButtonText()
				runFilter(false)
			end)
		end
		if ns.Transmog and ns.Transmog.Supported and ns.Transmog.Supported() then
			root:CreateDivider()
			root:CreateTitle("Transmog")
			for _, opt in ipairs(ns.Transmog.FILTERS) do
				root:CreateRadio(opt.label, function() return state.transmogFilter == opt.key end, function()
					state.transmogFilter = opt.key
					updateFilterButtonText()
					runFilter(false)
				end)
			end
			root:CreateCheckbox("Usable by this character only", function() return state.usableOnly end, function()
				state.usableOnly = not state.usableOnly
				updateFilterButtonText()
				runFilter(false)
			end)
		end
		root:CreateDivider()
		root:CreateCheckbox("Listed in last scan only", function() return state.listedOnly end, function()
			state.listedOnly = not state.listedOnly
			updateFilterButtonText()
			runFilter(false)
		end)
		root:CreateCheckbox("Priced items only", function() return state.pricedOnly end, function()
			state.pricedOnly = not state.pricedOnly
			updateFilterButtonText()
			runFilter(false)
		end)
		root:CreateDivider()
		root:CreateButton("Reset filters", resetFilters)
	end)
	ui.filterDropdown = fDrop
	updateFilterButtonText()

	local reset = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	reset:SetText("Reset")
	reset:SetSize(64, 22)
	reset:SetPoint("LEFT", fDrop, "RIGHT", 6, 0)
	reset:SetScript("OnClick", resetFilters)
	ui.resetBtn = reset
end

local function createDetailStrip(parent)
	local box = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
	ns.StyleInset(box)
	box:SetPoint("BOTTOMLEFT", C.SIDE, C.FOOTER_HEIGHT)
	box:SetPoint("BOTTOMRIGHT", -C.SIDE, C.FOOTER_HEIGHT)
	box:SetHeight(C.DETAIL_HEIGHT)
	ui.detailBox = box

	local shopBtn = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
	shopBtn:SetText("Add to Shopping")
	shopBtn:SetSize(130, 24)
	shopBtn:SetPoint("RIGHT", box, "RIGHT", -10, 0)
	shopBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	shopBtn:SetScript("OnClick", function(_, button)
		local entry = findSelectedEntry()
		if not entry then return end
		if button == "RightButton" then
			promptShoppingQty(entry)
		else
			addToShopping(entry, 1)
		end
	end)
	shopBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Add to Shopping list")
		GameTooltip:AddLine("Click: add 1 to your active Shopping list.", 1, 1, 1)
		GameTooltip:AddLine("Right-click: enter an amount to add.", 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	shopBtn:SetScript("OnLeave", GameTooltip_Hide)
	ui.addShopBtn = shopBtn

	local icon = box:CreateTexture(nil, "ARTWORK")
	icon:SetSize(36, 36)
	icon:SetPoint("LEFT", box, "LEFT", 12, 0)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon:Hide()
	ui.detailIcon = icon

	local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetJustifyH("LEFT")
	title:SetWordWrap(false)
	ui.detailTitle = title

	local stats = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	stats:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	stats:SetPoint("RIGHT", shopBtn, "LEFT", -12, 0)
	stats:SetJustifyH("LEFT")
	stats:SetWordWrap(false)
	ui.detailStats = stats
end

local function createPanesAndFooter(parent)
	local bodyBottom = C.FOOTER_HEIGHT + C.DETAIL_HEIGHT + C.DETAIL_GAP
	local catInset = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
	ns.StyleInset(catInset)
	catInset:SetPoint("TOPLEFT", C.SIDE, -C.BODY_TOP)
	catInset:SetPoint("BOTTOMLEFT", C.SIDE, bodyBottom)
	catInset:SetWidth(C.CAT_WIDTH)
	ui.catInset = catInset

	ui.catScrollBox = ns.UI.CreateScrollList(
		parent, C.CAT_ROW_HEIGHT, drawCategoryRow, catInset, C.INSET_PAD, C.INSET_PAD, C.INSET_PAD, C.SCROLLBAR_ROOM)

	local resInset = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
	ns.StyleInset(resInset)
	resInset:SetPoint("TOPLEFT", catInset, "TOPRIGHT", C.PANE_GAP, 0)
	resInset:SetPoint("BOTTOMRIGHT", -C.SIDE, bodyBottom)
	ui.resInset = resInset

	ui.scrollBox = ns.UI.CreateScrollList(
		parent, C.ROW_HEIGHT, drawResultRow, resInset, C.INSET_PAD + C.HEADER_HEIGHT, C.INSET_PAD, C.INSET_PAD, C.SCROLLBAR_ROOM)

	local hBar = parent:CreateTexture(nil, "BACKGROUND", nil, 1)
	hBar:SetPoint("BOTTOMLEFT", ui.scrollBox, "TOPLEFT", 0, 0)
	hBar:SetPoint("BOTTOMRIGHT", ui.scrollBox, "TOPRIGHT", 0, 0)
	hBar:SetHeight(C.HEADER_HEIGHT)
	hBar:SetColorTexture(0, 0, 0, 0.5)
	ui.headerBar = hBar

	local empty = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	empty:SetPoint("CENTER", ui.scrollBox, "CENTER")
	empty:SetWidth(420)
	empty:SetJustifyH("CENTER")
	empty:Hide()
	ui.emptyText = empty

	local refresh = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	refresh:SetText("Refresh")
	refresh:SetSize(78, 22)
	refresh:SetPoint("BOTTOMRIGHT", -24, 5)
	refresh:SetScript("OnClick", function() PriceBrowser.RefreshPrices(true) end)
	ui.refreshBtn = refresh

	local footer = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	footer:SetPoint("BOTTOMLEFT", C.SIDE + 4, 9)
	footer:SetPoint("RIGHT", refresh, "LEFT", -10, 0)
	footer:SetJustifyH("LEFT")
	footer:SetWordWrap(false)
	ui.footerText = footer

	local grip = CreateFrame("Button", nil, parent)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -3, 3)
	grip:SetNormalTexture(C.RESIZE_UP)
	grip:SetHighlightTexture(C.RESIZE_HIGHLIGHT)
	grip:SetPushedTexture(C.RESIZE_DOWN)
	grip:SetScript("OnMouseDown", function() parent:StartSizing("BOTTOMRIGHT") end)
	grip:SetScript("OnMouseUp", function()
		parent:StopMovingOrSizing()
		saveLayout()
		rebuildHeaders()
		renderResults()
	end)
end

local function create()
	local parent = ns.UI.CreateWindow("CraftonomicsPriceBrowserFrame", "Craftonomics - Offline Auction House", C.WIDTH, C.HEIGHT, {
		minWidth = C.MIN_WIDTH, minHeight = C.MIN_HEIGHT, maxWidth = C.MAX_WIDTH, maxHeight = C.MAX_HEIGHT,
		onDragStop = function(self)
			self:StopMovingOrSizing()
			saveLayout()
		end,
	})
	if parent.Inset then parent.Inset:Hide() end
	ui.frame = parent

	createTopBar(parent)
	createDetailStrip(parent)
	createPanesAndFooter(parent)

	parent:SetScript("OnSizeChanged", function()
		if parent:IsShown() then
			rebuildHeaders()
			renderResults()
		end
	end)

	parent:SetScript("OnShow", function()
		events:RegisterEvent("ITEM_DATA_LOAD_RESULT")
		events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
		events:RegisterEvent("AUCTION_HOUSE_SHOW")
		events:RegisterEvent("AUCTION_HOUSE_CLOSED")
		applyLayout()
		if not state.catalogBuilt and not state.catalogBuilding then
			buildCatalog(false)
		else
			renderCategories()
			runFilter(false)
			startNameWarming(false)
		end
	end)

	parent:SetScript("OnHide", function()
		events:UnregisterEvent("ITEM_DATA_LOAD_RESULT")
		events:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
		events:UnregisterEvent("AUCTION_HOUSE_SHOW")
		events:UnregisterEvent("AUCTION_HOUSE_CLOSED")
		state.warmGen = state.warmGen + 1
		state.nameWarming = false
		state.enrichGen = state.enrichGen + 1
		state.enriching = false
		saveSavedNames()
	end)
end

---------------------------------------------------------------------------
-- Events (name events only registered while window is shown; logout persists cache)
---------------------------------------------------------------------------

events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent", function(_, event, arg1, arg2)
	if event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
		if ui.frame and ui.frame:IsShown() then onItemDataLoaded(arg1, arg2) end
	elseif event == "AUCTION_HOUSE_SHOW" or event == "AUCTION_HOUSE_CLOSED" then
		if ui.frame and ui.frame:IsShown() then renderDetail() end
	elseif event == "PLAYER_LOGOUT" then
		saveSavedNames()
	end
end)

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------

function PriceBrowser.Show(query)
	if not ui.frame then create() end
	local wasShown = ui.frame:IsShown()
	if type(query) == "string" and trim(query) ~= "" then
		local q = trim(query)
		state.searchText = q
		if ui.searchBox then ui.searchBox:SetText(q) end
	end
	ui.frame:Show()
	ui.frame:Raise()
	if wasShown and state.catalogBuilt then
		runFilter(false)
	end
end

function PriceBrowser.Hide()
	if ui.frame then ui.frame:Hide() end
end

function PriceBrowser.IsShown()
	return ui.frame ~= nil and ui.frame:IsShown()
end

function PriceBrowser.Toggle(query)
	if type(query) == "string" and trim(query) ~= "" then
		PriceBrowser.Show(query)
		return
	end
	if PriceBrowser.IsShown() then PriceBrowser.Hide() else PriceBrowser.Show() end
end

-- Marks cached prices stale; rebuilds immediately if the window is open, or
-- lazily on the next Show() if closed.
function PriceBrowser.RefreshPrices(forceRebuild)
	state.priceGen = state.priceGen + 1
	if forceRebuild or not state.catalogBuilt then
		state.catalogBuilt = false
	end
	if ui.frame and ui.frame:IsShown() then
		if not state.catalogBuilt then
			buildCatalog(false)
		else
			runFilter(false)
		end
	end
end

-- Exposes pure data/filter operations for automated tests without requiring
-- full Blizzard ScrollBox frame templates.
PriceBrowser._Test = {
	BuildSync = function()
		buildCatalog(true)
		return state.catalog
	end,
	SetSearch = function(text)
		state.searchText = text or ""
		runFilter(true)
		return state.results
	end,
	SetAdHocLink = function(rawLink, cleanName)
		state.adHocLink = rawLink
		state.adHocItemID = rawLink and tonumber(rawLink:match("item:(%d+)")) or nil
		state.adHocName = cleanName
	end,
	SelectCategory = function(classID, subClassID)
		state.selectedClass = classID
		state.selectedSubClass = subClassID
		if classID then state.expandedClasses[classID] = true end
		runFilter(true)
		return state.results
	end,
	SetFilters = function(opts)
		opts = opts or {}
		if opts.quality ~= nil then state.qualityFilter = opts.quality or nil end
		if opts.market ~= nil then state.marketFilter = opts.market or nil end
		if opts.transmog ~= nil then state.transmogFilter = opts.transmog or "all" end
		if opts.usableOnly ~= nil then state.usableOnly = opts.usableOnly == true end
		if opts.listedOnly ~= nil then state.listedOnly = opts.listedOnly == true end
		if opts.pricedOnly ~= nil then state.pricedOnly = opts.pricedOnly == true end
		if opts.sortCol then state.sortCol = opts.sortCol end
		if opts.sortAsc ~= nil then state.sortAsc = opts.sortAsc == true end
		runFilter(true)
		return state.results
	end,
	Categories = function()
		return buildCategoryRows()
	end,
	Results = function()
		return state.results
	end,
	OnItemLoaded = function(itemID)
		onItemDataLoaded(itemID, true)
		runFilter(true)
		return state.results
	end,
	AddToShopping = function(key, qty)
		local entry = state.byKey[key]
		if entry then addToShopping(entry, qty) end
	end,
	SearchLive = function(key)
		local entry = state.byKey[key]
		if entry then searchLiveAH(entry) end
	end,
	Reset = function()
		resetFilters()
		state.catalogBuilt = false
		state.priceGen = state.priceGen + 1
	end,
}

if ns.Transmog and ns.Transmog.Watch then
	ns.Transmog.Watch(function()
		if ui.frame and ui.frame:IsShown() then runFilter(false) end
	end)
end
