-- Craftonomics: the standalone Shopping list window (used away from the auction
-- house, at vendors and at banks), plus AH tab routing into Craftonomics'
-- embedded auction house tab (AHTabs.lua). The list itself is in Shopping.lua.
local _, ns = ...

local ShoppingList = {}
ns.ShoppingList = ShoppingList

local format = string.format
local Color = ns.Color
local BANK_ICON = ns.IconMarkup(ns.ICONS.BANK, 14)
local VENDOR_ICON = ns.IconMarkup(ns.ICONS.VENDOR, 14)

local STANDALONE_WIDTH, STANDALONE_HEIGHT = 400, 440
local MIN_WIDTH, MIN_HEIGHT = 300, 220
local MAX_WIDTH, MAX_HEIGHT = 700, 820
local RESIZE_UP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up"
local RESIZE_HIGHLIGHT = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight"
local RESIZE_DOWN = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down"
-- Display labels for AH modes routed via /crafto shop/sell/auctions/prices.
local TAB_LABELS = { shop = "Shopping list", sell = "Sell", auctions = "My auctions", prices = "Prices" }
local SIDE = 10          -- window edge to the list's frame
local INSET_TOP = 26     -- under the title bar
local INSET_BOTTOM = 34  -- room for the footer
local INSET_PAD = 4      -- list frame to the rows
local SCROLLBAR_ROOM = 22
local ROW_HEIGHT = 26
-- How long a click waits for the game to load a material's auction details
-- before it searches by name instead, in seconds.
local INFO_WAIT = 1.5
-- How soon the list is drawn again after item names arrive, in seconds.
local NAMES_WAIT = 0.2
-- While a name on the list is still loading, the list looks again this often (in
-- seconds), this many times: the game doesn't always say when a name has arrived.
local NAME_RETRY, NAME_TRIES = 1, 60

local EMPTY_TEXT = "Nothing on your shopping list.\n\nAdd what you're missing with the Shopping list button under "
	.. "your materials, or from a row of the Best crafts list."

local frame, scrollBox, empty, footer, footerRight, grip
-- Whether the auction house, a vendor, or a bank is open, and whether opening
-- a vendor or bank opened the standalone shopping list window.
local atAuctionHouse = false
local atMerchant, openedByMerchant, merchantItems = false, false, {}
local atBank, openedByBank = false, false
-- The chat hint on how to open the window: once a session.
local hinted = false
-- Looking again for names that are still loading: whether a look is due, how many
-- there have been since the names were last all there, and an item still without one.
local nameLookDue, nameLooks, unnamed = false, 0, nil

---------------------------------------------------------------------------
-- Searching the auction house
---------------------------------------------------------------------------
-- This drives Blizzard's own auction house window, which a game update can
-- change, so every step into it is guarded and falls back to a search by name.

-- The material a click is waiting on, while the game loads its auction details.
local pending
-- Why the last click searched by name, for /craftonomics testshop.
local lastProblem

-- Blizzard's auction house window, when it's the one on screen.
local function auctionFrame()
	local auctionHouse = ns.AuctionSearch.GameWindow()
	if auctionHouse and auctionHouse.SelectBrowseResult then return auctionHouse end
end

-- Taint-free direct Buy-pane display: opens Blizzard's CommoditiesBuyFrame or
-- ItemBuyFrame over an opaque backing frame without calling
-- AuctionHouseFrame:SetDisplayMode() or hiding BrowseResultsFrame (either of
-- which taints AuctionHouseFrame.displayMode / callbackTables and cascades into
-- AuctionHouseFrame:OnShow -> OpenAllBags -> BankFrame:OnShow -> PurchaseBankTab()).
local directBuy = { frame = nil, origLevel = nil, cover = nil, hooked = {} }

local function closeDirectBuy()
	if directBuy.cover then directBuy.cover:Hide() end
	local bf = directBuy.frame
	if bf then
		directBuy.frame = nil
		if bf.Hide then bf:Hide() end
		if directBuy.origLevel and bf.SetFrameLevel then
			bf:SetFrameLevel(directBuy.origLevel)
		end
		directBuy.origLevel = nil
	end
end

function ShoppingList.CloseDirectBuy()
	closeDirectBuy()
end

local function ensureDirectBuyHooks(auctionHouse)
	if not auctionHouse or directBuy.hooked[auctionHouse] then return end
	directBuy.hooked[auctionHouse] = true
	if hooksecurefunc and auctionHouse.SetDisplayMode then
		hooksecurefunc(auctionHouse, "SetDisplayMode", closeDirectBuy)
	end
	if auctionHouse.Tabs then
		for _, tabBtn in ipairs(auctionHouse.Tabs) do
			if tabBtn and tabBtn.HookScript then
				tabBtn:HookScript("OnClick", closeDirectBuy)
			end
		end
	end
	for _, bf in ipairs({ auctionHouse.CommoditiesBuyFrame, auctionHouse.ItemBuyFrame }) do
		if bf and bf.BackButton and bf.BackButton.HookScript then
			bf.BackButton:HookScript("OnClick", closeDirectBuy)
		end
	end
end

