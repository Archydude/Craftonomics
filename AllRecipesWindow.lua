-- Craftonomics: the All recipes window. Every profession's recipes with what a
-- craft would make at today's prices and how the item sells, whether or not a
-- character of yours knows the recipe (see AllRecipes.lua). On WoW Forever an
-- enchant, which makes nothing to sell, is listed with what its materials cost.
-- On Retail it lists one expansion at a time, at the rank you pick. Its View
-- dropdown shows the same recipes as a heatmap instead (see Heatmap.lua): the
-- items they make, or the materials they take.
local _, ns = ...

local AllRecipesWindow = {}
ns.AllRecipesWindow = AllRecipesWindow

local Color, Money = ns.Color, ns.Format.Money
local format = string.format

local WIDTH, HEIGHT = 1040, 640
local SIDE = 12             -- window edge to its content
local FILTERS_TOP = 30      -- window top to the search box and the profession filter
local INSET_TOP = 62        -- window top to the list's box
local INSET_PAD = 8         -- that box's edge to what's in it
local SCROLLBAR_ROOM = 20
local HEADER_HEIGHT = 22
local ROW_HEIGHT = 24
local ICON_SIZE = 20
local CELL_GAP = 8
local SORT_ARROW_ATLAS = "auctionhouse-ui-sortarrow"
local SORT_ARROW_FILE = "Interface\\Buttons\\UI-SortArrow"
local SORT_ARROW_SIZE = 10
local INFO_ICON = "Interface\\Common\\help-i"
local REFRESH_DELAY = 0.2   -- redraws are batched this long
local PRICING = "Pricing every recipe... %d%%"
local NO_PRICES = "None of these recipes' items or materials has a price yet.\nPrices: %s"
local NO_MATCH = "Nothing matches the search and the filters."
local NO_TREND = "The heatmap needs TSM, or auction house price history from Auctionator or Craftonomics' scan "
	.. "(at least 3 days of scans)."
local NO_TILES = "TSM has no trend or no sales for any of these."
local NO_TILES_HISTORY = "None of these have enough scan history or current listings yet (at least 3 days of scans are needed)."
local VIEW_WIDTH = 210      -- the View dropdown: room for "Heatmap: crafted items"
-- What the window can show (ns.db.recipesView).
local VIEWS = {
	{ "list", "List" },
	{ "crafted", "Heatmap: crafted items" },
	{ "materials", "Heatmap: materials" },
}
local CHECK_SIZE = 24       -- the Only profitable checkbox
local FILTERS_BUTTON_WIDTH = 96 -- the Filters button: room for "Filters (3)"
local FILTERS_WIDTH = 340  -- the box of filters the button opens,
local FILTERS_PAD = 12      -- its edge to what's in it,
local FILTER_LINE = 30      -- from one of its lines to the next,
local FILTERS_HEIGHT = 2 * FILTERS_PAD + 4 * FILTER_LINE + 28 -- its four lines and the Clear button
local FILTER_BOX_X = 118    -- where its number boxes start, right of their names
local RATE_BOX_WIDTH = 36   -- a sale rate box: up to "100"
local GOLD_BOX_WIDTH = 56   -- the lowest net profit's gold box,
local COIN_BOX_WIDTH = 30   -- and its silver and copper boxes
local FILTERS_BACKDROP = {
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
}
local HOW = "Every recipe is priced as if you bought all its materials and sold what one craft makes, at "
	.. "today's prices, whether or not one of your characters knows it.\n\n"
	.. (ns.QUALITY_CRAFTING
		and "Nobody's skill is there to say which rank a craft would come out at, so you pick: the highest rank "
			.. "with the best materials, or the lowest rank with the cheapest. A skilled crafter often reaches the "
			.. "highest rank with cheaper materials than that. Multicraft, resourcefulness and concentration aren't "
			.. "counted. An enchant is priced as the scroll it makes.\n\n"
		or "An enchant makes nothing to sell: it's listed with what its materials cost.\n\n")
	.. "Left out: items that are bound when picked up, and items with no auction price. A recipe that makes a "
	.. "varying number of items counts the average."
-- Retail: the ranks recipes can be priced at (ns.db.recipesRank).
local RANK_CHOICES = {
	{ "highest", "Highest rank, best materials" },
	{ "lowest", "Lowest rank, cheapest materials" },
}
local function heatmapHow()
	local tsm = ns.Prices.TrendSource() == "tsm"
	return "Every tile is an item: one the recipes make, or one of their materials. The search, the "
		.. "profession and the filters decide which recipes count, as in the list.\n\n"
		.. "Color: " .. (tsm and "TSM's trend" or "the price trend") .. ", how far the item's market value"
		.. (ns.QUALITY_CRAFTING and "" or " on your realm") .. " is from its historical price. Red is "
		.. "below it, green above, strongest from 50%.\n\n"
		.. (tsm
			and ("Size: the gold of the item sold in a day, which is TSM's sold per day times its market value."
				.. (ns.QUALITY_CRAFTING and "" or " On WoW Forever TSM counts the sales of your whole region.")
				.. "\n\nCrafted items are grouped by profession, materials by what kind of item they are. Items too small "
				.. "for a tile of their own share one, and an item TSM lacks the trend or the sales of is left out.")
			or ("Size: the gold value currently listed on the auction house (how many are listed times market value).\n\n"
				.. "Crafted items are grouped by profession, materials by what kind of item they are. Items too small "
				.. "for a tile of their own share one, and an item without at least 3 days of scans or current listings "
				.. "is left out."))
end
local EXPANSION_WIDTH = 185 -- the expansion dropdown: room for "Wrath of the Lich King"
local RANK_WIDTH = 245      -- the rank dropdown: room for "Lowest rank, cheapest materials"
local TWO_ROW_WIDTH = 1140  -- Retail: split top bar onto two rows below this window width so controls never overlap
local ROW2_OFFSET = 28      -- vertical gap between row 1 and row 2 of the top bar
local COLUMNS_BUTTON_WIDTH = 84
local COLUMNS_BOX_WIDTH = 196
local COLUMN_ROW_HEIGHT = 22
local AH_SEARCH_SIZE = 16
local AH_SEARCH_WIDTH = 22
local AH_SEARCH_ICON = "Interface\\Common\\UI-Searchbox-Icon"

local frame, pane, inset, host, scrollBox, scrollView, headerBar, footer, empty, searchBox, professionDropdown
local expansionDropdown, rankDropdown -- Retail only
local viewDropdown, heatmap -- the View dropdown, and the heatmap it switches to (made when first shown)
local listParts = {}        -- what only shows with the list: its rows, scroll bar, bar behind headers, and Columns button
-- The Filters button beside the search box and the box it opens, with what's in
-- it: Only profitable, the lowest net profit's gold, silver and copper boxes,
-- the lowest and highest sale rate, and Sell to method.
local filtersButton, columnsButton, filtersBox, columnsBox, columnsTitle, profitableCheck, rateMinBox, rateMaxBox
local sellLabel
local sellChecks = {}
local columnsChecks = {}
local netBoxes = {}
local rateParts = {}   -- the sale rate's line: its boxes and the texts around them (only with TSM)
local filterBoxes = {} -- every number box, in the order Tab goes through them
local drawFilters      -- see The filters, below
local layoutToolbar    -- see The window, below
local headers = {}
local professionFilter -- a profession's ID, or nil for all
local MAX_SORTS = 3 -- how many columns the list sorts by at once
-- A sorted column's name, by its place in the sort: gold, light blue, light green.
local SORT_COLORS = { "heading", "secondSort", "thirdSort" }
-- { key, ascending } ...: the column the list sorts by, then the ones that settle
-- its ties, in order. Empty until the window first opens.
local sorts = {}
local columns = {} -- the columns that show right now (see shownColumns)
local refreshQueued = false

local function hostMetrics()
	if host and host.metrics then return host.metrics() end
	return {
		size = 12,
		scale = 1,
		rowHeight = ROW_HEIGHT,
		iconSize = ICON_SIZE,
		headerHeight = HEADER_HEIGHT,
		inlineIcon = 14,
	}
end

local function isActive()
	if not (frame and frame:IsShown()) then return false end
	if host and ns.BestCraftsList and ns.BestCraftsList.ActiveTab then
		return ns.BestCraftsList.ActiveTab() == "allRecipes"
	end
	return true
end

