-- Craftonomics: Sniper mode inside the embedded Auction House tab (AHTabs.lua).
-- Scans the live auction house for items listed well below Market Value (low
-- vs Mkt %), shows estimated flip profit and sale rate, and opens Craftonomics'
-- inline BuyPane on click so deals can be snapped up without leaving the tab.
local _, ns = ...

local Sniper = {}
ns.Sniper = Sniper

local format = string.format
local Color = ns.Color
local Search = ns.AuctionSearch

local C = {
	OWNER = "sniper",
	REPEAT_DELAY = 5,
	MAX_DEALS = 500,
	FRAME_BUDGET = 4,          -- max ms per frame while processing browse pages or refiltering
	SCAN_DRAW_INTERVAL = 0.75, -- throttle full table sort/redraw while a scan is running
	METRICS_TTL = 300,         -- cache MarketValue & SaleRate per itemID across refilters/passes (5 min)
	INSET_PAD = 4,
	SCROLLBAR_ROOM = 22,
	HEADER_HEIGHT = 22,
	ROW_HEIGHT = 26,
	COL_AVAIL_W = 50,
	COL_RATE_W = 58,
	COL_PROFIT_W = 104,
	COL_VSMKT_W = 58,
	COL_MARKET_W = 108,
	COL_PRICE_W = 108,
	COL_GAP = 8,
	GOLD_ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12|t",
	SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12|t",
	COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12|t",
	CATEGORIES = {
		{ key = "all", label = "All items" },
		{ key = "tradegoods", label = "Trade goods", classes = { "Tradegoods" } },
		{ key = "consumable", label = "Consumables", classes = { "Consumable" } },
		{ key = "recipe", label = "Recipes", classes = { "Recipe" } },
		{ key = "enhancement", label = "Enhancements", classes = { "ItemEnhancement" } },
		{ key = "gem", label = "Gems", classes = { "Gem" } },
		{ key = "gear", label = "Weapons & Armor", classes = { "Weapon", "Armor" } },
		{ key = "armor", label = "Armor", classes = { "Armor" } },
		{ key = "weapon", label = "Weapons", classes = { "Weapon" } },
		{ key = "container", label = "Containers", classes = { "Container" } },
	},
	MAX_BUYOUTS = ns.QUALITY_CRAFTING and {
		{ value = 0, label = "Any buyout" },
		{ value = 1000000, label = "Up to 100g" },
		{ value = 5000000, label = "Up to 500g" },
		{ value = 10000000, label = "Up to 1,000g" },
		{ value = 50000000, label = "Up to 5,000g" },
		{ value = 100000000, label = "Up to 10,000g" },
		{ value = 250000000, label = "Up to 25,000g" },
		{ value = 500000000, label = "Up to 50,000g" },
	} or {
		{ value = 0, label = "Any buyout" },
		{ value = 10000, label = "Up to 1g" },
		{ value = 50000, label = "Up to 5g" },
		{ value = 100000, label = "Up to 10g" },
		{ value = 250000, label = "Up to 25g" },
		{ value = 500000, label = "Up to 50g" },
		{ value = 1000000, label = "Up to 100g" },
		{ value = 5000000, label = "Up to 500g" },
	},
	QUALITIES = {
		{ value = 0, label = "Any quality" },
		{ value = 1, label = "Common+" },
		{ value = 2, label = "Uncommon+" },
		{ value = 3, label = "Rare+" },
		{ value = 4, label = "Epic+" },
	},
	SALE_RATES = {
		{ value = 0, label = "Any sale rate" },
		{ value = 0.05, label = "5%+" },
		{ value = 0.10, label = "10%+" },
		{ value = 0.20, label = "20%+" },
		{ value = 0.30, label = "30%+" },
		{ value = 0.50, label = "50%+" },
	},
	QUALITY_FILTERS = {
		[0] = "PoorQuality",
		[1] = "CommonQuality",
		[2] = "UncommonQuality",
		[3] = "RareQuality",
		[4] = "EpicQuality",
		[5] = "LegendaryQuality",
		[6] = "ArtifactQuality",
	},
	SOURCE_NAMES = { tsm = "TSM", auctionator = "Auctionator", own = "Craftonomics" },
}

local panel
local ui = {}
local state = {
	scanning = false,
	waitingNext = false,
	gen = 0,
	refilterGen = 0,
	refiltering = false,
	pass = 0,
	pages = 0,
	scannedItems = 0,
	rawMap = {},
	lastRaw = {},
	metricsCache = {},
	metricsCacheAt = 0,
	lastScanDraw = 0,
	dealCount = 0,
	dealsByKey = {},
	deals = {},
	passSeen = {},
	prevPassDeals = {},
	passFoundNew = false,
	ignored = {},
	ignoredCount = 0,
	sortCol = "vsMkt",
	sortAsc = true,
	statusMessage = nil,
	hasUnnamed = false,
	nameRefreshDue = false,
	clientExpFilter = false,
}

local exact = function(copper)
	if ns.Format and ns.Format.ExactMoney then return ns.Format.ExactMoney(copper) end
	return GetMoneyString(copper or 0, true)
end

---------------------------------------------------------------------------
-- Settings & helpers
---------------------------------------------------------------------------

local function minProfitCopperFromDB(db)
	db = db or ns.db or {}
	local copper = tonumber(db.sniperMinProfit)
	if copper ~= nil then return math.max(0, math.floor(copper + 0.5)) end
	local legacyGold = tonumber(db.sniperMinProfitGold)
	if legacyGold ~= nil then return math.max(0, math.floor(legacyGold * 10000 + 0.5)) end
	return ns.QUALITY_CRAFTING and 500000 or 1000
end

local function usesCopper()
	if C_AuctionHouse and C_AuctionHouse.SupportsCopperValues then
		return C_AuctionHouse.SupportsCopperValues() == true
	end
	return not ns.QUALITY_CRAFTING
end

local function currentConfig()
	local db = ns.db or {}
	local maxVs = tonumber(db.sniperMaxVsMarket)
	if maxVs == nil then maxVs = -30 end
	return {
		category = db.sniperCategory or "all",
		currentExp = ns.QUALITY_CRAFTING and (db.sniperCurrentExp ~= false) or false,
		maxVsMarket = math.max(-99, math.min(0, math.floor(maxVs))),
		minProfitCopper = minProfitCopperFromDB(db),
		minSaleRate = tonumber(db.sniperMinSaleRate) or 0,
		minQuality = tonumber(db.sniperMinQuality) or 1,
		continuous = db.sniperContinuous == true,
		sound = db.sniperSound ~= false,
		skipGear = db.sniperSkipGear == true,
		transmog = db.sniperTransmog or "all",
		usableOnly = db.sniperUsableOnly == true,
		maxBuyout = math.max(0, math.floor((tonumber(db.sniperMaxBuyout) or 0) + 0.5)),
		collectorMode = db.sniperCollectorMode == true,
	}
end

local function categorySpec(key)
	for _, cat in ipairs(C.CATEGORIES) do
		if cat.key == key then return cat end
	end
	return C.CATEGORIES[1]
end

