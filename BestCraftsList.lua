-- Craftonomics: the Best crafts window. A "Best crafts" tab on the profession
-- window (or clicking the minimap button / /craftonomics best) opens a movable,
-- resizable window styled like All recipes: every recipe of the profession
-- shown (or all your characters), most profitable first, with adjustable text
-- size. Draws the rows BestCrafts.lua works out.
local _, ns = ...

local BestCraftsList = {}
ns.BestCraftsList = BestCraftsList

local Color, Money, Item = ns.Color, ns.Format.Money, ns.Format.Item
local format = string.format

local C = {
	DEFAULT_WIDTH = 1040, DEFAULT_HEIGHT = 640,
	MIN_WIDTH = 760, MIN_HEIGHT = 420,
	MAX_WIDTH = 1600, MAX_HEIGHT = 1000,
	SIDE = 12,
	TOP_BAR = 30,
	INSET_TOP = 62,
	INSET_PAD = 8,
	SCROLLBAR_ROOM = 20,
	FOOTER_BAR = 32,
	CELL_GAP = 10,
	ICON_X_BASE = 20,
	ACTIONS_SIZE = 18,
	SEARCH_SIZE = 16,
	SEARCH_GAP = 4,
	SEARCH_ICON = ns.ICONS.SEARCH,
	ACTIONS_REACH_LEFT = 8, ACTIONS_REACH_RIGHT = 4,
	ACTIONS_DOT = 3, ACTIONS_DOT_GAP = 5,
	EMPTY_WIDTH = 460, EMPTY_LIFT = 30,
	TAG_GAP = 4,
	LEDGER_SIZE = 20, LEDGER_RIGHT = 46, LEDGER_TOP = 5, LEDGER_GAP = 6,
	SIDE_TAB_GAP = 2, SIDE_TAB_X = -2, SIDE_TAB_Y = -52,
	SIDE_TAB_ICON_SIZE = 24, SIDE_TAB_RECHECK = 0.5,
	LEDGER_ICON = "Interface\\Icons\\INV_Misc_Book_09",
	SIDE_TAB_ICON = "Interface\\AddOns\\Craftonomics\\Media\\logo",
	RESIZE_UP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up",
	RESIZE_HIGHLIGHT = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight",
	RESIZE_DOWN = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down",
	OPEN_RETRY = 0.1, REOPEN_TRIES = 40,
	FILTER_WIDTH = 86,
	COLUMNS_WIDTH = 96,
	PROFESSION_WIDTH = 180,
	TEXT_SIZE_WIDTH = 114,
	STRATEGY_WIDTH = 136,
	STRATEGY_LABEL = "Strategy:",
	REFRESH_DELAY = 0.2,
	STALE_DAYS = 3, STALE_SCAN_DAYS = 7,
	MIN_FONT = 12, MAX_FONT = 20,
	FONT_SIZES = { 12, 13, 14, 15, 16, 18, 20 },
	TAB_PADDING = 16,
	TAB_KEYS = { "myCrafts", "allRecipes" },
	TAB_LABELS = { "My crafts", "All recipes" },
	PIN_ATLASES = { "Waypoint-MapPin-Tracked", "Waypoint-MapPin-Untracked" },
	FIRST_CRAFT_ATLAS = "professions_icon_firsttimecraft",
	MAX_SORTS = 2,
	LIMITS_WIDTH = 340,
	LIMITS_PAD = 12,
	LIMITS_LINE = 30,
	LIMITS_BOX_X = 118,
	RATE_BOX_WIDTH = 36,
	GOLD_BOX_WIDTH = 56,
	COIN_BOX_WIDTH = 30,
	LIMITS_BACKDROP = {
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	},
}

-- Columns right of the item name, right to left: key, width, header, sort key,
-- needsTSM: true shows it only with TSM, false only without, and allCharacters:
-- the same for the All characters view, needsProcs: only while procs count, and
-- goldWidth: its width when amounts show in whole gold, and foreverWidth: on WoW
-- Forever, whose amounts are two coins at most (4g 12s), leaving the names room.
-- forever: true shows it only on WoW Forever, false only off it.
-- needsRate: when SaleRateSource() exists (TSM or personal sale rate).
-- The demand column is TSM's Sells/day, or without TSM, You sold.
-- Of the columns that can show, you pick which do (Columns button or right-click
-- a header, see addColumnChoices): offByDefault ones start hidden, and fixed ones
-- always show.
local COLUMNS = {
	{ key = "actions", width = C.ACTIONS_SIZE },
	{ key = "sold", width = 64, header = "You sold", sort = "sold", needsTSM = false },
	{ key = "perDay", width = 64, header = "Sells/day", sort = "perDay", needsTSM = true,
		offByDefault = not ns.QUALITY_CRAFTING },
	{ key = "saleRate", width = 64, header = "Sale rate", sort = "saleRate", needsRate = true },
	-- Starts hidden off WoW Forever, where the list has more columns to fit.
	{ key = "trend", width = 56, header = "Trend", sort = "trend", needsTrend = true, offByDefault = ns.QUALITY_CRAFTING },
	{ key = "vsMarket", width = 62, header = "vs Mkt", sort = "vsMarket", needsTrend = true, offByDefault = true },
	{ key = "listed", width = 46, header = "Listed", sort = "listed", offByDefault = not ns.QUALITY_CRAFTING },
	{ key = "expDeposit", width = 84, goldWidth = 58, foreverWidth = 72, header = "Exp. Deposit", sort = "expDeposit",
		needsRate = true, offByDefault = true },
	{ key = "gold", width = 74, header = "Gold/day", sort = "gold", offByDefault = not ns.QUALITY_CRAFTING },
	{ key = "perPoint", width = 96, goldWidth = 56, header = "Per point", sort = "perPoint", forever = false,
		offByDefault = true },
	{ key = "skillup", width = 84, header = "Per skill-up", sort = "skillup", forever = true, allCharacters = false },
	{ key = "chance", width = 56, header = "Chance", sort = "chance", forever = true, allCharacters = false },
	{ key = "market", width = 92, goldWidth = 64, foreverWidth = 72, header = "Market Value", sort = "market",
		needsTrend = true, offByDefault = true },
	{ key = "saleEach", width = 92, goldWidth = 64, foreverWidth = 72, header = "Sale Each", sort = "saleEach",
		offByDefault = true },
	{ key = "cost", width = 112, goldWidth = 70, foreverWidth = 76, header = "Cost", sort = "cost" },
	-- Starts hidden off WoW Forever, like Trend.
	{ key = "returns", width = 56, header = "Return", sort = "returns", offByDefault = ns.QUALITY_CRAFTING },
	{ key = "profitPerSec", width = 92, goldWidth = 66, foreverWidth = 92, header = "Profit/s", sort = "profitPerSec",
		offByDefault = true },
	{ key = "sellMethod", width = 34, header = "Sell", sort = "sellMethod", center = true },
	{ key = "profit", width = 112, goldWidth = 70, foreverWidth = 76, header = "Profit", sort = "profit", fixed = true },
	{ key = "procs", width = 96, goldWidth = 56, header = "Procs", sort = "procs", needsProcs = true },
	{ key = "plain", width = 112, goldWidth = 64, header = "No procs", sort = "plain", needsProcs = true },
	{ key = "station", width = 132, header = "Station", sort = "station", left = true, offByDefault = true },
	{ key = "crafter", width = 108, header = "Crafter", sort = "crafter", allCharacters = true, fixed = true },
}
local HEADER_TIPS = {
	name = "Click to sort by name.",
	crafter = "Which of your characters makes it. A character shows up here after opening Best crafts once.",
	station = "Crafting station or location the recipe requires (such as Cooking Fire, Anvil, Forge, Fermenter, or a profession table). Excludes tools carried in your bags; shows - when craftable anywhere.",
	sellMethod = "Recommended disposal method: Auction House, Vendor, or Disenchant (whichever pays most after fees).",
	profitPerSec = "Craft profit divided by total crafting time in seconds. Under Craft myself or Cheapest way, includes intermediate crafting time; when Disenchant is recommended, uses Disenchant profit and cast time.",
	saleEach = "What one of the crafted item sells for on the auction house, before fees. Useful for recipes that make more than one item per craft.",
	market = "14-day outlier-trimmed market value per item (TSM Market Value, or Auctionator / Craftonomics scan history). Compare against Sale Each to spot temporary spikes.",
	vsMarket = "How far the current lowest auction sits from the 14-day Market Value: high positive numbers (+50%+) warn of temporary market spikes or resets.",
	expDeposit = "Estimated auction house deposits lost across relistings per craft based on the item's sale rate and Expected deposit duration.",
	profit = "What one craft makes after the 5% auction house cut, at the rank and with the materials your crafting "
		.. "strategy picks. A rank is never priced above a better one.\n\nWith Count procs in profits on (Filter menu), "
		.. "it's Expected: what a craft makes on average with procs.",
	gold = "Roughly what this recipe could make in a day: the profit on each item times how many sell per day. For "
		.. "comparing recipes, not a promise: with TSM it counts sales across your whole region, and you'd only get a "
		.. "share of them. Without TSM, it counts your own recent sales. Recipes that lose gold or haven't sold show -.",
	plain = "What one craft makes with no procs at all: the part that doesn't depend on luck.",
	procs = "What multicraft and resourcefulness add to a craft on average. Any one craft can get all of it or none.",
	cost = "What the materials for one craft cost, at the rank and with the materials your crafting strategy picks.",
	returns = "The profit as a share of what the materials cost: +25% means every 100 gold of materials makes 25 "
		.. "gold. A low return leaves little room: a small change in prices turns the craft into a loss. Recipes "
		.. "without a profit or a material cost show -.",
	listed = "How many were up for sale in the last auction scan.",
	perDay = "How many sell per day across your region, on average, from TSM.",
	saleRate = "Of the auctions posted for this item, the share that sells: a high rate means it sells, a "
		.. "low one that most expire. Recipes recommended for Vendor or Disenchant count as 100%. "
		.. (ns.QUALITY_CRAFTING and "With TSM, it counts your whole region; without TSM, it uses your own last 60 days of sold and expired auction mail (excluding cancellations)."
			or "With TSM on WoW Forever, it counts every ruleset of your region together (Normal, PvP...); without TSM, it uses your own last 60 days of sold and expired auction mail (excluding cancellations)."),
	trend = "How far the item's market value" .. (ns.QUALITY_CRAFTING and "" or " on your realm")
		.. " is from its historical price: -20% means it's "
		.. "20% below it, +14% that it's 14% above. Uses TSM when loaded, or Auctionator's or Craftonomics' scan history.",
	sold = format("How many your characters sold on the auction house in the last %d days, from the auction "
		.. "house's mail. Counts sales from when you first opened your mailbox with this version.", ns.Sales.DAYS),
	perPoint = "What each concentration point earns with this recipe: how much more a craft makes when you "
		.. "concentrate to reach the next rank, divided by the concentration that takes. For seeing where your "
		.. "concentration is worth the most. The concentration strategy picks the materials for it. Recipes where "
		.. "concentrating adds nothing show -.",
}
-- WoW Forever has no ranks or procs to explain.
if not ns.QUALITY_CRAFTING then
	HEADER_TIPS.profit = "What one craft makes after the 5% auction house cut."
	HEADER_TIPS.cost = "What the materials for one craft cost, with your crafting strategy."
	HEADER_TIPS.skillup = "What one skill point costs with this recipe at your skill: the materials, minus what the "
		.. "item is worth back (its auction price after the cut, or what a vendor pays if that's more), divided by "
		.. "the chance a craft gives a skill-up.\n\nFree: the recipe makes gold, so its skill points cost nothing. "
		.. "Sorted cheapest first, the free ones first, surest skill-up first.\n\nGrey recipes give no skill-ups and show -."
	HEADER_TIPS.chance = "The chance a craft gives a skill-up at your skill, in the recipe's color. Orange recipes always "
		.. "give one; yellow and green ones less often the closer they get to grey (including Working Overtime from the "
		.. "Legacy Tree when active). Grey recipes give none and show -."
end

---------------------------------------------------------------------------
-- Fonts and responsive window metrics (minimum 12pt everywhere)
---------------------------------------------------------------------------

local function makeFont(name, base)
	local font = CreateFont(name)
	font:CopyFontObject(base)
	return font
end

local rowFont = makeFont("CraftonomicsBestCraftsRowFont", GameFontHighlight)
local headerFont = makeFont("CraftonomicsBestCraftsHeaderFont", GameFontHighlight)

local function fontSize()
	local raw = ns.db and tonumber(ns.db.bestFontSize) or C.MIN_FONT
	return math.max(C.MIN_FONT, math.min(C.MAX_FONT, math.floor(raw + 0.5)))
end

local function metrics()
	local fs = fontSize()
	local scale = fs / C.MIN_FONT
	local iconPx = math.max(14, math.min(24, math.floor(fs * 1.3 + 0.5)))
	return {
		size = fs,
		scale = scale,
		rowHeight = math.max(24, math.floor(fs * 1.9 + 0.5)),
		iconSize = math.max(18, math.min(28, math.floor(fs * 1.6 + 0.5))),
		headerHeight = math.max(22, math.floor(fs * 1.7 + 0.5)),
		iconX = math.max(C.ICON_X_BASE, math.floor(C.ICON_X_BASE * scale + 0.5)),
		inlineIcon = iconPx,
	}
end

local appliedFontSize

local function applyFontObject(fontObj, fs)
	local path, _, flags = GameFontHighlight:GetFont()
	if path then fontObj:SetFont(path, fs, flags or "") end
end

-- What the Profit column shows: with procs counted, the expected profit.
local function shownProfit(row)
	if ns.db.countProcs then return row.expected end
	return row.profit
end

-- The shown profit as a share of what the materials cost, for the Return column.
-- Nil (which sorts last) without a profit or a cost.
local function returnOf(row)
	return ns.Format.ReturnShare(shownProfit(row), row.cost)
end

-- How many of the item sell per day: across your region with TSM, or your own
-- average without it. Nil when neither says.
local function demandOf(row)
	if row.soldPerDay then return row.soldPerDay end
	if row.itemName and not ns.Prices.HasTSM() then
		return row.sold / math.max(ns.Sales.DaysCounted(), 1)
	end
end

-- What the recipe could make in a day, for the Gold/day column. Nil (which sorts
-- last) when there's no profit or no sales number to go on.
local function goldPerDay(row)
	local profit, demand = shownProfit(row), demandOf(row)
	if not (profit and demand) then return end
	local schematic = row.entry.schematic
	local perItem = profit / (((schematic.quantityMin or 1) + (schematic.quantityMax or 1)) / 2)
	if perItem <= 0 or demand <= 0 then return end
	return perItem * demand
end

-- The row's character, by key ("Name-Realm"): a saved one, or this one.
local function crafterKey(row)
	local _, myKey = ns.Ranks.Me()
	return row.entry.character or myKey or ""
end

local function expectedDepositOf(row)
	local info = row.saleInfo
	if info and info.expectedDeposit and info.expectedDeposit > 0 then return info.expectedDeposit end
	if row.cachedExpectedDeposit == nil and row.output and ns.Prices and ns.Prices.ExpectedDepositFee then
		local schem = row.entry and row.entry.schematic
		local made = schem and (((schem.quantityMin or 1) + (schem.quantityMax or 1)) / 2) or 1
		local fee = ns.Prices.ExpectedDepositFee(row.output.link, row.output.itemID, made)
		row.cachedExpectedDeposit = fee ~= nil and fee or false
	end
	return row.cachedExpectedDeposit ~= false and row.cachedExpectedDeposit or nil
end

local function sellMethodOf(row)
	if row.disposal and row.disposal.method then return row.disposal.method end
	if row.saleInfo then
		if row.saleInfo.soldToDisenchant then return "disenchant" end
		return row.saleInfo.soldToVendor and "vendor" or "ah"
	end
	if row.sale then return "ah" end
	return nil
