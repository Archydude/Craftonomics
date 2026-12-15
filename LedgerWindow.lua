-- Craftonomics: the Ledger window. What your crafting made: three totals, where
-- the gold you put into materials went, three things that stand out, and one row
-- for each item, which opens on its crafts. A second tab has what you bought. From
-- the records in Ledger.lua: they're unpacked when it opens and let go when it closes.
local _, ns = ...

local LedgerWindow = {}
ns.LedgerWindow = LedgerWindow

local Color, Money = ns.Color, ns.Format.Money
local format = string.format

local C = {}
C.WIDTH, C.HEIGHT = 1240, 660
C.SIDE = 12             -- window edge to its content
C.FILTERS_TOP = 30      -- window top to the filters
C.TILES_TOP = 62        -- window top to the totals
C.TILE_WIDTH, C.TILE_HEIGHT = 186, 64 -- narrow enough that the bar's five parts fit beside the totals
C.TILE_GAP = 6
C.CARDS_TOP = C.TILES_TOP + C.TILE_HEIGHT + C.TILE_GAP -- window top to the three things that stand out
C.CARD_HEIGHT = 46
C.INSET_TOP = C.CARDS_TOP + C.CARD_HEIGHT + 8        -- window top to the list's box on Crafting,
C.INSET_TOP_BOUGHT = C.TILES_TOP + C.TILE_HEIGHT + 8 -- and on Purchases, which has no such things
C.INSET_PAD = 8         -- that box's edge to what's in it
C.SCROLLBAR_ROOM = 20
C.HEADER_HEIGHT = 22
C.ROW_HEIGHT = 24
C.ICON_SIZE = 20
C.TOGGLE_SIZE = 14      -- the plus or minus in front of an item that opens
C.CELL_GAP = 8
C.TAB_PADDING = 16      -- room beside a tab's label, so it's never cut short
C.TAB_KEYS = ns.QUALITY_CRAFTING and { "items", "process", "sales", "bought" } or { "items", "sales", "bought" }
C.TAB_LABELS = ns.QUALITY_CRAFTING and { "Crafting", "Processing", "Sales", "Purchases" } or { "Crafting", "Sales", "Purchases" }
C.TILE_LABELS = {
	items = { "Profit so far", "On the auction house", "If it all sells" },
	process = { "Input cost", "Output value", "Net profit / loss" },
	sales = { "Sold for", "From crafts", "Other auctions" },
	bought = { "Spent", "Against your price", "Resale profit" },
}
C.FLOW_BAR_HEIGHT = 12  -- the bar of where the materials' gold went
C.UNDER_FORECAST = 0.10 -- from this far under its forecast, an item's row says so
C.SLOW_DAYS = 3         -- an item with nothing sold after this many days isn't selling
C.PLUS, C.MINUS = "Interface\\Buttons\\UI-PlusButton-Up", "Interface\\Buttons\\UI-MinusButton-Up"
C.WHITE = "Interface\\Buttons\\WHITE8X8"
-- The parts of that bar, left to right: what flowOf calls it, its name, its color
-- and what its tooltip says.
C.FLOW_PARTS = {
	{ key = "sold", name = "Sold", color = { 0.30, 0.72, 0.36 },
		tip = "In items that sold, and in orders, which are paid when they're done." },
	{ key = "posted", name = "Posted", color = { 0.93, 0.62, 0.15 },
		tip = "In items that are on the auction house right now and haven't sold yet." },
	{ key = "kept", name = "Not posted", color = { 0.78, 0.72, 0.42 },
		tip = "In items you crafted and still have, but that aren't on the auction house: not posted yet, or an "
			.. "auction of them ran out or was cancelled." },
	{ key = "used", name = "Used", color = { 0.55, 0.55, 0.55 },
		tip = "In items you crafted and then used as materials in your other crafts." },
	{ key = "gone", name = "Gone", color = { 0.42, 0.30, 0.30 },
		tip = "In items you used yourself, destroyed, mailed, traded or wrote off: gone without a sale, so no profit "
			.. "or loss is counted for them." },
}
-- The three things that stand out: each one's name, its color, and what it says
-- with nothing to show.
C.CARDS = {
	{ title = "Best earner", color = "good", none = "Nothing has made a profit yet" },
	{ title = "Not selling", color = "missing", none = "Nothing is waiting with none sold" },
	{ title = "Furthest under its forecast", color = "loss", none = "Nothing sold under its forecast" },
}
C.INFO_ICON = "Interface\\Common\\help-i"
C.EXPORT_BACKDROP = {
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
}
C.REFRESH_DELAY = 0.2   -- redraws are batched this long
C.DAY = 86400
C.RANGES = { { 7, "Last 7 days" }, { 30, "Last 30 days" }, { 90, "Last 90 days" } }
C.KIND_SHORT = { craft = "Regular", process = "Processing", patron = "Patron", personal = "Personal", guild = "Guild", public = "Public" }
local function isSellableKind(kind)
	return kind == "craft" or kind == "process"
end
-- Whether crafts come in types. WoW Forever has no crafting orders, so every
-- craft there is a regular one: no type filter, section, column or label.
C.SHOWS_TYPES = ns.QUALITY_CRAFTING
-- Whether crafts proc. WoW Forever has no multicraft or resourcefulness, so no
-- procs columns or lines there; the forecast stays, since prices still move.
C.SHOWS_PROCS = ns.QUALITY_CRAFTING
C.NO_CRAFTS = "Nothing here yet. Crafts are recorded from now on, with what the panel forecast for them."
C.NO_PROCESS = "Nothing here yet. Shattering, Prospecting, Milling, Crushing, Unraveling and Thaumaturgy are recorded from now on."
C.NO_SALES = "Nothing here yet. Auction sales are recorded from now on when you open your mailbox."
C.NO_BOUGHT = "Nothing here yet. What you buy on the auction house, and materials from vendors, are recorded from now on."
C.NO_MATCH = "Nothing matches the filters."
-- How it's known what's on the auction house, for the tooltips that count it.
C.POSTED_NOTE = "An auction counts until it sells, you cancel it or its time is over. One you posted or "
	.. "cancelled before this version counts as up for as long as an auction can last."
C.NO_COST = "Crafted while the Craftonomics panel wasn't showing this recipe, so what its materials cost isn't known. It's left out of profit."
C.MATCH_NOTE = "A sale counts toward your oldest unsold craft of that item and rank, so one craft's result is an estimate. Totals are what really sold."

local frame, scrollBox, headerBar, footer, empty, searchBox, exportFrame, flow, salesChart
local tiles, headers, cards = {}, {}, {}
local rangeDropdown, characterDropdown, professionDropdown, kindDropdown
local tab = "items"
local characterFilter, professionFilter, kindFilter -- nil for all
local sorts = {
	items = { key = "earned", ascending = false },
	process = { key = "profit", ascending = false },
	sales = { key = "money", ascending = false },
	bought = { key = "spent", ascending = false },
}
local expanded = {} -- the items whose crafts or sales show under them: their key -> true
local crafts, other, bought, sales, processes -- unpacked while the window is open
local distinctCache -- field -> sorted list of distinct values for the loaded snapshot
local stale = false -- new records came in: unpack again at the next redraw
local refreshQueued = false

local signedMoney = ns.Format.SignedMoney

local function plainMoney(amount, color)
	if not amount or amount == 0 then return Color("muted", "-") end
	return color and Color(color, Money(amount)) or Money(amount)
end

-- What procs added, or a dash for crafts from before it was saved.
local function procsText(amount)
	if not amount then return Color("muted", "-") end
	if math.abs(amount) < 1 then return Color("muted", "0") end
	return signedMoney(amount)
end

local function offText(off)
	if not off then return Color("muted", "-") end
	return Color(ns.AmountColor(off), format("%+.0f%%", off * 100))
end

local function marginText(margin)
	if not margin then return Color("muted", "-") end
	return Color(ns.AmountColor(margin), format("%.0f%%", margin * 100))
end

local function count(amount)
	if not amount or amount == 0 then return Color("muted", "0") end
	return BreakUpLargeNumbers(amount)
end

---------------------------------------------------------------------------
-- What's in view
---------------------------------------------------------------------------

local function nameOf(entry)
	if entry.name then return entry.name end
	if entry.itemID then return ns.Ledger.ItemName(entry.itemID) end
	return entry.recipeID > 0 and C_Spell.GetSpellName(entry.recipeID) or "Craft"
end

local function rankMarkup(entry)
	if not entry.rank or entry.rank == 0 then return "" end
	local icon
	if entry.recipeID and entry.recipeID > 0 and entry.recipeID ~= ns.Ledger.DISENCHANT then
		icon = ns.Blizzard.ItemQualityMarkup(entry.recipeID, entry.rank)
	elseif entry.itemID then
		icon = ns.Blizzard.ReagentQualityMarkup(entry.itemID)
	end
	return " " .. (icon or ("rank " .. entry.rank))
end

-- When today started, by your clock.
local function midnight()
	local today = date("*t")
	today.hour, today.min, today.sec = 0, 0, 0
	return time(today)
end

-- When the range starts: whole days, today being the last.
local function rangeStart()
	return midnight() - (ns.db.ledgerRange - 1) * C.DAY
end

-- What's being searched for.
local function searchText()
	return searchBox:GetText():lower()
end

