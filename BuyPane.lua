-- Craftonomics: inline Buy pane inside the embedded Shopping tab (AHTabs.lua).
-- Lets you inspect live listings and buy commodities or single-item auctions
-- right beside your shopping lists without leaving the Shopping tab or
-- touching Blizzard's CommoditiesBuyFrame / ItemBuyFrame.
local _, ns = ...

local BuyPane = {}
ns.BuyPane = BuyPane

local format = string.format
local Color = ns.Color
local Search = ns.AuctionSearch

local BUY_OWNER = "ahtab_buy"
local HEADER_HEIGHT = 38
local COL_HEADER_HEIGHT = 22
local COMM_ROW_HEIGHT = 24
local ITEM_ROW_HEIGHT = 26
local CONTROLS_WIDTH = 212
local ITEM_BAR_HEIGHT = 46
local SCROLLBAR_ROOM = 20
local INSET_PAD = 4

local root, callbacks
local ui = {}
local state = {
	open = false,
	itemID = nil,
	itemKey = nil,
	isCommodity = nil,
	rows = {},
	maxQty = 0,
	selectedQty = 1,
	needQty = 0,
	initialNeed = 0,
	boughtThisVisit = 0,
	hadNeed = false,
	isPermanent = false,
	carryStatus = nil,
	waitingQuote = false,
	confirmPending = false,
	purchasing = false,
	quotedQty = 0,
	quotedUnit = 0,
	quotedTotal = 0,
	selectedAuction = nil,
	itemConfirming = false,
	gen = 0,
	purchaseGen = 0,
	updatingBox = false,
}

local exact = (ns.Format and ns.Format.ExactMoney) or function(copper)
	return GetMoneyString(copper or 0, true)
end

local function itemDisplayName(itemID, itemKey)
	local info = itemKey and C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(itemKey)
	local name = info and info.itemName
	if not name or name == "" then
		name = (ns.Format and ns.Format.ItemName and ns.Format.ItemName(itemID))
			or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID))
			or format("Item #%d", itemID or 0)
	end
	if info and info.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[info.quality] then
		return ITEM_QUALITY_COLORS[info.quality].hex .. name .. "|r"
	end
	return ns.Format and ns.Format.RarityColored and ns.Format.RarityColored(itemID, name) or name
end

local function itemDisplayIcon(itemID, itemKey)
	local info = itemKey and C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(itemKey)
	if info and info.iconFileID then return info.iconFileID end
	if C_Item and C_Item.GetItemIconByID and itemID then
		local icon = C_Item.GetItemIconByID(itemID)
		if icon then return icon end
	end
	return ns.SCROLL_ICON
end

local function cancelQuote()
	if (state.waitingQuote or state.confirmPending) and C_AuctionHouse and C_AuctionHouse.CancelCommoditiesPurchase then
		pcall(C_AuctionHouse.CancelCommoditiesPurchase)
	end
	state.waitingQuote = false
	state.confirmPending = false
	state.quotedQty = 0
	state.quotedUnit = 0
	state.quotedTotal = 0
	if ui.confirmBox then ui.confirmBox:Hide() end
end

local function setStatus(text)
	if ui.commStatus then ui.commStatus:SetText(text or "") end
	if ui.itemStatus then ui.itemStatus:SetText(text or "") end
end

local function computeCommodityPrices(qty)
	if not (qty and qty > 0 and state.rows and state.rows[1]) then
		return 0, 0, 0
	end
	local total, left = 0, qty
	local minUnit = state.rows[1].price or 0
	local maxUnit = minUnit
	for _, row in ipairs(state.rows) do
		if left <= 0 then break end
		local take = math.min(left, row.qty or 0)
		if take > 0 then
			total = total + take * (row.price or 0)
			maxUnit = row.price or maxUnit
			left = left - take
		end
	end
	local bought = qty - left
	if bought <= 0 then return 0, 0, 0 end
	local unit
	if ns.QUALITY_CRAFTING then
		unit = math.ceil(math.ceil(total / bought / 100) * 100)
	else
		unit = math.ceil(total / bought)
	end
	local spread = minUnit > 0 and ((maxUnit - minUnit) * 100 / minUnit) or 0
	return unit, total, spread
end

local function updateNeedBadge()
	if not ui.needText then return end
	local need
	if state.isPermanent then
		need = math.max(0, (state.initialNeed or 1) - (state.boughtThisVisit or 0))
	else
		need = (callbacks and callbacks.getNeed and state.itemID) and (callbacks.getNeed(state.itemID) or 0) or 0
	end
	state.needQty = need
	if need > 0 then
		state.hadNeed = true
		ui.needText:SetText(Color("heading", "Need: x" .. BreakUpLargeNumbers(need)))
	elseif state.hadNeed then
		ui.needText:SetText(Color("profit", "Done"))
	elseif callbacks and callbacks.getBadge and state.itemID then
		ui.needText:SetText(callbacks.getBadge(state.itemID, state.itemKey) or "")
	else
		ui.needText:SetText("")
	end
	if ui.needFillBtn then
		ui.needFillBtn:SetShown(need > 0 and state.isCommodity == true and state.selectedQty ~= need)
	end
end

