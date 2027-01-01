-- Craftonomics: single Craftonomics side tab (with the addon's logo) on
-- Blizzard's AuctionHouseFrame. Always available alongside Blizzard's and
-- Auctionator's bottom tabs, opening a full-width overlay with Shopping,
-- Sell, My auctions, Sniper, and Prices modes across the top.
local _, ns = ...

local AHTabs = {}
ns.AHTabs = AHTabs

local format = string.format
local Color = ns.Color
local Search = ns.AuctionSearch

local SHOP_OWNER = "ahtab_shop"
local SEARCH_ICON = ns.ICONS.SEARCH
local BANK_ICON = ns.IconMarkup(ns.ICONS.BANK, 14)
local VENDOR_ICON = ns.IconMarkup(ns.ICONS.VENDOR, 14)
local INSET_PAD = 4
local SCROLLBAR_ROOM = 22
local LEFT_WIDTH = 266
local LIST_ROW_HEIGHT = 24
local RESULT_ROW_HEIGHT = 26
local HEADER_HEIGHT = 22
local COL_PRICE_W = 136
local COL_MKT_W = 58
local COL_NEED_W = 54
local COL_AVAIL_W = 58
local COL_GAP = 8
local TEMP_SUFFIX = " (temporary)"
local SIDE_ICON = "Interface\\AddOns\\Craftonomics\\Media\\logo"
local SIDE_X, SIDE_Y = -2, -52
local SIDE_GAP = 2
local SIDE_ICON_SIZE = 24
local SIDE_RECHECK = 0.5

local MODE_BAR_TOP = -26
local MODE_BAR_LEFT = 68
local MODE_BAR_HEIGHT = 25
local MODE_BAR_GAP = 4
local MODE_PANE_TOP = -54

local TAB_ORDER = { "shop", "sell", "auctions", "sniper", "prices" }
local TAB_SPECS = {
	shop = { label = "Shopping", title = "Craftonomics - Shopping" },
	sell = { label = "Sell", title = "Craftonomics - Sell" },
	auctions = { label = "My auctions", title = "Craftonomics - My auctions" },
	sniper = { label = "Sniper", title = "Craftonomics - Sniper" },
	prices = { label = "Prices", title = "Craftonomics - Prices" },
}
local TAB_MODULES = { sell = "Sell", auctions = "Auctions", sniper = "Sniper", prices = "PricesTab" }

local mainHolder = nil -- single holder Frame parented to AuctionHouseFrame
local mainButton = nil -- Craftonomics logo side tab on AuctionHouseFrame
local modeUI = { bar = nil, buttons = {}, panes = {}, panels = {}, shown = nil }
local created = false
local recheckDue = false
local activeKey = nil
local shopUI = {}      -- two-pane embedded Shopping tab widgets + state
local backHooked = {}  -- buyFrame -> true once BackButton is hooked
local ahHooked = {}    -- AuctionHouseFrame -> true once Blizzard tabs/SetDisplayMode hooked
local libHooked = {}   -- LibAHTab instance -> true once SetSelected hooked
local returnToShop = false

local BLIZZARD_SUBFRAMES = {
	"SearchBar", "CategoriesList", "BrowseResultsFrame", "WoWTokenResults",
	"CommoditiesBuyFrame", "ItemBuyFrame", "ItemSellFrame", "ItemSellList",
	"CommoditiesSellFrame", "CommoditiesSellList", "WoWTokenSellFrame", "AuctionsFrame",
}
local BLIZZARD_CHROME = { "NineSlice", "PortraitContainer", "TitleContainer", "CloseButton", "DialogOverlay" }

local NESTED_SUBKEYS = { "ItemDisplay", "ItemButton", "PostButton", "ItemList", "ScrollBox", "BuyDisplay", "QuantityInput", "PriceInput" }

local function maxDescendantLevel(frame, depth, seen, ceiling)
	if not (frame and frame.GetFrameLevel) then return 0 end
	seen = seen or {}
	if seen[frame] then return 0 end
	seen[frame] = true
	local own = frame:GetFrameLevel() or 0
	local best = (not ceiling or own < ceiling) and own or 0
	if (depth or 0) >= 6 then return best end
	if frame.GetChildren then
		local children = { frame:GetChildren() }
		for _, child in ipairs(children) do
			if child ~= frame.NineSlice then
				local lv = maxDescendantLevel(child, (depth or 0) + 1, seen, ceiling)
				if lv > best then best = lv end
			end
		end
	end
	for _, key in ipairs(NESTED_SUBKEYS) do
		local child = frame[key]
		if type(child) == "table" and child.GetFrameLevel then
			local lv = maxDescendantLevel(child, (depth or 0) + 1, seen, ceiling)
			if lv > best then best = lv end
		end
	end
	return best
end

-- Picks a FrameLevel above all Blizzard AH content panels and their nested
-- children (such as CommoditiesSellFrame.ItemDisplay and PostButton) while
-- staying strictly below NineSlice, PortraitContainer, TitleContainer,
-- CloseButton, and DialogOverlay so the NPC portrait and frame border stay on top.
local function overlayFrameLevel(ah)
	local base = (ah and ah.GetFrameLevel and ah:GetFrameLevel()) or 1
	local minChrome
	if ah then
		for _, name in ipairs(BLIZZARD_CHROME) do
			local c = ah[name]
			if c and c.GetFrameLevel then
				local lv = c:GetFrameLevel() or 0
				if lv > base + 5 and (not minChrome or lv < minChrome) then
					minChrome = lv
				end
			end
		end
	end
	local maxSub = base
	if ah then
		for _, name in ipairs(BLIZZARD_SUBFRAMES) do
			local sub = ah[name]
			if sub then
				local lv = maxDescendantLevel(sub, 0, nil, minChrome)
				if lv > maxSub then maxSub = lv end
			end
		end
	end
	local level = maxSub + 20
	if minChrome and level > minChrome - 15 then
		level = math.max(maxSub + 2, minChrome - 15)
		if level >= minChrome then level = minChrome - 1 end
	end
	return level
end

local function syncOverlayLevels(holder, ah)
	if not (holder and ah) then return end
	local level = overlayFrameLevel(ah)
	if holder.SetFrameLevel then holder:SetFrameLevel(level) end
	local bar = holder.titleOverlay
	local tc = ah.TitleContainer
	if bar and tc then
		if bar.SetFrameStrata and tc.GetFrameStrata then
			local strata = tc:GetFrameStrata()
			if strata then bar:SetFrameStrata(strata) end
		end
		if bar.SetFrameLevel and tc.GetFrameLevel then
			bar:SetFrameLevel(math.max((tc:GetFrameLevel() or 0) + 10, level + 5))
		end
	end
end

local function applyOverlayChrome(holder, ah)
	if holder.EnableMouse then holder:EnableMouse(true) end
	local bg = holder:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -22)
	bg:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 0, 0)
	if bg.SetAtlas then
		bg:SetAtlas("auctionhouse-background-index", false)
	else
		bg:SetColorTexture(0.09, 0.10, 0.12, 1)
	end
	-- Bottom-right strip to the right of MoneyFrameInset (x > 167) so ItemBuyFrame's
	-- bottom Bid/Buyout controls never peek below holder while keeping gold visible.
	local strip = CreateFrame("Frame", nil, holder)
	if strip.EnableMouse then strip:EnableMouse(true) end
	strip:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 163, 0)
	strip:SetPoint("BOTTOMRIGHT", ah, "BOTTOMRIGHT", -4, 4)
	local sbg = strip:CreateTexture(nil, "BACKGROUND", nil, -8)
	sbg:SetAllPoints()
	if sbg.SetAtlas then
		sbg:SetAtlas("auctionhouse-background-index", false)
	else
		sbg:SetColorTexture(0.09, 0.10, 0.12, 1)
	end
	-- Cover Blizzard's title text with our own overlay instead of calling
	-- AuctionHouseFrame:SetTitle() / UpdateTitle() (which taints AuctionHouseFrame).
	local tc = ah and ah.TitleContainer
	if tc then
		local bar = CreateFrame("Frame", nil, holder)
		-- Keep clear of PortraitContainer on the left (x < 62) and CloseButton on the right.
		bar:SetPoint("TOPLEFT", ah, "TOPLEFT", 62, -3)
		bar:SetPoint("TOPRIGHT", ah, "TOPRIGHT", -30, -3)
		bar:SetHeight(18)
		local tbg = bar:CreateTexture(nil, "BACKGROUND")
		tbg:SetAllPoints()
		tbg:SetColorTexture(0.10, 0.10, 0.11, 1)
		local text = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		text:SetPoint("CENTER", bar, "CENTER", 0, 0)
		bar.text = text
		holder.titleOverlay = bar
	end
	syncOverlayLevels(holder, ah)
end

local function setHolderTitle(holder, title)
	if holder and holder.titleOverlay and holder.titleOverlay.text then
		holder.titleOverlay.text:SetText(title or "")
	end
end

local function hookBuyBackButtons()
	local ah = Search and Search.GameWindow and Search.GameWindow() or AuctionHouseFrame
	if not ah then return end
	for _, buyFrame in ipairs({ ah.CommoditiesBuyFrame, ah.ItemBuyFrame }) do
		if buyFrame and not backHooked[buyFrame] then
			backHooked[buyFrame] = true
			if buyFrame.BackButton and buyFrame.BackButton.HookScript then
				buyFrame.BackButton:HookScript("OnClick", function()
					if not returnToShop then return end
					returnToShop = false
					C_Timer.After(0, function()
						if AHTabs.IsActive() then AHTabs.Select("shop") end
					end)
				end)
			end
			if buyFrame.HookScript then
				buyFrame:HookScript("OnHide", function()
					if not returnToShop then return end
					C_Timer.After(0, function() returnToShop = false end)
				end)
			end
		end
	end
end

---------------------------------------------------------------------------
-- Side tab & taint-free overlay chrome
-- Never calls AuctionHouseFrame:SetDisplayMode(), SetTitle(), UpdateTitle(), or
-- PanelTemplates_* on Blizzard's AuctionHouseFrame.Tabs, and never writes
-- displayMode / selectedTab — so AuctionHouseFrame:OnShow -> OpenAllBags and
-- BankFrame / ContainerFrame:UseContainerItem stay 100% taint-free.
---------------------------------------------------------------------------

local function deselectTabButton(btn)
	local fn = _G.PanelTemplates_DeselectTab
	if fn and btn then fn(btn) end
end

local function lightSideTab(tab, lit)
	if not tab then return end
	if tab.SetChecked then tab:SetChecked(lit == true) end
	if tab.Icon then
		tab.Icon:SetTexture(SIDE_ICON)
		if tab.SetFillToInterior then
			tab:SetFillToInterior(true)
		else
			tab.Icon:SetSize(SIDE_ICON_SIZE, SIDE_ICON_SIZE)
		end
	end
end

local sellStayToken = 0

-- Events on Blizzard's native sell frames that error in Blizzard_AuctionHouseUI
-- (C_Item.GetItemID / GetCurrentItemLevel / GetItemIcon on an emptied bag slot)
-- when Craftonomics posts the item directly without calling ClearPost().
-- Paused via pure C++ UnregisterEvent / RegisterEvent (zero Lua writes, zero taint).
local BLIZZARD_SELL_EVENTS = {
	CommoditiesSellFrame = { "COMMODITY_SEARCH_RESULTS_UPDATED" },
	ItemSellFrame = {
		"ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED",
		"AUCTION_MULTISELL_START", "AUCTION_MULTISELL_UPDATE", "AUCTION_MULTISELL_FAILURE",
	},
}
local pausedSellEvents = {} -- sellFrame -> { [event] = true }

local function sameLocation(a, b)
	if not (a and b and a.GetBagAndSlot and b.GetBagAndSlot) then return false end
	local okA, bagA, slotA = pcall(a.GetBagAndSlot, a)
	local okB, bagB, slotB = pcall(b.GetBagAndSlot, b)
	return okA and okB and bagA ~= nil and bagA == bagB and slotA == slotB
end

local function sellFrameItemStale(sf, postedLoc)
	if not (sf and sf.GetItem) then return false end
	local ok, loc = pcall(sf.GetItem, sf)
	if not (ok and loc) then return false end
	if postedLoc and sameLocation(loc, postedLoc) then return true end
	if loc.IsValid then
		local okV, valid = pcall(loc.IsValid, loc)
		if okV and not valid then return true end
	end
	if C_Item and C_Item.DoesItemExist then
		local okE, exists = pcall(C_Item.DoesItemExist, loc)
		if okE and not exists then return true end
	end
	return false
end