end

local function effectiveSaleRateOf(row)
	local m = sellMethodOf(row)
	if m == "vendor" or m == "disenchant" then return 1 end
	return row.saleRate
end

local function stationOf(row)
	local recipeID = row and row.entry and row.entry.recipeID
	return recipeID and ns.CraftMetrics and ns.CraftMetrics.Station and ns.CraftMetrics.Station(recipeID) or nil
end

-- How each sort key reads a row's value; nil values always go last.
local SORT_VALUES = {
	profit = shownProfit,
	profitPerSec = function(row) return row.profitPerSec end,
	sellMethod = function(row)
		local m = sellMethodOf(row)
		return m and ns.CraftMetrics and ns.CraftMetrics.DisposalRank(m) or nil
	end,
	station = function(row)
		local s = stationOf(row)
		return s and s:lower() or nil
	end,
	saleEach = function(row) return row.saleEach end,
	market = function(row) return row.market end,
	vsMarket = function(row) return row.vsMarket end,
	expDeposit = expectedDepositOf,
	gold = goldPerDay,
	crafter = crafterKey,
	plain = function(row) return row.profit end,
	procs = function(row) return row.profit and row.procs and row.procs.total end,
	cost = function(row) return row.cost end,
	returns = returnOf,
	listed = function(row) return row.listed end,
	sold = function(row) return row.itemName and row.sold or nil end,
	perDay = function(row) return row.soldPerDay end,
	saleRate = effectiveSaleRateOf,
	trend = function(row) return row.trend end,
	-- Free skill points first, the surest of those first (as -chance), then the cheapest.
	skillup = function(row)
		local s = row.skillup
		if not (s and s.cost) then return end
		if s.cost <= 0 then return -s.chance end
		return s.cost
	end,
	chance = function(row) return row.skillup and row.skillup.chance end,
	perPoint = function(row) return row.concentration and row.concentration.extra / row.concentration.points end,
}

local list, listTab, ledgerButton, scrollBox, scrollView, headerBar, status
local professionDropdown, strategyDropdown, textSizeDropdown, charactersButton, columnsButton, emptyText
local myCraftsPane, allRecipesPane
local activeTab = "myCrafts"
local headers = {}
local F = {} -- numeric filter popover state & helpers (keeps top-level locals low)
local refreshQueued = false
local watched, attached = false, false

local signedMoney = ns.Format.SignedMoney
local dailyText = ns.Format.DailyMoney

local function pinMarkup(px)
	for _, atlas in ipairs(C.PIN_ATLASES) do
		if C_Texture.GetAtlasInfo(atlas) then return CreateAtlasMarkup(atlas, px, px) end
	end
	return Color("heading", "pinned")
end

local function firstCraftMarkup(px)
	if C_Texture.GetAtlasInfo(C.FIRST_CRAFT_ATLAS) then return CreateAtlasMarkup(C.FIRST_CRAFT_ATLAS, px, px) end
	return Color("good", "new")
end

local function cooldownMarkup(px)
	return format("|TInterface\\Icons\\INV_Misc_PocketWatch_01:%d|t", px)
end

-- "0.4" below 10 a day, "25" or "1,250" from there.
local function perDayText(perDay)
	if perDay < 10 then return format("%.1f", perDay) end
	return BreakUpLargeNumbers(math.floor(perDay + 0.5))
end

-- "3 h", "25 min".
local function timeText(seconds)
	if seconds >= 3600 then return format("%d h", math.ceil(seconds / 3600)) end
	return format("%d min", math.ceil(seconds / 60))
end

---------------------------------------------------------------------------
-- Which rows, in which order
---------------------------------------------------------------------------

-- Each recipe's material names, lowercase, one per line, for the search: entry ->
-- text. Kept once every name is known: the game loads an item's name the first
-- time it's asked for, and the list is drawn again when one arrives.
local materialNames = setmetatable({}, { __mode = "k" })