local function directBuyLevel(auctionHouse)
	local maxSub = (auctionHouse.GetFrameLevel and auctionHouse:GetFrameLevel()) or 1
	for _, name in ipairs({
		"SearchBar", "CategoriesList", "BrowseResultsFrame", "WoWTokenResults",
		"ItemSellFrame", "ItemSellList", "CommoditiesSellFrame", "CommoditiesSellList",
		"WoWTokenSellFrame", "AuctionsFrame",
	}) do
		local sub = auctionHouse[name]
		if sub and sub.GetFrameLevel then
			local lv = sub:GetFrameLevel() or 0
			if lv > maxSub then maxSub = lv end
			if sub.ItemList and sub.ItemList.GetFrameLevel then
				local ilv = sub.ItemList:GetFrameLevel() or 0
				if ilv > maxSub then maxSub = ilv end
			end
		end
	end
	local minChrome
	for _, name in ipairs({ "NineSlice", "PortraitContainer", "TitleContainer", "CloseButton", "DialogOverlay" }) do
		local c = auctionHouse[name]
		if c and c.GetFrameLevel then
			local lv = c:GetFrameLevel() or 0
			if lv > maxSub + 10 and (not minChrome or lv < minChrome) then minChrome = lv end
		end
	end
	local lv = maxSub + 15
	if minChrome and lv > minChrome - 15 then lv = minChrome - 15 end
	return lv
end

local function showDirectBuyCover(auctionHouse, buyFrame, level)
	if not directBuy.cover then
		local cover = CreateFrame("Frame", nil, auctionHouse)
		if cover.EnableMouse then cover:EnableMouse(true) end
		local bg = cover:CreateTexture(nil, "BACKGROUND", nil, -8)
		bg:SetAllPoints()
		if bg.SetAtlas then
			bg:SetAtlas("auctionhouse-background-index", false)
		else
			bg:SetColorTexture(0.09, 0.10, 0.12, 1)
		end
		directBuy.cover = cover
	end
	local cover = directBuy.cover
	if cover.SetParent and cover:GetParent() ~= auctionHouse then cover:SetParent(auctionHouse) end
	cover:ClearAllPoints()
	-- When on Buy (CategoriesList visible), cover only the buy pane so CategoriesList
	-- and SearchBar remain visible; otherwise cover the full interior above MoneyFrame.
	if auctionHouse.CategoriesList and auctionHouse.CategoriesList.IsShown and auctionHouse.CategoriesList:IsShown() then
		cover:SetPoint("TOPLEFT", buyFrame, "TOPLEFT", 0, 0)
		cover:SetPoint("BOTTOMRIGHT", buyFrame, "BOTTOMRIGHT", 0, 0)
	else
		cover:SetPoint("TOPLEFT", auctionHouse, "TOPLEFT", 4, -22)
		cover:SetPoint("BOTTOMRIGHT", auctionHouse, "BOTTOMRIGHT", -4, 27)
	end
	if cover.SetFrameLevel then cover:SetFrameLevel(level) end
	cover:Show()
end

-- Opens the item's own page, as a click on it in the search results would, without
-- calling AuctionHouseFrame:SetDisplayMode() (which permanently taints displayMode).
local function showItem(auctionHouse, itemID, qty, isCommodity, itemKey)
	local key = itemKey or C_AuctionHouse.MakeItemKey(itemID)
	if ns.AHTabs and ns.AHTabs.HideActive then ns.AHTabs.HideActive() end
	closeDirectBuy()
	local buyFrame = isCommodity and auctionHouse.CommoditiesBuyFrame or auctionHouse.ItemBuyFrame
	if buyFrame then
		ensureDirectBuyHooks(auctionHouse)
		local level = directBuyLevel(auctionHouse)
		directBuy.frame = buyFrame
		directBuy.origLevel = buyFrame.GetFrameLevel and buyFrame:GetFrameLevel() or nil
		showDirectBuyCover(auctionHouse, buyFrame, level)
		if buyFrame.SetFrameLevel then buyFrame:SetFrameLevel(level + 5) end
		if isCommodity then
			if buyFrame.SetItemIDAndPrice then buyFrame:SetItemIDAndPrice(itemID, 0) end
			local fav = buyFrame.BuyDisplay and buyFrame.BuyDisplay.ItemDisplay
				and buyFrame.BuyDisplay.ItemDisplay.FavoriteButton
			if fav and fav.SetItemKey then fav:SetItemKey(key) end
			buyFrame:Show()
			-- Update ItemList before BuyDisplay so when COMMODITY_SEARCH_RESULTS_UPDATED
			-- fires, ItemList preserves `qty` instead of resetting BuyDisplay back to 1.
			if buyFrame.ItemList and buyFrame.ItemList.SetQuantitySelected then
				buyFrame.ItemList:SetQuantitySelected(qty)
			end
			if buyFrame.BuyDisplay and buyFrame.BuyDisplay.SetQuantitySelected then
				buyFrame.BuyDisplay:SetQuantitySelected(qty)
			elseif buyFrame.BuyDisplay and buyFrame.BuyDisplay.QuantityInput and buyFrame.BuyDisplay.QuantityInput.SetQuantity then
				buyFrame.BuyDisplay.QuantityInput:SetQuantity(qty)
			end
		else
			if buyFrame.SetItemKey then buyFrame:SetItemKey(key) end
			if C_AuctionHouse and C_AuctionHouse.SendSearchQuery then
				local buyoutSort = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Buyout
				local sorts = buyoutSort and { { sortOrder = buyoutSort, reverseSort = false } } or {}
				pcall(C_AuctionHouse.SendSearchQuery, key, sorts, false)
			end
			buyFrame:Show()
		end
		return
	end
	-- Fallback for minimal/mock AH frames without CommoditiesBuyFrame/ItemBuyFrame.
	if auctionHouse.SelectBrowseResult then
		auctionHouse:SelectBrowseResult({ itemKey = key, minPrice = 0 })
		if isCommodity and auctionHouse.TriggerEvent and AuctionHouseFrameMixin and AuctionHouseFrameMixin.Event then
			auctionHouse:TriggerEvent(AuctionHouseFrameMixin.Event.CommoditiesQuantitySelectionChanged, qty)
		end
	end