local function pauseBlizzardSellEvents(ah, onlyStale, postedLoc)
	ah = ah or (Search and Search.GameWindow and Search.GameWindow()) or _G.AuctionHouseFrame
	if not ah then return end
	for sellName, evList in pairs(BLIZZARD_SELL_EVENTS) do
		local sf = ah[sellName]
		if sf and sf.UnregisterEvent and (not onlyStale or sellFrameItemStale(sf, postedLoc)) then
			local saved = pausedSellEvents[sf]
			for _, ev in ipairs(evList) do
				local reg = not sf.IsEventRegistered or sf:IsEventRegistered(ev)
				if reg then
					sf:UnregisterEvent(ev)
					if not saved then
						saved = {}
						pausedSellEvents[sf] = saved
					end
					saved[ev] = true
				end
			end
		end
	end
end

local function restoreBlizzardSellEvents(ah)
	ah = ah or (Search and Search.GameWindow and Search.GameWindow()) or _G.AuctionHouseFrame
	if not ah then return end
	for sellName in pairs(BLIZZARD_SELL_EVENTS) do
		local sf = ah[sellName]
		local saved = sf and pausedSellEvents[sf]
		if saved then
			local shown = sf.IsShown and sf:IsShown()
			if not shown then
				pausedSellEvents[sf] = nil
			elseif not sellFrameItemStale(sf) then
				if sf.RegisterEvent then
					for ev in pairs(saved) do sf:RegisterEvent(ev) end
				end
				pausedSellEvents[sf] = nil
			end
		end
	end
end

local function restoreBlizzardTabAlpha(holder)
	local catcher = holder and holder.blizzTabCatcher
	if catcher and catcher.hiddenTarget then
		if catcher.hiddenTarget.SetAlpha then catcher.hiddenTarget:SetAlpha(1) end
		catcher.hiddenTarget = nil
	end
end

local selectCraftonomicsTab, tabEnabled, leaveCurrentMode

local function hideCraftonomicsHolders()
	if ns.TaintTrace then ns.TaintTrace("ahtab:hide:" .. tostring(activeKey)) end
	sellStayToken = sellStayToken + 1
	activeKey = nil
	restoreBlizzardTabAlpha(mainHolder)
	restoreBlizzardSellEvents()
	if mainHolder then mainHolder:Hide() end
	if leaveCurrentMode then leaveCurrentMode() end
	lightSideTab(mainButton, false)
end

