-- Craftonomics: its auction house window, and the Shopping list tab in it (the
-- list itself is in Shopping.lua). The Sell and My auctions tabs are in Sell.lua
-- and Auctions.lua. The window opens beside the auction house, and from the
-- minimap button's menu, the Shopping list menus or /craftonomics shop, and a side
-- button on the auction house window opens and closes it there. Away from
-- the auction house it's only the shopping list: the other tabs need the auction
-- house, so they and /craftonomics sell, auctions and prices wait for it. A click on a
-- material shows it at the auction house, with the amount still to buy filled in.
local _, ns = ...

local ShoppingList = {}
ns.ShoppingList = ShoppingList

local format = string.format
local Color = ns.Color
local BANK_ICON = "|TInterface\\Minimap\\Tracking\\Banker:14|t"
local VENDOR_ICON = "|TInterface\\GossipFrame\\VendorGossipIcon:14|t"

local WIDTH, HEIGHT = 468, 558
local STANDALONE_WIDTH, STANDALONE_HEIGHT = 400, 440
local MIN_WIDTH, MIN_HEIGHT = 300, 220
local MAX_WIDTH, MAX_HEIGHT = 700, 820
local RESIZE_UP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up"
local RESIZE_HIGHLIGHT = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight"
local RESIZE_DOWN = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down"
-- The tabs, in order, and the window's title on each.
local TAB_KEYS = { "shop", "sell", "auctions", "prices" }
local TAB_LABELS = { shop = "Shopping list", sell = "Sell", auctions = "My auctions", prices = "Craftonomics" }
-- Where each tab but the shopping list is made (ns.Sell.Create...).
local TAB_MODULES = { sell = "Sell", auctions = "Auctions", prices = "PricesTab" }
local TAB_PADDING = 16   -- room beside a tab's label, so it's never cut short
local TAB_GAP = 3        -- between two tabs, as the game's own
local SIDE = 10          -- window edge to the list's frame
local INSET_TOP = 26     -- under the title bar
local INSET_BOTTOM = 34  -- room for the footer
local INSET_PAD = 4      -- list frame to the rows
local SCROLLBAR_ROOM = 22
local ROW_HEIGHT = 26
local DOCK_GAP = 4       -- between the auction house (or its side buttons) and the window
-- The side button on the auction house window: its icon (the addon's logo), where
-- the first side button sits on the window's right edge (other addons put theirs
-- there too), and the gap under the one above.
local SIDE_ICON = "Interface\\AddOns\\Craftonomics\\Media\\logo"
local SIDE_X, SIDE_Y = -2, -52
local SIDE_GAP = 2
local SIDE_ICON_SIZE = 24 -- on Retail, where the icon doesn't fill the button
local SIDE_RECHECK = 0.5 -- seconds after the auction house opens: other addons' side buttons are up by then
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
-- The tab that's showing, and each tab's frame once it has been opened.
local tab, panels = "shop", {}
-- Whether the auction house or a vendor is open, whether it opened the window
-- (so closing it closes the window too), and whether the window sits beside the AH.
local atAuctionHouse, openedByAuctionHouse, docked = false, false, false
local atMerchant, openedByMerchant, merchantItems = false, false, {}
local atBank, openedByBank = false, false
-- The chat hint on how to open the window: once a session.
local hinted = false
-- The side button on the game's auction house window, once that window has
-- opened, and why making it failed, if it did (it isn't tried again).
local sideTab, sideFailed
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
	if sideFailed then ns.Shopping.Say("Testing: the auction house side button couldn't be made: " .. sideFailed) end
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

local function playerBags()
	local BagIndex = Enum and Enum.BagIndex or {}
	local numBags = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or _G.NUM_BAG_SLOTS or 4
	local bags = { BagIndex.Backpack or 0 }
	for i = 1, numBags do bags[#bags + 1] = BagIndex["Bag_" .. i] or i end
	if BagIndex.ReagentBag then bags[#bags + 1] = BagIndex.ReagentBag end
	return bags
end

local function bankBags()
	local BagIndex = Enum and Enum.BagIndex or {}
	local numBags = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or _G.NUM_BAG_SLOTS or 4
	local bags = {}
	for i = 1, 10 do
		local id = BagIndex["CharacterBankTab_" .. i]
		if id then bags[#bags + 1] = id end
	end
	if #bags == 0 then
		bags[1] = BagIndex.Bank or _G.BANK_CONTAINER or -1
		for i = 1, _G.NUM_BANKBAGSLOTS or 6 do
			bags[#bags + 1] = BagIndex["BankBag_" .. i] or (numBags + i)
		end
		if BagIndex.Reagentbank then bags[#bags + 1] = BagIndex.Reagentbank end
	end
	return bags
end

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

local function buyFromMerchant(itemID, qty)
	if not (atMerchant and BuyMerchantItem) then return end
	local entry = merchantItems[itemID]
	if not entry or qty <= 0 then return end
	local remaining = qty
	if entry.numAvailable and entry.numAvailable > 0 then
		remaining = math.min(remaining, entry.numAvailable * entry.stackCount)
	end
	while remaining > 0 do
		local chunk = math.min(remaining, entry.maxStack)
		BuyMerchantItem(entry.index, chunk)
		remaining = remaining - chunk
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
		if link then HandleModifiedItemClick(link) end
	elseif data.isOutput then
		search(data.itemID, 1)
	elseif data.atThisBank then
		withdrawFromBank(data.itemID, data.bankQty)
	elseif data.buyQty == 0 then
		return
	elseif data.vendor then
		if data.atThisVendor then buyFromMerchant(data.itemID, data.buyQty) end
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
	if not (frame and ns.db) or atAuctionHouse then return end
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

local function applyResizeMode()
	if not frame then return end
	if atAuctionHouse then
		if frame.SetResizable then frame:SetResizable(false) end
		if grip then grip:Hide() end
		frame:SetSize(WIDTH, HEIGHT)
		return
	end
	if frame.SetResizable then frame:SetResizable(true) end
	if grip then grip:Show() end
	local saved = ns.db and ns.db.shopWindow
	local w, h = clampSize(saved and saved.w, saved and saved.h)
	frame:SetSize(w, h)
	if not docked then
		frame:ClearAllPoints()
		if saved and type(saved.point) == "string" and type(saved.x) == "number" and type(saved.y) == "number" then
			frame:SetPoint(saved.point, UIParent, saved.rel or saved.point, saved.x, saved.y)
		else
			frame:SetPoint("CENTER")
		end
	end
end

-- Beside the auction house while it's open, past its side buttons, else in the
-- middle of the screen (or saved standalone position) until you drag it.
local function place()
	local auctionHouse = atAuctionHouse and auctionFrame()
	if auctionHouse and not docked then
		docked = true
		frame:ClearAllPoints()
		local side = sideTab and sideTab:IsShown() and (sideTab:GetWidth() + SIDE_X) or 0
		frame:SetPoint("TOPLEFT", auctionHouse, "TOPRIGHT", side + DOCK_GAP, 0)
	elseif docked and not auctionHouse then
		docked = false
	end
	applyResizeMode()
end

---------------------------------------------------------------------------
-- Which tabs are there
---------------------------------------------------------------------------

-- Whether a tab is there at the auction house: the ones for the parts of it that
-- Craftonomics does (see ns.UsesOwn). A shopping list of Craftonomics' that
-- still has something on it doesn't keep its tab: away from the auction house
-- the minimap button's menu still opens it.
local TAB_PARTS = { sell = "ahSell", auctions = "ahCancel" }
local function tabShown(key)
	if key == "shop" then
		return (ns.Shopping.ListTarget() or (ns.UsesOwn("listAddon") and "own")) == "own"
	elseif key == "prices" then
		-- Also when Craftonomics' scan is the only price addon picked.
		return ns.UsesOwn("ahPrice") or ns.db.provider == "own"
	end
	return ns.UsesOwn(TAB_PARTS[key])
end
ShoppingList.TabShown = tabShown

-- The first tab that's there, or nil when Auctionator does everything.
local function firstTab()
	for _, key in ipairs(TAB_KEYS) do
		if tabShown(key) then return key end
	end
end

-- Which setting a tab that isn't there waits for, as the options name it.
local TAB_OPTIONS = { shop = "Shop with", sell = "Sell with", auctions = "Cancel with", prices = "Price with" }

---------------------------------------------------------------------------
-- The side button on the auction house window
---------------------------------------------------------------------------
-- Other addons (All The Things) put their side buttons in the same place, and
-- share a frame for it, AuctionHouseFrameTabSideBar: its Tabs lists the buttons
-- top to bottom, and selTab is the one whose window is open. Craftonomics' joins
-- it when it's there, so the buttons stack and only one window is open at a time.
-- It's another addon's arrangement, so every step into it is guarded.

-- The shared frame and this button's place in its list, when another addon made it.
local function sideBar()
	local bar = AuctionHouseFrameTabSideBar
	if type(bar) == "table" and type(bar.Tabs) == "table" then return bar, tIndexOf(bar.Tabs, sideTab) end
end

-- Lights the button or not, and puts the logo back on it. Retail's side buttons
-- blank their icon and its size whenever they're lit or unlit; WoW Forever's
-- keep it, and can make it fill the button.
local function lightSideTab(tab, lit)
	tab:SetChecked(lit)
	tab.Icon:SetTexture(SIDE_ICON)
	if tab.SetFillToInterior then
		tab:SetFillToInterior(true)
	else
		tab.Icon:SetSize(SIDE_ICON_SIZE, SIDE_ICON_SIZE)
	end
end

-- The button is lit while the window is open. With the shared frame, the other
-- addon's window closes when this one opens, as this one does for it.
local function syncSideTab()
	if not sideTab then return end
	local open = frame ~= nil and frame:IsShown() and atAuctionHouse
	lightSideTab(sideTab, open)
	pcall(function()
		local bar, mine = sideBar()
		if not (bar and mine) then return end
		if open then
			local other = bar.Tabs[bar.selTab or 0]
			if other and other ~= sideTab then other:GetScript("OnMouseUp")(other) end
			bar.selTab = mine
		elseif bar.selTab == mine then
			bar.selTab = 0
		end
	end)
end

local function sideTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText("Craftonomics")
	GameTooltip:AddLine("Your shopping list, selling, your auctions and the price scan.", 1, 1, 1, true)
	GameTooltip:Show()
end

-- Makes the button. It only becomes the side button once all of it is made, so
-- a step that fails (the game's side buttons differ between its versions) leaves
-- no half-made button on screen.
local function createSideTab(auctionHouse)
	local tab = CreateFrame("Frame", nil, auctionHouse, "LargeSideTabButtonTemplate")
	tab:Hide()
	tab.tooltipText = "Craftonomics" -- what the game's own tooltip for it reads
	lightSideTab(tab, false)
	tab:SetCustomOnMouseUpHandler(function(_, button, upInside)
		-- Another addon's side button asks this way for the window to close, for its own to open.
		if button == nil then
			if frame then frame:Hide() end
			return
		end
		if button ~= "LeftButton" or upInside == false then return end
		if frame and frame:IsShown() then
			frame:Hide()
		else
			openedByAuctionHouse = true
			ShoppingList.Show(ns.db.auctionTab)
		end
	end)
	tab:SetScript("OnEnter", sideTooltip)
	tab:SetScript("OnLeave", GameTooltip_Hide)
	sideTab = tab
end

-- Makes the button the first time, and puts it under the other addons' buttons,
-- or in the first place when there are none.
local function placeSideTab()
	local auctionHouse = AuctionHouseFrame
	if not (auctionHouse and atAuctionHouse) then return end
	-- With Auctionator doing everything or tabs embedded in AuctionHouseFrame,
	-- there is no separate side window for this button to open.
	if not firstTab() or (ns.db and ns.db.embedAHTabs) then
		if sideTab then sideTab:Hide() end
		return
	end
	if not sideTab then
		if sideFailed then return end
		local ok, problem = pcall(createSideTab, auctionHouse)
		if not ok or not sideTab then
			sideFailed = tostring(problem)
			return
		end
	end
	local parent, above = auctionHouse, nil
	pcall(function()
		local bar, mine = sideBar()
		if not bar then return end
		if not mine then
			bar.Tabs[#bar.Tabs + 1] = sideTab
			mine = #bar.Tabs
		end
		parent, above = bar, bar.Tabs[mine - 1]
	end)
	sideTab:SetParent(parent)
	sideTab:ClearAllPoints()
	if above then
		sideTab:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -SIDE_GAP)
	else
		sideTab:SetPoint("TOPLEFT", parent, "TOPRIGHT", SIDE_X, SIDE_Y)
	end
	sideTab:Show()
	syncSideTab()
end

-- Draws every list that has something on it, and the total.
function ShoppingList.Refresh()
	if ns.AHTabs and ns.AHTabs.Refresh then ns.AHTabs.Refresh() end
	if not (frame and frame:IsShown()) or tab ~= "shop" then return end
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

-- Shows one tab's frame, making it the first time. Away from the auction house
-- Sell and My auctions say to open it. At the auction house a tab that isn't
-- there gives way to the first one that is, and with none the window closes.
local function setTab(key)
	if atAuctionHouse and not tabShown(key) then
		key = firstTab()
		if not key then
			frame:Hide()
			return
		end
	end
	tab = key
	-- Away from the auction house it's always the shopping list, which isn't a choice to remember.
	if atAuctionHouse then
		ns.db.auctionTab = key
		-- On any tab: putting an item up for sale switches to Sell.
		if tabShown("sell") then ns.Sell.Follow() end
	end
	local moduleName = TAB_MODULES[key]
	if moduleName then
		local mod = ns[moduleName]
		if mod.Attach then
			panels[key] = mod.Attach(frame, WIDTH, HEIGHT, false)
		elseif not panels[key] then
			panels[key] = mod.Create(frame, WIDTH, HEIGHT)
		end
	end
	for name, panel in pairs(panels) do panel:SetShown(name == key) end
	frame.Inset:SetShown(key == "shop")
	local title = TAB_LABELS[key]
	if atAuctionHouse and ns.AuctionSearch and ns.AuctionSearch.IsNeutral and ns.AuctionSearch.IsNeutral() then
		title = title .. "  " .. Color("missing", "Neutral AH (15% cut)")
	end
	frame:SetTitle(title)
	PanelTemplates_SetTab(frame, tIndexOf(TAB_KEYS, key))
	-- The selected tab's label uses another font, so every tab measures again.
	local last
	for index, button in ipairs(frame.Tabs) do
		PanelTemplates_TabResize(button, TAB_PADDING)
		-- The other tabs all need the auction house, so there's nothing to switch to away from it.
		local shown = atAuctionHouse and tabShown(TAB_KEYS[index])
		button:SetShown(shown)
		-- The ones that are there sit side by side, as the game spaces its own.
		button:ClearAllPoints()
		if shown then
			if last then
				button:SetPoint("TOPLEFT", last, "TOPRIGHT", TAB_GAP, 0)
			else
				button:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 12, 2)
			end
			last = button
		end
	end
	ShoppingList.Refresh()
end

local function createTabs()
	for index, key in ipairs(TAB_KEYS) do
		local button = CreateFrame("Button", nil, frame, "PanelTabButtonTemplate")
		button:SetID(index)
		button:SetText(TAB_LABELS[key])
		button:SetNormalFontObject("GameFontNormal")
		button:SetHighlightFontObject("GameFontHighlight")
		button:SetDisabledFontObject("GameFontHighlight")
		button:SetScript("OnClick", function() setTab(key) end)
		PanelTemplates_TabResize(button, TAB_PADDING)
	end
	frame.Tabs[1]:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 12, 2)
	PanelTemplates_SetNumTabs(frame, #TAB_KEYS) -- setTab places them again, without the ones that aren't there
end

local function create()
	frame = CreateFrame("Frame", "CraftonomicsShoppingList", UIParent, "ButtonFrameTemplate")
	ButtonFrameTemplate_HidePortrait(frame)
	ns.StyleWindow(frame)
	frame:SetTitle(TAB_LABELS.shop)
	frame:SetSize(WIDTH, HEIGHT)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetMovable(true)
	if frame.SetResizable then frame:SetResizable(true) end
	if frame.SetResizeBounds then
		frame:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT)
	else
		if frame.SetMinResize then frame:SetMinResize(MIN_WIDTH, MIN_HEIGHT) end
		if frame.SetMaxResize then frame:SetMaxResize(MAX_WIDTH, MAX_HEIGHT) end
	end
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self)
		docked = false -- dragged away from the auction house: it stays where you put it
		self:StartMoving()
	end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		saveLayout()
	end)
	frame:Hide()
	tinsert(UISpecialFrames, "CraftonomicsShoppingList")
	frame.Inset:ClearAllPoints()
	frame.Inset:SetPoint("TOPLEFT", SIDE - 4, -INSET_TOP)
	frame.Inset:SetPoint("BOTTOMRIGHT", -(SIDE - 4), INSET_BOTTOM)

	-- The Shopping list tab: everything on it sits in one frame, shown with the tab.
	local shop = CreateFrame("Frame", nil, frame)
	shop:SetAllPoints()
	panels.shop = shop
	scrollBox = CreateFrame("Frame", nil, shop, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", frame.Inset, "TOPLEFT", INSET_PAD, -INSET_PAD)
	scrollBox:SetPoint("BOTTOMRIGHT", frame.Inset, "BOTTOMRIGHT", -SCROLLBAR_ROOM, INSET_PAD)
	local scrollBar = CreateFrame("EventFrame", nil, shop, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(ROW_HEIGHT)
	view:SetElementInitializer("Button", drawRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

	empty = shop:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	empty:SetPoint("CENTER", scrollBox, "CENTER")
	empty:SetWidth(WIDTH - 80)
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
	grip:SetScript("OnMouseDown", function()
		if not atAuctionHouse then frame:StartSizing("BOTTOMRIGHT") end
	end)
	grip:SetScript("OnMouseUp", function()
		frame:StopMovingOrSizing()
		saveLayout()
	end)

	frame:SetScript("OnSizeChanged", function(self)
		if empty then empty:SetWidth(math.max(180, self:GetWidth() - 80)) end
	end)

	createTabs()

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
		syncSideTab()
	end)
	frame:SetScript("OnHide", function(self)
		self:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
		openedByAuctionHouse = false
		openedByMerchant = false
		openedByBank = false
		nameLooks = 0
		scrollBox:SetDataProvider(CreateDataProvider({}))
		GameTooltip:Hide()
		syncSideTab()
	end)
end

-- Opens the window on a tab: "shop" (when none is named), "sell", "auctions" or
-- "prices". Away from the auction house it's always the shopping list.
function ShoppingList.Show(key)
	-- A menu passes its own things here, so only a tab's name counts.
	key = (atAuctionHouse and TAB_LABELS[key]) and key or "shop"
	if atAuctionHouse and not firstTab() then
		ns.Shopping.Say(format("Craftonomics' auction house window is off: %s is set to Auctionator in the options.",
			ns.AH_LABEL))
		return
	end
	if atAuctionHouse and ns.AHTabs and ns.AHTabs.IsActive and ns.AHTabs.IsActive() then
		if frame and frame:IsShown() then frame:Hide() end
		if ns.AHTabs.Select(key) then return end
	end
	if not frame then create() end
	place()
	frame:Show()
	setTab(key)
end

function ShoppingList.IsShown()
	return frame ~= nil and frame:IsShown()
end

-- An option changed: the tabs and the side button follow what Craftonomics does
-- at the auction house now.
function ShoppingList.OptionsChanged()
	if not atAuctionHouse then
		if frame and frame:IsShown() then ShoppingList.Refresh() end
		return
	end
	if ns.AHTabs and ns.AHTabs.Sync then ns.AHTabs.Sync() end
	if ns.AHTabs and ns.AHTabs.IsActive and ns.AHTabs.IsActive() then
		if frame and frame:IsShown() then frame:Hide() end
		if sideTab then sideTab:Hide() end
		return
	end
	placeSideTab()
	if frame and frame:IsShown() then setTab(tab) end
end

-- Opens the window on that tab, or closes it when that tab is already showing.
function ShoppingList.Toggle(key)
	key = TAB_LABELS[key] and key or "shop"
	if key ~= "shop" and not atAuctionHouse then
		ns.Shopping.Say(format("Open the auction house to use the %s tab.", TAB_LABELS[key]))
		return
	end
	if atAuctionHouse and not tabShown(key) then
		ns.Shopping.Say(format("The %s tab is off: %s is set to Auctionator in the options.", TAB_LABELS[key],
			TAB_OPTIONS[key]))
		return
	end
	if atAuctionHouse and ns.AHTabs and ns.AHTabs.IsActive and ns.AHTabs.IsActive() then
		if frame and frame:IsShown() then frame:Hide() end
		ns.AHTabs.Select(key)
		return
	end
	if frame and frame:IsShown() and tab == key then frame:Hide() else ShoppingList.Show(key) end
end

-- Materials were just added: at the auction house the window opens for them.
-- Elsewhere, chat says once how to open it.
function ShoppingList.Added()
	if atAuctionHouse and ns.AHTabs and ns.AHTabs.IsActive and ns.AHTabs.IsActive() then
		if ns.AHTabs.Refresh then ns.AHTabs.Refresh() end
		return
	end
	if frame and frame:IsShown() then return end
	if atAuctionHouse then
		openedByAuctionHouse = true
		ShoppingList.Show()
	elseif not hinted then
		hinted = true
		ns.Shopping.Say(Color("muted", "/crafto shop shows your shopping list. It opens by itself at the auction house."))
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
				if sideTab then sideTab:Hide() end
				if ns.db.auctionWindow and ns.Shopping.ListTarget() == "own" and ns.Shopping.OwnHasItems() then
					ns.AHTabs.Select("shop")
				end
				return
			end
			placeSideTab() -- before the window, which docks past it
			if frame and frame:IsShown() then
				place()
				setTab(tab) -- the other tabs are back
			elseif ns.db.auctionWindow and auctionFrame() then
				-- Only beside the game's own window: it doesn't open over another addon's.
				-- With something to buy, the shopping list. With nothing, the window still
				-- opens for selling when that's Craftonomics' part, on the tab you last
				-- used if it's still there.
				if ns.Shopping.ListTarget() == "own" and ns.Shopping.OwnHasItems() then
					openedByAuctionHouse = true
					ShoppingList.Show("shop")
				elseif tabShown("sell") then
					local saved = ns.db.auctionTab
					openedByAuctionHouse = true
					ShoppingList.Show(saved ~= "shop" and tabShown(saved) and saved or "sell")
				end
			end
		end)
		-- Again a moment later: another addon may only now have put its side button up.
		C_Timer.After(SIDE_RECHECK, placeSideTab)
	elseif event == "AUCTION_HOUSE_CLOSED" then
		atAuctionHouse, pending = false, nil
		closeDirectBuy()
		syncSideTab()
		if frame and frame:IsShown() then
			if openedByAuctionHouse then
				frame:Hide()
			else
				-- You opened it yourself: it stays, as only the shopping list.
				place()
				setTab("shop")
			end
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