end

-- Types the item's name into the search box and searches without calling SetDisplayMode.
local function searchByName(auctionHouse, itemID)
	local name = C_Item.GetItemNameByID(itemID)
	if not (name and auctionHouse.SearchBar) then return false end
	if ns.AHTabs and ns.AHTabs.HideActive then ns.AHTabs.HideActive() end
	closeDirectBuy()
	auctionHouse.SearchBar:SetSearchText(name)
	if C_AuctionHouse and C_AuctionHouse.SendBrowseQuery then
		local priceSort = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price
		local sorts = priceSort and { { sortOrder = priceSort, reverseSort = false } } or {}
		C_AuctionHouse.SendBrowseQuery({ searchString = name, sorts = sorts, filters = {}, itemClassFilters = {} })
	end
	return true
end

local function fallBack(auctionHouse, itemID, problem)
	lastProblem = tostring(problem)
	local ok, searched = pcall(searchByName, auctionHouse, itemID)
	if not (ok and searched) then
		ns.Shopping.Say(Color("warning", "Couldn't search the auction house for that."))
	end
end

-- A click on a material: shows it at the auction house.
local function search(itemID, qty, itemKey)
	local auctionHouse = auctionFrame()
	if not auctionHouse then
		ns.Shopping.Say(atAuctionHouse and "Switch to the game's own auction house window to search from the list."
			or "Open the auction house, then click a material to search for it.")
		return
	end
	local key = itemKey or C_AuctionHouse.MakeItemKey(itemID)
	local ok, info = pcall(C_AuctionHouse.GetItemKeyInfo, key)
	if not ok then return fallBack(auctionHouse, itemID, info) end
	if info then
		pending = nil
		local shown, problem = pcall(showItem, auctionHouse, itemID, qty, info.isCommodity, key)
		if not shown then fallBack(auctionHouse, itemID, problem) end
		return
	end
	-- The game is loading the item's auction details, and says when it has them.
	local waiting = { itemID = itemID, qty = qty, itemKey = itemKey }
	pending = waiting
	C_Timer.After(INFO_WAIT, function()
		if pending ~= waiting then return end
		pending = nil
		local current = auctionFrame()
		if current then fallBack(current, itemID, "the item's auction details didn't load") end
	end)
end

-- Opens an item on Blizzard's native Buy page (used by the embedded Shopping tab).
function ShoppingList.BuyItem(itemID, qty, itemKey)
	search(itemID, qty or 1, itemKey)
end

-- Testing: why the last click searched by name instead of opening the item.
function ShoppingList.Explain()
	ns.Shopping.Say(lastProblem and ("Testing: the last auction house search went by name: " .. lastProblem)
		or "Testing: no shopping list click has had to search by name.")
	ns.Shopping.Say(unnamed and format("Testing: item %d still has no name after %d looks.", unnamed, nameLooks)
		or "Testing: every name on the shopping list has loaded.")
end

---------------------------------------------------------------------------
-- Buying from an open vendor
---------------------------------------------------------------------------

local function scanMerchant()
	wipe(merchantItems)
	if not (atMerchant and GetMerchantNumItems) then return end
	for index = 1, GetMerchantNumItems() do
		local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(index)
		local link = GetMerchantItemLink and GetMerchantItemLink(index)
		local itemID = link and C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(link)
		if info and itemID and not info.hasExtendedCost and (info.price or 0) > 0 and info.numAvailable ~= 0 then
			local stackCount = math.max(info.stackCount or 1, 1)
			local itemMax = C_Item.GetItemInfo and select(8, C_Item.GetItemInfo(itemID))
			if type(itemMax) ~= "number" and _G.GetMerchantItemMaxStack then
				itemMax = _G.GetMerchantItemMaxStack(index)
			end
			local maxStack = math.max((type(itemMax) == "number" and itemMax) or stackCount, 1)
			merchantItems[itemID] = {
				index = index,
				stackCount = stackCount,
				maxStack = maxStack,
				numAvailable = info.numAvailable,
				price = info.price,
			}
		end
	end
end

local function merchantHasVendorItem()
	for _, list in ipairs(ns.Shopping.OwnLists()) do
		for _, item in ipairs(list.items) do
			local inBank = (not ns.Model.CRAFTS_FROM_BANK) and select(2, ns.Model.InBags(item.itemID)) or 0
			local buyQty = item.qty - math.min(inBank, item.qty)
			if buyQty > 0 and ns.Prices.BuysAtVendor(item.itemID) and merchantItems[item.itemID] then
				return true
			end
		end
	end
	return false
end

local function hasBankItem()
	if ns.Model.CRAFTS_FROM_BANK then return false end
	for _, list in ipairs(ns.Shopping.OwnLists()) do
		for _, item in ipairs(list.items) do
			local inBank = select(2, ns.Model.InBags(item.itemID)) or 0
			if inBank > 0 then return true end
		end
	end
	return false
end

local playerBags = ns.Bags.PlayerBags
local bankBags = ns.Bags.BankBags

