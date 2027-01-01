-- Craftonomics: transmog appearance helpers and a taint-free 3D character
-- preview window (DressUpModel) for Ctrl-clicking items anywhere in
-- Craftonomics without calling ShowUIPanel(DressUpFrame).
local _, ns = ...

local Transmog = {}
ns.Transmog = Transmog

local format = string.format
local Color = ns.Color

local TRANSMOG_ICON_PATH = "Interface\\Minimap\\Tracking\\Transmogrifier"
local TRANSMOG_ICON = format("|T%s:14:14|t", TRANSMOG_ICON_PATH)
local SOURCE_ICON = format("|T%s:14:14:0:0:64:64:0:64:0:64:120:200:255|t", TRANSMOG_ICON_PATH)

-- Equipment slots that cannot be visibly tried on or transmogged on a character model.
local NON_DRESSABLE_SLOTS = {
	[""] = true,
	INVTYPE_NON_EQUIP = true,
	INVTYPE_NON_EQUIP_IGNORE = true,
	INVTYPE_NECK = true,
	INVTYPE_FINGER = true,
	INVTYPE_TRINKET = true,
	INVTYPE_BAG = true,
	INVTYPE_AMMO = true,
	INVTYPE_QUIVER = true,
	INVTYPE_RELIC = true,
	INVTYPE_PROFESSION_GEAR = true,
	INVTYPE_PROFESSION_TOOL = true,
}

-- Shared filter options for Sniper, AH Shopping browse, and Offline AH.
Transmog.FILTERS = {
	{ key = "all", label = "All items" },
	{ key = "uncollected", label = "Uncollected appearances" },
	{ key = "source", label = "Uncollected sources" },
	{ key = "collected", label = "Collected appearances" },
}

local statusCache = {} -- cacheKey -> "uncollected" | "source" | "collected" | false
local watchers = {}

---------------------------------------------------------------------------
-- Item link & transmog collection status
---------------------------------------------------------------------------

function Transmog.Supported()
	return C_TransmogCollection ~= nil and C_TransmogCollection.GetItemInfo ~= nil
end

function Transmog.ExtractItemID(linkOrID)
	if type(linkOrID) == "number" then
		return linkOrID > 0 and linkOrID or nil
	end
	if type(linkOrID) == "string" then
		local id = tonumber(linkOrID:match("|Hitem:(%d+)"))
			or tonumber(linkOrID:match("^item:(%d+)"))
			or tonumber(linkOrID:match("^(%d+)$"))
		if id and id > 0 then return id end
	end
	return nil
end

function Transmog.ResolveLink(linkOrID, itemKey)
	if type(linkOrID) == "string" and linkOrID:find("|Hitem:", 1, true) then
		return linkOrID, Transmog.ExtractItemID(linkOrID)
	end
	local itemID = Transmog.ExtractItemID(linkOrID) or (itemKey and itemKey.itemID)
	if not (itemID and itemID > 0) then return nil, nil end
	if C_Item and C_Item.GetItemInfo then
		local _, fullLink = C_Item.GetItemInfo(itemID)
		if fullLink then return fullLink, itemID end
	end
	return "item:" .. itemID, itemID
end

function Transmog.IsDressable(linkOrID, itemKey)
	local link, itemID = Transmog.ResolveLink(linkOrID, itemKey)
	if not (link or itemID) then return false end
	if C_Item and C_Item.IsDressableItemByID then
		local ok, dressable = pcall(C_Item.IsDressableItemByID, itemID or link)
		if ok and dressable ~= nil then return dressable == true end
	end
	if _G.IsDressableItem then
		local ok, dressable = pcall(_G.IsDressableItem, link or itemID)
		if ok and dressable ~= nil then return dressable == true end
	end
	if C_Item and C_Item.GetItemInfoInstant then
		local _, _, _, equipLoc = C_Item.GetItemInfoInstant(itemID or link)
		if equipLoc ~= nil then
			return not NON_DRESSABLE_SLOTS[equipLoc]
		end
	end
	return false