-- Blizzard's currently selected AH tab is disabled by PanelTemplates_SelectTab
-- and stays highlighted yellow (with taller active textures extending below the
-- tab) unless deselected. Rather than calling PanelTemplates_DeselectTab on
-- ah.Tabs (which taints AuctionHouseFrame), place our own deselected tab button
-- over Blizzard's selected tab and fade Blizzard's tab to alpha 0 (pure C-side
-- property, no Lua table writes) while a Craftonomics holder is open.
local function syncBlizzardTabCatcher(holder, ah)
	if not (holder and ah) then return end
	restoreBlizzardTabAlpha(holder)
	local tabs = ah.Tabs
	if not tabs then
		tabs = {}
		for _, field in ipairs({ "BuyTab", "SellTab", "AuctionsTab" }) do
			if ah[field] then tabs[#tabs + 1] = ah[field] end
		end
	end
	if #tabs == 0 then return end
	local catcher = holder.blizzTabCatcher
	if not catcher then
		local template = (C_XMLUtil and C_XMLUtil.GetTemplateInfo and C_XMLUtil.GetTemplateInfo("AuctionHouseFrameDisplayModeTabTemplate"))
			and "AuctionHouseFrameDisplayModeTabTemplate" or "PanelTabButtonTemplate"
		catcher = CreateFrame("Button", nil, holder, template)
		if catcher.SetFixedFrameLevel then catcher:SetFixedFrameLevel(true) end
		catcher:SetScript("OnClick", hideCraftonomicsHolders)
		holder.blizzTabCatcher = catcher
	end
	local selectedIdx = _G.PanelTemplates_GetSelectedTab and _G.PanelTemplates_GetSelectedTab(ah) or nil
	local target = selectedIdx and tabs[selectedIdx] or nil
	if not target then
		for _, tab in ipairs(tabs) do
			if tab and (tab.isSelected
				or (tab.MiddleActive and tab.MiddleActive.IsShown and tab.MiddleActive:IsShown())
				or (tab.IsEnabled and not tab:IsEnabled())) then
				target = tab
				break
			end
		end
	end
	if target and (not target.IsShown or target:IsShown()) then
		local label = target.GetText and target:GetText() or ""
		local w = target.GetWidth and target:GetWidth() or 0
		-- Use a deselected sibling tab's height (selected tabs are ~3-4px taller).
		local refH
		for _, tab in ipairs(tabs) do
			if tab ~= target and tab.GetHeight and (tab:GetHeight() or 0) > 0 then
				refH = tab:GetHeight()
				break
			end
		end
		if catcher.SetText then catcher:SetText(label) end
		if w > 0 and _G.PanelTemplates_TabResize then
			_G.PanelTemplates_TabResize(catcher, 0, w)
		elseif w > 0 then
			catcher:SetWidth(w)
		end
		deselectTabButton(catcher)
		if refH then catcher:SetHeight(refH) end
		catcher:ClearAllPoints()
		catcher:SetPoint("TOPLEFT", target, "TOPLEFT", 0, 0)
		if catcher.SetFrameStrata and target.GetFrameStrata then
			local strata = target:GetFrameStrata()
			if strata then catcher:SetFrameStrata(strata) end
		end
		if catcher.SetFrameLevel then
			local lv = math.max((target.GetFrameLevel and target:GetFrameLevel() or 0) + 10,
				(holder.GetFrameLevel and holder:GetFrameLevel() or 0) + 2)
			catcher:SetFrameLevel(lv)
		end
		if target.SetAlpha then
			target:SetAlpha(0)
			catcher.hiddenTarget = target
		end
		catcher:Show()
	else
		catcher:Hide()
	end
end

local function deactivateToBlizzard()
	hideCraftonomicsHolders()
end

local function isSellDisplayMode(mode)
	if type(mode) ~= "table" then return false end
	local dm = _G.AuctionHouseFrameDisplayMode
	if dm and (mode == dm.CommoditiesSell or mode == dm.ItemSell) then return true end
	for _, subName in ipairs(mode) do
		if subName == "CommoditiesSellFrame" or subName == "ItemSellFrame" then return true end
	end
	return false
end

local function blizzardTabHovered(ah)
	if not (ah and ah.Tabs) then return false end
	for _, tab in ipairs(ah.Tabs) do
		if tab and tab.IsMouseOver and tab:IsMouseOver() then return true end
	end
	return false
end

local function raiseActiveOverlay(ah)
	if not (activeKey and mainHolder and mainHolder:IsShown()) then return end
	pauseBlizzardSellEvents(ah, false)
	syncOverlayLevels(mainHolder, ah)
	syncBlizzardTabCatcher(mainHolder, ah)
end

local function ownsSell()
	if ns.UsesOwn then return ns.UsesOwn("ahSell") end
	return ns.db ~= nil and ns.db.ahSell == "own"
end

local function scheduleKeepSell(ah)
	if not (AHTabs.IsActive() and tabEnabled("sell")) then return end
	sellStayToken = sellStayToken + 1
	local token = sellStayToken
	local function keepSell()
		if token ~= sellStayToken or not AHTabs.IsActive() or not tabEnabled("sell") then return end
		if selectCraftonomicsTab then selectCraftonomicsTab("sell") end
		raiseActiveOverlay(ah)
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(0, keepSell)
	else
		keepSell()
	end
end

local function hookBlizzardTabs(ah)
	if not ah or ahHooked[ah] then return end
	ahHooked[ah] = true
	if hooksecurefunc and ah.SetDisplayMode then
		hooksecurefunc(ah, "SetDisplayMode", function(self, mode)
			if ns.TaintTrace then ns.TaintTrace("ahtab:SetDisplayMode active=" .. tostring(activeKey)) end
			if activeKey == nil or mode == nil or #mode == 0 then return end
			-- Right-clicking a bag item while Craftonomics is open fires
			-- SetDisplayMode(CommoditiesSell / ItemSell) from ContainerFrame.
			-- Stay on Craftonomics - Sell only if the player is already on Sell
			-- mode or opted into Craftonomics bag-click selling; otherwise yield
			-- cleanly to Blizzard's Sell tab.
			if isSellDisplayMode(mode) and tabEnabled("sell") and (activeKey == "sell" or ownsSell())
				and not blizzardTabHovered(self) then
				scheduleKeepSell(self)
				return
			end
			deactivateToBlizzard()
		end)
	end
	if ah.Tabs then
		for _, tab in ipairs(ah.Tabs) do
			if tab and tab.HookScript then
				tab:HookScript("OnClick", function()
					if activeKey ~= nil then deactivateToBlizzard() end
				end)
			end
		end
	end
	for _, sellName in ipairs({ "CommoditiesSellFrame", "ItemSellFrame" }) do
		local sf = ah[sellName]
		if sf then
			if hooksecurefunc and sf.SetItem then
				hooksecurefunc(sf, "SetItem", function(_, itemLocation)
					if ns.TaintTrace then ns.TaintTrace("ahtab:" .. sellName .. ".SetItem hasLoc=" .. tostring(itemLocation ~= nil)) end
					-- Right-clicking a bag item calls SetItem(itemLocation): keep or open
					-- Craftonomics - Sell only when already on Craftonomics' Sell mode or
					-- when the player opted into Craftonomics bag-click selling (ahSell == "own").
					-- Otherwise hide Craftonomics' overlay so Blizzard's Sell tab opens cleanly.
					if itemLocation ~= nil and AHTabs.IsActive() and tabEnabled("sell") then
						if activeKey == "sell" or ownsSell() then
							pauseBlizzardSellEvents(ah, false)
							scheduleKeepSell(ah)
							return
						elseif activeKey ~= nil then
							deactivateToBlizzard()
						end
					end
					if activeKey ~= nil then
						pauseBlizzardSellEvents(ah, false)
					elseif not sellFrameItemStale(sf) then
						restoreBlizzardSellEvents(ah)
					end
				end)
			end
			if sf.HookScript then
				sf:HookScript("OnShow", function()
					if activeKey == nil then return end
					pauseBlizzardSellEvents(ah, false)
					raiseActiveOverlay(ah)
					if C_Timer and C_Timer.After then
						C_Timer.After(0, function() raiseActiveOverlay(ah) end)
					end
				end)
				sf:HookScript("OnHide", function()
					pausedSellEvents[sf] = nil
				end)
			end
		end
	end
end

-- Passive coexistence with any other addon using LibAHTab-1-0 (e.g. Auctionator):
-- never creates a bottom tab, only hides Craftonomics when an external bottom tab is clicked.
local function getExternalLibAHTab()
	local libStub = _G.LibStub
	if not libStub then return nil end
	local lib = libStub:GetLibrary("LibAHTab-1-0", true)
	if lib and not libHooked[lib] and hooksecurefunc and lib.SetSelected then
		libHooked[lib] = true
		hooksecurefunc(lib, "SetSelected", function()
			hideCraftonomicsHolders()
		end)
	end
	return lib
end

local function sideBar()
	local bar = _G.AuctionHouseFrameTabSideBar
	if type(bar) == "table" and type(bar.Tabs) == "table" then
		return bar, tIndexOf(bar.Tabs, mainButton)
	end
end

local function placeSideTab()
	if not mainButton then return end
	local ah = Search.GameWindow() or AuctionHouseFrame
	if not (ah and Search.IsOpen()) then
		mainButton:Hide()
		return
	end
	local parent, above = ah, nil
	pcall(function()
		local bar, mine = sideBar()
		if not bar then return end
		if not mine then
			bar.Tabs[#bar.Tabs + 1] = mainButton
			mine = #bar.Tabs
		end
		parent = bar
		for i = mine - 1, 1, -1 do
			local prev = bar.Tabs[i]
			if prev and (not prev.IsShown or prev:IsShown()) then
				above = prev
				break
			end
		end
	end)
	if mainButton.SetParent then mainButton:SetParent(parent) end
	mainButton:ClearAllPoints()
	if above then
		mainButton:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -SIDE_GAP)
	else
		mainButton:SetPoint("TOPLEFT", parent, "TOPRIGHT", SIDE_X, SIDE_Y)
	end
	mainButton:Show()
	lightSideTab(mainButton, mainHolder ~= nil and mainHolder:IsShown())
end

local function tabTitle(key)
	local title = TAB_SPECS[key] and TAB_SPECS[key].title or "Craftonomics"
	if Search and Search.IsNeutral and Search.IsNeutral() then
		title = title .. "  " .. Color("missing", "Neutral AH (15% cut)")
	end
	return title
end

tabEnabled = function(key)
	return TAB_SPECS[key] ~= nil
end

local function isShopShown()
	return activeKey == "shop" and mainHolder ~= nil and mainHolder:IsShown()
		and modeUI.panes.shop ~= nil and modeUI.panes.shop:IsShown()
end

local function firstEnabledMode()
	for _, key in ipairs(TAB_ORDER) do
		if tabEnabled(key) then return key end
	end
	return nil
end

local function preferredMode()
	if activeKey and TAB_SPECS[activeKey] and tabEnabled(activeKey) then return activeKey end
	local saved = ns.db and ns.db.auctionTab
	if saved and TAB_SPECS[saved] and tabEnabled(saved) then return saved end
	return firstEnabledMode()
end

---------------------------------------------------------------------------
-- Embedded two-pane Shopping tab (lists + live AH search & results table)
---------------------------------------------------------------------------

local exact = ns.Format.ExactMoney

local function marketDiffPercent(itemID, livePrice)
	if not (livePrice and livePrice > 0 and ns.Prices and ns.Prices.MarketValue) then return nil end
	local market = ns.Prices.MarketValue("item:" .. itemID, itemID)
	if not (market and market > 0) then return nil end
	return math.floor((livePrice - market) * 100 / market + 0.5)
end

local function formatMarketDiff(diff)
	if diff == nil then return Color("muted", "-") end
	if diff <= -10 then return Color("profit", format("%d%%", diff)) end
	if diff < 0 then return Color("good", format("%d%%", diff)) end
	if diff == 0 then return Color("muted", "0%") end
	if diff <= 15 then return format("+%d%%", diff) end
	return Color("loss", format("+%d%%", diff))
end

local function shortListLabel(name)
	if type(name) == "string" and name:sub(-#TEMP_SUFFIX) == TEMP_SUFFIX then
		return name:sub(1, -#TEMP_SUFFIX - 1), true
	end
	return name, false
end

local function sortResults()
	local rows = shopUI.results or {}
	local col = shopUI.sortCol or "default"
	local asc = shopUI.sortAsc ~= false
	table.sort(rows, function(a, b)
		if col == "default" then
			if (a.isOutput == true) ~= (b.isOutput == true) then return a.isOutput == true end
			return (a.order or 0) < (b.order or 0)
		elseif col == "name" then
			local na = (a.name or ""):lower()
			local nb = (b.name or ""):lower()
			if na ~= nb then
				if asc then return na < nb else return na > nb end
			end
		elseif col == "mkt" then
			local ma = a.mktDiff or (asc and math.huge or -math.huge)
			local mb = b.mktDiff or (asc and math.huge or -math.huge)
			if ma ~= mb then
				if asc then return ma < mb else return ma > mb end
			end
		elseif col == "avail" then
			local va, vb = a.available or -1, b.available or -1
			if va ~= vb then
				if asc then return va < vb else return va > vb end
			end
		else
			local pa = a.price or math.huge
			local pb = b.price or math.huge
			if pa ~= pb then
				if asc then return pa < pb else return pa > pb end
			end
		end
		return (a.order or 0) < (b.order or 0)
	end)
end

local function drawResultHeaders()
	if not shopUI.headers then return end
	if shopUI.hNeed and shopUI.hMkt and shopUI.hAvail then
		local showNeed = shopUI.mode ~= "browse"
		shopUI.hNeed:SetShown(showNeed)
		shopUI.hMkt:ClearAllPoints()
		shopUI.hMkt:SetPoint("RIGHT", showNeed and shopUI.hNeed or shopUI.hAvail, "LEFT", -COL_GAP, 0)
	end
	local col = shopUI.sortCol or "default"
	local asc = shopUI.sortAsc ~= false
	for key, header in pairs(shopUI.headers) do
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

local function buyPaneOpen()
	return ns.BuyPane ~= nil and ns.BuyPane.IsShown ~= nil and ns.BuyPane.IsShown() == true
end

local function setResultsShown(shown)
	if shopUI.headerBar then shopUI.headerBar:SetShown(shown) end
	if shopUI.resultBox then shopUI.resultBox:SetShown(shown) end
	if shopUI.resultBar then shopUI.resultBar:SetShown(shown) end
	if not shown and shopUI.resultEmpty then shopUI.resultEmpty:Hide() end
end

local function closeInlineBuy(silent)
	if ns.BuyPane and ns.BuyPane.Close then ns.BuyPane.Close(silent) end
	setResultsShown(true)
end

local function itemOnAnyPermanentList(itemID)
	if not (itemID and ns.Shopping and ns.Shopping.PermanentLists) then return false end
	for _, plist in ipairs(ns.Shopping.PermanentLists()) do
		for _, item in ipairs(plist.items) do
			if item.itemID == itemID then return true end
		end
	end
	return false
end

local function needForItem(itemID)
	if not itemID then return 0 end
	local targetList = shopUI.selectedList
	local targetPerm = shopUI.selectedPermanent
	if targetList and targetPerm == true then
		if ns.Shopping and ns.Shopping.PermanentInfo then
			local _, ptbl = ns.Shopping.PermanentInfo(targetList)
			return (ptbl and tonumber(ptbl[itemID])) or 0
		end
		return 0
	end
	local lists = ns.db and ns.db.ownLists or {}
	local listQty = 0
	if targetList then
		if not (ns.Shopping and ns.Shopping.IsOutput and ns.Shopping.IsOutput(targetList, itemID)) then
			listQty = (lists[targetList] and lists[targetList][itemID]) or 0
		end
	else
		for name, items in pairs(lists) do
			if not (ns.Shopping and ns.Shopping.IsOutput and ns.Shopping.IsOutput(name, itemID)) then
				listQty = listQty + (items[itemID] or 0)
			end
		end
	end
	local inBank = (not ns.Model.CRAFTS_FROM_BANK) and select(2, ns.Model.InBags(itemID)) or 0
	local need = math.max(0, listQty - math.min(inBank, listQty))
	if not targetList and ns.Shopping and ns.Shopping.PermanentLists then
		for _, plist in ipairs(ns.Shopping.PermanentLists()) do
			for _, item in ipairs(plist.items) do
				if item.itemID == itemID then need = need + (item.qty or 1) end
			end
		end
	end
	return need
end

local function drawResults()
	if not shopUI.resultBox then return end
	sortResults()
	local rows = shopUI.results or {}
	for index, row in ipairs(rows) do row.stripe = index % 2 == 0 end
	shopUI.resultBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	if shopUI.resultEmpty then
		if #rows == 0 and not buyPaneOpen() then
			shopUI.resultEmpty:SetText(shopUI.emptyMessage or Color("muted",
				"Pick a shopping list on the left or search above to see live auction house prices."))
			shopUI.resultEmpty:Show()
		else
			shopUI.resultEmpty:Hide()
		end
	end
	if shopUI.stopButton then shopUI.stopButton:SetShown(shopUI.searching == true) end
	if shopUI.status then
		if shopUI.statusMessage then
			shopUI.status:SetText(shopUI.statusMessage)
		elseif #rows > 0 then
			local matsCost, outputPrice, hasOutput = 0, nil, false
			for _, row in ipairs(rows) do
				if row.isOutput then
					hasOutput = true
					if row.price then outputPrice = row.price end
				elseif row.price and row.need and row.need > 0 then
					matsCost = matsCost + row.price * row.need
				end
			end
			if hasOutput and outputPrice and matsCost > 0 then
				local cut = (ns.db and ns.db.ahCut == false) and 0 or (Search.CutRate and Search.CutRate() or ns.AH_CUT or 0.05)
				local net = math.floor(outputPrice * (1 - cut) + 0.5) - matsCost
				local sign = net >= 0 and "+" or "-"
				shopUI.status:SetText(
					Color("muted", "Mats: ") .. ns.Format.Money(matsCost)
					.. Color("muted", "  ·  Sells: ") .. ns.Format.Money(outputPrice)
					.. Color("muted", "  ·  Net: ") .. Color(ns.AmountColor(net), sign .. ns.Format.Money(math.abs(net)))
				)
			elseif matsCost > 0 then
				shopUI.status:SetText(format("%d item%s  ·  Total cost: %s",
					#rows, #rows == 1 and "" or "s", ns.Format.Money(matsCost)))
			else
				shopUI.status:SetText(format("%d result%s  ·  %s",
					#rows, #rows == 1 and "" or "s", Color("muted", "Click an item to buy")))
			end
		else
			shopUI.status:SetText("")
		end
	end
	drawResultHeaders()
end

local function stopShopSearch(message)
	shopUI.gen = (shopUI.gen or 0) + 1
	shopUI.searching = false
	Search.Drop(SHOP_OWNER)
	if message then shopUI.statusMessage = message end
	drawResults()
end

local function isBuyableAHItem(itemID, listName, isPerm)
	if not itemID then return false, 0 end
	if listName and isPerm == true then
		if ns.Shopping and ns.Shopping.PermanentInfo then
			local _, ptbl = ns.Shopping.PermanentInfo(listName)
			local q = (ptbl and tonumber(ptbl[itemID])) or 0
			return q > 0, q
		end
		return false, 0
	end
	local permQty = 0
	if not listName and ns.Shopping and ns.Shopping.PermanentLists then
		for _, plist in ipairs(ns.Shopping.PermanentLists()) do
			for _, item in ipairs(plist.items) do
				if item.itemID == itemID then permQty = permQty + (item.qty or 1) end
			end
		end
	end
	local regularNeed = 0
	if not (ns.Prices and ns.Prices.BuysAtVendor and ns.Prices.BuysAtVendor(itemID)) then
		local lists = ns.db and ns.db.ownLists or {}
		local listQty = 0
		if listName then
			if not (ns.Shopping and ns.Shopping.IsOutput and ns.Shopping.IsOutput(listName, itemID)) then
				listQty = (lists[listName] and lists[listName][itemID]) or 0
			end
		else
			for name, items in pairs(lists) do
				if not (ns.Shopping and ns.Shopping.IsOutput and ns.Shopping.IsOutput(name, itemID)) then
					listQty = listQty + (items[itemID] or 0)
				end
			end
		end
		local inBank = (not ns.Model.CRAFTS_FROM_BANK) and select(2, ns.Model.InBags(itemID)) or 0
		regularNeed = math.max(0, listQty - math.min(inBank, listQty))
	end
	local total = regularNeed + permQty
	return total > 0, total
end

-- Snapshots the current display order of buyable AH ingredients so that after
-- an item is bought and removed from ownLists, we still know which ingredient
-- sat immediately after it.
local function snapshotBuyOrder(source, listName, isPerm)
	local order, seen = {}, {}
	local function add(itemID, itemKey)
		if not itemID or seen[itemID] then return end
		seen[itemID] = true
		order[#order + 1] = { itemID = itemID, itemKey = itemKey }
	end
	if source == "results" and shopUI.mode == "list" and shopUI.results then
		for _, row in ipairs(shopUI.results) do
			if not row.isOutput then
				add(row.itemID, row.itemKey)
			end
		end
		return order
	end
	local allLists = (ns.Shopping and ns.Shopping.AllLists and ns.Shopping.AllLists())
		or (ns.Shopping and ns.Shopping.OwnLists and ns.Shopping.OwnLists()) or {}
	for _, list in ipairs(allLists) do
		local matches = not listName or (list.name == listName and (isPerm == nil or (list.permanent == true) == isPerm))
		if matches then
			for _, item in ipairs(list.items) do
				local isOutput = (not list.permanent) and ns.Shopping and ns.Shopping.IsOutput
					and ns.Shopping.IsOutput(list.name, item.itemID) or false
				if not isOutput then add(item.itemID) end
			end
		end
	end
	return order
end

local function clearBuyWalk()
	shopUI.buySource = nil
	shopUI.buyListName = nil
	shopUI.buyPermanent = nil
	shopUI.buyOrder = nil
	shopUI.boughtInWalk = nil
end

local function openInlineBuy(itemID, qty, itemKey, opts)
	if not itemID then return end
	if not (opts and opts.keepWalk) then
		local source = opts and opts.source or nil
		if source == "left" or source == "results" then
			local listName = opts and opts.listName
			local isPerm = opts and opts.permanent
			if isPerm == nil and listName ~= nil then
				isPerm = shopUI.selectedPermanent
				if isPerm == nil and ns.Shopping and ns.Shopping.IsPermanent then
					isPerm = ns.Shopping.IsPermanent(listName) == true
				end
			end
			shopUI.buySource = source
			shopUI.buyListName = listName
			shopUI.buyPermanent = listName ~= nil and (isPerm == true) or nil
			shopUI.buyOrder = snapshotBuyOrder(source, listName, shopUI.buyPermanent)
			shopUI.boughtInWalk = {}
		else
			clearBuyWalk()
		end
	end
	local isPerm
	if shopUI.buyListName ~= nil then
		isPerm = shopUI.buyPermanent == true
	elseif shopUI.buySource == "left" or shopUI.buySource == "results" then
		isPerm = itemOnAnyPermanentList(itemID)
	else
		isPerm = false
	end
	if ns.BuyPane and ns.BuyPane.Open then
		if ns.BuyPane.Attach and modeUI.panes.shop and shopUI.rightInset and shopUI.buyCallbacks then
			ns.BuyPane.Attach(modeUI.panes.shop, shopUI.rightInset, shopUI.buyCallbacks)
		end
		stopShopSearch()
		setResultsShown(false)
		if ns.BuyPane.Open(itemID, qty, itemKey, opts and opts.initialStatus or nil, isPerm) then
			if shopUI.drawLists then shopUI.drawLists() end
			return
		end
		setResultsShown(true)
	end
	if ns.ShoppingList and ns.ShoppingList.BuyItem then
		hookBuyBackButtons()
		returnToShop = true
		ns.ShoppingList.BuyItem(itemID, qty or 1, itemKey)
	end
end

-- Picks the next remaining AH ingredient after `boughtItemID` in the active
-- shopping list walk (wrapping around to earlier still-needed items), or nil
-- when every AH ingredient in the list has been bought.
local function nextShoppingIngredient(boughtItemID)
	if shopUI.buySource ~= "left" and shopUI.buySource ~= "results" then return nil end
	local listName = shopUI.buyListName
	local isPerm = shopUI.buyPermanent
	local walked = shopUI.boughtInWalk or {}
	shopUI.boughtInWalk = walked
	if boughtItemID then walked[boughtItemID] = true end

	local order = shopUI.buyOrder or {}
	local curIdx = 0
	for i, entry in ipairs(order) do
		if entry.itemID == boughtItemID then
			curIdx = i
			break
		end
	end
	local function pickFrom(entry)
		if not entry or not entry.itemID or walked[entry.itemID] then return nil end
		local ok, need = isBuyableAHItem(entry.itemID, listName, isPerm)
		if ok and need > 0 then
			return entry.itemID, need, entry.itemKey
		end
	end
	for i = curIdx + 1, #order do
		local id, need, key = pickFrom(order[i])
		if id then return id, need, key end
	end
	for i = 1, curIdx - 1 do
		local id, need, key = pickFrom(order[i])
		if id then return id, need, key end
	end
	-- Fallback: pick any newly added AH item in the active list not yet in buyOrder.
	local allLists = (ns.Shopping and ns.Shopping.AllLists and ns.Shopping.AllLists())
		or (ns.Shopping and ns.Shopping.OwnLists and ns.Shopping.OwnLists()) or {}
	for _, list in ipairs(allLists) do
		local matches = not listName or (list.name == listName and (isPerm == nil or (list.permanent == true) == isPerm))
		if matches then
			for _, item in ipairs(list.items) do
				local isOutput = (not list.permanent) and ns.Shopping and ns.Shopping.IsOutput
					and ns.Shopping.IsOutput(list.name, item.itemID) or false
				if not isOutput and not walked[item.itemID] then
					local ok, need = isBuyableAHItem(item.itemID, listName, isPerm)
					if ok and need > 0 then return item.itemID, need end
				end
			end
		end
	end
	return nil
end

local function formatRowName(data)
	local name = data.name
	if not name or name == "" then return Color("muted", "Loading...") end
	local colored
	if data.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[data.quality] then
		colored = ITEM_QUALITY_COLORS[data.quality].hex .. name .. "|r"
	else
		colored = ns.Format.RarityColored(data.itemID, name)
	end
	local badge = data.tmogStatus and ns.Transmog and ns.Transmog.Badge
		and ns.Transmog.Badge(data.tmogStatus, shopUI.browseTransmog == "source") or ""
	if badge ~= "" then return badge .. " " .. colored end
	return colored
end

local function resolveRowInfo(row)
	if not row then return false end
	local info = row.itemKey and C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(row.itemKey)
	if info then
		if info.itemName and info.itemName ~= "" then
			row.name = info.itemName
			row.unnamed = false
		end
		if info.iconFileID then row.icon = info.iconFileID end
		if info.quality ~= nil then row.quality = info.quality end
	end
	if row.unnamed ~= false then
		local name = ns.Format and ns.Format.ItemName and ns.Format.ItemName(row.itemID)
		if (not name or name == "") and C_Item and C_Item.GetItemNameByID then
			name = C_Item.GetItemNameByID(row.itemID)
		end
		if name and name ~= "" then
			row.name = name
			row.unnamed = false
		else
			row.unnamed = true
			if C_Item and C_Item.RequestLoadItemDataByID then
				C_Item.RequestLoadItemDataByID(row.itemID)
			end
		end
	end
	if not row.icon and C_Item and C_Item.GetItemIconByID then
		row.icon = C_Item.GetItemIconByID(row.itemID)
	end
	return not row.unnamed
end

local function resolveName(itemID, fallback)
	local name = ns.Format and ns.Format.ItemName and ns.Format.ItemName(itemID)
	if not name and C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(itemID) end
	if (not name or name == "") and C_Item and C_Item.RequestLoadItemDataByID then
		C_Item.RequestLoadItemDataByID(itemID)
	end
	return (name and name ~= "") and name or fallback or "Loading..."
end

local function summarizeListings(results)
	if not (results and results.rows and results.rows[1]) then return nil, 0 end
	local lowest, total = results.rows[1].price, 0
	for _, row in ipairs(results.rows) do
		total = total + (row.qty or 0)
	end
	return lowest, total
end

local function searchItems(items, label)
	if not Search.IsOpen() then return end
	closeInlineBuy(true)
	stopShopSearch()
	shopUI.mode = "list"
	shopUI.sortCol, shopUI.sortAsc = "default", true
	shopUI.results = {}
	local pending = {}
	for index, item in ipairs(items) do
		local id = item.itemID
		local isOutput = item.isOutput == true
		local isPerm = item.permanent == true
		local inBank = (not isPerm and not isOutput and not ns.Model.CRAFTS_FROM_BANK) and select(2, ns.Model.InBags(id)) or 0
		local need = isOutput and 0 or math.max(0, (item.qty or 1) - math.min(inBank, item.qty or 1))
		local knownName = ns.Format and ns.Format.ItemName and ns.Format.ItemName(id)
		local unnamed = not (knownName and knownName ~= "")
		if unnamed then shopUI.hasUnnamed = true end
		local row = {
			itemID = id,
			name = resolveName(id),
			unnamed = unnamed,
			need = need,
			isOutput = isOutput,
			permanent = isPerm,
			price = nil,
			mktDiff = nil,
			available = nil,
			checking = true,
			order = index,
		}
		shopUI.results[#shopUI.results + 1] = row
		pending[#pending + 1] = row
	end
	if #pending == 0 then
		shopUI.emptyMessage = Color("muted", "No auction house items in this list.")
		shopUI.statusMessage = Color("muted", "Nothing to search on the auction house.")
		drawResults()
		return
	end

	local gen = (shopUI.gen or 0) + 1
	shopUI.gen = gen
	shopUI.searching = true
	local total = #pending
	local done = 0

	local function finishOne(row, results)
		if shopUI.gen ~= gen then return end
		row.checking = false
		row.name = resolveName(row.itemID, row.name)
		local lowest, avail = summarizeListings(results)
		row.price = lowest
		row.mktDiff = marketDiffPercent(row.itemID, lowest)
		row.available = avail
		if lowest and ns.Prices and ns.Prices.MarkLiveRefresh then
			ns.Prices.MarkLiveRefresh(row.itemID)
		end
		done = done + 1
		if done >= total then
			shopUI.searching = false
			shopUI.statusMessage = nil
			if ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
			if ns.BestCraftsList and ns.BestCraftsList.Refresh then ns.BestCraftsList.Refresh() end
			if ns.AllRecipesWindow and ns.AllRecipesWindow.RefreshPrices then ns.AllRecipesWindow.RefreshPrices() end
		else
			shopUI.statusMessage = Color("simulated", format("Searching %s (%d/%d)...", label or "list", done, total))
		end
		drawResults()
	end

	shopUI.statusMessage = Color("simulated", format("Searching %s (0/%d)...", label or "list", total))
	drawResults()

	for _, row in ipairs(pending) do
		local itemKey = C_AuctionHouse.MakeItemKey(row.itemID)
		local info = C_AuctionHouse.GetItemKeyInfo(itemKey)
		local commodity = info and info.isCommodity
		local cached = Search.Cached and Search.Cached(itemKey, commodity, 15)
		if cached then
			finishOne(row, cached)
		else
			Search.Request(SHOP_OWNER, itemKey, false, function(results)
				finishOne(row, results)
			end, commodity)
		end
	end
end

local function searchListByName(listName, isPermFilter)
	local lists = (ns.Shopping and ns.Shopping.AllLists and ns.Shopping.AllLists())
		or (ns.Shopping and ns.Shopping.OwnLists and ns.Shopping.OwnLists()) or {}
	local items, byID = {}, {}
	for _, list in ipairs(lists) do
		local isPerm = list.permanent == true
		local matches = not listName or (list.name == listName and (isPermFilter == nil or isPerm == (isPermFilter == true)))
		if matches then
			for _, item in ipairs(list.items) do
				local isOutput = (not isPerm) and ns.Shopping and ns.Shopping.IsOutput
					and ns.Shopping.IsOutput(list.name, item.itemID) or false
				local skipVendor = (not isPerm) and (not isOutput) and ns.Prices and ns.Prices.BuysAtVendor
					and ns.Prices.BuysAtVendor(item.itemID)
				if not skipVendor then
					local existing = byID[item.itemID]
					if existing and existing.isOutput == isOutput then
						existing.qty = (existing.qty or 1) + (item.qty or 1)
						existing.permanent = existing.permanent and isPerm
					else
						local entry = { itemID = item.itemID, qty = item.qty, isOutput = isOutput, permanent = isPerm }
						items[#items + 1] = entry
						byID[item.itemID] = entry
					end
				end
			end
		end
	end
	shopUI.selectedList = listName
	shopUI.selectedPermanent = listName ~= nil and (isPermFilter == true) or nil
	if shopUI.drawLists then shopUI.drawLists() end
	local short = listName and shortListLabel(listName) or "all lists"
	searchItems(items, short)
end

local function hasActiveBrowseFilters()
	return (shopUI.browseTransmog and shopUI.browseTransmog ~= "all")
		or shopUI.browseUsable == true
		or shopUI.browseGearOnly == true
		or shopUI.browseCurrentExp == true
end

local function buildShopBrowseQuery(term)
	local filters = {}
	local ahFilter = Enum and Enum.AuctionHouseFilter
	local wantUncollected = shopUI.browseTransmog == "uncollected" and ahFilter and ahFilter.UncollectedOnly ~= nil
	local wantUsable = shopUI.browseUsable == true and ahFilter and ahFilter.UsableOnly ~= nil
	local wantCurExp = shopUI.browseCurrentExp == true and ahFilter and ahFilter.CurrentExpansionOnly ~= nil
	if wantUncollected then filters[#filters + 1] = ahFilter.UncollectedOnly end
	if wantUsable then filters[#filters + 1] = ahFilter.UsableOnly end
	if wantCurExp then filters[#filters + 1] = ahFilter.CurrentExpansionOnly end
	if #filters > 0 and ahFilter then
		for _, qName in ipairs({ "CommonQuality", "UncommonQuality", "RareQuality", "EpicQuality", "LegendaryQuality", "ArtifactQuality" }) do
			if ahFilter[qName] ~= nil then filters[#filters + 1] = ahFilter[qName] end
		end
	end
	local itemClassFilters = {}
	if shopUI.browseGearOnly and Enum and Enum.ItemClass then
		if Enum.ItemClass.Weapon ~= nil then itemClassFilters[#itemClassFilters + 1] = { classID = Enum.ItemClass.Weapon } end
		if Enum.ItemClass.Armor ~= nil then itemClassFilters[#itemClassFilters + 1] = { classID = Enum.ItemClass.Armor } end
	end
	local sorts = {}
	if Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price ~= nil then
		sorts[1] = { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false }
	end
	return {
		searchString = term,
		sorts = sorts,
		filters = filters,
		itemClassFilters = itemClassFilters,
	}
end

local function runBrowseSearch(term)
	term = strtrim(term or "")
	local useFilters = hasActiveBrowseFilters()
	if term == "" and not useFilters then
		if shopUI.selectedList then
			searchListByName(shopUI.selectedList, shopUI.selectedPermanent)
		else
			searchListByName(nil)
		end
		return
	end
	if not Search.IsOpen() then return end
	closeInlineBuy(true)
	stopShopSearch()
	shopUI.mode = "browse"
	shopUI.sortCol, shopUI.sortAsc = "price", true
	shopUI.selectedList = nil
	shopUI.selectedPermanent = nil
	if shopUI.drawLists then shopUI.drawLists() end
	shopUI.results = {}
	local gen = (shopUI.gen or 0) + 1
	shopUI.gen = gen
	shopUI.searching = true
	local label = term ~= "" and format("\"%s\"", term) or "filtered items"
	shopUI.emptyMessage = Color("simulated", format("Searching auction house for %s...", label))
	shopUI.statusMessage = Color("simulated", format("Searching for %s...", label))
	drawResults()

	local function onBrowseDone(browseResults)
		if shopUI.gen ~= gen then return end
		shopUI.searching = false
		shopUI.results = {}
		shopUI.hasUnnamed = false
		local tmog = ns.Transmog
		local tmogMode = shopUI.browseTransmog or "all"
		if type(browseResults) == "table" then
			for index, res in ipairs(browseResults) do
				local key = res and res.itemKey
				if key and key.itemID then
					local pass = true
					if tmogMode ~= "all" and tmog and tmog.MatchesFilter then
						pass = tmog.MatchesFilter(tmogMode, key.itemID, key)
					end
					if pass and shopUI.browseUsable and tmog and tmog.IsUsable then
						pass = tmog.IsUsable(key.itemID)
					end
					if pass then
						local info = index <= 40 and C_AuctionHouse.GetItemKeyInfo(key) or nil
						local name = info and info.itemName
						if not name or name == "" then
							name = (ns.Format and ns.Format.ItemName and ns.Format.ItemName(key.itemID))
								or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(key.itemID))
						end
						local unnamed = not (name and name ~= "")
						if unnamed then shopUI.hasUnnamed = true end
						local livePrice = res.minPrice and res.minPrice > 0 and res.minPrice or nil
						local tmogStatus = tmog and tmog.Status and tmog.Status(key.itemID, key) or nil
						shopUI.results[#shopUI.results + 1] = {
							itemID = key.itemID,
							itemKey = key,
							name = name,
							unnamed = unnamed,
							quality = info and info.quality,
							icon = info and info.iconFileID,
							price = livePrice,
							mktDiff = marketDiffPercent(key.itemID, livePrice),
							available = res.totalQuantity or 0,
							tmogStatus = tmogStatus,
							need = nil,
							order = index,
						}
					end
				end
			end
		end
		if #shopUI.results == 0 then
			shopUI.emptyMessage = Color("muted", format("No auctions found for %s.", label))
		end
		shopUI.statusMessage = nil
		drawResults()
	end

	if useFilters and Search.BrowseFiltered then
		Search.BrowseFiltered(SHOP_OWNER, buildShopBrowseQuery(term), onBrowseDone)
	else
		Search.BrowseQuery(SHOP_OWNER, term, onBrowseDone)
	end
end

local syncResultNeeds

local function buildShoppingPane(parent)
	if shopUI.built then return end
	shopUI.built = true
	shopUI.sortCol, shopUI.sortAsc = "price", true
	shopUI.results = {}

	-- Top bar inside the Shopping mode pane (below the top mode bar).
	local searchLabel = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	searchLabel:SetPoint("TOPLEFT", 12, -14)
	searchLabel:SetText("Search:")

	local searchBox = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate")
	if ns.UI and ns.UI.RegisterSearchBox then ns.UI.RegisterSearchBox(searchBox) end
	searchBox:SetPoint("LEFT", searchLabel, "RIGHT", 10, 0)
	searchBox:SetSize(240, 20)
	searchBox:SetAutoFocus(false)
	searchBox:SetMaxLetters(80)
	searchBox:SetFontObject("GameFontHighlight")
	if searchBox.Instructions then
		searchBox.Instructions:SetFontObject("GameFontDisable")
		searchBox.Instructions:SetText("Item name on auction house")
	end
	searchBox:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
		runBrowseSearch(self:GetText())
	end)
	shopUI.searchBox = searchBox

	local searchBtn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	searchBtn:SetText("Search")
	searchBtn:SetSize(74, 22)
	searchBtn:SetPoint("LEFT", searchBox, "RIGHT", 6, 0)
	searchBtn:SetScript("OnClick", function()
		searchBox:ClearFocus()
		runBrowseSearch(searchBox:GetText())
	end)

	local searchAllBtn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	searchAllBtn:SetText("Search all lists")
	searchAllBtn:SetSize(116, 22)
	searchAllBtn:SetPoint("LEFT", searchBtn, "RIGHT", 6, 0)
	searchAllBtn:SetScript("OnClick", function() searchListByName(nil) end)

	local newListBtn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	newListBtn:SetText("+ New list")
	newListBtn:SetSize(86, 22)
	newListBtn:SetPoint("LEFT", searchAllBtn, "RIGHT", 6, 0)
	newListBtn:SetScript("OnClick", function()
		if ns.ShoppingList and ns.ShoppingList.OpenPermanentDialog then
			ns.ShoppingList.OpenPermanentDialog()
		end
	end)
	newListBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("New permanent shopping list")
		GameTooltip:AddLine("Create an account-wide or character-bound shopping list that stays even after you buy its items (default quantity 1).", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	newListBtn:SetScript("OnLeave", GameTooltip_Hide)

	local filterBtn = CreateFrame("DropdownButton", nil, parent, "WowStyle1FilterDropdownTemplate")
	filterBtn:SetSize(80, 22)
	filterBtn:SetPoint("LEFT", newListBtn, "RIGHT", 6, 0)
	filterBtn:SetText(FILTER or "Filter")
	local function validateShopFilter()
		if filterBtn.ValidateResetState then filterBtn:ValidateResetState() end
	end
	if filterBtn.SetIsDefaultCallback then
		filterBtn:SetIsDefaultCallback(function() return not hasActiveBrowseFilters() end)
	end
	if filterBtn.SetDefaultCallback then
		filterBtn:SetDefaultCallback(function()
			shopUI.browseTransmog = "all"
			shopUI.browseUsable = false
			shopUI.browseGearOnly = false
			shopUI.browseCurrentExp = false
			validateShopFilter()
		end)
	end
	if filterBtn.SetupMenu then
		filterBtn:SetupMenu(function(_, root)
			root:CreateTitle("Search filters")
			if ns.Transmog and ns.Transmog.Supported and ns.Transmog.Supported() then
				local tmogMenu = root:CreateButton("Transmog")
				for _, opt in ipairs(ns.Transmog.FILTERS) do
					tmogMenu:CreateRadio(opt.label,
						function() return (shopUI.browseTransmog or "all") == opt.key end,
						function()
							shopUI.browseTransmog = opt.key
							validateShopFilter()
						end)
				end
			end
			root:CreateCheckbox("Usable by this character only",
				function() return shopUI.browseUsable == true end,
				function()
					shopUI.browseUsable = not shopUI.browseUsable
					validateShopFilter()
				end)
			root:CreateCheckbox("Weapons & Armor only",
				function() return shopUI.browseGearOnly == true end,
				function()
					shopUI.browseGearOnly = not shopUI.browseGearOnly
					validateShopFilter()
				end)
			if ns.QUALITY_CRAFTING then
				root:CreateCheckbox("Current expansion only",
					function() return shopUI.browseCurrentExp == true end,
					function()
						shopUI.browseCurrentExp = not shopUI.browseCurrentExp
						validateShopFilter()
					end)
			end
		end)
	end
	shopUI.filterButton = filterBtn

	local stopBtn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	stopBtn:SetText("Stop")
	stopBtn:SetSize(58, 22)
	stopBtn:SetPoint("LEFT", filterBtn, "RIGHT", 6, 0)
	stopBtn:SetScript("OnClick", function() stopShopSearch(Color("muted", "Search stopped.")) end)
	stopBtn:Hide()
	shopUI.stopButton = stopBtn

	-- Left pane: Craftonomics Shopping Lists.
	local leftInset = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
	ns.StyleInset(leftInset)
	leftInset:SetPoint("TOPLEFT", 6, -38)
	leftInset:SetPoint("BOTTOMLEFT", 6, 30)
	leftInset:SetWidth(LEFT_WIDTH)

	local listBox = ns.UI.CreateScrollList(parent, LIST_ROW_HEIGHT, function(row, data)
		if not row.text then
			row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			row.headerBg = row:CreateTexture(nil, "BACKGROUND")
			row.headerBg:SetAllPoints()
			row.headerBg:SetColorTexture(0.16, 0.13, 0.08, 0.72)
			row.selBg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
			row.selBg:SetAllPoints()
			row.selBg:SetColorTexture(0.85, 0.68, 0.20, 0.32)
			row.stripe = row:CreateTexture(nil, "BACKGROUND")
			row.stripe:SetAllPoints()
			row.stripe:SetColorTexture(1, 1, 1, 0.03)
			row.hl = row:CreateTexture(nil, "HIGHLIGHT")
			row.hl:SetAllPoints()
			row.hl:SetColorTexture(1, 0.85, 0.35, 0.10)
			row.clear = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
			row.clear:SetText("×")
			row.clear:SetSize(20, LIST_ROW_HEIGHT - 6)
			row.clear:SetPoint("RIGHT", -3, 0)
			row.clear:SetScript("OnClick", function()
				local d = row.data
				if d and d.header then
					if d.permanent then
						if ns.ShoppingList and ns.ShoppingList.ConfirmDeletePermanent then
							ns.ShoppingList.ConfirmDeletePermanent(d.name)
						end
					else
						if shopUI.selectedList == d.name and shopUI.selectedPermanent ~= true then
							shopUI.selectedList = nil
							shopUI.selectedPermanent = nil
						end
						ns.Shopping.ClearOwn(d.name)
					end
				end
			end)
			row.clear:SetScript("OnEnter", function(self)
				local d = row.data
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(d and d.permanent and "Delete permanent list" or "Clear this list")
				GameTooltip:Show()
			end)
			row.clear:SetScript("OnLeave", GameTooltip_Hide)

			row.scan = CreateFrame("Button", nil, row)
			row.scan:SetSize(18, 18)
			row.scan:SetPoint("RIGHT", row.clear, "LEFT", -3, 0)
			local sIcon = row.scan:CreateTexture(nil, "ARTWORK")
			sIcon:SetSize(14, 14)
			sIcon:SetPoint("CENTER")
			sIcon:SetTexture(SEARCH_ICON)
			sIcon:SetVertexColor(1, 0.85, 0.3)
			local sHl = row.scan:CreateTexture(nil, "HIGHLIGHT")
			sHl:SetAllPoints()
			sHl:SetColorTexture(1, 0.85, 0.3, 0.25)
			row.scan:SetScript("OnClick", function()
				local d = row.data
				if d and d.header then searchListByName(d.name, d.permanent == true) end
			end)
			row.scan:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText("Search AH for this list")
				GameTooltip:Show()
			end)
			row.scan:SetScript("OnLeave", GameTooltip_Hide)

			row.addBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
			row.addBtn:SetText("+")
			row.addBtn:SetSize(18, LIST_ROW_HEIGHT - 6)
			row.addBtn:SetPoint("RIGHT", row.scan, "LEFT", -2, 0)
			row.addBtn:SetScript("OnClick", function()
				local d = row.data
				if d and d.header and d.permanent and ns.ShoppingList and ns.ShoppingList.OpenPermanentItemDialog then
					ns.ShoppingList.OpenPermanentItemDialog(d.name)
				end
			end)
			row.addBtn:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText("Add ingredient")
				GameTooltip:AddLine("Add an item to this permanent list (default quantity 1).", 1, 1, 1, true)
				GameTooltip:Show()
			end)
			row.addBtn:SetScript("OnLeave", GameTooltip_Hide)
			row.addBtn:Hide()

			row.tag = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.tag:SetPoint("RIGHT", -4, 0)
			row.tag:SetJustifyH("RIGHT")

			row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.text:SetJustifyH("LEFT")
			row.text:SetWordWrap(false)

			row:SetScript("OnClick", function(self, btn)
				local d = self.data
				if not d then return end
				if d.header then
					if btn == "RightButton" then
						GameTooltip:Hide()
						if d.permanent and ns.ShoppingList and ns.ShoppingList.OpenPermanentHeaderMenu then
							ns.ShoppingList.OpenPermanentHeaderMenu(self, d.name, d.scope, function(root)
								root:CreateButton("Search AH", function() searchListByName(d.name, true) end)
							end)
						elseif MenuUtil and MenuUtil.CreateContextMenu then
							MenuUtil.CreateContextMenu(self, function(_, root)
								root:CreateTitle(d.name)
								root:CreateButton("Search AH", function() searchListByName(d.name, false) end)
								if ns.ShoppingList and ns.ShoppingList.OpenPermanentDialog then
									root:CreateButton("Save as permanent list...", function()
										ns.ShoppingList.OpenPermanentDialog({ copyFromOwn = d.name })
									end)
								end
								root:CreateDivider()
								root:CreateButton("Clear list", function()
									if shopUI.selectedList == d.name and shopUI.selectedPermanent ~= true then
										shopUI.selectedList = nil
										shopUI.selectedPermanent = nil
									end
									ns.Shopping.ClearOwn(d.name)
								end)
							end)
						end
					else
						searchListByName(d.name, d.permanent == true)
					end
				elseif btn == "RightButton" then
					GameTooltip:Hide()
					if d.permanent and ns.ShoppingList and ns.ShoppingList.OpenPermanentItemMenu then
						ns.ShoppingList.OpenPermanentItemMenu(self, d.listName, d.itemID)
					else
						ns.Shopping.RemoveOwn(d.listName, d.itemID)
					end
				elseif IsModifiedClick() then
					local _, link = C_Item.GetItemInfo(d.itemID)
					if ns.UI and ns.UI.HandleModifiedItemClick then
						ns.UI.HandleModifiedItemClick(link or ("item:" .. d.itemID))
					end
				else
					shopUI.selectedList = d.listName
					shopUI.selectedPermanent = d.permanent == true
					local want = (d.buyQty and d.buyQty > 0) and d.buyQty or (d.qty or 1)
					openInlineBuy(d.itemID, want, nil, { source = "left", listName = d.listName, permanent = d.permanent == true })
					if shopUI.drawLists then shopUI.drawLists() end
				end
			end)
			row:SetScript("OnEnter", function(self)
				local d = self.data
				if not d then return end
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				if d.header then
					GameTooltip:SetText(d.name)
					if d.permanent then
						local scopeLabel = d.scope == "char" and "Character-bound" or "Account-wide"
						GameTooltip:AddLine(format("Permanent list (%s) — stays after buying.", scopeLabel), 1, 1, 1, true)
					end
					GameTooltip:AddLine(Color("simulated", "Click: search AH for all items in this list"))
					GameTooltip:AddLine(Color("simulated", d.permanent
						and "Right-click: add item, rename, switch scope, or delete"
						or "Right-click: save as permanent list or clear"))
				else
					GameTooltip:SetItemByID(d.itemID)
					GameTooltip:AddLine(" ")
					if d.permanent then
						local scopeLabel = d.scope == "char" and "Character-bound" or "Account-wide"
						GameTooltip:AddLine(Color("simulated", format("Permanent list (%s) — stays after buying", scopeLabel)))
					end
					if d.vendor then
						GameTooltip:AddLine(VENDOR_ICON .. " " .. Color("simulated", "Sold by a vendor"))
					elseif d.buyQty == 0 and d.bankQty > 0 then
						GameTooltip:AddLine(BANK_ICON .. " " .. Color("simulated", format("All %d in your bank", d.bankQty)))
					else
						GameTooltip:AddLine(Color("simulated", "Click: buy here"))
					end
					GameTooltip:AddLine(Color("simulated", d.permanent and "Right-click: set quantity or remove" or "Right-click: remove from list"))
				end
				GameTooltip:Show()
			end)
			row:SetScript("OnLeave", GameTooltip_Hide)
		end
		row.data = data
		local header = data.header == true
		local isPerm = data.permanent == true
		local activeBuyID = buyPaneOpen() and ns.BuyPane and ns.BuyPane.CurrentItemID and ns.BuyPane.CurrentItemID() or nil
		local sameKind = shopUI.selectedPermanent == nil or (shopUI.selectedPermanent == isPerm)
		local isSelectedRow = (header and shopUI.selectedList == data.name and sameKind)
			or (not header and activeBuyID ~= nil and activeBuyID == data.itemID
				and (not shopUI.selectedList or (shopUI.selectedList == data.listName and sameKind)))
		row.headerBg:SetShown(header)
		row.selBg:SetShown(isSelectedRow)
		row.stripe:SetShown(not header and not isSelectedRow and data.stripe == true)
		row.clear:SetShown(header)
		row.scan:SetShown(header)
		row.addBtn:SetShown(header and isPerm)
		row.tag:SetShown(not header)
		row.text:ClearAllPoints()
		row.text:SetPoint("LEFT", header and 6 or 12, 0)
		if header then
			row.text:SetPoint("RIGHT", isPerm and row.addBtn or row.scan, "LEFT", -4, 0)
			row.text:SetFontObject("GameFontNormal")
			if isPerm then
				local star = (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("auctionhouse-icon-favorite"))
					and "|A:auctionhouse-icon-favorite:13:13|a " or Color("heading", "* ")
				local scopeTag = data.scope == "char" and Color("good", "Char") or Color("simulated", "Acct")
				row.text:SetText(star .. data.name .. " "
					.. Color("muted", format("(%d·", data.count or 0)) .. scopeTag .. Color("muted", ")"))
			else
				local short, isTemp = shortListLabel(data.name)
				local badge = isTemp and (" " .. Color("simulated", "Temp")) or ""
				row.text:SetText(short .. badge .. " " .. Color("muted", format("(%d)", data.count or 0)))
			end
		else
			row.text:SetPoint("RIGHT", row.tag, "LEFT", -4, 0)
			row.text:SetFontObject("GameFontHighlight")
			row.text:SetText(ns.Format.Item(data.itemID, data.qty))
			local tag = ""
			if data.isOutput then
				tag = Color("heading", "Craft")
			elseif data.buyQty == 0 and data.bankQty > 0 then
				tag = BANK_ICON
			elseif data.vendor then
				tag = VENDOR_ICON
			end
			row.tag:SetText(tag)
		end
	end, leftInset, INSET_PAD, INSET_PAD, INSET_PAD, SCROLLBAR_ROOM)
	local leftEmpty = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	leftEmpty:SetPoint("CENTER", leftInset, "CENTER")
	leftEmpty:SetWidth(LEFT_WIDTH - 36)
	leftEmpty:SetText(Color("muted", "No shopping lists yet.\n\nUse the Shopping list button on a recipe, or Search AH on Best crafts."))
	local leftFooter = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	leftFooter:SetPoint("BOTTOMLEFT", 10, 8)
	leftFooter:SetWidth(LEFT_WIDTH - 12)
	leftFooter:SetJustifyH("LEFT")
	shopUI.listBox, shopUI.leftEmpty, shopUI.leftFooter = listBox, leftEmpty, leftFooter

	-- Right pane: Craftonomics live results table (Item | Price | vs Mkt | Need | Avail.).
	local rightInset = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
	ns.StyleInset(rightInset)
	rightInset:SetPoint("TOPLEFT", leftInset, "TOPRIGHT", 6, 0)
	rightInset:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -6, 30)

	local headerBar = CreateFrame("Frame", nil, parent)
	headerBar:SetPoint("TOPLEFT", rightInset, "TOPLEFT", INSET_PAD, -INSET_PAD)
	headerBar:SetPoint("TOPRIGHT", rightInset, "TOPRIGHT", -SCROLLBAR_ROOM, -INSET_PAD)
	headerBar:SetHeight(HEADER_HEIGHT)
	local headerBg = headerBar:CreateTexture(nil, "BACKGROUND")
	headerBg:SetAllPoints()
	headerBg:SetColorTexture(0, 0, 0, 0.45)
	local headerRule = headerBar:CreateTexture(nil, "ARTWORK")
	headerRule:SetPoint("BOTTOMLEFT", 0, 0)
	headerRule:SetPoint("BOTTOMRIGHT", 0, 0)
	headerRule:SetHeight(1)
	headerRule:SetColorTexture(0.66, 0.55, 0.32, 0.55)

	shopUI.headers = {}
	local function makeColHeader(key, label, justify, sortable)
		local btn = CreateFrame("Button", nil, headerBar)
		btn:SetHeight(HEADER_HEIGHT)
		btn.label = label
		btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		btn.text:SetPoint(justify == "LEFT" and "LEFT" or "RIGHT", 0, 0)
		btn.text:SetText(label)
		if sortable then
			btn.arrow = ns.UI.CreateSortArrow(btn)
			if justify == "LEFT" then
				btn.arrow:SetPoint("LEFT", btn.text, "RIGHT", 3, 0)
			else
				btn.arrow:SetPoint("RIGHT", btn.text, "LEFT", -3, 0)
			end
			btn:SetScript("OnClick", function()
				if shopUI.sortCol == key then
					shopUI.sortAsc = not (shopUI.sortAsc ~= false)
				else
					shopUI.sortCol = key
					shopUI.sortAsc = true
				end
				drawResults()
			end)
			shopUI.headers[key] = btn
		end
		return btn
	end

	local hAvail = makeColHeader("avail", "Avail.", "RIGHT", true)
	hAvail:SetPoint("RIGHT", headerBar, "RIGHT", -6, 0)
	hAvail:SetWidth(COL_AVAIL_W)
	local hNeed = makeColHeader("need", "Need", "RIGHT", false)
	hNeed:SetPoint("RIGHT", hAvail, "LEFT", -COL_GAP, 0)
	hNeed:SetWidth(COL_NEED_W)
	local hMkt = makeColHeader("mkt", "vs Mkt", "RIGHT", true)
	hMkt:SetPoint("RIGHT", hNeed, "LEFT", -COL_GAP, 0)
	hMkt:SetWidth(COL_MKT_W)
	local hPrice = makeColHeader("price", "Price", "RIGHT", true)
	hPrice:SetPoint("RIGHT", hMkt, "LEFT", -COL_GAP, 0)
	hPrice:SetWidth(COL_PRICE_W)
	local hName = makeColHeader("name", "Item", "LEFT", true)
	hName:SetPoint("LEFT", headerBar, "LEFT", 8, 0)
	hName:SetPoint("RIGHT", hPrice, "LEFT", -COL_GAP, 0)
	shopUI.hAvail, shopUI.hNeed, shopUI.hMkt = hAvail, hNeed, hMkt

	local resultBox, resultBar = ns.UI.CreateScrollList(parent, RESULT_ROW_HEIGHT, function(row, data)
		if not row.price then
			row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			row.stripe = row:CreateTexture(nil, "BACKGROUND")
			row.stripe:SetAllPoints()
			row.stripe:SetColorTexture(1, 1, 1, 0.035)
			row.outputBg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
			row.outputBg:SetAllPoints()
			row.outputBg:SetColorTexture(1, 0.82, 0.25, 0.08)
			row.outputBar = row:CreateTexture(nil, "ARTWORK")
			row.outputBar:SetPoint("TOPLEFT", 1, -2)
			row.outputBar:SetPoint("BOTTOMLEFT", 1, 2)
			row.outputBar:SetWidth(3)
			row.outputBar:SetColorTexture(1, 0.82, 0.25, 0.85)
			row.hl = row:CreateTexture(nil, "HIGHLIGHT")
			row.hl:SetAllPoints()
			row.hl:SetColorTexture(1, 0.85, 0.35, 0.12)

			row.avail = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.avail:SetPoint("RIGHT", -6, 0)
			row.avail:SetWidth(COL_AVAIL_W)
			row.avail:SetJustifyH("RIGHT")
			row.avail:SetWordWrap(false)

			row.need = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.need:SetPoint("RIGHT", row.avail, "LEFT", -COL_GAP, 0)
			row.need:SetWidth(COL_NEED_W)
			row.need:SetJustifyH("RIGHT")
			row.need:SetWordWrap(false)

			row.mkt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.mkt:SetPoint("RIGHT", row.need, "LEFT", -COL_GAP, 0)
			row.mkt:SetWidth(COL_MKT_W)
			row.mkt:SetJustifyH("RIGHT")
			row.mkt:SetWordWrap(false)

			row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.price:SetPoint("RIGHT", row.mkt, "LEFT", -COL_GAP, 0)
			row.price:SetWidth(COL_PRICE_W)
			row.price:SetJustifyH("RIGHT")
			row.price:SetWordWrap(false)

			row.icon = row:CreateTexture(nil, "ARTWORK")
			row.icon:SetSize(18, 18)
			row.icon:SetPoint("LEFT", 8, 0)
			row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

			row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
			row.name:SetPoint("RIGHT", row.price, "LEFT", -COL_GAP, 0)
			row.name:SetJustifyH("LEFT")
			row.name:SetWordWrap(false)

			row:SetScript("OnClick", function(self, btn)
				local d = self.data
				if not (d and d.itemID) then return end
				if btn == "RightButton" and MenuUtil and MenuUtil.CreateContextMenu then
					GameTooltip:Hide()
					MenuUtil.CreateContextMenu(self, function(_, root)
						root:CreateTitle(formatRowName(d))
						root:CreateButton("Buy here", function()
							local buyOpts = shopUI.mode == "list"
								and { source = "results", listName = shopUI.selectedList, permanent = shopUI.selectedPermanent }
								or { source = "browse" }
							openInlineBuy(d.itemID, (d.need and d.need > 0) and d.need or 1, d.itemKey, buyOpts)
						end)
						if ns.Transmog and ns.Transmog.IsDressable and ns.Transmog.IsDressable(d.itemID, d.itemKey) then
							root:CreateButton("Preview on character", function()
								ns.Transmog.Preview(d.itemID, d.itemKey)
							end)
						end
						if ns.ShoppingList and ns.ShoppingList.AddPermanentMenuItems then
							ns.ShoppingList.AddPermanentMenuItems(root, d.itemID)
						end
					end)
					return
				end
				if IsModifiedClick() then
					local _, link = C_Item.GetItemInfo(d.itemID)
					if ns.UI and ns.UI.HandleModifiedItemClick then
						ns.UI.HandleModifiedItemClick(link or ("item:" .. d.itemID), d.itemKey)
					end
					return
				end
				local buyOpts = shopUI.mode == "list"
					and { source = "results", listName = shopUI.selectedList, permanent = shopUI.selectedPermanent }
					or { source = "browse" }
				openInlineBuy(d.itemID, (d.need and d.need > 0) and d.need or 1, d.itemKey, buyOpts)
			end)
			row:SetScript("OnEnter", function(self)
				local d = self.data
				if not (d and d.itemID) then return end
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetItemByID(d.itemID)
				GameTooltip:AddLine(" ")
				if d.isOutput then
					GameTooltip:AddLine(Color("heading", "Crafted output item"))
				elseif d.need and d.need > 0 and d.price then
					GameTooltip:AddLine(Color("muted", format("Need %d  ·  Total: ", d.need)) .. exact(d.price * d.need))
				end
				local tmogLine = d.tmogStatus and ns.Transmog and ns.Transmog.TooltipLine
					and ns.Transmog.TooltipLine(d.tmogStatus)
				if tmogLine then GameTooltip:AddLine(tmogLine) end
				local previewHint = (ns.Transmog and ns.Transmog.IsDressable and ns.Transmog.IsDressable(d.itemID, d.itemKey))
					and "  ·  Ctrl-click: preview" or ""
				if d.need and d.need > 0 then
					GameTooltip:AddLine(Color("simulated", format("Click: buy here (%d pre-filled)%s", d.need, previewHint)))
				else
					GameTooltip:AddLine(Color("simulated", "Click: buy here" .. previewHint))
				end
				GameTooltip:Show()
			end)
			row:SetScript("OnLeave", GameTooltip_Hide)
		end
		row.data = data
		local showNeed = shopUI.mode ~= "browse"
		if row.showNeed ~= showNeed then
			row.showNeed = showNeed
			row.need:SetShown(showNeed)
			row.mkt:ClearAllPoints()
			row.mkt:SetPoint("RIGHT", showNeed and row.need or row.avail, "LEFT", -COL_GAP, 0)
		end
		if data.unnamed then
			if not resolveRowInfo(data) then shopUI.hasUnnamed = true end
		end
		local isOutput = data.isOutput == true
		row.outputBg:SetShown(isOutput)
		row.outputBar:SetShown(isOutput)
		row.stripe:SetShown(not isOutput and data.stripe == true)
		if data.checking then
			row.price:SetText(Color("muted", "Checking..."))
			row.mkt:SetText(Color("muted", "-"))
		elseif data.price then
			row.price:SetText(exact(data.price))
			row.mkt:SetText(formatMarketDiff(data.mktDiff))
		else
			row.price:SetText(Color("muted", "None"))
			row.mkt:SetText(Color("muted", "-"))
		end
		local icon = data.icon or (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(data.itemID))
		row.icon:SetTexture(icon or ns.SCROLL_ICON)
		row.name:SetText(formatRowName(data))
		if showNeed then
			if isOutput then
				row.need:SetText(Color("heading", "Output"))
			elseif data.need and data.need > 0 then
				row.need:SetText(Color("heading", "x" .. BreakUpLargeNumbers(data.need)))
			elseif data.boughtDone then
				row.need:SetText(Color("profit", "Done"))
			else
				row.need:SetText("")
			end
		end
		if data.checking then
			row.avail:SetText(Color("muted", "-"))
		else
			row.avail:SetText(BreakUpLargeNumbers(data.available or 0))
		end
	end, rightInset, INSET_PAD + HEADER_HEIGHT, INSET_PAD, INSET_PAD, SCROLLBAR_ROOM)

	local resultEmpty = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	resultEmpty:SetPoint("CENTER", rightInset, "CENTER")
	resultEmpty:SetWidth(380)
	local status = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	status:SetPoint("BOTTOMLEFT", leftInset, "BOTTOMRIGHT", 10, -22)
	status:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -10, 8)
	status:SetJustifyH("LEFT")
	shopUI.headerBar, shopUI.resultBar, shopUI.rightInset = headerBar, resultBar, rightInset
	shopUI.resultBox, shopUI.resultEmpty, shopUI.status = resultBox, resultEmpty, status
	shopUI.buyCallbacks = {
		onClose = function()
			clearBuyWalk()
			setResultsShown(true)
			syncResultNeeds()
			drawResults()
			if shopUI.drawLists then shopUI.drawLists() end
		end,
		getNeed = needForItem,
		onItemBought = function(boughtItemID, boughtQty, boughtName)
			if shopUI.buySource ~= "left" and shopUI.buySource ~= "results" then return false end
			syncResultNeeds()
			local nextID, nextNeed, nextKey = nextShoppingIngredient(boughtItemID)
			local boughtLabel = boughtName and (BreakUpLargeNumbers(boughtQty or 1) .. "x " .. boughtName)
				or (BreakUpLargeNumbers(boughtQty or 1) .. "x")
			if nextID then
				openInlineBuy(nextID, nextNeed, nextKey, {
					keepWalk = true,
					initialStatus = Color("profit", format("Bought %s!", boughtLabel)),
				})
				return true
			end
			-- All AH ingredients in this shopping list walk have been bought.
			local listName = shopUI.buyListName
			local wasPerm = shopUI.buyPermanent == true
			local walked = shopUI.boughtInWalk or {}
			local remainingNonAH = false
			if not wasPerm then
				local lists = ns.db and ns.db.ownLists or {}
				local function hasUnwalkedNonOutput(name, items)
					for id in pairs(items or {}) do
						local isOutput = ns.Shopping and ns.Shopping.IsOutput and ns.Shopping.IsOutput(name, id) or false
						if not isOutput and not walked[id] then return true end
					end
					return false
				end
				if listName then
					remainingNonAH = hasUnwalkedNonOutput(listName, lists[listName])
					if not lists[listName] then
						shopUI.selectedList = nil
						shopUI.selectedPermanent = nil
					end
				else
					for name, items in pairs(lists) do
						if hasUnwalkedNonOutput(name, items) then remainingNonAH = true; break end
					end
				end
			end
			closeInlineBuy(true)
			clearBuyWalk()
			syncResultNeeds()
			local doneSuffix = wasPerm and "finished permanent list (list kept)!"
				or (remainingNonAH and "all auction house items bought!" or "shopping list complete!")
			shopUI.statusMessage = Color("profit", format("Bought %s — %s", boughtLabel, doneSuffix))
			drawResults()
			if shopUI.drawLists then shopUI.drawLists() end
			return true
		end,
	}
	if ns.BuyPane and ns.BuyPane.Attach then
		ns.BuyPane.Attach(parent, rightInset, shopUI.buyCallbacks)
	end

	shopUI.drawLists = function()
		if not shopUI.listBox then return end
		local rows, total, itemCount = {}, 0, 0
		local listUnnamed = false
		local allLists = (ns.Shopping.AllLists and ns.Shopping.AllLists()) or ns.Shopping.OwnLists()
		for _, list in ipairs(allLists) do
			local isPerm = list.permanent == true
			rows[#rows + 1] = { header = true, name = list.name, count = #list.items, permanent = isPerm, scope = list.scope }
			for index, item in ipairs(list.items) do
				if not (ns.Format and ns.Format.ItemName and ns.Format.ItemName(item.itemID)) then
					listUnnamed = true
					if C_Item and C_Item.RequestLoadItemDataByID then
						C_Item.RequestLoadItemDataByID(item.itemID)
					end
				end
				local isOutput = (not isPerm) and ns.Shopping and ns.Shopping.IsOutput and ns.Shopping.IsOutput(list.name, item.itemID) or false
				local inBank = (not isPerm and not isOutput and not ns.Model.CRAFTS_FROM_BANK) and select(2, ns.Model.InBags(item.itemID)) or 0
				local bankQty = math.min(inBank, item.qty)
				local buyQty = isOutput and 0 or (item.qty - bankQty)
				local vendor = (not isPerm) and buyQty > 0 and ns.Prices.BuysAtVendor(item.itemID) or false
				itemCount = itemCount + 1
				if buyQty > 0 then
					local price = ns.Prices.Buy(item.itemID)
					if price then total = total + price * buyQty end
				end
				rows[#rows + 1] = {
					listName = list.name,
					itemID = item.itemID,
					qty = item.qty,
					isOutput = isOutput,
					permanent = isPerm,
					scope = list.scope,
					bankQty = bankQty,
					buyQty = buyQty,
					vendor = vendor,
					stripe = index % 2 == 0,
				}
			end
		end
		shopUI.listBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
		shopUI.leftEmpty:SetShown(#rows == 0)
		if total > 0 then
			shopUI.leftFooter:SetText("Total: " .. ns.Format.Money(total) .. Color("muted", format("  (%d)", itemCount)))
		elseif itemCount > 0 then
			shopUI.leftFooter:SetText(Color("muted", format("%d item%s", itemCount, itemCount == 1 and "" or "s")))
		else
			shopUI.leftFooter:SetText("")
		end
		shopUI.listHasUnnamed = listUnnamed
		if not listUnnamed then
			shopUI.listNameTries = 0
		elseif not shopUI.listNameRetryDue and (shopUI.listNameTries or 0) < 20 then
			shopUI.listNameRetryDue = true
			shopUI.listNameTries = (shopUI.listNameTries or 0) + 1
			C_Timer.After(0.5, function()
				shopUI.listNameRetryDue = false
				if isShopShown() and shopUI.listHasUnnamed and shopUI.drawLists then
					shopUI.drawLists()
				end
			end)
		end
	end

	drawResults()
end

---------------------------------------------------------------------------
-- Creating, syncing, and selecting embedded tabs
---------------------------------------------------------------------------

syncResultNeeds = function()
	if shopUI.mode ~= "list" or not (shopUI.results and #shopUI.results > 0) then return false end
	local isTargetPerm = shopUI.selectedList ~= nil and shopUI.selectedPermanent == true
	local changed = false
	for _, row in ipairs(shopUI.results) do
		if not row.isOutput then
			local newNeed = needForItem(row.itemID)
			if newNeed ~= (row.need or 0) then
				if (not isTargetPerm) and (not row.permanent) and (row.need or 0) > 0 and newNeed == 0 then
					row.boughtDone = true
				end
				row.need = newNeed
				changed = true
			end
		end
	end
	return changed
end

local function attachTabContent(key, pane)
	local w = pane:GetWidth()
	if not w or w < 400 then w = 830 end
	local h = pane:GetHeight()
	if not h or h < 300 then h = 457 end
	if key == "shop" then
		buildShoppingPane(pane)
		if ns.BuyPane and ns.BuyPane.Attach and shopUI.rightInset and shopUI.buyCallbacks then
			ns.BuyPane.Attach(pane, shopUI.rightInset, shopUI.buyCallbacks)
		end
		syncResultNeeds()
		if shopUI.drawLists then shopUI.drawLists() end
		if shopUI.results and #shopUI.results > 0 then drawResults() end
		return
	end
	local mod = ns[TAB_MODULES[key]]
	if mod and mod.Attach then
		local panel = mod.Attach(pane, w, h, true)
		modeUI.panels[key] = panel
		if panel then panel:Show() end
	end
end

local function styleModeButton(btn, active)
	if not btn then return end
	btn.active = active == true
	if active then
		btn.bg:SetColorTexture(0.22, 0.17, 0.08, 0.92)
		btn.borderTop:SetColorTexture(0.82, 0.66, 0.24, 0.90)
		btn.borderLeft:SetColorTexture(0.82, 0.66, 0.24, 0.90)
		btn.borderRight:SetColorTexture(0.82, 0.66, 0.24, 0.90)
		btn.activeBar:Show()
		btn.text:SetFontObject("GameFontNormal")
		if btn.text.SetTextColor then btn.text:SetTextColor(1, 0.82, 0) end
	else
		btn.bg:SetColorTexture(0.10, 0.10, 0.12, 0.72)
		btn.borderTop:SetColorTexture(0.36, 0.33, 0.28, 0.50)
		btn.borderLeft:SetColorTexture(0.36, 0.33, 0.28, 0.50)
		btn.borderRight:SetColorTexture(0.36, 0.33, 0.28, 0.50)
		btn.activeBar:Hide()
		btn.text:SetFontObject("GameFontHighlight")
		if btn.text.SetTextColor then btn.text:SetTextColor(0.80, 0.80, 0.80) end
	end
end

local function syncModeBar()
	if not modeUI.bar then return end
	local prev
	for _, key in ipairs(TAB_ORDER) do
		local btn = modeUI.buttons[key]
		if btn then
			local shown = tabEnabled(key)
			btn:SetShown(shown)
			if shown then
				btn:ClearAllPoints()
				if prev then
					btn:SetPoint("LEFT", prev, "RIGHT", MODE_BAR_GAP, 0)
				else
					btn:SetPoint("LEFT", modeUI.bar, "LEFT", 0, 0)
				end
				prev = btn
			end
			styleModeButton(btn, key == activeKey)
		end
	end
end

leaveCurrentMode = function()
	local prev = modeUI.shown
	if not prev then return end
	modeUI.shown = nil
	if prev == "shop" then
		closeInlineBuy(true)
		clearBuyWalk()
		stopShopSearch()
	elseif prev == "sniper" then
		if ns.Sniper and ns.Sniper.Stop then ns.Sniper.Stop() end
		closeInlineBuy(true)
	end
	if modeUI.panels[prev] then modeUI.panels[prev]:Hide() end
	if modeUI.panes[prev] then modeUI.panes[prev]:Hide() end
	GameTooltip:Hide()
end

local function activateMode(key)
	key = (key and TAB_SPECS[key] and tabEnabled(key)) and key or preferredMode()
	if not key then
		if mainHolder then mainHolder:Hide() end
		return false
	end
	if modeUI.shown and modeUI.shown ~= key then
		leaveCurrentMode()
	end
	activeKey = key
	modeUI.shown = key
	if key == "shop" then returnToShop = false end
	if ns.db then ns.db.auctionTab = key end
	if tabEnabled("sell") and ns.Sell and ns.Sell.Follow then ns.Sell.Follow() end
	local title = tabTitle(key)
	if mainButton then mainButton.tabHeader = title end
	setHolderTitle(mainHolder, title)
	syncModeBar()
	local pane = modeUI.panes[key]
	if pane then
		pane:Show()
		attachTabContent(key, pane)
	end
	return true
end

local function buildModeChrome(holder)
	local rule = holder:CreateTexture(nil, "ARTWORK")
	rule:SetPoint("TOPLEFT", holder, "TOPLEFT", 62, MODE_BAR_TOP - MODE_BAR_HEIGHT)
	rule:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -6, MODE_BAR_TOP - MODE_BAR_HEIGHT)
	rule:SetHeight(1)
	rule:SetColorTexture(0.66, 0.55, 0.32, 0.55)

	local bar = CreateFrame("Frame", nil, holder)
	bar:SetPoint("TOPLEFT", holder, "TOPLEFT", MODE_BAR_LEFT, MODE_BAR_TOP)
	bar:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -8, MODE_BAR_TOP)
	bar:SetHeight(MODE_BAR_HEIGHT)
	modeUI.bar = bar

	for _, key in ipairs(TAB_ORDER) do
		local spec = TAB_SPECS[key]
		local btn = CreateFrame("Button", nil, bar)
		btn:SetHeight(MODE_BAR_HEIGHT)
		btn.modeKey = key
		btn.bg = btn:CreateTexture(nil, "BACKGROUND")
		btn.bg:SetAllPoints()
		btn.borderTop = btn:CreateTexture(nil, "BORDER")
		btn.borderTop:SetPoint("TOPLEFT", 0, 0)
		btn.borderTop:SetPoint("TOPRIGHT", 0, 0)
		btn.borderTop:SetHeight(1)
		btn.borderLeft = btn:CreateTexture(nil, "BORDER")
		btn.borderLeft:SetPoint("TOPLEFT", 0, 0)
		btn.borderLeft:SetPoint("BOTTOMLEFT", 0, 0)
		btn.borderLeft:SetWidth(1)
		btn.borderRight = btn:CreateTexture(nil, "BORDER")
		btn.borderRight:SetPoint("TOPRIGHT", 0, 0)
		btn.borderRight:SetPoint("BOTTOMRIGHT", 0, 0)
		btn.borderRight:SetWidth(1)
		btn.activeBar = btn:CreateTexture(nil, "ARTWORK")
		btn.activeBar:SetPoint("BOTTOMLEFT", 1, 0)
		btn.activeBar:SetPoint("BOTTOMRIGHT", -1, 0)
		btn.activeBar:SetHeight(2)
		btn.activeBar:SetColorTexture(1.0, 0.82, 0.15, 1)
		btn.hl = btn:CreateTexture(nil, "HIGHLIGHT")
		btn.hl:SetAllPoints()
		btn.hl:SetColorTexture(1, 0.85, 0.35, 0.12)
		btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		btn.text:SetPoint("CENTER", 0, 1)
		btn.text:SetText(spec.label)
		local textW = (btn.text.GetUnboundedStringWidth and btn.text:GetUnboundedStringWidth())
			or (btn.text.GetStringWidth and btn.text:GetStringWidth()) or (#spec.label * 7)
		btn:SetWidth(math.max(88, math.floor(textW + 28)))
		btn.GetText = function() return spec.label end
		btn:SetScript("OnClick", function() selectCraftonomicsTab(key) end)
		styleModeButton(btn, false)
		modeUI.buttons[key] = btn

		local pane = CreateFrame("Frame", nil, holder)
		pane:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, MODE_PANE_TOP)
		pane:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 0, 0)
		pane:Hide()
		modeUI.panes[key] = pane
	end

	holder.modeBar = bar
	holder.modeButtons = modeUI.buttons
	holder.panes = modeUI.panes
end

local function toggleMainTab()
	if mainHolder and mainHolder:IsShown() then
		hideCraftonomicsHolders()
	else
		selectCraftonomicsTab(preferredMode())
	end
end

local function createSideTab(ah, holder)
	local hasTemplate = C_XMLUtil and C_XMLUtil.GetTemplateInfo
		and C_XMLUtil.GetTemplateInfo("LargeSideTabButtonTemplate") ~= nil
	local tab
	if hasTemplate then
		tab = CreateFrame("Frame", "CraftonomicsAHSideTab", ah, "LargeSideTabButtonTemplate")
		tab.tooltipText = "Craftonomics"
		if tab.SetCustomOnMouseUpHandler then
			tab:SetCustomOnMouseUpHandler(function(_, button, upInside)
				if button == "LeftButton" and upInside ~= false then toggleMainTab() end
			end)
		end
	else
		tab = CreateFrame("Button", "CraftonomicsAHSideTab", ah)
		tab:SetSize(42, 48)
		tab.Icon = tab:CreateTexture(nil, "ARTWORK")
		tab.Icon:SetSize(SIDE_ICON_SIZE, SIDE_ICON_SIZE)
		tab.Icon:SetPoint("CENTER")
		tab:SetScript("OnClick", toggleMainTab)
	end
	tab:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Craftonomics")
		GameTooltip:AddLine("Shopping, Sell, My auctions, Sniper, and Prices.", 1, 1, 1, true)
		GameTooltip:AddLine(Color("simulated", "Click to open or close."))
		GameTooltip:Show()
	end)
	tab:SetScript("OnLeave", GameTooltip_Hide)
	tab.frameRef = holder
	tab:Hide()
	lightSideTab(tab, false)
	return tab
end

-- Taint-free selection of the single Craftonomics embedded overlay and mode:
-- hides any external LibAHTab frames (e.g. Auctionator's) and overlays our
-- holder without ever calling AuctionHouseFrame:SetDisplayMode() or writing
-- displayMode / selectedTab.
selectCraftonomicsTab = function(key)
	if ns.TaintTrace then ns.TaintTrace("ahtab:select:" .. tostring(key)) end
	local ah = Search.GameWindow() or AuctionHouseFrame
	key = (key and TAB_SPECS[key] and tabEnabled(key)) and key or preferredMode()
	if not (ah and mainHolder and mainButton and key) then return false end
	if ns.ShoppingList and ns.ShoppingList.CloseDirectBuy then
		ns.ShoppingList.CloseDirectBuy()
	end
	local lib = getExternalLibAHTab()
	if lib and lib.internalState and lib.internalState.Tabs then
		for _, tab in ipairs(lib.internalState.Tabs) do
			if tab.frameRef and tab.frameRef.Hide then tab.frameRef:Hide() end
			deselectTabButton(tab)
		end
	end
	local title = tabTitle(key)
	activeKey = key
	pauseBlizzardSellEvents(ah, false)
	lightSideTab(mainButton, true)
	setHolderTitle(mainHolder, title)
	syncOverlayLevels(mainHolder, ah)
	syncBlizzardTabCatcher(mainHolder, ah)
	if not mainHolder:IsShown() then
		mainHolder:Show()
	end
	if modeUI.shown ~= key then
		activateMode(key)
	end
	return true
end

local function ensureCreated()
	if created then return true end
	local ah = Search.GameWindow()
	if not ah then return false end
	created = true
	hookBlizzardTabs(ah)
	getExternalLibAHTab()
	if tabEnabled("sell") and ns.Sell and ns.Sell.Follow then ns.Sell.Follow() end

	local holder = CreateFrame("Frame", "CraftonomicsAHTab_main", ah)
	holder:SetPoint("TOP", ah, "TOP", 0, 0)
	holder:SetPoint("LEFT", ah, "LEFT", 4, 0)
	holder:SetPoint("BOTTOMRIGHT", ah, "BOTTOMRIGHT", -4, 27)
	applyOverlayChrome(holder, ah)
	buildModeChrome(holder)
	holder:Hide()
	holder:SetScript("OnShow", function(self)
		local key = preferredMode()
		if not key then
			self:Hide()
			return
		end
		pauseBlizzardSellEvents(ah, false)
		lightSideTab(mainButton, true)
		syncOverlayLevels(self, ah)
		syncBlizzardTabCatcher(self, ah)
		activateMode(key)
	end)
	holder:SetScript("OnHide", function(self)
		restoreBlizzardTabAlpha(self)
		leaveCurrentMode()
		activeKey = nil
		restoreBlizzardSellEvents(ah)
		lightSideTab(mainButton, false)
	end)
	mainHolder = holder
	mainButton = createSideTab(ah, holder)
	return true
end

function AHTabs.IsActive()
	return Search.IsOpen() and Search.GameWindow() ~= nil
end

function AHTabs.ActiveMode()
	return (mainHolder and mainHolder:IsShown()) and activeKey or nil
end

function AHTabs.SideTab()
	return mainButton
end

function AHTabs.HideActive()
	deactivateToBlizzard()
end

-- Pauses Blizzard's native sell-frame search/multisell events when their stored
-- itemLocation matches `postedLoc` or has become invalid (empty bag slot).
function AHTabs.GuardStaleSellFrames(postedLoc)
	pauseBlizzardSellEvents(nil, activeKey == nil, postedLoc)
end

function AHTabs.Sync()
	if not Search.IsOpen() then return end
	if not ensureCreated() then return end
	getExternalLibAHTab()
	placeSideTab()
	if not recheckDue and C_Timer and C_Timer.After then
		recheckDue = true
		C_Timer.After(SIDE_RECHECK, function()
			recheckDue = false
			placeSideTab()
		end)
	end
	syncModeBar()
	if mainHolder and mainHolder:IsShown() then
		if not (activeKey and tabEnabled(activeKey)) then
			activateMode(firstEnabledMode())
		else
			setHolderTitle(mainHolder, tabTitle(activeKey))
		end
	end
end

function AHTabs.Select(key)
	if not AHTabs.IsActive() then return false end
	AHTabs.Sync()
	key = (TAB_SPECS[key] and tabEnabled(key)) and key or firstEnabledMode()
	if not key then return false end
	return selectCraftonomicsTab(key)
end

function AHTabs.Refresh()
	local updated = syncResultNeeds()
	if isShopShown() then
		if shopUI.drawLists then shopUI.drawLists() end
		if updated then drawResults() end
		if ns.BuyPane and ns.BuyPane.RefreshNeed then ns.BuyPane.RefreshNeed() end
	end
end

-- Switches to the embedded Shopping mode, selects `listName`, and live-searches
-- its auctionable items right inside the two-pane results table.
function AHTabs.SearchShoppingList(listName, isPermanent)
	if not AHTabs.IsActive() then return false end
	if not tabEnabled("shop") then return false end
	if not AHTabs.Select("shop") then return false end
	searchListByName(listName, isPermanent)
	return true
end

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("ITEM_KEY_ITEM_INFO_RECEIVED")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:SetScript("OnEvent", function(_, event)
	if event == "AUCTION_HOUSE_CLOSED" then
		wipe(pausedSellEvents)
		closeInlineBuy(true)
		clearBuyWalk()
		stopShopSearch()
		shopUI.results = {}
		shopUI.selectedList = nil
		shopUI.selectedPermanent = nil
		shopUI.statusMessage = nil
		shopUI.hasUnnamed = false
		shopUI.listHasUnnamed = false
		shopUI.listNameTries = 0
		returnToShop = false
		deactivateToBlizzard()
		return
	end
	if not isShopShown() then return end
	if not (shopUI.hasUnnamed or shopUI.listHasUnnamed) or shopUI.nameRefreshDue then return end
	shopUI.nameRefreshDue = true
	C_Timer.After(0.15, function()
		shopUI.nameRefreshDue = false
		if not isShopShown() then return end
		if shopUI.listHasUnnamed and shopUI.drawLists then
			shopUI.drawLists()
		end
		if shopUI.hasUnnamed then
			local stillUnnamed, changed = false, false
			for _, row in ipairs(shopUI.results or {}) do
				if row.unnamed then
					if resolveRowInfo(row) then changed = true else stillUnnamed = true end
				end
			end
			shopUI.hasUnnamed = stillUnnamed
			if changed then drawResults() end
		end
	end)
end)

if ns.Transmog and ns.Transmog.Watch then
	ns.Transmog.Watch(function()
		if not (isShopShown() and shopUI.results and #shopUI.results > 0) then return end
		local tmog = ns.Transmog
		for _, row in ipairs(shopUI.results) do
			row.tmogStatus = tmog.Status(row.itemID, row.itemKey)
		end
		drawResults()
	end)
end