local function bagCanHold(bag, itemFamily)
	if not (C_Container and C_Container.GetContainerNumFreeSlots) then return true end
	local _, bagFamily = C_Container.GetContainerNumFreeSlots(bag)
	if not bagFamily or bagFamily == 0 then return true end
	return itemFamily and itemFamily ~= 0 and _G.bit and _G.bit.band(itemFamily, bagFamily) ~= 0 or false
end

local function findBagDest(itemID, maxStack)
	local bags = playerBags()
	if maxStack > 1 then
		for _, bag in ipairs(bags) do
			for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
				local info = C_Container.GetContainerItemInfo(bag, slot)
				if info and info.itemID == itemID and not info.isLocked and (info.stackCount or 1) < maxStack then
					return bag, slot, maxStack - (info.stackCount or 1)
				end
			end
		end
	end
	local itemFamily = C_Item and C_Item.GetItemFamily and C_Item.GetItemFamily(itemID) or 0
	for _, bag in ipairs(bags) do
		if bagCanHold(bag, itemFamily) then
			for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
				if not C_Container.GetContainerItemInfo(bag, slot) then
					return bag, slot, maxStack
				end
			end
		end
	end
end

local function withdrawFromBank(itemID, qty)
	if not atBank or qty <= 0 then return end
	if InCombatLockdown and InCombatLockdown() then return end
	if CursorHasItem and CursorHasItem() then return end
	if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo) then return end
	local itemMax = C_Item and C_Item.GetItemInfo and select(8, C_Item.GetItemInfo(itemID))
	local maxStack = math.max((type(itemMax) == "number" and itemMax) or 1, 1)
	local remaining = qty
	for _, bag in ipairs(bankBags()) do
		for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID == itemID and not info.isLocked then
				local have = info.stackCount or 1
				if have <= remaining and C_Container.UseContainerItem then
					C_Container.UseContainerItem(bag, slot)
					remaining = remaining - have
				elseif C_Container.SplitContainerItem and C_Container.PickupContainerItem then
					local destBag, destSlot, room = findBagDest(itemID, maxStack)
					if not destBag then
						ns.Shopping.Say(Color("warning",
							format("Not enough bag space to take %s from your bank.", ns.Format.Item(itemID, remaining))))
						return
					end
					local take = math.min(remaining, room)
					C_Container.SplitContainerItem(bag, slot, take)
					C_Container.PickupContainerItem(destBag, destSlot)
					if CursorHasItem and CursorHasItem() and ClearCursor then ClearCursor() end
					remaining = remaining - take
				end
				if remaining <= 0 then return end
			end
		end
	end
end

local function buyFromMerchant(itemID, qty, listName)
	if not (atMerchant and BuyMerchantItem) then return end
	local entry = merchantItems[itemID]
	if not entry or qty <= 0 then return end
	local remaining = qty
	if entry.numAvailable and entry.numAvailable > 0 then
		remaining = math.min(remaining, entry.numAvailable * entry.stackCount)
	end
	if ns.Shopping and ns.Shopping.NoteMerchantBuy then
		ns.Shopping.NoteMerchantBuy(listName, itemID)
	end
	while remaining > 0 do
		local chunk = math.min(remaining, entry.maxStack)
		BuyMerchantItem(entry.index, chunk)
		remaining = remaining - chunk
	end
	if ns.Shopping and ns.Shopping.NoteMerchantBuy then
		ns.Shopping.NoteMerchantBuy(nil, nil)
	end
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
-- Two kinds share a row: a list's name with its Clear button, and a material
-- with what that amount costs.

local function rowTooltip(row)
	local data = row.data
	if not data or data.header then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(data.itemID)
	GameTooltip:AddLine(" ")
	if data.isOutput then
		GameTooltip:AddLine(Color("heading", "Crafted output item"))
		GameTooltip:AddLine(Color("simulated", "Click: show it at the auction house"))
	elseif data.buyQty == 0 then
		GameTooltip:AddLine(BANK_ICON .. " " .. Color("simulated", format("In your bank (%d)", data.bankQty)))
		if data.atThisBank then
			GameTooltip:AddLine(Color("simulated", format("Click: take %d from your bank", data.bankQty)))
		else
			GameTooltip:AddLine("Take it from your bank to craft.", 1, 1, 1, true)
		end
	elseif data.atThisBank then
		GameTooltip:AddLine(BANK_ICON .. " " .. Color("simulated", format("%d in your bank, %d more %s",
			data.bankQty, data.buyQty, data.vendor and "at a vendor" or "on the auction house")))
		GameTooltip:AddLine(Color("simulated", format("Click: take %d from your bank", data.bankQty)))
	elseif data.vendor then
		if data.atThisVendor then
			GameTooltip:AddLine(VENDOR_ICON .. " " .. Color("good", "Sold by this vendor"))
			if data.bankQty > 0 then
				GameTooltip:AddLine(BANK_ICON .. " " .. Color("simulated",
					format("%d in your bank, %d to buy from this vendor", data.bankQty, data.buyQty)))
			end
			GameTooltip:AddLine(Color("simulated", format("Click: buy %d from this vendor", data.buyQty)))
		elseif data.bankQty > 0 then
			GameTooltip:AddLine(BANK_ICON .. " " .. Color("simulated",
				format("%d in your bank, %d to buy from a vendor", data.bankQty, data.buyQty)))
		else
			GameTooltip:AddLine(VENDOR_ICON .. " " .. Color("simulated", "Buy from a vendor"))
		end
	else
		if data.bankQty > 0 then
			GameTooltip:AddLine(BANK_ICON .. " " .. Color("simulated",
				format("%d in your bank, %d to buy on the auction house", data.bankQty, data.buyQty)))
		end
		GameTooltip:AddLine(Color("simulated", "Click: show it at the auction house"))
	end
	GameTooltip:AddLine(Color("simulated", "Right-click: take it off the list"))
	GameTooltip:Show()