local function browsePriceSorts()
	local sortEnum = Enum and Enum.AuctionHouseSortOrder
	if not (sortEnum and sortEnum.Price ~= nil) then return {} end
	local sorts = { { sortOrder = sortEnum.Price, reverseSort = false } }
	if sortEnum.Name ~= nil then
		sorts[#sorts + 1] = { sortOrder = sortEnum.Name, reverseSort = false }
	end
	return sorts
end

local function buildBrowseQuery(cfg, skipCurrentExp, skipQuality, skipTransmog)
	cfg = cfg or currentConfig()
	local filters = {}
	local ahFilter = Enum and Enum.AuctionHouseFilter
	local wantCurrentExp = cfg.currentExp and not skipCurrentExp and ahFilter and ahFilter.CurrentExpansionOnly ~= nil
	local wantUncollected = cfg.transmog == "uncollected" and not skipTransmog
		and ahFilter and ahFilter.UncollectedOnly ~= nil
	local wantUsable = cfg.usableOnly and not skipTransmog and ahFilter and ahFilter.UsableOnly ~= nil
	-- In WoW's C_AuctionHouse.SendBrowseQuery, passing any non-empty `filters`
	-- array without quality flags results in 0 matching qualities (0 items).
	-- Always include quality filters from minQuality..ArtifactQuality whenever
	-- `filters` is non-empty.
	local wantQuality = not skipQuality and ahFilter and ahFilter.CommonQuality ~= nil
		and (wantCurrentExp or wantUncollected or wantUsable or cfg.minQuality > 0)
	if wantCurrentExp then
		filters[#filters + 1] = ahFilter.CurrentExpansionOnly
	end
	if wantUncollected then
		filters[#filters + 1] = ahFilter.UncollectedOnly
	end
	if wantUsable then
		filters[#filters + 1] = ahFilter.UsableOnly
	end
	if wantQuality then
		local startQ = math.max(0, math.min(6, cfg.minQuality or 0))
		for q = startQ, 6 do
			local name = C.QUALITY_FILTERS[q]
			local flag = name and ahFilter[name]
			if flag ~= nil then filters[#filters + 1] = flag end
		end
	end
	local itemClassFilters = {}
	local cat = categorySpec(cfg.category)
	if cat and cat.classes and Enum and Enum.ItemClass then
		for _, className in ipairs(cat.classes) do
			local classID = Enum.ItemClass[className]
			if classID ~= nil then
				itemClassFilters[#itemClassFilters + 1] = { classID = classID }
			end
		end
	end
	local filtered = #filters > 0 or #itemClassFilters > 0
	return {
		searchString = "",
		sorts = filtered and browsePriceSorts() or {},
		filters = filters,
		itemClassFilters = itemClassFilters,
	}
end

local function makeRowKey(itemKey)
	if not (itemKey and itemKey.itemID) then return nil end
	local ilvl = itemKey.itemLevel or 0
	if ilvl > 0 then return itemKey.itemID .. "@" .. ilvl end
	return tostring(itemKey.itemID)
end

local function cutRate()
	if ns.db and ns.db.ahCut == false then return 0 end
	if Search and Search.CutRate then return Search.CutRate() end
	return ns.AH_CUT or 0.05
end

local function cachedItemName(itemID)
	local name = ns.Format and ns.Format.ItemName and ns.Format.ItemName(itemID)
	if (not name or name == "") and C_Item and C_Item.GetItemNameByID then
		name = C_Item.GetItemNameByID(itemID)
	end
	return (name and name ~= "") and name or nil
end

local function resolveDealInfo(deal, requestLoad)
	if not deal then return false end
	local info = deal.itemKey and C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo
		and C_AuctionHouse.GetItemKeyInfo(deal.itemKey)
	if info then
		if info.itemName and info.itemName ~= "" then
			deal.name = info.itemName
			deal.unnamed = false
		end
		if info.iconFileID then deal.icon = info.iconFileID end
		if info.quality ~= nil then deal.quality = info.quality end
	end
	if deal.unnamed ~= false then
		local name = cachedItemName(deal.itemID)
		if name then
			deal.name = name
			deal.unnamed = false
		else
			deal.unnamed = true
			if requestLoad and not deal.loadRequested and C_Item and C_Item.RequestLoadItemDataByID then
				deal.loadRequested = true
				C_Item.RequestLoadItemDataByID(deal.itemID)
			end
		end
	end
	if deal.quality == nil and C_Item and C_Item.GetItemQualityByID then
		deal.quality = C_Item.GetItemQualityByID(deal.itemID)
	end
	if not deal.icon and C_Item and C_Item.GetItemIconByID then
		deal.icon = C_Item.GetItemIconByID(deal.itemID)
	end
	return not deal.unnamed
end

local function getCachedMarket(itemID, link)
	local now = GetTime and GetTime() or 0
	if state.metricsCacheAt == 0 or (now - state.metricsCacheAt) >= C.METRICS_TTL then
		wipe(state.metricsCache)
		state.metricsCacheAt = now
	end
	local entry = state.metricsCache[itemID]
	if entry and entry.marketChecked then
		return entry.market, entry.mktSource
	end
	local market, mktSource
	if ns.Prices and ns.Prices.MarketValue then
		market, mktSource = ns.Prices.MarketValue(link, itemID)
	end
	if not entry then
		entry = {}
		state.metricsCache[itemID] = entry
	end
	entry.marketChecked = true
	entry.market = market or nil
	entry.mktSource = mktSource
	return entry.market, entry.mktSource
end

local function getCachedSaleRate(itemID, link)
	local entry = state.metricsCache[itemID]
	if entry and entry.rateChecked then
		return entry.saleRate
	end
	local rate
	if ns.Prices and ns.Prices.SaleRate then
		rate = ns.Prices.SaleRate(link, itemID)
	end
	if not entry then
		entry = {}
		state.metricsCache[itemID] = entry
	end
	entry.rateChecked = true
	entry.saleRate = rate or nil
	return entry.saleRate
end

-- Pure evaluation of one AH browse result against active Sniper thresholds.
-- Returns a deal record when it passes all filters, or nil otherwise.
function Sniper.EvaluateResult(res, cfg)
	if type(res) ~= "table" then return nil end
	local key = res.itemKey
	local price = res.minPrice
	local avail = res.totalQuantity or 0
	if not (key and key.itemID and price and price > 0 and avail > 0) then return nil end
	-- Skip caged battle pets (itemID 82800 uses species pricing, not base cage price).
	if (key.battlePetSpeciesID or 0) > 0 or key.itemID == ns.PET_CAGE_ITEM then return nil end

	local rowKey = makeRowKey(key)
	if not rowKey or state.ignored[rowKey] then return nil end

	cfg = cfg or currentConfig()
	local itemID = key.itemID
	local itemLevel = key.itemLevel or 0
	if cfg.skipGear and itemLevel > 0 then return nil end
	if cfg.maxBuyout > 0 and price > cfg.maxBuyout then return nil end

	-- Fast quality pre-check before touching TSM or Transmog APIs.
	local quality = C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(itemID) or nil
	if cfg.minQuality > 0 and quality ~= nil and quality < cfg.minQuality then
		return nil
	end

	-- When server-side CurrentExpansionOnly fell back to a full scan, filter
	-- cached items to the current expansion client-side.
	if state.clientExpFilter and cfg.currentExp and C_Item and C_Item.GetItemInfo then
		local curExp = _G.LE_EXPANSION_LEVEL_CURRENT or (_G.GetExpansionLevel and _G.GetExpansionLevel())
		if curExp ~= nil then
			local expacID = select(15, C_Item.GetItemInfo(itemID))
			if expacID ~= nil and expacID ~= curExp then return nil end
		end
	end

	local tmog = ns.Transmog
	local tmogStatus
	if cfg.transmog and cfg.transmog ~= "all" and tmog and tmog.MatchesFilter then
		if not tmog.MatchesFilter(cfg.transmog, itemID, key) then return nil end
		tmogStatus = tmog.Status and tmog.Status(itemID, key) or nil
	end
	if cfg.usableOnly and tmog and tmog.IsUsable then
		if not tmog.IsUsable(itemID) then return nil end
	end

	local link = "item:" .. itemID
	local market, mktSource = getCachedMarket(itemID, link)
	local vsMkt, pctOfMkt, profit
	local cut = cutRate()
	if market and market > 0 then
		vsMkt = math.floor((price - market) * 100 / market + 0.5)
		pctOfMkt = math.max(0, 100 + vsMkt)
		local netMarket = math.floor(market * (1 - cut) + 0.5)
		profit = netMarket - price
	end
	if not cfg.collectorMode then
		if not (market and market > 0) then return nil end
		if vsMkt > cfg.maxVsMarket then return nil end
		if profit < cfg.minProfitCopper then return nil end
	end

	local hasRates = ns.Prices and ns.Prices.HasSaleRate and ns.Prices.HasSaleRate() or false
	local saleRate
	if hasRates and ns.Prices.SaleRate then
		saleRate = getCachedSaleRate(itemID, link)
		if cfg.minSaleRate > 0 and (not saleRate or saleRate < cfg.minSaleRate) then
			return nil
		end
	end

	-- Only resolve item metadata after cheap numeric filters pass.
	-- Never call RequestLoadItemDataByID here during bulk scanning (it floods
	-- GET_ITEM_INFO_RECEIVED for all addons); visible rows request it lazily.
	local info = C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(key)
	if info and info.quality ~= nil then quality = info.quality end
	if cfg.minQuality > 0 and quality ~= nil and quality < cfg.minQuality then
		return nil
	end

	local name = (info and info.itemName and info.itemName ~= "") and info.itemName or cachedItemName(itemID)
	local unnamed = not (name and name ~= "")
	local icon = (info and info.iconFileID)
		or (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID))

	return {
		rowKey = rowKey,
		itemID = itemID,
		itemKey = key,
		itemLevel = itemLevel,
		price = price,
		market = market,
		mktSource = mktSource,
		vsMkt = vsMkt,
		pctOfMkt = pctOfMkt,
		profit = profit,
		cut = cut,
		saleRate = saleRate,
		available = avail,
		name = name,
		unnamed = unnamed,
		quality = quality,
		icon = icon,
		tmogStatus = tmogStatus,
		tmogChecked = tmogStatus ~= nil,
	}
end

---------------------------------------------------------------------------
-- Formatting & sorting
---------------------------------------------------------------------------

local function formatVsMkt(diff)
	if diff == nil then return Color("muted", "-") end
	local text = diff > 0 and format("+%d%%", diff) or format("%d%%", diff)
	if diff <= -40 then return Color("profit", text) end
	if diff <= -15 then return Color("good", text) end
	if diff < 0 then return text end
	return Color("muted", text)
end

local function formatSaleRate(rate)
	if not rate then return Color("muted", "-") end
	local pct = math.floor(rate * 100 + 0.5)
	if pct >= 50 then return Color("profit", pct .. "%") end
	if pct >= 20 then return Color("good", pct .. "%") end
	if pct >= 10 then return Color("heading", pct .. "%") end
	return Color("muted", pct .. "%")
end

local function formatDealName(deal)
	local name = deal.name
	if not name or name == "" then return Color("muted", "Loading...") end
	local colored
	if deal.quality ~= nil and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[deal.quality] then
		colored = ITEM_QUALITY_COLORS[deal.quality].hex .. name .. "|r"
	else
		colored = (ns.Format and ns.Format.RarityColored) and ns.Format.RarityColored(deal.itemID, name) or name
	end
	local cfg = currentConfig()
	local badge = deal.tmogStatus and ns.Transmog and ns.Transmog.Badge
		and ns.Transmog.Badge(deal.tmogStatus, cfg.transmog == "source") or ""
	if badge ~= "" then colored = badge .. " " .. colored end
	if deal.itemLevel and deal.itemLevel > 0 then
		return colored .. " " .. Color("muted", format("(%d)", deal.itemLevel))
	end
	return colored
end

local function rebuildSortedDeals()
	local rows = {}
	for _, deal in pairs(state.dealsByKey) do
		rows[#rows + 1] = deal
	end
	local col = state.sortCol or "vsMkt"
	local asc = state.sortAsc ~= false
	table.sort(rows, function(a, b)
		if col == "name" then
			local na = (a.name or ""):lower()
			local nb = (b.name or ""):lower()
			if na ~= nb then
				if asc then return na < nb else return na > nb end
			end
		elseif col == "price" then
			if a.price ~= b.price then
				if asc then return a.price < b.price else return a.price > b.price end
			end
		elseif col == "market" then
			local ma = a.market or (asc and math.huge or -1)
			local mb = b.market or (asc and math.huge or -1)
			if ma ~= mb then
				if asc then return ma < mb else return ma > mb end
			end
		elseif col == "profit" then
			local pa = a.profit or (asc and math.huge or -math.huge)
			local pb = b.profit or (asc and math.huge or -math.huge)
			if pa ~= pb then
				if asc then return pa < pb else return pa > pb end
			end
		elseif col == "rate" then
			local ra = a.saleRate or (asc and math.huge or -1)
			local rb = b.saleRate or (asc and math.huge or -1)
			if ra ~= rb then
				if asc then return ra < rb else return ra > rb end
			end
		elseif col == "avail" then
			if a.available ~= b.available then
				if asc then return a.available < b.available else return a.available > b.available end
			end
		else
			local va = a.vsMkt or (asc and math.huge or -math.huge)
			local vb = b.vsMkt or (asc and math.huge or -math.huge)
			if va ~= vb then
				if asc then return va < vb else return va > vb end
			end
		end
		local pa, pb = a.profit or -math.huge, b.profit or -math.huge
		if pa ~= pb then return pa > pb end
		if a.price ~= b.price then return a.price < b.price end
		return a.itemID < b.itemID
	end)
	if #rows > C.MAX_DEALS then
		for i = #rows, C.MAX_DEALS + 1, -1 do rows[i] = nil end
	end
	state.deals = rows
	return rows
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function buyPaneOpen()
	return ns.BuyPane ~= nil and ns.BuyPane.IsShown ~= nil and ns.BuyPane.IsShown() == true
end

local function setTableShown(shown)
	if ui.headerBar then ui.headerBar:SetShown(shown) end
	if ui.scrollBox then ui.scrollBox:SetShown(shown) end
	if ui.scrollBar then ui.scrollBar:SetShown(shown) end
	if not shown and ui.emptyText then ui.emptyText:Hide() end
end

local function updateActionButton()
	if not ui.startBtn then return end
	local running = state.scanning or state.waitingNext
	ui.startBtn:SetText(running and "Stop" or "Snipe")
	ui.startBtn:SetEnabled(Search and Search.IsOpen and Search.IsOpen() or false)
end

local function drawHeaders()
	if not ui.headers then return end
	local showRates = ns.Prices and ns.Prices.HasSaleRate and ns.Prices.HasSaleRate() or false
	if ui.hRate and ui.hProfit and ui.hAvail then
		ui.hRate:SetShown(showRates)
		ui.hProfit:ClearAllPoints()
		ui.hProfit:SetPoint("RIGHT", showRates and ui.hRate or ui.hAvail, "LEFT", -C.COL_GAP, 0)
	end
	local col = state.sortCol or "vsMkt"
	local asc = state.sortAsc ~= false
	for key, header in pairs(ui.headers) do
		local active = key == col
		header.text:SetText(active and Color("heading", header.label) or header.label)
		if header.arrow then
			header.arrow:SetShown(active)
			if active then
				if asc then header.arrow:SetTexCoord(0, 1, 1, 0) else header.arrow:SetTexCoord(0, 1, 0, 1) end
			end
		end
	end
end

local function defaultEmptyText()
	local cfg = currentConfig()
	if not cfg.collectorMode and not (ns.Prices and ns.Prices.HasTrend and ns.Prices.HasTrend()) then
		return Color("muted",
			"Sniper compares live auction prices against Market Value.\n\n"
			.. "No Market Value data yet — install TSM, run price scans on the Prices tab, or enable Collector mode in Filter.")
	end
	if state.pass > 0 then
		if cfg.collectorMode then
			return Color("muted", "No items found matching your active transmog and buyout filters.")
		end
		return Color("muted", format("No deals found matching vs Mkt <= %d%% and profit >= %s.",
			cfg.maxVsMarket, exact(cfg.minProfitCopper)))
	end
	return Color("muted",
		"Click Snipe to scan the auction house for deals or uncollected transmog.\n\n"
		.. "Click to buy  ·  Ctrl-click to preview on your character  ·  Right-click to ignore.")
end

local function drawDeals()
	updateActionButton()
	if not ui.scrollBox then return end
	local rows = rebuildSortedDeals()
	for index, row in ipairs(rows) do row.stripe = index % 2 == 0 end
	ui.scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	if ui.emptyText then
		if #rows == 0 and not buyPaneOpen() then
			ui.emptyText:SetText(state.scanning
				and Color("simulated", format("Scanning page %d (%s items checked)...",
					math.max(state.pages, 1), BreakUpLargeNumbers(state.scannedItems)))
				or defaultEmptyText())
			ui.emptyText:Show()
		else
			ui.emptyText:Hide()
		end
	end
	if ui.statusText then
		if state.statusMessage then
			ui.statusText:SetText(state.statusMessage)
		elseif #rows > 0 then
			ui.statusText:SetText(format("%d deal%s  ·  %s",
				#rows, #rows == 1 and "" or "s", Color("muted", "Click: buy  ·  Ctrl-click: preview  ·  Right-click: ignore")))
		else
			ui.statusText:SetText("")
		end
	end
	if ui.sourceText then
		local src = ns.Prices and ns.Prices.TrendSource and ns.Prices.TrendSource()
		local label = src and C.SOURCE_NAMES[src]
		ui.sourceText:SetText(label and Color("muted", "Market: " .. label) or Color("warning", "No market data"))
	end
	drawHeaders()
end

---------------------------------------------------------------------------
-- Scanning engine
---------------------------------------------------------------------------

local function stopLoop(message)
	state.gen = state.gen + 1
	state.refilterGen = state.refilterGen + 1
	state.scanning = false
	state.waitingNext = false
	state.refiltering = false
	Search.Drop(C.OWNER)
	if message ~= nil then state.statusMessage = message end
	drawDeals()
end

function Sniper.Stop(message)
	stopLoop(message)
end

function Sniper.IsScanning()
	return state.scanning or state.waitingNext
end

function Sniper.Deals()
	return state.deals
end

local function setDeal(rowKey, deal)
	local had = state.dealsByKey[rowKey] ~= nil
	if deal then
		if not had then state.dealCount = state.dealCount + 1 end
		state.dealsByKey[rowKey] = deal
	elseif had then
		state.dealCount = math.max(0, state.dealCount - 1)
		state.dealsByKey[rowKey] = nil
	end
end

local function drawDealsThrottled()
	if ui.statusText and state.statusMessage then
		ui.statusText:SetText(state.statusMessage)
	end
	local now = GetTime and GetTime() or 0
	if (now - (state.lastScanDraw or 0)) >= C.SCAN_DRAW_INTERVAL then
		state.lastScanDraw = now
		drawDeals()
	end
end

-- Re-evaluates all items from the most recent scan pass with current filters.
-- Time-sliced to C.FRAME_BUDGET ms/frame in live WoW so filtering 30,000+ items
-- never stalls a frame; runs synchronously in headless unit tests.
function Sniper.Refilter()
	state.refilterGen = state.refilterGen + 1
	local rgen = state.refilterGen
	local cfg = currentConfig()
	wipe(state.dealsByKey)
	state.dealCount = 0
	state.hasUnnamed = false

	local work = {}
	for rowKey, res in pairs(state.lastRaw) do
		work[#work + 1] = { rowKey, res }
	end
	local total = #work
	if total == 0 then
		state.refiltering = false
		drawDeals()
		return
	end

	local idx = 1
	local profiler = _G.debugprofilestop
	state.refiltering = true

	local function step()
		if state.refilterGen ~= rgen then return end
		local deadline = profiler and (profiler() + C.FRAME_BUDGET) or nil
		while idx <= total do
			local pair = work[idx]
			idx = idx + 1
			local deal = Sniper.EvaluateResult(pair[2], cfg)
			if deal then
				setDeal(pair[1], deal)
				if deal.unnamed then state.hasUnnamed = true end
			end
			if deadline and (idx % 32 == 0) and profiler() >= deadline then
				if ui.statusText then
					ui.statusText:SetText(Color("simulated", format("Filtering %s / %s items...",
						BreakUpLargeNumbers(idx - 1), BreakUpLargeNumbers(total))))
				end
				C_Timer.After(0, step)
				return
			end
		end
		state.refiltering = false
		if state.pass > 0 and not state.scanning and not state.waitingNext then
			state.statusMessage = format("Scan done (%s items · %d deal%s).",
				BreakUpLargeNumbers(total), state.dealCount, state.dealCount == 1 and "" or "s")
		end
		drawDeals()
	end

	step()
end

local function playDealSound()
	if not (ns.db and ns.db.sniperSound ~= false) then return end
	local kit = (SOUNDKIT and (SOUNDKIT.AUCTION_WINDOW_OPEN or SOUNDKIT.READY_CHECK)) or 8959
	if PlaySound then pcall(PlaySound, kit) end
end

local startPass

local function finishPass(gen, problem)
	if state.gen ~= gen then return end
	state.scanning = false
	Search.Drop(C.OWNER)

	if not problem then
		state.pass = state.pass + 1
		-- Snapshot raw browse results from this pass for instant in-memory re-filtering.
		wipe(state.lastRaw)
		for rowKey, res in pairs(state.rawMap) do
			state.lastRaw[rowKey] = res
		end
		-- Remove deals from earlier passes that disappeared from the AH.
		for rowKey in pairs(state.dealsByKey) do
			if not state.passSeen[rowKey] then
				setDeal(rowKey, nil)
			end
		end
		local dealCount = 0
		wipe(state.prevPassDeals)
		for rowKey in pairs(state.dealsByKey) do
			state.prevPassDeals[rowKey] = true
			dealCount = dealCount + 1
		end
		state.dealCount = dealCount
		if state.passFoundNew and dealCount > 0 then
			playDealSound()
		end
		local cfg = currentConfig()
		if cfg.continuous and Search.IsOpen() and panel and panel:IsVisible() and not buyPaneOpen() then
			state.waitingNext = true
			state.statusMessage = Color("simulated", format("Pass #%d done (%s items · %d deal%s) — next scan in %ds...",
				state.pass, BreakUpLargeNumbers(state.scannedItems), dealCount, dealCount == 1 and "" or "s",
				C.REPEAT_DELAY))
			drawDeals()
			C_Timer.After(C.REPEAT_DELAY, function()
				if state.gen ~= gen then return end
				state.waitingNext = false
				if Search.IsOpen() and panel and panel:IsVisible() and not buyPaneOpen() then
					startPass(gen)
				else
					drawDeals()
				end
			end)
			return
		end
		state.statusMessage = format("Scan done (%s items · %d deal%s).",
			BreakUpLargeNumbers(state.scannedItems), dealCount, dealCount == 1 and "" or "s")
	else
		state.statusMessage = Color("warning", problem)
	end
	drawDeals()
end

-- Processes one AH browse page across 4ms frame slices so large 500-item pages
-- never cause >50ms frame spikes; runs synchronously when debugprofilestop is nil.
local function processSliceAsync(results, fromIndex, cfg, gen, onDone)
	if type(results) ~= "table" then
		if onDone then onDone() end
		return
	end
	local i = fromIndex or 1
	local n = #results
	local profiler = _G.debugprofilestop

	local function step()
		if state.gen ~= gen then return end
		local deadline = profiler and (profiler() + C.FRAME_BUDGET) or nil
		while i <= n do
			local res = results[i]
			i = i + 1
			local key = res and res.itemKey
			local rowKey = makeRowKey(key)
			if rowKey then
				state.scannedItems = state.scannedItems + 1
				state.rawMap[rowKey] = res
				local deal = Sniper.EvaluateResult(res, cfg)
				if deal then
					state.passSeen[rowKey] = true
					if not state.prevPassDeals[rowKey] and not state.dealsByKey[rowKey] then
						state.passFoundNew = true
					end
					setDeal(rowKey, deal)
					if deal.unnamed then state.hasUnnamed = true end
				else
					setDeal(rowKey, nil)
				end
			end
			if deadline and (i % 24 == 0) and profiler() >= deadline then
				C_Timer.After(0, step)
				return
			end
		end
		if onDone then onDone() end
	end

	step()
end

local requestNextPage

requestNextPage = function(gen, cfg, seenCount)
	if state.gen ~= gen then return end
	if C_AuctionHouse and C_AuctionHouse.HasFullBrowseResults and C_AuctionHouse.HasFullBrowseResults() then
		return finishPass(gen)
	end
	Search.BrowseMore(C.OWNER, function(added)
		if state.gen ~= gen then return end
		if not added then
			if C_AuctionHouse and C_AuctionHouse.HasFullBrowseResults and C_AuctionHouse.HasFullBrowseResults() then
				return finishPass(gen)
			end
			return finishPass(gen, "The auction house stopped answering.")
		end
		state.pages = state.pages + 1
		local slice, startAt = nil, 1
		if type(added) == "table" and #added > 0 then
			slice, startAt = added, 1
			seenCount = seenCount + #added
		elseif C_AuctionHouse and C_AuctionHouse.GetBrowseResults then
			local all = C_AuctionHouse.GetBrowseResults()
			if type(all) == "table" and #all > seenCount then
				slice, startAt = all, seenCount + 1
				seenCount = #all
			end
		end
		processSliceAsync(slice, startAt, cfg, gen, function()
			if state.gen ~= gen then return end
			state.statusMessage = Color("simulated", format("Scanning page %d (%s items · %d deal%s)...",
				state.pages, BreakUpLargeNumbers(state.scannedItems), state.dealCount, state.dealCount == 1 and "" or "s"))
			drawDealsThrottled()
			requestNextPage(gen, cfg, seenCount)
		end)
	end)
end

local function runBrowsePass(gen, cfg, fallbackStep)
	if state.gen ~= gen then return end
	local skipCurrentExp = fallbackStep >= 1
	local skipQuality = fallbackStep >= 2
	local skipTransmog = fallbackStep >= 3
	state.clientExpFilter = skipCurrentExp and cfg.currentExp == true
	Search.BrowseFiltered(C.OWNER, buildBrowseQuery(cfg, skipCurrentExp, skipQuality, skipTransmog), function(results)
		if state.gen ~= gen then return end
		if type(results) ~= "table" then
			return finishPass(gen, "Couldn't query the auction house.")
		end
		local full = C_AuctionHouse and C_AuctionHouse.HasFullBrowseResults and C_AuctionHouse.HasFullBrowseResults()
		-- Fallback if Blizzard's server returns 0 items for server-side
		-- CurrentExpansionOnly / quality / transmog filter flags with an empty searchString.
		if #results == 0 and full then
			if fallbackStep == 0 and cfg.currentExp then
				return runBrowsePass(gen, cfg, 1)
			elseif fallbackStep < 2 and (cfg.currentExp or cfg.minQuality > 0) then
				return runBrowsePass(gen, cfg, 2)
			elseif fallbackStep < 3 and (cfg.transmog == "uncollected" or cfg.usableOnly) then
				return runBrowsePass(gen, cfg, 3)
			end
		end
		state.pages = 1
		processSliceAsync(results, 1, cfg, gen, function()
			if state.gen ~= gen then return end
			state.statusMessage = Color("simulated", format("Scanning page 1 (%s items · %d deal%s)...",
				BreakUpLargeNumbers(state.scannedItems), state.dealCount, state.dealCount == 1 and "" or "s"))
			drawDealsThrottled()
			requestNextPage(gen, cfg, #results)
		end)
	end)
end

startPass = function(gen)
	if state.gen ~= gen then return end
	if not (Search and Search.IsOpen and Search.IsOpen()) then
		return finishPass(gen, "Open the auction house to snipe.")
	end
	if ns.PriceScan and ns.PriceScan.State and ns.PriceScan.State() and ns.PriceScan.Stop then
		ns.PriceScan.Stop()
	end
	local cfg = currentConfig()
	state.scanning = true
	state.waitingNext = false
	state.pages = 0
	state.scannedItems = 0
	state.lastScanDraw = GetTime and GetTime() or 0
	state.passFoundNew = false
	state.clientExpFilter = false
	wipe(state.rawMap)
	wipe(state.passSeen)
	state.statusMessage = Color("simulated", "Starting Sniper scan...")
	drawDeals()
	runBrowsePass(gen, cfg, 0)
end

function Sniper.Start()
	if not (Search and Search.IsOpen and Search.IsOpen()) then return false end
	if ns.BuyPane and ns.BuyPane.Close and buyPaneOpen() then
		ns.BuyPane.Close(true)
		setTableShown(true)
	end
	state.gen = state.gen + 1
	local gen = state.gen
	startPass(gen)
	return true
end

function Sniper.IgnoreItem(rowKey)
	if not rowKey or state.ignored[rowKey] then return end
	state.ignored[rowKey] = true
	state.ignoredCount = state.ignoredCount + 1
	setDeal(rowKey, nil)
	drawDeals()
end

function Sniper.ClearIgnored()
	wipe(state.ignored)
	state.ignoredCount = 0
	Sniper.Refilter()
end

function Sniper.ClearResults()
	state.refilterGen = state.refilterGen + 1
	state.refiltering = false
	wipe(state.dealsByKey)
	state.dealCount = 0
	wipe(state.deals)
	wipe(state.lastRaw)
	wipe(state.rawMap)
	wipe(state.prevPassDeals)
	wipe(state.metricsCache)
	state.metricsCacheAt = 0
	state.pass = 0
	state.statusMessage = nil
	drawDeals()
end

---------------------------------------------------------------------------
-- Inline BuyPane integration
---------------------------------------------------------------------------

local function updateDealFromLiveListings(itemID, itemKey, rows)
	if not itemID then return end
	local rowKey = makeRowKey(itemKey) or tostring(itemID)
	local bestPrice, totalAvail = nil, 0
	for _, r in ipairs(rows or {}) do
		if r.price and r.price > 0 and (not bestPrice or r.price < bestPrice) then
			bestPrice = r.price
		end
		totalAvail = totalAvail + (r.qty or 0)
	end
	if not (bestPrice and totalAvail > 0) then
		setDeal(rowKey, nil)
		state.lastRaw[rowKey] = nil
		drawDeals()
		return
	end
	local updatedRes = {
		itemKey = itemKey or (C_AuctionHouse and C_AuctionHouse.MakeItemKey and C_AuctionHouse.MakeItemKey(itemID))
			or { itemID = itemID },
		minPrice = bestPrice,
		totalQuantity = totalAvail,
	}
	state.lastRaw[rowKey] = updatedRes
	local deal = Sniper.EvaluateResult(updatedRes, currentConfig())
	setDeal(rowKey, deal)
	drawDeals()
end

local buyCallbacks = {
	onClose = function()
		setTableShown(true)
		drawDeals()
	end,
	onListings = updateDealFromLiveListings,
	getBadge = function(itemID, itemKey)
		local rowKey = makeRowKey(itemKey) or tostring(itemID)
		local deal = state.dealsByKey[rowKey]
		if deal and deal.market then
			return Color("muted", "Mkt: ") .. exact(deal.market) .. "  " .. formatVsMkt(deal.vsMkt)
		end
		if ns.Prices and ns.Prices.MarketValue then
			local mkt = ns.Prices.MarketValue("item:" .. itemID, itemID)
			if mkt and mkt > 0 then return Color("muted", "Mkt: ") .. exact(mkt) end
		end
		return ""
	end,
}

local function openInlineBuy(deal)
	if not (deal and deal.itemID) then return end
	if state.scanning or state.waitingNext then
		stopLoop(Color("muted", "Paused while buying — click Snipe to resume."))
	end
	if ns.BuyPane and ns.BuyPane.Attach and ns.BuyPane.Open and ui.listInset then
		ns.BuyPane.Attach(panel, ui.listInset, buyCallbacks)
		setTableShown(false)
		if ns.BuyPane.Open(deal.itemID, 1, deal.itemKey) then return end
		setTableShown(true)
	end
	if ns.ShoppingList and ns.ShoppingList.BuyItem then
		ns.ShoppingList.BuyItem(deal.itemID, 1, deal.itemKey)
	end
end

---------------------------------------------------------------------------
-- UI construction
---------------------------------------------------------------------------

local function filtersAreDefault()
	local cfg = currentConfig()
	local defaultExp = ns.QUALITY_CRAFTING == true
	return cfg.minSaleRate == 0
		and cfg.minQuality == 1
		and cfg.continuous == false
		and cfg.sound == true
		and cfg.skipGear == false
		and cfg.currentExp == defaultExp
		and cfg.transmog == "all"
		and cfg.usableOnly == false
		and cfg.maxBuyout == 0
		and cfg.collectorMode == false
		and state.ignoredCount == 0
end

local function resetFilterMenu()
	if not ns.db then return end
	ns.db.sniperMinSaleRate = 0
	ns.db.sniperMinQuality = 1
	ns.db.sniperContinuous = false
	ns.db.sniperSound = true
	ns.db.sniperSkipGear = false
	ns.db.sniperCurrentExp = ns.QUALITY_CRAFTING == true
	ns.db.sniperTransmog = "all"
	ns.db.sniperUsableOnly = false
	ns.db.sniperMaxBuyout = 0
	ns.db.sniperCollectorMode = false
	wipe(state.ignored)
	state.ignoredCount = 0
	Sniper.Refilter()
	if ui.filterBtn and ui.filterBtn.ValidateResetState then ui.filterBtn:ValidateResetState() end
end

local function populateFilterMenu(_, root)
	local function validate()
		if ui.filterBtn and ui.filterBtn.ValidateResetState then ui.filterBtn:ValidateResetState() end
	end
	root:CreateTitle("Sniper options")
	root:CreateCheckbox("Repeat scan continuously",
		function() return currentConfig().continuous end,
		function()
			ns.db.sniperContinuous = not currentConfig().continuous
			validate()
		end)
	root:CreateCheckbox("Alert sound on new deals",
		function() return currentConfig().sound end,
		function()
			ns.db.sniperSound = not currentConfig().sound
			validate()
		end)
	if ns.QUALITY_CRAFTING then
		root:CreateCheckbox("Current expansion only",
			function() return currentConfig().currentExp end,
			function()
				ns.db.sniperCurrentExp = not currentConfig().currentExp
				validate()
			end)
	end
	root:CreateCheckbox("Hide gear (ilvl variants)",
		function() return currentConfig().skipGear end,
		function()
			ns.db.sniperSkipGear = not currentConfig().skipGear
			Sniper.Refilter()
			validate()
		end)

	if ns.Transmog and ns.Transmog.Supported and ns.Transmog.Supported() then
		root:CreateDivider()
		root:CreateTitle("Transmog & collecting")
		local tmogMenu = root:CreateButton("Transmog")
		for _, opt in ipairs(ns.Transmog.FILTERS) do
			tmogMenu:CreateRadio(opt.label,
				function() return currentConfig().transmog == opt.key end,
				function()
					ns.db.sniperTransmog = opt.key
					Sniper.Refilter()
					validate()
				end)
		end
		root:CreateCheckbox("Collector mode (ignore vs Mkt & profit)",
			function() return currentConfig().collectorMode end,
			function()
				local nextVal = not currentConfig().collectorMode
				ns.db.sniperCollectorMode = nextVal
				if nextVal and (state.sortCol == "vsMkt" or state.sortCol == "profit") then
					state.sortCol = "price"
					state.sortAsc = true
				end
				Sniper.Refilter()
				validate()
			end)
		root:CreateCheckbox("Usable by this character only",
			function() return currentConfig().usableOnly end,
			function()
				ns.db.sniperUsableOnly = not currentConfig().usableOnly
				Sniper.Refilter()
				validate()
			end)
	end

	root:CreateDivider()
	local maxMenu = root:CreateButton("Max buyout")
	for _, b in ipairs(C.MAX_BUYOUTS) do
		maxMenu:CreateRadio(b.label,
			function() return currentConfig().maxBuyout == b.value end,
			function()
				ns.db.sniperMaxBuyout = b.value
				Sniper.Refilter()
				validate()
			end)
	end

	local qualMenu = root:CreateButton("Min quality")
	for _, q in ipairs(C.QUALITIES) do
		qualMenu:CreateRadio(q.label,
			function() return currentConfig().minQuality == q.value end,
			function()
				ns.db.sniperMinQuality = q.value
				Sniper.Refilter()
				validate()
			end)
	end

	if ns.Prices and ns.Prices.HasSaleRate and ns.Prices.HasSaleRate() then
		local rateMenu = root:CreateButton("Min sale rate")
		for _, r in ipairs(C.SALE_RATES) do
			rateMenu:CreateRadio(r.label,
				function() return currentConfig().minSaleRate == r.value end,
				function()
					ns.db.sniperMinSaleRate = r.value
					Sniper.Refilter()
					validate()
				end)
		end
	end

	if state.ignoredCount > 0 then
		root:CreateDivider()
		root:CreateButton(format("Clear ignored items (%d)", state.ignoredCount), function()
			Sniper.ClearIgnored()
			validate()
		end)
	end
end

local function syncProfitBoxes(copper)
	copper = math.max(0, math.floor((copper or 0) + 0.5))
	local g = math.floor(copper / 10000)
	local s = math.floor(copper / 100) % 100
	local c = copper % 100
	if ui.profitGoldBox then ui.profitGoldBox:SetText(g > 0 and tostring(g) or "") end
	if ui.profitSilverBox then ui.profitSilverBox:SetText(s > 0 and tostring(s) or "") end
	if ui.profitCopperBox then ui.profitCopperBox:SetText(c > 0 and tostring(c) or "") end
end

local function buildToolbar(root)
	local startBtn = CreateFrame("Button", nil, root, "UIPanelButtonTemplate")
	startBtn:SetText("Snipe")
	startBtn:SetSize(74, 22)
	startBtn:SetPoint("TOPLEFT", 10, -10)
	startBtn:SetScript("OnClick", function()
		if state.scanning or state.waitingNext then
			stopLoop(Color("muted", "Sniper stopped."))
		else
			Sniper.Start()
		end
	end)
	ui.startBtn = startBtn

	local catDropdown = CreateFrame("DropdownButton", nil, root, "WowStyle1DropdownTemplate")
	catDropdown:SetWidth(136)
	catDropdown:SetPoint("LEFT", startBtn, "RIGHT", 6, 0)
	if catDropdown.SetSelectionTranslator then
		catDropdown:SetSelectionTranslator(function()
			return categorySpec(currentConfig().category).label
		end)
	end
	if catDropdown.SetDefaultText then catDropdown:SetDefaultText("All items") end
	if catDropdown.SetupMenu then
		catDropdown:SetupMenu(function(_, menuRoot)
			menuRoot:CreateTitle("Scan category")
			for _, cat in ipairs(C.CATEGORIES) do
				menuRoot:CreateRadio(cat.label,
					function() return currentConfig().category == cat.key end,
					function()
						ns.db.sniperCategory = cat.key
						if catDropdown.Update then catDropdown:Update() end
					end)
			end
		end)
	end
	ui.catDropdown = catDropdown

	local vsLabel = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	vsLabel:SetPoint("LEFT", catDropdown, "RIGHT", 10, 0)
	vsLabel:SetText("vs Mkt <=")

	local vsBox = CreateFrame("EditBox", nil, root, "InputBoxTemplate")
	vsBox:SetSize(40, 20)
	vsBox:SetPoint("LEFT", vsLabel, "RIGHT", 8, 0)
	vsBox:SetAutoFocus(false)
	vsBox:SetMaxLetters(4)
	vsBox:SetFontObject("GameFontHighlight")
	local function commitVsBox()
		local val = tonumber(strtrim(vsBox:GetText() or ""))
		if val == nil then val = currentConfig().maxVsMarket end
		val = math.floor(val)
		if val > 0 then val = -val end
		val = math.max(-99, math.min(0, val))
		ns.db.sniperMaxVsMarket = val
		vsBox:SetText(tostring(val))
		Sniper.Refilter()
	end
	vsBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	vsBox:SetScript("OnEscapePressed", function(self)
		self:SetText(tostring(currentConfig().maxVsMarket))
		self:ClearFocus()
	end)
	vsBox:SetScript("OnEditFocusLost", commitVsBox)
	vsBox:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Maximum vs Mkt %")
		GameTooltip:AddLine("Only show auctions listed at least this far below Market Value (e.g. -30 = 30% below market or cheaper).", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	vsBox:SetScript("OnLeave", GameTooltip_Hide)
	ui.vsBox = vsBox

	local pctLabel = root:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	pctLabel:SetPoint("LEFT", vsBox, "RIGHT", 2, 0)
	pctLabel:SetText("%")

	local profitLabel = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	profitLabel:SetPoint("LEFT", pctLabel, "RIGHT", 10, 0)
	profitLabel:SetText("Min profit")

	local function commitProfitBoxes()
		local g = tonumber(strtrim(ui.profitGoldBox:GetText() or "")) or 0
		local s = ui.profitSilverBox and (tonumber(strtrim(ui.profitSilverBox:GetText() or "")) or 0) or 0
		local c = ui.profitCopperBox and (tonumber(strtrim(ui.profitCopperBox:GetText() or "")) or 0) or 0
		local total = math.max(0, math.floor(g) * 10000 + math.floor(s) * 100 + math.floor(c))
		ns.db.sniperMinProfit = total
		ns.db.sniperMinProfitGold = nil
		syncProfitBoxes(total)
		Sniper.Refilter()
	end

	local function makeCoinBox(width, maxLetters, anchor, offsetX, iconMarkup)
		local box = CreateFrame("EditBox", nil, root, "InputBoxTemplate")
		box:SetSize(width, 20)
		box:SetPoint("LEFT", anchor, "RIGHT", offsetX, 0)
		box:SetAutoFocus(false)
		if box.SetNumeric then box:SetNumeric(true) end
		box:SetMaxLetters(maxLetters)
		box:SetFontObject("GameFontHighlight")
		box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
		box:SetScript("OnEscapePressed", function(self)
			syncProfitBoxes(currentConfig().minProfitCopper)
			self:ClearFocus()
		end)
		box:SetScript("OnEditFocusLost", commitProfitBoxes)
		box:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText("Minimum flip profit")
			GameTooltip:AddLine("Minimum estimated net profit per unit after the auction house cut, compared against Market Value. Leave empty for no minimum.", 1, 1, 1, true)
			GameTooltip:Show()
		end)
		box:SetScript("OnLeave", GameTooltip_Hide)
		local icon = root:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		icon:SetPoint("LEFT", box, "RIGHT", 2, 0)
		icon:SetText(iconMarkup)
		return box, icon
	end

	local withCopper = usesCopper()
	local goldBox, goldIcon = makeCoinBox(withCopper and 42 or 48, 6, profitLabel, 8, C.GOLD_ICON)
	local silverBox, silverIcon = makeCoinBox(28, 2, goldIcon, 10, C.SILVER_ICON)
	ui.profitGoldBox, ui.profitSilverBox = goldBox, silverBox
	local coinBoxes = { goldBox, silverBox }
	local lastAnchor = silverIcon
	if withCopper then
		local copperBox, copperIcon = makeCoinBox(28, 2, silverIcon, 10, C.COPPER_ICON)
		ui.profitCopperBox = copperBox
		coinBoxes[#coinBoxes + 1] = copperBox
		lastAnchor = copperIcon
	end
	for idx, box in ipairs(coinBoxes) do
		box:SetScript("OnTabPressed", function()
			coinBoxes[idx % #coinBoxes + 1]:SetFocus()
		end)
	end

	local filterBtn = CreateFrame("DropdownButton", nil, root, "WowStyle1FilterDropdownTemplate")
	filterBtn:SetSize(88, 22)
	filterBtn:SetPoint("LEFT", lastAnchor, "RIGHT", 10, 0)
	filterBtn:SetText(FILTER or "Filter")
	if filterBtn.SetupMenu then filterBtn:SetupMenu(populateFilterMenu) end
	if filterBtn.SetIsDefaultCallback then filterBtn:SetIsDefaultCallback(filtersAreDefault) end
	if filterBtn.SetDefaultCallback then filterBtn:SetDefaultCallback(resetFilterMenu) end
	ui.filterBtn = filterBtn

	local clearBtn = CreateFrame("Button", nil, root, "UIPanelButtonTemplate")
	clearBtn:SetText("Clear")
	clearBtn:SetSize(56, 22)
	clearBtn:SetPoint("TOPRIGHT", -8, -10)
	clearBtn:SetScript("OnClick", Sniper.ClearResults)
	ui.clearBtn = clearBtn
end

local function buildTable(root)
	local listInset = CreateFrame("Frame", nil, root, "InsetFrameTemplate")
	ns.StyleInset(listInset)
	listInset:SetPoint("TOPLEFT", 6, -38)
	listInset:SetPoint("BOTTOMRIGHT", -6, 30)
	ui.listInset = listInset

	local headerBar = CreateFrame("Frame", nil, root)
	headerBar:SetPoint("TOPLEFT", listInset, "TOPLEFT", C.INSET_PAD, -C.INSET_PAD)
	headerBar:SetPoint("TOPRIGHT", listInset, "TOPRIGHT", -C.SCROLLBAR_ROOM, -C.INSET_PAD)
	headerBar:SetHeight(C.HEADER_HEIGHT)
	local headerBg = headerBar:CreateTexture(nil, "BACKGROUND")
	headerBg:SetAllPoints()
	headerBg:SetColorTexture(0, 0, 0, 0.45)
	local headerRule = headerBar:CreateTexture(nil, "ARTWORK")
	headerRule:SetPoint("BOTTOMLEFT", 0, 0)
	headerRule:SetPoint("BOTTOMRIGHT", 0, 0)
	headerRule:SetHeight(1)
	headerRule:SetColorTexture(0.66, 0.55, 0.32, 0.55)
	ui.headerBar = headerBar

	ui.headers = {}
	local function makeHeader(key, label, justify, defaultAsc)
		local btn = CreateFrame("Button", nil, headerBar)
		btn:SetHeight(C.HEADER_HEIGHT)
		btn.label = label
		btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		btn.text:SetPoint(justify == "LEFT" and "LEFT" or "RIGHT", 0, 0)
		btn.text:SetText(label)
		btn.arrow = ns.UI.CreateSortArrow(btn)
		if justify == "LEFT" then
			btn.arrow:SetPoint("LEFT", btn.text, "RIGHT", 3, 0)
		else
			btn.arrow:SetPoint("RIGHT", btn.text, "LEFT", -3, 0)
		end
		btn:SetScript("OnClick", function()
			if state.sortCol == key then
				state.sortAsc = not (state.sortAsc ~= false)
			else
				state.sortCol = key
				state.sortAsc = defaultAsc
			end
			drawDeals()
		end)
		ui.headers[key] = btn
		return btn
	end

	local hAvail = makeHeader("avail", "Avail.", "RIGHT", false)
	hAvail:SetPoint("RIGHT", headerBar, "RIGHT", -6, 0)
	hAvail:SetWidth(C.COL_AVAIL_W)

	local hRate = makeHeader("rate", "Sale rate", "RIGHT", false)
	hRate:SetPoint("RIGHT", hAvail, "LEFT", -C.COL_GAP, 0)
	hRate:SetWidth(C.COL_RATE_W)

	local hProfit = makeHeader("profit", "Profit", "RIGHT", false)
	hProfit:SetPoint("RIGHT", hRate, "LEFT", -C.COL_GAP, 0)
	hProfit:SetWidth(C.COL_PROFIT_W)

	local hVsMkt = makeHeader("vsMkt", "vs Mkt", "RIGHT", true)
	hVsMkt:SetPoint("RIGHT", hProfit, "LEFT", -C.COL_GAP, 0)
	hVsMkt:SetWidth(C.COL_VSMKT_W)

	local hMarket = makeHeader("market", "Market", "RIGHT", false)
	hMarket:SetPoint("RIGHT", hVsMkt, "LEFT", -C.COL_GAP, 0)
	hMarket:SetWidth(C.COL_MARKET_W)

	local hPrice = makeHeader("price", "Buyout", "RIGHT", true)
	hPrice:SetPoint("RIGHT", hMarket, "LEFT", -C.COL_GAP, 0)
	hPrice:SetWidth(C.COL_PRICE_W)

	local hName = makeHeader("name", "Item", "LEFT", true)
	hName:SetPoint("LEFT", headerBar, "LEFT", 8, 0)
	hName:SetPoint("RIGHT", hPrice, "LEFT", -C.COL_GAP, 0)
	ui.hAvail, ui.hRate, ui.hProfit = hAvail, hRate, hProfit

	local scrollBox, scrollBar = ns.UI.CreateScrollList(root, C.ROW_HEIGHT, function(row, data)
		if not row.price then
			row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			row.stripe = row:CreateTexture(nil, "BACKGROUND")
			row.stripe:SetAllPoints()
			row.stripe:SetColorTexture(1, 1, 1, 0.035)
			row.hl = row:CreateTexture(nil, "HIGHLIGHT")
			row.hl:SetAllPoints()
			row.hl:SetColorTexture(1, 0.85, 0.35, 0.12)

			row.avail = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.avail:SetPoint("RIGHT", -6, 0)
			row.avail:SetWidth(C.COL_AVAIL_W)
			row.avail:SetJustifyH("RIGHT")
			row.avail:SetWordWrap(false)

			row.rate = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.rate:SetPoint("RIGHT", row.avail, "LEFT", -C.COL_GAP, 0)
			row.rate:SetWidth(C.COL_RATE_W)
			row.rate:SetJustifyH("RIGHT")
			row.rate:SetWordWrap(false)

			row.profit = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.profit:SetPoint("RIGHT", row.rate, "LEFT", -C.COL_GAP, 0)
			row.profit:SetWidth(C.COL_PROFIT_W)
			row.profit:SetJustifyH("RIGHT")
			row.profit:SetWordWrap(false)

			row.vsMkt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.vsMkt:SetPoint("RIGHT", row.profit, "LEFT", -C.COL_GAP, 0)
			row.vsMkt:SetWidth(C.COL_VSMKT_W)
			row.vsMkt:SetJustifyH("RIGHT")
			row.vsMkt:SetWordWrap(false)

			row.market = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.market:SetPoint("RIGHT", row.vsMkt, "LEFT", -C.COL_GAP, 0)
			row.market:SetWidth(C.COL_MARKET_W)
			row.market:SetJustifyH("RIGHT")
			row.market:SetWordWrap(false)

			row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.price:SetPoint("RIGHT", row.market, "LEFT", -C.COL_GAP, 0)
			row.price:SetWidth(C.COL_PRICE_W)
			row.price:SetJustifyH("RIGHT")
			row.price:SetWordWrap(false)

			row.icon = row:CreateTexture(nil, "ARTWORK")
			row.icon:SetSize(18, 18)
			row.icon:SetPoint("LEFT", 8, 0)
			row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

			row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
			row.name:SetPoint("RIGHT", row.price, "LEFT", -C.COL_GAP, 0)
			row.name:SetJustifyH("LEFT")
			row.name:SetWordWrap(false)

			row:SetScript("OnClick", function(self, btn)
				local d = self.data
				if not d then return end
				if btn == "RightButton" then
					GameTooltip:Hide()
					Sniper.IgnoreItem(d.rowKey)
					return
				end
				if IsModifiedClick and IsModifiedClick() then
					local _, link = C_Item.GetItemInfo(d.itemID)
					if ns.UI and ns.UI.HandleModifiedItemClick then
						ns.UI.HandleModifiedItemClick(link or ("item:" .. d.itemID), d.itemKey)
					end
					return
				end
				openInlineBuy(d)
			end)
			row:SetScript("OnEnter", function(self)
				local d = self.data
				if not (d and d.itemID) then return end
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetItemByID(d.itemID)
				GameTooltip:AddLine(" ")
				if not d.tmogChecked and ns.Transmog and ns.Transmog.Status then
					d.tmogStatus = ns.Transmog.Status(d.itemID, d.itemKey)
					d.tmogChecked = true
				end
				local tmogLine = d.tmogStatus and ns.Transmog and ns.Transmog.TooltipLine
					and ns.Transmog.TooltipLine(d.tmogStatus)
				if tmogLine then GameTooltip:AddLine(tmogLine) end
				GameTooltip:AddDoubleLine(Color("muted", "Buyout:"), exact(d.price))
				if d.market and d.market > 0 then
					local src = d.mktSource and C.SOURCE_NAMES[d.mktSource] or "Market"
					GameTooltip:AddDoubleLine(Color("muted", format("Market (%s):", src)), exact(d.market))
					if d.vsMkt ~= nil then
						GameTooltip:AddDoubleLine(Color("muted", "vs Mkt:"),
							formatVsMkt(d.vsMkt) .. Color("muted", format(" (%d%% of market)", d.pctOfMkt or 0)))
					end
					if d.profit ~= nil then
						local cutPct = math.floor((d.cut or 0) * 100 + 0.5)
						local cutNote = cutPct > 0 and format(" (after %d%% cut)", cutPct) or ""
						local sign = d.profit >= 0 and "+" or "-"
						GameTooltip:AddDoubleLine(Color("muted", "Est. profit" .. cutNote .. ":"),
							Color(ns.AmountColor(d.profit), sign .. exact(math.abs(d.profit))))
					end
				end
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine(Color("simulated", "Click: buy here  ·  Ctrl-click: preview  ·  Right-click: ignore"))
				GameTooltip:Show()
			end)
			row:SetScript("OnLeave", GameTooltip_Hide)
		end

		row.data = data
		local showRates = ns.Prices and ns.Prices.HasSaleRate and ns.Prices.HasSaleRate() or false
		if row.showRates ~= showRates then
			row.showRates = showRates
			row.rate:SetShown(showRates)
			row.profit:ClearAllPoints()
			row.profit:SetPoint("RIGHT", showRates and row.rate or row.avail, "LEFT", -C.COL_GAP, 0)
		end
		if data.unnamed then
			if not resolveDealInfo(data, true) then state.hasUnnamed = true end
		end
		if not data.tmogChecked and ns.Transmog and ns.Transmog.Status then
			data.tmogStatus = ns.Transmog.Status(data.itemID, data.itemKey)
			data.tmogChecked = true
		end
		row.stripe:SetShown(data.stripe == true)
		row.icon:SetTexture(data.icon or ns.SCROLL_ICON)
		row.name:SetText(formatDealName(data))
		row.price:SetText(exact(data.price))
		row.market:SetText(data.market and Color("muted", exact(data.market)) or Color("muted", "-"))
		row.vsMkt:SetText(formatVsMkt(data.vsMkt))
		if data.profit ~= nil then
			local sign = data.profit >= 0 and "+" or "-"
			row.profit:SetText(Color(ns.AmountColor(data.profit), sign .. exact(math.abs(data.profit))))
		else
			row.profit:SetText(Color("muted", "-"))
		end
		if showRates then row.rate:SetText(formatSaleRate(data.saleRate)) end
		row.avail:SetText(BreakUpLargeNumbers(data.available or 0))
	end, listInset, C.INSET_PAD + C.HEADER_HEIGHT, C.INSET_PAD, C.INSET_PAD, C.SCROLLBAR_ROOM)

	local emptyText = root:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	emptyText:SetPoint("CENTER", listInset, "CENTER")
	emptyText:SetWidth(480)

	local statusText = root:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	statusText:SetPoint("BOTTOMLEFT", 10, 8)
	statusText:SetPoint("BOTTOMRIGHT", -160, 8)
	statusText:SetJustifyH("LEFT")

	local sourceText = root:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	sourceText:SetPoint("BOTTOMRIGHT", -10, 8)
	sourceText:SetWidth(145)
	sourceText:SetJustifyH("RIGHT")

	ui.scrollBox, ui.scrollBar = scrollBox, scrollBar
	ui.emptyText, ui.statusText, ui.sourceText = emptyText, statusText, sourceText
end

local function syncInputsFromDB()
	local cfg = currentConfig()
	if ui.vsBox then ui.vsBox:SetText(tostring(cfg.maxVsMarket)) end
	syncProfitBoxes(cfg.minProfitCopper)
	if ui.catDropdown and ui.catDropdown.Update then ui.catDropdown:Update() end
	if ui.filterBtn and ui.filterBtn.ValidateResetState then ui.filterBtn:ValidateResetState() end
end

function Sniper.Attach(parent)
	if not panel then
		panel = CreateFrame("Frame", nil, parent)
		panel:SetAllPoints()
		panel:Hide()
		buildToolbar(panel)
		buildTable(panel)
		panel:SetScript("OnShow", function()
			syncInputsFromDB()
			setTableShown(true)
			drawDeals()
		end)
		panel:SetScript("OnHide", function()
			if state.scanning or state.waitingNext or state.refiltering then stopLoop() end
			if ns.BuyPane and ns.BuyPane.Close and buyPaneOpen() then
				ns.BuyPane.Close(true)
			end
			setTableShown(true)
			GameTooltip:Hide()
		end)
	else
		if panel.SetParent then panel:SetParent(parent) end
		panel:ClearAllPoints()
		panel:SetAllPoints()
	end
	syncInputsFromDB()
	setTableShown(true)
	drawDeals()
	return panel
end

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("ITEM_KEY_ITEM_INFO_RECEIVED")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:SetScript("OnEvent", function(_, event)
	if event == "AUCTION_HOUSE_CLOSED" then
		stopLoop()
		wipe(state.dealsByKey)
		state.dealCount = 0
		wipe(state.deals)
		wipe(state.lastRaw)
		wipe(state.rawMap)
		wipe(state.prevPassDeals)
		wipe(state.metricsCache)
		state.metricsCacheAt = 0
		wipe(state.ignored)
		state.ignoredCount = 0
		state.pass = 0
		state.statusMessage = nil
		state.hasUnnamed = false
		return
	end
	if state.scanning or state.refiltering then return end
	if not (panel and panel:IsShown() and state.hasUnnamed) or state.nameRefreshDue then return end
	state.nameRefreshDue = true
	C_Timer.After(0.35, function()
		state.nameRefreshDue = false
		if state.scanning or state.refiltering or not (panel and panel:IsShown()) then return end
		local stillUnnamed, changed = false, false
		local cfg = currentConfig()
		for rowKey, deal in pairs(state.dealsByKey) do
			if deal.unnamed then
				if resolveDealInfo(deal) then
					changed = true
					if cfg.minQuality > 0 and deal.quality ~= nil and deal.quality < cfg.minQuality then
						setDeal(rowKey, nil)
					end
				else
					stillUnnamed = true
				end
			end
		end
		state.hasUnnamed = stillUnnamed
		if changed then drawDeals() end
	end)
end)

if ns.Transmog and ns.Transmog.Watch then
	ns.Transmog.Watch(function()
		if not (panel and panel:IsShown()) then return end
		local cfg = currentConfig()
		if cfg.transmog and cfg.transmog ~= "all" then
			Sniper.Refilter()
		else
			for _, deal in pairs(state.dealsByKey) do deal.tmogChecked = false end
			drawDeals()
		end
	end)
end
