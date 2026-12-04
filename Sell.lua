-- Craftonomics: the Sell tab of its auction house window (see ShoppingList.lua).
-- It lists what's in your bags that can be auctioned, your favorites first. A
-- right-click on an item makes it a favorite or hides it. A click on a column's
-- name sorts the list by that column, and another click reverses it. Pick
-- one to see what it's listed for, set the price, amount and how long it lasts,
-- and post it. Every auction is posted by your own click on Post. The game's own
-- sell page is filled in with the same item, price, amount and duration, so its
-- Create Auction button posts the same auction, and what you change there is
-- changed here. An item you put on that page yourself (a right-click on it in
-- your bags) is picked here too. What the item is listed for only shows on that
-- page: this tab has no list of its own for it.
local _, ns = ...

local Sell = {}
ns.Sell = Sell

local format = string.format
local Color = ns.Color
local Search = ns.AuctionSearch

local OWNER = "sell"     -- this tab's name in the line of auction house questions
local EDGE = 8           -- window edge to a list's frame
local PAD = 14           -- window edge to the text
local TOP = 28           -- under the title bar
local INSET_PAD = 4      -- list frame to the rows
local SCROLLBAR_ROOM = 22
local SEARCH_HEIGHT = 20 -- the search box over the bag list,
local SEARCH_ROOM = 26   -- and the room it takes with the gap under it
local ROW_HEIGHT, BAG_ROWS = 24, 13
local ICON_SIZE = 20     -- a bag line's item icon
local PRICE_WIDTH = 76   -- the column of prices before it
local RATE_WIDTH = 62    -- TSM's sale rate between them, as wide as its "Sale rate" header; only with TSM
local HEADER_ROOM = 18   -- the columns' names over the bag list
local HEADER_HEIGHT = 16 -- a column's name, as a button
local COUNT_WIDTH = 48  -- the column of amounts at a bag line's right end
local COLUMN_GAP = 6     -- between two columns
-- The sorted column's arrow, as on the Best crafts list: the auction house's, or the older one.
local SORT_ARROW_ATLAS = "auctionhouse-ui-sortarrow"
local SORT_ARROW_FILE = "Interface\\Buttons\\UI-SortArrow"
local SORT_ARROW_SIZE = 10
local ARROW_ROOM = SORT_ARROW_SIZE + 3 -- what the arrow takes beside a column's name
local LIST_GAP = 10      -- under the bag list's frame
local BAG_HEIGHT = BAG_ROWS * ROW_HEIGHT + 2 * INSET_PAD
local LINE = 26          -- from one line of the form to the next
local NOTE_LINE = 16     -- the totals, and the message under them: one line of text each
local LABEL_WIDTH = 66   -- "Price", "Amount", "Lasts"
local COIN = 14          -- coin icons beside the price boxes
-- How long Post waits for the auction house to say the auction is up, in seconds.
local POST_WAIT = 8
-- Bag items the game hasn't loaded yet are looked at again this often, this many times.
local SCAN_WAIT, SCAN_TRIES = 0.5, 6
-- How long an auction lasts, by the game's number for it.
local DURATIONS = ns.AUCTION_DURATIONS

local AWAY_TEXT = "Open the auction house to sell from here."
local EMPTY_TEXT = "Nothing in your bags can be auctioned."
local NO_MATCH_TEXT = "Nothing in your bags matches that."
-- A favorite's mark before its name: the auction house's star, or else a gold one.
local FAVORITE_ATLAS = "auctionhouse-icon-favorite"
local PICK_TEXT = "Pick something from the list to sell it."

local panel, body, away, emptyText
local bagBox, bagInset
local goldBox, silverBox, copperBox, eachText, amountBox, ofText
local durationButtons = {}
local totalsText, noteText, postButton, skipButton, stopScanButton
-- Prices in copper, or only whole silver, as this auction house takes them.
local usesCopper = false

-- What can be sold, in the list's order, and by key: a stackable item's ID, or
-- any other item's link (so two different pieces of gear are two lines).
local entries, byKey = {}, {}
-- The line that's picked, and what was learned about it when it was picked.
local selected, pick
-- How many of the picked item can be posted.
local available = 0
-- What the picked item is listed for, cheapest first; nil until the answer comes.
local listings
-- What the last search or post has to say, shown under the form.
local searchNote
-- Whether you typed a price yourself: the lowest price doesn't replace it then.
local priceTouched = false
-- The auction being posted, until the auction house says it's up.
local posting
-- Whether the items you hid are listed too.
local showHidden = false
-- The search box over the bag list, and what's typed in it, in lower case ("" for nothing).
local searchBox
local filter = ""
-- The columns' names over the bag list, by what each sorts by: "name", "price",
-- "rate" (only with TSM) and "amount".
local headers = {}
local scanTries = 0
-- The key of the item this tab put on the game's own sell page, while it's there.
local nativeKey
-- Why the game's own sell page couldn't be filled in last, for /craftonomics testsell.
local nativeProblem
-- Whether this tab is writing to the game's sell page, or reading from it: one
-- never answers the other.
local pushing, pulling = false, false
-- The game's sell pages this tab already follows: page -> true.
local followed = {}
-- While Post hands the auction to the game, and whether the game refused it. What
-- the last refusal looked like is kept for /craftonomics testsell.
local calling, refused, lastRefusal = false, false, nil

-- Copper as exact gold, silver and copper: a price to match can't be rounded.
local function exact(copper)
	return GetMoneyString(copper, true)
end

local function locationOf(entry)
	return ItemLocation:CreateFromBagAndSlot(entry.bag, entry.slot)
end