end

function Transmog.IsUsable(itemID, link)
	local query = link or itemID
	if not query then return true end
	if C_Item and C_Item.IsUsableItem then
		local ok, usable, noMana = pcall(C_Item.IsUsableItem, query)
		if ok and usable ~= nil then return usable == true or noMana == true end
	end
	return true
end

local function checkSourceCollected(transmog, appearanceID, sourceID)
	if not sourceID then return nil end
	if transmog.PlayerHasTransmogItemModifiedAppearance
		and transmog.PlayerHasTransmogItemModifiedAppearance(sourceID) then
		return "collected"
	end
	if transmog.GetAppearanceInfoBySource then
		local info = transmog.GetAppearanceInfoBySource(sourceID)
		if info then
			return info.appearanceIsCollected and "source" or "uncollected"
		end
	end
	local visualID = appearanceID
	if transmog.GetSourceInfo then
		local sourceInfo = transmog.GetSourceInfo(sourceID)
		if sourceInfo then
			if sourceInfo.isCollected then return "collected" end
			if not visualID or visualID == 0 then visualID = sourceInfo.visualID end
		end
	end
	if visualID and visualID ~= 0 and transmog.GetAllAppearanceSources
		and transmog.PlayerHasTransmogItemModifiedAppearance then
		local sources = transmog.GetAllAppearanceSources(visualID)
		if type(sources) == "table" then
			for _, sid in ipairs(sources) do
				if transmog.PlayerHasTransmogItemModifiedAppearance(sid) then
					return "source"
				end
			end
		end
	end
	return "uncollected"
end

local function checkEnsembleStatus(transmog, query)
	local sets = _G.C_TransmogSets
	if not (C_Item and C_Item.GetItemLearnTransmogSet and sets and sets.GetAllSourceIDs) then
		return nil
	end
	local okSet, setID = pcall(C_Item.GetItemLearnTransmogSet, query)
	if not (okSet and setID and setID > 0) then return nil end
	local okSrc, sources = pcall(sets.GetAllSourceIDs, setID)
	if not (okSrc and type(sources) == "table" and #sources > 0) then return nil end
	local hasUncollectedVisual, hasUncollectedSource = false, false
	for _, sid in ipairs(sources) do
		local st = checkSourceCollected(transmog, nil, sid)
		if st == "uncollected" then
			hasUncollectedVisual = true
			break
		elseif st == "source" then
			hasUncollectedSource = true
		end
	end
	if hasUncollectedVisual then return "uncollected" end
	if hasUncollectedSource then return "source" end
	return "collected"
end

-- Item classes that can possibly grant a transmog appearance (Weapon, Armor,
-- or Consumable/Misc items such as Transmog Ensembles). All other classes
-- (Trade Goods, Gems, Recipes, Reagents, Containers, etc.) are skipped in O(1).
local TRANSMOG_CLASSES = { [0] = true, [2] = true, [4] = true, [15] = true }

-- Returns "uncollected" (appearance not collected), "source" (visual known from
-- another item, this specific source not collected), "collected" (source owned),
-- or nil (not a transmoggable item or unsupported client).
function Transmog.Status(linkOrID, itemKey)
	local transmog = C_TransmogCollection
	if not (transmog and transmog.GetItemInfo) then return nil end

	local isFullLink = type(linkOrID) == "string" and linkOrID:find("|Hitem:", 1, true) ~= nil
	local itemID = Transmog.ExtractItemID(linkOrID) or (itemKey and itemKey.itemID)
	if not (isFullLink or itemID) then return nil end

	local cacheKey = isFullLink and linkOrID or itemID
	local cached = statusCache[cacheKey]
	if cached ~= nil then
		return cached or nil
	end

	-- Fast O(1) class pre-filter: avoid calling C_TransmogCollection on herbs,
	-- ore, potions, gems, recipes, containers, etc.
	if itemID and C_Item and C_Item.GetItemInfoInstant then
		local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(itemID)
		if classID ~= nil and not TRANSMOG_CLASSES[classID] then
			statusCache[cacheKey] = false
			return nil
		end
	end

	-- C_TransmogCollection.GetItemInfo accepts numeric itemID directly without
	-- needing an expensive C_Item.GetItemInfo call; full links preserve bonusIDs.
	local query = isFullLink and linkOrID or itemID

	local ok, appearanceID, sourceID = pcall(transmog.GetItemInfo, query)
	local result
	if ok and sourceID then
		result = checkSourceCollected(transmog, appearanceID, sourceID)
	else
		result = checkEnsembleStatus(transmog, query)
	end

	-- Don't negative-cache items whose item data hasn't finished loading yet.
	if result ~= nil then
		statusCache[cacheKey] = result
	elseif not itemID or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)) then
		statusCache[cacheKey] = false
	end
	return result