end

local function rowClick(row, mouseButton)
	local data = row.data
	if not data or data.header then return end
	if mouseButton == "RightButton" then
		GameTooltip:Hide()
		ns.Shopping.RemoveOwn(data.listName, data.itemID)
	elseif IsModifiedClick() then
		-- Shift-click links it in chat, as on any item.
		local _, link = C_Item.GetItemInfo(data.itemID)
		if link and ns.UI and ns.UI.HandleModifiedItemClick then ns.UI.HandleModifiedItemClick(link) end
	elseif data.isOutput then
		search(data.itemID, 1)
	elseif data.atThisBank then
		withdrawFromBank(data.itemID, data.bankQty)
	elseif data.buyQty == 0 then
		return
	elseif data.vendor then
		if data.atThisVendor then buyFromMerchant(data.itemID, data.buyQty, data.listName) end
	else
		search(data.itemID, data.buyQty)
	end
end

local function createRow(row)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row.headerBg = row:CreateTexture(nil, "BACKGROUND")
	row.headerBg:SetAllPoints()
	row.headerBg:SetColorTexture(0.16, 0.13, 0.08, 0.72)
	row.headerRule = row:CreateTexture(nil, "ARTWORK")
	row.headerRule:SetPoint("BOTTOMLEFT", 4, 0)
	row.headerRule:SetPoint("BOTTOMRIGHT", -4, 0)
	row.headerRule:SetHeight(1)
	row.headerRule:SetColorTexture(0.66, 0.55, 0.32, 0.45)
	row.stripe = row:CreateTexture(nil, "BACKGROUND")
	row.stripe:SetAllPoints()
	row.stripe:SetColorTexture(1, 1, 1, 0.035)
	row.vendorBg = row:CreateTexture(nil, "BACKGROUND")
	row.vendorBg:SetAllPoints()
	row.vendorBg:SetColorTexture(0.15, 0.45, 0.18, 0.24)
	row.vendorBar = row:CreateTexture(nil, "ARTWORK")
	row.vendorBar:SetPoint("TOPLEFT", 2, -2)
	row.vendorBar:SetPoint("BOTTOMLEFT", 2, 2)
	row.vendorBar:SetWidth(3)
	row.vendorBar:SetColorTexture(0.25, 0.85, 0.35, 0.85)
	row.bankBg = row:CreateTexture(nil, "BACKGROUND")
	row.bankBg:SetAllPoints()
	row.bankBg:SetColorTexture(0.15, 0.35, 0.55, 0.24)
	row.bankBar = row:CreateTexture(nil, "ARTWORK")
	row.bankBar:SetPoint("TOPLEFT", 2, -2)
	row.bankBar:SetPoint("BOTTOMLEFT", 2, 2)
	row.bankBar:SetWidth(3)
	row.bankBar:SetColorTexture(0.40, 0.80, 1.0, 0.85)
	row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.highlight:SetAllPoints()
	row.highlight:SetColorTexture(1, 0.85, 0.35, 0.10)
	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	row.amount = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.amount:SetPoint("RIGHT", -6, 0)
	row.amount:SetJustifyH("RIGHT")
	row.clear = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	row.clear:SetText("Clear")
	row.clear:SetSize(row.clear:GetFontString():GetUnboundedStringWidth() + 24, ROW_HEIGHT - 6)
	row.clear:SetPoint("RIGHT", -4, 0)
	row.clear:SetScript("OnClick", function() ns.Shopping.ClearOwn(row.data.name) end)
	row:SetScript("OnClick", rowClick)
	row:SetScript("OnEnter", rowTooltip)
	row:SetScript("OnLeave", GameTooltip_Hide)
end

