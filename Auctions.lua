-- Craftonomics: the My auctions tab of its auction house window (see
-- ShoppingList.lua). It lists your auctions with the lowest price anyone else
-- asks, says which ones are undercut or have others' auctions listed before them
-- at the same price, and cancels them: one auction for each
-- click, as the game only takes a cancel from a click.
local _, ns = ...

local Auctions = {}
ns.Auctions = Auctions

local format = string.format
local Color = ns.Color
local Search = ns.AuctionSearch

local OWNER = "auctions" -- this tab's name in the line of auction house questions
local EDGE = 8           -- window edge to the list's frame
local PAD = 14           -- window edge to the text
local TOP = 28           -- under the title bar
local BOTTOM = 62        -- room for the status line and the buttons
local INSET_PAD = 4      -- list frame to the rows
local SCROLLBAR_ROOM = 22
local ROW_HEIGHT = 56    -- three lines: the item, your price, then what others ask
local LINE_TOP = 4       -- row's top to its first line
local LINE_STEP = 16     -- one line's top to the next one's
local CANCEL_WIDTH = 64
local COL_STATE_W = 76
local COL_TIME_W = 54
local COL_OTHERS_W = 168
local COL_PRICE_W = 98
local COL_GAP = 8
local LADDER_H = 166
local SPLIT_GAP = 8
local LADDER_ROW_HEIGHT = 22
local LADDER_PRICE_W = 140
local LADDER_QTY_W = 74
local LADDER_OWNER_W = 150
-- How long a cancel waits for the auction house before the button comes back, in seconds.
local CANCEL_WAIT = 6

local AWAY_TEXT = "Open the auction house to see your auctions."
local EMPTY_TEXT = "You have no auctions up."

-- How each auction stands, in the list's order, with its label.
local STATES = { "undercut", "notFirst", "checking", "unknown", "bidOnly", "lowest", "sold" }
local STATE_ORDER = tInvert(STATES)
local STATE_TEXT = {
	undercut = Color("loss", "Undercut"),
	notFirst = Color("missing", "Not first"),
	checking = Color("muted", "Checking..."),
	unknown = Color("muted", "Not checked"),
	bidOnly = Color("muted", "Bid only"),
	lowest = Color("good", "Lowest"),
	sold = Color("heading", "Sold"),
}

local panel, body, away, emptyText, listBox, listInset, listView, headerBar, statusText, nextButton, stopScanButton
local isEmbedded = false
local EMBEDDED_ROW_HEIGHT = 28
-- Right-hand competing postings ladder widgets (embedded mode) + selected auction ID.
local ladder = {}
local selectedKey = nil
local userPicked = false

local function rowKeyOf(auction)
	return auction and (tostring(auction.id) .. (auction.sold and ":s" or ":a")) or nil
end
-- Your auctions, as drawn: { id, itemKey, itemID, link, qty, price, sold, ... }.
local auctions = {}
-- Whether the auction house has said what your auctions are since it opened.
local loaded = false
-- What each item is listed for by others: item key text -> { done, failed, lowest, rows }.
local checks = {}
-- Auctions being cancelled, until the auction house says they're down: id -> true.
local cancelling = {}
-- Something to tell you in place of the status line (the auction house is busy...).
local note
-- While a cancel is handed to the game, and whether the game refused it.
local calling, refused = false, false
-- Auctions the game said came down this visit: id -> true.
local gone = {}

local exact = ns.Format.ExactMoney

local function keyText(itemKey)
	return table.concat({ itemKey.itemID, itemKey.itemLevel or 0, itemKey.itemSuffix or 0,
		itemKey.battlePetSpeciesID or 0 }, ":")
end

