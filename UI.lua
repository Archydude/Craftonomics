-- Craftonomics: shared UI frame helpers (windows, scroll lists, sort arrows).
local _, ns = ...

local UI = {}
ns.UI = UI

local DEFAULT_SCROLLBAR_GAP = 6
local DEFAULT_ARROW_SIZE = 10

-- Creates a sort-direction arrow texture using Blizzard's AH sort arrow atlas
-- with a Classic texture fallback.
function UI.CreateSortArrow(parent, size)
	local arrow = parent:CreateTexture(nil, "OVERLAY")
	size = size or DEFAULT_ARROW_SIZE
	arrow:SetSize(size, size)
	local atlas = ns.ICONS and ns.ICONS.SORT_ARROW_ATLAS or "auctionhouse-ui-sortarrow"
	local file = ns.ICONS and ns.ICONS.SORT_ARROW_FILE or "Interface\\Buttons\\UI-SortArrow"
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
		arrow:SetAtlas(atlas)
	else
		arrow:SetTexture(file)
	end
	arrow:Hide()
	return arrow
end

-- Flips and positions a sort arrow next to a header's text.
function UI.PositionSortArrow(arrow, ascending, anchor, textWidth, left, gap)
	if ascending then arrow:SetTexCoord(0, 1, 1, 0) else arrow:SetTexCoord(0, 1, 0, 1) end
	arrow:ClearAllPoints()
	gap = gap or 3
	if left then
		arrow:SetPoint("LEFT", anchor, "LEFT", textWidth + gap, 0)
	else
		arrow:SetPoint("RIGHT", anchor, "RIGHT", -textWidth - gap, 0)
	end
end

-- Creates a WowScrollBoxList paired with a MinimalScrollBar and linear view.
-- Anchors TOPLEFT/BOTTOMRIGHT to `anchor` when provided.
function UI.CreateScrollList(parent, rowHeight, initializer, anchor, topPad, bottomPad, leftPad, rightPad, rowTemplate)
	local scrollBox = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
	if anchor then
		scrollBox:SetPoint("TOPLEFT", anchor, "TOPLEFT", leftPad or 0, -(topPad or 0))
		scrollBox:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -(rightPad or 20), bottomPad or 0)
	end
	local scrollBar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", DEFAULT_SCROLLBAR_GAP, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", DEFAULT_SCROLLBAR_GAP, 0)
	local scrollView = CreateScrollBoxListLinearView()
	scrollView:SetElementExtent(rowHeight)
	scrollView:SetElementInitializer(rowTemplate or "Button", initializer)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, scrollView)
	return scrollBox, scrollBar, scrollView
end

-- Creates a movable, Escape-closable ButtonFrameTemplate window styled with
-- Craftonomics' AH slate background.
function UI.CreateWindow(name, title, width, height, opts)
	opts = opts or {}
	local frame = CreateFrame("Frame", name, opts.parent or UIParent, "ButtonFrameTemplate")
	if ButtonFrameTemplate_HidePortrait then ButtonFrameTemplate_HidePortrait(frame) end
	if ns.StyleWindow then ns.StyleWindow(frame) end
	if title and frame.SetTitle then frame:SetTitle(title) end
	if width and height then frame:SetSize(width, height) end
	if not opts.noCenter then frame:SetPoint("CENTER") end
	frame:SetFrameStrata(opts.strata or "HIGH")
	frame:SetToplevel(true)
	frame:SetMovable(true)
	if opts.minWidth and opts.minHeight then
		if frame.SetResizable then frame:SetResizable(true) end
		if frame.SetResizeBounds then
			frame:SetResizeBounds(opts.minWidth, opts.minHeight, opts.maxWidth, opts.maxHeight)
		else
			if frame.SetMinResize then frame:SetMinResize(opts.minWidth, opts.minHeight) end
			if frame.SetMaxResize then frame:SetMaxResize(opts.maxWidth, opts.maxHeight) end
		end
	end
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", opts.onDragStart or frame.StartMoving)
	frame:SetScript("OnDragStop", opts.onDragStop or frame.StopMovingOrSizing)
	frame:Hide()
	if name and not opts.noSpecialFrame then tinsert(UISpecialFrames, name) end
	return frame
end

local searchBoxes = {}
local searchLinkHooked = false

-- Extracts a plain searchable name from a WoW item/spell/pet link or plain text,
-- stripping quality-tier atlas markup, textures, and color codes.
function UI.CleanLinkName(text)
	if type(text) ~= "string" or text == "" then return nil end
	local name = text:match("|h%[(.-)%]|h") or text
	if text:find("|Henchant:", 1, true) then
		name = name:gsub("^[^:]+:%s*", "")
	end
	name = name:gsub("|A.-|a", ""):gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	name = strtrim and strtrim(name) or name:match("^%s*(.-)%s*$")
	return name ~= "" and name or nil
end

