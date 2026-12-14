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