local function updateCommodityView()
	if not ui.commBody then return end
	updateNeedBadge()
	local qty = state.selectedQty or 0
	if ui.qtyBox and not state.updatingBox then
		state.updatingBox = true
		local curText = ui.qtyBox:GetText()
		if curText ~= "" or qty ~= 0 then
			ui.qtyBox:SetText(qty > 0 and tostring(qty) or "")
		end
		state.updatingBox = false
	end

	local rows = state.rows or {}
	local running = 0
	local displayRows = {}
	for idx, row in ipairs(rows) do
		local selected = qty > 0 and running < qty
		running = running + (row.qty or 0)
		displayRows[idx] = {
			price = row.price,
			qty = row.qty,
			mine = row.mine,
			selected = selected,
			cumQty = running,
			stripe = idx % 2 == 0,
		}
	end
	if ui.commList then
		ui.commList:SetDataProvider(CreateDataProvider(displayRows), ScrollBoxConstants.RetainScrollPosition)
	end
	if ui.commEmpty then
		ui.commEmpty:SetShown(#displayRows == 0 and not state.loading)
	end

	local unit, total = computeCommodityPrices(qty)
	local money = GetMoney and GetMoney() or 0
	local canAfford = total <= money
	if #rows > 0 and qty > 0 then
		ui.unitValue:SetText(exact(unit))
		ui.totalValue:SetText(canAfford and exact(total) or Color("loss", exact(total)))
	else
		ui.unitValue:SetText(Color("muted", "-"))
		ui.totalValue:SetText(Color("muted", "-"))
	end
	ui.availValue:SetText(BreakUpLargeNumbers(state.maxQty or 0))

	local busy = state.waitingQuote or state.confirmPending or state.purchasing or state.loading
	local canBuy = (not busy) and #rows > 0 and qty > 0 and qty <= (state.maxQty or 0) and canAfford
	if ui.buyBtn then ui.buyBtn:SetEnabled(canBuy) end
	if not busy and #rows > 0 and qty > 0 and not canAfford then
		setStatus(Color("loss", "Not enough gold."))
	end
end

local function updateItemBar()
	if not ui.itemBody then return end
	local sel = state.selectedAuction
	local money = GetMoney and GetMoney() or 0
	if not sel then
		state.itemConfirming = false
		ui.itemBarText:SetText(Color("muted", "Select a listing above to buy"))
		ui.itemBuyBtn:Show()
		ui.itemBuyBtn:SetEnabled(false)
		ui.itemConfirmBtn:Hide()
		ui.itemCancelBtn:Hide()
		return
	end
	if sel.mine then
		state.itemConfirming = false
		ui.itemBarText:SetText(Color("muted", "Your own auction  ·  ") .. exact(sel.price))
		ui.itemBuyBtn:Show()
		ui.itemBuyBtn:SetEnabled(false)
		ui.itemConfirmBtn:Hide()
		ui.itemCancelBtn:Hide()
		return
	end
	local canAfford = (sel.price or 0) <= money
	if state.itemConfirming then
		ui.itemBarText:SetText(Color("heading", "Confirm buyout: ") .. exact(sel.price))
		ui.itemBuyBtn:Hide()
		ui.itemConfirmBtn:Show()
		ui.itemConfirmBtn:SetEnabled(canAfford and not state.purchasing)
		ui.itemCancelBtn:Show()
	else
		local priceText = canAfford and exact(sel.price) or Color("loss", exact(sel.price))
		ui.itemBarText:SetText("Buyout: " .. priceText .. (canAfford and "" or ("  " .. Color("loss", "(Not enough gold)"))))
		ui.itemBuyBtn:Show()
		ui.itemBuyBtn:SetEnabled(canAfford and not state.purchasing)
		ui.itemConfirmBtn:Hide()
		ui.itemCancelBtn:Hide()
	end
end

local function updateItemView()
	if not ui.itemBody then return end
	updateNeedBadge()
	local rows = state.rows or {}
	local selID = state.selectedAuction and state.selectedAuction.auctionID
	local stillFound = nil
	local displayRows = {}
	for idx, row in ipairs(rows) do
		if selID and row.auctionID == selID then stillFound = row end
		displayRows[idx] = {
			price = row.price,
			bid = row.bid,
			qty = row.qty or 1,
			itemLevel = row.itemLevel,
			itemLink = row.itemLink,
			auctionID = row.auctionID,
			mine = row.mine,
			selected = selID ~= nil and row.auctionID == selID,
			stripe = idx % 2 == 0,
		}
	end
	state.selectedAuction = stillFound
	if not stillFound then state.itemConfirming = false end
	if ui.itemList then
		ui.itemList:SetDataProvider(CreateDataProvider(displayRows), ScrollBoxConstants.RetainScrollPosition)
	end
	if ui.itemEmpty then
		ui.itemEmpty:SetShown(#displayRows == 0 and not state.loading)
	end
	updateItemBar()
end

local function switchMode(isCommodity)
	state.isCommodity = isCommodity == true
	if ui.commBody then ui.commBody:SetShown(state.isCommodity) end
	if ui.itemBody then ui.itemBody:SetShown(not state.isCommodity) end
	if state.isCommodity then
		updateCommodityView()
	else
		updateItemView()
	end
end

local function fetchListings(invalidate, keepStatus)
	if not (state.open and state.itemID and Search and Search.IsOpen and Search.IsOpen()) then return end
	cancelQuote()
	state.purchasing = false
	state.itemConfirming = false
	state.loading = true
	state.gen = (state.gen or 0) + 1
	local gen = state.gen
	local key = state.itemKey or C_AuctionHouse.MakeItemKey(state.itemID)
	state.itemKey = key
	local info = C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(key)
	local commodity = info and info.isCommodity
	if commodity ~= nil then switchMode(commodity) end
	if invalidate and Search.Invalidate then Search.Invalidate(key, commodity) end
	if not keepStatus then setStatus(Color("simulated", "Loading live listings...")) end
	if state.isCommodity then updateCommodityView() else updateItemView() end

	Search.Drop(BUY_OWNER)
	Search.Request(BUY_OWNER, key, false, function(results)
		if not state.open or state.gen ~= gen then return end
		state.loading = false
		if not results then
			state.rows = {}
			state.maxQty = 0
			setStatus(Color("muted", "Couldn't load listings — click Refresh to try again."))
			if state.isCommodity then updateCommodityView() else updateItemView() end
			return
		end
		state.rows = results.rows or {}
		local totalQty = 0
		for _, row in ipairs(state.rows) do
			totalQty = totalQty + (row.qty or 0)
		end
		state.maxQty = totalQty
		if results.commodity then
			if totalQty > 0 then
				if (state.selectedQty or 0) <= 0 then state.selectedQty = 1 end
				if state.selectedQty > totalQty then state.selectedQty = totalQty end
			end
		end
		if #state.rows == 0 then
			if keepStatus and state.carryStatus then
				setStatus(state.carryStatus .. Color("muted", " · No auctions listed."))
			else
				setStatus(Color("muted", "No auctions listed right now."))
			end
		elseif not keepStatus then
			setStatus("")
		end
		if ui.itemName then ui.itemName:SetText(itemDisplayName(state.itemID, state.itemKey)) end
		if ui.itemIcon then ui.itemIcon:SetTexture(itemDisplayIcon(state.itemID, state.itemKey)) end
		switchMode(results.commodity == true)
		if callbacks and callbacks.onListings then
			callbacks.onListings(state.itemID, state.itemKey, state.rows, results.commodity == true)
		end
	end, commodity)
end

local function schedulePurchaseTimeout()
	state.purchaseGen = (state.purchaseGen or 0) + 1
	local pGen = state.purchaseGen
	if not (C_Timer and C_Timer.After) then return end
	C_Timer.After(6, function()
		if state.open and state.purchaseGen == pGen and (state.purchasing or state.waitingQuote) then
			cancelQuote()
			state.purchasing = false
			state.itemConfirming = false
			state.selectedAuction = nil
			setStatus(Color("loss", "Auction house didn't respond — listings refreshed."))
			fetchListings(true, true)
		end
	end)
end

local function isAuctionUIError(msg)
	if type(msg) ~= "string" or msg == "" then return false end
	if msg == _G.ERR_ITEM_NOT_FOUND
		or msg == _G.ERR_AUCTION_BID_OWN
		or msg == _G.ERR_AUCTION_HIGHER_BID
		or msg == _G.ERR_AUCTION_DATABASE_ERROR
		or msg == _G.ERR_NOT_ENOUGH_MONEY
		or msg == _G.ERR_AUCTION_USED_CHARGES
		or msg == _G.ERR_AUCTION_REPAIR_ITEM then
		return true
	end
	local lower = msg:lower()
	return lower:find("not found", 1, true) ~= nil
		or lower:find("auction", 1, true) ~= nil
		or lower:find("buyout", 1, true) ~= nil
		or lower:find("enough money", 1, true) ~= nil
end

local function failPurchase(message, refresh)
	cancelQuote()
	state.purchaseGen = (state.purchaseGen or 0) + 1
	state.purchasing = false
	state.itemConfirming = false
	state.selectedAuction = nil
	setStatus(Color("loss", message or "Purchase failed — listings refreshed."))
	if refresh ~= false then
		fetchListings(true, true)
	elseif state.isCommodity then
		updateCommodityView()
	else
		updateItemView()
	end
end

local function showCommodityConfirm(newUnit, newTotal)
	state.waitingQuote = false
	state.confirmPending = true
	state.quotedQty = state.selectedQty
	state.quotedUnit = newUnit or 0
	state.quotedTotal = newTotal or 0
	local expectedUnit, _, spread = computeCommodityPrices(state.quotedQty)
	local prefix = ""
	if expectedUnit > 0 and state.quotedUnit > expectedUnit then
		prefix = Color("loss", "Price increased!\n")
	elseif spread >= 50 then
		prefix = Color("warning", "Wide price range!\n")
	end
	if ui.confirmText then
		ui.confirmText:SetText(format("%sBuy %s for %s\n%s",
			prefix,
			Color("heading", BreakUpLargeNumbers(state.quotedQty) .. "x"),
			exact(state.quotedTotal),
			Color("muted", "(" .. exact(state.quotedUnit) .. " each)")))
	end
	if ui.confirmBtn then ui.confirmBtn:SetEnabled(true) end
	if ui.confirmBox then ui.confirmBox:Show() end
	setStatus("")
	updateCommodityView()
end

local function buildUI(parent, anchorInset)
	if root then return end
	root = CreateFrame("Frame", nil, parent)
	root:SetPoint("TOPLEFT", anchorInset, "TOPLEFT", INSET_PAD, -INSET_PAD)
	root:SetPoint("BOTTOMRIGHT", anchorInset, "BOTTOMRIGHT", -INSET_PAD, INSET_PAD)
	root:Hide()

	-- Top header bar: Back | Icon + Item Name | Need | Refresh
	local header = CreateFrame("Frame", nil, root)
	header:SetPoint("TOPLEFT", 0, 0)
	header:SetPoint("TOPRIGHT", 0, 0)
	header:SetHeight(HEADER_HEIGHT)
	local hBg = header:CreateTexture(nil, "BACKGROUND")
	hBg:SetAllPoints()
	hBg:SetColorTexture(0, 0, 0, 0.40)
	local hRule = header:CreateTexture(nil, "ARTWORK")
	hRule:SetPoint("BOTTOMLEFT", 0, 0)
	hRule:SetPoint("BOTTOMRIGHT", 0, 0)
	hRule:SetHeight(1)
	hRule:SetColorTexture(0.66, 0.55, 0.32, 0.55)

	local backBtn = CreateFrame("Button", nil, header, "UIPanelButtonTemplate")
	backBtn:SetText("Back")
	backBtn:SetSize(60, 22)
	backBtn:SetPoint("LEFT", 6, 0)
	backBtn:SetScript("OnClick", function() BuyPane.Close() end)
	ui.backBtn = backBtn

	local refreshBtn = CreateFrame("Button", nil, header, "UIPanelButtonTemplate")
	refreshBtn:SetText("Refresh")
	refreshBtn:SetSize(66, 22)
	refreshBtn:SetPoint("RIGHT", -6, 0)
	refreshBtn:SetScript("OnClick", function() fetchListings(true) end)
	ui.refreshBtn = refreshBtn

	local needText = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	needText:SetPoint("RIGHT", refreshBtn, "LEFT", -8, 0)
	needText:SetJustifyH("RIGHT")
	ui.needText = needText

	local itemBtn = CreateFrame("Button", nil, header)
	itemBtn:SetPoint("LEFT", backBtn, "RIGHT", 8, 0)
	itemBtn:SetPoint("RIGHT", needText, "LEFT", -8, 0)
	itemBtn:SetHeight(28)
	local itemIcon = itemBtn:CreateTexture(nil, "ARTWORK")
	itemIcon:SetSize(24, 24)
	itemIcon:SetPoint("LEFT", 0, 0)
	itemIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	local itemName = itemBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	itemName:SetPoint("LEFT", itemIcon, "RIGHT", 6, 0)
	itemName:SetPoint("RIGHT", 0, 0)
	itemName:SetJustifyH("LEFT")
	itemName:SetWordWrap(false)
	itemBtn:SetScript("OnEnter", function(self)
		if not state.itemID then return end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
		GameTooltip:SetItemByID(state.itemID)
		local tmogLine = ns.Transmog and ns.Transmog.Status and ns.Transmog.TooltipLine
			and ns.Transmog.TooltipLine(ns.Transmog.Status(state.itemID, state.itemKey))
		if tmogLine then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(tmogLine)
		end
		if ns.Transmog and ns.Transmog.IsDressable and ns.Transmog.IsDressable(state.itemID, state.itemKey) then
			GameTooltip:AddLine(Color("simulated", "Ctrl-click: preview on character"))
		end
		GameTooltip:Show()
	end)
	itemBtn:SetScript("OnLeave", GameTooltip_Hide)
	itemBtn:SetScript("OnClick", function()
		if state.itemID and IsModifiedClick() then
			local _, link = C_Item.GetItemInfo(state.itemID)
			if ns.UI and ns.UI.HandleModifiedItemClick then
				ns.UI.HandleModifiedItemClick(link or ("item:" .. state.itemID), state.itemKey)
			end
		end
	end)
	ui.itemIcon, ui.itemName = itemIcon, itemName

	-----------------------------------------------------------------------
	-- Commodity buy body (left controls + right price-tier table)
	-----------------------------------------------------------------------
	local commBody = CreateFrame("Frame", nil, root)
	commBody:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
	commBody:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", 0, 0)
	ui.commBody = commBody

	local controls = CreateFrame("Frame", nil, commBody)
	controls:SetPoint("TOPLEFT", 6, -4)
	controls:SetPoint("BOTTOMLEFT", 6, 4)
	controls:SetWidth(CONTROLS_WIDTH)

	local qtyLabel = controls:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	qtyLabel:SetPoint("TOPLEFT", 2, -2)
	qtyLabel:SetText("Quantity")

	local qtyBox = CreateFrame("EditBox", nil, controls, "InputBoxTemplate")
	qtyBox:SetSize(84, 22)
	qtyBox:SetPoint("TOPLEFT", qtyLabel, "BOTTOMLEFT", 4, -6)
	qtyBox:SetAutoFocus(false)
	qtyBox:SetNumeric(true)
	qtyBox:SetMaxLetters(6)
	qtyBox:SetFontObject("GameFontHighlight")
	qtyBox:SetScript("OnTextChanged", function(self)
		if state.updatingBox then return end
		if state.waitingQuote or state.confirmPending then cancelQuote() end
		local txt = self:GetText()
		local val = tonumber(txt) or 0
		if state.maxQty and state.maxQty > 0 and val > state.maxQty then
			val = state.maxQty
			state.updatingBox = true
			self:SetText(tostring(val))
			state.updatingBox = false
		end
		state.selectedQty = val
		updateCommodityView()
	end)
	qtyBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	qtyBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	ui.qtyBox = qtyBox

	local needFillBtn = CreateFrame("Button", nil, controls, "UIPanelButtonTemplate")
	needFillBtn:SetText("Need")
	needFillBtn:SetSize(56, 22)
	needFillBtn:SetPoint("LEFT", qtyBox, "RIGHT", 6, 0)
	needFillBtn:SetScript("OnClick", function()
		if state.waitingQuote or state.confirmPending then cancelQuote() end
		local want = state.needQty or 1
		if state.maxQty and state.maxQty > 0 then want = math.min(want, state.maxQty) end
		state.selectedQty = math.max(want, 1)
		updateCommodityView()
	end)
	needFillBtn:Hide()
	ui.needFillBtn = needFillBtn

	local function makeInfoRow(labelText, yOffset)
		local lbl = controls:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		lbl:SetPoint("TOPLEFT", 2, yOffset)
		lbl:SetText(Color("muted", labelText))
		local val = controls:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		val:SetPoint("TOPRIGHT", -4, yOffset)
		val:SetJustifyH("RIGHT")
		return val
	end
	ui.unitValue = makeInfoRow("Unit price", -56)
	ui.totalValue = makeInfoRow("Total", -78)
	ui.availValue = makeInfoRow("Available", -100)

	local buyBtn = CreateFrame("Button", nil, controls, "UIPanelButtonTemplate")
	buyBtn:SetText("Buy")
	buyBtn:SetSize(CONTROLS_WIDTH - 8, 26)
	buyBtn:SetPoint("TOPLEFT", 2, -128)
	buyBtn:SetScript("OnClick", function()
		if not (state.open and state.isCommodity and state.itemID) then return end
		if state.waitingQuote or state.confirmPending or state.purchasing then return end
		local qty = state.selectedQty or 0
		if qty <= 0 or qty > (state.maxQty or 0) then return end
		if not (C_AuctionHouse and C_AuctionHouse.StartCommoditiesPurchase) then return end
		state.waitingQuote = true
		schedulePurchaseTimeout()
		C_AuctionHouse.StartCommoditiesPurchase(state.itemID, qty)
		setStatus(Color("simulated", "Requesting quote..."))
		buyBtn:SetEnabled(false)
	end)
	ui.buyBtn = buyBtn

	-- Inline confirmation box directly beneath Buy button (hardware-event click)
	local confirmBox = CreateFrame("Frame", nil, controls)
	confirmBox:SetPoint("TOPLEFT", buyBtn, "BOTTOMLEFT", 0, -10)
	confirmBox:SetPoint("TOPRIGHT", buyBtn, "BOTTOMRIGHT", 0, -10)
	confirmBox:SetHeight(106)
	local cBg = confirmBox:CreateTexture(nil, "BACKGROUND")
	cBg:SetAllPoints()
	cBg:SetColorTexture(0.14, 0.12, 0.08, 0.92)
	local cTop = confirmBox:CreateTexture(nil, "BORDER")
	cTop:SetPoint("TOPLEFT", 0, 0)
	cTop:SetPoint("TOPRIGHT", 0, 0)
	cTop:SetHeight(1)
	cTop:SetColorTexture(0.78, 0.64, 0.28, 0.8)
	local confirmText = confirmBox:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	confirmText:SetPoint("TOPLEFT", 8, -8)
	confirmText:SetPoint("TOPRIGHT", -8, -8)
	confirmText:SetJustifyH("CENTER")
	local confirmBtn = CreateFrame("Button", nil, confirmBox, "UIPanelButtonTemplate")
	confirmBtn:SetText("Confirm")
	confirmBtn:SetSize(96, 24)
	confirmBtn:SetPoint("BOTTOMLEFT", 8, 8)
	confirmBtn:SetScript("OnClick", function()
		if not (state.confirmPending and state.itemID and state.quotedQty > 0) then return end
		if not (C_AuctionHouse and C_AuctionHouse.ConfirmCommoditiesPurchase) then return end
		local itemID, qty = state.itemID, state.quotedQty
		state.confirmPending = false
		state.purchasing = true
		state.lastBoughtQty = qty
		schedulePurchaseTimeout()
		C_AuctionHouse.ConfirmCommoditiesPurchase(itemID, qty)
		confirmBox:Hide()
		setStatus(Color("simulated", "Purchasing..."))
		buyBtn:SetEnabled(false)
	end)
	local cancelBtn = CreateFrame("Button", nil, confirmBox, "UIPanelButtonTemplate")
	cancelBtn:SetText("Cancel")
	cancelBtn:SetSize(82, 24)
	cancelBtn:SetPoint("BOTTOMRIGHT", -8, 8)
	cancelBtn:SetScript("OnClick", function()
		cancelQuote()
		setStatus("")
		updateCommodityView()
	end)
	confirmBox:Hide()
	ui.confirmBox, ui.confirmText, ui.confirmBtn = confirmBox, confirmText, confirmBtn

	local commStatus = controls:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	commStatus:SetPoint("BOTTOMLEFT", 2, 6)
	commStatus:SetPoint("BOTTOMRIGHT", -4, 6)
	commStatus:SetJustifyH("LEFT")
	ui.commStatus = commStatus

	-- Vertical divider between controls and commodity price table
	local vDiv = commBody:CreateTexture(nil, "ARTWORK")
	vDiv:SetPoint("TOPLEFT", controls, "TOPRIGHT", 4, 0)
	vDiv:SetPoint("BOTTOMLEFT", controls, "BOTTOMRIGHT", 4, 0)
	vDiv:SetWidth(1)
	vDiv:SetColorTexture(0.45, 0.40, 0.30, 0.45)

	local commHeader = CreateFrame("Frame", nil, commBody)
	commHeader:SetPoint("TOPLEFT", vDiv, "TOPRIGHT", 4, 0)
	commHeader:SetPoint("TOPRIGHT", commBody, "TOPRIGHT", -SCROLLBAR_ROOM, 0)
	commHeader:SetHeight(COL_HEADER_HEIGHT)
	local chBg = commHeader:CreateTexture(nil, "BACKGROUND")
	chBg:SetAllPoints()
	chBg:SetColorTexture(0, 0, 0, 0.35)
	local chPrice = commHeader:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	chPrice:SetPoint("LEFT", 8, 0)
	chPrice:SetText("Unit Price")
	local chAvail = commHeader:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	chAvail:SetPoint("RIGHT", -8, 0)
	chAvail:SetText("Available")

	local commList = CreateFrame("Frame", nil, commBody, "WowScrollBoxList")
	commList:SetPoint("TOPLEFT", commHeader, "BOTTOMLEFT", 0, -1)
	commList:SetPoint("BOTTOMRIGHT", commBody, "BOTTOMRIGHT", -SCROLLBAR_ROOM, 2)
	local commBar = CreateFrame("EventFrame", nil, commBody, "MinimalScrollBar")
	commBar:SetPoint("TOPLEFT", commList, "TOPRIGHT", 4, 0)
	commBar:SetPoint("BOTTOMLEFT", commList, "BOTTOMRIGHT", 4, 0)
	local commView = CreateScrollBoxListLinearView()
	commView:SetElementExtent(COMM_ROW_HEIGHT)
	commView:SetElementInitializer("Button", function(row, data)
		if not row.price then
			row.stripe = row:CreateTexture(nil, "BACKGROUND")
			row.stripe:SetAllPoints()
			row.stripe:SetColorTexture(1, 1, 1, 0.03)
			row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
			row.sel:SetAllPoints()
			row.sel:SetColorTexture(0.85, 0.68, 0.20, 0.24)
			row.hl = row:CreateTexture(nil, "HIGHLIGHT")
			row.hl:SetAllPoints()
			row.hl:SetColorTexture(1, 0.85, 0.35, 0.12)
			row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.price:SetPoint("LEFT", 8, 0)
			row.price:SetJustifyH("LEFT")
			row.avail = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.avail:SetPoint("RIGHT", -8, 0)
			row.avail:SetJustifyH("RIGHT")
			row:SetScript("OnClick", function(self)
				local d = self.data
				if not (d and d.cumQty) then return end
				if state.waitingQuote or state.confirmPending then cancelQuote() end
				state.selectedQty = d.cumQty
				updateCommodityView()
			end)
		end
		row.data = data
		row.sel:SetShown(data.selected == true)
		row.stripe:SetShown(not data.selected and data.stripe == true)
		row.price:SetText(exact(data.price))
		local suffix = data.mine and (" " .. Color("muted", "(You)")) or ""
		row.avail:SetText(BreakUpLargeNumbers(data.qty or 0) .. suffix)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(commList, commBar, commView)
	local commEmpty = commBody:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	commEmpty:SetPoint("CENTER", commList, "CENTER")
	commEmpty:SetText(Color("muted", "No listings found."))
	commEmpty:Hide()
	ui.commList, ui.commEmpty = commList, commEmpty

	-----------------------------------------------------------------------
	-- Non-commodity item buy body (listings table + bottom buyout bar)
	-----------------------------------------------------------------------
	local itemBody = CreateFrame("Frame", nil, root)
	itemBody:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
	itemBody:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", 0, 0)
	itemBody:Hide()
	ui.itemBody = itemBody

	local itemHeader = CreateFrame("Frame", nil, itemBody)
	itemHeader:SetPoint("TOPLEFT", 2, 0)
	itemHeader:SetPoint("TOPRIGHT", -SCROLLBAR_ROOM, 0)
	itemHeader:SetHeight(COL_HEADER_HEIGHT)
	local ihBg = itemHeader:CreateTexture(nil, "BACKGROUND")
	ihBg:SetAllPoints()
	ihBg:SetColorTexture(0, 0, 0, 0.35)
	local ihBuyout = itemHeader:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	ihBuyout:SetPoint("LEFT", 8, 0)
	ihBuyout:SetText("Buyout")
	local ihBid = itemHeader:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	ihBid:SetPoint("LEFT", 160, 0)
	ihBid:SetText("Bid")
	local ihQty = itemHeader:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	ihQty:SetPoint("RIGHT", -96, 0)
	ihQty:SetText("Avail.")
	local ihIlvl = itemHeader:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	ihIlvl:SetPoint("RIGHT", -12, 0)
	ihIlvl:SetText("ilvl")

	local itemBar = CreateFrame("Frame", nil, itemBody)
	itemBar:SetPoint("BOTTOMLEFT", 0, 0)
	itemBar:SetPoint("BOTTOMRIGHT", 0, 0)
	itemBar:SetHeight(ITEM_BAR_HEIGHT)
	local ibBg = itemBar:CreateTexture(nil, "BACKGROUND")
	ibBg:SetAllPoints()
	ibBg:SetColorTexture(0, 0, 0, 0.38)
	local ibRule = itemBar:CreateTexture(nil, "ARTWORK")
	ibRule:SetPoint("TOPLEFT", 0, 0)
	ibRule:SetPoint("TOPRIGHT", 0, 0)
	ibRule:SetHeight(1)
	ibRule:SetColorTexture(0.66, 0.55, 0.32, 0.5)

	local itemCancelBtn = CreateFrame("Button", nil, itemBar, "UIPanelButtonTemplate")
	itemCancelBtn:SetText("Cancel")
	itemCancelBtn:SetSize(72, 24)
	itemCancelBtn:SetPoint("RIGHT", -8, 0)
	itemCancelBtn:SetScript("OnClick", function()
		state.itemConfirming = false
		updateItemBar()
	end)
	itemCancelBtn:Hide()

	local itemConfirmBtn = CreateFrame("Button", nil, itemBar, "UIPanelButtonTemplate")
	itemConfirmBtn:SetText("Confirm buyout")
	itemConfirmBtn:SetSize(124, 24)
	itemConfirmBtn:SetPoint("RIGHT", itemCancelBtn, "LEFT", -6, 0)
	itemConfirmBtn:SetScript("OnClick", function()
		local sel = state.selectedAuction
		if not (sel and sel.auctionID and sel.price and not sel.mine) then return end
		if not (C_AuctionHouse and C_AuctionHouse.PlaceBid) then return end
		state.itemConfirming = false
		state.purchasing = true
		-- Non-commodity PlaceBid always buys a single auction; sel.qty is the
		-- grouped count of available listings at this price.
		state.lastBoughtQty = 1
		schedulePurchaseTimeout()
		C_AuctionHouse.PlaceBid(sel.auctionID, sel.price)
		setStatus(Color("simulated", "Purchasing..."))
		updateItemBar()
	end)
	itemConfirmBtn:Hide()

	local itemBuyBtn = CreateFrame("Button", nil, itemBar, "UIPanelButtonTemplate")
	itemBuyBtn:SetText("Buyout")
	itemBuyBtn:SetSize(96, 24)
	itemBuyBtn:SetPoint("RIGHT", -8, 0)
	itemBuyBtn:SetScript("OnClick", function()
		if not (state.selectedAuction and not state.selectedAuction.mine) then return end
		state.itemConfirming = true
		updateItemBar()
	end)

	local itemBarText = itemBar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	itemBarText:SetPoint("TOPLEFT", 10, -6)
	itemBarText:SetPoint("TOPRIGHT", itemConfirmBtn, "TOPLEFT", -8, -6)
	itemBarText:SetJustifyH("LEFT")
	itemBarText:SetWordWrap(false)

	local itemStatus = itemBar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	itemStatus:SetPoint("BOTTOMLEFT", 10, 5)
	itemStatus:SetPoint("BOTTOMRIGHT", itemConfirmBtn, "BOTTOMLEFT", -8, 5)
	itemStatus:SetJustifyH("LEFT")
	ui.itemBarText, ui.itemStatus = itemBarText, itemStatus
	ui.itemBuyBtn, ui.itemConfirmBtn, ui.itemCancelBtn = itemBuyBtn, itemConfirmBtn, itemCancelBtn

	local itemList = CreateFrame("Frame", nil, itemBody, "WowScrollBoxList")
	itemList:SetPoint("TOPLEFT", itemHeader, "BOTTOMLEFT", 0, -1)
	itemList:SetPoint("BOTTOMRIGHT", itemBar, "TOPRIGHT", -SCROLLBAR_ROOM, 2)
	local itemScrollBar = CreateFrame("EventFrame", nil, itemBody, "MinimalScrollBar")
	itemScrollBar:SetPoint("TOPLEFT", itemList, "TOPRIGHT", 4, 0)
	itemScrollBar:SetPoint("BOTTOMLEFT", itemList, "BOTTOMRIGHT", 4, 0)
	local itemView = CreateScrollBoxListLinearView()
	itemView:SetElementExtent(ITEM_ROW_HEIGHT)
	itemView:SetElementInitializer("Button", function(row, data)
		if not row.buyout then
			row.stripe = row:CreateTexture(nil, "BACKGROUND")
			row.stripe:SetAllPoints()
			row.stripe:SetColorTexture(1, 1, 1, 0.03)
			row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
			row.sel:SetAllPoints()
			row.sel:SetColorTexture(0.85, 0.68, 0.20, 0.28)
			row.hl = row:CreateTexture(nil, "HIGHLIGHT")
			row.hl:SetAllPoints()
			row.hl:SetColorTexture(1, 0.85, 0.35, 0.12)
			row.buyout = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.buyout:SetPoint("LEFT", 8, 0)
			row.bid = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.bid:SetPoint("LEFT", 160, 0)
			row.qty = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.qty:SetPoint("RIGHT", -96, 0)
			row.ilvl = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.ilvl:SetPoint("RIGHT", -12, 0)
			row:SetScript("OnClick", function(self)
				local d = self.data
				if not d then return end
				if IsModifiedClick() then
					local link = d.itemLink or (state.itemID and (select(2, C_Item.GetItemInfo(state.itemID)) or ("item:" .. state.itemID)))
					if link and ns.UI and ns.UI.HandleModifiedItemClick then
						ns.UI.HandleModifiedItemClick(link, state.itemKey)
					end
					return
				end
				state.selectedAuction = d
				state.itemConfirming = false
				updateItemView()
			end)
			row:SetScript("OnEnter", function(self)
				local d = self.data
				if not d then return end
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				if d.itemLink then
					GameTooltip:SetHyperlink(d.itemLink)
				elseif state.itemID then
					GameTooltip:SetItemByID(state.itemID)
				end
				local tmogSt = ns.Transmog and ns.Transmog.Status
					and ns.Transmog.Status(d.itemLink or state.itemID, state.itemKey)
				local tmogLine = tmogSt and ns.Transmog.TooltipLine and ns.Transmog.TooltipLine(tmogSt)
				if tmogLine then
					GameTooltip:AddLine(" ")
					GameTooltip:AddLine(tmogLine)
				end
				if ns.Transmog and ns.Transmog.IsDressable and ns.Transmog.IsDressable(d.itemLink or state.itemID, state.itemKey) then
					GameTooltip:AddLine(Color("simulated", "Ctrl-click: preview on character"))
				end
				GameTooltip:Show()
			end)
			row:SetScript("OnLeave", GameTooltip_Hide)
		end
		row.data = data
		row.sel:SetShown(data.selected == true)
		row.stripe:SetShown(not data.selected and data.stripe == true)
		local ownTag = data.mine and (" " .. Color("muted", "(You)")) or ""
		local tmogSt = ns.Transmog and ns.Transmog.Status
			and ns.Transmog.Status(data.itemLink or state.itemID, state.itemKey)
		local tmogBadge = tmogSt and ns.Transmog.Badge and ns.Transmog.Badge(tmogSt, true) or ""
		local prefix = tmogBadge ~= "" and (tmogBadge .. " ") or ""
		row.buyout:SetText(prefix .. exact(data.price) .. ownTag)
		row.bid:SetText((data.bid and data.bid > 0) and exact(data.bid) or Color("muted", "-"))
		row.qty:SetText(BreakUpLargeNumbers(data.qty or 1))
		row.ilvl:SetText((data.itemLevel and data.itemLevel > 0) and tostring(data.itemLevel) or Color("muted", "-"))
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(itemList, itemScrollBar, itemView)
	local itemEmpty = itemBody:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	itemEmpty:SetPoint("CENTER", itemList, "CENTER")
	itemEmpty:SetText(Color("muted", "No buyout listings found."))
	itemEmpty:Hide()
	ui.itemList, ui.itemEmpty = itemList, itemEmpty

	root:SetScript("OnHide", function()
		cancelQuote()
		state.purchasing = false
		state.itemConfirming = false
		Search.Drop(BUY_OWNER)
	end)
end

local function finishPurchaseSuccess(boughtQty)
	state.purchaseGen = (state.purchaseGen or 0) + 1
	state.purchasing = false
	state.selectedAuction = nil
	state.itemConfirming = false
	state.syncQtyAfterBuy = true
	state.boughtThisVisit = (state.boughtThisVisit or 0) + (boughtQty or 1)
	local msg = Color("profit", format("Bought %sx!", BreakUpLargeNumbers(boughtQty or 1)))
	state.carryStatus = msg
	setStatus(msg)
	if not (callbacks and callbacks.onItemBought) then
		fetchListings(true, true)
		if C_Timer and C_Timer.After then
			C_Timer.After(0, function() BuyPane.RefreshNeed(true) end)
		else
			BuyPane.RefreshNeed(true)
		end
		return
	end
	local boughtID, boughtName, gen = state.itemID, itemDisplayName(state.itemID, state.itemKey), state.gen
	local function afterCheckOff()
		if not (state.open and state.itemID == boughtID and state.gen == gen) then return end
		BuyPane.RefreshNeed(true)
		local checkOnBuy = not (ns.db and (ns.db.checkOff == false or (ns.db.checkOffWhen or "buy") ~= "buy"))
		local fulfilled = state.hadNeed and (
			(state.isPermanent and (state.initialNeed or 0) > 0 and (state.boughtThisVisit or 0) >= state.initialNeed)
			or ((not state.isPermanent) and (
				(state.needQty or 0) <= 0
				or (not checkOnBuy and (state.initialNeed or 0) > 0 and (state.boughtThisVisit or 0) >= state.initialNeed)
			))
		)
		if fulfilled and callbacks and callbacks.onItemBought then
			if callbacks.onItemBought(boughtID, boughtQty or 1, boughtName) then
				return
			end
		end
		fetchListings(true, true)
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(0, afterCheckOff)
	else
		afterCheckOff()
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("COMMODITY_PRICE_UPDATED")
events:RegisterEvent("COMMODITY_PRICE_UNAVAILABLE")
events:RegisterEvent("COMMODITY_PURCHASE_SUCCEEDED")
events:RegisterEvent("COMMODITY_PURCHASE_FAILED")
events:RegisterEvent("AUCTION_HOUSE_PURCHASE_COMPLETED")
events:RegisterEvent("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION")
events:RegisterEvent("AUCTION_HOUSE_SHOW_ERROR")
events:RegisterEvent("UI_ERROR_MESSAGE")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:SetScript("OnEvent", function(_, event, arg1, arg2)
	if event == "AUCTION_HOUSE_CLOSED" then
		if state.open then BuyPane.Close(true) end
		return
	end
	if not (state.open and root and root:IsShown()) then return end

	if event == "GET_ITEM_INFO_RECEIVED" then
		if arg1 and arg1 == state.itemID then
			if ui.itemName then ui.itemName:SetText(itemDisplayName(state.itemID, state.itemKey)) end
			if ui.itemIcon then ui.itemIcon:SetTexture(itemDisplayIcon(state.itemID, state.itemKey)) end
		end
	elseif event == "COMMODITY_PRICE_UPDATED" then
		if state.waitingQuote then
			state.purchaseGen = (state.purchaseGen or 0) + 1
			showCommodityConfirm(arg1, arg2)
		end
	elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
		if state.waitingQuote or state.confirmPending then
			failPurchase("Price changed — listings refreshed.", true)
		end
	elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
		if state.purchasing and state.isCommodity then
			finishPurchaseSuccess(state.lastBoughtQty or state.selectedQty or 1)
		end
	elseif event == "COMMODITY_PURCHASE_FAILED" then
		if state.purchasing or state.waitingQuote or state.confirmPending then
			failPurchase("Purchase failed — listings refreshed.", true)
		end
	elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
		if state.purchasing or state.waitingQuote or state.confirmPending then
			local errEnum = Enum and Enum.AuctionHouseError
			if errEnum and arg1 == errEnum.ItemNotFound then
				failPurchase("Item no longer available — listings refreshed.", true)
			elseif errEnum and arg1 == errEnum.NotEnoughMoney then
				failPurchase("Not enough gold.", false)
			elseif errEnum and arg1 == errEnum.HigherBid then
				failPurchase("Price changed — listings refreshed.", true)
			else
				failPurchase("Purchase failed — listings refreshed.", true)
			end
		end
	elseif event == "UI_ERROR_MESSAGE" then
		if (state.purchasing or state.waitingQuote) and isAuctionUIError(arg2) then
			local lower = arg2:lower()
			if lower:find("not found", 1, true) then
				failPurchase("Item no longer available — listings refreshed.", true)
			elseif lower:find("enough money", 1, true) then
				failPurchase("Not enough gold.", false)
			else
				failPurchase("Purchase failed — listings refreshed.", true)
			end
		end
	elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED"
		or (event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION"
			and Enum and Enum.AuctionHouseNotification
			and arg1 == Enum.AuctionHouseNotification.AuctionWon) then
		if state.purchasing and not state.isCommodity then
			finishPurchaseSuccess(state.lastBoughtQty or 1)
		end
	end
end)

function BuyPane.Attach(parent, anchorInset, cbs)
	callbacks = cbs
	buildUI(parent, anchorInset)
	if root and parent and anchorInset then
		if root.SetParent then root:SetParent(parent) end
		root:ClearAllPoints()
		root:SetPoint("TOPLEFT", anchorInset, "TOPLEFT", INSET_PAD, -INSET_PAD)
		root:SetPoint("BOTTOMRIGHT", anchorInset, "BOTTOMRIGHT", -INSET_PAD, INSET_PAD)
		if anchorInset.GetFrameLevel and root.SetFrameLevel then
			root:SetFrameLevel((anchorInset:GetFrameLevel() or 0) + 5)
		end
	end
end

function BuyPane.Open(itemID, qty, itemKey, initialStatus, isPermanent)
	if not (root and itemID) then return false end
	cancelQuote()
	state.open = true
	state.itemID = itemID
	state.itemKey = itemKey or (C_AuctionHouse and C_AuctionHouse.MakeItemKey and C_AuctionHouse.MakeItemKey(itemID))
	state.rows = {}
	state.maxQty = 0
	state.purchasing = false
	state.selectedAuction = nil
	state.itemConfirming = false
	state.isPermanent = isPermanent == true
	local need = (callbacks and callbacks.getNeed) and (callbacks.getNeed(itemID) or 0) or 0
	if state.isPermanent and need <= 0 then need = (qty and qty > 0) and qty or 1 end
	state.needQty = need
	state.initialNeed = need
	state.boughtThisVisit = 0
	state.hadNeed = need > 0
	state.carryStatus = initialStatus
	local want = (qty and qty > 0) and qty or (need > 0 and need or 1)
	state.selectedQty = want
	if ui.itemIcon then ui.itemIcon:SetTexture(itemDisplayIcon(itemID, state.itemKey)) end
	if ui.itemName then ui.itemName:SetText(itemDisplayName(itemID, state.itemKey)) end
	if initialStatus then setStatus(initialStatus) end
	root:Show()
	fetchListings(true, initialStatus ~= nil)
	return true
end

function BuyPane.Close(silent)
	cancelQuote()
	local wasOpen = state.open
	state.open = false
	state.purchasing = false
	state.loading = false
	state.itemConfirming = false
	state.selectedAuction = nil
	state.isPermanent = false
	state.carryStatus = nil
	Search.Drop(BUY_OWNER)
	if root then root:Hide() end
	if wasOpen and not silent and callbacks and callbacks.onClose then
		callbacks.onClose()
	end
end

function BuyPane.IsShown()
	return state.open == true and root ~= nil and root:IsShown() == true
end

function BuyPane.CurrentItemID()
	return state.open and state.itemID or nil
end

function BuyPane.RefreshNeed(syncQty)
	if not (state.open and state.itemID) then return end
	updateNeedBadge()
	if (syncQty or state.syncQtyAfterBuy) and state.isCommodity and not (state.waitingQuote or state.confirmPending) then
		state.syncQtyAfterBuy = false
		local need = state.needQty or 0
		if need > 0 then
			local nextQty = state.maxQty > 0 and math.min(need, state.maxQty) or need
			if nextQty ~= state.selectedQty then
				state.selectedQty = nextQty
				updateCommodityView()
			end
		end
	end
end

if ns.Transmog and ns.Transmog.Watch then
	ns.Transmog.Watch(function()
		if state.open and not state.isCommodity then updateItemView() end
	end)
end