-- How many of an item others have listed before your auction: everything cheaper,
-- and at your price what the auction house lists above yours. The second value
-- is true when there are more than that: the listings read stop before yours.
local function aheadOf(auction, check)
	local rows = check.rows
	if not (rows and auction.price) then return 0 end
	local cheaper, ahead = 0, 0
	for _, row in ipairs(rows) do
		if row.price > auction.price then return ahead end
		-- Yours: this very auction, or for stackable items your amount at that price.
		if row.auctionID == auction.id or (row.mine and not row.auctionID and row.price == auction.price) then
			return ahead
		end
		if not row.mine then
			ahead = ahead + (row.qty or 1)
			if row.price < auction.price then cheaper = ahead end
		end
	end
	-- Yours isn't among the listings read. When those end at your price or under
	-- it, all of them come before yours, and more may.
	local last = rows[#rows]
	if last and last.price <= auction.price then return ahead, true end
	return cheaper
end

local function stateOf(auction)
	if auction.sold then return "sold" end
	if not auction.price then return "bidOnly" end
	local check = checks[auction.key]
	if not (check and check.done) then return "checking" end
	if check.failed then return "unknown" end
	if check.lowest and check.lowest < auction.price then return "undercut" end
	return aheadOf(auction, check) > 0 and "notFirst" or "lowest"
end

local function timeText(seconds)
	if not seconds then return "" end
	if seconds >= 3600 then return format("%dh left", math.floor(seconds / 3600)) end
	return format("%dm left", math.max(1, math.floor(seconds / 60)))
end

---------------------------------------------------------------------------
-- Cancelling
---------------------------------------------------------------------------

local draw, ask, drawLadder

local cancelPopupShown = false

-- Takes one auction down. Called from a click, which is what the game asks for.
-- An auction someone bid on costs gold to cancel, so that one asks first.
local function cancel(auction, confirmed)
	if cancelling[auction.id] then return end
	if not C_AuctionHouse.CanCancelAuction(auction.id) then
		note = "That auction can't be cancelled."
		draw()
		return
	end
	local cost = C_AuctionHouse.GetCancelCost(auction.id) or 0
	if cost > 0 and not confirmed then
		if ns.TaintTrace then ns.TaintTrace("auctions:cancelPopup") end
		cancelPopupShown = true
		StaticPopup_Show("CRAFTONOMICS_CANCEL_AUCTION", exact(cost), nil, auction)
		return
	end
	if not C_AuctionHouse.IsThrottledMessageSystemReady() then
		note = "The auction house is busy. Click again in a moment."
		draw()
		return
	end
	note = nil
	cancelling[auction.id] = true
	-- The game can refuse a click it doesn't count as yours, and says so while the
	-- call runs (see ADDON_ACTION_BLOCKED below).
	calling, refused = true, false
	C_AuctionHouse.CancelAuction(auction.id)
	calling = false
	if refused then
		cancelling[auction.id] = nil
		note = "The game didn't take that click. Its own Auctions tab can cancel it."
		draw()
		return
	end
	draw()
	local id = auction.id
	C_Timer.After(CANCEL_WAIT, function()
		if cancelling[id] then
			-- The game never said this one came down: your auctions are read again to see.
			cancelling[id] = nil
			if panel:IsVisible() then
				draw()
				if Search.IsOpen() then ask() end
			end
		end
	end)
end

StaticPopupDialogs["CRAFTONOMICS_CANCEL_AUCTION"] = {
	text = "Someone has bid on this auction, so cancelling it costs %s.\n\nCancel it anyway?",
	button1 = YES,
	button2 = NO,
	OnAccept = function(_, auction)
		cancelPopupShown = false
		cancel(auction, true)
	end,
	OnHide = function() cancelPopupShown = false end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	showAlert = true,
	preferredIndex = 3,
}

-- The first undercut auction in the list that isn't on its way down already.
-- Auctions someone bid on are left to their own Cancel button, which asks first.
local function nextUndercut()
	for _, auction in ipairs(auctions) do
		if stateOf(auction) == "undercut" and not cancelling[auction.id] and not auction.bid then return auction end
	end
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function rowTooltip(row)
	local auction = row.data
	if not auction then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	if auction.link then GameTooltip:SetHyperlink(auction.link) else GameTooltip:SetItemByID(auction.itemID) end
	if not auction.sold and auction.seconds then
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine("Time left", timeText(auction.seconds), 0.8, 0.8, 0.8, 1, 1, 1)
	end
	local check = not auction.sold and checks[auction.key] or nil
	if check and check.done and not check.failed and auction.price then
		local ahead, more = aheadOf(auction, check)
		if not auction.seconds then GameTooltip:AddLine(" ") end
		GameTooltip:AddLine("Competition", 1, 0.82, 0)
		GameTooltip:AddDoubleLine("  Lowest other", check.lowest and exact(check.lowest) or "No others",
			0.8, 0.8, 0.8, 1, 1, 1)
		if ahead > 0 then
			GameTooltip:AddDoubleLine("  Ahead of yours",
				format("%s%s", BreakUpLargeNumbers(ahead), more and "+" or ""), 0.8, 0.8, 0.8, 1, 1, 1)
		end
	end
	if isEmbedded then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(Color("simulated", "Click: inspect all postings"))
	end
	GameTooltip:Show()
end

local function rowClick(row)
	local auction = row.data
	if not auction then return end
	if auction.link and IsModifiedClick() then
		if ns.UI and ns.UI.HandleModifiedItemClick then ns.UI.HandleModifiedItemClick(auction.link) end
		return
	end
	local rk = rowKeyOf(auction)
	if isEmbedded and (selectedKey ~= rk or not userPicked) then
		selectedKey = rk
		userPicked = true
		draw()
	end
end

local function cancelTooltip(button)
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	GameTooltip:AddLine("Cancel this auction", 1, 1, 1)
	GameTooltip:AddLine("It comes back in the mail. You don't get its deposit back.", nil, nil, nil, true)
	GameTooltip:Show()
end

local function layoutRow(row)
	if row.embeddedMode == isEmbedded then return end
	row.embeddedMode = isEmbedded
	row.state:ClearAllPoints()
	row.time:ClearAllPoints()
	row.name:ClearAllPoints()
	row.prices:ClearAllPoints()
	row.others:ClearAllPoints()
	local right = -(4 + CANCEL_WIDTH + 8)
	if isEmbedded then
		row.state:SetPoint("RIGHT", right, 0)
		row.state:SetWidth(COL_STATE_W)
		row.state:SetJustifyH("RIGHT")
		row.time:Show()
		row.time:SetPoint("RIGHT", row.state, "LEFT", -COL_GAP, 0)
		row.time:SetWidth(COL_TIME_W)
		row.time:SetJustifyH("RIGHT")
		row.others:SetPoint("RIGHT", row.time, "LEFT", -COL_GAP, 0)
		row.others:SetWidth(COL_OTHERS_W)
		row.others:SetJustifyH("RIGHT")
		row.prices:SetPoint("RIGHT", row.others, "LEFT", -COL_GAP, 0)
		row.prices:SetWidth(COL_PRICE_W)
		row.prices:SetJustifyH("RIGHT")
		row.name:SetPoint("LEFT", 6, 0)
		row.name:SetPoint("RIGHT", row.prices, "LEFT", -COL_GAP, 0)
		row.name:SetJustifyH("LEFT")
	else
		row.time:Show()
		row.state:SetWidth(0)
		row.state:SetPoint("TOPRIGHT", right, -LINE_TOP)
		row.state:SetJustifyH("RIGHT")
		row.time:SetWidth(0)
		row.time:SetPoint("TOPRIGHT", right, -(LINE_TOP + LINE_STEP))
		row.time:SetJustifyH("RIGHT")
		row.name:SetPoint("TOPLEFT", 6, -LINE_TOP)
		row.name:SetPoint("RIGHT", row.state, "LEFT", -6, 0)
		row.name:SetJustifyH("LEFT")
		row.prices:SetWidth(0)
		row.prices:SetPoint("TOPLEFT", 6, -(LINE_TOP + LINE_STEP))
		row.prices:SetPoint("RIGHT", row.time, "LEFT", -6, 0)
		row.prices:SetJustifyH("LEFT")
		row.others:SetWidth(0)
		row.others:SetPoint("TOPLEFT", 6, -(LINE_TOP + 2 * LINE_STEP))
		row.others:SetPoint("RIGHT", right, 0)
		row.others:SetJustifyH("LEFT")
	end
end

local function createRow(row)
	row.stripe = row:CreateTexture(nil, "BACKGROUND")
	row.stripe:SetAllPoints()
	row.stripe:SetColorTexture(1, 1, 1, 0.035)
	row.picked = row:CreateTexture(nil, "BACKGROUND", nil, 1)
	row.picked:SetAllPoints()
	row.picked:SetColorTexture(1, 0.82, 0, 0.18)
	row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.highlight:SetAllPoints()
	row.highlight:SetColorTexture(1, 1, 1, 0.08)
	row.cancel = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	row.cancel:SetSize(CANCEL_WIDTH, 22)
	row.cancel:SetPoint("RIGHT", -4, 0)
	row.cancel:SetScript("OnClick", function() cancel(row.data) end)
	row.cancel:SetScript("OnEnter", cancelTooltip)
	row.cancel:SetScript("OnLeave", GameTooltip_Hide)
	row.state = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.time = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.name:SetWordWrap(false)
	row.prices = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.prices:SetWordWrap(false)
	row.others = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.others:SetWordWrap(false)
	layoutRow(row)
	row:SetScript("OnClick", rowClick)
	row:SetScript("OnEnter", rowTooltip)
	row:SetScript("OnLeave", GameTooltip_Hide)
end

local function drawRow(row, auction)
	if not row.name then createRow(row) end
	layoutRow(row)
	row.data = auction
	local state = stateOf(auction)
	local picked = isEmbedded and selectedKey ~= nil and rowKeyOf(auction) == selectedKey
	row.picked:SetShown(picked)
	row.stripe:SetShown(isEmbedded and auction._stripe == true and not picked)
	row.name:SetText(ns.Format.Sellable(auction.itemID, auction.link, auction.qty))
	row.state:SetText(STATE_TEXT[state])
	row.time:SetText(Color("muted", auction.sold and "" or timeText(auction.seconds)))
	local prices, others = "", ""
	if auction.price then
		prices = (isEmbedded and "" or "Yours ") .. exact(auction.price)
		local check = checks[auction.key]
		if not auction.sold and check and check.done and not check.failed then
			local ahead, more = aheadOf(auction, check)
			if state == "notFirst" then
				-- Nobody asks less, but others at your price are listed before yours.
				others = format(isEmbedded and "%s%s ahead (tied)" or "%s%s before yours at this price",
					BreakUpLargeNumbers(ahead), more and "+" or "")
			elseif isEmbedded then
				others = check.lowest and exact(check.lowest) or "No others"
				if ahead > 0 then
					others = others .. format(" · %s%s ahead", BreakUpLargeNumbers(ahead), more and "+" or "")
				end
			else
				others = check.lowest and ("Lowest other " .. exact(check.lowest)) or "No others"
				if ahead > 0 then
					others = others .. format("  ·  %s%s before yours", BreakUpLargeNumbers(ahead), more and "+" or "")
				end
			end
		end
	elseif auction.bid then
		prices = "Bid " .. exact(auction.bid)
	end
	row.prices:SetText(Color("muted", prices))
	row.others:SetText(Color("muted", others))
	row.cancel:SetShown(not auction.sold)
	row.cancel:SetEnabled(not cancelling[auction.id])
	row.cancel:SetText(cancelling[auction.id] and "..." or "Cancel")
	if GameTooltip:IsOwned(row) then rowTooltip(row) end
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

local function byStateThenName(a, b)
	local stateA, stateB = STATE_ORDER[stateOf(a)], STATE_ORDER[stateOf(b)]
	if stateA ~= stateB then return stateA < stateB end
	if a.name ~= b.name then return a.name < b.name end
	if (a.price or 0) ~= (b.price or 0) then return (a.price or 0) < (b.price or 0) end
	return a.id < b.id
end

local function selectedAuction()
	if not selectedKey then return nil end
	for _, auction in ipairs(auctions) do
		if rowKeyOf(auction) == selectedKey then return auction end
	end
end

local function ensureSelection()
	if not isEmbedded then return nil end
	local cur = selectedAuction()
	if cur and userPicked then return cur end
	userPicked = false
	for _, auction in ipairs(auctions) do
		if not auction.sold then
			selectedKey = rowKeyOf(auction)
			return auction
		end
	end
	if auctions[1] then
		selectedKey = rowKeyOf(auctions[1])
		return auctions[1]
	end
	selectedKey = nil
	return nil
end

local function drawLadderRow(row, data)
	if not row.price then
		row.stripe = row:CreateTexture(nil, "BACKGROUND")
		row.stripe:SetAllPoints()
		row.stripe:SetColorTexture(1, 1, 1, 0.035)
		row.mineBg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
		row.mineBg:SetAllPoints()
		row.mineBg:SetColorTexture(1, 0.82, 0, 0.15)
		row.hl = row:CreateTexture(nil, "HIGHLIGHT")
		row.hl:SetAllPoints()
		row.hl:SetColorTexture(1, 1, 1, 0.08)
		row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		row.price:SetPoint("LEFT", 8, 0)
		row.price:SetWidth(LADDER_PRICE_W)
		row.price:SetJustifyH("LEFT")
		row.price:SetWordWrap(false)
		row.qty = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		row.qty:SetPoint("LEFT", row.price, "RIGHT", 16, 0)
		row.qty:SetWidth(LADDER_QTY_W)
		row.qty:SetJustifyH("RIGHT")
		row.qty:SetWordWrap(false)
		row.owner = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		row.owner:SetPoint("LEFT", row.qty, "RIGHT", 28, 0)
		row.owner:SetWidth(LADDER_OWNER_W)
		row.owner:SetJustifyH("LEFT")
		row.owner:SetWordWrap(false)
		row.aheadText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		row.aheadText:SetPoint("LEFT", row.owner, "RIGHT", 16, 0)
		row.aheadText:SetPoint("RIGHT", -8, 0)
		row.aheadText:SetJustifyH("RIGHT")
		row.aheadText:SetWordWrap(false)
		row:SetScript("OnEnter", function(self)
			local d = self.data
			if not (d and d.price) then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(exact(d.price))
			GameTooltip:AddDoubleLine("Owner", d.mine and Color("heading", "Yours") or "Other", 0.8, 0.8, 0.8, 1, 1, 1)
			GameTooltip:AddDoubleLine("Quantity", BreakUpLargeNumbers(d.qty or 0), 0.8, 0.8, 0.8, 1, 1, 1)
			if d.ahead and d.ahead > 0 then
				GameTooltip:AddDoubleLine("Units ahead", BreakUpLargeNumbers(d.ahead), 0.8, 0.8, 0.8, 1, 1, 1)
			end
			if d.itemLevel and d.itemLevel > 0 then
				GameTooltip:AddDoubleLine("Item level", tostring(d.itemLevel), 0.8, 0.8, 0.8, 1, 1, 1)
			end
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", GameTooltip_Hide)
	end
	row.data = data
	row.mineBg:SetShown(data.mine == true)
	row.mineBg:SetColorTexture(1, 0.82, 0, data.exactMine and 0.24 or 0.14)
	row.stripe:SetShown(not data.mine and data.stripe == true)
	row.price:SetText(data.price and exact(data.price) or "")
	row.qty:SetText(BreakUpLargeNumbers(data.qty or 0))
	local tag = data.mine and Color("heading", "Yours") or Color("muted", "Other")
	if data.itemLevel and data.itemLevel > 0 then
		tag = tag .. Color("muted", " · ilvl " .. data.itemLevel)
	end
	row.owner:SetText(tag)
	row.aheadText:SetText(data.ahead and data.ahead > 0
		and Color("muted", BreakUpLargeNumbers(data.ahead) .. " ahead") or Color("muted", "-"))
end

-- Draws the right-hand postings ladder for the selected auction, split into
-- Yours vs Other at each price point in exact auction house order.
drawLadder = function()
	if not (ladder.wrap and isEmbedded) then return end
	local auction = ensureSelection()
	local rows = {}
	if not auction then
		ladder.title:SetText(Color("heading", "Postings"))
		ladder.sub:SetText(Color("muted", "Click an auction to inspect postings."))
		ladder.empty:SetText(Color("muted", "No auction selected."))
		ladder.box:SetDataProvider(CreateDataProvider(rows))
		ladder.empty:SetShown(true)
		return
	end
	ladder.title:SetText((ns.Format.Sellable(auction.itemID, auction.link, 1):gsub("^1x ", "")))
	local subParts = {}
	if auction.price then
		subParts[#subParts + 1] = format("%sx @ %s", BreakUpLargeNumbers(auction.qty or 1), exact(auction.price))
	elseif auction.bid then
		subParts[#subParts + 1] = format("%sx Bid %s", BreakUpLargeNumbers(auction.qty or 1), exact(auction.bid))
	end
	if auction.sold then
		subParts[#subParts + 1] = Color("heading", "Sold")
	elseif auction.seconds then
		subParts[#subParts + 1] = timeText(auction.seconds)
	end
	ladder.sub:SetText(Color("muted", table.concat(subParts, " · ")))

	local check = checks[auction.key]
	if auction.sold and not (check and check.done and check.rows) then
		ladder.empty:SetText(Color("muted", "This auction has sold."))
	elseif not check or not check.done then
		ladder.empty:SetText(Color("muted", "Checking postings..."))
	elseif check.failed then
		ladder.empty:SetText(Color("muted", "Auction house didn't answer."))
	elseif not check.rows or #check.rows == 0 then
		ladder.empty:SetText(Color("muted", "No postings found."))
	else
		local ahead = 0
		for index, item in ipairs(check.rows) do
			local exactMine = item.mine == true and ((item.auctionID and item.auctionID == auction.id)
				or (not item.auctionID and auction.price and item.price == auction.price))
			rows[#rows + 1] = {
				price = item.price,
				qty = item.qty or 1,
				mine = item.mine == true,
				exactMine = exactMine == true,
				itemLevel = item.itemLevel,
				ahead = ahead,
				stripe = index % 2 == 0,
			}
			ahead = ahead + (item.qty or 1)
		end
	end
	ladder.box:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	ladder.empty:SetShown(#rows == 0)
end

-- Draws the list, the postings ladder, the status line and the Cancel next undercut button.
draw = function()
	table.sort(auctions, byStateThenName)
	ensureSelection()
	for index, auction in ipairs(auctions) do auction._stripe = index % 2 == 0 end
	listBox:SetDataProvider(CreateDataProvider(auctions), ScrollBoxConstants.RetainScrollPosition)
	emptyText:SetShown(loaded and #auctions == 0)
	drawLadder()
	local undercut, checking, up, notFirst = 0, 0, 0, 0
	for _, auction in ipairs(auctions) do
		local state = stateOf(auction)
		if state == "undercut" then
			undercut = undercut + 1
		elseif state == "checking" then
			checking = checking + 1
		elseif state == "notFirst" then
			notFirst = notFirst + 1
		end
		if not auction.sold then up = up + 1 end
	end
	-- Stop scan sits at the end of the status line, which ends before it.
	local scanning = ns.PriceScan.State() ~= nil
	stopScanButton:SetShown(scanning)
	statusText:SetPoint("RIGHT", scanning and -(PAD + ns.PricesTab.STOP_WIDTH + ns.PricesTab.STOP_GAP) or -PAD, 0)
	local text
	if note then
		text = Color("warning", note)
	elseif not loaded then
		text = Color("muted", "Reading your auctions...")
	elseif scanning then
		-- The game takes no cancel until Craftonomics' price scan is done.
		text = Color("warning", "Scan is in progress. Cancel works when it's done.")
	elseif #auctions == 0 then
		text = ""
	else
		text = format("%d up", up)
		if checking > 0 then text = text .. format("  ·  checking %d", checking) end
		text = text .. format("  ·  %d undercut", undercut)
		if notFirst > 0 then text = text .. format("  ·  %d not first", notFirst) end
	end
	statusText:SetText(text)
	nextButton:SetText(undercut > 0 and format("Cancel next undercut (%d)", undercut) or "Cancel next undercut")
	nextButton:SetEnabled(nextUndercut() ~= nil)
end

-- An item's listings came back (nil when the auction house didn't answer): the
-- lowest price that isn't yours or another of your characters'.
local function onChecked(key, check, results)
	if checks[key] ~= check then return end -- asked again since
	check.done = true
	if not results then
		check.failed = true
	else
		check.rows = results.rows
		for _, row in ipairs(results.rows) do
			if not row.mine then
				check.lowest = row.price
				break
			end
		end
	end
	if panel:IsVisible() then draw() end
end

-- Reads your auctions from the game, and asks what others list each item for
-- (once for each item, until Check again).
local function rebuild()
	loaded = true
	auctions = {}
	for _, info in ipairs(Search.ReadOwned()) do
		local itemKey = info.itemKey
		local auction = { id = info.auctionID, itemKey = itemKey, itemID = itemKey.itemID, link = info.itemLink,
			qty = info.quantity or 1, price = info.buyoutAmount, bid = info.bidAmount,
			sold = info.status == Enum.AuctionStatus.Sold, seconds = info.timeLeftSeconds,
			key = keyText(itemKey), name = C_Item.GetItemNameByID(itemKey.itemID) or "" }
		-- One the game said is down can still be on its list for a moment: left out.
		if not gone[auction.id] then
			auctions[#auctions + 1] = auction
			if not auction.sold and auction.price and not checks[auction.key] then
				local key, check = auction.key, {}
				checks[key] = check
				-- Your own auctions apart from the rest, as the game's Auctions tab asks.
			Search.Request(OWNER, itemKey, false, function(results) onChecked(key, check, results) end, nil, true)
			end
		end
	end
	draw()
end

-- Asks the auction house for your auctions again.
ask = function()
	Search.Owned(OWNER, function()
		if panel:IsVisible() then rebuild() end
	end)
end

local function refresh()
	local open = Search.IsOpen()
	body:SetShown(open)
	away:SetShown(not open)
	if open then
		note = nil
		ask()
		draw()
	end
end

local function applyLayout(width, embedded)
	isEmbedded = embedded == true
	away:SetWidth(math.max(240, (width or 468) - 80))
	listInset:ClearAllPoints()
	if isEmbedded then
		listInset:SetPoint("TOPLEFT", EDGE, -32)
		listInset:SetPoint("BOTTOMRIGHT", -EDGE, BOTTOM + LADDER_H + SPLIT_GAP)
		if headerBar then headerBar:Show() end
		if ladder.wrap then ladder.wrap:Show() end
	else
		listInset:SetPoint("TOPLEFT", EDGE, -TOP)
		listInset:SetPoint("BOTTOMRIGHT", -EDGE, BOTTOM)
		if headerBar then headerBar:Hide() end
		if ladder.wrap then ladder.wrap:Hide() end
	end
	if listView then listView:SetElementExtent(isEmbedded and EMBEDDED_ROW_HEIGHT or ROW_HEIGHT) end
end

-- Makes the tab's frame inside the window, or re-parents it between the docked
-- side window and the embedded auction house tab.
function Auctions.Attach(parent, width, _, embedded)
	if not panel then
		panel = CreateFrame("Frame", nil, parent)
		panel:SetAllPoints()
		panel:Hide()
		away = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		away:SetPoint("CENTER")
		away:SetWidth((width or 468) - 80)
		away:SetText(AWAY_TEXT)
		body = CreateFrame("Frame", nil, panel)
		body:SetAllPoints()

		listInset = CreateFrame("Frame", nil, body, "InsetFrameTemplate")
		ns.StyleInset(listInset)
		listInset:SetPoint("TOPLEFT", EDGE, -TOP)
		listInset:SetPoint("BOTTOMRIGHT", -EDGE, BOTTOM)

		headerBar = CreateFrame("Frame", nil, body)
		headerBar:SetPoint("BOTTOMLEFT", listInset, "TOPLEFT", INSET_PAD, 2)
		headerBar:SetPoint("BOTTOMRIGHT", listInset, "TOPRIGHT", -SCROLLBAR_ROOM, 2)
		headerBar:SetHeight(18)
		local right = -(4 + CANCEL_WIDTH + 8)
		local function col(text, anchorTo, anchorPoint, x, w, justify)
			local fs = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			fs:SetPoint(anchorPoint, anchorTo, anchorPoint == "LEFT" and "LEFT" or "LEFT", x, 0)
			if w then fs:SetWidth(w) end
			fs:SetJustifyH(justify or "RIGHT")
			fs:SetText(text)
			return fs
		end
		local hState = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		hState:SetPoint("RIGHT", headerBar, "RIGHT", right, 0)
		hState:SetWidth(COL_STATE_W)
		hState:SetJustifyH("RIGHT")
		hState:SetText("Status")
		local hTime = col("Time", hState, "RIGHT", -COL_GAP, COL_TIME_W, "RIGHT")
		local hOthers = col("Competition", hTime, "RIGHT", -COL_GAP, COL_OTHERS_W, "RIGHT")
		local hPrice = col("Your price", hOthers, "RIGHT", -COL_GAP, COL_PRICE_W, "RIGHT")
		local hName = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		hName:SetPoint("LEFT", headerBar, "LEFT", 6, 0)
		hName:SetPoint("RIGHT", hPrice, "LEFT", -COL_GAP, 0)
		hName:SetJustifyH("LEFT")
		hName:SetText("Item")
		headerBar:Hide()

		-- Bottom postings ladder pane (embedded mode): full-width table showing
		-- every posting at each price point in exact order, split into Yours vs Other.
		local lWrap = CreateFrame("Frame", nil, body)
		lWrap:SetPoint("BOTTOMLEFT", EDGE, BOTTOM)
		lWrap:SetPoint("BOTTOMRIGHT", -EDGE, BOTTOM)
		lWrap:SetHeight(LADDER_H)
		lWrap:Hide()
		local lSub = lWrap:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		lSub:SetPoint("TOPRIGHT", -6, -2)
		lSub:SetJustifyH("RIGHT")
		lSub:SetWordWrap(false)
		local lTitle = lWrap:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		lTitle:SetPoint("TOPLEFT", 6, -2)
		lTitle:SetPoint("RIGHT", lSub, "LEFT", -12, 0)
		lTitle:SetJustifyH("LEFT")
		lTitle:SetWordWrap(false)
		lTitle:SetText(Color("heading", "Postings"))
		local lHdr = CreateFrame("Frame", nil, lWrap)
		lHdr:SetPoint("TOPLEFT", INSET_PAD, -22)
		lHdr:SetPoint("TOPRIGHT", -SCROLLBAR_ROOM, -22)
		lHdr:SetHeight(16)
		local lhPrice = lHdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		lhPrice:SetPoint("LEFT", 8, 0)
		lhPrice:SetWidth(LADDER_PRICE_W)
		lhPrice:SetJustifyH("LEFT")
		lhPrice:SetText("Unit Price")
		local lhQty = lHdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		lhQty:SetPoint("LEFT", lhPrice, "RIGHT", 16, 0)
		lhQty:SetWidth(LADDER_QTY_W)
		lhQty:SetJustifyH("RIGHT")
		lhQty:SetText("Qty")
		local lhOwner = lHdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		lhOwner:SetPoint("LEFT", lhQty, "RIGHT", 28, 0)
		lhOwner:SetWidth(LADDER_OWNER_W)
		lhOwner:SetJustifyH("LEFT")
		lhOwner:SetText("Owner")
		local lhAhead = lHdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		lhAhead:SetPoint("LEFT", lhOwner, "RIGHT", 16, 0)
		lhAhead:SetPoint("RIGHT", -8, 0)
		lhAhead:SetJustifyH("RIGHT")
		lhAhead:SetText("Units ahead")
		local lInset = CreateFrame("Frame", nil, lWrap, "InsetFrameTemplate")
		ns.StyleInset(lInset)
		lInset:SetPoint("TOPLEFT", 0, -40)
		lInset:SetPoint("BOTTOMRIGHT", 0, 0)
		local lBox = CreateFrame("Frame", nil, lWrap, "WowScrollBoxList")
		lBox:SetPoint("TOPLEFT", lInset, "TOPLEFT", INSET_PAD, -INSET_PAD)
		lBox:SetPoint("BOTTOMRIGHT", lInset, "BOTTOMRIGHT", -SCROLLBAR_ROOM, INSET_PAD)
		local lScroll = CreateFrame("EventFrame", nil, lWrap, "MinimalScrollBar")
		lScroll:SetPoint("TOPLEFT", lBox, "TOPRIGHT", 6, 0)
		lScroll:SetPoint("BOTTOMLEFT", lBox, "BOTTOMRIGHT", 6, 0)
		local lView = CreateScrollBoxListLinearView()
		lView:SetElementExtent(LADDER_ROW_HEIGHT)
		lView:SetElementInitializer("Button", drawLadderRow)
		ScrollUtil.InitScrollBoxListWithScrollBar(lBox, lScroll, lView)
		local lEmpty = lWrap:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		lEmpty:SetPoint("CENTER", lInset, "CENTER")
		lEmpty:SetText(Color("muted", "Click an auction to inspect postings."))
		ladder.wrap, ladder.title, ladder.sub, ladder.box, ladder.empty = lWrap, lTitle, lSub, lBox, lEmpty

		listBox = CreateFrame("Frame", nil, body, "WowScrollBoxList")
		listBox:SetPoint("TOPLEFT", listInset, "TOPLEFT", INSET_PAD, -INSET_PAD)
		listBox:SetPoint("BOTTOMRIGHT", listInset, "BOTTOMRIGHT", -SCROLLBAR_ROOM, INSET_PAD)
		local scrollBar = CreateFrame("EventFrame", nil, body, "MinimalScrollBar")
		scrollBar:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 6, 0)
		scrollBar:SetPoint("BOTTOMLEFT", listBox, "BOTTOMRIGHT", 6, 0)
		listView = CreateScrollBoxListLinearView()
		listView:SetElementExtent(ROW_HEIGHT)
		listView:SetElementInitializer("Button", drawRow)
		ScrollUtil.InitScrollBoxListWithScrollBar(listBox, scrollBar, listView)
		emptyText = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		emptyText:SetPoint("CENTER", listInset, "CENTER")
		emptyText:SetText(EMPTY_TEXT)

		statusText = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		statusText:SetPoint("BOTTOMLEFT", PAD, 40)
		statusText:SetPoint("RIGHT", -PAD, 0)
		statusText:SetJustifyH("LEFT")
		statusText:SetWordWrap(false)
		-- At the end of that line while a price scan runs.
		stopScanButton = ns.PricesTab.StopButton(body)
		stopScanButton:SetPoint("RIGHT", body, "BOTTOMRIGHT", -PAD, 46)

		local again = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
		again:SetText("Check again")
		again:SetSize(110, 24)
		again:SetPoint("BOTTOMRIGHT", -PAD, 10)
		again:SetScript("OnClick", function()
			Search.Drop(OWNER)
			checks, note = {}, nil
			ask()
			draw()
		end)
		nextButton = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
		nextButton:SetHeight(24)
		nextButton:SetPoint("BOTTOMLEFT", PAD, 10)
		nextButton:SetPoint("RIGHT", again, "LEFT", -8, 0)
		nextButton:SetScript("OnClick", function()
			local auction = nextUndercut()
			if auction then cancel(auction) end
		end)
		nextButton:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine("Cancel next undercut", 1, 1, 1)
			GameTooltip:AddLine("Cancels one undercut auction for each click. They come back in the mail, and you " ..
				"don't get their deposits back.", nil, nil, nil, true)
			GameTooltip:Show()
		end)
		nextButton:SetScript("OnLeave", GameTooltip_Hide)

		panel:SetScript("OnShow", refresh)
		panel:SetScript("OnHide", function() GameTooltip:Hide() end)
	else
		panel:SetParent(parent)
		panel:ClearAllPoints()
		panel:SetAllPoints()
	end
	applyLayout(width, embedded)
	if panel:IsVisible() then draw() end
	return panel
end

function Auctions.Create(parent, width, height)
	return Auctions.Attach(parent, width, height, false)
end

-- Testing: what the game says about your first auctions, to check the prices
-- this tab compares.
function Auctions.Explain()
	local say = ns.Shopping.Say
	if not Search.IsOpen() then return say("Testing: open the auction house first.") end
	local list = Search.ReadOwned()
	say(format("Testing: the game lists %d auctions of yours. Last problem: %s.", #list, tostring(Search.lastProblem)))
	for index = 1, math.min(#list, 5) do
		local info = list[index]
		local check = checks[keyText(info.itemKey)]
		say(format("  #%d item %d x%s: buyout %s, bid %s, status %s, lowest other %s", info.auctionID, info.itemKey.itemID,
			tostring(info.quantity), tostring(info.buyoutAmount), tostring(info.bidAmount), tostring(info.status),
			tostring(check and check.lowest)))
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("OWNED_AUCTIONS_UPDATED")
events:RegisterEvent("AUCTION_CANCELED")
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
events:SetScript("OnEvent", function(_, event, auctionID)
	if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
		-- The game refused something. While a cancel's own call runs, that's the cancel.
		if calling then refused = true end
		return
	end
	if event == "AUCTION_HOUSE_CLOSED" then
		-- What was read and asked is as old as this visit to the auction house.
		auctions, checks, cancelling, gone, loaded, selectedKey, userPicked = {}, {}, {}, {}, false, nil, false
		if cancelPopupShown then
			cancelPopupShown = false
			StaticPopup_Hide("CRAFTONOMICS_CANCEL_AUCTION")
		end
	end
	if not panel then return end
	if event == "AUCTION_CANCELED" then
		-- AUCTION_CANCELED also fires on partial/full commodity buyouts; only hide
		-- the row immediately when we initiated a cancel, otherwise refresh from AH.
		if auctionID and cancelling[auctionID] then
			cancelling[auctionID] = nil
			gone[auctionID] = true
			for index, auction in ipairs(auctions) do
				if auction.id == auctionID then
					checks[auction.key] = nil
					table.remove(auctions, index)
					break
				end
			end
		end
		if panel:IsVisible() then
			draw()
			if Search.IsOpen() then ask() end
		end
	elseif not panel:IsVisible() then
		return
	elseif event == "OWNED_AUCTIONS_UPDATED" then
		if Search.IsOpen() then rebuild() end
	else
		-- A moment later, once the auction house is known to be open or closed.
		C_Timer.After(0, function()
			if panel:IsVisible() then refresh() end
		end)
	end
end)

-- The scan notice comes and goes with the scan.
local scanWas = false
ns.PriceScan.Watch(function()
	local scanning = ns.PriceScan.State() ~= nil
	if scanning == scanWas then return end
	scanWas = scanning
	if panel and panel:IsVisible() then draw() end
end)