-- What a vendor pays for the item, in copper (nil when the game doesn't know yet).
local function vendorPays(link)
	local _, _, _, _, _, _, _, _, _, _, price = C_Item.GetItemInfo(link)
	return price
end

---------------------------------------------------------------------------
-- The form
---------------------------------------------------------------------------

local function getPrice()
	return goldBox:GetNumber() * 10000 + silverBox:GetNumber() * 100 + (copperBox and copperBox:GetNumber() or 0)
end

-- Fills in a price, or with nil empties the boxes.
local function setPrice(copper)
	if not copper or copper <= 0 then
		goldBox:SetText("")
		silverBox:SetText("")
		if copperBox then copperBox:SetText("") end
		return
	end
	if not copperBox then copper = math.ceil(copper / 100) * 100 end
	goldBox:SetText(tostring(math.floor(copper / 10000)))
	silverBox:SetText(tostring(math.floor(copper % 10000 / 100)))
	if copperBox then copperBox:SetText(tostring(copper % 100)) end
end

local function depositFor(entry, qty)
	local ok, deposit
	if entry.commodity then
		ok, deposit = pcall(C_AuctionHouse.CalculateCommodityDeposit, entry.itemID, ns.db.sellDuration, qty)
	else
		ok, deposit = pcall(C_AuctionHouse.CalculateItemDeposit, locationOf(entry), ns.db.sellDuration, qty)
	end
	deposit = ok and deposit or 0
	if not usesCopper then deposit = math.ceil(deposit / 100) * 100 end
	return deposit
end

-- Shown while Craftonomics' price scan runs: the game takes no auction until
-- the scan is done.
local SCAN_NOTICE = "Scan is in progress. Post works when it's done."

-- The deposit and what you get, what's wrong with the form if anything, and
-- whether Post can be clicked.
local function updateTotals()
	local scanning = ns.PriceScan.State() ~= nil
	-- Stop scan sits at the end of the message's line, which ends before it.
	stopScanButton:SetShown(scanning)
	noteText:SetPoint("RIGHT", scanning and -(PAD + ns.PricesTab.STOP_WIDTH + ns.PricesTab.STOP_GAP) or -PAD, 0)
	if not selected then
		totalsText:SetText("")
		noteText:SetText(scanning and Color("warning", SCAN_NOTICE) or Color("muted", searchNote or PICK_TEXT))
		postButton:Disable()
		skipButton:Disable()
		return
	end
	skipButton:Enable()
	local price, qty = getPrice(), amountBox:GetNumber()
	local deposit = qty >= 1 and depositFor(selected, qty) or 0
	local text = "Deposit: " .. exact(deposit)
	if price > 0 and qty >= 1 then
		local cut = (Search and Search.CutRate and Search.CutRate()) or ns.AH_CUT
		text = text .. format("     You get: %s (%d%% cut)", exact(math.floor(price * qty * (1 - cut))),
			math.floor(cut * 100 + 0.5))
	end
	totalsText:SetText(text)

	local problem
	if qty < 1 then
		problem = "Enter an amount."
	elseif qty > available then
		problem = format("You only have %d to sell.", available)
	elseif price <= 0 then
		-- Why none was filled in comes first (none for sale, under vendor price...).
		problem = listings and (searchNote or "Enter a price.") or nil
	elseif deposit > GetMoney() then
		problem = "You can't pay the deposit."
	end
	local vendor = price > 0 and vendorPays(selected.link)
	if problem then
		noteText:SetText(Color("warning", problem))
	elseif scanning and not posting then
		noteText:SetText(Color("warning", SCAN_NOTICE))
	elseif vendor and vendor > 0 and price < vendor then
		noteText:SetText(Color("warning", format("That's less than a vendor pays (%s).", exact(vendor))))
	else
		noteText:SetText(searchNote and Color("muted", searchNote) or "")
	end
	postButton:SetEnabled(not problem and price > 0 and not posting)
end

---------------------------------------------------------------------------
-- The game's own sell page
---------------------------------------------------------------------------
-- This drives Blizzard's own auction house window, which a game update can
-- change, so every step into it goes through `guarded`: when one fails, the
-- game's page just isn't filled in and this tab works as before.

-- The game's sell page for that kind of item, and its window, while the window
-- is the one on screen.
local function nativePage(entry)
	local auctionHouse = Search.GameWindow()
	if not (auctionHouse and auctionHouse.SetPostItem) then return end
	return entry.commodity and auctionHouse.CommoditiesSellFrame or auctionHouse.ItemSellFrame, auctionHouse
end

-- Which of the list's lines the item on one of the game's sell pages is, as
-- that line's key, or nil when the page is empty. Any stack of a stackable item
-- is the same line, and so is any copy of another item.
local function heldKey(page)
	local held = page:GetItem()
	if not (held and held:IsValid()) then return end
	local bag, slot = held:GetBagAndSlot()
	local info = bag and C_Container.GetContainerItemInfo(bag, slot)
	if not (info and info.itemID and info.hyperlink) then return end
	local commodity = C_AuctionHouse.GetItemCommodityStatus(held) == Enum.ItemCommodityStatus.Commodity
	return commodity and tostring(info.itemID) or info.hyperlink
end

-- Whether the game's sell page holds that line's item: something else you put
-- there yourself is never written over.
local function holds(page, entry)
	return heldKey(page) == entry.key
end

-- The line the game's sell page is showing right now, as its key, or nil.
local function shownKey()
	local auctionHouse = Search.GameWindow()
	if not auctionHouse then return end
	for _, page in ipairs({ auctionHouse.CommoditiesSellFrame, auctionHouse.ItemSellFrame }) do
		if page and page:IsVisible() then
			local key = heldKey(page)
			if key then return key end
		end
	end
end

-- Whether the game's sell page is showing the picked item.
local function nativeShows()
	if not (selected and nativeKey == selected.key) then return false end
	local ok, shows = pcall(function()
		local page = nativePage(selected)
		return page ~= nil and page:IsVisible() and holds(page, selected)
	end)
	return ok and shows == true
end

local pullNative, syncNative, adopt
-- The game's sell page changed and hasn't been looked at yet, and whether that
-- change was the page setting itself up again (its item put back on it, which
-- resets its price and amount) and not something you did.
local syncDue, nativeReset = false, false
-- The item last seen on the game's sell page, as its line's key: the same one put
-- back there isn't something new you're selling.
local seenKey

-- Follows one of the game's sell pages from now on: what changes on it. Hooks, so the game's own code runs untouched. A change
-- is looked at a moment later: the page resets its fields before it says its
-- item was set, and only then is it clear which of the two it was.
local function follow(page)
	if followed[page] then return end
	followed[page] = true
	hooksecurefunc(page, "UpdatePostState", function()
		if pushing or syncDue then return end
		syncDue = true
		C_Timer.After(0, syncNative)
	end)
	hooksecurefunc(page, "SetItem", function()
		if not pushing then nativeReset = true end
	end)
end

-- Puts the item on the game's sell page, as a right-click on it in your bags does.
local function putNative(entry)
	nativeKey = nil
	local page, auctionHouse = nativePage(entry)
	if not page then return end
	follow(page)
	-- Already there (you put it there from your bags): it isn't set up a second time.
	if not holds(page, entry) then
		pushing = true
		auctionHouse:SetPostItem(locationOf(entry))
		if ns.AuctionSearch and ns.AuctionSearch.ClearDisplayModeTaint then
			ns.AuctionSearch.ClearDisplayModeTaint(auctionHouse)
		end
		pushing = false
	end
	if holds(page, entry) then nativeKey, seenKey = entry.key, entry.key end
end

-- Copies this tab's price, amount and duration to the game's sell page, while
-- it still holds the item this tab put there.
local function fillNative()
	if not (selected and nativeKey == selected.key) then return end
	local page = nativePage(selected)
	if not (page and holds(page, selected)) then return end
	if pulling then return end
	pushing = true
	if page:GetDuration() ~= ns.db.sellDuration then
		page.Duration:SetDuration(ns.db.sellDuration)
		page.Duration.Dropdown:GenerateMenu()
	end
	page.QuantityInput:SetQuantity(amountBox:GetNumber())
	local price = getPrice()
	if price > 0 or priceTouched then page.PriceInput:SetAmount(price) end
	page:UpdatePostState()
	pushing = false
end

-- Takes this tab's item off the game's sell page again.
local function clearNative()
	if not nativeKey then return end
	nativeKey = nil
	local auctionHouse = AuctionHouseFrame
	if auctionHouse and auctionHouse:IsVisible() and auctionHouse.ClearPostItem then auctionHouse:ClearPostItem() end
end

-- The game's sell page lost the picked item (it empties itself after its own
-- Create Auction): it goes back on while you still have some.
local function restoreNative()
	if not (selected and nativeKey == selected.key) then return end
	local page = nativePage(selected)
	if page and not page:GetItem() then
		putNative(selected)
		fillNative()
	end