end

function Transmog.MatchesFilter(filterMode, linkOrID, itemKey)
	if not filterMode or filterMode == "all" then return true end
	if not Transmog.Supported() then return true end
	local st = Transmog.Status(linkOrID, itemKey)
	if filterMode == "uncollected" then
		return st == "uncollected"
	elseif filterMode == "source" then
		return st == "uncollected" or st == "source"
	elseif filterMode == "collected" then
		return st == "collected" or st == "source"
	end
	return true
end

function Transmog.Badge(status, showSource)
	if status == "uncollected" then return TRANSMOG_ICON end
	if status == "source" and showSource then return SOURCE_ICON end
	return ""
end

function Transmog.TooltipLine(status)
	if status == "uncollected" then
		return TRANSMOG_ICON .. " |cffff80ffYou haven't collected this appearance|r"
	elseif status == "source" then
		return SOURCE_ICON .. " " .. Color("simulated", "Appearance known (uncollected item source)")
	elseif status == "collected" then
		return Color("muted", "Appearance already collected")
	end
	return nil
end

function Transmog.InvalidateCache()
	wipe(statusCache)
end

function Transmog.Watch(fn)
	if type(fn) ~= "function" then return end
	for _, existing in ipairs(watchers) do
		if existing == fn then return end
	end
	watchers[#watchers + 1] = fn
end

---------------------------------------------------------------------------
-- Taint-free 3D Character Preview Window (DressUpModel)
---------------------------------------------------------------------------
do
	local WIDTH, HEIGHT = 324, 448
	local HEADER_H = 44
	local FOOTER_H = 34
	local SIDE = 10

	local frame, model, itemBtn, itemIcon, itemNameText, statusText, sheatheBtn
	local currentLink, currentID, currentKey, pendingID
	local initializedModel, sheathed, zoomLevel, openedAtAH = false, true, 0, false
	local dragging, dragStartX, dragStartFacing = false, 0, 0

	local function anchorFrame(f)
		f:ClearAllPoints()
		local ah = ns.AuctionSearch and ns.AuctionSearch.GameWindow and ns.AuctionSearch.GameWindow()
		local target
		if ah and ah.IsShown and ah:IsShown() then
			target = ah
			openedAtAH = true
		else
			openedAtAH = false
			local browser = _G.CraftonomicsPriceBrowser
			if browser and browser.IsShown and browser:IsShown() then
				target = browser
			end
		end
		if target then
			local rightEdge = target.GetRight and target:GetRight() or 0
			local screenW = UIParent and UIParent.GetWidth and UIParent:GetWidth() or 1280
			local xOff = target == ah and 38 or 8
			if rightEdge > 0 and (rightEdge + xOff + WIDTH) <= (screenW - 8) then
				f:SetPoint("TOPLEFT", target, "TOPRIGHT", xOff, 0)
			else
				f:SetPoint("TOPRIGHT", target, "TOPLEFT", -8, 0)
			end
		else
			f:SetPoint("CENTER")
		end
	end

	local function updateHeader()
		if not frame then return end
		local id = currentID
		local name, link, quality, icon
		if currentLink and C_Item and C_Item.GetItemInfo then
			local n, l, q, _, _, _, _, _, _, tex = C_Item.GetItemInfo(currentLink)
			name, link, quality, icon = n, l, q, tex
		end
		if (not name or name == "") and id then
			name = (ns.Format and ns.Format.ItemName and ns.Format.ItemName(id))
				or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id))
		end
		if not icon and id and C_Item and C_Item.GetItemIconByID then
			icon = C_Item.GetItemIconByID(id)
		end
		if quality == nil and id and C_Item and C_Item.GetItemQualityByID then
			quality = C_Item.GetItemQualityByID(id)
		end
		if link and not (currentLink and currentLink:find("|Hitem:", 1, true)) then
			currentLink = link
		end

		itemIcon:SetTexture(icon or ns.SCROLL_ICON)
		local display = (name and name ~= "") and name or (id and format("Item #%d", id) or "Item Preview")
		if quality ~= nil and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality] then
			display = ITEM_QUALITY_COLORS[quality].hex .. display .. "|r"
		elseif id and ns.Format and ns.Format.RarityColored then
			display = ns.Format.RarityColored(id, display)
		end
		itemNameText:SetText(display)

		local st = Transmog.Status(currentLink or id, currentKey)
		if st == "uncollected" then
			statusText:SetText(TRANSMOG_ICON .. " |cffff80ffUncollected appearance|r")
		elseif st == "source" then
			statusText:SetText(SOURCE_ICON .. " " .. Color("simulated", "New source (look known)"))
		elseif st == "collected" then
			statusText:SetText(Color("good", "Appearance collected"))
		else
			statusText:SetText(Color("muted", "Drag to rotate  ·  Scroll to zoom"))
		end
	end

	local function resetPlayerModel()
		if not model then return end
		if model.SetUnit then pcall(model.SetUnit, model, "player") end
		if model.Dress then pcall(model.Dress, model) end
		if model.SetFacing then pcall(model.SetFacing, model, 0) end
		zoomLevel = 0
		if model.SetPortraitZoom then pcall(model.SetPortraitZoom, model, 0) end
		if model.SetSheathed then pcall(model.SetSheathed, model, sheathed) end
		initializedModel = true
	end

	local function tryOnCurrent()
		if not (model and (currentLink or currentID)) then return end
		local arg = currentLink or ("item:" .. tostring(currentID))
		local appliedEnsemble = false
		local sets = _G.C_TransmogSets
		if model.TryOn and C_Item and C_Item.GetItemLearnTransmogSet and sets and sets.GetAllSourceIDs then
			local okSet, setID = pcall(C_Item.GetItemLearnTransmogSet, arg)
			if okSet and setID and setID > 0 then
				local okSrc, sources = pcall(sets.GetAllSourceIDs, setID)
				if okSrc and type(sources) == "table" and #sources > 0 then
					for _, sid in ipairs(sources) do
						pcall(model.TryOn, model, sid)
					end
					appliedEnsemble = true
				end
			end
		end
		if not appliedEnsemble and model.TryOn then
			pcall(model.TryOn, model, arg)
		end
		-- If only a bare item string was available, request full item data so we
		-- can re-apply once the client finishes caching it.
		if currentID and (not currentLink or not currentLink:find("|Hitem:", 1, true)) then
			pendingID = currentID
			if C_Item and C_Item.RequestLoadItemDataByID then
				pcall(C_Item.RequestLoadItemDataByID, currentID)
			end
		else
			pendingID = nil
		end
	end

	local function updateSheatheButton()
		if sheatheBtn then
			sheatheBtn:SetText(sheathed and "Draw" or "Sheathe")
		end
	end

	local function createPreviewWindow()
		local f = ns.UI.CreateWindow("CraftonomicsPreviewFrame", "Item Preview", WIDTH, HEIGHT, { noCenter = true })

		local header = CreateFrame("Frame", nil, f)
		header:SetPoint("TOPLEFT", SIDE, -28)
		header:SetPoint("TOPRIGHT", -SIDE, -28)
		header:SetHeight(HEADER_H)

		itemBtn = CreateFrame("Button", nil, header)
		itemBtn:SetAllPoints()
		itemBtn:SetScript("OnEnter", function(self)
			if not (currentLink or currentID) then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if currentLink and currentLink:find("|Hitem:", 1, true) then
				GameTooltip:SetHyperlink(currentLink)
			elseif currentID then
				GameTooltip:SetItemByID(currentID)
			end
			GameTooltip:Show()
		end)
		itemBtn:SetScript("OnLeave", GameTooltip_Hide)
		itemBtn:SetScript("OnClick", function()
			if IsModifiedClick and IsModifiedClick("CHATLINK") and currentLink then
				local chatUtil = _G.ChatFrameUtil
				if chatUtil and chatUtil.InsertLink and chatUtil.InsertLink(currentLink) then return end
				if _G.ChatEdit_InsertLink then _G.ChatEdit_InsertLink(currentLink) end
			end
		end)

		itemIcon = itemBtn:CreateTexture(nil, "ARTWORK")
		itemIcon:SetSize(32, 32)
		itemIcon:SetPoint("LEFT", 2, 0)
		itemIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

		itemNameText = itemBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		itemNameText:SetPoint("TOPLEFT", itemIcon, "TOPRIGHT", 8, -1)
		itemNameText:SetPoint("RIGHT", -2, 0)
		itemNameText:SetJustifyH("LEFT")
		itemNameText:SetWordWrap(false)

		statusText = itemBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		statusText:SetPoint("TOPLEFT", itemNameText, "BOTTOMLEFT", 0, -3)
		statusText:SetPoint("RIGHT", -2, 0)
		statusText:SetJustifyH("LEFT")
		statusText:SetWordWrap(false)

		local inset = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
		ns.StyleInset(inset)
		inset:SetPoint("TOPLEFT", SIDE - 2, -(28 + HEADER_H + 2))
		inset:SetPoint("BOTTOMRIGHT", -(SIDE - 2), FOOTER_H + 6)

		model = CreateFrame("DressUpModel", nil, inset)
		model:SetPoint("TOPLEFT", 4, -4)
		model:SetPoint("BOTTOMRIGHT", -4, 4)
		model:EnableMouse(true)
		if model.EnableMouseWheel then model:EnableMouseWheel(true) end
		model:SetScript("OnMouseDown", function(self, btn)
			local getCursor = _G.GetCursorPosition
			if btn == "LeftButton" and getCursor then
				dragging = true
				dragStartX = select(1, getCursor()) or 0
				dragStartFacing = (self.GetFacing and self:GetFacing()) or 0
			end
		end)
		model:SetScript("OnMouseUp", function(_, btn)
			if btn == "LeftButton" then dragging = false end
		end)
		model:SetScript("OnUpdate", function(self)
			local getCursor = _G.GetCursorPosition
			if not dragging or not getCursor then return end
			local curX = select(1, getCursor()) or dragStartX
			local facing = dragStartFacing + (curX - dragStartX) * 0.015
			if self.SetFacing then pcall(self.SetFacing, self, facing) end
		end)
		model:SetScript("OnMouseWheel", function(self, delta)
			zoomLevel = math.max(0, math.min(0.85, zoomLevel + (delta or 0) * 0.12))
			if self.SetPortraitZoom then pcall(self.SetPortraitZoom, self, zoomLevel) end
		end)

		local resetBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		resetBtn:SetText("Reset")
		resetBtn:SetSize(84, 24)
		resetBtn:SetPoint("BOTTOMLEFT", SIDE, 10)
		resetBtn:SetScript("OnClick", function()
			resetPlayerModel()
		end)

		local undressBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		undressBtn:SetText("Undress")
		undressBtn:SetSize(92, 24)
		undressBtn:SetPoint("LEFT", resetBtn, "RIGHT", 6, 0)
		undressBtn:SetScript("OnClick", function()
			if model and model.Undress then pcall(model.Undress, model) end
			tryOnCurrent()
		end)

		sheatheBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		sheatheBtn:SetSize(96, 24)
		sheatheBtn:SetPoint("BOTTOMRIGHT", -SIDE, 10)
		sheatheBtn:SetScript("OnClick", function()
			sheathed = not sheathed
			if model and model.SetSheathed then pcall(model.SetSheathed, model, sheathed) end
			updateSheatheButton()
		end)
		updateSheatheButton()

		f:SetScript("OnHide", function()
			dragging = false
			initializedModel = false
			pendingID = nil
			GameTooltip:Hide()
		end)

		return f
	end

	function Transmog.Preview(linkOrID, itemKey)
		if not Transmog.IsDressable(linkOrID, itemKey) then return false end
		local link, itemID = Transmog.ResolveLink(linkOrID, itemKey)
		if not (link or itemID) then return false end

		frame = frame or createPreviewWindow()
		local wasShown = frame:IsShown()
		currentLink, currentID, currentKey = link, itemID, itemKey

		if not wasShown then
			anchorFrame(frame)
			frame:Show()
			resetPlayerModel()
		elseif not initializedModel then
			resetPlayerModel()
		end

		updateHeader()
		tryOnCurrent()
		return true
	end

	function Transmog.ClosePreview()
		if frame and frame:IsShown() then frame:Hide() end
	end

	function Transmog.IsPreviewShown()
		return frame ~= nil and frame:IsShown() == true
	end

	function Transmog.PreviewFrame()
		return frame
	end

	function Transmog.PreviewModel()
		return model
	end

	-- Internal callbacks for async item data load & collection updates.
	Transmog._onItemLoaded = function(loadedID)
		if not (frame and frame:IsShown() and pendingID and loadedID == pendingID) then return end
		local fullLink
		if C_Item and C_Item.GetItemInfo then
			fullLink = select(2, C_Item.GetItemInfo(loadedID))
		end
		if fullLink then
			currentLink = fullLink
			pendingID = nil
			updateHeader()
			if model and model.TryOn then pcall(model.TryOn, model, fullLink) end
		end
	end

	Transmog._onCollectionChanged = function()
		if frame and frame:IsShown() then updateHeader() end
	end

	Transmog._onAHClosed = function()
		if openedAtAH and frame and frame:IsShown() then frame:Hide() end
	end
end

---------------------------------------------------------------------------
-- Events (invalidate status cache on collection changes & notify UIs)
---------------------------------------------------------------------------

local notifyDue = false
local function notifyWatchers()
	if notifyDue then return end
	notifyDue = true
	local function fire()
		notifyDue = false
		if Transmog._onCollectionChanged then Transmog._onCollectionChanged() end
		for _, fn in ipairs(watchers) do pcall(fn) end
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(0.2, fire)
	else
		fire()
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("TRANSMOG_COLLECTION_SOURCE_ADDED")
events:RegisterEvent("TRANSMOG_COLLECTION_SOURCE_REMOVED")
events:RegisterEvent("TRANSMOG_COLLECTION_UPDATED")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("ITEM_DATA_LOAD_RESULT")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:SetScript("OnEvent", function(_, event, arg1, arg2)
	if event == "AUCTION_HOUSE_CLOSED" then
		if Transmog._onAHClosed then Transmog._onAHClosed() end
		return
	end
	if event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
		if arg1 and arg2 ~= false then
			statusCache[arg1] = nil
			if Transmog._onItemLoaded then Transmog._onItemLoaded(arg1) end
		end
		return
	end
	wipe(statusCache)
	notifyWatchers()
end)