local function drawRow(row, data)
	if not row.text then createRow(row) end
	row.data = data
	local header = data.header == true
	local buyHere = not header and data.atThisVendor == true
	local takeBank = not header and not buyHere and data.atThisBank == true
	row.clear:SetShown(header)
	row.headerBg:SetShown(header)
	row.headerRule:SetShown(header)
	row.vendorBg:SetShown(buyHere)
	row.vendorBar:SetShown(buyHere)
	row.bankBg:SetShown(takeBank)
	row.bankBar:SetShown(takeBank)
	row.stripe:SetShown(not header and not buyHere and not takeBank and data.stripe == true)
	row.highlight:SetShown(not header)
	row.text:ClearAllPoints()
	row.text:SetPoint("LEFT", header and 8 or 10, 0)
	row.text:SetPoint("RIGHT", header and row.clear or row.amount, "LEFT", -8, 0)
	if header then
		row.text:SetFontObject("GameFontNormal")
		row.text:SetText(data.name .. "  " .. Color("muted", format("(%d)", data.count or 0)))
		row.amount:SetText("")
	else
		row.text:SetFontObject("GameFontHighlight")
		local left = ns.Format.Item(data.itemID, data.qty)
		local tags = {}
		if data.isOutput then
			tags[#tags + 1] = Color("heading", "Output")
		elseif data.bankQty > 0 then
			if data.atThisBank then
				tags[#tags + 1] = data.buyQty > 0
					and (BANK_ICON .. " " .. Color("simulated", format("(%d in bank)", data.bankQty)))
					or (BANK_ICON .. " " .. Color("simulated", "Take from bank"))
			else
				tags[#tags + 1] = data.buyQty > 0 and (BANK_ICON .. " " .. Color("muted", format("(%d in bank)", data.bankQty))) or BANK_ICON
			end
		end
		if data.vendor then
			if data.atThisVendor then
				tags[#tags + 1] = VENDOR_ICON .. " " .. Color("good", "Buy here")
			elseif data.bankQty == 0 then
				tags[#tags + 1] = VENDOR_ICON .. " " .. Color("muted", "Vendor")
			else
				tags[#tags + 1] = VENDOR_ICON
			end
		end
		if #tags > 0 then left = left .. "  " .. table.concat(tags, " ") end
		row.text:SetText(left)
		if data.buyQty == 0 then
			row.amount:SetText(Color("simulated", "In bank"))
		elseif data.vendor then
			row.amount:SetText(data.cost and ns.Format.Money(data.cost) or Color("muted", "vendor"))
		else
			row.amount:SetText(data.cost and ns.Format.Money(data.cost) or Color("muted", "no price"))
		end
	end
	if GameTooltip:IsOwned(row) then
		if header then GameTooltip:Hide() else rowTooltip(row) end
	end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function clampSize(w, h)
	w = math.max(MIN_WIDTH, math.min(MAX_WIDTH, math.floor((tonumber(w) or STANDALONE_WIDTH) + 0.5)))
	h = math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, math.floor((tonumber(h) or STANDALONE_HEIGHT) + 0.5)))
	return w, h
end

local function saveLayout()
	if not (frame and ns.db) then return end
	local w, h = clampSize(frame:GetWidth(), frame:GetHeight())
	local point, _, relPoint, x, y = frame:GetPoint(1)
	ns.db.shopWindow = {
		w = w,
		h = h,
		point = type(point) == "string" and point or "CENTER",
		rel = type(relPoint) == "string" and relPoint or "CENTER",
		x = type(x) == "number" and x or 0,
		y = type(y) == "number" and y or 0,
	}
end

local function place()
	if not frame then return end
	if frame.SetResizable then frame:SetResizable(true) end
	if grip then grip:Show() end
	local saved = ns.db and ns.db.shopWindow
	local w, h = clampSize(saved and saved.w, saved and saved.h)
	frame:SetSize(w, h)
	frame:ClearAllPoints()
	if saved and type(saved.point) == "string" and type(saved.x) == "number" and type(saved.y) == "number" then
		frame:SetPoint(saved.point, UIParent, saved.rel or saved.point, saved.x, saved.y)
	else
		frame:SetPoint("CENTER")
	end
end

---------------------------------------------------------------------------
-- Which auction house modes Craftonomics handles
---------------------------------------------------------------------------

-- Whether a mode is enabled at the auction house (all five modes live on
-- Craftonomics' side tab; kept for compatibility with callers querying a mode).
local function tabShown(key)
	if key == "shop" then
		return (ns.Shopping.ListTarget() or (ns.UsesOwn("listAddon") and "own")) == "own"
	elseif key == "sell" then
		return ns.UsesOwn("ahSell")
	elseif key == "prices" then
		return ns.UsesOwn("ahPrice") or ns.db.provider == "own"
	end
	return TAB_LABELS[key] ~= nil
end
ShoppingList.TabShown = tabShown

-- Draws every list that has something on it, and the total.
function ShoppingList.Refresh()
	if ns.AHTabs and ns.AHTabs.Refresh then ns.AHTabs.Refresh() end
	if not (frame and frame:IsShown()) then return end
	local rows, total, unpriced = {}, 0, 0
	local itemCount, vendorCount, bankCount = 0, 0, 0
	unnamed = nil
	for _, list in ipairs(ns.Shopping.OwnLists()) do
		rows[#rows + 1] = { header = true, name = list.name, count = #list.items }
		for index, item in ipairs(list.items) do
			if not ns.Format.ItemName(item.itemID) then unnamed = item.itemID end
			local isOutput = ns.Shopping and ns.Shopping.IsOutput and ns.Shopping.IsOutput(list.name, item.itemID) or false
			local inBank = (not isOutput and not ns.Model.CRAFTS_FROM_BANK) and select(2, ns.Model.InBags(item.itemID)) or 0
			local bankQty = math.min(inBank, item.qty)
			local buyQty = isOutput and 0 or (item.qty - bankQty)
			local vendor = buyQty > 0 and ns.Prices.BuysAtVendor(item.itemID) or false
			local atThisVendor = (atMerchant and vendor and merchantItems[item.itemID] ~= nil) or false
			local atThisBank = (atBank and bankQty > 0) or false
			local cost = nil
			itemCount = itemCount + 1
			if bankQty > 0 then bankCount = bankCount + 1 end
			if vendor then vendorCount = vendorCount + 1 end
			if buyQty > 0 then
				local price = ns.Prices.Buy(item.itemID)
				cost = price and price * buyQty
				if cost then total = total + cost else unpriced = unpriced + 1 end
			elseif isOutput then
				cost = ns.Prices.Sale(nil, item.itemID)
			end
			rows[#rows + 1] = {
				listName = list.name, itemID = item.itemID, qty = item.qty, isOutput = isOutput,
				bankQty = bankQty, buyQty = buyQty, vendor = vendor, atThisVendor = atThisVendor,
				atThisBank = atThisBank, cost = cost, stripe = index % 2 == 0,
			}
		end
	end
	scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	empty:SetShown(#rows == 0)
	local text = ""
	if total > 0 then
		text = "Total: " .. ns.Format.Money(total)
		if unpriced > 0 then text = text .. Color("muted", format("  (%d with no price)", unpriced)) end
	elseif itemCount > 0 and unpriced == 0 then
		text = Color("simulated", "All in bank")
	end
	footer:SetText(text)
	if footerRight then
		local parts = {}
		if itemCount > 0 then parts[#parts + 1] = format("%d item%s", itemCount, itemCount == 1 and "" or "s") end
		if vendorCount > 0 then parts[#parts + 1] = format("%d vendor", vendorCount) end
		if bankCount > 0 then parts[#parts + 1] = format("%d bank", bankCount) end
		footerRight:SetText(#parts > 0 and Color("muted", table.concat(parts, "  ·  ")) or "")
	end
	-- A name is still loading: look again soon, whether or not the game says it arrived.
	if not unnamed then
		nameLooks = 0
	elseif not nameLookDue and nameLooks < NAME_TRIES then
		nameLookDue = true
		nameLooks = nameLooks + 1
		C_Timer.After(NAME_RETRY, function()
			nameLookDue = false
			ShoppingList.Refresh()
		end)
	end
end

local function create()
	frame = ns.UI.CreateWindow("CraftonomicsShoppingList", TAB_LABELS.shop, STANDALONE_WIDTH, STANDALONE_HEIGHT, {
		minWidth = MIN_WIDTH, minHeight = MIN_HEIGHT, maxWidth = MAX_WIDTH, maxHeight = MAX_HEIGHT,
		onDragStart = function(self)
			self:StartMoving()
		end,
		onDragStop = function(self)
			self:StopMovingOrSizing()
			saveLayout()
		end,
	})
	frame.Inset:ClearAllPoints()
	frame.Inset:SetPoint("TOPLEFT", SIDE - 4, -INSET_TOP)
	frame.Inset:SetPoint("BOTTOMRIGHT", -(SIDE - 4), INSET_BOTTOM)

	local shop = CreateFrame("Frame", nil, frame)
	shop:SetAllPoints()
	scrollBox = ns.UI.CreateScrollList(
		shop, ROW_HEIGHT, drawRow, frame.Inset, INSET_PAD, INSET_PAD, INSET_PAD, SCROLLBAR_ROOM)

	empty = shop:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	empty:SetPoint("CENTER", scrollBox, "CENTER")
	empty:SetWidth(STANDALONE_WIDTH - 80)
	empty:SetText(EMPTY_TEXT)

	local footerRule = shop:CreateTexture(nil, "ARTWORK")
	footerRule:SetPoint("BOTTOMLEFT", SIDE, INSET_BOTTOM - 2)
	footerRule:SetPoint("BOTTOMRIGHT", -SIDE, INSET_BOTTOM - 2)
	footerRule:SetHeight(1)
	footerRule:SetColorTexture(0.66, 0.55, 0.32, 0.35)

	footer = shop:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	footer:SetPoint("BOTTOMLEFT", SIDE + 4, 10)

	footerRight = shop:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	footerRight:SetPoint("BOTTOMRIGHT", -24, 10)
	footerRight:SetJustifyH("RIGHT")

	grip = CreateFrame("Button", nil, frame)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -3, 3)
	grip:SetNormalTexture(RESIZE_UP)
	grip:SetHighlightTexture(RESIZE_HIGHLIGHT)
	grip:SetPushedTexture(RESIZE_DOWN)
	grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
	grip:SetScript("OnMouseUp", function()
		frame:StopMovingOrSizing()
		saveLayout()
	end)

	frame:SetScript("OnSizeChanged", function(self)
		if empty then empty:SetWidth(math.max(180, self:GetWidth() - 80)) end
	end)

	-- Item names arrive from the server after first use; many can arrive at once.
	local namesDue = false
	frame:SetScript("OnEvent", function()
		if namesDue then return end
		namesDue = true
		C_Timer.After(NAMES_WAIT, function()
			namesDue = false
			ShoppingList.Refresh()
		end)
	end)
	frame:SetScript("OnShow", function(self)
		self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	end)
	frame:SetScript("OnHide", function(self)
		self:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
		openedByMerchant = false
		openedByBank = false
		nameLooks = 0
		scrollBox:SetDataProvider(CreateDataProvider({}))
		GameTooltip:Hide()
	end)
end

-- Opens Craftonomics' side tab on `key` at the auction house, or opens the
-- standalone Shopping list window away from the auction house (and at vendors
-- or banks).
function ShoppingList.Show(key)
	-- A menu passes its own things here, so only a mode name counts.
	key = (atAuctionHouse and TAB_LABELS[key]) and key or "shop"
	if atAuctionHouse then
		if ns.AHTabs and ns.AHTabs.IsActive and ns.AHTabs.IsActive() then
			if frame and frame:IsShown() then frame:Hide() end
			ns.AHTabs.Select(key)
			return
		end
		if key ~= "shop" then
			ns.Shopping.Say(format("Switch to Blizzard's auction house window to use the %s tab.", TAB_LABELS[key]))
			return
		end
	end
	if not frame then create() end
	place()
	frame:SetTitle(TAB_LABELS.shop)
	frame:Show()
	ShoppingList.Refresh()
end

function ShoppingList.IsShown()
	return frame ~= nil and frame:IsShown()
end

-- An option changed: sync the embedded AH tab when at the auction house, or
-- redraw the standalone shopping list when away from it.
function ShoppingList.OptionsChanged()
	if not atAuctionHouse then
		if frame and frame:IsShown() then ShoppingList.Refresh() end
		return
	end
	if ns.AHTabs and ns.AHTabs.Sync then ns.AHTabs.Sync() end
	if ns.AHTabs and ns.AHTabs.IsActive and ns.AHTabs.IsActive() then
		if frame and frame:IsShown() then frame:Hide() end
	end
end

-- Opens the embedded AH mode (or standalone Shopping list away from the AH),
-- or closes it when that mode/window is already showing.
function ShoppingList.Toggle(key)
	key = TAB_LABELS[key] and key or "shop"
	if key ~= "shop" and not atAuctionHouse then
		ns.Shopping.Say(format("Open the auction house to use the %s tab.", TAB_LABELS[key]))
		return
	end
	if atAuctionHouse then
		if ns.AHTabs and ns.AHTabs.IsActive and ns.AHTabs.IsActive() then
			if frame and frame:IsShown() then frame:Hide() end
			if ns.AHTabs.ActiveMode and ns.AHTabs.ActiveMode() == key then
				ns.AHTabs.HideActive()
			else
				ns.AHTabs.Select(key)
			end
			return
		end
		if key ~= "shop" then
			ns.Shopping.Say(format("Switch to Blizzard's auction house window to use the %s tab.", TAB_LABELS[key]))
			return
		end
	end
	if frame and frame:IsShown() then frame:Hide() else ShoppingList.Show("shop") end
end

-- Materials were just added: refresh the embedded AH tab when open, or print
-- the one-time /crafto shop hint away from the auction house.
function ShoppingList.Added()
	if atAuctionHouse then
		if ns.AHTabs and ns.AHTabs.IsActive and ns.AHTabs.IsActive() then
			if ns.AHTabs.Refresh then ns.AHTabs.Refresh() end
		elseif frame and frame:IsShown() then
			ShoppingList.Refresh()
		end
		return
	end
	if frame and frame:IsShown() then return end
	if not hinted then
		hinted = true
		ns.Shopping.Say(Color("muted", "/crafto shop shows your shopping list. At the auction house it's on the Craftonomics tab."))
	end
end

---------------------------------------------------------------------------
-- The auction house opening and closing
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("ITEM_KEY_ITEM_INFO_RECEIVED")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_UPDATE")
events:RegisterEvent("MERCHANT_CLOSED")
events:RegisterEvent("BANKFRAME_OPENED")
events:RegisterEvent("BANKFRAME_CLOSED")
events:SetScript("OnEvent", function(_, event, itemID)
	if event == "AUCTION_HOUSE_SHOW" then
		atAuctionHouse = true
		-- A moment later: the auction house window itself is opening on this event.
		C_Timer.After(0, function()
			if not atAuctionHouse then return end
			if ns.AHTabs and ns.AHTabs.Sync then ns.AHTabs.Sync() end
			if ns.AHTabs and ns.AHTabs.IsActive and ns.AHTabs.IsActive() then
				if frame and frame:IsShown() then frame:Hide() end
				if ns.db.auctionWindow and ns.Shopping.ListTarget() == "own" and ns.Shopping.OwnHasItems() then
					ns.AHTabs.Select("shop")
				end
			end
		end)
	elseif event == "AUCTION_HOUSE_CLOSED" then
		atAuctionHouse, pending = false, nil
		closeDirectBuy()
		if frame and frame:IsShown() then
			ShoppingList.Refresh()
		end
	elseif event == "MERCHANT_SHOW" then
		atMerchant = true
		scanMerchant()
		C_Timer.After(0, function()
			if not atMerchant then return end
			scanMerchant()
			if frame and frame:IsShown() then
				ShoppingList.Refresh()
			elseif not atAuctionHouse and ns.Shopping.ListTarget() == "own" and merchantHasVendorItem() then
				openedByMerchant = true
				ShoppingList.Show("shop")
			end
		end)
	elseif event == "MERCHANT_UPDATE" then
		if atMerchant then
			scanMerchant()
			if frame and frame:IsShown() then ShoppingList.Refresh() end
		end
	elseif event == "MERCHANT_CLOSED" then
		atMerchant = false
		wipe(merchantItems)
		if frame and frame:IsShown() then
			if openedByMerchant then frame:Hide() else ShoppingList.Refresh() end
		end
	elseif event == "BANKFRAME_OPENED" then
		atBank = true
		C_Timer.After(0, function()
			if not atBank then return end
			if frame and frame:IsShown() then
				ShoppingList.Refresh()
			elseif not atAuctionHouse and ns.Shopping.ListTarget() == "own" and hasBankItem() then
				openedByBank = true
				ShoppingList.Show("shop")
			end
		end)
	elseif event == "BANKFRAME_CLOSED" then
		atBank = false
		if frame and frame:IsShown() then
			if openedByBank then frame:Hide() else ShoppingList.Refresh() end
		end
	elseif pending and pending.itemID == itemID then
		local waiting = pending
		pending = nil
		search(waiting.itemID, waiting.qty, waiting.itemKey)
	end
end)