end

-- Back on this tab with something picked: the game's window goes back to its
-- sell page for it, if it was looking at something else.
local function showPicked()
	if not (selected and nativeKey == selected.key) then return end
	local page, auctionHouse = nativePage(selected)
	if not page or page:IsVisible() then return end
	if holds(page, selected) then
		auctionHouse:SetDisplayMode(selected.commodity and AuctionHouseFrameDisplayMode.CommoditiesSell
			or AuctionHouseFrameDisplayMode.ItemSell)
		if ns.AuctionSearch and ns.AuctionSearch.ClearDisplayModeTaint then
			ns.AuctionSearch.ClearDisplayModeTaint(auctionHouse)
		end
	elseif not page:GetItem() then
		putNative(selected)
		fillNative()
	end
end

local function guarded(step, ...)
	local ok, problem = pcall(step, ...)
	pushing = false
	if not ok then nativeProblem = tostring(problem) end
end

-- Testing: why the game's own sell page couldn't be filled in.
function Sell.Explain()
	ns.Shopping.Say(nativeProblem and ("Testing: the game's sell page couldn't be filled in: " .. nativeProblem)
		or "Testing: filling in the game's sell page hasn't failed.")
	ns.Shopping.Say(lastRefusal and ("Testing: the game refused the last Post click (" .. lastRefusal .. ").")
		or "Testing: the game hasn't refused a Post click.")
end

local function drawDurations()
	for index, button in ipairs(durationButtons) do
		local chosen = index == ns.db.sellDuration
		button:SetNormalFontObject(chosen and "GameFontHighlight" or "GameFontNormal")
		if chosen then button:LockHighlight() else button:UnlockHighlight() end
	end
end

-- The game's sell page changed (a listing was clicked there, or something was
-- typed): its price, amount and duration become this tab's, so both always post
-- the same auction.
pullNative = function(page)
	if pushing or pulling or not nativeShows() then return end
	if page ~= nativePage(selected) then return end
	local price, qty, duration = page.PriceInput:GetAmount(), page.QuantityInput:GetQuantity(), page:GetDuration()
	pulling = true
	if price ~= getPrice() then
		priceTouched = true -- your choice over there: the lowest listing doesn't replace it
		setPrice(price)
	end
	if qty >= 1 and qty ~= amountBox:GetNumber() then amountBox:SetText(tostring(qty)) end
	if durationButtons[duration] and duration ~= ns.db.sellDuration then
		ns.db.sellDuration = duration
		drawDurations()
	end
	pulling = false
	updateTotals()
end

-- A moment after the game's sell page changed. When the page set itself up
-- again, this tab's price and amount go back on it; otherwise the change was
-- yours, and it becomes this tab's.
syncNative = function()
	syncDue = false
	local reset = nativeReset
	nativeReset = false
	-- What the page was just given, and whether that's another item than it had.
	local key, changed
	if reset then
		local ok, held = pcall(shownKey)
		key = ok and held or nil
		changed = key ~= nil and key ~= seenKey
		seenKey = key
	end
	if not (panel and panel:IsVisible()) then
		-- The window is on another tab and you put an item up for sale: this tab
		-- opens with it. Otherwise, away from this tab, the game's page is yours alone.
		if changed and not posting and ns.UsesOwn("ahSell") and ns.ShoppingList.IsShown() then
			ns.ShoppingList.Show("sell")
			if panel and panel:IsVisible() and not (selected and selected.key == key) then adopt(key) end
		end
		return
	end
	if reset then
		-- With another item on it than the one picked here, you put it there (a
		-- right-click in your bags, or dragged onto the page): this tab picks it too.
		if key and not posting and not (selected and selected.key == key) then
			adopt(key)
		else
			guarded(fillNative)
		end
	elseif selected then
		local ok, problem = pcall(function() pullNative((nativePage(selected))) end)
		if not ok then
			pulling = false
			nativeProblem = tostring(problem)
		end
	end
end

---------------------------------------------------------------------------
-- What the picked item is listed for
---------------------------------------------------------------------------