-- The crafts the filters leave, oldest first.
local function inView()
	local since = rangeStart()
	local search = searchText()
	local list = {}
	for _, craft in ipairs(crafts or {}) do
		if craft.t >= since and (not characterFilter or craft.character == characterFilter)
			and (not professionFilter or craft.profession == professionFilter)
			and (not kindFilter or craft.kind == kindFilter)
			and (search == "" or nameOf(craft):lower():find(search, 1, true)) then
			list[#list + 1] = craft
		end
	end
	return list
end

-- The purchases the time, character and search filters leave. They have no profession.
local function boughtInView()
	local since = rangeStart()
	local search = searchText()
	local list = {}
	for _, entry in ipairs(bought or {}) do
		if entry.t >= since and (not characterFilter or entry.character == characterFilter)
			and (search == "" or entry.name:lower():find(search, 1, true)) then
			list[#list + 1] = entry
		end
	end
	return list
end

-- The auction sales the time, character and search filters leave. They include non-crafted items.
local function salesInView()
	local since = rangeStart()
	local search = searchText()
	local list = {}
	for _, entry in ipairs(sales or {}) do
		if entry.t >= since and (not characterFilter or entry.character == characterFilter)
			and (search == "" or (entry.name or ""):lower():find(search, 1, true)) then
			list[#list + 1] = entry
		end
	end
	return list
end

local function processTitle(entry)
	local recipeName = (entry.recipeID and entry.recipeID > 0 and C_Spell and C_Spell.GetSpellName
		and C_Spell.GetSpellName(entry.recipeID)) or "Processing"
	if entry.primaryInputID then
		local inName = ns.Ledger.ItemName(entry.primaryInputID)
		if inName and inName ~= "?" and not recipeName:lower():find(inName:lower(), 1, true) then
			local icon = not inName:find("|A:", 1, true) and ns.Blizzard and ns.Blizzard.ReagentQualityMarkup
				and ns.Blizzard.ReagentQualityMarkup(entry.primaryInputID) or nil
			return recipeName .. ": " .. inName .. (icon and (" " .. icon) or "")
		end
	end
	return recipeName
end

local function processMatchesSearch(entry, search)
	if search == "" then return true end
	if processTitle(entry):lower():find(search, 1, true) then return true end
	for _, inp in ipairs(entry.inputs or {}) do
		if ns.Ledger.ItemName(inp.itemID):lower():find(search, 1, true) then return true end
	end
	for _, out in ipairs(entry.outputs or {}) do
		if ns.Ledger.ItemName(out.itemID):lower():find(search, 1, true) then return true end
	end
	return false
end

local function processesInView()
	local since = rangeStart()
	local search = searchText()
	local list = {}
	for _, entry in ipairs(processes or {}) do
		if entry.t >= since and (not characterFilter or entry.character == characterFilter)
			and (not professionFilter or entry.profession == professionFilter)
			and processMatchesSearch(entry, search) then
			list[#list + 1] = entry
		end
	end
	return list
end

local function withProcesses(groups)
	local rows = {}
	for _, group in ipairs(groups) do
		rows[#rows + 1] = group
		if expanded[group.key] then
			for _, inp in ipairs(group.inputs or {}) do
				rows[#rows + 1] = {
					detail = true,
					procSide = "in",
					itemID = inp.itemID,
					qty = inp.qty,
					unit = inp.unit,
					cost = inp.cost,
				}
			end
			for _, out in ipairs(group.outputs or {}) do
				rows[#rows + 1] = {
					detail = true,
					procSide = "out",
					itemID = out.itemID,
					rank = out.rank,
					qty = out.qty,
					unit = out.unit,
					value = out.value,
					share = out.share,
				}
			end
		end
	end
	return rows
end

local function resolveSaleItemID(entry)
	if entry.itemID then return entry.itemID end
	if entry.name and C_Item and C_Item.GetItemInfo and C_Item.GetItemInfoInstant then
		local _, link = C_Item.GetItemInfo(entry.name)
		local id = link and C_Item.GetItemInfoInstant(link)
		if id and id > 0 then
			entry.itemID = id
			if ns.Ledger and ns.Ledger.RememberSaleItem then ns.Ledger.RememberSaleItem(entry.name, id) end
		end
	end
	return entry.itemID
end

C.SALE_SOURCE_TEXT = {
	craft = { "Crafted", "good" },
	resold = { "Resold", "simulated" },
	other = { "Other", "muted" },
	mixed = { "Mixed", "missing" },
}

local function saleSourceLabel(row)
	local info = C.SALE_SOURCE_TEXT[row.source] or C.SALE_SOURCE_TEXT.other
	return info[1], info[2]
end

local function saleSourceText(row)
	local label, color = saleSourceLabel(row)
	return Color(color, label)
end

local function withSales(groups)
	local rows = {}
	for _, group in ipairs(groups) do
		rows[#rows + 1] = group
		if expanded[group.key] then
			local list = {}
			for i, entry in ipairs(group.list or {}) do list[i] = entry end
			table.sort(list, function(a, b) return (a.t or 0) > (b.t or 0) end)
			for _, entry in ipairs(list) do
				local copy = { detail = true }
				for k, v in pairs(entry) do copy[k] = v end
				rows[#rows + 1] = copy
			end
		end
	end
	return rows
end

local function addHeading(rows, text)
	rows[#rows + 1] = { heading = text }
end

local function addAll(rows, list)
	for _, row in ipairs(list) do rows[#rows + 1] = row end
end


-- The months from before the days kept in full, newest first. Only their totals
-- are left, so there's nothing to filter them by.
local function monthRows()
	local rows = {}
	for _, totals in ipairs(ns.Ledger.Months()) do
		local year, month = totals.month:match("^(%d+)-(%d+)$")
		local label = year and date("%B %Y", time({ year = tonumber(year), month = tonumber(month), day = 1, hour = 12 }))
		rows[#rows + 1] = { label = label or totals.month, month = true, items = totals.items, earned = totals.profit }
	end
	return rows
end

---------------------------------------------------------------------------
-- What the crafts in view add up to
---------------------------------------------------------------------------

local function craftStatus(craft)
	if not isSellableKind(craft.kind) then return Color("good", "Paid") end
	if not craft.itemID then return Color("muted", "Nothing to sell") end
	if craft.left == 0 and craft.sold + craft.used == 0 then return Color("muted", "Gone") end
	if craft.left == 0 then
		if craft.sold > 0 and craft.vendored == craft.sold then return Color("good", "Sold to a vendor") end
		if craft.sold > 0 then return Color("good", craft.used > 0 and "Sold and used" or "Sold") end
		if craft.disenchanted == craft.used then return Color("good", "Disenchanted") end
		return Color("good", "Used")
	end
	if craft.sold + craft.used > 0 then return format("%d of %d sold", craft.sold + craft.used, craft.qty) end
	if (craft.posted or 0) > 0 then return Color("missing", "On the auction house") end
	return Color("missing", "Not posted")
end


-- Where the gold put into materials went, for the crafts in view: sold (in items
-- that sold, and in orders, which are paid when done), posted (in items on the
-- auction house), kept (in items you still have that aren't), used (in items that
-- went into your own crafts) and gone (in items that left you without a sale).
-- And ifAll: the profit still to come if what's on the auction house sells for
-- what it's posted for.
local function flowOf(list)
	local parts = { sold = 0, posted = 0, kept = 0, used = 0, gone = 0, ifAll = 0 }
	for _, craft in ipairs(list) do
		if not craft.noCost and craft.qty > 0 then
			if isSellableKind(craft.kind) and craft.itemID then
				local share = craft.cost / craft.qty
				parts.sold = parts.sold + share * craft.sold
				parts.used = parts.used + share * craft.used
				parts.gone = parts.gone + share * craft.gone
				parts.posted = parts.posted + share * craft.posted
				parts.kept = parts.kept + share * (craft.left - craft.posted)
				parts.ifAll = parts.ifAll + craft.postedMoney - share * craft.posted
			else
				parts.sold = parts.sold + craft.cost
			end
		end
	end
	return parts
end

-- How many whole days an item's oldest craft with some left has waited.
local function daysWaiting(item)
	local oldest
	for _, craft in ipairs(item.made) do
		if craft.left > 0 and (not oldest or craft.t < oldest) then oldest = craft.t end
	end
	return oldest and math.floor((time() - oldest) / C.DAY) or 0
end

-- What became of the ones that are gone without a sale: "40 used, 22 given away".
local function goneWords(of)
	local words = {}
	if of.consumed > 0 then words[#words + 1] = BreakUpLargeNumbers(of.consumed) .. " used" end
	if of.given > 0 then words[#words + 1] = BreakUpLargeNumbers(of.given) .. " given away" end
	if of.written > 0 then words[#words + 1] = BreakUpLargeNumbers(of.written) .. " written off" end
	return table.concat(words, ", ")
end

-- How an item is going, in a few words, and where that sorts (what needs a look
-- comes first).
local function itemStatus(item)
	if not isSellableKind(item.kind) then return Color("good", "Paid"), 0 end
	if not item.itemID then return Color("muted", "Nothing to sell"), 0 end
	local sold, left = BreakUpLargeNumbers(item.sold), BreakUpLargeNumbers(item.unsold)
	if item.unsold == 0 and item.sold + item.used == 0 then return Color("muted", "Gone: " .. goneWords(item)), 1 end
	if item.sold == 0 and item.used > 0 then
		-- What went into your crafts, and what you disenchanted.
		local inCrafts, words = item.used - item.disenchanted, {}
		if inCrafts > 0 then words[#words + 1] = format("Material: %s used in your crafts", BreakUpLargeNumbers(inCrafts)) end
		if item.disenchanted > 0 then words[#words + 1] = BreakUpLargeNumbers(item.disenchanted) .. " disenchanted" end
		if item.unsold > 0 then words[#words + 1] = left .. " left" end
		return Color("muted", table.concat(words, ", ")), 1
	end
	local off = ns.Ledger.Off(item)
	local under = off and off <= -C.UNDER_FORECAST and format("%.0f%% under its forecast", -off * 100)
	if item.unsold == 0 then
		if item.vendored == item.sold then return Color("good", "Sold to a vendor"), 2 end
		if under then return Color("loss", "Sold out, " .. under), 5 end
		return Color("good", "Sold out"), 2
	end
	if item.sold == 0 then
		local worth = item.pending > 0 and (", worth " .. Money(item.pending)) or ""
		-- Nothing of it is on the auction house: it can't sell from your bags.
		if item.posted == 0 then return Color("missing", "Not posted" .. worth), 4 end
		local days = daysWaiting(item)
		if days >= C.SLOW_DAYS then return Color("missing", format("Not selling for %d days%s", days, worth)), 6 end
		return Color("missing", "On the auction house" .. worth), 4
	end
	if under then return Color("loss", under), 5 end
	local gone = format("%s of %s sold", sold, BreakUpLargeNumbers(item.items))
	if item.sold + item.used >= item.unsold then return Color("good", "Selling well: " .. gone), 3 end
	return "Selling: " .. gone, 3
end

-- One row per item, rank and type of craft in view (see Ledger.Items), each with
-- its key, how it's going (status) and where that sorts (statusOrder). Crafts that
-- made nothing to sell get a row for their recipe.
local function itemsOf(list)
	local items = ns.Ledger.Items(list)
	local recipes = {}
	for _, craft in ipairs(list) do
		if not craft.itemID then
			local key = format("r%d:%s", craft.recipeID, craft.kind)
			local group = recipes[key]
			if not group then
				group = { key = key, recipeID = craft.recipeID, rank = 0, kind = craft.kind, made = {} }
				recipes[key] = group
				items[#items + 1] = group
			end
			group.made[#group.made + 1] = craft
		end
	end
	for _, group in pairs(recipes) do
		for key, value in pairs(ns.Ledger.Summarize(group.made)) do group[key] = value end
	end
	for _, item in ipairs(items) do
		item.key = item.key or format("%d:%d:%s", item.itemID, item.rank, item.kind)
		item.status, item.statusOrder = itemStatus(item)
	end
	return items
end

-- The rows of the list: every item, and under an open one its crafts, newest
-- first (the ones of the same minute as one).
local function withCrafts(items)
	local rows = {}
	for _, item in ipairs(items) do
		rows[#rows + 1] = item
		if expanded[item.key] then
			local made = ns.Ledger.Merge(item.made)
			table.sort(made, function(a, b) return a.t > b.t end)
			for _, craft in ipairs(made) do
				craft.detail = true
				rows[#rows + 1] = craft
			end
		end
	end
	return rows
end

-- The three things that stand out among the items: the one that made the most,
-- the one with the most gold waiting and none sold, and the one furthest under
-- its forecast. Each can be nil.
local function standouts(items)
	local best, stuck, miss
	for _, item in ipairs(items) do
		if item.earned > 0 and (not best or item.earned > best.earned) then best = item end
		if isSellableKind(item.kind) and item.itemID and item.sold == 0 and item.used == 0 and item.unsold > 0
			and (not stuck or item.pending > stuck.pending) then
			stuck = item
		end
		local off = ns.Ledger.Off(item)
		if off and off < 0 and (not miss or item.actual - item.forecast < miss.actual - miss.forecast) then miss = item end
	end
	return best, stuck, miss
end

-- An item's name as a row shows it: in its rarity's color, with its rank, and on
-- Retail the type of craft when it isn't a regular one.
local function itemName(row)
	local name = row.itemID and ns.Format.RarityColored(row.itemID, nameOf(row)) or nameOf(row)
	if C.SHOWS_TYPES and row.kind and row.kind ~= "craft" then
		return name .. rankMarkup(row) .. " " .. Color("muted", C.KIND_SHORT[row.kind] or row.kind)
	end
	-- What a disenchant gave you says so.
	if row.recipeID == ns.Ledger.DISENCHANT then return name .. rankMarkup(row) .. "  " .. Color("muted", "from disenchanting") end
	return name .. rankMarkup(row)
end

---------------------------------------------------------------------------
-- Columns: the first is the name; the others are key, header, width, text and,
-- for sorting, sort (what it sorts by; rows' field or function). left: its text
-- starts at the left. On Crafting a row is an item, one of an open item's crafts
-- (detail), or a month's totals (month).
---------------------------------------------------------------------------

-- Paying under your price source is the good direction.
local function vsMarketText(row)
	if not row.vsMarket then return Color("muted", "-") end
	return Color(row.vsMarket <= 0 and "profit" or "loss", format("%+.0f%%", row.vsMarket * 100))
end

-- How many are gone without a sale: used in your crafts, used yourself, destroyed,
-- given away or written off. With these, Made is Sold plus Gone plus Left.
local function goneCount(row)
	return (row.used or 0) + (row.gone or 0)
end

-- A dash while nothing of it has sold or been used for a profit of its own (what
-- was disenchanted, or used at its cost, has its profit in what it went into),
-- and for a craft whose materials cost isn't known.
local function profitText(row)
	if row.month then return signedMoney(row.earned) end
	if row.noCost or (row.unknown and row.unknown == row.crafts) then return Color("muted", "-") end
	if row.earned == 0 and (row.sold or 0) + (row.used or 0) - (row.usedAtCost or 0) == 0 then return Color("muted", "-") end
	return signedMoney(row.earned)
end

-- Average materials cost per item of the batches you still own (or for an
-- expanded batch row, that batch's materials cost per item).
local function ownedCostText(row)
	if row.month then return Color("muted", "-") end
	if row.detail then
		if row.noCost or not row.qty or row.qty <= 0 then return Color("muted", "-") end
		local text = Money(row.cost / row.qty)
		return (row.left or 0) > 0 and text or Color("muted", text)
	end
	return row.ownedUnitCost and Money(row.ownedUnitCost) or Color("muted", "-")
end

C.COLUMNS = {
	items = {
		{ key = "name", header = "Item", sort = function(row) return nameOf(row):lower() end },
		{ key = "items", header = "Made", width = 56, sort = "items",
			text = function(row) return count(row.detail and row.qty or row.items) end },
		{ key = "sold", header = "Sold", width = 56, sort = "sold",
			text = function(row) return row.month and Color("muted", "-") or count(row.sold) end },
		{ key = "gone", header = "Gone", width = 56, sort = goneCount,
			text = function(row) return row.month and Color("muted", "-") or count(goneCount(row)) end },
		{ key = "unsold", header = "Left", width = 56, sort = "unsold",
			text = function(row)
				if row.month then return Color("muted", "-") end
				return count(row.detail and row.left or row.unsold)
			end },
		-- Of what's left, how many are on the auction house.
		{ key = "posted", header = "Posted", width = 56, sort = "posted",
			text = function(row) return row.month and Color("muted", "-") or count(row.posted) end },
		{ key = "ownedUnitCost", header = "Cost each", width = 98, sort = "ownedUnitCost", text = ownedCostText,
			tip = "Average materials cost per item across the crafted batches you still own (Left > 0). Shows - when none are left." },
		{ key = "earned", header = "Profit", width = 116, sort = "earned", text = profitText },
		{ key = "status", header = "How it's going", width = 256, left = true, sort = "statusOrder",
			text = function(row)
				if row.month then return "" end
				return row.detail and craftStatus(row) or row.status
			end },
	},
	process = {
		{ key = "name", header = "Operation", sort = function(row) return processTitle(row):lower() end },
		{ key = "casts", header = "Casts", width = 76, sort = "casts",
			text = function(row)
				if row.detail then return Color("muted", BreakUpLargeNumbers(row.qty) .. "x") end
				return count(row.casts)
			end },
		{ key = "cost", header = "Input cost", width = 120, sort = "cost",
			text = function(row)
				if row.detail then
					return row.procSide == "in" and Color("loss", Money(row.cost or 0)) or Color("muted", "-")
				end
				return row.cost > 0 and Color("loss", Money(row.cost)) or Color("muted", "-")
			end },
		{ key = "value", header = "Output value", width = 120, sort = "value",
			text = function(row)
				if row.detail then
					return row.procSide == "out" and Color("profit", Money(row.value or 0)) or Color("muted", "-")
				end
				return row.value > 0 and Color("profit", Money(row.value)) or Color("muted", "-")
			end },
		{ key = "profit", header = "Profit / loss", width = 126, sort = "profit",
			text = function(row)
				if row.detail then
					return (row.unit or 0) > 0 and (Money(row.unit) .. Color("muted", " ea")) or Color("muted", "-")
				end
				return signedMoney(row.profit or 0)
			end },
		{ key = "roi", header = "Return", width = 84, sort = "roi",
			text = function(row)
				if row.detail then
					return row.procSide == "out" and Color("muted", format("%.0f%%", (row.share or 0) * 100)) or ""
				end
				return offText(row.roi)
			end },
	},
	sales = {
		{ key = "name", header = "Item", sort = function(row) return nameOf(row):lower() end },
		{ key = "qty", header = "Sold", width = 70, sort = "qty", text = function(row) return count(row.qty) end },
		{ key = "sales", header = "Auctions", width = 76, sort = "sales",
			text = function(row) return row.detail and Color("muted", "1") or count(row.sales) end },
		{ key = "money", header = "Sold for", width = 120, sort = "money",
			text = function(row) return Color("profit", Money(row.money)) end },
		{ key = "unitNet", header = "Avg each", width = 104, sort = "unitNet",
			text = function(row) return plainMoney(row.unitNet) end },
		{ key = "source", header = "Source", width = 104, left = true, sort = "sourceOrder", text = saleSourceText },
		{ key = "lastSold", header = "Last sold", width = 110, sort = "lastSold",
			text = function(row) return row.detail and "" or Color("muted", date("%b %d %H:%M", row.lastSold)) end },
	},
	bought = {
		{ key = "name", header = "Item", sort = function(row) return nameOf(row):lower() end },
		{ key = "qty", header = "Purchased", width = 70, sort = "qty", text = function(row) return count(row.qty) end },
		{ key = "spent", header = "Spent", width = 110, sort = "spent", text = function(row) return Color("loss", Money(row.spent)) end },
		{ key = "unitPaid", header = "Paid each", width = 96, sort = "unitPaid", text = function(row) return Money(row.unitPaid) end },
		{ key = "unitMarket", header = "Price each", width = 96, sort = "unitMarket",
			text = function(row) return plainMoney(row.unitMarket) end },
		{ key = "vsMarket", header = "Vs price", width = 66, sort = "vsMarket", text = vsMarketText },
		{ key = "resold", header = "Resold", width = 50, sort = "resold", text = function(row) return count(row.resold) end },
		{ key = "resaleProfit", header = "Resale profit", width = 104, sort = "resaleProfit", text = function(row)
			return row.resaleProfit and signedMoney(row.resaleProfit) or Color("muted", "-") end },
	},
}

-- Where each column sits in a row `width` wide; the name takes what the others
-- leave. On Crafting it starts after the plus that opens an item.
local function columnPlaces(columns, width)
	local places, right = {}, width - 4
	for i = #columns, 2, -1 do
		local column = columns[i]
		places[i] = { x = right - column.width, width = column.width }
		right = right - column.width - C.CELL_GAP
	end
	local nameX = 4 + ((tab == "items" or tab == "process" or tab == "sales") and C.TOGGLE_SIZE + 4 or 0) + C.ICON_SIZE + 6
	places[1] = { x = nameX, width = right - nameX }
	return places
end

local function sortRows(rows)
	local sort = sorts[tab]
	local valueOf
	for _, column in ipairs(C.COLUMNS[tab]) do
		if column.key == sort.key then valueOf = column.sort end
	end
	local function read(row)
		if type(valueOf) == "function" then return valueOf(row) end
		return row[valueOf]
	end
	table.sort(rows, function(a, b)
		local av, bv = read(a), read(b)
		if (av == nil) ~= (bv == nil) then return av ~= nil end
		if av == bv or av == nil then
			return (a.earned or a.profit or a.money or a.spent or 0) > (b.earned or b.profit or b.money or b.spent or 0)
		end
		if sort.ascending then return av < bv end
		return av > bv
	end)
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function addPair(left, right)
	GameTooltip:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
end

-- What became of the ones that didn't sell at auction.
local function addGone(of)
	if (of.vendored or 0) > 0 then addPair("Of those sold, to a vendor", of.vendored) end
	if (of.consumed or 0) > 0 then addPair("Used yourself or destroyed", of.consumed) end
	if (of.given or 0) > 0 then addPair("Mailed, traded or put in the guild bank", of.given) end
	if (of.written or 0) > 0 then addPair("Written off", of.written) end
end

-- The game's own tooltip of an item (with what price addons add to it), or just
-- the name of a craft that made no item. Then a heading for what the Ledger adds:
-- only what the row doesn't already show.
local function startTooltip(entry)
	if entry.itemID then
		GameTooltip:SetItemByID(entry.itemID)
	else
		GameTooltip:SetText(nameOf(entry))
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("In your Ledger", 1, 0.82, 0)
end

-- One of an open item's crafts. When, who, how many and the profit are in its row.
local function craftTooltip(craft)
	startTooltip(craft)
	local disenchant = craft.recipeID == ns.Ledger.DISENCHANT
	if disenchant then
		addPair("Made by", "Disenchanting")
	elseif C.SHOWS_TYPES then
		addPair("Type", ns.Ledger.KINDS[craft.kind] or craft.kind)
	end
	addPair(disenchant and "Cost of what you disenchanted" or "Materials cost",
		craft.noCost and Color("muted", "Not known") or Money(craft.cost))
	if not craft.noCost and (craft.qty or 0) > 1 then
		addPair("Cost each", Money(craft.cost / craft.qty))
	end
	if craft.noCost then
		-- No forecast either.
	elseif not C.SHOWS_PROCS then
		if craft.expected ~= 0 then addPair("Forecast", signedMoney(craft.expected)) end
	elseif craft.hasProcs then
		if craft.expected ~= 0 then addPair("Forecast without procs", signedMoney(craft.expected)) end
		if craft.forecast ~= craft.expected then addPair("Forecast with average procs", signedMoney(craft.forecast)) end
		addPair("Procs added", procsText(craft.procGain))
	elseif craft.forecast ~= 0 then
		addPair("Forecast with average procs", signedMoney(craft.forecast))
	end
	if isSellableKind(craft.kind) and craft.itemID then
		if craft.unit > 0 then addPair("Worth each when crafted", Money(craft.unit)) end
		if craft.sold > 0 then
			addPair("Sold for", Money(craft.money))
			addPair("Sold each", Money(craft.money / craft.sold))
		end
		if craft.used > 0 then addPair("Used in your crafts", craft.used) end
		if craft.usedAtCost > 0 then addPair("Of those, counted at their cost", craft.usedAtCost) end
		if craft.disenchanted > 0 then addPair("Of those, disenchanted", craft.disenchanted) end
		addGone(craft)
		if (craft.posted or 0) > 0 then addPair("On the auction house", craft.posted) end
	elseif not isSellableKind(craft.kind) then
		if not craft.noCost then addPair("Paid", Money(craft.money)) end
	end
	GameTooltip:AddLine(" ")
	if craft.noCost then
		GameTooltip:AddLine(C.NO_COST, 1, 0.82, 0, true)
		GameTooltip:AddLine(" ")
	end
	GameTooltip:AddLine(C.MATCH_NOTE, 0.53, 0.53, 0.53, true)
end

-- An item. How many were made, sold, gone and left, and the profit, are in its row.
local function itemTooltip(item)
	startTooltip(item)
	if C.SHOWS_TYPES then addPair("Type", ns.Ledger.KINDS[item.kind] or item.kind) end
	addPair("Materials cost", Money(item.cost))
	if item.ownedUnitCost then
		addPair(format("Cost each (%s left)", BreakUpLargeNumbers(item.ownedQty)), Money(item.ownedUnitCost))
	end
	if item.unitCost then
		addPair(item.ownedUnitCost and "Cost each (all made)" or "Cost each", Money(item.unitCost))
	end
	if item.unitPrice then
		addPair(isSellableKind(item.kind) and "Expected sale price each" or "Expected pay each", Money(item.unitPrice))
	end
	if item.unitSold then addPair("Sold each", Money(item.unitSold)) end
	if item.unitProfit then addPair("Profit each", signedMoney(item.unitProfit)) end
	if item.margin then addPair("Margin on what sold", marginText(item.margin)) end
	if item.days then addPair("Days to sell", format("%.1f", item.days)) end
	if item.used > 0 then addPair("Used in your crafts", item.used) end
	if (item.disenchanted or 0) > 0 then addPair("Of those, disenchanted", item.disenchanted) end
	addGone(item)
	if item.posted > 0 then
		addPair("On the auction house", format("%s, for %s", BreakUpLargeNumbers(item.posted), Money(item.postedMoney)))
	end
	if item.unsold > item.posted then addPair("Left and not posted", item.unsold - item.posted) end
	if item.pending > 0 then addPair("Worth when crafted, what's left", Money(item.pending)) end
	if item.forecast ~= 0 then
		addPair("Forecast for what's done", signedMoney(item.forecast))
		if item.unitProcs and C.SHOWS_PROCS then addPair("Procs added", procsText(item.procs)) end
		addPair("Off by", offText(ns.Ledger.Off(item)))
	end
end

-- Something you bought. What you paid and resold it for is in its row.
local function boughtTooltip(row)
	startTooltip(row)
	addPair("Bought from", row.source == "vendor" and "Vendors" or "The auction house")
end

local function addSaleBreakdown(row)
	if (row.crafted or 0) > 0 then
		addPair("From your crafts", format("%s for %s", BreakUpLargeNumbers(row.crafted), Money(row.craftedMoney)))
	end
	if (row.resold or 0) > 0 then
		addPair("Resold purchases", format("%s for %s", BreakUpLargeNumbers(row.resold), Money(row.resoldMoney)))
	end
	if (row.other or 0) > 0 then
		addPair("Other auctions", format("%s for %s", BreakUpLargeNumbers(row.other), Money(row.otherMoney)))
	end
	if (row.costed or 0) > 0 then
		addPair("Known cost", Money(row.cost))
		addPair(row.costed < row.qty and "Profit (on costed items)" or "Profit", signedMoney(row.costedMoney - row.cost))
	end
end

local function saleItemTooltip(row)
	resolveSaleItemID(row)
	startTooltip(row)
	addPair("Auction sales", BreakUpLargeNumbers(row.sales))
	addPair("Total sold", BreakUpLargeNumbers(row.qty))
	addPair("Sold for (after cut)", Money(row.money))
	addPair("Avg net each", Money(row.unitNet))
	if (row.unitGross or 0) > 0 then addPair("Avg buyout each", Money(row.unitGross)) end
	addSaleBreakdown(row)
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(expanded[row.key] and "Click: hide individual sales" or "Click: show individual sales", 0.6, 0.6, 0.6)
end

local function saleDetailTooltip(row)
	resolveSaleItemID(row)
	startTooltip(row)
	addPair("Character", ns.Ranks.CharacterName(row.character or "?"))
	addPair("When", date("%b %d %H:%M", row.t))
	addPair("Source", saleSourceText(row))
	addPair("Quantity", BreakUpLargeNumbers(row.qty))
	addPair("Sold for (after cut)", Money(row.money))
	addPair("Net each", Money(row.unitNet))
	if (row.unit or 0) > 0 then addPair("Buyout each", Money(row.unit)) end
	addSaleBreakdown(row)
end

local function processItemText(entry)
	local raw = ns.Ledger.ItemName(entry.itemID)
	local colored = ns.Format.RarityColored(entry.itemID, raw)
	if raw:find("|A:", 1, true) then return colored end
	if entry.rank and entry.rank > 0 then return colored .. rankMarkup(entry) end
	local icon = entry.itemID and ns.Blizzard and ns.Blizzard.ReagentQualityMarkup
		and ns.Blizzard.ReagentQualityMarkup(entry.itemID)
	return icon and (colored .. " " .. icon) or colored
end

local function processTooltip(row)
	if row.detail then
		startTooltip(row)
		addPair(row.procSide == "in" and "Consumed" or "Received", BreakUpLargeNumbers(row.qty))
		if (row.unit or 0) > 0 then addPair("Avg unit price", Money(row.unit)) end
		if row.procSide == "in" then
			addPair("Total input cost", Color("loss", Money(row.cost or 0)))
		else
			addPair("Total output value", Color("profit", Money(row.value or 0)))
			if (row.share or 0) > 0 then addPair("Share of output value", format("%.0f%%", row.share * 100)) end
		end
		return
	end
	GameTooltip:SetText(processTitle(row))
	if row.profession then GameTooltip:AddLine(row.profession, 0.7, 0.7, 0.7) end
	GameTooltip:AddLine(" ")
	addPair("Casts", BreakUpLargeNumbers(row.casts))
	addPair("Input cost", Color("loss", Money(row.cost)))
	addPair("Output value", Color("profit", Money(row.value)))
	addPair("Net profit / loss", signedMoney(row.profit))
	if row.roi then addPair("Return", offText(row.roi)) end
	if #(row.inputs or {}) > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Consumed", 1, 0.82, 0)
		for _, inp in ipairs(row.inputs) do
			addPair(format("%sx %s", BreakUpLargeNumbers(inp.qty), processItemText(inp)), Money(inp.cost))
		end
	end
	if #(row.outputs or {}) > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Received", 1, 0.82, 0)
		for _, out in ipairs(row.outputs) do
			addPair(format("%sx %s", BreakUpLargeNumbers(out.qty), processItemText(out)), Money(out.value))
		end
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(expanded[row.key] and "Click: hide consumed & received items" or "Click: show consumed & received items", 0.6, 0.6, 0.6)
end

local function showRowTooltip(button)
	local row = button.row
	if not row or row.heading or row.month then return end
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	if tab == "bought" then
		boughtTooltip(row)
	elseif tab == "process" then
		processTooltip(row)
	elseif tab == "sales" then
		if row.detail then
			saleDetailTooltip(row)
		else
			saleItemTooltip(row)
		end
	elseif row.detail then
		craftTooltip(row)
	else
		itemTooltip(row)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(expanded[row.key] and "Click: hide its crafts" or "Click: show its crafts", 0.6, 0.6, 0.6)
		if row.itemID and isSellableKind(row.kind) then
			GameTooltip:AddLine("Right-click: write off what's left", 0.6, 0.6, 0.6)
		end
	end
	GameTooltip:Show()
end

-- How many of an item, of its rank and type, are on record as left in all
-- (respecting the character filter, across any time range), plus per-character totals.
local function leftInAll(item)
	local left, byChar = 0, {}
	for _, craft in ipairs(crafts or {}) do
		if craft.itemID == item.itemID and craft.rank == item.rank and craft.kind == item.kind
			and (not characterFilter or craft.character == characterFilter) and craft.left > 0 then
			left = left + craft.left
			local ch = craft.character or "?"
			byChar[ch] = (byChar[ch] or 0) + craft.left
		end
	end
	return left, byChar
end

-- An item's right-click menu: write off what's left of it (you don't have it any
-- more, and it didn't sell), or take its write-offs back.
local function showItemMenu(button, item)
	local left, byChar = leftInAll(item)
	MenuUtil.CreateContextMenu(button, function(_, root)
		root:CreateTitle(nameOf(item))
		local writeOff = root:CreateButton(left > 0 and format("Write off the %s left", BreakUpLargeNumbers(left))
			or "Nothing left to write off", function()
			local entries = {}
			for ch, qty in pairs(byChar) do
				entries[#entries + 1] = { itemID = item.itemID, qty = qty, rank = item.rank, character = ch }
			end
			ns.Ledger.WriteOff(entries, characterFilter)
		end)
		writeOff:SetEnabled(left > 0)
		if item.written > 0 then
			root:CreateButton("Take its write-offs back", function() ns.Ledger.TakeBack(item.itemID, item.rank, characterFilter) end)
		end
	end)
end

-- A click on an item opens it on its crafts or sales, or closes it again. A right-click
-- on Crafting has its menu.
local function onRowClick(button, mouseButton)
	local row = button.row
	if (tab ~= "items" and tab ~= "process" and tab ~= "sales") or not (row and row.key) then return end
	if mouseButton == "RightButton" then
		GameTooltip:Hide()
		if tab == "items" and row.itemID and isSellableKind(row.kind) then showItemMenu(button, row) end
		return
	end
	expanded[row.key] = not expanded[row.key] or nil
	GameTooltip:Hide()
	LedgerWindow.Render()
end

local function createRow(button)
	button.cells = {}
	local highlight = button:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	highlight:SetColorTexture(1, 1, 1, 0.08)
	button.toggle = button:CreateTexture(nil, "ARTWORK")
	button.toggle:SetSize(C.TOGGLE_SIZE, C.TOGGLE_SIZE)
	button.toggle:SetPoint("LEFT", 4, 0)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetSize(C.ICON_SIZE, C.ICON_SIZE)
	button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.stripe = button:CreateTexture(nil, "BACKGROUND")
	button.stripe:SetAllPoints()
	button.stripe:SetColorTexture(1, 1, 1, 0.035)
	-- Behind an open item's crafts, so they read as part of it.
	button.shade = button:CreateTexture(nil, "BACKGROUND")
	button.shade:SetAllPoints()
	button.shade:SetColorTexture(0, 0, 0, 0.32)
	button.rule = button:CreateTexture(nil, "ARTWORK")
	button.rule:SetHeight(1)
	button.rule:SetPoint("BOTTOMLEFT", 4, 1)
	button.rule:SetPoint("BOTTOMRIGHT", -4, 1)
	button.rule:SetColorTexture(1, 0.82, 0, 0.3)
	button:SetScript("OnEnter", showRowTooltip)
	button:SetScript("OnLeave", GameTooltip_Hide)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:SetScript("OnClick", onRowClick)
end

local function cellOf(button, index)
	local cell = button.cells[index]
	if not cell then
		cell = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		cell:SetWordWrap(false)
		button.cells[index] = cell
	end
	return cell
end

local function drawRow(button, row)
	if not button.cells then createRow(button) end
	button.row = row
	local columns = C.COLUMNS[tab]
	local places = columnPlaces(columns, scrollBox:GetWidth())
	for i, cell in ipairs(button.cells) do cell:SetShown(i <= #columns) end
	for i, column in ipairs(columns) do
		local cell = cellOf(button, i)
		cell:Show()
		cell:ClearAllPoints()
		cell:SetPoint("LEFT", button, "LEFT", places[i].x, 0)
		cell:SetWidth(places[i].width)
		cell:SetJustifyH((i == 1 or column.left) and "LEFT" or "RIGHT")
		if row.heading then
			cell:SetText("")
		elseif i > 1 then
			cell:SetText(column.text(row))
		end
	end

	local opens = (tab == "items" or tab == "process" or tab == "sales") and row.key ~= nil
	button.stripe:SetShown(row.stripe == true)
	button.shade:SetShown(row.detail == true)
	button.rule:SetShown(row.heading ~= nil)
	button.toggle:SetShown(opens)
	if opens then button.toggle:SetTexture(expanded[row.key] and C.MINUS or C.PLUS) end
	if not row.itemID and not row.heading and not row.month and tab == "sales" then resolveSaleItemID(row) end
	local first = button.cells[1]
	local iconTexture
	if tab == "process" and not row.heading then
		if row.detail and row.itemID then
			iconTexture = C_Item.GetItemIconByID(row.itemID)
		elseif row.primaryInputID then
			iconTexture = C_Item.GetItemIconByID(row.primaryInputID)
		elseif row.recipeID and row.recipeID > 0 and C_Spell and C_Spell.GetSpellTexture then
			iconTexture = C_Spell.GetSpellTexture(row.recipeID)
		end
	elseif row.itemID ~= nil and not row.detail then
		iconTexture = C_Item.GetItemIconByID(row.itemID)
	end
	local hasIcon = iconTexture ~= nil
	button.icon:SetShown(hasIcon)
	if row.heading then
		first:ClearAllPoints()
		first:SetPoint("LEFT", button, "LEFT", 4, 0)
		first:SetWidth(places[1].x + places[1].width - 4)
		first:SetText(Color("heading", row.heading))
	elseif row.label then
		first:SetText(row.label)
	elseif tab == "process" then
		if row.detail then
			local tag = row.procSide == "in" and Color("loss", "Consumed") or Color("profit", "Received")
			first:SetText(tag .. "   " .. processItemText(row))
		else
			first:SetText(processTitle(row))
		end
	elseif row.detail then
		if tab == "sales" then
			first:SetText(Color("muted", date("%b %d %H:%M", row.t)) .. "   " .. ns.Ranks.CharacterName(row.character or "?"))
		else
			-- One of an open item's crafts: when, who, and how many crafts it stands for.
			local what = row.recipeID == ns.Ledger.DISENCHANT and "disenchant" or "craft"
			local many = row.count > 1 and format("   %d %ss", row.count, what) or (what == "disenchant" and "   disenchant" or "")
			first:SetText(Color("muted", date("%b %d %H:%M", row.t)) .. "   " .. ns.Ranks.CharacterName(row.character or "?")
				.. Color("muted", many))
		end
	else
		first:SetText(itemName(row))
	end
	if hasIcon then
		button.icon:ClearAllPoints()
		button.icon:SetPoint("LEFT", button, "LEFT", places[1].x - C.ICON_SIZE - 6, 0)
		button.icon:SetTexture(iconTexture)
	end
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function createHeader()
	local header = CreateFrame("Button", nil, frame)
	header.text = header:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	header.text:SetAllPoints()
	header.arrow = ns.UI.CreateSortArrow(header)
	header:SetScript("OnClick", function(self)
		local current = sorts[tab]
		if not (current and self.sortKey) then return end
		if current.key == self.sortKey then
			current.ascending = not current.ascending
		else
			current.key, current.ascending = self.sortKey, false
		end
		LedgerWindow.Render()
	end)
	header:SetScript("OnEnter", function(self)
		if not self.tip then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(self.tipTitle or "")
		GameTooltip:AddLine(self.tip, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	header:SetScript("OnLeave", GameTooltip_Hide)
	return header
end

local function drawHeaders()
	local columns = C.COLUMNS[tab]
	local places = columnPlaces(columns, scrollBox:GetWidth())
	for _, header in ipairs(headers) do header:Hide() end
	local sort = sorts[tab]
	for i, column in ipairs(columns) do
		local header = headers[i]
		if not header then
			header = createHeader()
			headers[i] = header
		end
		local left = i == 1 or column.left
		header:ClearAllPoints()
		header:SetPoint("BOTTOMLEFT", scrollBox, "TOPLEFT", places[i].x, 0)
		header:SetSize(places[i].width, C.HEADER_HEIGHT)
		header.sortKey = column.sort and column.key or nil
		header.tipTitle = column.header
		header.tip = column.tip
		header.text:SetJustifyH(left and "LEFT" or "RIGHT")
		local sorted = sort.key == column.key
		header.text:SetText(sorted and Color("heading", column.header) or column.header)
		header.arrow:SetShown(sorted)
		if sorted then
			ns.UI.PositionSortArrow(header.arrow, sort.ascending, header, header.text:GetStringWidth(), left)
		end
		header:Show()
	end
end

-- One of the three totals: its number, a line under it, and what its tooltip
-- says: a text, or a function that adds its lines to the tooltip.
local function setTile(index, value, sub, note)
	local tile = tiles[index]
	tile.label = C.TILE_LABELS[tab][index]
	tile.name:SetText(tile.label)
	tile.value:SetText(value)
	tile.sub:SetText(Color("muted", sub))
	tile.note = note
end

-- The crafts with no materials cost on record, in a sentence: the totals leave
-- them out, since they have no profit to add up. Nil when there are none.
local function unknownText(total)
	if total.unknown == 0 then return end
	local text = format("%s crafts are left out of these totals: they were crafted while the Craftonomics panel "
		.. "wasn't showing their recipe, so what their materials cost isn't known.", BreakUpLargeNumbers(total.unknown))
	if total.unknownSold > 0 then
		text = text .. format(" %s of them sold, for %s.", BreakUpLargeNumbers(total.unknownSold), Money(total.unknownMoney))
	end
	if total.unknownLeft > 0 then
		text = text .. format(" %s are left, worth %s when crafted.", BreakUpLargeNumbers(total.unknownLeft),
			Money(total.unknownWorth))
	end
	return text
end

-- Crafting's totals: the profit so far, what's on the auction house, and the
-- profit if that sells too. Each counts only the crafts with a materials cost on
-- record, so the numbers on it belong together, and its tooltip shows the sum.
local function drawTiles(total, parts)
	local off = ns.Ledger.Off(total)
	local leftOut = unknownText(total)
	local function addLeftOut(tip)
		if not leftOut then return end
		tip:AddLine(" ")
		tip:AddLine(leftOut, 0.6, 0.6, 0.6, true)
	end
	local toCome = parts.ifAll

	setTile(1, signedMoney(total.earned),
		format("%s sold for %s", BreakUpLargeNumbers(total.knownSold), Money(total.knownMoney)),
		function(tip)
			tip:AddLine("Orders when they're done, regular crafts as they sell, each minus its materials.", 1, 1, 1, true)
			tip:AddLine(" ")
			addPair("Sold for", Money(total.knownMoney))
			addPair("Materials of what sold", Color("loss", "-" .. Money(total.soldCost)))
			if math.abs(total.usedGain) >= 1 then addPair("Made by items used in your own crafts", signedMoney(total.usedGain)) end
			addPair("Profit so far", signedMoney(total.earned))
			if math.abs(total.usedGain) >= 1 then
				tip:AddLine(" ")
				tip:AddLine("An item you crafted and then used in another craft counts as sold to that craft, for what it "
					.. "was worth then.", 0.6, 0.6, 0.6, true)
			end
			addLeftOut(tip)
			if off then
				tip:AddLine(" ")
				tip:AddLine(C.SHOWS_PROCS
					and format("Against the forecast: leaving procs out, what's done made %s, forecast %s. Procs added %s.",
						signedMoney(total.actual), signedMoney(total.forecast), procsText(total.procs))
					or format("Against the forecast: what's done made %s, forecast %s.", signedMoney(total.actual),
						signedMoney(total.forecast)), 1, 1, 1, true)
			end
		end)

	local kept = total.unsold - total.posted
	setTile(2, plainMoney(total.knownPostedMoney),
		total.knownPosted > 0 and format("%s items, cost %s", BreakUpLargeNumbers(total.knownPosted), Money(total.postedCost))
			or "nothing posted",
		function(tip)
			tip:AddLine("What you crafted that's on the auction house right now, for what you posted it for.", 1, 1, 1, true)
			tip:AddLine(" ")
			addPair(format("Posted for (after %d%% AH cut)", ns.AH_CUT * 100), Money(total.knownPostedMoney))
			addPair("Their materials", Color("loss", "-" .. Money(total.postedCost)))
			addPair("They'd make", signedMoney(toCome))
			if kept > 0 then
				tip:AddLine(" ")
				tip:AddLine(format("Not posted: %s items you still have, worth %s when crafted. They aren't counted "
					.. "here.", BreakUpLargeNumbers(kept), Money(total.keptWorth)), 1, 1, 1, true)
			end
			addLeftOut(tip)
			tip:AddLine(" ")
			tip:AddLine(C.POSTED_NOTE, 0.6, 0.6, 0.6, true)
		end)

	setTile(3, signedMoney(total.earned + toCome),
		format("so far %s %s posted", toCome < 0 and "-" or "+", Money(math.abs(toCome))),
		function(tip)
			tip:AddLine("The profit so far, plus what the items on the auction house make if they sell for what "
				.. "you posted them for.", 1, 1, 1, true)
			tip:AddLine(" ")
			addPair("Profit so far", signedMoney(total.earned))
			addPair("What's on the auction house would make", signedMoney(toCome))
			addPair("If it all sells", signedMoney(total.earned + toCome))
			if kept > 0 then
				tip:AddLine(" ")
				tip:AddLine(format("The %s items you still have and haven't posted aren't counted.",
					BreakUpLargeNumbers(kept)), 0.6, 0.6, 0.6, true)
			end
			addLeftOut(tip)
		end)
end

-- Sales' totals: total net auction gold, how much came from crafts, and how much
-- came from non-crafted auctions (resold purchases and other auctions).
local function drawSalesTiles(list)
	local totalQty, totalMoney = 0, 0
	local craftedQty, craftedMoney, resoldQty, resoldMoney, otherQty, otherMoney = 0, 0, 0, 0, 0, 0
	for _, entry in ipairs(list) do
		totalQty = totalQty + (entry.qty or 0)
		totalMoney = totalMoney + (entry.money or 0)
		craftedQty = craftedQty + (entry.crafted or 0)
		craftedMoney = craftedMoney + (entry.craftedMoney or 0)
		resoldQty = resoldQty + (entry.resold or 0)
		resoldMoney = resoldMoney + (entry.resoldMoney or 0)
		otherQty = otherQty + (entry.other or 0)
		otherMoney = otherMoney + (entry.otherMoney or 0)
	end
	local nonCraftedQty = resoldQty + otherQty
	local nonCraftedMoney = resoldMoney + otherMoney
	setTile(1, totalMoney > 0 and Color("profit", Money(totalMoney)) or Color("muted", "-"),
		format("%s items in %s sales", BreakUpLargeNumbers(totalQty), BreakUpLargeNumbers(#list)),
		function(tip)
			tip:AddLine("All auction house sales in this time, after the auction house cut.", 1, 1, 1, true)
			tip:AddLine(" ")
			addPair("From your crafts", format("%s for %s", BreakUpLargeNumbers(craftedQty), Money(craftedMoney)))
			addPair("Resold purchases", format("%s for %s", BreakUpLargeNumbers(resoldQty), Money(resoldMoney)))
			addPair("Other auctions", format("%s for %s", BreakUpLargeNumbers(otherQty), Money(otherMoney)))
			addPair("Total sold", Money(totalMoney))
		end)
	local craftedShare = totalMoney > 0 and craftedMoney / totalMoney * 100 or 0
	setTile(2, craftedMoney > 0 and Money(craftedMoney) or Color("muted", "-"),
		craftedQty > 0 and format("%s items (%.0f%% of gold)", BreakUpLargeNumbers(craftedQty), craftedShare)
			or "none matched to crafts",
		"Auction sales matched to crafts recorded in the Ledger.")
	local otherShare = totalMoney > 0 and nonCraftedMoney / totalMoney * 100 or 0
	setTile(3, nonCraftedMoney > 0 and Money(nonCraftedMoney) or Color("muted", "-"),
		nonCraftedQty > 0 and format("%s items (%.0f%% of gold)", BreakUpLargeNumbers(nonCraftedQty), otherShare)
			or "none",
		function(tip)
			tip:AddLine("Auction sales not matched to a craft: items you bought and resold, loot, drops, gathered materials, or items from before the Ledger.", 1, 1, 1, true)
			tip:AddLine(" ")
			addPair("Resold purchases", format("%s for %s", BreakUpLargeNumbers(resoldQty), Money(resoldMoney)))
			addPair("Other auctions", format("%s for %s", BreakUpLargeNumbers(otherQty), Money(otherMoney)))
		end)
end

-- Purchases' totals: what you spent, how that compares with your price source at
-- the time, and what you made reselling.
local function drawBoughtTiles(rows)
	local spent, qty, paid, worth, resale, resold = 0, 0, 0, 0, 0, 0
	for _, row in ipairs(rows) do
		spent, qty = spent + row.spent, qty + row.qty
		paid, worth = paid + row.marketPaid, worth + row.marketWorth
		resale, resold = resale + (row.resaleProfit or 0), resold + row.resold
	end
	setTile(1, spent > 0 and Color("loss", Money(spent)) or Color("muted", "-"),
		format("%s items bought", BreakUpLargeNumbers(qty)),
		"What you paid on the auction house and to vendors in this time. It isn't added to what your crafts' "
			.. "materials cost, or what you buy and then use would count twice.")
	local against = worth > 0 and (paid - worth) / worth
	setTile(2, against and Color(against <= 0 and "profit" or "loss", format("%+.0f%%", against * 100)) or Color("muted", "-"),
		"what you paid, against your price then",
		"What you paid for the items that had a price at the time, against that price. Under it is the good direction.")
	setTile(3, resold > 0 and signedMoney(resale) or Color("muted", "-"),
		format("%s resold", BreakUpLargeNumbers(resold)),
		"A sale no craft of yours explains counts toward what you bought of that item: this is what those sold for, "
			.. "minus what you paid for them.")
end

-- The bar of where the gold put into materials went, with what each part is
-- under it.
local function drawFlow(parts)
	local all = parts.sold + parts.posted + parts.kept + parts.used + parts.gone
	flow.title:SetText(all > 0 and format("Where the %s you put into materials went", Money(all))
		or "Where the gold you put into materials went")
	flow.none:SetShown(all == 0)
	local x, legend = 0, {}
	for index, part in ipairs(C.FLOW_PARTS) do
		local amount = parts[part.key]
		local segment = flow.segments[index]
		local size = all > 0 and amount / all * flow.barWidth or 0
		segment:SetShown(size >= 1)
		if size >= 1 then
			segment:ClearAllPoints()
			segment:SetPoint("LEFT", flow.bar, "LEFT", x, 0)
			segment:SetSize(size, C.FLOW_BAR_HEIGHT)
			x = x + size
		end
		segment.amount, segment.share = amount, all > 0 and amount / all or 0
		local color = part.color
		legend[index] = format("|T%s:10:10:0:0:8:8:0:8:0:8:%d:%d:%d|t %s %s", C.WHITE, math.floor(color[1] * 255),
			math.floor(color[2] * 255), math.floor(color[3] * 255), part.name,
			amount > 0 and Money(amount) or Color("muted", "-"))
	end
	flow.legend:SetText(all > 0 and table.concat(legend, "   ") or "")
end

-- The three things that stand out, each an item with a few words on it. A click
-- on one shows only that item, opened on its crafts.
local function drawCards(items)
	local best, stuck, miss = standouts(items)
	local picks = { best or false, stuck or false, miss or false }
	local words = {}
	if best then
		words[1] = signedMoney(best.earned) .. Color("muted", format(", %s of %s sold", BreakUpLargeNumbers(best.sold),
			BreakUpLargeNumbers(best.items)))
	end
	if stuck then
		local days = daysWaiting(stuck)
		words[2] = Color("muted", stuck.posted == 0 and format("%s made, none posted", BreakUpLargeNumbers(stuck.items))
			or days >= 1 and format("%s made, none sold in %d days", BreakUpLargeNumbers(stuck.items), days)
			or format("%s made, none sold yet", BreakUpLargeNumbers(stuck.items)))
	end
	if miss then
		words[3] = Color("loss", format("%.0f%% under", -ns.Ledger.Off(miss) * 100)) .. Color("muted", " its forecast")
	end
	for index, card in ipairs(cards) do
		local item = picks[index] or nil
		card.item = item
		card.tip = nil
		card.title:SetText(Color(C.CARDS[index].color, C.CARDS[index].title))
		if item then
			local icon = item.itemID and C_Item.GetItemIconByID(item.itemID)
			card.text:SetText((icon and format("|T%s:16|t ", icon) or "") .. itemName(item) .. "    " .. words[index])
		else
			card.text:SetText(Color("muted", C.CARDS[index].none))
		end
	end
end

local function hourRangeText(startHour, span)
	return format("%02d:00-%02d:00", startHour, (startHour + span) % 24)
end

local function hourContained(hour, startHour, span)
	if not (startHour and span and span > 0) then return false end
	return (hour - startHour) % 24 < span
end

local function drawSalesChart(timing)
	local chart = salesChart
	local bySales = chart.mode == "sales"
	chart.title:SetText(bySales and "Sales by hour (auctions)" or "Sales by hour (gold)")
	chart.toggleText:SetText(bySales and "By: Sales" or "By: Gold")
	local hasAny = timing.totalSales > 0
	chart.none:SetShown(not hasAny)
	chart.barArea:SetShown(hasAny)
	for _, label in ipairs(chart.ticks) do label:SetShown(hasAny) end
	if not hasAny then return end

	local maxVal = timing.maxHourValue
	local areaHeight = chart.barHeight
	local bestWin, weakWin = timing.bestWindow, timing.weakWindow
	local weakHour = timing.weakActiveHour
	for h = 0, 23 do
		local bar = chart.bars[h]
		local bucket = timing.hours[h]
		bar.bucket, bar.timing = bucket, timing
		local v = bySales and bucket.sales or bucket.money
		local inBest = bestWin and bucket.sales > 0 and hourContained(h, bestWin.start, bestWin.span)
		local isWeak = (weakHour and h == weakHour.hour)
			or (weakWin and hourContained(h, weakWin.start, weakWin.span))
		bar.role = inBest and "Strongest hours to post"
			or (isWeak and "Weakest active hour" or (bucket.sales == 0 and "No sales in this hour" or nil))
		if v > 0 and maxVal > 0 then
			bar.fill:SetHeight(math.max(math.floor(v / maxVal * areaHeight + 0.5), 3))
			if inBest then
				bar.fill:SetColorTexture(0.30, 0.80, 0.40, 0.95)
			elseif isWeak then
				bar.fill:SetColorTexture(0.85, 0.35, 0.32, 0.95)
			else
				bar.fill:SetColorTexture(0.90, 0.68, 0.22, 0.90)
			end
		else
			bar.fill:SetHeight(2)
			bar.fill:SetColorTexture(1, 1, 1, 0.10)
		end
	end
end

local function drawSalesCards(timing)
	local hasAny = timing.totalSales > 0
	local best = timing.bestWindow
	cards[1].title:SetText(Color("good", "Strongest hours to post"))
	cards[1].item = nil
	if best then
		local share = timing.totalMoney > 0 and (best.money / timing.totalMoney * 100) or 0
		cards[1].text:SetText(hourRangeText(best.start, best.span) .. "   " .. Money(best.money)
			.. Color("muted", format(" (%.0f%%, %s sales)", share, BreakUpLargeNumbers(best.sales))))
		cards[1].tip = function(tip)
			tip:SetText("Strongest hours to post")
			tip:AddLine("Hours when your auctions most often sell (estimated 1 hour before mail arrived, local time).",
				1, 1, 1, true)
			tip:AddLine(" ")
			addPair("Best window", format("%s (%s, %s sales)", hourRangeText(best.start, best.span),
				Money(best.money), BreakUpLargeNumbers(best.sales)))
			if timing.bestHour then
				addPair("Peak single hour", format("%s (%s)", hourRangeText(timing.bestHour.hour, 1),
					Money(timing.bestHour.money)))
			end
			tip:AddLine(" ")
			tip:AddLine("Top hours", 1, 0.82, 0)
			for i = 1, math.min(5, #timing.topHours) do
				local hb = timing.topHours[i]
				local hShare = timing.totalMoney > 0 and (hb.money / timing.totalMoney * 100) or 0
				addPair(hourRangeText(hb.hour, 1), format("%s (%.0f%%) · %s sales", Money(hb.money), hShare,
					BreakUpLargeNumbers(hb.sales)))
			end
		end
	else
		cards[1].text:SetText(Color("muted", "No sales in this time"))
		cards[1].tip = nil
	end

	cards[2].title:SetText(Color("loss", "Weakest hours to post"))
	cards[2].item = nil
	local dead, slowWin = timing.deadZone, timing.weakWindow
	if not hasAny then
		cards[2].text:SetText(Color("muted", "No sales in this time"))
		cards[2].tip = nil
	else
		if dead then
			cards[2].text:SetText(hourRangeText(dead.start, dead.span)
				.. Color("muted", format("   No sales (%d quiet %s)", dead.span, dead.span == 1 and "hour" or "hours")))
		elseif slowWin then
			local share = timing.totalMoney > 0 and (slowWin.money / timing.totalMoney * 100) or 0
			cards[2].text:SetText(hourRangeText(slowWin.start, slowWin.span) .. "   " .. Money(slowWin.money)
				.. Color("muted", format(" (%.0f%%, %s sales)", share, BreakUpLargeNumbers(slowWin.sales))))
		else
			cards[2].text:SetText(Color("muted", "All hours look steady"))
		end
		cards[2].tip = function(tip)
			tip:SetText("Weakest hours to post")
			tip:AddLine("Quiet hours with zero or the fewest sales (estimated 1 hour before mail arrived, local time).",
				1, 1, 1, true)
			tip:AddLine(" ")
			if dead then
				addPair("Longest quiet stretch", format("%s (%d %s, 0 sales)", hourRangeText(dead.start, dead.span),
					dead.span, dead.span == 1 and "hour" or "hours"))
			elseif slowWin then
				addPair("Slowest 3-hour window", format("%s (%s, %s sales)", hourRangeText(slowWin.start, slowWin.span),
					Money(slowWin.money), BreakUpLargeNumbers(slowWin.sales)))
			end
			if timing.weakActiveHour then
				addPair("Slowest active hour", format("%s (%s, %s sales)",
					hourRangeText(timing.weakActiveHour.hour, 1), Money(timing.weakActiveHour.money),
					BreakUpLargeNumbers(timing.weakActiveHour.sales)))
			end
			if #timing.slowHours > 0 then
				tip:AddLine(" ")
				tip:AddLine("Slowest active hours", 1, 0.82, 0)
				for i = 1, math.min(5, #timing.slowHours) do
					local hb = timing.slowHours[i]
					addPair(hourRangeText(hb.hour, 1), format("%s · %s sales", Money(hb.money),
						BreakUpLargeNumbers(hb.sales)))
				end
			end
		end
	end

	local bestDay = timing.bestWeekday
	cards[3].title:SetText(Color("heading", "Best day of the week"))
	cards[3].item = nil
	if bestDay then
		local share = timing.totalMoney > 0 and (bestDay.money / timing.totalMoney * 100) or 0
		cards[3].text:SetText(bestDay.name .. "   " .. Money(bestDay.money)
			.. Color("muted", format(" (%.0f%%, %s sales)", share, BreakUpLargeNumbers(bestDay.sales))))
		cards[3].tip = function(tip)
			tip:SetText("Sales by day of the week")
			addPair("Strongest day", format("%s (%s, %.0f%%)", bestDay.name, Money(bestDay.money), share))
			if timing.weakWeekday and timing.weakWeekday ~= bestDay then
				addPair("Slowest active day", format("%s (%s, %s sales)", timing.weakWeekday.name,
					Money(timing.weakWeekday.money), BreakUpLargeNumbers(timing.weakWeekday.sales)))
			end
			tip:AddLine(" ")
			for d = 1, 7 do
				local wb = timing.weekdays[d]
				local dShare = timing.totalMoney > 0 and (wb.money / timing.totalMoney * 100) or 0
				addPair(wb.name, wb.sales > 0 and format("%s (%.0f%%) · %s sales", Money(wb.money), dShare,
					BreakUpLargeNumbers(wb.sales)) or Color("muted", "-"))
			end
		end
	else
		cards[3].text:SetText(Color("muted", "No sales in this time"))
		cards[3].tip = nil
	end
end

local function drawProcessTiles(list, groups)
	local totalCost, totalValue, totalProfit, totalCasts = 0, 0, 0, 0
	for _, entry in ipairs(list) do
		totalCost = totalCost + (entry.cost or 0)
		totalValue = totalValue + (entry.value or 0)
		totalProfit = totalProfit + (entry.profit or 0)
		totalCasts = totalCasts + (entry.casts or 1)
	end
	setTile(1, totalCost > 0 and Color("loss", Money(totalCost)) or Color("muted", "-"),
		format("%s casts across %s operations", BreakUpLargeNumbers(totalCasts), BreakUpLargeNumbers(#groups)),
		"Actual cost of materials consumed in processing operations (after Resourcefulness refunds), using your active Material price source.")
	setTile(2, totalValue > 0 and Color("profit", Money(totalValue)) or Color("muted", "-"),
		(ns.db and ns.db.ahCut) and "net after 5% AH cut" or "at market price",
		"Actual value of all items received from processing, priced when each cast completed.")
	local roi = totalCost > 0 and (totalProfit / totalCost) or nil
	setTile(3, totalCasts > 0 and signedMoney(totalProfit) or Color("muted", "-"),
		roi and format("Return: %+.0f%%", roi * 100) or "output value minus input cost",
		"Actual processing profit or loss: value of all received outputs minus exact consumed input cost.")
end

local function renderProcessTab()
	local list = processesInView()
	local groups = ns.Ledger.Processes(list)
	drawProcessTiles(list, groups)
	sortRows(groups)
	local totalCasts = 0
	for _, entry in ipairs(list) do totalCasts = totalCasts + (entry.casts or 1) end
	footer:SetText(Color("muted", format("%s processing casts across %s operations · Prices: %s",
		BreakUpLargeNumbers(totalCasts), BreakUpLargeNumbers(#groups), ns.Prices.SourceLabel())))
	return withProcesses(groups), #(processes or {}) > 0, C.NO_PROCESS
end

local function renderSalesTab()
	local list = salesInView()
	local groups = ns.Ledger.SoldItems(list)
	local missing, seenMissing = {}, {}
	for _, group in ipairs(groups) do
		if not resolveSaleItemID(group) and group.name and not seenMissing[group.name] then
			seenMissing[group.name] = true
			missing[#missing + 1] = group.name
		end
	end
	if #missing > 0 and ns.Ledger.ResolveSaleItems then
		local found = ns.Ledger.ResolveSaleItems(missing)
		for _, group in ipairs(groups) do
			local id = not group.itemID and found[group.name]
			if id then
				group.itemID = id
				for _, entry in ipairs(group.list or {}) do entry.itemID = entry.itemID or id end
			end
		end
	end
	local timing = ns.Ledger.SaleTiming(list, salesChart and salesChart.mode)
	drawSalesTiles(list)
	if salesChart then drawSalesChart(timing) end
	drawSalesCards(timing)
	sortRows(groups)
	local totalItems = 0
	for _, entry in ipairs(list) do totalItems = totalItems + (entry.qty or 0) end
	footer:SetText(Color("muted", format("%s sales, %s items · Prices: %s", BreakUpLargeNumbers(#list),
		BreakUpLargeNumbers(totalItems), ns.Prices.SourceLabel())))
	return withSales(groups), #(sales or {}) > 0, C.NO_SALES
end

local function showNote(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("How this is worked out")
	GameTooltip:AddLine(C.MATCH_NOTE, 1, 1, 1, true)
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Forecasts and prices use your price options, as they were when each craft or purchase was recorded, so they don't change later."
		.. (C.SHOWS_PROCS and " Forecasts leave procs out, because they're luck: what procs really added shows on its own. Crafts from before that was saved show a forecast with average procs." or ""),
		1, 1, 1, true)
	if other and other.qty > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(format("%s sold with no craft or purchase on record, for %s: shown on the Sales tab.",
			BreakUpLargeNumbers(other.qty), Money(other.money)), 1, 1, 1, true)
	end
	GameTooltip:Show()
end

function LedgerWindow.Render()
	refreshQueued = false
	if not (frame and frame:IsShown()) then return end
	if stale then
		stale = false
		crafts, other, bought, _, sales, processes = ns.Ledger.Load()
		distinctCache = nil
	end
	local crafting = tab == "items"
	local isProcess = tab == "process"
	local isSales = tab == "sales"
	PanelTemplates_SetTab(frame, tIndexOf(C.TAB_KEYS, tab))
	-- The selected tab's label uses a smaller font: a width measured then would cut
	-- it short once another tab is picked, so all of them measure again each time.
	for _, button in ipairs(frame.Tabs) do PanelTemplates_TabResize(button, C.TAB_PADDING) end
	-- Only Crafting has type filter and flow bar; Crafting & Processing have profession filter; Sales has hourly chart.
	professionDropdown:SetShown(crafting or isProcess)
	kindDropdown:SetShown(crafting and C.SHOWS_TYPES)
	flow:SetShown(crafting)
	if salesChart then salesChart.frame:SetShown(isSales) end
	for _, card in ipairs(cards) do card:SetShown(crafting or isSales) end
	frame.Inset:SetPoint("TOPLEFT", C.SIDE - 4, -((crafting or isSales) and C.INSET_TOP or C.INSET_TOP_BOUGHT))

	local rows, hasRecords, emptyText
	if crafting then
		local list = inView()
		local total = ns.Ledger.Summarize(list)
		local parts = flowOf(list)
		local items = itemsOf(list)
		drawTiles(total, parts)
		drawFlow(parts)
		drawCards(items)
		sortRows(items)
		rows = withCrafts(items)
		-- The months before the days kept in full have nothing to filter them by.
		if not (characterFilter or professionFilter or kindFilter) and searchText() == "" then
			local months = monthRows()
			if #months > 0 then
				addHeading(rows, "More than 90 days ago, by month")
				addAll(rows, months)
			end
		end
		footer:SetText(Color("muted", format("%s crafts, %s items%s · Prices: %s", BreakUpLargeNumbers(total.crafts),
			BreakUpLargeNumbers(total.items),
			total.unknown > 0 and format(" · %s with no cost on record, left out of the totals", BreakUpLargeNumbers(total.unknown)) or "",
			ns.Prices.SourceLabel())))
		hasRecords, emptyText = #(crafts or {}) > 0, C.NO_CRAFTS
	elseif isProcess then
		rows, hasRecords, emptyText = renderProcessTab()
	elseif isSales then
		rows, hasRecords, emptyText = renderSalesTab()
	else
		local purchases = boughtInView()
		rows = ns.Ledger.BoughtItems(purchases)
		drawBoughtTiles(rows)
		sortRows(rows)
		footer:SetText(Color("muted", format("%s purchases · Prices: %s", BreakUpLargeNumbers(#purchases),
			ns.Prices.SourceLabel())))
		hasRecords, emptyText = #(bought or {}) > 0, C.NO_BOUGHT
	end
	-- Nothing recorded yet, or nothing the filters leave.
	empty:SetText(hasRecords and C.NO_MATCH or emptyText)
	empty:SetShown(#rows == 0)
	local striped = 0
	for _, row in ipairs(rows) do
		-- An open item's crafts have their own shade, and don't count for the stripes.
		if row.heading or row.detail then
			row.stripe = false
		else
			striped = striped + 1
			row.stripe = striped % 2 == 0
		end
	end
	scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	drawHeaders()
	rangeDropdown:GenerateMenu()
	characterDropdown:GenerateMenu()
	professionDropdown:GenerateMenu()
	kindDropdown:GenerateMenu()
end

-- A redraw swaps the rows' frames, so it waits for a click or a menu in progress.
local function renderWhenIdle()
	if IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") or Menu.GetManager():GetOpenMenu() then
		C_Timer.After(C.REFRESH_DELAY, renderWhenIdle)
		return
	end
	LedgerWindow.Render()
end

local function refresh()
	if refreshQueued or not (frame and frame:IsShown()) then return end
	refreshQueued = true
	C_Timer.After(C.REFRESH_DELAY, renderWhenIdle)
end

-- New records while it's open: unpack again, once for all that come together.
local function reload()
	if not (frame and frame:IsShown()) then return end
	stale = true
	refresh()
end

---------------------------------------------------------------------------
-- Export
---------------------------------------------------------------------------

local function csvField(text)
	text = tostring(text)
	if text:find('[,"]') then return '"' .. text:gsub('"', '""') .. '"' end
	return text
end

-- What the tab shows, for a spreadsheet: the purchases on Purchases, the sales
-- on Sales, and the crafts on Crafting.
local function exportText()
	local function gold(amount) return format("%.2f", amount / 10000) end
	if tab == "bought" then
		local lines = { "Date,Character,Item,Rank,From,Purchased,Spent (gold),Price each then (gold)" }
		for _, entry in ipairs(boughtInView()) do
			lines[#lines + 1] = table.concat({ date("%Y-%m-%d %H:%M", entry.t), csvField(entry.character or "?"),
				csvField(entry.name), entry.rank, entry.source == "vendor" and "Vendor" or "Auction house", entry.qty,
				gold(entry.spent), entry.market > 0 and gold(entry.market) or "" }, ",")
		end
		return table.concat(lines, "\n")
	elseif tab == "process" then
		local lines = { "Date,Character,Profession,Operation,Casts,Inputs,Outputs,Input cost (gold),Output value (gold),Profit (gold)" }
		for _, entry in ipairs(processesInView()) do
			local inStr, outStr = {}, {}
			for _, inp in ipairs(entry.inputs or {}) do
				inStr[#inStr + 1] = format("%dx %s", inp.qty, ns.Ledger.ItemName(inp.itemID))
			end
			for _, out in ipairs(entry.outputs or {}) do
				local r = (out.rank or 0) > 0 and format(" (R%d)", out.rank) or ""
				outStr[#outStr + 1] = format("%dx %s%s", out.qty, ns.Ledger.ItemName(out.itemID), r)
			end
			lines[#lines + 1] = table.concat({ date("%Y-%m-%d %H:%M", entry.t), csvField(entry.character or "?"),
				csvField(entry.profession or "?"), csvField(processTitle(entry)), entry.casts or 1,
				csvField(table.concat(inStr, "; ")), csvField(table.concat(outStr, "; ")),
				gold(entry.cost or 0), gold(entry.value or 0), gold(entry.profit or 0) }, ",")
		end
		return table.concat(lines, "\n")
	elseif tab == "sales" then
		local lines = { "Date,Character,Item,Rank,Source,Sold,Sold for (gold),Buyout each (gold)" }
		for _, entry in ipairs(salesInView()) do
			lines[#lines + 1] = table.concat({ date("%Y-%m-%d %H:%M", entry.t), csvField(entry.character or "?"),
				csvField(entry.name or "?"), entry.rank or 0, saleSourceLabel(entry), entry.qty or 0,
				gold(entry.money or 0), (entry.unit or 0) > 0 and gold(entry.unit) or "" }, ",")
		end
		return table.concat(lines, "\n")
	end
	local lines = { "Date,Character,Profession,Item,Rank,Type,Made,Sold,Used,Unsold,Materials cost (gold),Forecast (gold),Procs (gold),Sold for (gold),Profit so far (gold)" }
	for _, craft in ipairs(inView()) do
		-- No cost on record: no forecast or profit either.
		local known = not craft.noCost
		lines[#lines + 1] = table.concat({ date("%Y-%m-%d %H:%M", craft.t), csvField(craft.character or "?"),
			csvField(craft.profession or "?"), csvField(nameOf(craft)), craft.rank, C.KIND_SHORT[craft.kind] or craft.kind,
			craft.qty, craft.sold, craft.used, craft.left, known and gold(craft.cost) or "", known and gold(craft.expected) or "",
			known and craft.hasProcs and gold(craft.procGain) or "", gold(craft.money), known and gold(craft.earned) or "" }, ",")
	end
	return table.concat(lines, "\n")
end

-- Asks first: there's no getting the records back.
StaticPopupDialogs.CRAFTONOMICS_CLEAR_LEDGER = {
	text = "Clear the whole Ledger, for all your characters?\n\nEvery craft, sale and purchase in it is gone for good.",
	button1 = "Clear",
	button2 = CANCEL,
	OnAccept = function() ns.Ledger.Clear() end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
}

-- Asks first, saying how many it found (see checkOwned).
StaticPopupDialogs.CRAFTONOMICS_CHECK_LEDGER = {
	text = "%s",
	button1 = "Write off",
	button2 = CANCEL,
	OnAccept = function(_, list) ns.Ledger.WriteOff(list) end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
}

StaticPopupDialogs.CRAFTONOMICS_RESTORE_LEDGER = {
	text = "%s",
	button1 = "Restore",
	button2 = CANCEL,
	OnAccept = function(_, list) ns.Ledger.RestoreWritten(list) end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
}

StaticPopupDialogs.CRAFTONOMICS_SYNC_LEDGER = {
	text = "%s",
	button1 = "Update",
	button2 = CANCEL,
	OnAccept = function(_, data)
		if data.missing and #data.missing > 0 then ns.Ledger.WriteOff(data.missing) end
		if data.restore and #data.restore > 0 then ns.Ledger.RestoreWritten(data.restore) end
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
}

-- The Check what I have button: compares what's on record for this character's
-- crafts with what it actually has (in bags, bank and on the auction house),
-- offering to write off missing items and restore written-off ones still on hand.
local function checkOwned()
	local list, total, restore, restoreTotal = ns.Ledger.Missing()
	restore, restoreTotal = restore or {}, restoreTotal or 0
	if total == 0 and restoreTotal == 0 then
		ns.Shopping.Say("Ledger: everything on record as left of this character's crafts is still with it.")
		return
	end
	local name = ns.Ranks.CharacterName(select(2, ns.Ranks.Me()) or "?")
	if total > 0 and restoreTotal > 0 then
		StaticPopup_Show("CRAFTONOMICS_SYNC_LEDGER", format(
			"%s items of %s kinds are on record as left, but %s doesn't have them.\n\n"
			.. "%s previously written-off items of %s kinds are actually still with %s (in bags, bank or on the auction house).\n\n"
			.. "Update the Ledger to match what %s has right now?",
			BreakUpLargeNumbers(total), BreakUpLargeNumbers(#list), name,
			BreakUpLargeNumbers(restoreTotal), BreakUpLargeNumbers(#restore), name, name),
			nil, { missing = list, restore = restore })
	elseif total > 0 then
		StaticPopup_Show("CRAFTONOMICS_CHECK_LEDGER", format("%s items of %s kinds are on record as left, but %s doesn't "
			.. "have them: not in bags or bank, and not on the auction house.\n\nWrite them off? They "
			.. "stop counting as left, and no profit or loss is counted for them. An item's right-click menu takes its "
			.. "write-offs back.", BreakUpLargeNumbers(total), BreakUpLargeNumbers(#list), name), nil, list)
	else
		StaticPopup_Show("CRAFTONOMICS_RESTORE_LEDGER", format("%s previously written-off items of %s kinds are still with %s "
			.. "(in bags, bank or on the auction house).\n\nRestore them so they count as left again?",
			BreakUpLargeNumbers(restoreTotal), BreakUpLargeNumbers(#restore), name), nil, restore)
	end
end

local function showCheckTip(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("Check what I have")
	GameTooltip:AddLine("Compares what's on record as left of this character's crafts with what it really has, in "
		.. "bags and bank and on the auction house, and offers to write off the rest: what you used, sold to a "
		.. "vendor, mailed or traded before the Ledger kept track of that.", 1, 1, 1, true)
	GameTooltip:AddLine("Only this character's crafts are checked: log in on each crafter for theirs.", 0.6, 0.6, 0.6, true)
	GameTooltip:Show()
end

local function showExport()
	if not exportFrame then
		exportFrame = CreateFrame("Frame", nil, frame, "BackdropTemplate")
		exportFrame:SetPoint("TOPLEFT", 40, -60)
		exportFrame:SetPoint("BOTTOMRIGHT", -40, 60)
		exportFrame:SetFrameLevel(frame:GetFrameLevel() + 30)
		exportFrame:SetBackdrop(C.EXPORT_BACKDROP)
		exportFrame:SetBackdropColor(0.05, 0.05, 0.05, 1)
		exportFrame:EnableMouse(true)
		local label = exportFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		label:SetPoint("TOPLEFT", C.SIDE, -C.SIDE)
		label:SetText("Copy with Ctrl+C, then paste into a spreadsheet")
		local close = CreateFrame("Button", nil, exportFrame, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -2, -2)
		local scroll = CreateFrame("ScrollFrame", nil, exportFrame, "UIPanelScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", C.SIDE, -(C.SIDE + 24))
		scroll:SetPoint("BOTTOMRIGHT", -(C.SIDE + 24), C.SIDE)
		local box = CreateFrame("EditBox", nil, scroll)
		box:SetMultiLine(true)
		box:SetFontObject("GameFontHighlight")
		box:SetAutoFocus(false)
		box:SetSize(400, 100)
		box:SetScript("OnEscapePressed", function() exportFrame:Hide() end)
		scroll:SetScrollChild(box)
		exportFrame.box = box
	end
	exportFrame:Show()
	exportFrame.box:SetWidth(exportFrame:GetWidth() - 2 * C.SIDE - 24)
	exportFrame.box:SetText(exportText())
	exportFrame.box:SetFocus()
	exportFrame.box:HighlightText()
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

-- The values of `field` among the crafts, sorted; for characters, among the
-- purchases too, since a character can buy without crafting.
local function distinct(field)
	if distinctCache and distinctCache[field] then return distinctCache[field] end
	local seen, list = {}, {}
	local function add(records)
		for _, record in ipairs(records or {}) do
			local value = record[field]
			if value and value ~= "?" and not seen[value] then
				seen[value] = true
				list[#list + 1] = value
			end
		end
	end
	add(crafts)
	if field == "character" then
		add(bought)
		add(sales)
		add(processes)
	elseif field == "profession" then
		add(processes)
	end
	table.sort(list)
	distinctCache = distinctCache or {}
	distinctCache[field] = list
	return list
end

local function rangeMenu(_, root)
	for _, range in ipairs(C.RANGES) do
		root:CreateRadio(range[2], function() return ns.db.ledgerRange == range[1] end, function()
			ns.db.ledgerRange = range[1]
			LedgerWindow.Render()
		end)
	end
end

local function characterMenu(_, root)
	root:CreateRadio("All characters", function() return characterFilter == nil end, function()
		characterFilter = nil
		LedgerWindow.Render()
	end)
	for _, key in ipairs(distinct("character")) do
		root:CreateRadio(ns.Ranks.CharacterName(key), function() return characterFilter == key end, function()
			characterFilter = key
			LedgerWindow.Render()
		end)
	end
end

local function professionMenu(_, root)
	root:CreateRadio("All professions", function() return professionFilter == nil end, function()
		professionFilter = nil
		LedgerWindow.Render()
	end)
	for _, name in ipairs(distinct("profession")) do
		root:CreateRadio(name, function() return professionFilter == name end, function()
			professionFilter = name
			LedgerWindow.Render()
		end)
	end
end

local function kindMenu(_, root)
	root:CreateRadio("All types", function() return kindFilter == nil end, function()
		kindFilter = nil
		LedgerWindow.Render()
	end)
	local present = distinct("kind")
	for _, kind in ipairs(ns.Ledger.KIND_ORDER) do
		if tContains(present, kind) then
			root:CreateRadio(ns.Ledger.KINDS[kind], function() return kindFilter == kind end, function()
				kindFilter = kind
				LedgerWindow.Render()
			end)
		end
	end
end

local function createDropdown(menu, width)
	local dropdown = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
	dropdown:SetWidth(width)
	dropdown:SetupMenu(menu)
	return dropdown
end

local function createTabs()
	for index, label in ipairs(C.TAB_LABELS) do
		local button = CreateFrame("Button", nil, frame, "PanelTabButtonTemplate")
		button:SetID(index)
		button:SetText(label)
		button:SetNormalFontObject("GameFontNormal")
		button:SetHighlightFontObject("GameFontHighlight")
		button:SetDisabledFontObject("GameFontHighlight")
		button:SetScript("OnClick", function()
			tab = C.TAB_KEYS[index]
			LedgerWindow.Render()
		end)
		PanelTemplates_TabResize(button, C.TAB_PADDING)
	end
	frame.Tabs[1]:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 12, 2)
	PanelTemplates_SetNumTabs(frame, #C.TAB_LABELS)
end

-- A dark box with a gold line along its top, as the totals and the things that
-- stand out have.
local function addBox(region)
	local back = region:CreateTexture(nil, "BACKGROUND")
	back:SetAllPoints()
	back:SetColorTexture(0, 0, 0, 0.45)
	local edge = region:CreateTexture(nil, "ARTWORK")
	edge:SetHeight(2)
	edge:SetPoint("TOPLEFT")
	edge:SetPoint("TOPRIGHT")
	edge:SetColorTexture(1, 0.82, 0, 0.5)
end

local function createTiles()
	for index = 1, 3 do
		local tile = CreateFrame("Frame", nil, frame)
		tile:SetSize(C.TILE_WIDTH, C.TILE_HEIGHT)
		tile:SetPoint("TOPLEFT", C.SIDE + (index - 1) * (C.TILE_WIDTH + C.TILE_GAP), -C.TILES_TOP)
		addBox(tile)
		tile.name = tile:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		tile.name:SetPoint("TOPLEFT", 10, -7)
		tile.value = tile:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		tile.value:SetPoint("TOPLEFT", 10, -23)
		tile.value:SetPoint("RIGHT", -6, 0)
		tile.value:SetJustifyH("LEFT")
		tile.value:SetWordWrap(false)
		tile.value:SetTextColor(1, 1, 1)
		tile.sub = tile:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		tile.sub:SetPoint("BOTTOMLEFT", 10, 6)
		tile.sub:SetPoint("RIGHT", -6, 0)
		tile.sub:SetJustifyH("LEFT")
		tile.sub:SetWordWrap(false)
		tile:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:SetText(self.label)
			if type(self.note) == "function" then
				self.note(GameTooltip)
			else
				GameTooltip:AddLine(self.note, 1, 1, 1, true)
			end
			GameTooltip:Show()
		end)
		tile:SetScript("OnLeave", GameTooltip_Hide)
		tiles[index] = tile
	end
end

-- Right of the totals: the bar of where the gold put into materials went.
local function createFlow()
	local left = C.SIDE + 3 * (C.TILE_WIDTH + C.TILE_GAP)
	flow = CreateFrame("Frame", nil, frame)
	flow:SetPoint("TOPLEFT", left, -C.TILES_TOP)
	flow:SetSize(C.WIDTH - C.SIDE - left, C.TILE_HEIGHT)
	addBox(flow)
	flow.title = flow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	flow.title:SetPoint("TOPLEFT", 10, -7)
	flow.barWidth = C.WIDTH - C.SIDE - left - 20
	flow.bar = CreateFrame("Frame", nil, flow)
	flow.bar:SetPoint("TOPLEFT", 10, -27)
	flow.bar:SetSize(flow.barWidth, C.FLOW_BAR_HEIGHT)
	local ground = flow.bar:CreateTexture(nil, "BACKGROUND")
	ground:SetAllPoints()
	ground:SetColorTexture(1, 1, 1, 0.06)
	flow.none = flow:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	flow.none:SetPoint("BOTTOMLEFT", 10, 6)
	flow.none:SetText("Nothing crafted in this time.")
	flow.legend = flow:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	flow.legend:SetPoint("BOTTOMLEFT", 10, 6)
	flow.segments = {}
	for index, part in ipairs(C.FLOW_PARTS) do
		local segment = CreateFrame("Frame", nil, flow.bar)
		segment:EnableMouse(true)
		local fill = segment:CreateTexture(nil, "ARTWORK")
		fill:SetAllPoints()
		fill:SetColorTexture(part.color[1], part.color[2], part.color[3], 0.95)
		segment:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:SetText(part.name)
			GameTooltip:AddLine(format("%s of the gold you put into materials, %.0f%% of it.", Money(self.amount),
				self.share * 100), 1, 1, 1, true)
			GameTooltip:AddLine(part.tip, 0.6, 0.6, 0.6, true)
			GameTooltip:Show()
		end)
		segment:SetScript("OnLeave", GameTooltip_Hide)
		flow.segments[index] = segment
	end
end

-- Right of the Sales totals: 24-hour chart of when your auctions sell.
local function createSalesChart()
	local left = C.SIDE + 3 * (C.TILE_WIDTH + C.TILE_GAP)
	local box = CreateFrame("Frame", nil, frame)
	box:SetPoint("TOPLEFT", left, -C.TILES_TOP)
	box:SetSize(C.WIDTH - C.SIDE - left, C.TILE_HEIGHT)
	addBox(box)
	box:Hide()

	local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 10, -6)

	local toggle = CreateFrame("Button", nil, box)
	toggle:SetSize(96, 18)
	toggle:SetPoint("TOPRIGHT", -8, -4)
	local toggleText = toggle:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	toggleText:SetAllPoints()
	toggleText:SetJustifyH("RIGHT")
	toggleText:SetText("By: Gold")
	toggle:SetScript("OnClick", function()
		salesChart.mode = salesChart.mode == "sales" and "money" or "sales"
		LedgerWindow.Render()
	end)
	toggle:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Metric")
		GameTooltip:AddLine("Click to switch between net gold earned and number of auction sales per hour.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	toggle:SetScript("OnLeave", GameTooltip_Hide)

	local barWidth = C.WIDTH - C.SIDE - left - 20
	local barHeight = 22
	local barArea = CreateFrame("Frame", nil, box)
	barArea:SetPoint("TOPLEFT", 10, -24)
	barArea:SetSize(barWidth, barHeight)
	local ground = barArea:CreateTexture(nil, "BACKGROUND")
	ground:SetPoint("BOTTOMLEFT")
	ground:SetPoint("BOTTOMRIGHT")
	ground:SetHeight(1)
	ground:SetColorTexture(1, 1, 1, 0.12)

	local none = box:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	none:SetPoint("CENTER", 0, -4)
	none:SetText("No auction sales in this time.")

	local bars = {}
	local slotWidth = barWidth / 24
	for h = 0, 23 do
		local bar = CreateFrame("Frame", nil, barArea)
		bar:SetSize(slotWidth - 2, barHeight)
		bar:SetPoint("BOTTOMLEFT", h * slotWidth + 1, 0)
		bar:EnableMouse(true)
		local hover = bar:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		hover:SetColorTexture(1, 1, 1, 0.08)
		local fill = bar:CreateTexture(nil, "ARTWORK")
		fill:SetPoint("BOTTOMLEFT")
		fill:SetPoint("BOTTOMRIGHT")
		fill:SetHeight(2)
		bar.fill = fill
		bar.hour = h
		bar:SetScript("OnEnter", function(self)
			local bucket, timing = self.bucket, self.timing
			if not (bucket and timing) then return end
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:SetText(hourRangeText(bucket.hour, 1))
			if self.role then GameTooltip:AddLine(self.role, 1, 0.82, 0) end
			if bucket.sales > 0 then
				local share = timing.totalMoney > 0 and (bucket.money / timing.totalMoney * 100) or 0
				addPair("Sold for", format("%s (%.0f%%)", Money(bucket.money), share))
				addPair("Auctions", format("%s (%s items)", BreakUpLargeNumbers(bucket.sales),
					BreakUpLargeNumbers(bucket.qty)))
				if bucket.topItem then
					addPair("Top item", format("%s (%s)", bucket.topItem, Money(bucket.topMoney)))
				end
			else
				GameTooltip:AddLine("No auctions sold in this hour.", 0.6, 0.6, 0.6)
			end
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Estimated buyout time (1h before auction mail arrived, local time).", 0.6, 0.6, 0.6, true)
			GameTooltip:Show()
		end)
		bar:SetScript("OnLeave", GameTooltip_Hide)
		bars[h] = bar
	end

	local ticks = {}
	for _, spec in ipairs({ { 0, "00:00" }, { 6, "06:00" }, { 12, "12:00" }, { 18, "18:00" }, { 23, "23:00" } }) do
		local label = box:CreateFontString(nil, "OVERLAY", "GameFontDisable")
		local x = 10 + (spec[1] + 0.5) * slotWidth
		if spec[1] == 0 then
			label:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 10, 4)
		elseif spec[1] == 23 then
			label:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -10, 4)
		else
			label:SetPoint("BOTTOM", box, "BOTTOMLEFT", x, 4)
		end
		label:SetText(spec[2])
		ticks[#ticks + 1] = label
	end

	salesChart = {
		frame = box,
		title = title,
		toggle = toggle,
		toggleText = toggleText,
		barArea = barArea,
		barHeight = barHeight,
		none = none,
		bars = bars,
		ticks = ticks,
		mode = "money",
	}
end

-- Under the totals: the three things that stand out.
local function createCards()
	local width = (C.WIDTH - 2 * C.SIDE - 2 * C.TILE_GAP) / 3
	for index, about in ipairs(C.CARDS) do
		local card = CreateFrame("Button", nil, frame)
		card:SetSize(width, C.CARD_HEIGHT)
		card:SetPoint("TOPLEFT", C.SIDE + (index - 1) * (width + C.TILE_GAP), -C.CARDS_TOP)
		addBox(card)
		local highlight = card:CreateTexture(nil, "HIGHLIGHT")
		highlight:SetAllPoints()
		highlight:SetColorTexture(1, 1, 1, 0.06)
		card.title = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		card.title:SetPoint("TOPLEFT", 10, -7)
		card.title:SetText(Color(about.color, about.title))
		card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		card.text:SetPoint("BOTTOMLEFT", 10, 7)
		card.text:SetPoint("RIGHT", -6, 0)
		card.text:SetJustifyH("LEFT")
		card.text:SetWordWrap(false)
		card:SetScript("OnClick", function(self)
			if tab ~= "items" then return end
			local item = self.item
			if not item then return end
			expanded[item.key] = true
			searchBox:SetText(nameOf(item))
		end)
		card:SetScript("OnEnter", function(self)
			if self.tip then
				GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
				self.tip(GameTooltip)
				GameTooltip:Show()
				return
			end
			if not self.item then return end
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			itemTooltip(self.item)
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Click: show only this item, with its crafts", 0.6, 0.6, 0.6)
			GameTooltip:Show()
		end)
		card:SetScript("OnLeave", GameTooltip_Hide)
		cards[index] = card
	end
end

local function create()
	frame = ns.UI.CreateWindow("CraftonomicsLedger", "Ledger", C.WIDTH, C.HEIGHT)
	frame.Inset:ClearAllPoints()
	frame.Inset:SetPoint("TOPLEFT", C.SIDE - 4, -C.INSET_TOP)
	frame.Inset:SetPoint("BOTTOMRIGHT", -(C.SIDE - 4), 32)

	searchBox = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
	if ns.UI and ns.UI.RegisterSearchBox then ns.UI.RegisterSearchBox(searchBox) end
	searchBox:SetSize(200, 20)
	searchBox:SetPoint("TOPLEFT", C.SIDE + 6, -(C.FILTERS_TOP + 2))
	searchBox:SetAutoFocus(false)
	searchBox:SetFontObject("GameFontHighlight")
	if searchBox.Instructions then searchBox.Instructions:SetFontObject("GameFontDisable") end
	searchBox:HookScript("OnTextChanged", refresh)

	rangeDropdown = createDropdown(rangeMenu, 130)
	rangeDropdown:SetPoint("TOPRIGHT", -C.SIDE, -C.FILTERS_TOP)
	characterDropdown = createDropdown(characterMenu, 150)
	characterDropdown:SetPoint("RIGHT", rangeDropdown, "LEFT", -8, 0)
	professionDropdown = createDropdown(professionMenu, 150)
	professionDropdown:SetPoint("RIGHT", characterDropdown, "LEFT", -8, 0)
	kindDropdown = createDropdown(kindMenu, 130)
	kindDropdown:SetPoint("RIGHT", professionDropdown, "LEFT", -8, 0)
	kindDropdown:SetShown(C.SHOWS_TYPES)

	createTabs()
	createTiles()
	createFlow()
	createSalesChart()
	createCards()

	scrollBox = ns.UI.CreateScrollList(frame, C.ROW_HEIGHT, drawRow, frame.Inset,
		C.INSET_PAD + C.HEADER_HEIGHT, C.INSET_PAD, C.INSET_PAD, C.SCROLLBAR_ROOM)

	headerBar = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
	headerBar:SetPoint("BOTTOMLEFT", scrollBox, "TOPLEFT", 0, 0)
	headerBar:SetPoint("BOTTOMRIGHT", scrollBox, "TOPRIGHT", 0, 0)
	headerBar:SetHeight(C.HEADER_HEIGHT)
	headerBar:SetColorTexture(0, 0, 0, 0.5)

	empty = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	empty:SetPoint("CENTER", scrollBox, "CENTER")
	empty:SetWidth(C.WIDTH - 200)
	empty:SetText(C.NO_CRAFTS)

	local export = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	export:SetText("Export")
	export:SetSize(export:GetFontString():GetUnboundedStringWidth() + 24, 22)
	export:SetPoint("BOTTOMRIGHT", -C.SIDE + 4, 6)
	export:SetScript("OnClick", showExport)

	local clear = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	clear:SetText("Clear")
	clear:SetSize(clear:GetFontString():GetUnboundedStringWidth() + 24, 22)
	clear:SetPoint("RIGHT", export, "LEFT", -6, 0)
	clear:SetScript("OnClick", function() StaticPopup_Show("CRAFTONOMICS_CLEAR_LEDGER") end)

	local check = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	check:SetText("Check what I have")
	check:SetSize(check:GetFontString():GetUnboundedStringWidth() + 24, 22)
	check:SetPoint("RIGHT", clear, "LEFT", -6, 0)
	check:SetScript("OnClick", checkOwned)
	check:SetScript("OnEnter", showCheckTip)
	check:SetScript("OnLeave", GameTooltip_Hide)

	footer = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	footer:SetPoint("BOTTOMLEFT", C.SIDE + 4, 10)

	local info = CreateFrame("Button", nil, frame)
	info:SetSize(20, 20)
	info:SetPoint("LEFT", footer, "RIGHT", 6, 0)
	info:SetNormalTexture(C.INFO_ICON)
	info:SetScript("OnEnter", showNote)
	info:SetScript("OnLeave", GameTooltip_Hide)

	-- Item names arrive from the server after first use.
	frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	frame:SetScript("OnEvent", refresh)
	-- Only the packed records stay when it closes.
	frame:SetScript("OnHide", function()
		crafts, other, bought, sales, processes = nil, nil, nil, nil, nil
		distinctCache = nil
		scrollBox:SetDataProvider(CreateDataProvider({}))
		GameTooltip:Hide()
	end)
	ns.Ledger.Watch(reload)
end

function LedgerWindow.Show()
	if not frame then create() end
	stale = false
	crafts, other, bought, _, sales, processes = ns.Ledger.Load()
	distinctCache = nil
	-- It opens on the character you're on, when it has anything on record;
	-- All characters is one pick away.
	local _, mine = ns.Ranks.Me()
	characterFilter = mine and tContains(distinct("character"), mine) and mine or nil
	frame:Show()
	LedgerWindow.Render()
end

-- Testing (/craftonomics testledger): made-up records in the window, or back to
-- yours. Nothing is saved.
function LedgerWindow.ToggleDemo()
	local on = ns.Ledger.ToggleDemo()
	LedgerWindow.Show()
	return on
end

function LedgerWindow.Toggle()
	if frame and frame:IsShown() then
		frame:Hide()
	else
		LedgerWindow.Show()
	end
end