local function onInsertLink(text)
	local name = UI.CleanLinkName(text)
	if not name then return end
	for _, entry in ipairs(searchBoxes) do
		local box = entry.box
		if box and box.IsVisible and box:IsVisible() and box.HasFocus and box:HasFocus() then
			if ns.TaintTrace then ns.TaintTrace("ui:insertLink") end
			if entry.onLink then pcall(entry.onLink, text, name) end
			if not box.GetText or box:GetText() ~= name then
				box:SetText(name)
			end
			if box.SetCursorPosition then box:SetCursorPosition(#name) end
			-- Never call StackSplitFrame:Hide()/Cancel() from addon code: StackSplitMixin:OnHide
			-- writes `self.owner.hasStackSplit = 0` tainted onto the bag ItemButton, which later
			-- taints ContainerFrameItemButtonMixin:OnHide -> ContainerFrameSettingsManager.bagsShown
			-- -> BankFrame:OnShow -> BankPanel.bankType, breaking UseContainerItem.
			if C_Timer and C_Timer.After then
				C_Timer.After(0, function()
					if box:IsVisible() and box.SetFocus then box:SetFocus() end
				end)
			end
			return
		end
	end
end

local function insertLinkInChat(link)
	if type(link) == "number" or (type(link) == "string" and not link:find("|H", 1, true)) then
		local id = type(link) == "number" and link or tonumber(link:match("^item:(%d+)$"))
		local full
		if id and C_Item and C_Item.GetItemInfo then
			full = select(2, C_Item.GetItemInfo(id))
		end
		if not full then return false end
		link = full
	end
	local chatUtil = _G.ChatFrameUtil
	if chatUtil and chatUtil.InsertLink and chatUtil.InsertLink(link) then return true end
	if _G.ChatEdit_InsertLink and _G.ChatEdit_InsertLink(link) then return true end
	return false
end

-- Taint-safe replacement for HandleModifiedItemClick(link):
-- - CHATLINK (Shift-click) inserts directly via ChatFrameUtil/ChatEdit_InsertLink.
-- - DRESSUP (Ctrl-click) previews via SideDressUpFrame (when genuinely ready),
--   an already-open DressUpFrame in player mode (in-place update without
--   ShowUIPanel), or Craftonomics' own taint-free 3D DressUpModel preview window
--   (ns.Transmog.Preview). Never calls ShowUIPanel(DressUpFrame), which taints
--   FramePositionDelegate.left and later taints BankFrame:OnShow -> bankType.
function UI.HandleModifiedItemClick(link, itemKey)
	if not link then return false end
	if ns.TaintTrace then ns.TaintTrace("ui:modclick") end
	local mod = _G.IsModifiedClick
	if mod and mod("CHATLINK") then
		return insertLinkInChat(link)
	end
	if mod and mod("DRESSUP") then
		local isFullLink = type(link) == "string" and link:find("|H", 1, true) ~= nil
		local side = _G.SideDressUpFrame
		local parent = side and side.parentFrame
		local sideReady = isFullLink and parent ~= nil and (
			(parent.ShouldAcceptDressUp and parent:ShouldAcceptDressUp())
			or (not parent.ShouldAcceptDressUp and parent.IsShown and parent:IsShown())
		)
		if sideReady then
			local dress = _G.DressUpLink or _G.DressUpItemLink
			if dress and dress(link) then return true end
		end
		local main = _G.DressUpFrame
		local mainReady = isFullLink and main and main.IsShown and main:IsShown()
			and (not main.GetMode or main:GetMode() == "player")
		if mainReady and _G.DressUpItemLink and _G.DressUpItemLink(link) then
			return true
		end
		if ns.Transmog and ns.Transmog.Preview then
			return ns.Transmog.Preview(link, itemKey)
		end
		return false
	end
	return insertLinkInChat(link)
end

local function ensureSearchLinkHook()
	if searchLinkHooked or not hooksecurefunc then return end
	local hooked = false
	local chatUtil = _G.ChatFrameUtil
	if chatUtil and chatUtil.InsertLink then
		hooksecurefunc(chatUtil, "InsertLink", onInsertLink)
		hooked = true
	end
	if type(_G.ChatEdit_InsertLink) == "function" then
		hooksecurefunc("ChatEdit_InsertLink", onInsertLink)
		hooked = true
	end
	if hooked then searchLinkHooked = true end
end

-- Registers a Craftonomics search EditBox so Shift-clicking an item while the
-- box is focused pastes the item's clean name into it (taint-free post-hook).
-- Optional `onLink(rawLink, cleanName)` runs before the text is updated.
function UI.RegisterSearchBox(editBox, onLink)
	if not editBox then return end
	for _, existing in ipairs(searchBoxes) do
		if existing.box == editBox then
			existing.onLink = onLink or existing.onLink
			return
		end
	end
	searchBoxes[#searchBoxes + 1] = { box = editBox, onLink = onLink }
	ensureSearchLinkHook()
end