local function materialsText(entry)
	local text = materialNames[entry]
	if text then return text end
	local names, complete = {}, true
	local function add(itemID)
		local name = C_Item.GetItemNameByID(itemID)
		if name then
			names[#names + 1] = name:lower()
		else
			complete = false
			C_Item.RequestLoadItemDataByID(itemID)
		end
	end
	for _, slot in ipairs(entry.slots or {}) do
		for _, option in ipairs(slot.options) do add(option.itemID) end
	end
	for _, other in ipairs(entry.others or {}) do
		for _, itemID in ipairs(other.itemIDs) do add(itemID) end
	end
	text = table.concat(names, "\n")
	if complete then materialNames[entry] = text end
	return text
end

-- The search finds item names, the materials recipes use (Copper Bar), and in
-- All characters, characters too.
local function matches(row, search)
	if search == "" or row.sortName:find(search, 1, true) then return true end
	if materialsText(row.entry):find(search, 1, true) then return true end
	if not ns.db.bestAllCharacters then return false end
	local key = crafterKey(row)
	if key:lower():find(search, 1, true) then return true end
	local display = ns.Ranks.CharacterName(key):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	return display:lower():find(search, 1, true) ~= nil
end

-- Whether a column can show, with these addons and in this view.
local function columnAvailable(column)
	if column.forever ~= nil and column.forever == ns.QUALITY_CRAFTING then return false end
	if column.needsRate and not ns.Prices.HasSaleRate() then return false end
	if column.needsTrend and not ns.Prices.HasTrend() then return false end
	if column.needsProcs and not ns.db.countProcs then return false end
	if column.needsTSM ~= nil and column.needsTSM ~= ns.Prices.HasTSM() then return false end
	return column.allCharacters == nil or column.allCharacters == ns.db.bestAllCharacters
end

-- Whether you want a column: your pick, or else whether it shows by default.
local function columnChosen(column)
	if column.fixed or not column.header then return true end
	local choice = ns.db.bestColumns[column.key]
	if choice ~= nil then return choice end
	return not column.offByDefault
end

-- Whether a column shows: it can, and you want it.
local function columnShown(column)
	return columnAvailable(column) and columnChosen(column)
end

-- A saved sort key as the list can sort by it now, or nil when its column is
-- gone or hidden in this view.
local function usableKey(key)
	if key == "sold" or key == "perDay" then key = ns.Prices.HasTSM() and "perDay" or "sold" end
	if key ~= "name" and not SORT_VALUES[key] then return end
	for _, column in ipairs(COLUMNS) do
		if column.sort == key and not columnShown(column) then return end
	end
	return key
end

local function sortKey()
	return usableKey(ns.db.bestSort) or "profit"
end

-- Every column the list sorts by, in order: the one you clicked, then the ones
-- you shift-clicked ({ key, ascending } each). Leaves out the ones that can't
-- sort now.
local function sortChain()
	local chain = { { key = sortKey(), ascending = ns.db.bestSortAscending } }
	local seen = { [chain[1].key] = true }
	for _, more in ipairs(ns.db.bestSortMore) do
		local key = usableKey(more.key)
		if key and not seen[key] and #chain < C.MAX_SORTS then
			seen[key] = true
			chain[#chain + 1] = { key = key, ascending = more.ascending }
		end
	end
	return chain
end

local function isPinned(row) return ns.db.bestPinned[row.entry.recipeID] == true end

-- Pinned rows first. Then sorted by the chosen columns, the first one that tells
-- two rows apart deciding; rows without a value for a column go last on it either
-- way. Ties go by profit, then name.
local function sortRows(rows)
	local function nameOf(row) return row.sortName end
	local chain = sortChain()
	for _, sort in ipairs(chain) do sort.valueOf = SORT_VALUES[sort.key] or nameOf end
	table.sort(rows, function(a, b)
		local aPinned, bPinned = isPinned(a), isPinned(b)
		if aPinned ~= bPinned then return aPinned end
		for _, sort in ipairs(chain) do
			local av, bv = sort.valueOf(a), sort.valueOf(b)
			if (av == nil) ~= (bv == nil) then return av ~= nil end
			if av ~= bv and av ~= nil then
				if sort.ascending then return av < bv end
				return av > bv
			end
		end
		local ap, bp = shownProfit(a), shownProfit(b)
		if (ap == nil) ~= (bp == nil) then return ap ~= nil end
		if ap ~= bp and ap then return ap > bp end
		return nameOf(a) < nameOf(b)
	end)
end

local allRows = {} -- every row before filtering, for the filter menu's counts

-- The rows to show, sorted. Also how many more would show if "Use what I own"
-- didn't leave out the recipes you're short of materials for.
local function visibleRows()
	local search = list.Search:GetText():lower()
	local shown, short = {}, 0
	allRows = ns.BestCrafts.Rows()
	local sellFilter = ns.SellFilter and ns.SellFilter.Normalize(ns.db.bestSellTo) or nil
	if ns.db.bestSellTo and not sellFilter then ns.db.bestSellTo = false end
	local netMin = ns.db.bestMinNet or nil
	local rated = ns.Prices and ns.Prices.HasSaleRate and ns.Prices.HasSaleRate()
	local rateMin = rated and ns.db.bestRateMin or nil
	local rateMax = rated and ns.db.bestRateMax or nil
	for _, row in ipairs(allRows) do
		local profit = shownProfit(row)
		local rateOk = true
		if rateMin or rateMax then
			local rate = effectiveSaleRateOf(row)
			if not rate then
				rateOk = false
			else
				local percent = math.floor(rate * 100 + 0.5)
				if (rateMin and percent < rateMin) or (rateMax and percent > rateMax) then rateOk = false end
			end
		end
		if matches(row, search) and not ns.db.bestHidden[row.group]
			and not (ns.db.bestIgnored[row.entry.recipeID] and not ns.db.bestShowIgnored)
			and not (ns.db.bestProfitableOnly and not ((profit or 0) > 0))
			and (not netMin or (profit ~= nil and math.floor(profit + 0.5) >= netMin))
			and rateOk
			and (not sellFilter or ns.SellFilter.Matches(sellFilter, sellMethodOf(row))) then
			local rowLegacy = ns.IsLegacySkillLine and row.entry and ns.IsLegacySkillLine(row.entry.professionID)
			if ((not rowLegacy and ns.db.craftStrategy == "owned") or ns.db.bestCanCraft) and row.short then
				short = short + 1
			else
				shown[#shown + 1] = row
			end
		end
	end
	sortRows(shown)
	return shown, short
end

local function activeViewInfo()
	return (ns.BestCrafts.View and ns.BestCrafts.View()) or ns.BestCrafts.Current()
end

local function isLegacyView()
	if not ns.QUALITY_CRAFTING then return true end
	if ns.db and ns.db.bestAllCharacters then return false end
	local active = activeViewInfo()
	local skillLine = active and (active.skillLine or active.professionID)
	if skillLine and ns.IsLegacySkillLine then
		return ns.IsLegacySkillLine(skillLine)
	end
	return ns.IsLegacyProfessionShown and ns.IsLegacyProfessionShown() or false
end

local function pickDefaultProfession()
	local profs = ns.BestCrafts.Professions and ns.BestCrafts.Professions() or {}
	if #profs == 0 then return end
	local last = CraftonomicsCharDB and CraftonomicsCharDB.lastProfession
	if last then
		for _, prof in ipairs(profs) do
			if prof.skillLine == last then return prof end
		end
	end
	for _, prof in ipairs(profs) do
		if prof.hasScan then return prof end
	end
	return profs[1]
end

-- What an empty list says, or nil while it has rows, none to filter, or prices
-- are still being worked out. `short`: see visibleRows.
local function emptyNote(count, short)
	if count > 0 or ns.BestCrafts.Progress() then return end
	local activeView = activeViewInfo()
	if #allRows == 0 then
		if ns.db.bestAllCharacters then
			return "No scanned professions yet.\n\nOpen a profession window once so Craftonomics can scan your recipes."
		end
		if activeView and activeView.name and activeView.hasScan == false then
			return format("No saved recipes for %s yet.\n\nOpen %s once so Craftonomics can scan your recipes and skill.",
				activeView.name, activeView.name)
		end
		return "No scanned recipes to show yet.\n\nOpen a profession window once so Craftonomics can scan your recipes."
	end
	if short > 0 then
		if ns.db.bestCanCraft and (isLegacyView() or ns.db.craftStrategy ~= "owned") then
			return "Nothing you can craft with what you own.\n\nTurn off Can craft now in the Filter menu to see the rest."
		end
		return format("Nothing you can craft with what you own.\n\nThe %s strategy only lists recipes you have every "
			.. "material for. Pick another strategy below to see the rest.", ns.Strategy(false)[3])
	end
	return "No recipes match the search and the filter."
end

---------------------------------------------------------------------------
-- The row tooltip
---------------------------------------------------------------------------

local function addLine(tip, text) tip:AddLine(text, 1, 1, 1, true) end
local function addPair(tip, left, right) tip:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1) end

local function rankIcon(row, rank)
	return ns.Blizzard.ItemQualityMarkup(row.entry.recipeID, rank) or ("rank " .. rank)
end

-- "Skill data from 3 days ago", for the tooltip of a recipe from a saved scan.
local function scanAgeText(entry)
	local days = math.floor((time() - entry.scanned) / 86400)
	return Color(days >= C.STALE_SCAN_DAYS and "warning" or "muted", "Skill data from " .. ns.Prices.AgeText(days))
end

local function rowTooltip(tip, row)
	local entry = row.entry
	local activeView = (ns.BestCrafts.View and ns.BestCrafts.View()) or ns.BestCrafts.Current()
	local shownItem = false
	if row.output then
		if row.output.link and tip.SetHyperlink and pcall(tip.SetHyperlink, tip, row.output.link) then
			shownItem = true
		elseif row.output.itemID and tip.SetItemByID and pcall(tip.SetItemByID, tip, row.output.itemID) then
			shownItem = true
		end
	end
	if shownItem then
		tip:AddLine(" ")
		tip:AddLine("Craftonomics", 1, 0.82, 0)
	else
		tip:SetText(entry.name or "?")
	end
	if ns.db.bestAllCharacters then
		addPair(tip, "Crafter", ns.Ranks.CharacterName(crafterKey(row)))
		if entry.scanned then addLine(tip, scanAgeText(entry)) end
	else
		if activeView and activeView.allMine and ns.BestCrafts.ProfessionName then
			local profName = ns.BestCrafts.ProfessionName(entry.professionID)
			if profName then addPair(tip, "Profession", profName) end
		end
		if entry.scanned and ((activeView and activeView.allMine) or not (activeView and activeView.live)) then
			addLine(tip, scanAgeText(entry))
		end
	end
	local schematic = entry.schematic
	local qtyMin, qtyMax = schematic.quantityMin or 1, schematic.quantityMax or 1
	if row.output and (not shownItem or qtyMin ~= 1 or qtyMax ~= 1) then
		local countText = qtyMin == qtyMax and (qtyMin .. "x") or (qtyMin .. "-" .. qtyMax .. "x")
		addLine(tip, shownItem and ("Makes " .. countText) or format("Makes %s %s", countText, row.output.link))
	end

	if row.profit then
		local info = row.saleInfo
		if info and info.soldToDisenchant then
			addPair(tip, "Sells for " .. Color("muted", "(disenchant)"), Money(row.sale))
			if info.ahNet then
				addPair(tip, Color("muted", "  AH after fees"), Color("muted", Money(info.ahNet)))
			end
			if info.vendorProceeds then
				addPair(tip, Color("muted", "  Vendor"), Color("muted", Money(info.vendorProceeds)))
			end
		elseif info and info.soldToVendor then
			addPair(tip, "Sells for " .. Color("muted", "(vendor)"), Money(row.sale))
			if info.bop then
				addLine(tip, Color("muted", "  Bind on Pickup (not auctionable)"))
			elseif info.ahNet then
				addPair(tip, Color("muted", "  AH after fees"), Color("muted", Money(info.ahNet)))
			end
		else
			local sellText
			if info and info.ahCut > 0 and info.expectedDeposit > 0 then
				sellText = format("Sells for (after %d%% AH cut + deposit)", ns.AH_CUT * 100)
			elseif info and info.expectedDeposit > 0 then
				sellText = "Sells for (after deposit)"
			elseif ns.db.ahCut then
				sellText = format("Sells for (after %d%% AH cut)", ns.AH_CUT * 100)
			else
				sellText = "Sells for"
			end
			addPair(tip, sellText, Money(row.sale))
			if info and info.expectedDeposit > 0 then
				local durText = ns.AUCTION_DURATIONS[info.duration] or ""
				addPair(tip, Color("muted", format("  Expected deposit (%s)", durText)),
					Color("muted", Money(-info.expectedDeposit)))
			end
		end
		if row.cappedBy then
			tip:AddLine(ns.Model.CappedNote(entry.recipeID, row.cappedBy, row.listedPrice), 0.53, 0.53, 0.53, true)
		end
	elseif row.quality and entry.maxRank > 1 then
		addPair(tip, "Sells for", Color("warning", "no price at " .. rankIcon(row, row.quality)))
	elseif row.output then
		addPair(tip, "Sells for", Color("warning", "no auction price"))
	else
		addPair(tip, "Sells for", Color("muted", "nothing to sell"))
	end

	tip:AddLine(" ")
	tip:AddLine("Materials", 1, 0.82, 0)
	for _, material in ipairs(ns.BestCrafts.Materials(row)) do
		local bound = not material.price and ns.Prices and ns.Prices.IsBoundMaterial
			and ns.Prices.IsBoundMaterial(material.itemID)
		addPair(tip, Item(material.itemID, material.qty),
			material.price and Money(material.price * material.qty)
			or (bound and Color("muted", "BoP") or Color("warning", "no price")))
	end
	addPair(tip, "Materials cost", Money(-row.cost))
	if row.profit then
		addPair(tip, row.profit >= 0 and "Profit" or "Loss", signedMoney(row.profit))
	end
	local procs = row.procs
	if row.expected and procs.total > 0 then
		addPair(tip, "Expected with procs", signedMoney(row.expected))
		if procs.chances.multicraft > 0 then
			tip:AddDoubleLine(format("  Multicraft %.0f%% x %.2f extra per item", procs.chances.multicraft * 100,
				procs.extraPerItem), signedMoney(procs.multicraft), 0.53, 0.53, 0.53, 0.53, 0.53, 0.53)
		end
		if procs.chances.resourcefulness > 0 then
			tip:AddDoubleLine(format("  Resourcefulness %.0f%% x %.0f%% saved", procs.chances.resourcefulness * 100,
				procs.savedShare * 100), signedMoney(procs.resourcefulness), 0.53, 0.53, 0.53, 0.53, 0.53, 0.53)
		end
	end
	local share = returnOf(row)
	if share then addPair(tip, "Return", ns.Format.Return(share)) end
	local disp = row.disposal
	if disp and ns.CraftMetrics then
		local icon = ns.CraftMetrics.DisposalIcon(disp.method, 14) or ""
		addPair(tip, "Recommended", (icon ~= "" and (icon .. " ") or "") .. (disp.label or ""))
		if disp.deValue and disp.method == "disenchant" then
			local deProfit = disp.deValue - (row.cost or 0)
			addPair(tip, Color("muted", "  Disenchant value"), Money(disp.deValue) .. " "
				.. Color("muted", "(") .. signedMoney(deProfit) .. Color("muted", ")"))
		end
	end
	if row.craftTime and ns.CraftMetrics then
		local ct = row.craftTime
		local parts = { ns.CraftMetrics.FormatSeconds(ct.craft) .. " craft" }
		if (ct.intermediates or 0) > 0 then
			parts[#parts + 1] = ns.CraftMetrics.FormatSeconds(ct.intermediates) .. " mats"
		end
		if (ct.disenchant or 0) > 0 then
			parts[#parts + 1] = ns.CraftMetrics.FormatSeconds(ct.disenchant) .. " DE"
		end
		local totalSecs = row.effectiveTime or ct.total
		local timeStr = ns.CraftMetrics.FormatSeconds(totalSecs)
		if #parts > 1 then timeStr = timeStr .. " " .. Color("muted", "(" .. table.concat(parts, " + ") .. ")") end
		addPair(tip, "Craft time", timeStr)
		if row.profitPerSec then
			addPair(tip, "Profit/sec", Color(ns.AmountColor(row.profitPerSec), ns.CraftMetrics.FormatPerSec(row.profitPerSec))
				.. " " .. Color("muted", "(" .. ns.CraftMetrics.FormatPerHour(row.profitPerSec) .. ")"))
		end
	end
	local station = stationOf(row)
	if station then
		local text = ns.CraftMetrics and ns.CraftMetrics.StationText(station, 14) or station
		addPair(tip, "Station", text)
	end
	if row.unpriced > 0 then
		tip:AddLine(format("%d material(s) have no price, so profit is too high", row.unpriced), 1, 0.4, 0.4, true)
	end

	if row.concentration then
		local c = row.concentration
		tip:AddLine(" ")
		addLine(tip, format("With concentration: %s %s for %d concentration (%s per point)", rankIcon(row, c.quality),
			signedMoney(c.extra), c.points, Money(c.extra / c.points)))
	end

	-- Each rank's price and how many are listed, so a rank nobody buys shows.
	if entry.maxRank > 1 then
		tip:AddLine(" ")
		tip:AddLine("Ranks", 1, 0.82, 0)
		for _, rank in ipairs(ns.BestCrafts.Ranks(row)) do
			local price = rank.sale and Money(rank.sale) or Color("muted", "no price")
			local listed = rank.listed and format("%s listed", BreakUpLargeNumbers(rank.listed)) or ""
			addPair(tip, rankIcon(row, rank.rank) .. "  " .. price, listed)
		end
	end

	if row.skillup or row.firstCraft or row.cooldown then
		tip:AddLine(" ")
		if row.skillup then
			local s = row.skillup
			addPair(tip, "Per skill-up (" .. ns.Skillups.ChanceText(s.chance, s.color) .. ")", ns.Skillups.CostText(s.cost))
			if s.color ~= "grey" and s.color ~= "orange" and ns.Skillups.LegacyBonus then
				local bonus, rank = ns.Skillups.LegacyBonus()
				if bonus > 0 then
					addLine(tip, Color("muted", format("Includes Working Overtime (Rank %d/5, +%d%%)",
						rank, math.floor(bonus * 100 + 0.5))))
				end
			end
		end
		if row.firstCraft then addLine(tip, firstCraftMarkup(16) .. " First craft: gives profession knowledge") end
		if row.cooldown then addLine(tip, cooldownMarkup(14) .. " On cooldown: ready in " .. timeText(row.cooldown)) end
	end

	tip:AddLine(" ")
	tip:AddLine(Color("simulated", ns.BestCrafts.IsMine(entry) and "Click: show the recipe"
		or "Log in to this character to craft it"))
	tip:AddLine(Color("simulated", "Right-click: shop, pin or ignore"))
end

---------------------------------------------------------------------------
-- Rows and column layout
---------------------------------------------------------------------------

local function ahOpen()
	return ns.AuctionSearch ~= nil and ns.AuctionSearch.IsOpen ~= nil and ns.AuctionSearch.IsOpen() == true
end

local function refreshRowEntries(row)
	local list, entry = {}, row and row.entry
	if not entry then return list end
	for _, out in ipairs(entry.outputs or {}) do
		if out.itemID then list[#list + 1] = { itemID = out.itemID, qty = 1, isOutput = true } end
	end
	if row.output and row.output.itemID then
		list[#list + 1] = { itemID = row.output.itemID, qty = 1, isOutput = true }
	end
	for _, slot in ipairs(entry.slots or {}) do
		local qty = math.max(slot.quantity or 1, 1)
		for _, option in ipairs(slot.options or {}) do
			if option.itemID then list[#list + 1] = { itemID = option.itemID, qty = qty } end
		end
	end
	for _, other in ipairs(entry.others or {}) do
		local qty = math.max(other.quantity or 1, 1)
		for _, itemID in ipairs(other.itemIDs or {}) do
			list[#list + 1] = { itemID = itemID, qty = qty }
		end
	end
	return list
end

local function refreshRowPrices(row)
	if not (row and ns.Shopping and ns.Shopping.SearchRecipe) then return end
	local label = row.itemName or (row.entry and row.entry.name) or "recipe"
	local ok, modeOrProblem = ns.Shopping.SearchRecipe(refreshRowEntries(row), label, function(cur, done)
		if not (status and list and list:IsShown() and activeTab == "myCrafts") then return end
		if done then
			status:SetText(Color("good", format("Refreshed AH prices for %s (%d/%d found).", cur.label, cur.updated, cur.total)))
		else
			status:SetText(Color("heading", format("Refreshing AH prices for %s... (%d/%d)", cur.label, cur.done, cur.total)))
		end
	end)
	if ok and modeOrProblem == "auctionator" and status and list and list:IsShown() and activeTab == "myCrafts" then
		status:SetText(Color("heading", format("Searching AH for %s + materials in Auctionator...", label)))
	elseif not ok and modeOrProblem and status and list and list:IsShown() and activeTab == "myCrafts" then
		status:SetText(Color("warning", modeOrProblem))
	end
end

-- Where each column sits in a row `width` wide: key -> { x, width }. Numeric
-- columns scale with the chosen text size, and proportionally squeeze if many
-- columns are enabled on a narrow window so nothing ever overlaps the item name.
local function columnLayout(width)
	local m = metrics()
	local effectiveWidth = (width and width > 0) and width or (list and list.GetWidth and list:GetWidth() > 0 and (list:GetWidth() - 40)) or C.DEFAULT_WIDTH
	local avail = effectiveWidth - 4
	local nameX = m.iconX + m.iconSize + 6
	local minName = math.floor(120 * m.scale + 0.5)
	local actionsWidth = ahOpen() and (C.ACTIONS_SIZE + C.SEARCH_SIZE + C.SEARCH_GAP) or C.ACTIONS_SIZE
	local shown, widths, totalCols = {}, {}, 0
	for _, column in ipairs(COLUMNS) do
		if columnShown(column) then
			local base = (not ns.QUALITY_CRAFTING and column.foreverWidth)
				or (ns.db.precision == "gold" and column.goldWidth) or column.width
			local w = column.key == "actions" and actionsWidth or math.floor(base * m.scale + 0.5)
			shown[#shown + 1] = column
			widths[#shown] = w
			totalCols = totalCols + w
		end
	end
	local gaps = #shown * C.CELL_GAP
	local maxCols = math.max(80, avail - nameX - minName - gaps)
	if totalCols > maxCols and totalCols > 0 then
		local shrink = maxCols / totalCols
		for i, column in ipairs(shown) do
			if column.key ~= "actions" then
				widths[i] = math.max(24, math.floor(widths[i] * shrink))
			end
		end
	end
	local layout, right = {}, avail
	for i, column in ipairs(shown) do
		local w = widths[i]
		layout[column.key] = { x = right - w, width = w }
		right = right - w - C.CELL_GAP
	end
	layout.name = { x = nameX, width = math.max(60, right - nameX) }
	return layout
end

local function actionsTooltip(self)
	local model = ns.BestCrafts.ShoppingModel(self.row)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if #model.missing > 0 then
		GameTooltip:SetText("Missing for 1 craft")
		for _, material in ipairs(model.missing) do ns.Shopping.AddMissingLine(GameTooltip, material.itemID, material.qty) end
	else
		GameTooltip:SetText("Nothing missing for 1 craft")
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(Color("simulated", "Click: shop, pin or ignore"))
	GameTooltip:Show()
end

local function cellText(button, key, justify)
	local text = button:CreateFontString(nil, "OVERLAY")
	text:SetFontObject(rowFont)
	text:SetJustifyH(justify or "RIGHT")
	text:SetWordWrap(false)
	button.cells[key] = text
	return text
end

-- Ignoring a recipe hides it from the list, for when its price makes no sense.
-- Pinning keeps it at the top. Both are kept for every character, by recipe.
local function setIgnored(row, ignored)
	local recipeID = row.entry.recipeID
	ns.db.bestIgnored[recipeID] = ignored or nil
	if ignored then ns.db.bestPinned[recipeID] = nil end
	BestCraftsList.Render()
end

local function setPinned(row, pinned)
	ns.db.bestPinned[row.entry.recipeID] = pinned or nil
	BestCraftsList.Render()
end

-- The row's menu, from its button or a right-click on the row.
local function openActions(owner, row)
	GameTooltip:Hide()
	MenuUtil.CreateContextMenu(owner, function(_, root)
		root:CreateTitle(row.itemName or row.entry.name or "?")
		if ns.Shopping and ns.Shopping.SearchRecipe then
			local refreshBtn = root:CreateButton("Search AH (item + materials)", function() refreshRowPrices(row) end)
			refreshBtn:SetEnabled(ahOpen())
			root:CreateDivider()
		end
		if ns.CraftQueue and ns.CraftQueue.Enabled() and ns.BestCrafts.IsMine(row.entry) then
			root:CreateButton("Queue 1 craft", function() ns.CraftQueue.AddFromBestRow(row, 1) end)
			ns.CraftQueue.AddQueueCounts(root:CreateButton("Queue more crafts"), ns.CraftQueue.BestRowInfo(row))
			root:CreateDivider()
		end
		if ns.Shopping.ListTarget() then
			local model = ns.BestCrafts.ShoppingModel(row)
			root:CreateButton("Shop for 1 craft", function() ns.Shopping.Click(model, owner) end)
				:SetEnabled(#model.missing > 0)
			ns.Shopping.AddCraftCounts(root:CreateButton("Shop for more crafts"), model)
			root:CreateDivider()
		end
		local pinned, ignored = isPinned(row), ns.db.bestIgnored[row.entry.recipeID]
		root:CreateButton(pinned and "Unpin" or "Pin to top", function() setPinned(row, not pinned) end)
		root:CreateButton(ignored and "Stop ignoring" or "Ignore", function() setIgnored(row, not ignored) end)
	end)
end

local function createRow(button)
	button.cells = {}
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	local stripe = button:CreateTexture(nil, "BACKGROUND")
	stripe:SetAllPoints()
	stripe:SetColorTexture(1, 1, 1, 0.035)
	button.stripe = stripe
	local highlight = button:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	highlight:SetColorTexture(1, 1, 1, 0.08)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.pin = button:CreateFontString(nil, "OVERLAY")
	button.pin:SetFontObject(rowFont)
	button.pin:SetPoint("LEFT", 2, 0)
	cellText(button, "name", "LEFT")
	-- The rank and other icons, right after the name, so a long name that's cut
	-- short never hides them.
	button.tags = button:CreateFontString(nil, "OVERLAY")
	button.tags:SetFontObject(rowFont)
	button.tags:SetWordWrap(false)
	for _, column in ipairs(COLUMNS) do
		if column.header then cellText(button, column.key, column.left and "LEFT" or (column.center and "CENTER" or "RIGHT")) end
	end

	-- One-click live AH price refresh button (only visible while the AH is open).
	local ahSearch = CreateFrame("Button", nil, button)
	ahSearch:SetSize(C.SEARCH_SIZE, C.SEARCH_SIZE)
	local searchIcon = ahSearch:CreateTexture(nil, "ARTWORK")
	searchIcon:SetAllPoints()
	searchIcon:SetTexture(C.SEARCH_ICON)
	searchIcon:SetVertexColor(0.9, 0.82, 0.45)
	ahSearch:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	ahSearch:RegisterForClicks("LeftButtonUp")
	ahSearch:SetScript("OnClick", function(self) refreshRowPrices(self.row) end)
	ahSearch:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Search AH")
		GameTooltip:AddLine("Creates a temporary shopping list with this item and its materials on the auction house, refreshing live prices for this craft.",
			1, 1, 1, true)
		GameTooltip:Show()
	end)
	ahSearch:SetScript("OnLeave", GameTooltip_Hide)
	ahSearch:Hide()
	button.ahSearch = ahSearch

	-- Three dots, the usual sign for "more actions", drawn so they stay sharp.
	local actions = CreateFrame("Button", nil, button)
	actions:SetSize(C.ACTIONS_SIZE, C.ACTIONS_SIZE)
	for dot = -1, 1 do
		local texture = actions:CreateTexture(nil, "ARTWORK")
		texture:SetSize(C.ACTIONS_DOT, C.ACTIONS_DOT)
		texture:SetPoint("CENTER", 0, dot * C.ACTIONS_DOT_GAP)
		texture:SetColorTexture(1, 0.82, 0)
	end
	actions:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	actions:RegisterForClicks("LeftButtonUp")
	actions:SetScript("OnClick", function(self) openActions(self, self.row) end)
	actions:SetScript("OnEnter", actionsTooltip)
	actions:SetScript("OnLeave", GameTooltip_Hide)
	button.actions = actions

	button:SetScript("OnClick", function(self, mouseButton)
		if mouseButton == "RightButton" then
			openActions(self, self.row)
			return
		end
		if not ns.BestCrafts.IsMine(self.row.entry) then
			ns.Shopping.Say(format("Log in to %s to craft this.", ns.Ranks.CharacterName(crafterKey(self.row))))
			return
		end
		ns.Blizzard.OpenRecipe(self.row.entry.recipeID, self.row.entry.professionID)
	end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		rowTooltip(GameTooltip, self.row)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
end

local function drawRow(button, row)
	if not button.cells then createRow(button) end
	local m = metrics()
	button.row = row
	button.actions.row = row
	button.ahSearch.row = row
	button.stripe:SetShown(row.stripe == true)
	button.icon:SetSize(m.iconSize, m.iconSize)
	button.icon:ClearAllPoints()
	button.icon:SetPoint("LEFT", m.iconX, 0)
	local reachY = math.max(0, (m.rowHeight - C.ACTIONS_SIZE) / 2)
	button.actions:SetHitRectInsets(-C.ACTIONS_REACH_LEFT, -C.ACTIONS_REACH_RIGHT, -reachY, -reachY)

	local layout = columnLayout(scrollBox:GetWidth())
	for key, text in pairs(button.cells) do
		local place = layout[key]
		text:SetShown(place ~= nil)
		if place then
			text:ClearAllPoints()
			text:SetPoint("LEFT", button, "LEFT", place.x, 0)
			text:SetWidth(place.width)
		end
	end
	local showSearch = ahOpen()
	button.ahSearch:SetShown(showSearch)
	button.actions:ClearAllPoints()
	if showSearch then
		button.ahSearch:ClearAllPoints()
		button.ahSearch:SetPoint("LEFT", button, "LEFT", layout.actions.x, 0)
		button.actions:SetPoint("LEFT", button.ahSearch, "RIGHT", C.SEARCH_GAP, 0)
	else
		button.actions:SetPoint("LEFT", button, "LEFT", layout.actions.x, 0)
	end

	local entry = row.entry
	-- A recipe that makes no item (an enchant on WoW Forever) gets a scroll.
	button.icon:SetTexture(row.output and C_Item.GetItemIconByID(row.output.itemID) or ns.SCROLL_ICON)
	local name = row.itemName or entry.name or "?"
	local tags = {}
	if row.quality and entry.maxRank > 1 then tags[#tags + 1] = rankIcon(row, row.quality) end
	if row.firstCraft then tags[#tags + 1] = firstCraftMarkup(m.inlineIcon) end
	if row.cooldown then tags[#tags + 1] = cooldownMarkup(m.inlineIcon) end
	local ignored = ns.db.bestIgnored[entry.recipeID]
	if ignored then tags[#tags + 1] = Color("muted", "ignored") end
	local tagText = table.concat(tags, " ")
	button.tags:SetText(tagText)
	local nameCell = button.cells.name
	-- In its rarity's color; grey when ignored or without a price. An enchant that
	-- makes no item has no price to miss: it stays white.
	button.pin:SetText(isPinned(row) and pinMarkup(m.inlineIcon) or "")
	nameCell:SetText(((row.profit or not row.output) and not ignored)
		and ns.Format.RarityColored(row.output and row.output.itemID, name)
		or Color("muted", name))
	-- The name takes what the icons leave, and is cut short with "..." past that.
	local tagWidth = tagText ~= "" and (button.tags:GetUnboundedStringWidth() + C.TAG_GAP) or 0
	nameCell:SetWidth(math.max(1, math.min(nameCell:GetUnboundedStringWidth() + 2, layout.name.width - tagWidth)))
	button.tags:ClearAllPoints()
	button.tags:SetPoint("LEFT", nameCell, "RIGHT", C.TAG_GAP, 0)

	local profit = shownProfit(row)
	if profit then
		button.cells.profit:SetText(signedMoney(profit))
	else
		button.cells.profit:SetText(Color("muted", row.output and "No price" or "-"))
	end
	local method = sellMethodOf(row)
	local methodIcon = method and ns.CraftMetrics and ns.CraftMetrics.DisposalIcon(method, m.inlineIcon)
	button.cells.sellMethod:SetText(methodIcon or Color("muted", "-"))
	if row.profitPerSec and ns.CraftMetrics then
		button.cells.profitPerSec:SetText(Color(ns.AmountColor(row.profitPerSec),
			ns.CraftMetrics.FormatPerSec(row.profitPerSec, ns.QUALITY_CRAFTING)))
	else
		button.cells.profitPerSec:SetText(Color("muted", "-"))
	end
	button.cells.saleEach:SetText(row.saleEach and Money(row.saleEach) or Color("muted", "-"))
	button.cells.market:SetText(row.market and Money(row.market) or Color("muted", "-"))
	local expDep = expectedDepositOf(row)
	button.cells.expDeposit:SetText(expDep and Money(expDep) or Color("muted", "-"))
	button.cells.plain:SetText(row.profit and signedMoney(row.profit) or Color("muted", "-"))
	local procs = row.profit and row.procs and row.procs.total
	button.cells.procs:SetText(procs and signedMoney(procs) or Color("muted", "-"))
	button.cells.cost:SetText((row.cost or 0) > 0 and Color("loss", Money(-row.cost)) or Color("muted", "-"))
	local share = returnOf(row)
	button.cells.returns:SetText(share and ns.Format.Return(share) or Color("muted", "-"))
	local daily = goldPerDay(row)
	button.cells.gold:SetText(daily and dailyText(daily) or Color("muted", "-"))
	-- A cost is gold spent, so it shows like Cost; a gain like Profit.
	button.cells.skillup:SetText(ns.Skillups.CostText(row.skillup and row.skillup.cost))
	button.cells.chance:SetText(ns.Skillups.ChancePercent(row.skillup and row.skillup.chance, row.skillup and row.skillup.color))
	local perPoint = SORT_VALUES.perPoint(row)
	button.cells.perPoint:SetText(perPoint and signedMoney(perPoint) or Color("muted", "-"))
	button.cells.crafter:SetText(ns.Ranks.CharacterName(crafterKey(row)))
	local station = stationOf(row)
	button.cells.station:SetText(station and (ns.CraftMetrics and ns.CraftMetrics.StationText(station, m.inlineIcon) or station) or Color("muted", "-"))
	local listed = row.listed and BreakUpLargeNumbers(row.listed) or "-"
	button.cells.listed:SetText((row.listed and (row.listedAge or 0) < C.STALE_DAYS) and listed or Color("muted", listed))
	button.cells.perDay:SetText(row.soldPerDay and perDayText(row.soldPerDay) or Color("muted", "-"))
	local effRate = effectiveSaleRateOf(row)
	button.cells.saleRate:SetText(effRate and ns.Format.SaleRate(effRate) or Color("muted", "-"))
	button.cells.trend:SetText(row.trend and ns.Format.Trend(row.trend) or Color("muted", "-"))
	button.cells.vsMarket:SetText(row.vsMarket and ns.Format.VsMarket(row.vsMarket) or Color("muted", "-"))
	button.cells.sold:SetText(not row.itemName and Color("muted", "-")
		or row.sold > 0 and tostring(row.sold) or Color("muted", "0"))
end

---------------------------------------------------------------------------
-- Headers, footer and drawing
---------------------------------------------------------------------------

-- One column header at `place` ({ x, width }), with an arrow beside the label
-- while it sorts: down for most first, up for least first. `sort` is its entry in
-- the sort chain. The first column there turns gold (`first`) and the second
-- light blue.
local function drawHeader(key, header, place, sort, first, headerHeight)
	header:ClearAllPoints()
	header:SetPoint("BOTTOMLEFT", scrollBox, "TOPLEFT", place.x, 0)
	header:SetSize(place.width, headerHeight)
	local label = key == "profit" and ns.db.countProcs and "Expected" or header.label
	header.text:SetText(sort and Color(first and "heading" or "secondSort", label) or label)
	local arrow = header.arrow
	arrow:SetShown(sort ~= nil)
	if not sort then return end
	ns.UI.PositionSortArrow(arrow, sort.ascending, header, header.text:GetStringWidth(), key == "name" or header.left)
end

local function updateHeaders()
	if not scrollBox then return end
	local m = metrics()
	local layout = columnLayout(scrollBox:GetWidth())
	local chain = sortChain()
	local orderOf = {}
	for order, sort in ipairs(chain) do orderOf[sort.key] = order end
	for key, header in pairs(headers) do
		local place = layout[key]
		header:SetShown(place ~= nil)
		if place then drawHeader(key, header, place, chain[orderOf[key]], orderOf[key] == 1, m.headerHeight) end
	end
end

local function applyFontIfChanged()
	local m = metrics()
	if appliedFontSize == m.size then return end
	appliedFontSize = m.size
	applyFontObject(rowFont, m.size)
	applyFontObject(headerFont, m.size)
	if headerBar then headerBar:SetHeight(m.headerHeight) end
	if scrollBox then
		scrollBox:ClearAllPoints()
		scrollBox:SetPoint("TOPLEFT", list.Inset, "TOPLEFT", C.INSET_PAD, -(C.INSET_PAD + m.headerHeight))
		scrollBox:SetPoint("BOTTOMRIGHT", list.Inset, "BOTTOMRIGHT", -C.SCROLLBAR_ROOM, C.INSET_PAD)
	end
	if scrollView and scrollView.SetElementExtent then scrollView:SetElementExtent(m.rowHeight) end
	if textSizeDropdown and textSizeDropdown.GenerateMenu then textSizeDropdown:GenerateMenu() end
	if ns.AllRecipesWindow and ns.AllRecipesWindow.OnHostFontChanged then
		ns.AllRecipesWindow.OnHostFontChanged(m)
	end
end

function BestCraftsList.ApplyFont()
	appliedFontSize = nil
	applyFontIfChanged()
	if scrollBox and scrollBox.FullUpdate and ScrollBoxConstants then
		pcall(scrollBox.FullUpdate, scrollBox, ScrollBoxConstants.UpdateImmediately)
	end
	if activeTab == "allRecipes" then
		if ns.AllRecipesWindow and ns.AllRecipesWindow.Render then ns.AllRecipesWindow.Render() end
	else
		BestCraftsList.Render()
	end
end

local function statusText(count, total)
	local ref = ns.PriceScan and ns.PriceScan.Refreshing and ns.PriceScan.Refreshing()
	if ref then
		return Color("heading", format("Refreshing AH prices for %s... (%d/%d)", ref.label, ref.done, ref.total))
	end
	local done, scanTotal = ns.BestCrafts.Progress()
	if done then return format("Pricing %d of %d recipes...", done, scanTotal) end
	local active = activeViewInfo()
	if total == 0 and not (active and active.hasScan ~= false) and not ns.db.bestAllCharacters then return "" end
	local text = count == total and format("%d recipes", total) or format("%d of %d recipes", count, total)
	return Color("muted", text .. " · Prices: " .. ns.Prices.SourceLabel()) .. ns.Reminder.FooterText()
end

function BestCraftsList.Render()
	refreshQueued = false
	if not (list and list:IsShown()) then return end
	applyFontIfChanged()
	if activeTab ~= "myCrafts" then
		if textSizeDropdown then textSizeDropdown:GenerateMenu() end
		return
	end
	local active = activeViewInfo()
	local shown = ns.db.bestAllCharacters and "All characters" or (active and active.name)
	list:SetTitle("Best crafts" .. (shown and ("  " .. Color("muted", shown)) or ""))
	if ns.db.bestAllCharacters then
		charactersButton:SetText(Color("good", "All characters"))
		charactersButton:LockHighlight()
	else
		charactersButton:SetText("All characters")
		charactersButton:UnlockHighlight()
	end
	local rows, short = visibleRows()
	for index, row in ipairs(rows) do row.stripe = index % 2 == 0 end
	scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	status:SetText(statusText(#rows, #allRows))
	local note = emptyNote(#rows, short)
	emptyText:SetText(note or "")
	emptyText:SetShown(note ~= nil)
	-- The profession, strategy, and text size can change outside the dropdowns too.
	if professionDropdown and professionDropdown.GenerateMenu then professionDropdown:GenerateMenu() end
	if strategyDropdown then strategyDropdown:GenerateMenu() end
	if textSizeDropdown then textSizeDropdown:GenerateMenu() end
	if F.updateReset then F.updateReset() end
	if F.box and F.box:IsShown() and F.updateLayout then F.updateLayout() end
	updateHeaders()
end

-- A redraw swaps the rows' frames, which loses a click in progress and closes a
-- menu opened from one, so it waits for those.
local function renderWhenIdle()
	if IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") or Menu.GetManager():GetOpenMenu() then
		C_Timer.After(C.REFRESH_DELAY, renderWhenIdle)
		return
	end
	BestCraftsList.Render()
end

-- Redraws once shortly, however many times it's called.
function BestCraftsList.Refresh()
	if BestCraftsList.UpdateCraftingButtons then BestCraftsList.UpdateCraftingButtons() end
	if refreshQueued or not (list and list:IsShown()) then return end
	refreshQueued = true
	C_Timer.After(C.REFRESH_DELAY, renderWhenIdle)
end

---------------------------------------------------------------------------
-- Sorting and column menus
---------------------------------------------------------------------------

-- Names, crafters, and stations A to Z, skill-ups cheapest first, the rest most first.
local function startsAscending(key)
	return key == "name" or key == "crafter" or key == "station" or key == "skillup"
end

-- A click sorts by that column alone, or reverses it. A shift-click (`chain`)
-- keeps the sort and adds the column after it, or reverses just that column when
-- the list already sorts by it.
local function setSort(key, chain)
	if not chain then
		if sortKey() == key then
			ns.db.bestSortAscending = not ns.db.bestSortAscending
		else
			ns.db.bestSort, ns.db.bestSortAscending = key, startsAscending(key)
		end
		wipe(ns.db.bestSortMore)
	elseif sortKey() == key then
		ns.db.bestSortAscending = not ns.db.bestSortAscending
	else
		-- Saved again as it sorts now, without the columns that are gone.
		local sorts, found = sortChain(), false
		ns.db.bestSort = sorts[1].key
		wipe(ns.db.bestSortMore)
		for i = 2, #sorts do
			local sort = sorts[i]
			if sort.key == key then
				sort.ascending, found = not sort.ascending, true
			end
			ns.db.bestSortMore[#ns.db.bestSortMore + 1] = { key = sort.key, ascending = sort.ascending }
		end
		if not found then
			-- With the list full, it takes the last column's place.
			if #ns.db.bestSortMore >= C.MAX_SORTS - 1 then table.remove(ns.db.bestSortMore) end
			ns.db.bestSortMore[#ns.db.bestSortMore + 1] = { key = key, ascending = startsAscending(key) }
		end
	end
	BestCraftsList.Render()
end

-- Which columns show: a checkbox for each one that can show now, left to right
-- as they sit in the list. Item, Profit and Crafter always show.
local function addColumnChoices(root)
	for i = #COLUMNS, 1, -1 do
		local column = COLUMNS[i]
		if column.header and not column.fixed and columnAvailable(column) then
			local box = root:CreateCheckbox(column.header, function() return columnChosen(column) end, function()
				-- Kept only while it differs from the default, so new defaults still reach you.
				local want = not columnChosen(column)
				if want == not column.offByDefault then want = nil end
				ns.db.bestColumns[column.key] = want
				BestCraftsList.Render()
			end)
			box:SetTooltip(function(tip)
				GameTooltip_SetTitle(tip, column.header)
				GameTooltip_AddNormalLine(tip, HEADER_TIPS[column.key] or "")
			end)
		end
	end
	root:CreateDivider()
	root:CreateButton("Default columns", function()
		wipe(ns.db.bestColumns)
		BestCraftsList.Render()
		return MenuResponse.Refresh
	end)
end

local function openColumnsMenu(owner)
	GameTooltip:Hide()
	if F.hide then F.hide() end
	MenuUtil.CreateContextMenu(owner, function(_, root)
		root:CreateTitle("Columns")
		addColumnChoices(root)
	end)
end

local function createHeader(key, label, centered, left)
	local header = CreateFrame("Button", nil, myCraftsPane)
	header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	header.text = header:CreateFontString(nil, "OVERLAY") -- white; the sorted one turns gold
	header.text:SetFontObject(headerFont)
	header.text:SetAllPoints()
	header.text:SetJustifyH((key == "name" or left) and "LEFT" or (centered and "CENTER" or "RIGHT"))
	header.label = label
	header.left = left == true
	header.arrow = ns.UI.CreateSortArrow(header)
	header:SetScript("OnClick", function(self, mouseButton)
		if mouseButton == "RightButton" then return openColumnsMenu(self) end
		setSort(key, IsShiftKeyDown())
	end)
	header:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(label)
		GameTooltip:AddLine(HEADER_TIPS[key], 1, 1, 1, true)
		if key ~= "name" then GameTooltip:AddLine(Color("simulated", "Click to sort; click again to reverse.")) end
		GameTooltip:AddLine(Color("simulated", "Shift-click: sort by this second"))
		GameTooltip:AddLine(Color("simulated", "Right-click: pick the columns"))
		GameTooltip:Show()
	end)
	header:SetScript("OnLeave", GameTooltip_Hide)
	headers[key] = header
end

---------------------------------------------------------------------------
-- The filter menu
---------------------------------------------------------------------------

local function filtersAreDefault()
	local rated = ns.Prices and ns.Prices.HasSaleRate and ns.Prices.HasSaleRate()
	return not ns.db.bestProfitableOnly and not ns.db.bestShowIgnored
		and not ns.db.bestMinNet
		and not (rated and (ns.db.bestRateMin or ns.db.bestRateMax))
		and not (ns.SellFilter and ns.SellFilter.IsActive(ns.db.bestSellTo))
		and next(ns.db.bestHidden) == nil
end

-- Back to the default filters. Ignored recipes stay ignored.
local function resetFilters()
	ns.db.bestProfitableOnly, ns.db.bestShowIgnored, ns.db.bestSellTo = false, false, false
	ns.db.bestMinNet, ns.db.bestRateMin, ns.db.bestRateMax = false, false, false
	wipe(ns.db.bestHidden)
	if F.sync then F.sync() end
	if F.updateReset then F.updateReset() end
	BestCraftsList.Render()
end

function F.updateReset()
	if F.filterButton and F.filterButton.ValidateResetState then F.filterButton:ValidateResetState() end
end

function F.hide()
	if F.box then F.box:Hide() end
end

function F.activeSummary()
	local parts = {}
	if ns.db.bestMinNet then
		parts[#parts + 1] = ">= " .. Money(ns.db.bestMinNet)
	end
	if ns.Prices and ns.Prices.HasSaleRate and ns.Prices.HasSaleRate() then
		local lo, hi = ns.db.bestRateMin, ns.db.bestRateMax
		if lo and hi then
			parts[#parts + 1] = format("%d-%d%%", lo, hi)
		elseif lo then
			parts[#parts + 1] = format(">=%d%%", lo)
		elseif hi then
			parts[#parts + 1] = format("<=%d%%", hi)
		end
	end
	return #parts > 0 and table.concat(parts, ", ") or nil
end

function F.updateLayout()
	if not F.box then return end
	local rated = ns.Prices and ns.Prices.HasSaleRate and ns.Prices.HasSaleRate()
	if F.rateParts and F.rateParts[1] then
		local src = ns.Prices.SaleRateSource and ns.Prices.SaleRateSource()
		F.rateParts[1]:SetText(src == "tsm" and "TSM Sale Rate" or "Your Sale Rate")
	end
	for _, part in ipairs(F.rateParts or {}) do part:SetShown(rated) end
	local rows = rated and 2 or 1
	F.box:SetHeight(2 * C.LIMITS_PAD + rows * C.LIMITS_LINE + 34)
end

function F.sync()
	if not F.box then return end
	local net = ns.db.bestMinNet
	F.netBoxes[1]:SetText(net and net >= 10000 and tostring(math.floor(net / 10000)) or "")
	F.netBoxes[2]:SetText(net and net >= 100 and tostring(math.floor(net / 100) % 100) or "")
	F.netBoxes[3]:SetText(net and tostring(net % 100) or "")
	F.rateMin:SetText(ns.db.bestRateMin and tostring(ns.db.bestRateMin) or "")
	F.rateMax:SetText(ns.db.bestRateMax and tostring(ns.db.bestRateMax) or "")
	F.updateLayout()
end

function F.typedNet()
	local gold, silver, copper = F.netBoxes[1]:GetText(), F.netBoxes[2]:GetText(), F.netBoxes[3]:GetText()
	if gold == "" and silver == "" and copper == "" then return false end
	return (tonumber(gold) or 0) * 10000 + (tonumber(silver) or 0) * 100 + (tonumber(copper) or 0)
end

function F.create()
	if F.box then return end
	local box = CreateFrame("Frame", nil, myCraftsPane, "BackdropTemplate")
	box:SetSize(C.LIMITS_WIDTH, 2 * C.LIMITS_PAD + 2 * C.LIMITS_LINE + 34)
	box:SetPoint("TOPLEFT", F.filterButton, "BOTTOMLEFT", 0, -2)
	box:SetFrameStrata("DIALOG")
	box:SetBackdrop(C.LIMITS_BACKDROP)
	box:SetBackdropColor(0.05, 0.05, 0.05, 0.97)
	box:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
	box:EnableMouse(true)
	box:Hide()
	F.box = box
	F.netBoxes = {}
	F.editBoxes = {}

	local function showTip(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(self.tipTitle)
		GameTooltip:AddLine(self.tipText, 1, 1, 1, true)
		GameTooltip:Show()
	end
	local function addLabel(text)
		local fs = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		fs:SetText(text)
		return fs
	end
	local function addInput(width, letters, title, tip, changed)
		local eb = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
		eb:SetSize(width, 22)
		eb:SetAutoFocus(false)
		eb:SetNumeric(true)
		eb:SetMaxLetters(letters)
		eb:SetJustifyH("CENTER")
		eb:SetFontObject("GameFontHighlight")
		eb:SetScript("OnEnterPressed", eb.ClearFocus)
		eb:SetScript("OnEscapePressed", function(self)
			self:ClearFocus()
			box:Hide()
		end)
		eb:SetScript("OnTextChanged", function(_, userInput)
			if not userInput then return end
			changed()
			F.updateReset()
			BestCraftsList.Refresh()
		end)
		eb:SetScript("OnTabPressed", function(self)
			local idx = tIndexOf(F.editBoxes, self) or 0
			for step = 1, #F.editBoxes do
				local nxt = F.editBoxes[(idx + step - 1) % #F.editBoxes + 1]
				if nxt:IsShown() then return nxt:SetFocus() end
			end
		end)
		eb.tipTitle, eb.tipText = title, tip
		eb:SetScript("OnEnter", showTip)
		eb:SetScript("OnLeave", GameTooltip_Hide)
		F.editBoxes[#F.editBoxes + 1] = eb
		return eb
	end

	local netLabel = addLabel("Min Net Profit")
	netLabel:SetPoint("TOPLEFT", C.LIMITS_PAD, -C.LIMITS_PAD - 5)
	local netTip = "Lists only the recipes whose profit is at least this much gold, silver and copper. All three "
		.. "empty for any. A recipe with no profit is left out while this has a number."
	local function onNetChanged() ns.db.bestMinNet = F.typedNet() end
	local after
	for index, coin in ipairs({ "Gold", "Silver", "Copper" }) do
		local eb = addInput(index == 1 and C.GOLD_BOX_WIDTH or C.COIN_BOX_WIDTH, index == 1 and 6 or 2,
			"Min Net Profit", netTip, onNetChanged)
		if after then
			eb:SetPoint("LEFT", after, "RIGHT", 10, 0)
		else
			eb:SetPoint("LEFT", box, "TOPLEFT", C.LIMITS_BOX_X, -C.LIMITS_PAD - 11)
		end
		after = addLabel(format("|TInterface\\MoneyFrame\\UI-%sIcon:14:14:0:0|t", coin))
		after:SetPoint("LEFT", eb, "RIGHT", 3, 0)
		F.netBoxes[index] = eb
	end

	local rateLabel = addLabel("TSM Sale Rate")
	rateLabel:SetPoint("TOPLEFT", C.LIMITS_PAD, -C.LIMITS_PAD - C.LIMITS_LINE - 5)
	local rateMin = addInput(C.RATE_BOX_WIDTH, 3, "Lowest Sale Rate",
		"Lists only the recipes whose item's Sale Rate is at least this, in percent (Vendor and Disenchant "
			.. "recommendations count as 100%). Empty for any. An item with no sale rate is left out while either box has a number.",
		function() ns.db.bestRateMin = tonumber(F.rateMin:GetText()) or false end)
	rateMin:SetPoint("LEFT", box, "TOPLEFT", C.LIMITS_BOX_X, -C.LIMITS_PAD - C.LIMITS_LINE - 11)
	local toText = addLabel("to")
	toText:SetPoint("LEFT", rateMin, "RIGHT", 6, 0)
	local rateMax = addInput(C.RATE_BOX_WIDTH, 3, "Highest Sale Rate",
		"Lists only the recipes whose item's Sale Rate is at most this, in percent (Vendor and Disenchant "
			.. "recommendations count as 100%). Empty for any. An item with no sale rate is left out while either box has a number.",
		function() ns.db.bestRateMax = tonumber(F.rateMax:GetText()) or false end)
	rateMax:SetPoint("LEFT", toText, "RIGHT", 12, 0)
	local pctText = addLabel("%")
	pctText:SetPoint("LEFT", rateMax, "RIGHT", 4, 0)
	F.rateMin, F.rateMax = rateMin, rateMax
	F.rateParts = { rateLabel, rateMin, toText, rateMax, pctText }

	local done = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
	done:SetSize(72, 22)
	done:SetPoint("BOTTOMRIGHT", -C.LIMITS_PAD, 10)
	done:SetText("Done")
	done:SetScript("OnClick", function() box:Hide() end)

	local clear = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
	clear:SetSize(72, 22)
	clear:SetPoint("RIGHT", done, "LEFT", -6, 0)
	clear:SetText("Clear")
	clear:SetScript("OnClick", function()
		ns.db.bestMinNet, ns.db.bestRateMin, ns.db.bestRateMax = false, false, false
		F.sync()
		F.updateReset()
		BestCraftsList.Render()
	end)

	F.sync()
end

function F.open()
	F.create()
	F.sync()
	F.box:Show()
end

-- How many of the profession's recipes are ignored.
local function ignoredCount()
	local count = 0
	for _, row in ipairs(allRows) do
		if ns.db.bestIgnored[row.entry.recipeID] then count = count + 1 end
	end
	return count
end

local function setAllGroups(hidden)
	for _, group in ipairs(ns.BestCrafts.GROUPS) do ns.db.bestHidden[group.key] = hidden or nil end
	BestCraftsList.Render()
	return MenuResponse.Refresh
end

-- Profitable only, then a checkbox for each kind of item the list has, with how many.
local function filterMenu(_, root)
	root:CreateCheckbox("Profitable only", function() return ns.db.bestProfitableOnly end, function()
		ns.db.bestProfitableOnly = not ns.db.bestProfitableOnly
		BestCraftsList.Render()
	end)
	local summary = F.activeSummary()
	local limitsLabel = summary and ("Min profit & sale rate  " .. Color("heading", summary)) or "Min profit & sale rate..."
	local limitsBtn = root:CreateButton(limitsLabel, function()
		F.open()
	end)
	limitsBtn:SetTooltip(function(tip)
		GameTooltip_SetTitle(tip, "Min profit & sale rate")
		GameTooltip_AddNormalLine(tip, "Filter by minimum net profit (gold, silver, copper) and minimum/maximum sale "
			.. "rate (%). Recipes recommended for Vendor or Disenchant count as 100% sale rate.")
	end)
	local canCraft = root:CreateCheckbox("Can craft now", function() return ns.db.bestCanCraft end, function()
		ns.db.bestCanCraft = not ns.db.bestCanCraft
		BestCraftsList.Render()
	end)
	canCraft:SetTooltip(function(tip)
		GameTooltip_SetTitle(tip, "Can craft now")
		GameTooltip_AddNormalLine(tip, "Only show recipes you already have every material for, without changing your "
			.. "crafting strategy.")
	end)
	if ns.QUALITY_CRAFTING then
		local procs = root:CreateCheckbox("Count procs in profits", function() return ns.db.countProcs end,
			function() ns.Options.Set("countProcs", not ns.db.countProcs) end)
		procs:SetTooltip(function(tip)
			GameTooltip_SetTitle(tip, "Count procs in profits")
			GameTooltip_AddNormalLine(tip, "Profit becomes Expected: what a craft makes on average with procs, and the "
				.. "list ranks by it. Your chances come from the game; how big a proc is, from your own crafts.")
		end)
	end
	local deOpt = root:CreateCheckbox("Use disenchant value",
		function() return ns.db.disenchantFloor == true end,
		function()
			ns.Options.Set("disenchantFloor", not (ns.db.disenchantFloor == true))
			return MenuResponse and MenuResponse.Close
		end)
	deOpt:SetTooltip(function(tip)
		GameTooltip_SetTitle(tip, "Use disenchant value as sale price")
		GameTooltip_AddNormalLine(tip, "Use the average disenchant value (from TSM or Auctionator) as the sale price "
			.. "when disenchanting beats the auction house (after fees) and vendor price, and recommend Disenchant.")
	end)
	local sellMenu = root:CreateButton(ns.SellFilter.Label(ns.db.bestSellTo))
	sellMenu:CreateTitle("Recommended sale")
	for _, m in ipairs(ns.SellFilter.Available()) do
		local key = m.key
		sellMenu:CreateCheckbox(m.label, function()
			return ns.SellFilter.IsChecked(ns.db.bestSellTo, key)
		end, function()
			ns.db.bestSellTo = ns.SellFilter.Toggle(ns.db.bestSellTo, key) or false
			BestCraftsList.Render()
		end)
	end
	sellMenu:CreateDivider()
	local showAllSell = sellMenu:CreateButton("Show all", function()
		ns.db.bestSellTo = false
		BestCraftsList.Render()
		return MenuResponse and MenuResponse.Refresh
	end)
	if showAllSell and showAllSell.SetEnabled then
		showAllSell:SetEnabled(ns.SellFilter.IsActive(ns.db.bestSellTo))
	end
	root:CreateDivider()
	root:CreateTitle("Show")
	local counts = {}
	for _, row in ipairs(allRows) do counts[row.group] = (counts[row.group] or 0) + 1 end
	for _, group in ipairs(ns.BestCrafts.GROUPS) do
		local key = group.key
		-- Kinds the profession doesn't make aren't listed, unless they're hidden.
		if counts[key] or ns.db.bestHidden[key] then
			root:CreateCheckbox(format("%s %s", group.label, Color("muted", "(" .. (counts[key] or 0) .. ")")),
				function() return not ns.db.bestHidden[key] end,
				function()
					ns.db.bestHidden[key] = not ns.db.bestHidden[key] or nil
					BestCraftsList.Render()
				end)
		end
	end
	root:CreateDivider()
	root:CreateButton("Show all", function() return setAllGroups(false) end)
	root:CreateButton("Hide all", function() return setAllGroups(true) end)

	-- Recipes you ignored from their menu.
	local ignored = ignoredCount()
	root:CreateDivider()
	local show = root:CreateCheckbox(format("Show ignored recipes %s", Color("muted", "(" .. ignored .. ")")),
		function() return ns.db.bestShowIgnored end,
		function()
			ns.db.bestShowIgnored = not ns.db.bestShowIgnored
			BestCraftsList.Render()
		end)
	show:SetTooltip(function(tip)
		GameTooltip_SetTitle(tip, "Show ignored recipes")
		GameTooltip_AddNormalLine(tip, "Right-click a recipe in the list and pick Ignore, for when its price makes no sense. "
			.. "Ignored recipes show here in grey, marked ignored; pick Stop ignoring in the same menu to bring one back.")
	end)
	if ignored > 0 then
		root:CreateButton("Stop ignoring all", function()
			for _, row in ipairs(allRows) do ns.db.bestIgnored[row.entry.recipeID] = nil end
			BestCraftsList.Render()
			return MenuResponse.Refresh
		end)
	end
end

---------------------------------------------------------------------------
-- Window controls: text size, strategy, all characters, position & resize
---------------------------------------------------------------------------

local function textSizeMenu(_, root)
	root:CreateTitle("Text size")
	for _, size in ipairs(C.FONT_SIZES) do
		local label = size == C.MIN_FONT and format("%d pt (default)", size) or format("%d pt", size)
		root:CreateRadio(label, function() return fontSize() == size end, function()
			ns.Options.Set("bestFontSize", size)
		end, size)
	end
end

-- Whether the profession window shows this character's recipe list right now.
local function canShow()
	return ns.Blizzard.IsOwnProfession() and ns.Blizzard.ShowsRecipeList()
end

local function professionMenu(_, root)
	local profs = ns.BestCrafts.Professions and ns.BestCrafts.Professions() or {}
	local active = activeViewInfo()
	if #profs > 0 and ns.BestCrafts.ALL_MINE then
		root:CreateRadio("All my professions",
			function() return not ns.db.bestAllCharacters and active ~= nil and active.allMine == true end,
			function()
				ns.db.bestAllCharacters = false
				if ns.BestCrafts.Select then ns.BestCrafts.Select(ns.BestCrafts.ALL_MINE) end
				if canShow() then ns.BestCrafts.Scan() end
				BestCraftsList.Render()
			end)
	end
	root:CreateRadio("All characters",
		function() return ns.db.bestAllCharacters == true end,
		function()
			ns.db.bestAllCharacters = true
			BestCraftsList.Render()
		end)
	root:CreateDivider()
	if #profs == 0 then
		root:CreateTitle("No professions")
		return
	end
	for _, prof in ipairs(profs) do
		local text = prof.icon and format("|T%s:16|t %s", prof.icon, prof.name) or prof.name
		if not prof.hasScan then text = text .. " " .. Color("muted", "(not scanned)") end
		root:CreateRadio(text,
			function() return not ns.db.bestAllCharacters and active ~= nil and active.professionID == prof.professionID end,
			function()
				ns.db.bestAllCharacters = false
				if ns.BestCrafts.Select then ns.BestCrafts.Select(prof.professionID, prof.skillLine, prof.name) end
				if canShow() and ns.Blizzard.ShownBaseProfession() == prof.skillLine then ns.BestCrafts.Scan() end
				BestCraftsList.Render()
			end, prof)
	end
end

local function createProfessionDropdown()
	professionDropdown = CreateFrame("DropdownButton", nil, myCraftsPane, "WowStyle1DropdownTemplate")
	professionDropdown:SetWidth(C.PROFESSION_WIDTH)
	professionDropdown:SetPoint("RIGHT", textSizeDropdown, "LEFT", -8, 0)
	if professionDropdown.SetSelectionTranslator then
		professionDropdown:SetSelectionTranslator(function()
			if ns.db.bestAllCharacters then return "All characters" end
			local active = activeViewInfo()
			return (active and active.name) or "Profession"
		end)
	end
	if professionDropdown.SetDefaultText then professionDropdown:SetDefaultText("Profession") end
	professionDropdown:SetupMenu(professionMenu)
	professionDropdown:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Profession")
		GameTooltip:AddLine("Switch between one of your professions, all of your professions, or all characters "
			.. "using saved scan data at today's prices, without opening the profession window.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	professionDropdown:HookScript("OnLeave", GameTooltip_Hide)
end

local function createTextSizeDropdown()
	textSizeDropdown = CreateFrame("DropdownButton", nil, list, "WowStyle1DropdownTemplate")
	textSizeDropdown:SetWidth(C.TEXT_SIZE_WIDTH)
	textSizeDropdown:SetPoint("TOPRIGHT", -C.SIDE, -C.TOP_BAR)
	if textSizeDropdown.SetSelectionTranslator then
		textSizeDropdown:SetSelectionTranslator(function(selection)
			return "Text: " .. (selection and selection.data or fontSize()) .. "pt"
		end)
	end
	textSizeDropdown:SetupMenu(textSizeMenu)
	textSizeDropdown:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Text size")
		GameTooltip:AddLine("Changes the font size and row spacing in both My crafts and All recipes.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	textSizeDropdown:HookScript("OnLeave", GameTooltip_Hide)
end

local function createStrategyDropdown()
	strategyDropdown = CreateFrame("DropdownButton", nil, myCraftsPane, "WowStyle1DropdownTemplate")
	strategyDropdown:SetWidth(C.STRATEGY_WIDTH)
	strategyDropdown:SetPoint("BOTTOMRIGHT", -(C.SIDE + 12), 5)
	if strategyDropdown.SetSelectionTranslator then
		strategyDropdown:SetSelectionTranslator(function(selection)
			local fn = ns.StrategyTextFor and ns.StrategyTextFor(isLegacyView()) or ns.StrategyText
			return fn(selection)
		end)
	end
	strategyDropdown:SetupMenu(function(owner, root)
		local fn = ns.StrategyMenuFor and ns.StrategyMenuFor(isLegacyView()) or ns.StrategyMenu
		return fn(owner, root)
	end)
	local label = myCraftsPane:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	label:SetPoint("RIGHT", strategyDropdown, "LEFT", -6, 0)
	label:SetText(C.STRATEGY_LABEL)
	return C.STRATEGY_WIDTH + 6 + label:GetUnboundedStringWidth()
end

-- Between the status line and the strategy dropdown; lit while it's on.
local function createCharactersButton(strategyWidth)
	charactersButton = CreateFrame("Button", nil, myCraftsPane, "UIPanelButtonTemplate")
	charactersButton:SetText("All characters")
	charactersButton:SetSize(charactersButton:GetFontString():GetUnboundedStringWidth() + 24, 22)
	charactersButton:SetPoint("BOTTOMRIGHT", -(C.SIDE + 12 + strategyWidth + 12), 5)
	charactersButton:SetScript("OnClick", function()
		ns.db.bestAllCharacters = not ns.db.bestAllCharacters
		if not ns.db.bestAllCharacters and not activeViewInfo() and ns.BestCrafts.Select then
			local picked = pickDefaultProfession()
			if picked then ns.BestCrafts.Select(picked.professionID, picked.skillLine, picked.name) end
		end
		BestCraftsList.Render()
	end)
	charactersButton:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("All characters")
		GameTooltip:AddLine("Every profession of every character you've opened Best crafts on, in one list, at "
			.. "today's prices. Ranks and proc chances are from when that character last opened it.", 1, 1, 1, true)
		GameTooltip:AddLine(Color("simulated", ns.db.bestAllCharacters and "Click: back to this profession"
			or "Click: show them all"))
		GameTooltip:Show()
	end)
	charactersButton:SetScript("OnLeave", GameTooltip_Hide)
end

local function syncTabButtons()
	if not (list and list.Tabs) then return end
	local idx = activeTab == "allRecipes" and 2 or 1
	if PanelTemplates_SetTab then PanelTemplates_SetTab(list, idx) end
	if PanelTemplates_TabResize then
		for _, button in ipairs(list.Tabs) do PanelTemplates_TabResize(button, C.TAB_PADDING) end
	end
end

local function selectTab(tabKey)
	tabKey = tabKey == "allRecipes" and "allRecipes" or "myCrafts"
	if tabKey == "allRecipes" and not (ns.AllRecipesWindow and ns.AllRecipesWindow.OnTabActivated) then
		if ns.AllRecipesWindow and ns.AllRecipesWindow.Toggle then ns.AllRecipesWindow.Toggle() end
		return
	end
	local prev = activeTab
	activeTab = tabKey
	if activeTab ~= "myCrafts" and F.hide then F.hide() end
	if myCraftsPane then myCraftsPane:SetShown(activeTab == "myCrafts") end
	if allRecipesPane then allRecipesPane:SetShown(activeTab == "allRecipes") end
	syncTabButtons()
	if prev == "allRecipes" and activeTab ~= "allRecipes"
		and ns.AllRecipesWindow and ns.AllRecipesWindow.OnTabDeactivated then
		ns.AllRecipesWindow.OnTabDeactivated()
	end
	if activeTab == "allRecipes" then
		if ns.AllRecipesWindow and ns.AllRecipesWindow.OnTabActivated then
			ns.AllRecipesWindow.OnTabActivated()
		end
	else
		BestCraftsList.SetInsetTop(C.INSET_TOP)
		BestCraftsList.Render()
	end
end

-- Bottom tabs matching LedgerWindow: "My crafts" | "All recipes".
local function createTabs()
	list.Tabs = list.Tabs or {}
	for index, label in ipairs(C.TAB_LABELS) do
		local button = CreateFrame("Button", nil, list, "PanelTabButtonTemplate")
		if button.SetID then button:SetID(index) end
		button:SetText(label)
		if button.SetNormalFontObject then button:SetNormalFontObject("GameFontNormal") end
		if button.SetHighlightFontObject then button:SetHighlightFontObject("GameFontHighlight") end
		if button.SetDisabledFontObject then button:SetDisabledFontObject("GameFontHighlight") end
		button:SetScript("OnClick", function() selectTab(C.TAB_KEYS[index]) end)
		if PanelTemplates_TabResize then PanelTemplates_TabResize(button, C.TAB_PADDING) end
		if index == 1 then
			button:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 12, 2)
		else
			button:SetPoint("LEFT", list.Tabs[index - 1], "RIGHT", 4, 0)
		end
		list.Tabs[index] = button
	end
	if PanelTemplates_SetNumTabs then PanelTemplates_SetNumTabs(list, #C.TAB_LABELS) end
	syncTabButtons()
end

local function clampSize(w, h)
	w = math.max(C.MIN_WIDTH, math.min(C.MAX_WIDTH, math.floor((w or C.DEFAULT_WIDTH) + 0.5)))
	h = math.max(C.MIN_HEIGHT, math.min(C.MAX_HEIGHT, math.floor((h or C.DEFAULT_HEIGHT) + 0.5)))
	return w, h
end

local function saveLayout()
	if not (list and ns.db) then return end
	local w, h = clampSize(list:GetWidth(), list:GetHeight())
	local point, _, relPoint, x, y = list:GetPoint(1)
	ns.db.bestWindow = {
		w = w,
		h = h,
		point = type(point) == "string" and point or "CENTER",
		rel = type(relPoint) == "string" and relPoint or "CENTER",
		x = type(x) == "number" and x or 0,
		y = type(y) == "number" and y or 0,
	}
end

local function applySavedLayout()
	if not list then return end
	local saved = ns.db and ns.db.bestWindow
	local w, h = clampSize(saved and saved.w, saved and saved.h)
	list:SetSize(w, h)
	list:ClearAllPoints()
	if saved and type(saved.point) == "string" and type(saved.x) == "number" and type(saved.y) == "number" then
		list:SetPoint(saved.point, UIParent, saved.rel or saved.point, saved.x, saved.y)
	else
		list:SetPoint("CENTER")
	end
end

function BestCraftsList.ResetLayout()
	if ns.db then ns.db.bestWindow = nil end
	if list then
		applySavedLayout()
		BestCraftsList.Render()
	end
end

---------------------------------------------------------------------------
-- The notice over the list (old prices), drawn like Blizzard's Crafting Details box
---------------------------------------------------------------------------

local NOTICE_WIDTH, NOTICE_HEIGHT = 263, 200 -- the Crafting Details box's width, and room for the text
local NOTICE_SHADE_ALPHA = 0.7 -- how dark the list gets behind the notice
local NOTICE_SHADE_INSET = 4   -- inside the inset's border
local NOTICE_ART = { -- its background, top to bottom
	top = "Professions-QualityPane-bg-top",
	middle = "Professions-QualityPane-bg-middle",
	bottom = "Professions-QualityPane-bg-bottom",
	divider = "Professions-QualityPane-Divider",
}
local notice

local function noticeTexture(atlas)
	local texture = notice:CreateTexture(nil, "BACKGROUND")
	if C_Texture.GetAtlasInfo(atlas) then
		texture:SetAtlas(atlas)
	else
		texture:SetColorTexture(0.05, 0.05, 0.05, 0.95)
	end
	return texture
end

local function createNotice()
	-- The list darkens behind the notice, and takes no clicks until it's closed.
	local shade = CreateFrame("Frame", nil, myCraftsPane)
	shade:SetPoint("TOPLEFT", list.Inset, "TOPLEFT", NOTICE_SHADE_INSET, -NOTICE_SHADE_INSET)
	shade:SetPoint("BOTTOMRIGHT", list.Inset, "BOTTOMRIGHT", -NOTICE_SHADE_INSET, NOTICE_SHADE_INSET)
	shade:SetFrameLevel(scrollBox:GetFrameLevel() + 20)
	shade:EnableMouse(true)
	shade:Hide()
	local dark = shade:CreateTexture(nil, "BACKGROUND")
	dark:SetAllPoints()
	dark:SetColorTexture(0, 0, 0, NOTICE_SHADE_ALPHA)

	notice = CreateFrame("Frame", nil, shade)
	notice:SetSize(NOTICE_WIDTH, NOTICE_HEIGHT)
	notice:SetPoint("CENTER", scrollBox, "CENTER")
	notice:SetFrameLevel(shade:GetFrameLevel() + 5)
	notice.shade = shade

	local top = noticeTexture(NOTICE_ART.top)
	top:SetSize(NOTICE_WIDTH, 100)
	top:SetPoint("TOP")
	local bottom = noticeTexture(NOTICE_ART.bottom)
	bottom:SetSize(NOTICE_WIDTH, 100)
	bottom:SetPoint("BOTTOM", 0, -1)
	local middle = noticeTexture(NOTICE_ART.middle)
	middle:SetPoint("TOPLEFT", top, "BOTTOMLEFT")
	middle:SetPoint("BOTTOMRIGHT", bottom, "TOPRIGHT")

	local title = notice:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	title:SetPoint("TOP", 0, -25)
	title:SetText("Old prices")
	local divider = notice:CreateTexture(nil, "ARTWORK")
	divider:SetAtlas(NOTICE_ART.divider, true)
	divider:SetPoint("TOP", title, "BOTTOM", 0, -4)

	notice.text = notice:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	notice.text:SetPoint("TOP", divider, "BOTTOM", 0, -10)
	notice.text:SetWidth(NOTICE_WIDTH - 40)
	notice.text:SetJustifyH("CENTER")

	local okay = CreateFrame("Button", nil, notice, "UIPanelButtonTemplate")
	okay:SetText(OKAY)
	okay:SetSize(100, 22)
	okay:SetPoint("BOTTOM", 0, 22)
	okay:SetScript("OnClick", function() shade:Hide() end)
end

local function showNotice(text)
	notice.text:SetText(text)
	notice.shade:Show()
end

-- Testing (/craftonomics testnotice): shows the old prices notice on the open
-- list, whatever the scan's age. False when the list isn't open.
function BestCraftsList.TestNotice()
	if not (list and list:IsVisible()) then return false end
	showNotice("Auctionator's prices are from 4 days ago.\n\nThe profits in Best crafts may be far off. Run a full "
		.. "scan with Auctionator the next time you're at the auction house.")
	return true
end

local function createList()
	if list then return end
	local m = metrics()
	list = ns.UI.CreateWindow("CraftonomicsBestCrafts", "Best crafts", nil, nil, {
		noCenter = true,
		minWidth = C.MIN_WIDTH, minHeight = C.MIN_HEIGHT, maxWidth = C.MAX_WIDTH, maxHeight = C.MAX_HEIGHT,
		onDragStop = function(self)
			self:StopMovingOrSizing()
			saveLayout()
		end,
	})
	applySavedLayout()

	list.Inset:ClearAllPoints()
	list.Inset:SetPoint("TOPLEFT", C.SIDE - 4, -C.INSET_TOP)
	list.Inset:SetPoint("BOTTOMRIGHT", -(C.SIDE - 4), C.FOOTER_BAR)

	myCraftsPane = CreateFrame("Frame", nil, list)
	myCraftsPane:SetAllPoints()
	allRecipesPane = CreateFrame("Frame", nil, list)
	allRecipesPane:SetAllPoints()
	allRecipesPane:Hide()

	local search = CreateFrame("EditBox", nil, myCraftsPane, "SearchBoxTemplate")
	if ns.UI and ns.UI.RegisterSearchBox then ns.UI.RegisterSearchBox(search) end
	search:SetSize(210, 20)
	search:SetPoint("TOPLEFT", C.SIDE + 6, -(C.TOP_BAR + 2))
	search:SetAutoFocus(false)
	search:SetFontObject("GameFontHighlight")
	search:HookScript("OnTextChanged", BestCraftsList.Refresh)
	if search.Instructions then
		search.Instructions:SetFontObject("GameFontDisable")
		search.Instructions:SetText("Item or material")
	end
	search:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Search")
		GameTooltip:AddLine("Finds recipes by the item they make, or by a material they use, like Copper Bar."
			.. (ns.db.bestAllCharacters and " In All characters, also by character." or ""), 1, 1, 1, true)
		GameTooltip:Show()
	end)
	search:HookScript("OnLeave", GameTooltip_Hide)
	list.Search = search

	local filter = CreateFrame("DropdownButton", nil, myCraftsPane, "WowStyle1FilterDropdownTemplate")
	filter:SetSize(C.FILTER_WIDTH, 22)
	filter:SetPoint("LEFT", search, "RIGHT", 10, 0)
	filter:SetText(FILTER)
	filter:SetupMenu(filterMenu)
	filter:SetIsDefaultCallback(filtersAreDefault)
	filter:SetDefaultCallback(resetFilters)
	filter:HookScript("OnClick", F.hide)
	F.filterButton = filter

	columnsButton = CreateFrame("DropdownButton", nil, myCraftsPane, "WowStyle1FilterDropdownTemplate")
	columnsButton:SetSize(C.COLUMNS_WIDTH, 22)
	columnsButton:SetPoint("LEFT", filter, "RIGHT", 6, 0)
	columnsButton:SetText("Columns")
	columnsButton:SetupMenu(function(_, root)
		root:CreateTitle("Columns")
		addColumnChoices(root)
	end)
	columnsButton:HookScript("OnClick", F.hide)
	columnsButton:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Columns")
		GameTooltip:AddLine("Pick which columns to show (Gold/day, Sells/day, Profit/s, Sale Each, Exp. Deposit, Sell method, and more). You can also right-click any column header.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	columnsButton:HookScript("OnLeave", GameTooltip_Hide)

	createTextSizeDropdown()
	createProfessionDropdown()

	scrollBox, _, scrollView = ns.UI.CreateScrollList(
		myCraftsPane, m.rowHeight, drawRow, list.Inset, C.INSET_PAD + m.headerHeight, C.INSET_PAD, C.INSET_PAD, C.SCROLLBAR_ROOM)

	headerBar = myCraftsPane:CreateTexture(nil, "BACKGROUND", nil, 1)
	headerBar:SetPoint("BOTTOMLEFT", scrollBox, "TOPLEFT", 0, 0)
	headerBar:SetPoint("BOTTOMRIGHT", scrollBox, "TOPRIGHT", 0, 0)
	headerBar:SetHeight(m.headerHeight)
	headerBar:SetColorTexture(0, 0, 0, 0.5)

	-- Why the list is empty, when it is (see emptyNote).
	emptyText = myCraftsPane:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	emptyText:SetPoint("CENTER", scrollBox, "CENTER", 0, C.EMPTY_LIFT)
	emptyText:SetWidth(C.EMPTY_WIDTH)
	emptyText:SetJustifyH("CENTER")
	emptyText:SetTextColor(0.6, 0.6, 0.6)
	emptyText:Hide()

	createNotice()
	createHeader("name", "Item")
	for _, column in ipairs(COLUMNS) do
		if column.header then createHeader(column.sort, column.header, column.center, column.left) end
	end

	local strategyWidth = createStrategyDropdown()
	createCharactersButton(strategyWidth)
	status = myCraftsPane:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	status:SetPoint("BOTTOMLEFT", C.SIDE + 4, 10)
	status:SetPoint("RIGHT", charactersButton, "LEFT", -8, 0)
	status:SetJustifyH("LEFT")
	status:SetWordWrap(false)

	createTabs()

	local grip = CreateFrame("Button", nil, list)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -3, 3)
	grip:SetNormalTexture(C.RESIZE_UP)
	grip:SetHighlightTexture(C.RESIZE_HIGHLIGHT)
	grip:SetPushedTexture(C.RESIZE_DOWN)
	grip:SetScript("OnMouseDown", function() list:StartSizing("BOTTOMRIGHT") end)
	grip:SetScript("OnMouseUp", function()
		list:StopMovingOrSizing()
		saveLayout()
		if activeTab == "allRecipes" then
			if ns.AllRecipesWindow and ns.AllRecipesWindow.OnHostResized then ns.AllRecipesWindow.OnHostResized() end
		else
			BestCraftsList.Render()
		end
	end)

	list:SetScript("OnSizeChanged", function()
		if activeTab == "allRecipes" then
			if ns.AllRecipesWindow and ns.AllRecipesWindow.OnHostResized then ns.AllRecipesWindow.OnHostResized() end
		else
			updateHeaders()
			BestCraftsList.Refresh()
		end
	end)
	local repriceOnShow = false
	list:SetScript("OnShow", function(self)
		self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
		if repriceOnShow then
			repriceOnShow = false
			ns.BestCrafts.Reprice()
		end
	end)
	list:SetScript("OnHide", function(self)
		self:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
		GameTooltip:Hide()
		F.hide()
		if ns.AllRecipesWindow and ns.AllRecipesWindow.OnHostHidden then
			ns.AllRecipesWindow.OnHostHidden()
		end
		BestCraftsList.UpdateTab()
	end)

	-- What you own changes what a craft costs you; defer repricing while hidden.
	list:RegisterEvent("BAG_UPDATE_DELAYED")
	list:SetScript("OnEvent", function(self, event, itemID)
		if event == "BAG_UPDATE_DELAYED" then
			if not self:IsShown() then
				repriceOnShow = true
				return
			end
			ns.BestCrafts.Reprice()
		elseif event == "GET_ITEM_INFO_RECEIVED" and activeTab == "allRecipes" then
			if ns.AllRecipesWindow and ns.AllRecipesWindow.OnItemReceived then
				ns.AllRecipesWindow.OnItemReceived(itemID)
			end
			return
		end
		BestCraftsList.Refresh()
	end)

	applyFontIfChanged()
end

-- Shared host frame info for AllRecipesWindow to mount as the second tab.
function BestCraftsList.HostFrame()
	createList()
	return {
		frame = list,
		pane = allRecipesPane,
		inset = list.Inset,
		rowFont = rowFont,
		headerFont = headerFont,
		fontSize = fontSize,
		metrics = metrics,
		textSizeDropdown = textSizeDropdown,
		side = C.SIDE,
		topBar = C.TOP_BAR,
		insetPad = C.INSET_PAD,
		scrollbarRoom = C.SCROLLBAR_ROOM,
	}
end

function BestCraftsList.ActiveTab()
	return activeTab
end

function BestCraftsList.SetHostTitle(title)
	if list and list.SetTitle then list:SetTitle(title) end
end

function BestCraftsList.SetInsetTop(top)
	if not (list and list.Inset) then return end
	list.Inset:ClearAllPoints()
	list.Inset:SetPoint("TOPLEFT", C.SIDE - 4, -(top or C.INSET_TOP))
	list.Inset:SetPoint("BOTTOMRIGHT", -(C.SIDE - 4), C.FOOTER_BAR)
end

---------------------------------------------------------------------------
-- Opening and closing
---------------------------------------------------------------------------

-- Whether you opened the list and haven't closed it, and which profession it last scanned.
local wantOpen = false
local openFor

local function ensureWatch()
	if watched then return end
	watched = true
	ns.BestCrafts.Watch(BestCraftsList.Refresh, function() return list ~= nil and list:IsShown() end)
	local ahEvents = CreateFrame("Frame")
	ahEvents:RegisterEvent("AUCTION_HOUSE_SHOW")
	ahEvents:RegisterEvent("AUCTION_HOUSE_CLOSED")
	ahEvents:SetScript("OnEvent", function()
		C_Timer.After(0, function()
			if BestCraftsList.UpdateCraftingButtons then BestCraftsList.UpdateCraftingButtons() end
			if not (list and list:IsShown()) then return end
			if activeTab == "myCrafts" then
				BestCraftsList.Render()
			elseif ns.AllRecipesWindow and ns.AllRecipesWindow.OnHostResized then
				ns.AllRecipesWindow.OnHostResized()
			end
		end)
	end)
end

function BestCraftsList.ShowTab(tabKey)
	createList()
	ensureWatch()
	list:Show()
	if list.Raise then list:Raise() end
	selectTab(tabKey)
	BestCraftsList.UpdateTab()
end

function BestCraftsList.Show(skillLine)
	createList()
	ensureWatch()
	local can = canShow()
	local openProf = (can or ns.Blizzard.IsOwnProfession()) and ns.Blizzard.ShownBaseProfession() or nil
	if skillLine then
		ns.db.bestAllCharacters = false
		if ns.BestCrafts.Select then ns.BestCrafts.Select(skillLine) end
	elseif openProf then
		local current = activeViewInfo()
		if not (current and current.allMine) and ns.BestCrafts.Select then
			ns.BestCrafts.Select(openProf)
		end
	elseif ns.BestCrafts.View and not ns.BestCrafts.View() then
		local picked = pickDefaultProfession()
		if picked then ns.BestCrafts.Select(picked.professionID, picked.skillLine, picked.name) end
	end
	wantOpen, openFor = true, openProf
	if activeTab ~= "myCrafts" then
		local prev = activeTab
		activeTab = "myCrafts"
		if myCraftsPane then myCraftsPane:Show() end
		if allRecipesPane then allRecipesPane:Hide() end
		BestCraftsList.SetInsetTop(C.INSET_TOP)
		syncTabButtons()
		if prev == "allRecipes" and ns.AllRecipesWindow and ns.AllRecipesWindow.OnTabDeactivated then
			ns.AllRecipesWindow.OnTabDeactivated()
		end
	end
	list:Show()
	if list.Raise then list:Raise() end
	BestCraftsList.UpdateTab()
	local active = activeViewInfo()
	if can and (not active or active.allMine or not active.baseProfessionID or active.baseProfessionID == openProf) then
		ns.BestCrafts.Scan()
	end
	BestCraftsList.Render()
	local text = ns.Reminder.BestCraftsNotice()
	if text then showNotice(text) end
	return true
end

function BestCraftsList.Toggle(skillLine)
	if list and list:IsShown() and activeTab == "myCrafts" and not skillLine then
		BestCraftsList.Hide()
	else
		BestCraftsList.Show(skillLine)
	end
end

-- Opens Best crafts and puts `query` in the search box. `scope` is
-- "all_mine" (default: all of this character's scanned professions),
-- "current" (only the open profession), or "all_chars" (every character).
function BestCraftsList.SearchFor(query, scope)
	createList()
	ensureWatch()
	local openProf = canShow() and ns.Blizzard.ShownBaseProfession() or nil
	if scope == "current" or scope == false then
		ns.db.bestAllCharacters = false
		BestCraftsList.Show(openProf)
	elseif scope == "all_chars" then
		ns.db.bestAllCharacters = true
		BestCraftsList.Show()
	else
		ns.db.bestAllCharacters = false
		BestCraftsList.Show(ns.BestCrafts.ALL_MINE or openProf)
	end
	if list and list.Search then
		list.Search:SetText(query or "")
		if list.Search.ClearFocus then list.Search:ClearFocus() end
	end
	BestCraftsList.Render()
end

local itemBestButton, itemSearchButton, updateItemButton

-- Lights the side button or not, and keeps the Craftonomics logo intact (Retail's
-- LargeSideTabButtonTemplate blanks its icon and size when toggled).
local function lightSideTab(tab, lit)
	if not tab then return end
	if tab.SetChecked then tab:SetChecked(lit) end
	if not tab.Icon then return end
	tab.Icon:SetTexture(C.SIDE_TAB_ICON)
	if tab.SetFillToInterior then
		tab:SetFillToInterior(true)
	elseif tab.Icon.SetSize then
		tab.Icon:SetSize(C.SIDE_TAB_ICON_SIZE, C.SIDE_TAB_ICON_SIZE)
	end
end

local function professionsSideBar()
	local bar = _G.ProfessionsFrameTabSideBar
	if type(bar) == "table" and type(bar.Tabs) == "table" then return bar, tIndexOf(bar.Tabs, listTab) end
end

local function placeRetailSideTab()
	if not (listTab and ProfessionsFrame) then return end
	local parent, above = ProfessionsFrame, nil
	pcall(function()
		local bar, mine = professionsSideBar()
		if not bar then return end
		if not mine then
			bar.Tabs[#bar.Tabs + 1] = listTab
			mine = #bar.Tabs
		end
		parent, above = bar, mine > 1 and bar.Tabs[mine - 1] or nil
	end)
	if listTab.sideParent == parent and listTab.before == above then return end
	if listTab.SetParent and listTab.sideParent ~= parent then pcall(listTab.SetParent, listTab, parent) end
	listTab:ClearAllPoints()
	if above then
		listTab:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -C.SIDE_TAB_GAP)
	else
		listTab:SetPoint("TOPLEFT", parent, "TOPRIGHT", C.SIDE_TAB_X, C.SIDE_TAB_Y)
	end
	listTab.sideParent, listTab.before = parent, above
end

-- Shows the tab with the profession's own tabs, selected while the window is open,
-- and the panel's Ledger button on the crafting page and your crafting orders.
function BestCraftsList.UpdateTab()
	if not listTab then return end
	local page = ns.Blizzard.ActivePage()
	local own = ns.Blizzard.IsOwnProfession()
	ledgerButton:SetShown((page == "craft" and canShow()) or (page == "order" and own))
	if updateItemButton then updateItemButton() end
	local open = list ~= nil and list:IsShown()
	if listTab.retailSide then
		listTab:SetShown(own)
		if listTab.checked ~= open then listTab.checked = open end
		lightSideTab(listTab, open)
		placeRetailSideTab()
		return
	end
	if listTab.side then
		listTab:SetShown(canShow())
		if listTab.checked ~= open then
			listTab.checked = open
			lightSideTab(listTab, open)
		end
		local above = ns.Blizzard.LastSideTab(listTab)
		if listTab.before ~= above and above then
			local prev = listTab.before
			listTab:ClearAllPoints()
			if pcall(listTab.SetPoint, listTab, "TOPLEFT", above, "BOTTOMLEFT", 0, -C.SIDE_TAB_GAP) then
				listTab.before = above
			elseif prev and prev ~= above then
				pcall(listTab.SetPoint, listTab, "TOPLEFT", prev, "BOTTOMLEFT", 0, -C.SIDE_TAB_GAP)
			elseif ProfessionsFrame and ProfessionsFrame.ProfessionsOverviewTab then
				pcall(listTab.SetPoint, listTab, "TOPLEFT", ProfessionsFrame.ProfessionsOverviewTab, "BOTTOMLEFT", 0, -C.SIDE_TAB_GAP)
			end
		end
		return
	end
end

-- The room the panel's first row leaves for the button.
function BestCraftsList.HeaderSpace()
	return ledgerButton and ledgerButton:IsShown() and (ledgerButton:GetWidth() + C.LEDGER_GAP) or 0
end

function BestCraftsList.IsShown()
	return list ~= nil and list:IsVisible()
end

-- Closes the window, as you asked: the X button, Escape, the tab, the minimap button.
function BestCraftsList.Hide()
	if not list then return end
	wantOpen = false
	list:Hide()
	GameTooltip:Hide()
	BestCraftsList.UpdateTab()
end

-- Scans the newly opened profession once it finishes loading, while the window is open.
local function rescanSoon()
	local tries = 0
	local function try()
		if not wantOpen or not (list and list:IsShown()) then return end
		if canShow() then
			openFor = ns.Blizzard.ShownBaseProfession()
			local active = activeViewInfo()
			if not ns.db.bestAllCharacters and not (active and active.allMine) and ns.BestCrafts.Select then
				ns.BestCrafts.Select(openFor)
			end
			ns.BestCrafts.Scan()
			BestCraftsList.Render()
			BestCraftsList.UpdateTab()
			return
		end
		tries = tries + 1
		if tries < C.REOPEN_TRIES then C_Timer.After(C.OPEN_RETRY, try) end
	end
	C_Timer.After(0, try)
end

-- The tab, from any page of the profession window: toggles the window.
local function openFromTab()
	if list and list:IsShown() then
		BestCraftsList.Hide()
		return
	end
	BestCraftsList.Show()
end

-- The crafting page showed another recipe. Switching to another profession
-- rescans the new profession while keeping the standalone window open; picking a
-- recipe in the same profession leaves the list open side-by-side.
local function selectedItemName()
	local form = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
	local info = form and form.GetRecipeInfo and form:GetRecipeInfo()
	if not (info and info.recipeID) then return end
	local schem = C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic and C_TradeSkillUI.GetRecipeSchematic(info.recipeID, false)
	local itemID = schem and schem.outputItemID
	local name = (itemID and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID))
		or (itemID and C_Item.GetItemInfo and C_Item.GetItemInfo(itemID))
		or info.name
	if type(name) == "string" and name ~= "" then return name end
end

local function auctionatorCraftingButtonOn()
	local auct = _G.Auctionator
	if not auct then return false end
	if auct.Config and auct.Config.Get and auct.Config.Options and auct.Config.Options.CRAFTING_INFO_SHOW then
		local ok, shown = pcall(auct.Config.Get, auct.Config.Options.CRAFTING_INFO_SHOW)
		if ok then return shown == true end
	end
	return true
end

local function collectCraftingPageSearchEntries()
	local form = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
	local info = form and form.GetRecipeInfo and form:GetRecipeInfo()
	if not (info and info.recipeID) then return nil end
	local entries, seen = {}, {}
	local function add(id, qty, isOutput)
		if type(id) == "number" and id > 0 and not seen[id] then
			seen[id] = true
			entries[#entries + 1] = { itemID = id, qty = math.max(tonumber(qty) or 1, 1), isOutput = isOutput == true }
		end
	end
	local raw = ns.Blizzard and ns.Blizzard.ReadCraftingPage and ns.Blizzard.ReadCraftingPage()
	local model = raw and ns.Model and ns.Model.Build and ns.Model.Build(raw)
	if model then
		local outID = model.outputItemID or (ns.EnchantScrolls and ns.EnchantScrolls.ForRecipe and ns.EnchantScrolls.ForRecipe(info.recipeID))
		add(outID, 1, true)
		for _, mat in ipairs(model.materials or {}) do
			add(mat.itemID, mat.qty or 1, false)
		end
	else
		local schem = C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic and C_TradeSkillUI.GetRecipeSchematic(info.recipeID, false)
		local outID = (schem and schem.outputItemID)
			or (ns.EnchantScrolls and ns.EnchantScrolls.ForRecipe and ns.EnchantScrolls.ForRecipe(info.recipeID))
		add(outID, 1, true)
		for _, slot in ipairs((schem and schem.reagentSlotSchematics) or {}) do
			if slot.required ~= false and slot.reagents and slot.reagents[1] then
				add(slot.reagents[1].itemID, slot.quantityRequired or 1, false)
			end
		end
	end
	return entries, selectedItemName() or info.name
end

updateItemButton = function()
	if not itemBestButton then return end
	local form = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
	local name = form and form:IsVisible() and ns.Blizzard.IsOwnProfession() and selectedItemName() or nil
	itemBestButton:SetShown(name ~= nil)
	if itemSearchButton then
		local showSearch = name ~= nil
			and ns.AHTabs ~= nil and ns.AHTabs.IsActive ~= nil and ns.AHTabs.IsActive()
			and not auctionatorCraftingButtonOn()
		itemSearchButton:SetShown(showSearch)
	end
	if not name then return end
	itemBestButton:ClearAllPoints()
	if form.TrackRecipeCheckbox and form.TrackRecipeCheckbox:IsShown() then
		itemBestButton:SetPoint("RIGHT", form.TrackRecipeCheckbox, "LEFT", -10, 0)
	elseif form.FavoriteSearchButton and form.FavoriteSearchButton:IsShown() then
		itemBestButton:SetPoint("RIGHT", form.FavoriteSearchButton, "LEFT", -8, 0)
	else
		itemBestButton:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 18, 12)
	end
	if itemSearchButton and itemSearchButton:IsShown() then
		itemSearchButton:ClearAllPoints()
		itemSearchButton:SetPoint("RIGHT", itemBestButton, "LEFT", -6, 0)
	end
end
BestCraftsList.UpdateCraftingButtons = updateItemButton

local function onSelectRecipe()
	if list and list:IsShown() and canShow() and ns.Blizzard.ShownBaseProfession() ~= openFor then
		openFor = ns.Blizzard.ShownBaseProfession()
		local active = activeViewInfo()
		if not ns.db.bestAllCharacters and not (active and active.allMine) and ns.BestCrafts.Select then
			ns.BestCrafts.Select(openFor)
		end
		ns.BestCrafts.Scan()
		BestCraftsList.Render()
	end
	updateItemButton()
	C_Timer.After(0, updateItemButton)
end

-- The crafting page switched view, showed or hid: keep the panel's button and
-- tab state updated, and rescan if the window is open on a new profession.
local function onLayout()
	BestCraftsList.UpdateTab()
	C_Timer.After(0, updateItemButton)
	local frameShown = ns.Blizzard.IsLoaded() and ProfessionsFrame and ProfessionsFrame:IsShown()
	if list and list:IsShown() and wantOpen and frameShown and not canShow() then
		rescanSoon()
	elseif list and list:IsShown() and canShow() and ns.Blizzard.ShownBaseProfession() ~= openFor then
		openFor = ns.Blizzard.ShownBaseProfession()
		local active = activeViewInfo()
		if not ns.db.bestAllCharacters and not (active and active.allMine) and ns.BestCrafts.Select then
			ns.BestCrafts.Select(openFor)
		end
		ns.BestCrafts.Scan()
		BestCraftsList.Render()
	end
	ns.Panel.Refresh()
end

local function showTabTooltip(self)
	GameTooltip:SetOwner(self, self.side and "ANCHOR_RIGHT" or "ANCHOR_TOP")
	GameTooltip:SetText("Best crafts")
	GameTooltip:AddLine("Every recipe you know in this profession, in its own resizable window.", 1, 1, 1, true)
	GameTooltip:Show()
end

-- Side button on the profession window's right edge (Retail joins All The Things'
-- ProfessionsFrameTabSideBar when present; WoW Forever stacks under its profession tabs).
-- A click opens the Best crafts window, or closes it when it's open.
local function createSideTab(retail)
	listTab = CreateFrame("Frame", "CraftonomicsBestCraftsSideTab", ProfessionsFrame, "LargeSideTabButtonTemplate")
	listTab.side = true
	listTab.retailSide = retail == true
	listTab.tooltipText = "Best crafts"
	listTab.checked = false
	lightSideTab(listTab, false)
	listTab:Hide()
	local function onMouseUp(_, button, upInside)
		if button ~= "LeftButton" or upInside == false then return end
		if list and list:IsShown() then BestCraftsList.Hide() else openFromTab() end
		if retail then
			lightSideTab(listTab, list ~= nil and list:IsShown())
			C_Timer.After(0, function()
				lightSideTab(listTab, list ~= nil and list:IsShown())
			end)
		end
	end
	if listTab.SetCustomOnMouseUpHandler then
		listTab:SetCustomOnMouseUpHandler(onMouseUp)
	else
		listTab:SetScript("OnMouseUp", onMouseUp)
	end
	listTab:SetScript("OnEnter", showTabTooltip)
	listTab:SetScript("OnLeave", GameTooltip_Hide)
	if retail then
		if ns.Blizzard.WatchTabs then ns.Blizzard.WatchTabs(BestCraftsList.UpdateTab, BestCraftsList.UpdateTab) end
		if ProfessionsFrame and ProfessionsFrame.HookScript then
			ProfessionsFrame:HookScript("OnShow", function()
				BestCraftsList.UpdateTab()
				C_Timer.After(C.SIDE_TAB_RECHECK, BestCraftsList.UpdateTab)
			end)
		end
		C_Timer.After(C.SIDE_TAB_RECHECK, BestCraftsList.UpdateTab)
	else
		ns.Blizzard.WatchSideTabs(rescanSoon, BestCraftsList.UpdateTab)
	end
end

-- The tab on the profession window's right side.
local function createTab()
	createSideTab(ns.Blizzard.HasTabBar())
end

-- The button at the top of the panel, left of its gear.
local function createLedgerButton()
	local panel = ns.Panel.Frame()
	ledgerButton = CreateFrame("Button", nil, panel)
	ledgerButton:SetSize(C.LEDGER_SIZE, C.LEDGER_SIZE)
	ledgerButton:SetPoint("TOPRIGHT", -C.LEDGER_RIGHT, -C.LEDGER_TOP)
	ledgerButton:SetFrameLevel(panel:GetFrameLevel() + 5)
	ledgerButton:SetNormalTexture(C.LEDGER_ICON)
	ledgerButton:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	ledgerButton:Hide()
	ledgerButton:SetScript("OnClick", ns.LedgerWindow.Toggle)
	ledgerButton:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Ledger")
		GameTooltip:AddLine("What you crafted, what sold, and how it compared with the forecast.", 1, 1, 1, true)
		GameTooltip:AddLine(Color("simulated", "Click: open the Ledger"))
		GameTooltip:Show()
	end)
	ledgerButton:SetScript("OnLeave", GameTooltip_Hide)
end

-- Button on Blizzard's recipe form: opens Best crafts pre-filtered for the selected item.
local function createItemBestButton()
	local form = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
	if not form then return end
	itemBestButton = CreateFrame("Button", "CraftonomicsItemBestCraftsButton", form, "UIPanelButtonTemplate")
	itemBestButton:SetText("Best crafts")
	itemBestButton:SetSize(math.max(88, itemBestButton:GetFontString():GetUnboundedStringWidth() + 22), 22)
	itemBestButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	itemBestButton:SetScript("OnClick", function(_, mouseButton)
		local name = selectedItemName()
		if name then BestCraftsList.SearchFor(name, mouseButton == "RightButton" and "current" or "all_mine") end
	end)
	itemBestButton:SetScript("OnEnter", function(self)
		local name = selectedItemName()
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Best crafts for " .. (name or "this item"))
		GameTooltip:AddLine("Opens Best crafts across all of your professions and searches for recipes that make or use this item.",
			1, 1, 1, true)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(Color("simulated", "Click: search all my professions"))
		GameTooltip:AddLine(Color("simulated", "Right-click: search this profession only"))
		GameTooltip:Show()
	end)
	itemBestButton:SetScript("OnLeave", GameTooltip_Hide)
	itemBestButton:Hide()

	itemSearchButton = CreateFrame("Button", "CraftonomicsCraftingAHSearchButton", form, "UIPanelButtonTemplate")
	itemSearchButton:SetSize(24, 22)
	local searchIcon = itemSearchButton:CreateTexture(nil, "ARTWORK")
	searchIcon:SetSize(14, 14)
	searchIcon:SetPoint("CENTER", 0, 0)
	searchIcon:SetTexture(C.SEARCH_ICON)
	searchIcon:SetVertexColor(1, 0.88, 0.45)
	itemSearchButton:SetScript("OnClick", function()
		local entries, label = collectCraftingPageSearchEntries()
		if not (entries and #entries > 0) then return end
		if ns.Shopping and ns.Shopping.SearchRecipe then
			local ok, problem = ns.Shopping.SearchRecipe(entries, label)
			if not ok and problem and ns.Shopping.Say then
				ns.Shopping.Say(Color("warning", problem))
			end
		end
	end)
	itemSearchButton:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Search AH")
		GameTooltip:AddLine("Creates a temporary shopping list with this item and its materials in Craftonomics' Shopping tab and refreshes live prices.",
			1, 1, 1, true)
		GameTooltip:Show()
	end)
	itemSearchButton:SetScript("OnLeave", GameTooltip_Hide)
	itemSearchButton:Hide()
end

-- Attaches the profession window tab, panel button, and crafting-page hooks once Blizzard_Professions loads.
function BestCraftsList.Init()
	if attached or not (ns.Blizzard.IsLoaded() and ns.Panel.Frame()) then return end
	attached = true
	createList()
	ensureWatch()
	createTab()
	createLedgerButton()
	createItemBestButton()
	BestCraftsList.UpdateTab()
	updateItemButton()
	ns.Blizzard.WatchCraftingPage(onSelectRecipe, onLayout)
	ns.Panel.Refresh()
end