-- The auction house answered (or didn't) for the picked item: its listings, and
-- the lowest one as the price, unless you typed one or a vendor pays more.
local function onListings(results)
	listings = results and results.rows or {}
	if not results then
		searchNote = "The auction house didn't answer. Pick the item again."
	elseif #listings == 0 then
		searchNote = "None for sale right now."
	else
		searchNote = nil
		local best
		for _, row in ipairs(listings) do
			if not pick.equipment or pick.anyLevel or row.itemLevel == pick.itemLevel then
				best = row
				break
			end
		end
		if not best then
			searchNote = "None of your item level for sale right now."
		elseif not priceTouched then
			local vendor = vendorPays(selected.link)
			if vendor and vendor > 0 and best.price < vendor then
				searchNote = "The lowest price is under vendor price: none filled in."
			else
				setPrice(best.price)
			end
		end
	end
	updateTotals()
end

---------------------------------------------------------------------------
-- The list of what's in your bags
---------------------------------------------------------------------------

local drawBags

local function drawPicked()
	if not selected then
		eachText:SetText("")
		ofText:SetText("")
		return
	end
	eachText:SetText(Color("muted", (selected.commodity and available > 1) and "each" or ""))
	ofText:SetText(Color("muted", format("of %d", available)))
end

-- Brings the picked line into view, moving the list only as far as it has to.
-- Guarded: the list is the game's own scrolling list.
local function scrollToPicked()
	if not selected then return end
	local key = selected.key
	pcall(function()
		bagBox:ScrollToElementDataByPredicate(function(data)
			return data.entry ~= nil and data.entry.key == key
		end, ScrollBoxConstants.AlignNearest or ScrollBoxConstants.AlignCenter)
	end)
end

-- Picks a line to sell (nil for none): the amount is all you have, and the
-- auction house is asked what it's listed for.
local function choose(entry, said)
	Search.Drop(OWNER)
	local before = selected and selected.key
	selected, pick, listings, priceTouched = entry, nil, nil, false
	-- A newly picked item starts on your default posting time, when you set one.
	local default = tonumber(ns.db.sellDefault)
	if entry and entry.key ~= before and default and DURATIONS[default] then
		ns.db.sellDuration = default
		drawDurations()
	end
	setPrice(nil)
	if not entry then
		available = 0
		amountBox:SetText("")
		searchNote = said
		drawPicked()
		drawBags()
		updateTotals()
		guarded(clearNative)
		return
	end
	local location = locationOf(entry)
	available = math.max(C_AuctionHouse.GetAvailablePostCount(location) or 0, 1)
	amountBox:SetText(tostring(available))
	local itemKey = C_AuctionHouse.GetItemKeyFromItem(location)
	-- Whether it's gear: the auction house says, once it has loaded the item. A
	-- stackable item never is, even one you equip (ammunition): its auctions have
	-- no item level to compare.
	local info = C_AuctionHouse.GetItemKeyInfo(itemKey)
	local equipment
	if info then equipment = info.isEquipment else equipment = C_Item.IsEquippableItem(entry.link) end
	pick = {
		key = entry.key,
		equipment = not entry.commodity and equipment or false,
		speciesID = itemKey.battlePetSpeciesID or 0,
	}
	if pick.equipment then
		-- Gear is compared with every item level of it, as the game's own sell page
		-- does, and priced from the ones of its own level (any level for green items).
		pick.itemLevel = C_Item.GetCurrentItemLevel(location)
		pick.anyLevel = C_Item.GetItemQuality(location) == Enum.ItemQuality.Uncommon
		itemKey.itemLevel, itemKey.itemSuffix = 0, 0
	end
	searchNote = (said and (said .. " ") or "") .. "Checking prices..."
	local key = entry.key
	Search.Request(OWNER, itemKey, not entry.commodity, function(results)
		if selected and selected.key == key then onListings(results) end
	end, entry.commodity)
	drawPicked()
	drawBags()
	updateTotals()
	guarded(putNative, entry)
	guarded(fillNative)
	scrollToPicked()
end

-- A name without the icons it can carry: an item's link has its quality icon
-- inside the brackets, after the name.
local function withoutIcons(name)
	return strtrim((name:gsub("|A.-|a", ""):gsub("|T.-|t", "")))
end

-- An item's name as plain text ("" while the game has none). A caged pet's is in
-- its link, as its item is only the cage; so is any item's the game hasn't loaded.
local function plainName(entry)
	local name = entry.itemID ~= ns.PET_CAGE_ITEM and ns.Format.ItemName(entry.itemID) or entry.link:match("%[(.-)%]")
	return name and withoutIcons(name) or ""
end

-- Whether the line is one the search box asks for: any part of its name, in any case.
local function matches(entry)
	return filter == "" or plainName(entry):lower():find(filter, 1, true) ~= nil
end

---------------------------------------------------------------------------
-- Sorting by a column
---------------------------------------------------------------------------

-- Whether TSM or personal auction history is there to say an item's sale rate.
local function hasRates()
	return ns.Prices.HasSaleRate()
end

-- What a line is sorted by, for each column but the name. Your price addon may
-- have no price or no sale rate for an item (nil).
local SORT_VALUES = {
	price = function(entry) return ns.Prices.Sale(entry.link, entry.itemID) end,
	rate = function(entry) return ns.Prices.SaleRate(entry.link) end,
	amount = function(entry) return entry.count end,
}

-- The column the list is sorted by, and whether that's A to Z or lowest first.
-- A list left sorted by sale rate goes by name while TSM isn't there: it has no
-- such column then.
local function sortOrder()
	local key, ascending = ns.db.sellSort, ns.db.sellSortAscending == true
	if key == "name" then return key, ascending end
	if not SORT_VALUES[key] or (key == "rate" and not hasRates()) then return "name", true end
	return key, ascending
end

-- By name, then by key: the list's order until you sort it by another column,
-- and what settles two lines that are the same in the sorted column.
local function byName(a, b)
	if a.name ~= b.name then return a.name < b.name end
	return a.key < b.key
end

-- Puts lines in the sorted column's order. `values` is each line's
-- price, sale rate or amount (line -> value), read before the sorting, so the
-- price addon is never asked while two lines are compared; nil when the list
-- goes by name. A line without a value goes last whichever way the column is
-- sorted, and lines with the same value go by name, then by key, so the order
-- is the same every time.
local function sortLines(lines, values, ascending)
	if not values then
		table.sort(lines, ascending and byName or function(a, b)
			if a.name ~= b.name then return a.name > b.name end
			return a.key < b.key
		end)
		return
	end
	table.sort(lines, function(a, b)
		local valueA, valueB = values[a], values[b]
		if valueA == valueB then return byName(a, b) end
		if valueA == nil then return false end
		if valueB == nil then return true end
		if ascending then return valueA < valueB end
		return valueA > valueB
	end)
end

-- How wide a column of a bag line is. The amount and the sale rate are only as
-- wide as their names, so the one the list is sorted by is wider by its arrow.
local COLUMN_WIDTHS = { price = PRICE_WIDTH, rate = RATE_WIDTH, amount = COUNT_WIDTH }
local function columnWidth(key)
	local width = COLUMN_WIDTHS[key]
	if key ~= "price" and key == sortOrder() then width = width + ARROW_ROOM end
	return width
end

-- Puts the columns' names over the columns of a bag line (see drawBag), from the
-- right, and the sorted one's in gold with an arrow beside it: down for highest
-- first or Z to A, up for lowest first or A to Z.
local function drawHeaders()
	local sorted, ascending = sortOrder()
	local rated = hasRates()
	if headers.rate then headers.rate:SetShown(rated) end
	local right = -(SCROLLBAR_ROOM + 8) -- a line's right edge, then its amount
	for _, key in ipairs({ "amount", "rate", "price" }) do
		local header = headers[key]
		if header and (key ~= "rate" or rated) then
			local width = columnWidth(key)
			header:ClearAllPoints()
			header:SetPoint("BOTTOMRIGHT", bagInset, "TOPRIGHT", right, 1)
			header:SetSize(width, HEADER_HEIGHT)
			right = right - width - COLUMN_GAP
		end
	end
	-- The item's name has the rest of the line.
	headers.name:ClearAllPoints()
	headers.name:SetPoint("BOTTOMLEFT", bagInset, "TOPLEFT", INSET_PAD + 6, 1)
	headers.name:SetPoint("BOTTOMRIGHT", bagInset, "TOPRIGHT", right, 1)
	headers.name:SetHeight(HEADER_HEIGHT)
	for key, header in pairs(headers) do
		local sorts = key == sorted
		header.text:SetText(sorts and Color("heading", header.label) or header.label)
		local arrow = header.arrow
		arrow:SetShown(sorts)
		if sorts then
			if ascending then arrow:SetTexCoord(0, 1, 1, 0) else arrow:SetTexCoord(0, 1, 0, 1) end
			arrow:ClearAllPoints()
			local textWidth = header.text:GetStringWidth()
			if key == "name" then
				arrow:SetPoint("LEFT", header, "LEFT", textWidth + 3, 0)
			else
				arrow:SetPoint("RIGHT", header, "RIGHT", -textWidth - 3, 0)
			end
		end
	end
end

-- A click on a column's name: the list is sorted by that column, or the other
-- way round when it already was. Names start A to Z, the rest highest first.
local function setSort(key)
	local sorted, ascending = sortOrder()
	if sorted == key then
		ns.db.sellSortAscending = not ascending
	else
		ns.db.sellSortAscending = key == "name"
	end
	ns.db.sellSort = key
	drawHeaders()
	drawBags()
end

-- The list as it's shown: your favorites first, then the rest, each in the sorted
-- column's order, and the hidden items, sorted the same way. What the search box
-- doesn't ask for is left out of both.
local function shownLines()
	local favorites, rest, hidden = {}, {}, {}
	local key, ascending = sortOrder()
	local read = SORT_VALUES[key]
	local values = read and {} or nil
	for _, entry in ipairs(entries) do
		if matches(entry) then
			if values then values[entry] = read(entry) end
			if ns.db.sellHidden[entry.itemID] then
				hidden[#hidden + 1] = entry
			elseif ns.db.sellFavorites[entry.itemID] then
				favorites[#favorites + 1] = entry
			else
				rest[#rest + 1] = entry
			end
		end
	end
	sortLines(favorites, values, ascending)
	sortLines(rest, values, ascending)
	sortLines(hidden, values, ascending)
	local list = favorites
	for _, entry in ipairs(rest) do list[#list + 1] = entry end
	return list, hidden
end

-- The line after `key` in the list as it's shown, or the one before it at the end.
local function neighbor(key)
	local shown, hidden = shownLines()
	if showHidden then
		for _, entry in ipairs(hidden) do shown[#shown + 1] = entry end
	end
	for index, entry in ipairs(shown) do
		if entry.key == key then return shown[index + 1] or shown[index - 1] end
	end
end

local function bagTooltip(row)
	local entry = row.data and row.data.entry
	if not entry then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetBagItem(entry.bag, entry.slot)
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(Color("simulated", "Click: pick it to sell"))
	GameTooltip:AddLine(Color("simulated", ns.db.sellHidden[entry.itemID] and "Right-click: bring it back to the list"
		or "Right-click: make it a favorite, or hide it"))
	GameTooltip:Show()
end

-- A right-click on an item: favorite it, or hide it from the list.
local function bagMenu(row, entry)
	GameTooltip:Hide()
	local itemID = entry.itemID
	MenuUtil.CreateContextMenu(row, function(_, root)
		if not ns.db.sellHidden[itemID] then
			root:CreateButton(ns.db.sellFavorites[itemID] and "Remove from favorites" or "Add to favorites", function()
				ns.db.sellFavorites[itemID] = not ns.db.sellFavorites[itemID] or nil
				drawBags()
			end)
		end
		root:CreateButton(ns.db.sellHidden[itemID] and "Bring back to the list" or "Hide from this list", function()
			ns.db.sellHidden[itemID] = not ns.db.sellHidden[itemID] or nil
			if selected and selected.key == entry.key and ns.db.sellHidden[itemID] then
				choose(nil)
			else
				drawBags()
			end
		end)
	end)
end

local function bagClick(row, mouseButton)
	local data = row.data
	if not data then return end
	if data.toggle then
		showHidden = not showHidden
		drawBags()
		return
	end
	local entry = data.entry
	if not entry then return end
	if mouseButton == "RightButton" then
		bagMenu(row, entry)
	elseif IsModifiedClick() then
		HandleModifiedItemClick(entry.link)
	else
		choose(entry)
	end
end

-- A bag line's parts: the item's icon, its name, and the amount in a column of
-- its own at the right, so names and amounts each line up down the list.
local function createBagRow(row)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row.stripe = row:CreateTexture(nil, "BACKGROUND")
	row.stripe:SetAllPoints()
	row.stripe:SetColorTexture(1, 1, 1, 0.035)
	row.picked = row:CreateTexture(nil, "BACKGROUND", nil, 1)
	row.picked:SetAllPoints()
	row.picked:SetColorTexture(1, 0.82, 0, 0.2)
	row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.highlight:SetAllPoints()
	row.highlight:SetColorTexture(1, 1, 1, 0.08)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(ICON_SIZE, ICON_SIZE)
	row.icon:SetPoint("LEFT", 6, 0)
	row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- without the icon's own border
	row.count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.count:SetPoint("RIGHT", -8, 0)
	row.count:SetWidth(COUNT_WIDTH)
	row.count:SetJustifyH("RIGHT")
	row.rate = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.rate:SetPoint("RIGHT", row.count, "LEFT", -COLUMN_GAP, 0)
	row.rate:SetWidth(RATE_WIDTH)
	row.rate:SetJustifyH("RIGHT")
	row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.price:SetWidth(PRICE_WIDTH)
	row.price:SetJustifyH("RIGHT")
	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	row:SetScript("OnClick", bagClick)
	row:SetScript("OnEnter", bagTooltip)
	row:SetScript("OnLeave", GameTooltip_Hide)
end

-- The item's name in its rarity's color with its quality after it, or plain for
-- a hidden item. A caged pet goes by its link: its item is only the cage.
local function bagName(entry, plain)
	local name = plainName(entry)
	if name == "" then name = "Loading..." end
	if entry.itemID == ns.PET_CAGE_ITEM then
		if not plain then name = entry.link end -- its rarity is the link's color
	elseif not plain then
		name = ns.Format.RarityColored(entry.itemID, name)
	end
	-- The quality icon goes on once: the game's for a material, or else the one in the link.
	local quality = ns.Blizzard.ReagentQualityMarkup(entry.itemID) or entry.link:match("%[.-(|A.-|a)%]")
	return name .. (quality and (" " .. quality) or "")
end

-- A favorite's star, to go before its name.
local function favoriteMark()
	if C_Texture.GetAtlasInfo(FAVORITE_ATLAS) then return format("|A:%s:14:14|a ", FAVORITE_ATLAS) end
	return Color("heading", "* ")
end

-- One line of the list: an item, or the line at the bottom that says how many
-- items are hidden.
local function drawBag(row, data)
	if not row.text then createBagRow(row) end
	row.data = data
	local entry = data.entry
	row.picked:SetShown(entry ~= nil and selected ~= nil and selected.key == entry.key)
	row.stripe:SetShown(data.stripe == true)
	-- Only an item has an icon, an amount and a price.
	row.icon:SetShown(entry ~= nil)
	row.count:SetShown(entry ~= nil)
	row.price:SetShown(entry ~= nil)
	-- TSM's sale rate has its column only with TSM; without it the price sits by the amount.
	local rated = hasRates()
	row.rate:SetShown(entry ~= nil and rated)
	-- The sorted column is wider, as its name over the list is (see columnWidth).
	row.count:SetWidth(columnWidth("amount"))
	row.rate:SetWidth(columnWidth("rate"))
	row.price:ClearAllPoints()
	row.price:SetPoint("RIGHT", rated and row.rate or row.count, "LEFT", -COLUMN_GAP, 0)
	row.text:ClearAllPoints()
	if entry then
		row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
		row.text:SetPoint("RIGHT", row.price, "LEFT", -6, 0)
	else
		row.text:SetPoint("LEFT", 6, 0)
		row.text:SetPoint("RIGHT", -6, 0)
	end
	if data.toggle then
		row.text:SetText(Color("muted", showHidden and "Don't list the hidden items"
			or format("%d hidden. Click to list them.", data.count)))
	else
		row.icon:SetTexture(entry.icon or C_Item.GetItemIconByID(entry.itemID))
		row.icon:SetDesaturated(data.hidden == true)
		row.icon:SetAlpha(data.hidden and 0.6 or 1)
		local count = BreakUpLargeNumbers(entry.count)
		-- What one sells for, from your price addon: the same price the picked item shows below.
		local price = ns.Prices.Sale(entry.link, entry.itemID)
		if data.hidden then
			row.text:SetText(Color("muted", bagName(entry, true)))
			row.count:SetText(Color("muted", count))
		else
			row.text:SetText((ns.db.sellFavorites[entry.itemID] and favoriteMark() or "") .. bagName(entry))
			row.count:SetText(count)
		end
		row.price:SetText(price and ns.Format.Money(price) or Color("muted", "-"))
		row.price:SetAlpha(data.hidden and 0.6 or 1)
		-- The share of the item's auctions that sell, from TSM.
		local rate = rated and ns.Prices.SaleRate(entry.link) or nil
		row.rate:SetText(rate and ns.Format.SaleRate(rate) or Color("muted", "-"))
		row.rate:SetAlpha(data.hidden and 0.6 or 1)
	end
	if GameTooltip:IsOwned(row) then
		if entry then bagTooltip(row) else GameTooltip:Hide() end
	end
end

-- Your favorites, then the rest, then the hidden items if they're listed.
drawBags = function()
	local list, hidden = shownLines()
	local rows = {}
	for index, entry in ipairs(list) do
		rows[#rows + 1] = { entry = entry, stripe = index % 2 == 0 }
	end
	if #hidden > 0 then
		rows[#rows + 1] = { toggle = true, count = #hidden }
		if showHidden then
			for index, entry in ipairs(hidden) do
				rows[#rows + 1] = { entry = entry, hidden = true, stripe = index % 2 == 0 }
			end
		end
	end
	bagBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	emptyText:SetText(#entries == 0 and EMPTY_TEXT or NO_MATCH_TEXT)
	emptyText:SetShown(#list + #hidden == 0)
end

local function postedText(this)
	return format("Posted %s.", ns.Format.Sellable(this.itemID, this.link, this.qty))
end

-- Reads the bags again. The picked item stays picked while you still have it;
-- once it's gone (posted, most likely) the next line is picked.
local function scan()
	local after = selected and neighbor(selected.key)
	entries, byKey = {}, {}
	local unknown = false
	for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or 4 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID and info.hyperlink and not info.isBound then
				local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
				if C_AuctionHouse.IsSellItemValid(location, false) then
					local status = C_AuctionHouse.GetItemCommodityStatus(location)
					if status == Enum.ItemCommodityStatus.Unknown then
						unknown = true
					else
						local commodity = status == Enum.ItemCommodityStatus.Commodity
						local key = commodity and tostring(info.itemID) or info.hyperlink
						local entry = byKey[key]
						if not entry then
							entry = { key = key, itemID = info.itemID, link = info.hyperlink, commodity = commodity,
								bag = bag, slot = slot, count = 0, icon = info.iconFileID,
								name = C_Item.GetItemNameByID(info.itemID) or "" }
							byKey[key] = entry
							entries[#entries + 1] = entry
						end
						entry.count = entry.count + (info.stackCount or 1)
					end
				end
			end
		end
	end
	table.sort(entries, byName)
	if selected then
		local same = byKey[selected.key]
		if same then
			selected = same
			available = math.max(C_AuctionHouse.GetAvailablePostCount(locationOf(same)) or 0, 1)
			drawPicked()
			drawBags()
			updateTotals()
			guarded(restoreNative)
		else
			local said = posting and posting.key == selected.key and postedText(posting) or nil
			choose(after and byKey[after.key] or nil, said)
		end
	else
		drawBags()
		updateTotals()
	end
	-- The game is still loading some items: look again shortly.
	if unknown and scanTries < SCAN_TRIES then
		scanTries = scanTries + 1
		C_Timer.After(SCAN_WAIT, function()
			if panel:IsVisible() and Search.IsOpen() then scan() end
		end)
	end
end

---------------------------------------------------------------------------
-- Posting
---------------------------------------------------------------------------

local function stopPosting()
	posting = nil
	if panel then updateTotals() end
end

-- Gives up on a post the auction house never answered, so Post comes back.
-- Several of one item go up one at a time, and each one that does starts the wait again.
local function watch(this)
	C_Timer.After(POST_WAIT, function()
		if posting ~= this or this.confirming then return end
		if this.seen and GetTime() - this.seen < POST_WAIT then return watch(this) end
		stopPosting()
	end)
end

-- Post was clicked: puts the auction up. The game only takes this from a click.
local function post()
	if not selected or posting then return end
	local entry = selected
	if C_Container.GetContainerItemID(entry.bag, entry.slot) ~= entry.itemID then
		scan()
		return
	end
	if not C_AuctionHouse.IsThrottledMessageSystemReady() then
		searchNote = "The auction house is busy. Try again in a moment."
		updateTotals()
		return
	end
	local this = { key = entry.key, itemID = entry.itemID, link = entry.link, commodity = entry.commodity,
		location = locationOf(entry), duration = ns.db.sellDuration, qty = amountBox:GetNumber(), price = getPrice() }
	if this.qty < 1 or this.qty > available or this.price <= 0 then return end
	posting = this
	-- The game answers true when it wants the auction confirmed first; it then asks
	-- for that itself (see the post warning below). Nothing else happens between the
	-- click and this call: the game can refuse a click it doesn't count as yours, and
	-- says so while the call runs (see ADDON_ACTION_BLOCKED below).
	calling, refused = true, false
	if this.commodity then
		C_AuctionHouse.PostCommodity(this.location, this.duration, this.qty, this.price)
	else
		C_AuctionHouse.PostItem(this.location, this.duration, this.qty, nil, this.price)
	end
	calling = false
	if refused then
		local native = nativeKey == this.key
		lastRefusal = format("in combat: %s, on the game's sell page: %s", tostring(InCombatLockdown()), tostring(native))
		searchNote = native and "The game didn't take that click. Use Create Auction instead."
			or "The game didn't take that click. Try Post again."
		stopPosting()
		return
	end
	-- The line that's next in the list right now is the one picked once the auction
	-- is up: selling part of a stack can move this line first, in a list sorted by amount.
	this.after = neighbor(this.key)
	updateTotals() -- Post greys out until the auction is up
	watch(this)
end

-- The auction is up: on to the next line.
local function posted()
	local this = posting
	posting = nil
	if not panel then return end
	if selected and selected.key == this.key then
		choose(this.after and byKey[this.after.key] or neighbor(this.key), postedText(this))
	else
		updateTotals()
	end
end

StaticPopupDialogs["CRAFTONOMICS_POST_WARNING"] = {
	text = "%s",
	button1 = ACCEPT,
	button2 = CANCEL,
	OnAccept = function()
		local this = posting
		if not this then return end
		this.confirming = false
		if this.commodity then
			C_AuctionHouse.ConfirmPostCommodity(this.location, this.duration, this.qty, this.price)
		else
			C_AuctionHouse.ConfirmPostItem(this.location, this.duration, this.qty, nil, this.price)
		end
		watch(this)
	end,
	OnCancel = function() stopPosting() end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	showAlert = true,
	preferredIndex = 3,
}

-- The game wants this auction confirmed. Its own question only knows the game's
-- sell page, so it's swapped for one that confirms the auction posted from here.
local function askToConfirm()
	if not posting then return end
	posting.confirming = true
	StaticPopup_Hide("AUCTION_HOUSE_POST_WARNING")
	StaticPopup_Show("CRAFTONOMICS_POST_WARNING", CONFIRM_AUCTION_POSTING_TEXT or "Post this auction?")
end

---------------------------------------------------------------------------
-- The tab
---------------------------------------------------------------------------

-- Picks the line of an item that was put on the game's sell page. The bags are
-- read again first when the list doesn't have it yet.
adopt = function(key)
	if not byKey[key] then scan() end
	local entry = byKey[key]
	if not entry then return end
	-- You picked it from your bags, so it shows in the list whatever was hiding it:
	-- a search it doesn't match, or the hidden items not listed.
	if not matches(entry) then searchBox:SetText("") end
	if ns.db.sellHidden[entry.itemID] then showHidden = true end
	choose(entry)
end

-- Follows both of the game's sell pages from the start, so an item put on one
-- from your bags is noticed before anything was picked here.
local function followPages()
	local auctionHouse = Search.GameWindow()
	if not auctionHouse then return end
	for _, page in ipairs({ auctionHouse.CommoditiesSellFrame, auctionHouse.ItemSellFrame }) do
		if page then follow(page) end
	end
end

-- Called when the window opens or changes tab at the auction house, so an item
-- you put up for sale is noticed on any tab, before this one was ever opened.
function Sell.Follow()
	guarded(followPages)
end

local function refresh()
	local open = Search.IsOpen()
	body:SetShown(open)
	away:SetShown(not open)
	if open then
		scanTries = 0
		guarded(followPages)
		drawHeaders()
		if not selected then choose(nil) end
		scan()
		-- Nothing picked here, but an item is already on the game's sell page: that one.
		if not selected then
			local ok, key = pcall(shownKey)
			if ok and key then adopt(key) end
		end
		-- A price check that was dropped when the tab was left is asked again.
		if selected and not listings then choose(selected) end
		guarded(showPicked)
	end
end

local function numberBox(parent, width, letters)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(width, 22)
	box:SetAutoFocus(false)
	box:SetNumeric(true)
	box:SetMaxLetters(letters)
	box:SetScript("OnEnterPressed", box.ClearFocus)
	return box
end

local function label(parent, text, y)
	local fontString = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	fontString:SetPoint("TOPLEFT", PAD, y - 5)
	fontString:SetText(text)
	return fontString
end

local function coin(parent, box, name)
	local fontString = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fontString:SetPoint("LEFT", box, "RIGHT", 2, 0)
	fontString:SetText(format("|TInterface\\MoneyFrame\\UI-%sIcon:%d:%d|t", name, COIN, COIN))
	return fontString
end

local function scrollList(parent, y, rowHeight, rows, draw, width)
	local inset = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", EDGE, y)
	inset:SetSize(width - 2 * EDGE, rows * rowHeight + 2 * INSET_PAD)
	local box = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
	box:SetPoint("TOPLEFT", inset, "TOPLEFT", INSET_PAD, -INSET_PAD)
	box:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -SCROLLBAR_ROOM, INSET_PAD)
	local bar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
	bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0)
	bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(rowHeight)
	view:SetElementInitializer("Button", draw)
	ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
	return box, inset, bar
end

-- One column's name over the bag list, as a button: a click on it sorts the list
-- by that column (see setSort). It's as wide as its column; its text isn't held
-- to that, so a name a little wider than its column still shows whole.
local function createHeader(key, label)
	local header = CreateFrame("Button", nil, body)
	header.text = header:CreateFontString(nil, "OVERLAY", "GameFontHighlight") -- white; the sorted one turns gold
	header.text:SetPoint(key == "name" and "LEFT" or "RIGHT")
	header.label = label
	header.arrow = header:CreateTexture(nil, "OVERLAY")
	header.arrow:SetSize(SORT_ARROW_SIZE, SORT_ARROW_SIZE)
	if C_Texture.GetAtlasInfo(SORT_ARROW_ATLAS) then
		header.arrow:SetAtlas(SORT_ARROW_ATLAS)
	else
		header.arrow:SetTexture(SORT_ARROW_FILE)
	end
	header:SetScript("OnClick", function() setSort(key) end)
	header:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(label)
		GameTooltip:AddLine(Color("simulated", "Click to sort; click again to reverse."))
		GameTooltip:Show()
	end)
	header:SetScript("OnLeave", GameTooltip_Hide)
	headers[key] = header
end

-- The tab is made by three functions, not one: Lua lets a function use at most
-- 60 of this file's variables, and one function making all of it goes past that
-- (the file then doesn't load at all). Keep each of them well under it.

-- The search box and the bag list, from `y` down.
-- Returns where the form starts.
local function createLists(width, y)
	-- The search box: the bag list follows what's typed, a letter at a time.
	searchBox = CreateFrame("EditBox", nil, body, "SearchBoxTemplate")
	searchBox:SetPoint("TOPLEFT", EDGE + 6, y)
	searchBox:SetPoint("RIGHT", -EDGE - 2, 0)
	searchBox:SetHeight(SEARCH_HEIGHT)
	searchBox:SetAutoFocus(false)
	searchBox:SetMaxLetters(40)
	searchBox:SetFontObject("GameFontHighlight")
	if searchBox.Instructions then searchBox.Instructions:SetFontObject("GameFontDisable") end
	searchBox:HookScript("OnTextChanged", function(self)
		local typed = strtrim(self:GetText()):lower()
		if typed == filter then return end
		filter = typed
		drawBags()
	end)
	y = y - SEARCH_ROOM - HEADER_ROOM
	bagBox, bagInset = scrollList(body, y, ROW_HEIGHT, BAG_ROWS, drawBag, width)
	-- The columns' names, over the columns of a bag line (see drawHeaders).
	createHeader("name", "Item")
	createHeader("price", "Price")
	createHeader("rate", "Sale rate")
	createHeader("amount", "Amount")
	drawHeaders()
	emptyText = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	emptyText:SetPoint("CENTER", bagInset, "CENTER")
	emptyText:SetText(EMPTY_TEXT)
	return y - BAG_HEIGHT - LIST_GAP
end

-- The price, amount and duration, with the totals and the note under them, from
-- `y` down.
local function createForm(y)
	local function changed(_, userInput)
		if userInput then priceTouched = true end
		updateTotals()
		if not pulling then guarded(fillNative) end
	end
	label(body, "Price", y)
	goldBox = numberBox(body, 70, 7)
	goldBox:SetPoint("TOPLEFT", PAD + LABEL_WIDTH, y)
	silverBox = numberBox(body, 30, 2)
	silverBox:SetPoint("LEFT", coin(body, goldBox, "Gold"), "RIGHT", 10, 0)
	local lastCoin = coin(body, silverBox, "Silver")
	if usesCopper then
		copperBox = numberBox(body, 30, 2)
		copperBox:SetPoint("LEFT", lastCoin, "RIGHT", 10, 0)
		lastCoin = coin(body, copperBox, "Copper")
	end
	eachText = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	eachText:SetPoint("LEFT", lastCoin, "RIGHT", 8, 0)
	y = y - LINE

	label(body, "Amount", y)
	amountBox = numberBox(body, 70, 6)
	amountBox:SetPoint("TOPLEFT", PAD + LABEL_WIDTH, y)
	ofText = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	ofText:SetPoint("LEFT", amountBox, "RIGHT", 8, 0)
	local all = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
	all:SetText("All")
	all:SetSize(50, 22)
	all:SetPoint("LEFT", ofText, "RIGHT", 10, 0)
	all:SetScript("OnClick", function()
		if selected then amountBox:SetText(tostring(available)) end
		updateTotals()
	end)
	y = y - LINE

	-- Tab walks through the boxes, as on the game's own sell page.
	local boxes = { goldBox, silverBox, copperBox or amountBox, copperBox and amountBox or nil }
	for index, box in ipairs(boxes) do
		box:SetScript("OnTextChanged", changed)
		box:SetScript("OnTabPressed", function() boxes[index % #boxes + 1]:SetFocus() end)
	end

	label(body, "Lasts", y)
	for index, text in ipairs(DURATIONS) do
		local button = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
		button:SetText(text)
		button:SetSize(88, 22)
		button:SetPoint("TOPLEFT", PAD + LABEL_WIDTH - 4 + (index - 1) * 92, y)
		button:SetScript("OnClick", function()
			ns.db.sellDuration = index
			drawDurations()
			updateTotals()
			guarded(fillNative)
		end)
		durationButtons[index] = button
	end
	y = y - LINE - 2

	totalsText = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	totalsText:SetPoint("TOPLEFT", PAD, y)
	totalsText:SetPoint("RIGHT", -PAD, 0)
	totalsText:SetJustifyH("LEFT")
	totalsText:SetJustifyV("TOP")
	totalsText:SetWordWrap(false)
	totalsText:SetHeight(NOTE_LINE) -- one line: the deposit, then what you get
	y = y - NOTE_LINE - 2
	noteText = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	noteText:SetPoint("TOPLEFT", PAD, y)
	noteText:SetPoint("RIGHT", -PAD, 0)
	noteText:SetJustifyH("LEFT")
	noteText:SetJustifyV("TOP")
	noteText:SetWordWrap(false) -- every message is written to fit one line
	noteText:SetHeight(NOTE_LINE)
	-- At the end of that line while a price scan runs.
	stopScanButton = ns.PricesTab.StopButton(body)
	stopScanButton:SetPoint("TOPRIGHT", -PAD, y + 2)
end

-- Post and Skip, along the bottom.
local function createButtons()
	skipButton = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
	skipButton:SetText("Skip")
	skipButton:SetSize(80, 24)
	skipButton:SetPoint("BOTTOMRIGHT", -PAD, 10)
	skipButton:SetScript("OnClick", function()
		if selected then choose(neighbor(selected.key)) end
	end)
	postButton = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
	postButton:SetText("Post")
	postButton:SetHeight(24)
	postButton:SetPoint("BOTTOMLEFT", PAD, 10)
	postButton:SetPoint("RIGHT", skipButton, "LEFT", -8, 0)
	postButton:SetScript("OnClick", post)
end

-- Makes the tab's frame inside the window. Called once, the first time the tab
-- is opened.
function Sell.Create(parent, width)
	usesCopper = C_AuctionHouse.SupportsCopperValues ~= nil and C_AuctionHouse.SupportsCopperValues() == true
	panel = CreateFrame("Frame", nil, parent)
	panel:SetAllPoints()
	panel:Hide()
	away = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	away:SetPoint("CENTER")
	away:SetWidth(width - 80)
	away:SetText(AWAY_TEXT)
	body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints()
	createForm(createLists(width, -TOP))
	createButtons()

	-- Never chosen here: the game's own choice, so filling in the game's sell page
	-- doesn't change what you set there.
	if not DURATIONS[ns.db.sellDuration] then
		local own = tonumber(GetCVar("auctionHouseDurationDropdown"))
		ns.db.sellDuration = DURATIONS[own] and own or 2
	end
	drawDurations()
	panel:SetScript("OnShow", refresh)
	panel:SetScript("OnHide", function()
		Search.Drop(OWNER)
		GameTooltip:Hide()
	end)
	return panel
end

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("AUCTION_HOUSE_AUCTION_CREATED")
events:RegisterEvent("AUCTION_HOUSE_POST_WARNING")
events:RegisterEvent("AUCTION_HOUSE_POST_ERROR")
events:RegisterEvent("AUCTION_HOUSE_SHOW_ERROR")
events:RegisterEvent("AUCTION_MULTISELL_UPDATE")
events:RegisterEvent("AUCTION_MULTISELL_FAILURE")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("PLAYER_MONEY")
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
events:SetScript("OnEvent", function(_, event, numPosted, total)
	if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
		-- The game refused something. While Post's own call runs, that's the post.
		if calling then refused = true end
		return
	end
	if event == "AUCTION_HOUSE_CLOSED" then
		-- Nothing picked or half posted outlives the auction house.
		selected, pick, listings, posting, nativeKey, seenKey = nil, nil, nil, nil, nil, nil
		-- A search is as old as this visit to the auction house.
		if searchBox then searchBox:SetText("") end
		StaticPopup_Hide("CRAFTONOMICS_POST_WARNING")
	end
	if event == "AUCTION_HOUSE_AUCTION_CREATED" then
		-- Several of one item (not a stack) go up one at a time: the last one ends it.
		if posting then
			posting.created = (posting.created or 0) + 1
			posting.seen = GetTime()
			if posting.commodity or posting.created >= posting.qty then posted() end
		end
	elseif event == "AUCTION_MULTISELL_UPDATE" then
		if posting and not posting.commodity then
			posting.seen = GetTime()
			if numPosted >= total then
				posted()
			else
				searchNote = format("Posting %d of %d...", numPosted, total)
				updateTotals()
			end
		end
	elseif event == "AUCTION_MULTISELL_FAILURE" then
		if posting then
			searchNote = "The auction house stopped before all of them were up."
			stopPosting()
		end
	elseif event == "AUCTION_HOUSE_POST_WARNING" then
		-- A moment later: the game is putting up its own question on this event.
		if posting then C_Timer.After(0, askToConfirm) end
	elseif event == "AUCTION_HOUSE_POST_ERROR" or event == "AUCTION_HOUSE_SHOW_ERROR" then
		if posting then
			searchNote = "The auction house didn't take that."
			stopPosting()
		end
	elseif not (panel and panel:IsVisible()) then
		return
	elseif event == "AUCTION_HOUSE_SHOW" or event == "AUCTION_HOUSE_CLOSED" then
		-- A moment later, once the auction house is known to be open or closed.
		C_Timer.After(0, function()
			if panel:IsVisible() then refresh() end
		end)
	elseif not Search.IsOpen() then
		return
	elseif event == "BAG_UPDATE_DELAYED" then
		scan()
	elseif selected then
		updateTotals()
	end
end)

-- Prices changed (an item was just looked up): the list shows them.
function Sell.Redraw()
	if panel and panel:IsVisible() and Search.IsOpen() then drawBags() end
end

-- If non-empty listings arrive for the currently picked item after an empty
-- answer or directly from the game's Sell page, fill the price right away.
Search.onSellResults = function(itemKey, commodity, rows)
	if not (panel and panel:IsVisible() and selected and rows and rows[1]) then return end
	if selected.commodity ~= commodity or itemKey.itemID ~= selected.itemID then return end
	if selected.itemID == ns.PET_CAGE_ITEM and pick and (pick.speciesID or 0) ~= (itemKey.battlePetSpeciesID or 0) then
		return
	end
	if priceTouched or getPrice() > 0 then return end
	if listings and #listings > 0 then return end
	onListings({ commodity = commodity, rows = rows })
end

-- The scan notice comes and goes with the scan.
local scanWas = false
ns.PriceScan.Watch(function()
	local scanning = ns.PriceScan.State() ~= nil
	if scanning == scanWas then return end
	scanWas = scanning
	if panel and panel:IsVisible() then updateTotals() end
end)