---------------------------------------------------------------------------
-- Columns: key, header, tip (what the header's tooltip says), width, sort (the
-- row's field it sorts by, or a function), text. The first is the name and takes
-- the room the others leave. left: its text starts at the left. ascending: the
-- first click sorts it A to Z. shown: a function that says whether it shows.
---------------------------------------------------------------------------

local function moneyOrDash(amount)
	return amount and Money(amount) or Color("muted", "-")
end

-- What the materials cost, in red: it's gold the craft takes from you.
local function costText(row)
	return row.cost and Color("loss", Money(row.cost)) or Color("muted", "-")
end

-- Green or red by the amount as it shows: a loss of under half a copper reads 0, in green.
local function netText(row)
	if not row.net then return Color("muted", "-") end
	local net = math.floor(row.net + 0.5)
	return Color(ns.AmountColor(net), Money(net))
end

-- The skill the recipe needs, in orange, or the skill where it turns yellow if no required skill is known.
local function skillText(row)
	if row.required then return ns.Skillups.Colored("orange", tostring(row.required)) end
	if row.yellow then return ns.Skillups.Colored("yellow", tostring(row.yellow)) end
	return Color("muted", "-")
end

local function soldText(row)
	local sold = row.soldPerDay
	return sold and ns.Format.SoldPerDay(sold) or Color("muted", "-")
end

local function returnOf(row)
	return ns.Format.ReturnShare(row.net, row.cost)
end

local function goldPerDayOf(row)
	if not (row.net and row.net > 0 and row.soldPerDay and row.soldPerDay > 0) then return nil end
	return (row.net / (row.made or 1)) * row.soldPerDay
end

local function dailyText(amount)
	local gold = math.floor(math.abs(amount) / 10000 + 0.5)
	if gold < 1 then return Color("profit", "+" .. Money(amount)) end
	return Color("profit", "+" .. GetMoneyString(gold * 10000, true))
end

local function trendOf(row)
	if not (row.market and row.historical and row.historical > 0) then return nil end
	return math.floor((row.market - row.historical) * 100 / row.historical + 0.5)
end

local function listedOf(row)
	if row.listed == nil and row.link and ns.Prices.Listed then
		row.listed = ns.Prices.Listed(row.link) or false
	end
	return row.listed or nil
end

local function expectedDepositOf(row)
	if row.expectedDeposit and row.expectedDeposit > 0 then return row.expectedDeposit end
	if row.cachedExpectedDeposit == nil and row.itemID and ns.Prices.ExpectedDepositFee then
		local fee = ns.Prices.ExpectedDepositFee(row.link, row.itemID, row.made)
		row.cachedExpectedDeposit = fee ~= nil and fee or false
	end
	return row.cachedExpectedDeposit ~= false and row.cachedExpectedDeposit or nil
end

local function sellMethodOf(row)
	if row.disposal and row.disposal.method then return row.disposal.method end
	if row.soldToDisenchant then return "disenchant" end
	if row.soldToVendor then return "vendor" end
	if row.gross then return "ah" end
	return nil
end

local function effectiveSaleRateOf(row)
	local m = sellMethodOf(row)
	if m == "vendor" or m == "disenchant" then return 1 end
	return row.saleRate
end

local function sellMethodRank(row)
	local m = sellMethodOf(row)
	return m and ns.CraftMetrics and ns.CraftMetrics.DisposalRank(m) or nil
end

local function sellMethodText(row)
	local m = sellMethodOf(row)
	local icon = m and ns.CraftMetrics and ns.CraftMetrics.DisposalIcon(m, hostMetrics().inlineIcon)
	return icon or Color("muted", "-")
end

local function profitPerSecText(row)
	if not (row.profitPerSec and ns.CraftMetrics) then return Color("muted", "-") end
	return Color(ns.AmountColor(row.profitPerSec),
		ns.CraftMetrics.FormatPerSec(row.profitPerSec, ns.QUALITY_CRAFTING))
end

local function stationOf(row)
	return row and row.recipeID and ns.CraftMetrics and ns.CraftMetrics.Station and ns.CraftMetrics.Station(row.recipeID) or nil
end

local function stationSort(row)
	local s = stationOf(row)
	return s and s:lower() or nil
end

local function stationText(row)
	local s = stationOf(row)
	if not s then return Color("muted", "-") end
	return ns.CraftMetrics and ns.CraftMetrics.StationText(s, hostMetrics().inlineIcon) or s
end

local function grossTip()
	if ns.db.subtractExpectedDeposit or ns.db.vendorFloor ~= false then
		return "What the items one craft makes sell for after enabled fees (or at vendor sell price if that pays more)."
	end
	return ns.db.ahCut
		and format("What the items one craft makes sell for, after the %d%% auction house cut.", ns.AH_CUT * 100)
		or "What the items one craft makes sell for."
end

local COLUMNS = {
	{ key = "name", header = "Item", fixed = true, tip = "What the recipe makes, with how many when one craft makes more than one. "
		.. "An enchant goes by its own name.",
		sort = function(row) return row.name:lower() end, ascending = true },
	{ key = "profession", header = "Profession", tip = "The profession the recipe belongs to.", width = 104,
		sort = "profession", left = true, ascending = true, text = function(row) return row.profession end },
	{ key = "station", header = "Station", width = 132, left = true, ascending = true, offByDefault = true,
		shown = function() return ns.CraftMetrics ~= nil end,
		sort = stationSort, text = stationText,
		tip = "Crafting station or location the recipe requires (such as Cooking Fire, Anvil, Forge, Fermenter, or a profession table). Excludes tools carried in your bags; shows - when craftable anywhere." },
	{ key = "skill", header = "Skill", width = 44, sort = "skill", ascending = true, text = skillText,
		shown = function() return not ns.QUALITY_CRAFTING end, -- Retail's recipes don't go by a skill number
		tip = "The profession skill the recipe needs, in orange.\n\n"
			.. "When a recipe has no required skill in the data, it shows the skill where it turns yellow, "
			.. "in yellow: you can learn it by then, often a little sooner." },
	{ key = "each", header = "Sale Each", width = 90, goldWidth = 72, foreverWidth = 74, sort = "each", offByDefault = true,
		tip = "What one of the item sells for on the auction house, before fees. Useful for recipes that make more than one item per craft.",
		text = function(row) return moneyOrDash(row.each) end },
	{ key = "market", header = "Market Value", shortHeader = "Market", width = 90, goldWidth = 72, foreverWidth = 74, sort = "market",
		shown = ns.Prices.HasTrend, offByDefault = true,
		tip = "14-day outlier-trimmed market value per item (TSM Market Value, or Auctionator / Craftonomics scan history). Compare against Sale Each to spot temporary spikes.",
		text = function(row) return moneyOrDash(row.market) end },
	{ key = "cost", header = "Materials", width = 92, goldWidth = 72, foreverWidth = 74, sort = "cost",
		tip = "What the materials for one craft cost to buy: at a vendor when one sells them, otherwise on the "
			.. "auction house. In red, since it's gold the craft takes from you. A dash when one of them has no price.",
		text = costText },
	{ key = "gross", header = "Gross Profit", shortHeader = "Gross", width = 92, goldWidth = 70, foreverWidth = 74, sort = "gross", tip = grossTip,
		text = function(row) return moneyOrDash(row.gross) end },
	{ key = "net", header = "Net Profit", shortHeader = "Profit", fixed = true, width = 92, goldWidth = 70, foreverWidth = 74, sort = "net",
		tip = "Gross Profit minus Materials.", text = netText },
	{ key = "sellMethod", header = "Sell", width = 32, center = true, sort = sellMethodRank,
		shown = function() return ns.CraftMetrics ~= nil end,
		tip = "Recommended disposal method: Auction House, Vendor, or Disenchant (whichever pays most after fees).",
		text = sellMethodText },
	{ key = "profitPerSec", header = "Profit/s", width = 92, goldWidth = 68, foreverWidth = 92, sort = "profitPerSec", offByDefault = true,
		shown = function() return ns.CraftMetrics ~= nil end,
		tip = "Net Profit divided by crafting time in seconds (including Disenchant cast time when Disenchant is recommended).",
		text = profitPerSecText },
	{ key = "returns", header = "Return", width = 58, sort = returnOf, offByDefault = true,
		tip = "Net Profit as a share of Materials cost: +25% means every 100 gold of materials makes 25 gold.",
		text = function(row)
			local s = returnOf(row)
			return s and ns.Format.Return(s) or Color("muted", "-")
		end },
	{ key = "goldPerDay", header = "Gold/day", width = 74, sort = goldPerDayOf, shown = ns.Prices.HasTSM, offByDefault = true,
		tip = "Roughly what this recipe could make in a day: Net Profit per item times TSM Sold per Day. For comparing recipes, not a promise.",
		text = function(row)
			local d = goldPerDayOf(row)
			return d and dailyText(d) or Color("muted", "-")
		end },
	{ key = "expectedDeposit", header = "Exp. Deposit", shortHeader = "Deposit", width = 84, goldWidth = 68, foreverWidth = 72, sort = expectedDepositOf,
		shown = ns.Prices.HasSaleRate, offByDefault = true,
		tip = "Estimated auction house deposits lost across relistings per craft based on the item's sale rate and Expected deposit duration.",
		text = function(row)
			local d = expectedDepositOf(row)
			return d and Money(d) or Color("muted", "-")
		end },
	{ key = "trend", header = "Trend", width = 56, sort = trendOf, shown = ns.Prices.HasTrend, offByDefault = true,
		tip = "How far the item's market value is from its historical price: -20% means 20% below, +14% means 14% above.",
		text = function(row)
			local t = trendOf(row)
			return t and ns.Format.Trend(t) or Color("muted", "-")
		end },
	{ key = "vsMarket", header = "vs Mkt", width = 62, sort = "vsMarket", shown = ns.Prices.HasTrend, offByDefault = true,
		tip = "How far the current lowest auction sits from the 14-day Market Value: high positive numbers (+50%+) warn of temporary market spikes or resets.",
		text = function(row)
			return row.vsMarket and ns.Format.VsMarket(row.vsMarket) or Color("muted", "-")
		end },
	{ key = "listed", header = "Listed", width = 52, sort = listedOf, offByDefault = true,
		tip = "How many of this item were listed on the auction house in the last scan.",
		text = function(row)
			local n = listedOf(row)
			return n and BreakUpLargeNumbers(n) or Color("muted", "-")
		end },
	{ key = "saleRate", width = 68, sort = effectiveSaleRateOf, shown = ns.Prices.HasSaleRate,
		shortHeader = "Sale rate",
		header = function() return ns.Prices.SaleRateSource() == "tsm" and "TSM Sale Rate" or "Your Sale Rate" end,
		tip = function()
			if ns.Prices.SaleRateSource() == "tsm" then
				return "Of the auctions posted for this item, the share that sells, from TSM: a high rate means it sells, a "
					.. "low one that most expire. Recipes recommended for Vendor or Disenchant count as 100%."
			end
			return "Of your finished auctions for this item over the last 60 days, the share that sold "
				.. "(sold / (sold + expired), excluding cancelled auctions). Recipes recommended for Vendor or Disenchant count as 100%."
		end,
		text = function(row)
			local r = effectiveSaleRateOf(row)
			return r and ns.Format.SaleRate(r) or Color("muted", "-")
		end },
	{ key = "soldPerDay", header = "Sold per Day", shortHeader = "Sells/day", width = 72, sort = "soldPerDay", shown = ns.Prices.HasTSM,
		offByDefault = not ns.QUALITY_CRAFTING,
		tip = "How many of this item sell in a day, on average, from TSM.", text = soldText },
}

local function savedColumns()
	ns.db.recipesColumns = ns.db.recipesColumns or {}
	return ns.db.recipesColumns
end

local function columnAvailable(column)
	return not column.shown or column.shown()
end

local function columnChosen(column)
	if column.fixed then return true end
	local choice = savedColumns()[column.key]
	if choice ~= nil then return choice end
	return not column.offByDefault
end

local function optionalShownCount()
	local count = 0
	for _, column in ipairs(COLUMNS) do
		if not column.fixed and columnAvailable(column) and columnChosen(column) then
			count = count + 1
		end
	end
	return count
end

-- The columns that show right now (Item and Net Profit, plus any chosen optional columns).
local function shownColumns()
	local list = {}
	for _, column in ipairs(COLUMNS) do
		if columnAvailable(column) and columnChosen(column) then
			list[#list + 1] = column
		end
	end
	return list
end

-- Returns the ordered keys of currently visible columns.
function AllRecipesWindow.VisibleColumns()
	local keys = {}
	for _, column in ipairs(shownColumns()) do keys[#keys + 1] = column.key end
	return keys
end

local function ahOpen()
	return ns.AuctionSearch ~= nil and ns.AuctionSearch.IsOpen ~= nil and ns.AuctionSearch.IsOpen() == true
end

local function refreshRowPrices(row)
	if not (row and ns.Shopping and ns.Shopping.SearchRecipe) then return end
	local entries = {}
	if row.itemID and row.itemID > 0 then
		entries[#entries + 1] = { itemID = row.itemID, qty = 1, isOutput = true }
	end
	for _, material in ipairs(row.materials or {}) do
		if material.itemID then
			entries[#entries + 1] = { itemID = material.itemID, qty = math.max(material.qty or 1, 1) }
		end
	end
	local label = row.name or row.recipeName or "recipe"
	local ok, modeOrProblem = ns.Shopping.SearchRecipe(entries, label, function(cur, done)
		if not (footer and isActive()) then return end
		if done then
			footer:SetText(Color("good", format("Refreshed AH prices for %s (%d/%d found).", cur.label, cur.updated, cur.total)))
		else
			footer:SetText(Color("heading", format("Refreshing AH prices for %s... (%d/%d)", cur.label, cur.done, cur.total)))
		end
	end)
	if ok and modeOrProblem == "auctionator" and footer and isActive() then
		footer:SetText(Color("heading", format("Searching AH for %s + materials in Auctionator...", label)))
	elseif not ok and modeOrProblem and footer and isActive() then
		footer:SetText(Color("warning", modeOrProblem))
	end
end

-- Where each column sits in a row `width` wide; the name takes what the others
-- leave. Uses compact widths in whole-gold / Forever modes and proportionally
-- shrinks optional columns if many are enabled on a narrow window so nothing
-- ever overlaps the item icon or spills past the left border.
local function columnPlaces(width)
	local m = hostMetrics()
	local effectiveWidth = (width and width > 0) and width or (frame and frame.GetWidth and frame:GetWidth() > 0 and (frame:GetWidth() - 40)) or WIDTH
	local avail = effectiveWidth - 4 - (ahOpen() and AH_SEARCH_WIDTH or 0)
	local nameX = 4 + m.iconSize + 6
	local minName = math.floor(120 * m.scale + 0.5)
	local widths, totalCols = {}, 0
	for i = 2, #columns do
		local column = columns[i]
		local base = (not ns.QUALITY_CRAFTING and column.foreverWidth)
			or (ns.db.precision == "gold" and column.goldWidth) or column.width
		local w = math.floor(base * m.scale + 0.5)
		widths[i] = w
		totalCols = totalCols + w
	end
	local count = math.max(0, #columns - 1)
	local gaps = count * CELL_GAP
	local maxCols = math.max(80, avail - nameX - minName - gaps)
	if totalCols > maxCols and totalCols > 0 then
		local shrink = maxCols / totalCols
		for i = 2, #columns do
			widths[i] = math.max(24, math.floor(widths[i] * shrink))
		end
	end
	local places, right = {}, avail
	for i = #columns, 2, -1 do
		local colW = widths[i]
		places[i] = { x = right - colW, width = colW }
		right = right - colW - CELL_GAP
	end
	places[1] = { x = nameX, width = math.max(60, right - nameX) }
	return places
end

-- The column that shows right now with this key, or nil.
local function columnOf(key)
	for _, column in ipairs(columns) do
		if column.key == key then return column end
	end
end

-- The sorts in use, first to last: yours, without the columns that no longer
-- show, or to start with, what sells most (the most profit without TSM).
local function currentSorts()
	for i = #sorts, 1, -1 do
		if not columnOf(sorts[i].key) then table.remove(sorts, i) end
	end
	if #sorts == 0 then
		local key = ns.Prices.HasTSM() and columnOf("soldPerDay") and "soldPerDay" or "net"
		sorts[1] = { key = key, ascending = false }
	end
	return sorts
end

-- Where a column is in the sort (1 for the first), and its entry there, or nil.
local function sortPlace(key)
	for place, order in ipairs(currentSorts()) do
		if order.key == key then return place, order end
	end
end

-- A click sorts by that column alone, or reverses it. A shift-click (`chain`)
-- keeps the sort and adds the column after it, up to MAX_SORTS columns, or
-- reverses just that column when the list already sorts by it.
local function setSort(column, chain)
	local current = currentSorts()
	local place, order = sortPlace(column.key)
	if not chain then
		local ascending = column.ascending == true
		if place == 1 then ascending = not order.ascending end
		wipe(sorts)
		sorts[1] = { key = column.key, ascending = ascending }
	elseif order then
		order.ascending = not order.ascending
	else
		-- With the list full, it takes the last column's place.
		if #current >= MAX_SORTS then table.remove(current) end
		current[#current + 1] = { key = column.key, ascending = column.ascending == true }
	end
	AllRecipesWindow.Render()
end

local function sortRows(rows)
	-- What each sorted column reads from a row: its field, or a function.
	local chain = {}
	for i, order in ipairs(currentSorts()) do
		chain[i] = { read = columnOf(order.key).sort, ascending = order.ascending }
	end
	local function valueOf(read, row)
		if type(read) == "function" then return read(row) end
		return row[read]
	end
	table.sort(rows, function(a, b)
		for _, order in ipairs(chain) do
			local av, bv = valueOf(order.read, a), valueOf(order.read, b)
			-- Rows without the number go last, whichever way it sorts.
			if (av == nil) ~= (bv == nil) then return av ~= nil end
			if av ~= bv then
				if order.ascending then return av < bv end
				return av > bv
			end
		end
		if a.name ~= b.name then return a.name < b.name end
		return a.recipeID < b.recipeID
	end)
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

-- "Bronze Bar x2": the item, and how many when one craft makes more than one.
-- An enchant goes by its own name. On Retail the rank it's priced at follows.
local function nameText(row)
	if row.enchant then return row.name end
	local text = ns.Format.RarityColored(row.itemID, row.name)
	if row.rank then
		-- Asked once for each row; false when the game has no icon for it.
		if row.rankIcon == nil then row.rankIcon = ns.Blizzard.ItemQualityMarkup(row.recipeID, row.rank) or false end
		if row.rankIcon then text = text .. " " .. row.rankIcon end
	end
	if row.made == 1 then return text end
	return text .. " " .. Color("muted", "x" .. tostring(row.made))
end

local function addPair(left, right)
	GameTooltip:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
end

local function showRowTooltip(button)
	local row = button.row
	if not row then return end
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	local shownItem = false
	if not row.enchant then
		if row.link and GameTooltip.SetHyperlink and pcall(GameTooltip.SetHyperlink, GameTooltip, row.link) then
			shownItem = true
		elseif row.itemID and GameTooltip.SetItemByID and pcall(GameTooltip.SetItemByID, GameTooltip, row.itemID) then
			shownItem = true
		end
	end
	if shownItem then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Craftonomics", 1, 0.82, 0)
	else
		GameTooltip:SetText(row.enchant and row.name or ns.Format.RarityColored(row.itemID, row.name))
	end
	if row.recipeName and row.recipeName ~= row.name then
		GameTooltip:AddLine(format("%s (%s)", row.recipeName, row.profession), 1, 1, 1)
	else
		GameTooltip:AddLine(row.profession, 1, 1, 1)
	end
	if shownItem and row.made and row.made ~= 1 then
		GameTooltip:AddLine("Makes " .. tostring(row.made) .. "x", 1, 1, 1)
	end
	if row.rank then
		addPair("Priced at", (row.rankIcon or ("rank " .. row.rank))
			.. (row.highest and ", best materials" or ", cheapest materials"))
	end
	-- The skill it needs when the game says, then where it turns yellow, green and grey.
	if row.required then addPair("Skill needed", ns.Skillups.Colored("orange", tostring(row.required))) end
	local station = stationOf(row)
	if station then
		local text = ns.CraftMetrics and ns.CraftMetrics.StationText(station, 14) or station
		addPair("Station", text)
	end
	if row.yellow and row.grey then
		addPair("Turns yellow, green, grey at", format("%s  %s  %s", ns.Skillups.Colored("yellow", tostring(row.yellow)),
			ns.Skillups.Colored("green", tostring(math.floor((row.yellow + row.grey) / 2))),
			ns.Skillups.Colored("grey", tostring(row.grey))))
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Materials for one craft", 1, 0.82, 0)
	for _, material in ipairs(row.materials) do
		local price = ns.Prices.Buy(material.itemID)
		local bound = not price and ns.Prices and ns.Prices.IsBoundMaterial
			and ns.Prices.IsBoundMaterial(material.itemID)
		addPair(ns.Format.Item(material.itemID, material.qty),
			price and Money(price * material.qty)
			or (bound and Color("muted", "BoP") or Color("warning", "no price")))
	end
	GameTooltip:AddLine(" ")
	addPair("Materials", row.cost and costText(row) or Color("warning", "not all priced"))
	if row.enchant then
		GameTooltip:AddLine("An enchant makes nothing to sell.", 0.6, 0.6, 0.6, true)
		GameTooltip:Show()
		return
	end
	if row.soldToDisenchant then
		addPair(row.made == 1 and "Sells for (disenchant)" or format("Sells for (disenchant, %sx)", tostring(row.made)),
			Money(row.gross))
		if row.ahNet then
			addPair(Color("muted", "Auction house (after fees)"), Color("muted", Money(row.ahNet)))
		end
		if row.vendorProceeds then
			addPair(Color("muted", "Vendor"), Color("muted", Money(row.vendorProceeds)))
		end
	elseif row.soldToVendor then
		addPair(row.made == 1 and "Sells for (vendor)" or format("Sells for (vendor, %sx)", tostring(row.made)),
			Money(row.gross))
		if row.ahNet then
			addPair(Color("muted", "Auction house (after fees)"), Color("muted", Money(row.ahNet)))
		end
	else
		addPair(row.made == 1 and "Sells for" or format("Sells for (%s x %s)", tostring(row.made), Money(row.each)),
			Money(row.each * row.made))
		if row.ahCut and row.ahCut > 0 then
			addPair(format("Auction house cut (%d%%)", ns.AH_CUT * 100), Money(-row.ahCut))
		elseif not row.ahCut and ns.db.ahCut then
			addPair(format("Auction house cut (%d%%)", ns.AH_CUT * 100), Money(row.gross - row.each * row.made))
		end
		if row.expectedDeposit and row.expectedDeposit > 0 then
			addPair(format("Expected AH deposit (%s)", ns.AUCTION_DURATIONS[row.depositDuration] or ""),
				Money(-row.expectedDeposit))
		end
	end
	addPair("Gross Profit", Money(row.gross))
	addPair("Net Profit", netText(row))
	local disp = row.disposal
	if disp and ns.CraftMetrics then
		local icon = ns.CraftMetrics.DisposalIcon(disp.method, 14) or ""
		addPair("Recommended", (icon ~= "" and (icon .. " ") or "") .. (disp.label or ""))
		if disp.deValue and disp.method == "disenchant" and row.cost then
			local deProfit = disp.deValue - row.cost
			addPair(Color("muted", "  Disenchant value"), Money(disp.deValue) .. " "
				.. Color("muted", "(") .. Color(ns.AmountColor(deProfit), (deProfit > 0 and "+" or "") .. Money(deProfit))
				.. Color("muted", ")"))
		end
	end
	if row.craftTime and ns.CraftMetrics then
		local ct = row.craftTime
		local parts = { ns.CraftMetrics.FormatSeconds(ct.craft) .. " craft" }
		if (ct.disenchant or 0) > 0 then
			parts[#parts + 1] = ns.CraftMetrics.FormatSeconds(ct.disenchant) .. " DE"
		end
		local totalSecs = row.effectiveTime or ct.total
		local timeStr = ns.CraftMetrics.FormatSeconds(totalSecs)
		if #parts > 1 then timeStr = timeStr .. " " .. Color("muted", "(" .. table.concat(parts, " + ") .. ")") end
		addPair("Craft time", timeStr)
		if row.profitPerSec then
			addPair("Profit/sec", Color(ns.AmountColor(row.profitPerSec), ns.CraftMetrics.FormatPerSec(row.profitPerSec))
				.. " " .. Color("muted", "(" .. ns.CraftMetrics.FormatPerHour(row.profitPerSec) .. ")"))
		end
	end
	local dispMethod = sellMethodOf(row)
	if dispMethod == "vendor" or dispMethod == "disenchant" then
		local tag = dispMethod == "vendor" and "(Vendor)" or "(Disenchant)"
		addPair("Sale Rate", ns.Format.SaleRate(1) .. " " .. Color("muted", tag))
	elseif ns.Prices.HasSaleRate() then
		local tsm = (row.saleRateFrom or ns.Prices.SaleRateSource()) == "tsm"
		local label = tsm and "TSM Sale Rate" or "Your Sale Rate"
		local value = row.saleRate and ns.Format.SaleRate(row.saleRate) or Color("muted", "-")
		if row.saleRate and not tsm and row.saleRateSold and row.saleRateTotal then
			value = value .. " " .. Color("muted", format("(%d/%d)", row.saleRateSold, row.saleRateTotal))
		end
		addPair(label, value)
	end
	if ns.Prices.HasTSM() then addPair("Sold per Day", soldText(row)) end
	GameTooltip:Show()
end

local function createRow(button)
	button.cells = {}
	button:RegisterForClicks("RightButtonUp")
	local highlight = button:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	highlight:SetColorTexture(1, 1, 1, 0.08)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetSize(ICON_SIZE, ICON_SIZE)
	button.icon:SetPoint("LEFT", 4, 0)
	button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.stripe = button:CreateTexture(nil, "BACKGROUND")
	button.stripe:SetAllPoints()
	button.stripe:SetColorTexture(1, 1, 1, 0.035)
	local ahSearch = CreateFrame("Button", nil, button)
	ahSearch:SetSize(AH_SEARCH_SIZE, AH_SEARCH_SIZE)
	ahSearch:SetPoint("RIGHT", -3, 0)
	local searchIcon = ahSearch:CreateTexture(nil, "ARTWORK")
	searchIcon:SetAllPoints()
	searchIcon:SetTexture(AH_SEARCH_ICON)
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
	button:SetScript("OnClick", function(self, mouseButton)
		if mouseButton == "RightButton" and self.row and MenuUtil and MenuUtil.CreateContextMenu then
			GameTooltip:Hide()
			local row = self.row
			MenuUtil.CreateContextMenu(self, function(_, root)
				root:CreateTitle(row.name or row.recipeName or "?")
				if ns.Shopping and ns.Shopping.SearchRecipe then
					root:CreateButton("Search AH (item + materials)", function() refreshRowPrices(row) end):SetEnabled(ahOpen())
				end
			end)
		end
	end)
	button:SetScript("OnEnter", showRowTooltip)
	button:SetScript("OnLeave", GameTooltip_Hide)
end

local function cellOf(button, index)
	local cell = button.cells[index]
	if not cell then
		cell = button:CreateFontString(nil, "OVERLAY")
		cell:SetFontObject(host and host.rowFont or "GameFontHighlight")
		cell:SetWordWrap(false)
		button.cells[index] = cell
	end
	return cell
end

local function drawRow(button, row)
	if not button.cells then createRow(button) end
	local m = hostMetrics()
	button.row = row
	button.ahSearch.row = row
	button.ahSearch:SetShown(ahOpen())
	button.icon:SetSize(m.iconSize, m.iconSize)
	local places = columnPlaces(scrollBox:GetWidth())
	for i, cell in ipairs(button.cells) do cell:SetShown(i <= #columns) end
	for i, column in ipairs(columns) do
		local cell = cellOf(button, i)
		cell:Show()
		cell:ClearAllPoints()
		cell:SetPoint("LEFT", button, "LEFT", places[i].x, 0)
		cell:SetWidth(places[i].width)
		cell:SetJustifyH((i == 1 or column.left) and "LEFT" or (column.center and "CENTER" or "RIGHT"))
		cell:SetText(i == 1 and nameText(row) or column.text(row))
	end
	button.stripe:SetShown(row.stripe == true)
	button.icon:SetTexture(row.itemID and C_Item.GetItemIconByID(row.itemID) or ns.SCROLL_ICON)
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function showHeaderTip(header)
	local column = header.column
	if not column then return end
	GameTooltip:SetOwner(header, "ANCHOR_TOP")
	GameTooltip:SetText(type(column.header) == "function" and column.header() or column.header)
	GameTooltip:AddLine(type(column.tip) == "function" and column.tip() or column.tip, 1, 1, 1, true)
	GameTooltip:AddLine("Click to sort; click again to reverse.", 0.6, 0.6, 0.6)
	GameTooltip:AddLine(format("Shift-click: sort by this next, up to %d columns", MAX_SORTS), 0.6, 0.6, 0.6)
	GameTooltip:AddLine("Right-click: pick the columns", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

local function refreshColumnsBox()
	if not columnsBox then return end
	local count = optionalShownCount()
	columnsTitle:SetText(format("Columns (%d)", count))
	local rowIndex = 0
	for _, column in ipairs(COLUMNS) do
		if not column.fixed and columnAvailable(column) then
			rowIndex = rowIndex + 1
			local check = columnsChecks[rowIndex]
			if not check then
				check = CreateFrame("CheckButton", nil, columnsBox, "UICheckButtonTemplate")
				check:SetSize(CHECK_SIZE, CHECK_SIZE)
				if check.SetMotionScriptsWhileDisabled then check:SetMotionScriptsWhileDisabled(true) end
				check.label = columnsBox:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				check.label:SetPoint("LEFT", check, "RIGHT", 2, 0)
				check:SetScript("OnClick", function(self)
					local col = self.column
					if not col then return end
					local want = self:GetChecked() == true
					if want == not col.offByDefault then want = nil end
					savedColumns()[col.key] = want
					AllRecipesWindow.Render()
					refreshColumnsBox()
				end)
				check:SetScript("OnEnter", function(self)
					local col = self.column
					if not col then return end
					local tipTitle = type(col.header) == "function" and col.header() or col.header
					local tipText = type(col.tip) == "function" and col.tip() or col.tip
					GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
					GameTooltip:SetText(tipTitle)
					GameTooltip:AddLine(tipText or "", 1, 1, 1, true)
					GameTooltip:Show()
				end)
				check:SetScript("OnLeave", GameTooltip_Hide)
				columnsChecks[rowIndex] = check
			end
			local title = type(column.header) == "function" and column.header() or column.header
			local isOn = columnChosen(column)
			check.column = column
			check:ClearAllPoints()
			check:SetPoint("TOPLEFT", FILTERS_PAD - 4, -FILTERS_PAD - 20 - (rowIndex - 1) * COLUMN_ROW_HEIGHT)
			check:SetChecked(isOn)
			check:SetEnabled(true)
			check.label:SetText(title)
			check.label:SetTextColor(1, 1, 1)
			check:SetHitRectInsets(0, -(math.max(check.label:GetStringWidth(), 100) + 4), 0, 0)
			check:Show()
			check.label:Show()
		end
	end
	for i = rowIndex + 1, #columnsChecks do
		columnsChecks[i]:Hide()
		columnsChecks[i].label:Hide()
	end
	columnsBox:SetHeight(FILTERS_PAD + 22 + rowIndex * COLUMN_ROW_HEIGHT + 10 + 22 + FILTERS_PAD)
end

local function createColumnsBox()
	columnsBox = CreateFrame("Frame", nil, pane, "BackdropTemplate")
	columnsBox:SetSize(COLUMNS_BOX_WIDTH, 200)
	columnsBox:SetFrameStrata("DIALOG")
	columnsBox:SetBackdrop(FILTERS_BACKDROP)
	columnsBox:SetBackdropColor(0.05, 0.05, 0.05, 0.97)
	columnsBox:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
	columnsBox:EnableMouse(true)
	columnsBox:Hide()

	columnsTitle = columnsBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	columnsTitle:SetPoint("TOPLEFT", FILTERS_PAD, -FILTERS_PAD + 2)

	local reset = CreateFrame("Button", nil, columnsBox, "UIPanelButtonTemplate")
	reset:SetSize(124, 22)
	reset:SetPoint("BOTTOM", 0, 10)
	reset:SetText("Default columns")
	reset:SetScript("OnClick", function()
		wipe(savedColumns())
		AllRecipesWindow.Render()
		refreshColumnsBox()
	end)
end

local function openColumnsMenu(owner, toggle)
	GameTooltip:Hide()
	if not columnsBox then createColumnsBox() end
	if toggle and columnsBox:IsShown() and columnsBox.owner == owner then
		columnsBox:Hide()
		return
	end
	if filtersBox then filtersBox:Hide() end
	columnsBox.owner = owner
	columnsBox:ClearAllPoints()
	columnsBox:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
	refreshColumnsBox()
	columnsBox:Show()
end

local function createHeader()
	local header = CreateFrame("Button", nil, pane)
	header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	header.text = header:CreateFontString(nil, "OVERLAY")
	header.text:SetFontObject(host and host.headerFont or "GameFontHighlight")
	header.text:SetAllPoints()
	header.arrow = header:CreateTexture(nil, "OVERLAY")
	header.arrow:SetSize(SORT_ARROW_SIZE, SORT_ARROW_SIZE)
	if C_Texture.GetAtlasInfo(SORT_ARROW_ATLAS) then
		header.arrow:SetAtlas(SORT_ARROW_ATLAS)
	else
		header.arrow:SetTexture(SORT_ARROW_FILE)
	end
	header:SetScript("OnClick", function(self, mouseButton)
		if mouseButton == "RightButton" then return openColumnsMenu(self, true) end
		if columnsBox then columnsBox:Hide() end
		if self.column then setSort(self.column, IsShiftKeyDown()) end
	end)
	header:SetScript("OnEnter", showHeaderTip)
	header:SetScript("OnLeave", GameTooltip_Hide)
	return header
end

local function drawHeaders()
	local m = hostMetrics()
	local places = columnPlaces(scrollBox:GetWidth())
	for _, header in ipairs(headers) do header:Hide() end
	for i, column in ipairs(columns) do
		local header = headers[i]
		if not header then
			header = createHeader()
			headers[i] = header
		end
		local left = i == 1 or column.left
		header:ClearAllPoints()
		header:SetPoint("BOTTOMLEFT", scrollBox, "TOPLEFT", places[i].x, 0)
		header:SetSize(places[i].width, m.headerHeight)
		header.column = column
		header.text:SetJustifyH(left and "LEFT" or (column.center and "CENTER" or "RIGHT"))
		-- A sorted column's name is in the color of its place in the sort, with an arrow.
		local title = column.shortHeader or (type(column.header) == "function" and column.header() or column.header)
		local place, order = sortPlace(column.key)
		header.text:SetText(order and Color(SORT_COLORS[place], title) or title)
		header.arrow:SetShown(order ~= nil)
		if order then
			if order.ascending then header.arrow:SetTexCoord(0, 1, 1, 0) else header.arrow:SetTexCoord(0, 1, 0, 1) end
			header.arrow:ClearAllPoints()
			local textWidth = header.text:GetStringWidth()
			if left then
				header.arrow:SetPoint("LEFT", header, "LEFT", textWidth + 3, 0)
			else
				header.arrow:SetPoint("RIGHT", header, "RIGHT", -textWidth - 3, 0)
			end
		end
		header:Show()
	end
end

-- The recipes with a price, and the enchants, that the profession, the search and
-- the filters leave; how many recipes' items have no price at all; and whether
-- anything has a price. The search looks in the item's name, the recipe's, and the
-- names of its materials.
local function inView(rows)
	local search = searchBox:GetText():lower()
	local list, unpriced, anyPrice = {}, 0, false
	local profitable = ns.db.recipesProfitable
	-- The lowest net profit, in copper.
	local netMin = ns.db.recipesMinNet or nil
	-- The sale rate's bounds, in percent, only with TSM there to say the rate.
	local rated = ns.Prices.HasSaleRate()
	local rateMin, rateMax = rated and ns.db.recipesRateMin or nil, rated and ns.db.recipesRateMax or nil
	local sellFilter = ns.SellFilter and ns.SellFilter.Normalize(ns.db.recipesSellTo) or nil
	if ns.db.recipesSellTo and not sellFilter then ns.db.recipesSellTo = false end
	-- Whether the row passes Only profitable, the lowest net profit, the sale
	-- rate's bounds, and Sell to filter, by the numbers as the list shows them.
	local function passes(row)
		if profitable and not (row.net and row.net >= 0.5) then return false end
		if netMin and not (row.net and math.floor(row.net + 0.5) >= netMin) then return false end
		if rateMin or rateMax then
			local rate = effectiveSaleRateOf(row)
			if not rate then return false end
			local percent = math.floor(rate * 100 + 0.5)
			if (rateMin and percent < rateMin) or (rateMax and percent > rateMax) then return false end
		end
		if sellFilter and not ns.SellFilter.Matches(sellFilter, sellMethodOf(row)) then return false end
		return true
	end
	for _, row in ipairs(rows) do
		if row.each or row.cost then anyPrice = true end
		if not row.each and not row.enchant then
			unpriced = unpriced + 1
		elseif not passes(row) then
			-- filtered away
		elseif (not professionFilter or row.professionID == professionFilter)
			and (search == "" or row.name:lower():find(search, 1, true)
				or (row.recipeName and row.recipeName:lower():find(search, 1, true))
				or ns.AllRecipes.UsesMaterial(row, search)) then
			list[#list + 1] = row
		end
	end
	return list, unpriced, anyPrice
end

-- What TSM would add, for the footer; nil when TSM provides sale rate & sales.
local function tsmNote()
	if ns.Prices.SaleRateSource() == "tsm" then return end
	if ns.Prices.HasSaleRate() then
		return ns.Prices.HasTSM() and "TSM Sale Rate needs TSM on this character" or "Sold per Day needs TSM"
	end
	if ns.Prices.HasTSM() then return "TSM Sale Rate needs TSM on this character" end
	return "TSM Sale Rate and Sold per Day need TSM"
end

local function footerText(shown, priced, unpriced)
	local parts = { priced == shown and format("%s recipes", BreakUpLargeNumbers(shown))
		or format("%s of %s recipes", BreakUpLargeNumbers(shown), BreakUpLargeNumbers(priced)) }
	if unpriced > 0 then parts[#parts + 1] = format("%s more have no auction price", BreakUpLargeNumbers(unpriced)) end
	parts[#parts + 1] = "Prices: " .. ns.Prices.SourceLabel()
	parts[#parts + 1] = tsmNote()
	return Color("muted", table.concat(parts, " · "))
end

-- Shows `text` in place of the list or the heatmap.
local function showInstead(text)
	scrollBox:SetDataProvider(CreateDataProvider({}))
	ns.Heatmap.Hide()
	empty:SetText(text)
	empty:Show()
end

-- What the window shows: "list", or a heatmap of "crafted" items or of "materials".
local function currentView()
	local view = ns.db.recipesView
	return (view == "crafted" or view == "materials") and view or "list"
end

-- The heatmap in place of the list, filling the list's box.
local function heatmapSize()
	local w = (inset and inset:GetWidth() or (WIDTH - 2 * (SIDE - 4))) - 2 * INSET_PAD
	local h = (inset and inset:GetHeight() or (HEIGHT - INSET_TOP - 32)) - 2 * INSET_PAD
	return math.max(200, w), math.max(120, h)
end

local function createHeatmap()
	local w, h = heatmapSize()
	heatmap = ns.Heatmap.Create(pane, w, h, AllRecipesWindow.Render)
	heatmap:SetPoint("TOPLEFT", inset, "TOPLEFT", INSET_PAD, -INSET_PAD)
end

-- Draws the heatmap of the recipes in `list`, or says why there's none.
local function renderHeatmap(list, view, anyPrice)
	if not ns.Prices.HasTrend() then
		footer:SetText(Color("muted", "Prices: " .. ns.Prices.SourceLabel()))
		return showInstead(NO_TREND)
	end
	if not heatmap then
		createHeatmap()
	elseif ns.Heatmap.Resize then
		ns.Heatmap.Resize(heatmapSize())
	elseif heatmap.SetSize then
		heatmap:SetSize(heatmapSize())
	end
	local tsm = ns.Prices.TrendSource() == "tsm"
	local shown, left = ns.Heatmap.Draw(list, view)
	local parts = { format("%s %s", BreakUpLargeNumbers(shown), view == "materials" and "materials" or "items") }
	if left > 0 then
		parts[#parts + 1] = format(tsm and "%s more have no TSM trend or sales" or "%s more need more scan history or listings",
			BreakUpLargeNumbers(left))
	end
	parts[#parts + 1] = tsm and "Size: gold sold per day" or "Size: listed value on the auction house"
	footer:SetText(Color("muted", table.concat(parts, " · ")))
	if shown > 0 then
		empty:Hide()
	elseif #list == 0 then
		showInstead(anyPrice and NO_MATCH or format(NO_PRICES, ns.Prices.SourceLabel()))
	else
		showInstead(tsm and NO_TILES or NO_TILES_HISTORY)
	end
end

function AllRecipesWindow.Render()
	refreshQueued = false
	if not isActive() then return end
	layoutToolbar()
	if host and ns.BestCraftsList and ns.BestCraftsList.SetHostTitle then
		ns.BestCraftsList.SetHostTitle("All recipes")
	end
	local view = currentView()
	local listed = view == "list"
	for _, part in ipairs(listParts) do part:SetShown(listed) end
	columns = shownColumns()
	if listed then
		drawHeaders()
		if columnsBox and columnsBox:IsShown() then refreshColumnsBox() end
	else
		for _, header in ipairs(headers) do header:Hide() end
		if columnsBox then columnsBox:Hide() end
	end
	viewDropdown:GenerateMenu()
	professionDropdown:GenerateMenu()
	if expansionDropdown then
		expansionDropdown:GenerateMenu()
		rankDropdown:GenerateMenu()
	end
	drawFilters()
	local rows = ns.AllRecipes.Rows()
	if not rows then return end
	local list, unpriced, anyPrice = inView(rows)
	if not listed then return renderHeatmap(list, view, anyPrice) end
	ns.Heatmap.Hide()
	local priced = #rows - unpriced
	sortRows(list)
	for index, row in ipairs(list) do row.stripe = index % 2 == 0 end
	local ref = ns.PriceScan and ns.PriceScan.Refreshing and ns.PriceScan.Refreshing()
	footer:SetText(ref
		and Color("heading", format("Refreshing AH prices for %s... (%d/%d)", ref.label, ref.done, ref.total))
		or footerText(#list, priced, unpriced))
	if #list == 0 then
		showInstead(anyPrice and NO_MATCH or format(NO_PRICES, ns.Prices.SourceLabel()))
		return
	end
	empty:Hide()
	scrollBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
end

-- A redraw swaps the rows' frames, so it waits for a click or a menu in progress.
local function renderWhenIdle()
	if IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") or Menu.GetManager():GetOpenMenu() then
		C_Timer.After(REFRESH_DELAY, renderWhenIdle)
		return
	end
	AllRecipesWindow.Render()
end

local function refresh()
	if refreshQueued or not isActive() then return end
	refreshQueued = true
	C_Timer.After(REFRESH_DELAY, renderWhenIdle)
end

-- Pricing moved on: how far it is, then the list once every recipe is priced.
local function onPriced(pricing)
	if not isActive() then return end
	if pricing.finished then
		AllRecipesWindow.Render()
	else
		empty:SetText(format(PRICING, pricing.total > 0 and math.floor(pricing.done / pricing.total * 100) or 0))
	end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function professionMenu(_, root)
	root:CreateRadio("All professions", function() return professionFilter == nil end, function()
		professionFilter = nil
		AllRecipesWindow.Render()
	end)
	for _, profession in ipairs(ns.AllRecipes.Professions()) do
		root:CreateRadio(profession.name, function() return professionFilter == profession.id end, function()
			professionFilter = profession.id
			AllRecipesWindow.Render()
		end)
	end
end

-- Retail: another expansion or rank was picked. The recipes are let go, and the
-- game is asked about the new ones, which are then priced.
local function reload()
	showInstead(format(PRICING, 0))
	ns.AllRecipes.Release()
	ns.AllRecipes.Price(onPriced)
	AllRecipesWindow.Render()
end

local function expansionMenu(_, root)
	for _, expansion in ipairs(ns.AllRecipes.Expansions()) do
		root:CreateRadio(expansion.name, function() return ns.AllRecipes.Expansion() == expansion.id end, function()
			if ns.AllRecipes.Expansion() == expansion.id then return end
			ns.db.recipesExpansion = expansion.id
			reload()
		end)
	end
end

local function rankMenu(_, root)
	for _, choice in ipairs(RANK_CHOICES) do
		local key = choice[1]
		root:CreateRadio(choice[2], function() return ns.AllRecipes.Highest() == (key == "highest") end, function()
			if ns.AllRecipes.Highest() == (key == "highest") then return end
			ns.db.recipesRank = key
			reload()
		end)
	end
end

-- Retail: lays out the top bar on two rows when the window is too narrow to fit
-- Search + Filters + Columns alongside Rank + Expansion + Profession + Text size,
-- and collapses back to one row when widened.
layoutToolbar = function()
	if not (frame and professionDropdown) then return end
	local width = frame.GetWidth and frame:GetWidth() or WIDTH
	if width <= 0 then width = WIDTH end
	local twoRows = ns.QUALITY_CRAFTING and width < TWO_ROW_WIDTH
	local insetTop = twoRows and (INSET_TOP + ROW2_OFFSET) or INSET_TOP

	if host and ns.BestCraftsList and ns.BestCraftsList.SetInsetTop then
		ns.BestCraftsList.SetInsetTop(insetTop)
	elseif inset then
		inset:ClearAllPoints()
		inset:SetPoint("TOPLEFT", SIDE - 4, -insetTop)
		inset:SetPoint("BOTTOMRIGHT", -(SIDE - 4), 32)
	end

	professionDropdown:ClearAllPoints()
	if twoRows then
		professionDropdown:SetPoint("TOPLEFT", pane, "TOPLEFT", SIDE, -(FILTERS_TOP + ROW2_OFFSET))
		if expansionDropdown then
			expansionDropdown:ClearAllPoints()
			expansionDropdown:SetPoint("LEFT", professionDropdown, "RIGHT", 8, 0)
		end
		if rankDropdown then
			rankDropdown:ClearAllPoints()
			rankDropdown:SetPoint("LEFT", expansionDropdown or professionDropdown, "RIGHT", 8, 0)
		end
	else
		if host and host.textSizeDropdown then
			professionDropdown:SetPoint("RIGHT", host.textSizeDropdown, "LEFT", -8, 0)
		else
			professionDropdown:SetPoint("TOPRIGHT", -SIDE, -FILTERS_TOP)
		end
		if expansionDropdown then
			expansionDropdown:ClearAllPoints()
			expansionDropdown:SetPoint("RIGHT", professionDropdown, "LEFT", -8, 0)
		end
		if rankDropdown then
			rankDropdown:ClearAllPoints()
			rankDropdown:SetPoint("RIGHT", expansionDropdown or professionDropdown, "LEFT", -8, 0)
		end
	end
end

-- Retail: the expansion and rank dropdowns, left of the profession's (or on row 2 when narrow).
local function createRetailDropdowns()
	expansionDropdown = CreateFrame("DropdownButton", nil, pane, "WowStyle1DropdownTemplate")
	expansionDropdown:SetWidth(EXPANSION_WIDTH)
	expansionDropdown:SetupMenu(expansionMenu)
	rankDropdown = CreateFrame("DropdownButton", nil, pane, "WowStyle1DropdownTemplate")
	rankDropdown:SetWidth(RANK_WIDTH)
	rankDropdown:SetupMenu(rankMenu)
end

local function viewMenu(_, root)
	for _, choice in ipairs(VIEWS) do
		local key = choice[1]
		root:CreateRadio(choice[2], function() return currentView() == key end, function()
			if currentView() == key then return end
			ns.db.recipesView = key
			AllRecipesWindow.Render()
		end)
	end
end

local function showNote(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	if currentView() == "list" then
		GameTooltip:SetText("How this is worked out")
		GameTooltip:AddLine(HOW, 1, 1, 1, true)
	else
		GameTooltip:SetText("How to read the heatmap")
		GameTooltip:AddLine(heatmapHow(), 1, 1, 1, true)
	end
	GameTooltip:Show()
end

---------------------------------------------------------------------------
-- The filters
---------------------------------------------------------------------------

local function showFilterTip(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText(self.tipTitle)
	GameTooltip:AddLine(self.tipText, 1, 1, 1, true)
	GameTooltip:Show()
end

-- How many filters are on, for the Filters button: Only profitable, the lowest
-- net profit, the sale rate's two bounds as one, and Sell to.
local function filtersOn()
	local count = 0
	if ns.db.recipesProfitable then count = count + 1 end
	if ns.db.recipesMinNet then count = count + 1 end
	if ns.Prices.HasSaleRate() and (ns.db.recipesRateMin or ns.db.recipesRateMax) then count = count + 1 end
	if ns.SellFilter and ns.SellFilter.IsActive(ns.db.recipesSellTo) then count = count + 1 end
	return count
end

-- The Filters button says how many filters are on, and the filters' box has the
-- sale rate's line only when a sale rate source is available.
drawFilters = function()
	local count = filtersOn()
	filtersButton:SetText(count > 0 and format("Filters (%d)", count) or "Filters")
	local rated = ns.Prices.HasSaleRate()
	if rateParts[1] then
		rateParts[1]:SetText(ns.Prices.SaleRateSource() == "tsm" and "TSM Sale Rate" or "Your Sale Rate")
	end
	for _, part in ipairs(rateParts) do part:SetShown(rated) end
	if sellLabel and #sellChecks > 0 then
		local row = rated and 3 or 2
		sellLabel:ClearAllPoints()
		sellLabel:SetPoint("TOPLEFT", FILTERS_PAD, -FILTERS_PAD - row * FILTER_LINE - 5)
		local deOn = ns.db and ns.db.disenchantFloor == true
		local prevLabel
		for _, chk in ipairs(sellChecks) do
			local shown = (chk.sellKey ~= "disenchant") or deOn
			chk:SetShown(shown)
			chk.label:SetShown(shown)
			if shown then
				chk:ClearAllPoints()
				if prevLabel then
					chk:SetPoint("LEFT", prevLabel, "RIGHT", 10, 0)
				else
					chk:SetPoint("LEFT", filtersBox, "TOPLEFT", 72, -FILTERS_PAD - row * FILTER_LINE - 11)
				end
				chk:SetChecked(ns.SellFilter.IsChecked(ns.db.recipesSellTo, chk.sellKey))
				prevLabel = chk.label
			end
		end
	end
	filtersBox:SetHeight(rated and FILTERS_HEIGHT or FILTERS_HEIGHT - FILTER_LINE)
end

-- A text in the filters' box.
local function filterText(text)
	local label = filtersBox:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	label:SetText(text)
	return label
end

-- A box for one of a filter's numbers: whole, up to `letters` digits, empty for
-- none. `changed` keeps what's typed.
local function createFilterBox(width, letters, title, tip, changed)
	local box = CreateFrame("EditBox", nil, filtersBox, "InputBoxTemplate")
	box:SetSize(width, 22)
	box:SetAutoFocus(false)
	box:SetNumeric(true)
	box:SetMaxLetters(letters)
	box:SetJustifyH("CENTER")
	box:SetFontObject("GameFontHighlight")
	box:SetScript("OnEnterPressed", box.ClearFocus)
	box:SetScript("OnTextChanged", function(_, userInput)
		if not userInput then return end
		changed()
		drawFilters()
		refresh()
	end)
	-- Tab goes to the next box that shows, and from the last one back to the first.
	box:SetScript("OnTabPressed", function(self)
		local index = tIndexOf(filterBoxes, self) or 0
		for step = 1, #filterBoxes do
			local nextBox = filterBoxes[(index + step - 1) % #filterBoxes + 1]
			if nextBox:IsShown() then return nextBox:SetFocus() end
		end
	end)
	box.tipTitle, box.tipText = title, tip
	box:SetScript("OnEnter", showFilterTip)
	box:SetScript("OnLeave", GameTooltip_Hide)
	filterBoxes[#filterBoxes + 1] = box
	return box
end

-- The lowest net profit as typed in its gold, silver and copper boxes, in copper,
-- or false with all three empty.
local function typedNet()
	local gold, silver, copper = netBoxes[1]:GetText(), netBoxes[2]:GetText(), netBoxes[3]:GetText()
	if gold == "" and silver == "" and copper == "" then return false end
	return (tonumber(gold) or 0) * 10000 + (tonumber(silver) or 0) * 100 + (tonumber(copper) or 0)
end

-- Puts the saved filters in the box's controls.
local function showFilters()
	profitableCheck:SetChecked(ns.db.recipesProfitable == true)
	local net = ns.db.recipesMinNet
	netBoxes[1]:SetText(net and net >= 10000 and tostring(math.floor(net / 10000)) or "")
	netBoxes[2]:SetText(net and net >= 100 and tostring(math.floor(net / 100) % 100) or "")
	netBoxes[3]:SetText(net and tostring(net % 100) or "")
	rateMinBox:SetText(ns.db.recipesRateMin and tostring(ns.db.recipesRateMin) or "")
	rateMaxBox:SetText(ns.db.recipesRateMax and tostring(ns.db.recipesRateMax) or "")
	for _, chk in ipairs(sellChecks) do
		chk:SetChecked(ns.SellFilter.IsChecked(ns.db.recipesSellTo, chk.sellKey))
	end
end

-- The box's first two lines: Only profitable, and the lowest net profit in gold,
-- silver and copper.
local function createProfitFilters()
	profitableCheck = CreateFrame("CheckButton", nil, filtersBox, "UICheckButtonTemplate")
	profitableCheck:SetSize(CHECK_SIZE, CHECK_SIZE)
	profitableCheck:SetPoint("TOPLEFT", FILTERS_PAD - 4, -FILTERS_PAD + 2)
	local label = filterText("Only profitable")
	label:SetPoint("LEFT", profitableCheck, "RIGHT", 2, 0)
	-- The label is clickable too, like Blizzard's.
	profitableCheck:SetHitRectInsets(0, -(label:GetStringWidth() + 2), 0, 0)
	profitableCheck:SetScript("OnClick", function(self)
		ns.db.recipesProfitable = self:GetChecked() == true
		AllRecipesWindow.Render()
	end)
	profitableCheck.tipTitle = "Only profitable"
	profitableCheck.tipText = "Lists only the recipes whose Net Profit is above zero. A recipe with a material "
		.. "that has no price has no Net Profit, and is left out too."
	profitableCheck:SetScript("OnEnter", showFilterTip)
	profitableCheck:SetScript("OnLeave", GameTooltip_Hide)

	local netLabel = filterText("Min Net Profit")
	netLabel:SetPoint("TOPLEFT", FILTERS_PAD, -FILTERS_PAD - FILTER_LINE - 5)
	local tip = "Lists only the recipes whose Net Profit is at least this much gold, silver and copper. All three "
		.. "empty for any. A recipe with a material that has no price has no Net Profit, and is left out while "
		.. "this has a number."
	local function changed() ns.db.recipesMinNet = typedNet() end
	local after
	for index, coin in ipairs({ "Gold", "Silver", "Copper" }) do
		local box = createFilterBox(index == 1 and GOLD_BOX_WIDTH or COIN_BOX_WIDTH, index == 1 and 6 or 2,
			"Lowest Net Profit", tip, changed)
		if after then
			box:SetPoint("LEFT", after, "RIGHT", 10, 0)
		else
			box:SetPoint("LEFT", filtersBox, "TOPLEFT", FILTER_BOX_X, -FILTERS_PAD - FILTER_LINE - 11)
		end
		after = filterText(format("|TInterface\\MoneyFrame\\UI-%sIcon:14:14:0:0|t", coin))
		after:SetPoint("LEFT", box, "RIGHT", 3, 0)
		netBoxes[index] = box
	end
end

-- The box's third line: the lowest and highest TSM sale rate, in percent.
local function createRateFilters()
	local rateLabel = filterText("TSM Sale Rate")
	rateLabel:SetPoint("TOPLEFT", FILTERS_PAD, -FILTERS_PAD - 2 * FILTER_LINE - 5)
	rateMinBox = createFilterBox(RATE_BOX_WIDTH, 3, "Lowest Sale Rate",
		"Lists only the recipes whose item's Sale Rate is at least this, in percent. Empty for any. An item "
			.. "with no sale rate is left out while either box has a number.",
		function() ns.db.recipesRateMin = tonumber(rateMinBox:GetText()) or false end)
	rateMinBox:SetPoint("LEFT", filtersBox, "TOPLEFT", FILTER_BOX_X, -FILTERS_PAD - 2 * FILTER_LINE - 11)
	local toText = filterText("to")
	toText:SetPoint("LEFT", rateMinBox, "RIGHT", 6, 0)
	rateMaxBox = createFilterBox(RATE_BOX_WIDTH, 3, "Highest Sale Rate",
		"Lists only the recipes whose item's Sale Rate is at most this, in percent. Empty for any. An item "
			.. "with no sale rate is left out while either box has a number.",
		function() ns.db.recipesRateMax = tonumber(rateMaxBox:GetText()) or false end)
	rateMaxBox:SetPoint("LEFT", toText, "RIGHT", 12, 0)
	local percentText = filterText("%")
	percentText:SetPoint("LEFT", rateMaxBox, "RIGHT", 4, 0)
	rateParts = { rateLabel, rateMinBox, toText, rateMaxBox, percentText }
end

local SELL_CHECK_SPECS = {
	{ key = "ah", text = "AH", title = "Auction House",
		tip = "Show recipes where Craftonomics recommends selling on the auction house." },
	{ key = "vendor", text = "Vendor", title = "Vendor",
		tip = "Show recipes where Craftonomics recommends selling to a vendor." },
	{ key = "disenchant", text = "Disenchant", title = "Disenchant",
		tip = "Show recipes where Craftonomics recommends disenchanting the crafted item." },
}

local function createSellFilter()
	sellLabel = filterText("Sell to")
	sellChecks = {}
	for _, spec in ipairs(SELL_CHECK_SPECS) do
		local chk = CreateFrame("CheckButton", nil, filtersBox, "UICheckButtonTemplate")
		chk:SetSize(CHECK_SIZE, CHECK_SIZE)
		chk.sellKey = spec.key
		local label = filterText(spec.text)
		label:SetPoint("LEFT", chk, "RIGHT", 2, 0)
		chk.label = label
		chk:SetHitRectInsets(0, -(label:GetStringWidth() + 2), 0, 0)
		chk:SetScript("OnClick", function()
			ns.db.recipesSellTo = ns.SellFilter.Toggle(ns.db.recipesSellTo, spec.key) or false
			drawFilters()
			AllRecipesWindow.Render()
		end)
		chk.tipTitle = spec.title
		chk.tipText = spec.tip
		chk:SetScript("OnEnter", showFilterTip)
		chk:SetScript("OnLeave", GameTooltip_Hide)
		sellChecks[#sellChecks + 1] = chk
	end
end

-- The Filters button right of the search box, and the box it opens under it:
-- Only profitable, the lowest net profit, the sale rate bounds, and Sell to,
-- with a button that clears them all. The filters are remembered.
local function createFilters()
	filtersButton = CreateFrame("Button", nil, pane, "UIPanelButtonTemplate")
	filtersButton:SetSize(FILTERS_BUTTON_WIDTH, 22)
	filtersButton:SetPoint("LEFT", searchBox, "RIGHT", 10, 0)
	filtersButton:SetScript("OnClick", function()
		if columnsBox then columnsBox:Hide() end
		filtersBox:SetShown(not filtersBox:IsShown())
	end)

	columnsButton = CreateFrame("Button", nil, pane, "UIPanelButtonTemplate")
	columnsButton:SetSize(COLUMNS_BUTTON_WIDTH, 22)
	columnsButton:SetPoint("LEFT", filtersButton, "RIGHT", 6, 0)
	columnsButton:SetText("Columns")
	columnsButton:SetScript("OnClick", function(self) openColumnsMenu(self, true) end)
	columnsButton:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Columns")
		GameTooltip:AddLine("Choose which extra columns to show alongside Item and Net Profit. Resize the window wider if you turn on many columns. You can also right-click any column header.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	columnsButton:SetScript("OnLeave", GameTooltip_Hide)

	filtersBox = CreateFrame("Frame", nil, pane, "BackdropTemplate")
	filtersBox:SetSize(FILTERS_WIDTH, FILTERS_HEIGHT)
	filtersBox:SetPoint("TOPLEFT", filtersButton, "BOTTOMLEFT", 0, -2)
	filtersBox:SetFrameStrata("DIALOG")
	filtersBox:SetBackdrop(FILTERS_BACKDROP)
	filtersBox:SetBackdropColor(0.05, 0.05, 0.05, 0.97)
	filtersBox:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
	filtersBox:EnableMouse(true) -- a click in it doesn't fall through to the list under it
	filtersBox:Hide()

	createProfitFilters()
	createRateFilters()
	createSellFilter()

	local clear = CreateFrame("Button", nil, filtersBox, "UIPanelButtonTemplate")
	clear:SetSize(80, 22)
	clear:SetPoint("BOTTOMRIGHT", -FILTERS_PAD, 10)
	clear:SetText("Clear")
	clear:SetScript("OnClick", function()
		ns.db.recipesProfitable, ns.db.recipesMinNet = false, false
		ns.db.recipesRateMin, ns.db.recipesRateMax = false, false
		ns.db.recipesSellTo = false
		showFilters()
		AllRecipesWindow.Render()
	end)

	showFilters()
	drawFilters()
end

local function createList()
	local m = hostMetrics()
	scrollBox = CreateFrame("Frame", nil, pane, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", inset, "TOPLEFT", INSET_PAD, -(INSET_PAD + m.headerHeight))
	scrollBox:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -SCROLLBAR_ROOM, INSET_PAD)
	local scrollBar = CreateFrame("EventFrame", nil, pane, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)
	scrollView = CreateScrollBoxListLinearView()
	scrollView:SetElementExtent(m.rowHeight)
	scrollView:SetElementInitializer("Button", drawRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, scrollView)

	headerBar = pane:CreateTexture(nil, "BACKGROUND", nil, 1)
	headerBar:SetPoint("BOTTOMLEFT", scrollBox, "TOPLEFT", 0, 0)
	headerBar:SetPoint("BOTTOMRIGHT", scrollBox, "TOPRIGHT", 0, 0)
	headerBar:SetHeight(m.headerHeight)
	headerBar:SetColorTexture(0, 0, 0, 0.5)
	listParts = { scrollBox, scrollBar, headerBar, columnsButton }

	empty = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	empty:SetPoint("CENTER", scrollBox, "CENTER")
	empty:SetWidth(WIDTH - 200)
end

local function create()
	host = ns.BestCraftsList and ns.BestCraftsList.HostFrame and ns.BestCraftsList.HostFrame() or nil
	if host then
		frame = host.frame
		pane = host.pane
		inset = host.inset
	else
		frame = CreateFrame("Frame", "CraftonomicsAllRecipes", UIParent, "ButtonFrameTemplate")
		ButtonFrameTemplate_HidePortrait(frame)
		ns.StyleWindow(frame)
		frame:SetTitle("All recipes")
		frame:SetSize(WIDTH, HEIGHT)
		frame:SetPoint("CENTER")
		frame:SetFrameStrata("HIGH")
		frame:SetToplevel(true)
		frame:SetMovable(true)
		frame:SetClampedToScreen(true)
		frame:EnableMouse(true)
		frame:RegisterForDrag("LeftButton")
		frame:SetScript("OnDragStart", frame.StartMoving)
		frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
		frame:Hide()
		tinsert(UISpecialFrames, "CraftonomicsAllRecipes")
		frame.Inset:ClearAllPoints()
		frame.Inset:SetPoint("TOPLEFT", SIDE - 4, -INSET_TOP)
		frame.Inset:SetPoint("BOTTOMRIGHT", -(SIDE - 4), 32)
		pane = frame
		inset = frame.Inset
	end

	searchBox = CreateFrame("EditBox", nil, pane, "SearchBoxTemplate")
	searchBox:SetSize(165, 20)
	searchBox:SetPoint("TOPLEFT", SIDE + 6, -(FILTERS_TOP + 2))
	searchBox:SetAutoFocus(false)
	-- The template's own fonts are smaller than the rest of the window's text.
	searchBox:SetFontObject("GameFontHighlight")
	if searchBox.Instructions then
		searchBox.Instructions:SetFontObject("GameFontDisable")
		searchBox.Instructions:SetText("Item or material")
	end
	searchBox:HookScript("OnTextChanged", refresh)

	professionDropdown = CreateFrame("DropdownButton", nil, pane, "WowStyle1DropdownTemplate")
	professionDropdown:SetWidth(155)
	professionDropdown:SetupMenu(professionMenu)
	if ns.QUALITY_CRAFTING then createRetailDropdowns() end
	layoutToolbar()

	createFilters()
	createList()

	viewDropdown = CreateFrame("DropdownButton", nil, pane, "WowStyle1DropdownTemplate")
	viewDropdown:SetWidth(VIEW_WIDTH)
	viewDropdown:SetPoint("BOTTOMRIGHT", host and -(SIDE + 12) or -SIDE, 5)
	viewDropdown:SetupMenu(viewMenu)

	local info = CreateFrame("Button", nil, pane)
	info:SetSize(20, 20)
	info:SetPoint("RIGHT", viewDropdown, "LEFT", -6, 0)
	info:SetNormalTexture(INFO_ICON)
	info:SetScript("OnEnter", showNote)
	info:SetScript("OnLeave", GameTooltip_Hide)

	footer = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	footer:SetPoint("BOTTOMLEFT", SIDE + 4, 10)
	footer:SetPoint("RIGHT", info, "LEFT", -6, 0)
	footer:SetJustifyH("LEFT")
	footer:SetWordWrap(false)

	if not host then
		-- Item names arrive from the game after first use.
		frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
		frame:SetScript("OnEvent", function(_, _, itemID)
			if ns.AllRecipes.ItemArrived(itemID) then refresh() end
		end)
		-- Only the packed recipes stay when it closes. Hidden with the whole interface
		-- (Alt+Z, a cinematic), it's still open and keeps them.
		frame:SetScript("OnHide", function()
			if frame:IsShown() then return end
			AllRecipesWindow.OnHostHidden()
		end)
	end
end

function AllRecipesWindow.OnItemReceived(itemID)
	if ns.AllRecipes and ns.AllRecipes.ItemArrived and ns.AllRecipes.ItemArrived(itemID) then refresh() end
end

function AllRecipesWindow.OnHostFontChanged(m)
	if not (frame and scrollBox) then return end
	m = m or hostMetrics()
	if headerBar then headerBar:SetHeight(m.headerHeight) end
	scrollBox:ClearAllPoints()
	scrollBox:SetPoint("TOPLEFT", inset, "TOPLEFT", INSET_PAD, -(INSET_PAD + m.headerHeight))
	scrollBox:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -SCROLLBAR_ROOM, INSET_PAD)
	if scrollView and scrollView.SetElementExtent then scrollView:SetElementExtent(m.rowHeight) end
	if scrollBox.FullUpdate and ScrollBoxConstants then
		pcall(scrollBox.FullUpdate, scrollBox, ScrollBoxConstants.UpdateImmediately)
	end
end

function AllRecipesWindow.OnHostResized()
	if not isActive() then return end
	layoutToolbar()
	if currentView() == "list" then
		drawHeaders()
		refresh()
	else
		AllRecipesWindow.Render()
	end
end

-- Re-prices All recipes rows in place when live AH prices update while this tab is open.
function AllRecipesWindow.RefreshPrices()
	if not isActive() then return end
	if ns.AllRecipes and ns.AllRecipes.Price then
		ns.AllRecipes.Price(onPriced)
	else
		AllRecipesWindow.Render()
	end
end

function AllRecipesWindow.OnTabDeactivated()
	if filtersBox then filtersBox:Hide() end
	if columnsBox then columnsBox:Hide() end
	ns.Heatmap.Hide()
	GameTooltip:Hide()
end

function AllRecipesWindow.OnHostHidden()
	if filtersBox then filtersBox:Hide() end
	if columnsBox then columnsBox:Hide() end
	ns.Heatmap.Hide()
	if ns.AllRecipes and ns.AllRecipes.Release then ns.AllRecipes.Release() end
	if scrollBox then scrollBox:SetDataProvider(CreateDataProvider({})) end
	GameTooltip:Hide()
end

function AllRecipesWindow.OnTabActivated()
	if not frame then create() end
	layoutToolbar()
	AllRecipesWindow.OnHostFontChanged(hostMetrics())
	ns.Heatmap.Reset()
	if ns.BestCraftsList and ns.BestCraftsList.SetHostTitle then
		ns.BestCraftsList.SetHostTitle("All recipes")
	end
	if ns.AllRecipes and ns.AllRecipes.Rows and ns.AllRecipes.Rows() then
		AllRecipesWindow.Render()
	else
		footer:SetText(Color("muted", "Prices: " .. ns.Prices.SourceLabel()))
		showInstead(format(PRICING, 0))
		ns.AllRecipes.Price(onPriced)
		AllRecipesWindow.Render()
	end
end

-- Opens the window (or switches to the All recipes tab in the shared window)
-- and prices every recipe again, at the prices of this moment.
function AllRecipesWindow.Show()
	if ns.BestCraftsList and ns.BestCraftsList.ShowTab then
		ns.BestCraftsList.ShowTab("allRecipes")
		return
	end
	if not frame then create() end
	ns.Heatmap.Reset()
	frame:Show()
	footer:SetText(Color("muted", "Prices: " .. ns.Prices.SourceLabel()))
	showInstead(format(PRICING, 0))
	ns.AllRecipes.Price(onPriced)
	-- The column names, while the recipes are priced.
	AllRecipesWindow.Render()
end

function AllRecipesWindow.Toggle()
	if ns.BestCraftsList and ns.BestCraftsList.ShowTab then
		if ns.BestCraftsList.IsShown() and ns.BestCraftsList.ActiveTab() == "allRecipes" then
			ns.BestCraftsList.Hide()
		else
			ns.BestCraftsList.ShowTab("allRecipes")
		end
		return
	end
	if frame and frame:IsShown() then
		frame:Hide()
	else
		AllRecipesWindow.Show()
	end
end
