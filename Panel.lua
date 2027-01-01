-- Craftonomics: the panel next to the profession window. Draws the tables built
-- by Model.lua; the math lives there.
local _, ns = ...

local Panel = {}
ns.Panel = Panel

local Layout = ns.Layout
local Color, Money, Item = ns.Color, ns.Format.Money, ns.Format.Item
local format = string.format

-- Auctionator prices this many days old or older show in red.
local C = {}
C.STALE_DAYS = 3

-- The model on screen (Results.lua matches crafts against it), or nil.
Panel.current = nil

local frame
local refreshQueued = false

-- The Crafts box: how many crafts the crafting page's numbers are for, and the
-- recipe it was typed on (another recipe starts at 1 again).
local crafts, craftsKey = 1, nil
-- The multi-craft batch currently running (from Results.lua): persists across
-- recipe switches so switching away and back restores the remaining count.
local activeBatch = { recipeID = nil, left = 0, at = 0 }
C.ACTIVE_GRACE = 5

local function activeCraftCount(recipeID)
	if not (recipeID and activeBatch.recipeID == recipeID and activeBatch.left > 0) then return end
	local recasts = C_TradeSkillUI and C_TradeSkillUI.GetRemainingRecasts and C_TradeSkillUI.GetRemainingRecasts() or 0
	local casting = UnitCastingInfo and UnitCastingInfo("player") ~= nil
	if recasts > 0 or casting or (GetTime() - activeBatch.at < C.ACTIVE_GRACE) then
		return activeBatch.left
	end
	activeBatch.recipeID, activeBatch.left = nil, 0
end
-- What this drawing is for: that many crafts (1 on an order), and what's missing
-- for them.
local count, shownMissing = 1, nil

---------------------------------------------------------------------------
-- Fonts, built from the game's own so they follow its font choice
---------------------------------------------------------------------------

local function makeFont(name, base, extra)
	local font = CreateFont(name)
	font:CopyFontObject(base)
	local path, size, flags = base:GetFont()
	font:SetFont(path, size + extra, flags or "")
	return font
end

local fonts = {
	body = makeFont("CraftonomicsBodyFont", GameFontHighlightSmall, 4),
	heading = makeFont("CraftonomicsHeadingFont", GameFontNormalSmall, 4), -- gold section headings
	title = makeFont("CraftonomicsTitleFont", GameFontNormal, 4),
	total = makeFont("CraftonomicsTotalFont", GameFontNormalLarge, 4),     -- Profit / Loss
}
fonts.total:SetTextColor(0.94, 0.89, 0.80)

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local rows = {}
local rowCount = 0
local contentHeight = 0
local profitRow -- the Profit/Loss row, for the proc animation to start from
local procRow   -- "This craft made", after a proc: the animation starts from it instead

-- An invisible button over a row, for rows you can click.
local function createRowButton()
	local button = CreateFrame("Button", nil, frame)
	button:SetFrameLevel(frame:GetFrameLevel() + 2)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	local highlight = button:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	highlight:SetColorTexture(1, 1, 1, 0.08)
	button:SetScript("OnClick", function(self, mouseButton) self.onClick(mouseButton, self) end)
	button:SetScript("OnEnter", function(self)
		if not self.tooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		self.tooltip(GameTooltip)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	-- Keep the panel draggable from clickable rows too.
	button:RegisterForDrag("LeftButton")
	button:SetScript("OnDragStart", function() frame:GetScript("OnDragStart")(frame) end)
	button:SetScript("OnDragStop", function() frame:GetScript("OnDragStop")(frame) end)
	return button
end

-- A row's cart button, left of its amount: shops for what the row is short of.
C.CART_SIZE = 16
C.CART_GAP = 6
local function createCartButton()
	local button = CreateFrame("Button", nil, frame)
	button:SetSize(C.CART_SIZE, C.CART_SIZE)
	button:SetFrameLevel(frame:GetFrameLevel() + 4)
	if C_Texture.GetAtlasInfo("Perks-ShoppingCart") then
		button:SetNormalAtlas("Perks-ShoppingCart")
	else
		button:SetNormalTexture("Interface\\Icons\\INV_Misc_Bag_10")
	end
	button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	button:SetScript("OnClick", function(self) self.onClick() end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		self.tooltip(GameTooltip)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	return button
end

-- Adds a row: text on the left, an amount on the right. `onClick(mouseButton, button)`
-- and `tooltip(GameTooltip)` make the row clickable. `cart` ({ onClick, tooltip })
-- adds a cart button left of the amount. Returns the row.
local function addRow(left, right, font, onClick, tooltip, cart)
	rowCount = rowCount + 1
	local row = rows[rowCount]
	if not row then
		row = {
			left = frame:CreateFontString(nil, "OVERLAY"),
			right = frame:CreateFontString(nil, "OVERLAY"),
		}
		row.left:SetJustifyH("LEFT")
		row.right:SetJustifyH("RIGHT")
		rows[rowCount] = row
	end

	local y = -Layout.PAD_TOP - contentHeight
	row.left:ClearAllPoints()
	row.left:SetPoint("TOPLEFT", Layout.PAD_SIDE, y)
	row.right:ClearAllPoints()
	row.right:SetPoint("TOPRIGHT", -Layout.PAD_SIDE, y)
	row.left:SetFontObject(font or fonts.body)
	row.right:SetFontObject(font or fonts.body)
	row.right:SetText(right or "")
	row.left:SetText(left or "")

	-- Rows with an amount stay on one line (long names get cut); notes wrap.
	-- The first row leaves room for the options button and the Best crafts button.
	local hasAmount = right ~= nil and right ~= ""
	local reserved = hasAmount and (row.right:GetStringWidth() + 8)
		or (rowCount == 1 and (Layout.GEAR_SPACE + ns.BestCraftsList.HeaderSpace()) or 0)
	if cart then reserved = reserved + C.CART_SIZE + C.CART_GAP end
	row.left:SetWidth(Layout.WIDTH - 2 * Layout.PAD_SIDE - reserved)
	row.left:SetWordWrap(not hasAmount)

	-- Tall enough for wrapped notes and the bigger Profit/Loss font.
	local textHeight = math.max(row.left:GetStringHeight(), row.right:GetStringHeight())
	local height = math.max(Layout.LINE_HEIGHT, math.ceil(textHeight) + 3)
	contentHeight = contentHeight + height
	row.left:Show()
	row.right:Show()

	if onClick then
		row.button = row.button or createRowButton()
		row.button:ClearAllPoints()
		row.button:SetPoint("TOPLEFT", frame, "TOPLEFT", Layout.PAD_SIDE / 2, y + 2)
		row.button:SetPoint("RIGHT", frame, "RIGHT", -Layout.PAD_SIDE / 2, 0)
		row.button:SetHeight(height)
		row.button.onClick, row.button.tooltip = onClick, tooltip
		row.button:Show()
	elseif row.button then
		row.button:Hide()
	end

	if cart then
		row.cart = row.cart or createCartButton()
		row.cart:ClearAllPoints()
		row.cart:SetPoint("RIGHT", frame, "TOPRIGHT", -Layout.PAD_SIDE - row.right:GetStringWidth() - C.CART_GAP,
			y - height / 2 + 1)
		row.cart.onClick, row.cart.tooltip = cart.onClick, cart.tooltip
		row.cart:Show()
	elseif row.cart then
		row.cart:Hide()
	end
	return row
end

-- One Blizzard-style button across a row (the shopping list's), left-aligned.
-- `onClick(mouseButton, button)` and `tooltip(GameTooltip)` as for addRow.
C.BUTTON_HEIGHT = 22
local rowButton, rowButtonUsed
local function addButton(text, onClick, tooltip)
	if not rowButton then
		rowButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
		rowButton:SetFrameLevel(frame:GetFrameLevel() + 2)
		rowButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		rowButton:SetScript("OnClick", function(self, mouseButton) self.onClick(mouseButton, self) end)
		rowButton:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			self.tooltip(GameTooltip)
			GameTooltip:Show()
		end)
		rowButton:SetScript("OnLeave", GameTooltip_Hide)
	end
	rowButton:SetText(text)
	rowButton:SetSize(rowButton:GetFontString():GetUnboundedStringWidth() + 32, C.BUTTON_HEIGHT)
	rowButton:ClearAllPoints()
	rowButton:SetPoint("TOPLEFT", frame, "TOPLEFT", Layout.PAD_SIDE - 2, -Layout.PAD_TOP - contentHeight)
	rowButton.onClick, rowButton.tooltip = onClick, tooltip
	rowButton:Show()
	rowButtonUsed = true
	contentHeight = contentHeight + C.BUTTON_HEIGHT + 2
end

-- The Craft button, at the right of the shopping list button's row: starts the
-- crafts, as the game's own Create button does.
local craftButton, craftButtonUsed
-- The Max button, left of it: starts as many crafts as your materials make, as
-- the game's Create All button does, and fills in the Crafts box.
local maxButton
C.MAX_GAP = 4       -- between it and the Craft button
C.MAX_PADDING = 24  -- its width past its text
local craftsBox, setCrafts

-- Its text and whether it can be clicked follow the game's Create button and
-- amount box: "Craft", or "Craft 5" for more than one.
local function updateCraftButton()
	if not (craftButton and craftButton:IsShown()) then return end
	local amount = ns.Blizzard.CreateCount()
	craftButton:SetText(amount > 1 and format("Craft %d", amount) or "Craft")
	craftButton:SetWidth(craftButton:GetFontString():GetUnboundedStringWidth() + 32)
	craftButton:SetEnabled(ns.Blizzard.CanCreate())
	if not maxButton then return end
	-- Max says how many that is: "Max 30".
	local all = ns.Blizzard.CreateAllCount()
	maxButton:SetText(all and format("Max %d", all) or "Max")
	maxButton:SetWidth(maxButton:GetFontString():GetUnboundedStringWidth() + C.MAX_PADDING)
	maxButton:SetEnabled(all ~= nil)
end

local function showMaxTip(self)
	local all, reason = ns.Blizzard.CreateAllCount()
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:SetText("Craft max")
	if all then
		GameTooltip:AddLine(format(all > 1 and "Crafts this %d times: as many as your materials make, and sets the Crafts box to %d."
			or "Crafts this once: all your materials make.", all, all), 1, 1, 1, true)
		GameTooltip:AddLine("The same as the Create All button in the crafting window, with the materials picked there.",
			0.53, 0.53, 0.53, true)
	else
		GameTooltip:AddLine(reason or "You can't craft this right now.", 1, 0.3, 0.3, true)
	end
	GameTooltip:Show()
end

local function showCraftTip(self)
	local can, reason = ns.Blizzard.CanCreate()
	local amount = ns.Blizzard.CreateCount()
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:SetText("Craft")
	if can then
		GameTooltip:AddLine(amount > 1 and format("Crafts this %d times, with the materials picked in the crafting window.", amount)
			or "Crafts this once, with the materials picked in the crafting window.", 1, 1, 1, true)
		GameTooltip:AddLine("The same as the Create button there. The Crafts box sets how many, up to what you can "
			.. "make now.", 0.53, 0.53, 0.53, true)
	else
		GameTooltip:AddLine(reason or "You can't craft this right now.", 1, 0.3, 0.3, true)
	end
	GameTooltip:Show()
end

-- Puts the Craft button on the row that starts at `top`.
local function addCraftButton(top)
	if not craftButton then
		craftButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
		craftButton:SetFrameLevel(frame:GetFrameLevel() + 2)
		craftButton:SetHeight(C.BUTTON_HEIGHT)
		craftButton:SetMotionScriptsWhileDisabled(true)
		craftButton:SetScript("OnClick", function()
			GameTooltip:Hide()
			ns.Blizzard.Create()
		end)
		craftButton:SetScript("OnEnter", showCraftTip)
		craftButton:SetScript("OnLeave", GameTooltip_Hide)
		maxButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
		maxButton:SetFrameLevel(frame:GetFrameLevel() + 2)
		maxButton:SetHeight(C.BUTTON_HEIGHT)
		maxButton:SetMotionScriptsWhileDisabled(true)
		maxButton:SetPoint("RIGHT", craftButton, "LEFT", -C.MAX_GAP, 0)
		maxButton:SetScript("OnClick", function()
			GameTooltip:Hide()
			local all = ns.Blizzard.CreateAllCount()
			if not all then return end
			if craftsBox then craftsBox:ClearFocus() end
			setCrafts(all)
			ns.Blizzard.CreateAll()
		end)
		maxButton:SetScript("OnEnter", showMaxTip)
		maxButton:SetScript("OnLeave", GameTooltip_Hide)
	end
	craftButton:ClearAllPoints()
	craftButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -Layout.PAD_SIDE + 2, -Layout.PAD_TOP - top)
	craftButton:Show()
	maxButton:Show()
	craftButtonUsed = true
	updateCraftButton()
end

-- A little extra space that sets the next row apart.
-- The crafting strategy dropdown, on a row of its own with a label.
C.STRATEGY_WIDTH = 140
C.CONCENTRATION_WIDTH = 165 -- the concentration strategy's: its names are longer
C.IDLE_ALPHA = 0.45 -- how faded a dropdown is while it changes nothing for what's open
C.DROPDOWN_HEIGHT = 24

-- The panel's dropdowns, by name, made the first time they're needed, and the
-- ones this drawing shows (the rest are hidden after it).
local dropdowns, dropdownsUsed = {}, {}

-- A row with `label` on the left and a dropdown at its right end. `make(dropdown)`
-- sets up a new one: its menu, what it shows and its tooltip.
local function addDropdownRow(name, label, make)
	local dropdown = dropdowns[name]
	if not dropdown then
		dropdown = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
		dropdown:SetWidth(C.STRATEGY_WIDTH)
		dropdown:SetFrameLevel(frame:GetFrameLevel() + 2)
		make(dropdown)
		dropdown:HookScript("OnLeave", GameTooltip_Hide)
		dropdowns[name] = dropdown
	end
	local top = -Layout.PAD_TOP - contentHeight
	local row = addRow(label)
	row.left:ClearAllPoints()
	row.left:SetPoint("LEFT", frame, "TOPLEFT", Layout.PAD_SIDE, top - C.DROPDOWN_HEIGHT / 2)
	contentHeight = contentHeight - math.max(Layout.LINE_HEIGHT, math.ceil(row.left:GetStringHeight()) + 3)
		+ C.DROPDOWN_HEIGHT + 2
	dropdown:ClearAllPoints()
	dropdown:SetPoint("RIGHT", frame, "TOPRIGHT", -Layout.PAD_SIDE + 2, top - C.DROPDOWN_HEIGHT / 2)
	dropdown:GenerateMenu()
	dropdown:Show()
	dropdownsUsed[name] = true
end

-- The crafting strategy dropdown, on a row of its own with a label.
-- On Retail, legacy (Classic-Shadowlands) recipes get the same Buy missing /
-- Craft myself / Cheapest way choices as WoW Forever, kept in a separate pooled
-- dropdown so switching between expansions updates cleanly.
local function addStrategyDropdown(legacy)
	local useLegacy = legacy or not ns.QUALITY_CRAFTING
	local name = useLegacy and "legacyStrategy" or "strategy"
	addDropdownRow(name, "Crafting strategy", function(dropdown)
		local textFn = ns.StrategyTextFor and ns.StrategyTextFor(useLegacy) or ns.StrategyText
		local menuFn = ns.StrategyMenuFor and ns.StrategyMenuFor(useLegacy) or ns.StrategyMenu
		if dropdown.SetSelectionTranslator then dropdown:SetSelectionTranslator(textFn) end
		dropdown:SetupMenu(menuFn)
		dropdown:HookScript("OnEnter", function(self)
			local strategy = ns.Strategy(useLegacy)
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			GameTooltip:SetText(useLegacy and ns.QUALITY_CRAFTING and "Legacy crafting strategy" or "Crafting strategy")
			GameTooltip:AddLine(strategy[2] .. ": " .. strategy[4], 1, 1, 1, true)
			local scope = not useLegacy and "It picks the materials for Use Craftonomics materials, prices "
				.. "what you're missing and decides what the shopping list buys."
				or (ns.QUALITY_CRAFTING and "For Classic through Shadowlands recipes. It prices what you're missing and "
				.. "decides what the shopping list buys."
				or "It prices what you're missing and decides what the shopping list buys.")
			GameTooltip:AddLine(scope .. " Also under the Best crafts list and in the options.",
				0.53, 0.53, 0.53, true)
			GameTooltip:Show()
		end)
	end)
end

-- A dropdown row for one of the settings with choices ({ key, label, tooltip }
-- each): its tooltip lists them under `intro` (optional), then `note` in grey.
-- `width`: when the choices' names need more than the usual.
local function addChoiceRow(name, label, key, title, choices, note, intro, width)
	addDropdownRow(name, label, function(dropdown)
		if width then dropdown:SetWidth(width) end
		if dropdown.SetSelectionTranslator then dropdown:SetSelectionTranslator(ns.ChoiceText(choices)) end
		dropdown:SetupMenu(ns.ChoiceMenu(key, title, choices))
		dropdown:HookScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			GameTooltip:SetText(title)
			-- Why it changes nothing right now, when it doesn't (see addConcentrationDropdown).
			if self.idleNote then GameTooltip:AddLine(self.idleNote, 1, 0.82, 0, true) end
			if intro then GameTooltip:AddLine(intro, 1, 1, 1, true) end
			for _, choice in ipairs(choices) do
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine(ns.ChoiceName(choice), 1, 0.82, 0)
				GameTooltip:AddLine(choice[3], 1, 1, 1, true)
			end
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(note, 0.53, 0.53, 0.53, true)
			GameTooltip:Show()
		end)
	end)
end

-- The concentration strategy dropdown, like the crafting strategy's. With
-- `idleNote` (why it changes nothing for what's open), it's faded and its tooltip
-- says so; it still sets the strategy.
local function addConcentrationDropdown(idleNote)
	local title = ns.CONCENTRATION_STRATEGY_TITLE
	addChoiceRow("concentration", idleNote and Color("muted", title) or title, "concentrationStrategy", title,
		ns.CONCENTRATION_STRATEGIES, "Also under the Patron tab's list and in the options.", ns.CONCENTRATION_STRATEGY_TIP,
		C.CONCENTRATION_WIDTH)
	local dropdown = dropdowns.concentration
	dropdown.idleNote = idleNote
	dropdown:SetAlpha(idleNote and C.IDLE_ALPHA or 1)
end

-- On a crafting order: Order materials, and with a minimum quality, Reach the
-- minimum with and the concentration strategy. The same choices as under the
-- Patron tab's list.
local function addOrderChoices(model)
	local note = "For every crafting order. Also under the Patron tab's list and in the options."
	addChoiceRow("orderMaterials", "Materials", "patronMaterials", ns.PATRON_MATERIALS_TITLE, ns.PATRON_MATERIALS_CHOICES, note)
	if (model.minQuality or 0) > 1 then
		addChoiceRow("orderReach", "Reach with", "patronReach", ns.PATRON_REACH_TITLE, ns.PATRON_REACH_CHOICES, note)
		addConcentrationDropdown()
	end
end

-- The Crafts box, on a row of its own with a label: the crafting page's profit,
-- materials and shopping list button are for the number typed in it.
C.CRAFTS_BOX_WIDTH, C.CRAFTS_BOX_HEIGHT = 44, 20
C.CRAFTS_ROW = 24
C.CRAFTS_STEP_SIZE = 22
C.CRAFTS_SHIFT_STEP = 10
local craftsBoxUsed, craftsDec, craftsInc, queueButton

local function updateQueueButton()
	if not (queueButton and queueButton:IsShown()) then return end
	local queued = ns.CraftQueue and Panel.current and Panel.current.recipeID
		and ns.CraftQueue.QtyOf(Panel.current.recipeID) or 0
	queueButton:SetText(queued > 0 and format("Queue (%d)", queued) or "Queue")
	queueButton:SetWidth(math.max(58, queueButton:GetFontString():GetUnboundedStringWidth() + 20))
end

local function createQueueButton()
	local btn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	btn:SetHeight(C.CRAFTS_BOX_HEIGHT)
	btn:SetFrameLevel(frame:GetFrameLevel() + 3)
	btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	btn:SetScript("OnClick", function(_, mouseButton)
		if mouseButton == "RightButton" then
			if ns.CraftQueueWindow then ns.CraftQueueWindow.Toggle() end
			return
		end
		if ns.CraftQueue and Panel.current then
			ns.CraftQueue.AddFromModel(Panel.current, crafts)
		end
	end)
	btn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("Queue craft")
		local queued = ns.CraftQueue and Panel.current and Panel.current.recipeID
			and ns.CraftQueue.QtyOf(Panel.current.recipeID) or 0
		GameTooltip:AddLine(format("Add %s of this recipe to your Craft Queue.",
			ns.Shopping.CraftsText(crafts)), 1, 1, 1, true)
		if queued > 0 then
			GameTooltip:AddLine(format("Currently in queue: %d", queued), 0.53, 0.53, 0.53)
		end
		GameTooltip:AddLine(Color("simulated", "Right-click: open Craft Queue"))
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", GameTooltip_Hide)
	return btn
end

local function updateCraftsButtons()
	if craftsDec then craftsDec:SetEnabled(crafts > 1) end
	if craftsInc then craftsInc:SetEnabled(crafts < ns.Shopping.MAX_CRAFTS) end
end

setCrafts = function(value, fromBlizzard)
	value = math.max(1, math.min(math.floor(value or 1), ns.Shopping.MAX_CRAFTS))
	if value == crafts then
		if craftsBox and not craftsBox:HasFocus() then craftsBox:SetText(tostring(crafts)) end
		updateCraftsButtons()
		return
	end
	crafts = value
	if craftsBox and not craftsBox:HasFocus() then craftsBox:SetText(tostring(crafts)) end
	updateCraftsButtons()
	-- The amount box next to Create follows it, unless it was what changed.
	if not fromBlizzard then ns.Blizzard.SetCraftAmount(crafts, craftsKey) end
	Panel.Refresh()
end

local function stepCrafts(delta)
	if craftsBox then craftsBox:ClearFocus() end
	setCrafts(crafts + delta * (IsShiftKeyDown() and C.CRAFTS_SHIFT_STEP or 1))
end

local function createStepButton(direction, texturePrefix, title, stepDesc)
	local btn = CreateFrame("Button", nil, frame)
	btn:SetSize(C.CRAFTS_STEP_SIZE, C.CRAFTS_STEP_SIZE)
	btn:SetFrameLevel(frame:GetFrameLevel() + 3)
	btn:SetNormalTexture("Interface\\Buttons\\" .. texturePrefix .. "-Up")
	btn:SetPushedTexture("Interface\\Buttons\\" .. texturePrefix .. "-Down")
	btn:SetDisabledTexture("Interface\\Buttons\\" .. texturePrefix .. "-Disabled")
	btn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	btn:SetMotionScriptsWhileDisabled(true)
	btn:EnableMouseWheel(true)
	btn:SetScript("OnClick", function() stepCrafts(direction) end)
	btn:SetScript("OnMouseWheel", function(_, delta) stepCrafts(delta > 0 and 1 or -1) end)
	btn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(title)
		GameTooltip:AddLine(stepDesc, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", GameTooltip_Hide)
	return btn
end

local function createCraftsBox()
	local box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
	box:SetSize(C.CRAFTS_BOX_WIDTH, C.CRAFTS_BOX_HEIGHT)
	box:SetFrameLevel(frame:GetFrameLevel() + 3)
	box:SetAutoFocus(false)
	box:SetNumeric(true)
	box:SetMaxLetters(#tostring(ns.Shopping.MAX_CRAFTS))
	box:SetJustifyH("CENTER")
	box:SetFontObject(fonts.body)
	box:EnableMouseWheel(true)
	-- The panel follows the number while it's typed; an empty box counts as 1.
	box:SetScript("OnTextChanged", function(self, userInput)
		if userInput then setCrafts(tonumber(self:GetText())) end
	end)
	box:SetScript("OnMouseWheel", function(_, delta) stepCrafts(delta > 0 and 1 or -1) end)
	box:SetScript("OnEnterPressed", box.ClearFocus)
	box:SetScript("OnEscapePressed", box.ClearFocus)
	box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
	box:SetScript("OnEditFocusLost", function(self)
		self:HighlightText(0, 0)
		self:SetText(tostring(crafts))
	end)
	box:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("Crafts")
		GameTooltip:AddLine("The profit, the materials and the shopping list button are for this many crafts. Type a number, "
			.. "click the < / > arrows (Shift-click for 10), or scroll. The amount box next to Create gets the same number, up to what you can make now.", 1, 1, 1, true)
		GameTooltip:AddLine("Every craft is counted at today's prices. Buying or selling a lot at once can move them, "
			.. "so many crafts can make less than this.", 0.53, 0.53, 0.53, true)
		GameTooltip:Show()
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)
	return box
end

local function addCraftsRow()
	craftsBox = craftsBox or createCraftsBox()
	craftsDec = craftsDec or createStepButton(-1, "UI-SpellbookIcon-PrevPage", "Decrease crafts", "Click: -1\nShift-click: -10")
	craftsInc = craftsInc or createStepButton(1, "UI-SpellbookIcon-NextPage", "Increase crafts", "Click: +1\nShift-click: +10")
	local top = -Layout.PAD_TOP - contentHeight
	local row = addRow("Crafts")
	row.left:ClearAllPoints()
	row.left:SetPoint("LEFT", frame, "TOPLEFT", Layout.PAD_SIDE, top - C.CRAFTS_ROW / 2)
	contentHeight = contentHeight - math.max(Layout.LINE_HEIGHT, math.ceil(row.left:GetStringHeight()) + 3) + C.CRAFTS_ROW
	craftsInc:ClearAllPoints()
	craftsInc:SetPoint("RIGHT", frame, "TOPRIGHT", -Layout.PAD_SIDE + 2, top - C.CRAFTS_ROW / 2)
	craftsBox:ClearAllPoints()
	craftsBox:SetPoint("RIGHT", craftsInc, "LEFT", -4, 0)
	craftsDec:ClearAllPoints()
	craftsDec:SetPoint("RIGHT", craftsBox, "LEFT", -7, 0)
	-- Not while it's being typed in: the text is the player's until they're done.
	if not craftsBox:HasFocus() then craftsBox:SetText(tostring(crafts)) end
	craftsBox:Show()
	craftsDec:Show()
	craftsInc:Show()
	updateCraftsButtons()
	if ns.CraftQueue and ns.CraftQueue.Enabled() then
		queueButton = queueButton or createQueueButton()
		queueButton:ClearAllPoints()
		queueButton:SetPoint("RIGHT", craftsDec, "LEFT", -8, 0)
		queueButton:Show()
		updateQueueButton()
	elseif queueButton then
		queueButton:Hide()
	end
	craftsBoxUsed = true
end

-- The panel's checkboxes, by the setting they turn on and off, made the first
-- time they're needed, and the ones this drawing shows (the rest are hidden after it).
C.CHECK_ROW, C.CHECK_SIZE = 24, 22
local checks, checksUsed = {}, {}

-- A row with a checkbox for the setting `key` and `label` after it.
-- `tooltip(GameTooltip)` fills its tooltip.
local function addCheckRow(key, label, tooltip)
	local check = checks[key]
	if not check then
		check = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
		check:SetSize(C.CHECK_SIZE, C.CHECK_SIZE)
		check:SetFrameLevel(frame:GetFrameLevel() + 3)
		check:SetScript("OnClick", function(self) ns.Options.Set(key, self:GetChecked() == true) end)
		check:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			tooltip(GameTooltip)
			GameTooltip:Show()
		end)
		check:SetScript("OnLeave", GameTooltip_Hide)
		checks[key] = check
	end
	local top = -Layout.PAD_TOP - contentHeight
	local row = addRow(label)
	row.left:ClearAllPoints()
	row.left:SetPoint("LEFT", frame, "TOPLEFT", Layout.PAD_SIDE + C.CHECK_SIZE, top - C.CHECK_ROW / 2)
	row.left:SetWidth(Layout.WIDTH - 2 * Layout.PAD_SIDE - C.CHECK_SIZE)
	contentHeight = contentHeight - math.max(Layout.LINE_HEIGHT, math.ceil(row.left:GetStringHeight()) + 3) + C.CHECK_ROW
	check:ClearAllPoints()
	check:SetPoint("LEFT", frame, "TOPLEFT", Layout.PAD_SIDE - 4, top - C.CHECK_ROW / 2)
	check:SetChecked(ns.db[key] == true)
	-- The label is clickable too, like Blizzard's.
	check:SetHitRectInsets(0, -(row.left:GetStringWidth() + 2), 0, 0)
	check:Show()
	checksUsed[key] = true
end

-- The panel's last line: whether it opens by itself with the profession window
-- (the "Open with the profession window" option).
local function addAutoRow()
	addCheckRow("panelAuto", Color("muted", "Open with the profession window"), function(tip)
		tip:SetText("Open with the profession window")
		tip:AddLine("The panel opens by itself when you pick a recipe.", 1, 1, 1, true)
		tip:AddLine("Off: it stays closed until you click the Craftonomics button at the top of the "
			.. "profession window. That button opens and closes the panel either way.", 0.53, 0.53, 0.53, true)
	end)
end

-- Where materials a vendor sells are bought and priced (the "Buy vendor items"
-- option), under the crafting strategy.
local function addVendorRow()
	addChoiceRow("vendorBuy", "Buy vendor items", "vendorBuy", "Buy vendor items", ns.VENDOR_BUY_CHOICES,
		"Also in the options.", "Where to price and buy materials a vendor sells (thread, flux, vials...).")
end

-- Whether cooldown-locked recipes (transmutes, Mooncloth) are used when crafting
-- or pricing materials under Craft myself / Cheapest way (WoW Forever only).
local function addCooldownRow()
	addCheckRow("chainCooldowns", "Use cooldown crafts for materials", function(tip)
		tip:SetText("Use cooldown crafts for materials")
		tip:AddLine("Include cooldown-locked recipes (like Alchemy transmutes and Mooncloth) when crafting or "
			.. "pricing materials.", 1, 1, 1, true)
		tip:AddLine("Off: cooldown crafts stay out of material costs and the shopping list. Also in the options.",
			0.53, 0.53, 0.53, true)
	end)
end

-- "1 craft" or "10 crafts": what this drawing's numbers are for.
local function craftsText()
	return ns.Shopping.CraftsText(count)
end

local function addGap()
	contentHeight = contentHeight + Layout.GAP
end

---------------------------------------------------------------------------
-- Decoration: tinted bands behind rows, fading lines, the header
---------------------------------------------------------------------------

C.WHITE = "Interface\\Buttons\\WHITE8X8"
C.GOLD = { 1, 0.82, 0 }
C.PROFIT_TINT, C.LOSS_TINT = { 0.2, 0.9, 0.3 }, { 1, 0.3, 0.3 }
C.EDGE = 4          -- the frame's border: decoration stays inside it
C.BOX_INSET = 6     -- panel edge to a box around rows
C.HERO_PAD = 6      -- inside the box around the profit, above and below
C.ICON = 36         -- the crafted item's icon in the header
C.HEADER_HEIGHT = C.ICON + 8

-- Colors a texture from one color at its left (or bottom) to another at its
-- right (or top). Guarded: how the game takes a gradient differs between versions.
local function gradient(texture, orientation, from, fromAlpha, to, toAlpha)
	texture:SetTexture(C.WHITE)
	local ok = pcall(function()
		texture:SetGradient(orientation, CreateColor(from[1], from[2], from[3], fromAlpha),
			CreateColor(to[1], to[2], to[3], toAlpha))
	end)
	if not ok then texture:SetVertexColor(from[1], from[2], from[3], math.max(fromAlpha, toAlpha)) end
end

local bands, bandCount = {}, 0

-- A strip behind the rows, from "top" down the content for "height", "inset" from
-- the panel's sides (or "width" wide from its left). The caller colors it.
local function addBand(top, height, inset, width)
	bandCount = bandCount + 1
	local band = bands[bandCount]
	if not band then
		band = frame:CreateTexture(nil, "BORDER")
		bands[bandCount] = band
	end
	band:ClearAllPoints()
	band:SetPoint("TOPLEFT", inset, -Layout.PAD_TOP - top)
	if width then band:SetWidth(width) else band:SetPoint("RIGHT", -inset, 0) end
	band:SetHeight(height)
	band:Show()
	return band
end

local dividers = {}
local dividerCount = 0

-- A gold line that fades out to the right, under a heading or over the footer.
local function addRule(inset)
	dividerCount = dividerCount + 1
	local line = dividers[dividerCount]
	if not line then
		line = frame:CreateTexture(nil, "ARTWORK")
		dividers[dividerCount] = line
	end
	gradient(line, "HORIZONTAL", C.GOLD, 0.7, C.GOLD, 0)
	local y = -Layout.PAD_TOP - contentHeight
	line:ClearAllPoints()
	line:SetPoint("TOPLEFT", inset, y)
	line:SetPoint("TOPRIGHT", -inset, y)
	-- At least one screen pixel, whatever the panel size.
	PixelUtil.SetHeight(line, 1, 1)
	line:Show()
end

-- A section's heading in gold, with what it adds up to and a line under it.
local function addHeading(left, right)
	local row = addRow(left, right, fonts.heading)
	addRule(Layout.PAD_SIDE)
	contentHeight = contentHeight + Layout.DIVIDER_GAP
	return row
end

-- A faint stripe behind the row that was just added at "top": every other line
-- of a list, so amounts are easy to follow across.
local function stripe(top)
	local band = addBand(top - 2, contentHeight - top, C.BOX_INSET)
	gradient(band, "HORIZONTAL", { 1, 1, 1 }, 0.05, { 1, 1, 1 }, 0.05)
end

-- A red tint behind the row that was just added at "top": a material you're
-- short of. It fades out to the right, under the amount.
local function shortTint(top)
	local band = addBand(top - 2, contentHeight - top, C.BOX_INSET)
	gradient(band, "HORIZONTAL", C.LOSS_TINT, 0.28, C.LOSS_TINT, 0.04)
end

local header

local function createHeader()
	header = {}
	header.band = frame:CreateTexture(nil, "BORDER")
	header.band:SetPoint("TOPLEFT", C.EDGE, -C.EDGE)
	header.band:SetPoint("TOPRIGHT", -C.EDGE, -C.EDGE)
	header.band:SetHeight(Layout.PAD_TOP + C.HEADER_HEIGHT - C.EDGE)
	gradient(header.band, "VERTICAL", C.GOLD, 0.02, C.GOLD, 0.2)
	header.line = frame:CreateTexture(nil, "ARTWORK")
	header.line:SetPoint("TOPLEFT", header.band, "BOTTOMLEFT")
	header.line:SetPoint("TOPRIGHT", header.band, "BOTTOMRIGHT")
	PixelUtil.SetHeight(header.line, 1, 1)
	gradient(header.line, "HORIZONTAL", C.GOLD, 0.8, C.GOLD, 0.1)

	local icon = CreateFrame("Button", nil, frame)
	icon:SetSize(C.ICON, C.ICON)
	icon:SetPoint("TOPLEFT", Layout.PAD_SIDE, -Layout.PAD_TOP)
	icon:SetFrameLevel(frame:GetFrameLevel() + 2)
	-- A rim in the item's rarity color, then the icon without its own border.
	icon.rim = icon:CreateTexture(nil, "BACKGROUND")
	icon.rim:SetPoint("TOPLEFT", -1, 1)
	icon.rim:SetPoint("BOTTOMRIGHT", 1, -1)
	icon.texture = icon:CreateTexture(nil, "ARTWORK")
	icon.texture:SetAllPoints()
	icon.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	icon:SetScript("OnEnter", function(self)
		if not self.link then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetHyperlink(self.link)
		GameTooltip:Show()
	end)
	icon:SetScript("OnLeave", GameTooltip_Hide)
	icon:SetScript("OnClick", function(self)
		if self.link and IsModifiedClick() and ns.UI and ns.UI.HandleModifiedItemClick then
			ns.UI.HandleModifiedItemClick(self.link)
		end
	end)
	-- The panel can be dragged by it too.
	icon:RegisterForDrag("LeftButton")
	icon:SetScript("OnDragStart", function() frame:GetScript("OnDragStart")(frame) end)
	icon:SetScript("OnDragStop", function() frame:GetScript("OnDragStop")(frame) end)
	header.icon = icon

	header.title = frame:CreateFontString(nil, "OVERLAY")
	header.title:SetFontObject(fonts.title)
	header.title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -1)
	header.title:SetJustifyH("LEFT")
	header.title:SetWordWrap(false)
	header.sub = frame:CreateFontString(nil, "OVERLAY")
	header.sub:SetFontObject(fonts.body)
	header.sub:SetPoint("TOPLEFT", header.title, "BOTTOMLEFT", 0, -4)
	header.sub:SetPoint("RIGHT", frame, "RIGHT", -Layout.PAD_SIDE, 0)
	header.sub:SetJustifyH("LEFT")
	header.sub:SetWordWrap(false)
end

-- The top of the panel: the crafted item's icon, the recipe's name and what it
-- makes (on an order: what's ordered). "link" is the item, when there is one.
local function drawHeader(model, sub, link)
	if not header then createHeader() end
	local icon = header.icon
	local itemID = link and C_Item.GetItemInfoInstant(link)
	icon.link = link
	-- Without an item: the recipe's own picture, its spell icon, first material icon,
	-- or on WoW Forever (an enchant) a scroll. Never leave a grey square for icon == 0.
	local tex = (itemID and C_Item.GetItemIconByID(itemID))
		or (ns.QUALITY_CRAFTING and model.icon and model.icon ~= 0 and ns.RecipeIcon(model.icon))
		or (model.recipeID and model.recipeID > 0 and C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(model.recipeID))
		or (model.materials and model.materials[1] and model.materials[1].itemID and C_Item.GetItemIconByID(model.materials[1].itemID))
		or ns.SCROLL_ICON
	icon.texture:SetTexture(tex)
	local quality = link and C_Item.GetItemQualityByID(link)
	local color = quality and ITEM_QUALITY_COLORS[quality]
	if color then
		icon.rim:SetColorTexture(color.r, color.g, color.b, 1)
	else
		icon.rim:SetColorTexture(0.5, 0.5, 0.5, 1)
	end
	-- Room for the options button and the Ledger button at its right.
	header.title:SetWidth(Layout.WIDTH - 2 * Layout.PAD_SIDE - C.ICON - 10 - Layout.GEAR_SPACE
		- ns.BestCraftsList.HeaderSpace())
	header.title:SetText(model.title)
	header.sub:SetText(sub or "")
	contentHeight = contentHeight + C.HEADER_HEIGHT
end

local signedMoney = ns.Format.SignedMoney

---------------------------------------------------------------------------
-- Sections
---------------------------------------------------------------------------

-- How many of a material you're short of for the crafts shown (0 when you have enough).
local function missingOf(model, material)
	for _, entry in ipairs(shownMissing or model.missing or {}) do
		if entry.itemID == material.itemID then return entry.qty end
	end
	return 0
end

-- Shift-click on a material: just that material's missing amount, to the shopping
-- list or a TSM search.
local function shopMaterial(model, material)
	local qty = missingOf(model, material)
	if qty == 0 then
		local name = C_Item.GetItemNameByID(material.itemID) or "that material"
		ns.Shopping.Say(format("Nothing missing: you have enough %s for %s.", name, craftsText()))
		return
	end
	ns.Shopping.AddMissing({ { itemID = material.itemID, qty = qty } }, craftsText(), nil, model.listSource)
end

-- The hammer after a material you craft yourself, in the text: the same picture
-- as the Patron tab's craft button.
local CRAFTED_ICON
local function craftedIcon()
	if not CRAFTED_ICON then
		for _, atlas in ipairs({ "Cursor_Repair_32", "worldquest-icon-blacksmithing" }) do
			if not CRAFTED_ICON and C_Texture.GetAtlasInfo(atlas) then
				CRAFTED_ICON = format("|A:%s:%d:%d|a", atlas, Layout.ICON_SIZE - 2, Layout.ICON_SIZE - 2)
			end
		end
		CRAFTED_ICON = CRAFTED_ICON or format("|TInterface\\Icons\\Trade_BlackSmithing:%d|t", Layout.ICON_SIZE - 2)
	end
	return CRAFTED_ICON
end

-- Whether a material is one you craft yourself (Craft myself, Cheapest way), so
-- it's priced at what crafting it costs.
local function isCrafted(material)
	return ns.Chains.Crafted(material.itemID) ~= nil
end

-- The recipes you came from by clicking a material you craft yourself, the first
-- one first: { recipeID, professionID = its profession, name } ... The Back row
-- at the top of the panel returns to the last of them. Forgotten when the
-- profession window closes.
local trail = {}
-- The recipe a click is on its way to, and until when: another profession takes
-- a moment to open, and until then the panel still draws the recipe you left.
-- headingCrafts is what its Crafts box starts on when it shows.
local headingTo, headingUntil, headingCrafts = nil, 0, 1
C.HEADING_SECONDS = 3
C.BACK_ICON = "|TInterface\\Buttons\\UI-SpellbookIcon-PrevPage-Up:18|t"
C.CANT_OPEN = "Couldn't open the profession that makes %s right now."

-- How many crafts of its recipe make what you're short of a material for the
-- crafts the panel shows: one when you have enough.
local function craftsToCover(material, recipe)
	local short = material.qty * count - ns.Model.Owned(material.itemID)
	if short <= 0 then return 1 end
	return math.min(math.ceil(short / recipe.madeAtLeast), ns.Shopping.MAX_CRAFTS)
end

-- Shows the recipe that makes a material you craft yourself, in its profession's
-- window, with its Crafts box on what you're short of. Remembers the recipe you
-- clicked it on, and how many crafts that was on, for the Back row.
local function openCrafted(model, material)
	local recipe = ns.Chains.RecipeFor(material.itemID)
	if not (recipe and recipe.recipeID) then return end
	GameTooltip:Hide()
	local from = model.kind == "craft" and model.recipeID and model.recipeID ~= recipe.recipeID
		and { recipeID = model.recipeID, professionID = ns.Blizzard.ShownBaseProfession(), name = model.title,
			crafts = count }
	local cover = craftsToCover(material, recipe)
	if not ns.Blizzard.OpenRecipe(recipe.recipeID, recipe.professionID) then
		ns.Shopping.Say(format(C.CANT_OPEN, recipe.name or "it"))
		return
	end
	if from then trail[#trail + 1] = from end
	headingTo, headingUntil, headingCrafts = recipe.recipeID, GetTime() + C.HEADING_SECONDS, cover
end

-- The Back row's click: shows the recipe you last came from again.
local function goBack()
	local to = table.remove(trail)
	if not to then return end
	GameTooltip:Hide()
	if ns.Blizzard.OpenRecipe(to.recipeID, to.professionID) then
		headingTo, headingUntil, headingCrafts = to.recipeID, GetTime() + C.HEADING_SECONDS, to.crafts or 1
	else
		trail[#trail + 1] = to
		ns.Shopping.Say(format(C.CANT_OPEN, to.name or "it"))
	end
	Panel.Refresh()
end

-- Keeps `headingTo`/`trail` accurate when navigating between recipes.
local function updateTrail(model)
	if headingTo == model.recipeID or GetTime() > headingUntil then headingTo = nil end
	-- You're on a recipe you came from again (picked by hand, or its materials
	-- lead back to it): the way back ends before it.
	if not headingTo then
		for index, entry in ipairs(trail) do
			if entry.recipeID == model.recipeID then
				for last = #trail, index, -1 do trail[last] = nil end
				break
			end
		end
	end
end

-- The Back row, under the panel's top: "Back to" the recipe whose material you
-- clicked, while there is one. Drawn before the rest of a craft.
local function drawBack(model)
	updateTrail(model)
	local to = trail[#trail]
	if not to then return end
	local name = to.name or "the recipe"
	addGap()
	addRow(C.BACK_ICON .. " Back to " .. Color("heading", name), nil, nil, goBack, function(tip)
		tip:SetText("Back to " .. name)
		tip:AddLine("The recipe you clicked this material on.", 1, 1, 1, true)
	end)
end

-- A material in your bank, where crafting doesn't take it from there: the mark
-- after its count, and under the materials.
C.BANK_ICON = ns.IconMarkup(ns.ICONS.BANK, 14)
C.VENDOR_ICON = ns.IconMarkup(ns.ICONS.VENDOR, 14)
C.AH_ICON = ns.IconMarkup(ns.ICONS.AH, 14)

local function sourceIcon(from)
	if from == "vendor" then return C.VENDOR_ICON end
	if from == "tsm" or from == "saved" or from == "auctionator" or from == "own" then return C.AH_ICON end
end

-- How many of a material crafting can take right now, and how many more are in
-- your bank where it can't take them from there (0 where it can).
local function onHand(material)
	if ns.Model.CRAFTS_FROM_BANK then return ns.Model.Owned(material.itemID), 0 end
	return ns.Model.InBags(material.itemID)
end

-- `canCycle`: the material comes in qualities you can click through.
local function materialTooltip(model, material, canCycle)
	return function(tip)
		tip:SetItemByID(material.itemID)
		if isCrafted(material) then
			tip:AddLine(" ")
			tip:AddLine(craftedIcon() .. " You craft this yourself: priced at what crafting it costs.", 1, 1, 1, true)
		end
		if material.price and not isCrafted(material) then
			local from
			if ns.Prices.MaterialFrom then
				local _, source = ns.Prices.MaterialFrom(material.itemID)
				from = source
			end
			local sourceLabel = ns.Prices.SourceName and ns.Prices.SourceName(from, true)
			local icon = ns.Prices.Vendor(material.itemID) and sourceIcon(from) or nil
			local prefix = icon and (icon .. " ") or ""
			local age = ns.Prices.MaterialAge(material.itemID)
			if age ~= nil then
				local stale = age == false or age >= C.STALE_DAYS
				tip:AddLine(" ")
				tip:AddLine(prefix .. Color(stale and "warning" or "muted",
					(sourceLabel or "Auctionator") .. " price seen " .. ns.Prices.AgeText(age)))
			elseif sourceLabel then
				tip:AddLine(" ")
				tip:AddLine(prefix .. Color("muted", "Price from " .. sourceLabel))
			end
		end
		local isBound = not material.price and ns.Prices and ns.Prices.IsBoundMaterial
			and ns.Prices.IsBoundMaterial(material.itemID)
		if isBound then
			tip:AddLine(" ")
			tip:AddLine(Color("muted", "Bind on Pickup — cannot be bought on the auction house."))
		end
		local missing = missingOf(model, material)
		if material.estimated then
			tip:AddLine(" ")
			tip:AddLine(Color("missing", format("You're short of %d for %s.",
				missing > 0 and missing or material.qty * count, craftsText())))
		end
		local bags, banked = onHand(material)
		if banked > 0 then
			tip:AddLine(" ")
			tip:AddLine(format("%s %d in your bank, %d in your bags.", C.BANK_ICON, banked, bags), 1, 1, 1, true)
			if bags < material.qty * count then
				tip:AddLine("Crafting only takes what's in your bags: take them out of the bank first.",
					0.53, 0.53, 0.53, true)
			end
		end
		local canShop = missing > 0 and not isBound and ns.Shopping.ListTarget()
		-- What a click does, when it does something.
		if canCycle or canShop or isCrafted(material) then tip:AddLine(" ") end
		if canCycle then
			tip:AddLine(Color("simulated", "Click: try the next quality"))
			tip:AddLine(Color("simulated", "Right-click: back to what's in the form"))
		elseif isCrafted(material) then
			tip:AddLine(Color("simulated", "Click: open its recipe"))
		end
		if canShop then
			tip:AddLine(Color("simulated", format(ns.Shopping.ListTarget() == "tsm"
				and "Shift-click: copy a TSM search for the %d missing"
				or "Shift-click: add the %d missing to the shopping list", missing)))
		end
	end
end

local function shoppingTooltip(model, target)
	return function(tip)
		local missing = shownMissing or model.missing
		if #missing > 0 then
			tip:SetText("Missing for " .. craftsText())
			for _, material in ipairs(missing) do ns.Shopping.AddMissingLine(tip, material.itemID, material.qty) end
		else
			tip:SetText("Nothing missing for " .. craftsText())
		end
		tip:AddLine(" ")
		tip:AddLine(Color("simulated", target == "tsm" and ("Click: copy a TSM search for " .. craftsText())
			or format("Click: add what's missing for %s to the shopping list", craftsText())))
		tip:AddLine(Color("simulated", "Right-click: pick how many crafts"))
		if ns.Shopping.CanClear() then
			tip:AddLine(Color("simulated", format("Ctrl-click: clear the \"%s\" shopping list", ns.Shopping.ListName())))
		end
	end
end

-- The button for the shopping list or the TSM search, for the crafts shown. It
-- shows even when they're covered, since its menu buys for more. Hidden when
-- shopping is turned off in the options.
local function drawShoppingButton(model)
	if not model.shoppable then return end
	local target = ns.Shopping.ListTarget()
	if not target then return end
	local missing = ns.Shopping.Total(shownMissing or model.missing)
	local forCrafts = count
	addGap()
	local text
	if target == "tsm" then
		text = missing > 0 and format("Copy TSM search (%d missing)", missing) or "Copy TSM search"
	else
		text = missing > 0 and format("Shopping list (%d missing)", missing) or "Shopping list"
	end
	local onClick = function(mouseButton, button)
		-- Right-click opens the menu; Ctrl-click (left) clears the list.
		local menu = mouseButton == "RightButton"
		ns.Shopping.Click(model, button, menu, not menu and IsControlKeyDown(), forCrafts)
	end
	addButton(text, onClick, shoppingTooltip(model, target))
	local face = rowButton:GetNormalTexture()
	if face then face:SetDesaturated(missing == 0) end
end

-- The tooltip of a "saves" line: why the cheaper rank comes out ahead.
local function cheaperTooltip(material, cheaper)
	return function(tip)
		tip:SetText("Cheaper to buy")
		local qty = material.slot.quantityRequired
		tip:AddDoubleLine(Item(cheaper.itemID, qty) .. " instead", Money(cheaper.buyCost), 1, 1, 1, 1, 1, 1)
		local sellText = ns.db.ahCut and format("Yours sell for (after %d%% AH cut)", ns.AH_CUT * 100) or "Yours sell for"
		tip:AddDoubleLine(sellText, Money(cheaper.ownValue), 1, 1, 1, 1, 1, 1)
		tip:AddDoubleLine("You come out ahead", signedMoney(cheaper.saves), 1, 1, 1, 1, 1, 1)
		tip:AddLine("The order still gets its minimum quality.", 0.53, 0.53, 0.53, true)
		tip:AddLine(" ")
		tip:AddLine(Color("simulated", "Click: use it, so the shopping list buys it"))
	end
end

-- The cart button on a material you're short of: adds what's missing of it for
-- the crafts shown to the shopping list (or a TSM search).
local function materialCart(model, material)
	if not material.price and ns.Prices and ns.Prices.IsBoundMaterial
		and ns.Prices.IsBoundMaterial(material.itemID) then
		return
	end
	local missing = missingOf(model, material)
	local target = ns.Shopping.ListTarget()
	if missing == 0 or not target then return end
	return {
		onClick = function() shopMaterial(model, material) end,
		tooltip = function(tip)
			tip:SetText(format("Missing %d for %s", missing, craftsText()))
			ns.Shopping.AddMissingLine(tip, material.itemID, missing)
			tip:AddLine(" ")
			tip:AddLine(Color("simulated", target == "tsm" and "Click: copy a TSM search for them"
				or "Click: add them to the shopping list"))
		end,
	}
end

-- The buttons under the materials: the shopping list's, and on the crafting page
-- the Craft button, which shares its row or has its own.
local function drawActions(model)
	local before = contentHeight
	drawShoppingButton(model)
	if model.kind == "craft" and ns.Blizzard.ShowsCreate() then
		if contentHeight == before then
			addGap()
			contentHeight = contentHeight + C.BUTTON_HEIGHT + 2
		end
		addCraftButton(contentHeight - C.BUTTON_HEIGHT - 2)
	end
end

local function drawMaterials(model)
	if #model.materials == 0 then return drawActions(model) end
	contentHeight = contentHeight + 2 * Layout.GAP
	-- Orders show their material cost here. Crafts show it beside the sale proceeds.
	addHeading("Your materials", model.kind == "order" and Color(ns.AmountColor(-model.cost), Money(-model.cost)) or nil)
	local shownCheaper = {}
	local fetch = false -- whether a material has to come out of the bank first
	for index, material in ipairs(model.materials) do
		local isBound = not material.price and ns.Prices and ns.Prices.IsBoundMaterial
			and ns.Prices.IsBoundMaterial(material.itemID)
		local cart = materialCart(model, material)
		-- Short of it, with shopping turned off in the options: the word instead.
		local tag = (material.simulated and ("  " .. Color("simulated", "simulated")))
			or (not cart and not isBound and missingOf(model, material) > 0 and ("  " .. Color("missing", "missing")))
			or ""
		-- Craft myself: priced at what crafting it costs. For vendor-purchasable
		-- materials, show whether they're bought from a vendor or on the AH.
		local crafted = isCrafted(material)
		if crafted then
			tag = tag .. "  " .. craftedIcon()
		elseif ns.Prices.Vendor(material.itemID) then
			local from
			if material.price and ns.Prices.MaterialFrom then
				local _, source = ns.Prices.MaterialFrom(material.itemID)
				from = source
			end
			local icon = sourceIcon(from) or (ns.Prices.BuysAtVendor(material.itemID) and C.VENDOR_ICON or nil)
			if icon then tag = tag .. "  " .. icon end
		end
		-- Click cycles qualities, or opens the recipe of a material you craft
		-- yourself; Shift-click shops for just this material.
		local onClick, tooltip
		local canCycle = model.canSimulate and ns.Simulation.CanChange(material)
		local canShop = not isBound and ns.Shopping.ListTarget() and missingOf(model, material) > 0
		-- In front, how many you have of how many the crafts shown take ("2/5"), as
		-- the crafting window has it: green when that's enough, and red, on a row
		-- tinted red, when you're short. Where crafting doesn't take from your bank,
		-- that's what's in your bags, and when they're short, what the bank holds
		-- follows it with the bank's mark, in orange when the two together are enough.
		local need, owned = material.qty * count, ns.Model.Owned(material.itemID)
		local have, banked = onHand(material)
		local inBank = have < need and banked > 0
		fetch = fetch or inBank
		-- Every row shows its item on hover, whether or not a click does anything.
		onClick = function(mouseButton)
			if IsShiftKeyDown() then
				if canShop then shopMaterial(model, material) end
			elseif canCycle then
				ns.Simulation.Cycle(material, mouseButton)
			elseif crafted and mouseButton == "LeftButton" then
				openCrafted(model, material)
			end
		end
		tooltip = materialTooltip(model, material, canCycle)
		local amount = material.price and Money(material.price * material.qty * count)
			or (isBound and Color("muted", "BoP") or Color("warning", "no price"))
		local top = contentHeight
		local short = owned < need
		local countText = Color(short and "loss" or have < need and "missing" or "good", format("%d/%d", have, need))
		if inBank then countText = countText .. " " .. C.BANK_ICON .. Color("missing", tostring(banked)) end
		local name = Item(material.itemID, need):gsub("^%d+x", countText, 1)
		addRow(name .. tag, amount, nil, onClick, tooltip, cart)
		if short then
			shortTint(top)
		elseif index % 2 == 0 then
			stripe(top)
		end

		-- A cheaper rank to buy instead of using yours, once per slot.
		local cheaper = model.cheaper and model.cheaper[material.slotIndex]
		if cheaper and not shownCheaper[material.slotIndex] then
			shownCheaper[material.slotIndex] = true
			local rank = ns.Blizzard.ReagentQualityMarkup(cheaper.itemID) or "Another rank"
			addRow(Color("simulated", format("   %s saves %s: click to use it", rank, Money(cheaper.saves))), nil, nil,
				function() ns.Simulation.Pick(material.slotIndex, cheaper.itemID) end, cheaperTooltip(material, cheaper))
		end
	end
	if fetch then
		addRow(Color("missing", C.BANK_ICON .. " In your bank: take them out to craft."))
	end
	drawActions(model)
end

-- What multicraft / resourcefulness added on the last craft, and what that craft
-- made in all.
local function drawProcs(model)
	local proc = ns.Results.ProcFor(model)
	if not proc then return end
	addGap()
	addHeading("Procs")
	if proc.multicraft > 0 then
		addRow(format("Multicraft: +%d extra", proc.multicraft),
			proc.multicraftValue and signedMoney(proc.multicraftValue) or Color("muted", "no price"))
	end
	for _, saved in ipairs(proc.saved) do
		addRow("Resourcefulness: " .. Item(saved.itemID, saved.qty),
			saved.value and signedMoney(saved.value) or Color("muted", "no price"))
	end
	if proc.actual then procRow = addRow("This craft made", signedMoney(proc.actual)) end
end

local function resetTooltip(tip)
	tip:SetText("Back to what's in the form")
	tip:AddLine("The panel shows what this craft would make with the qualities you picked. Your real craft still uses what's in the form.", 1, 1, 1, true)
end


-- The breakdown of the expected profit.
local function expectedTooltip(model)
	return function(tip)
		local procs, chances = model.procs, model.procs.chances
		tip:SetText((model.expected >= 0 and "Expected profit" or "Expected loss")
			.. (count > 1 and (" for " .. craftsText()) or ""))
		if model.kind == "order" then
			tip:AddLine("What this order makes on average, counting resourcefulness on the materials you supply and "
				.. "the ones the customer sent (what it saves comes back to you). Multicraft doesn't count, since the "
				.. "customer gets the item. Without procs, under it, is what it makes when resourcefulness doesn't "
				.. "proc.", 1, 1, 1, true)
		else
			tip:AddLine("What this craft makes on average, counting multicraft and resourcefulness. "
				.. "Without procs, under it, is what it makes when neither procs.", 1, 1, 1, true)
		end
		tip:AddLine(" ")
		tip:AddDoubleLine("Without procs", signedMoney(model.total * count), 1, 1, 1, 1, 1, 1)
		if chances.multicraft > 0 then
			tip:AddDoubleLine(format("Multicraft %.0f%% x %.2f extra per item", chances.multicraft * 100, procs.extraPerItem),
				signedMoney(procs.multicraft * count), 1, 1, 1, 1, 1, 1)
			tip:AddLine("  " .. ns.Procs.SourceText(procs.multicraftProcs), 0.53, 0.53, 0.53)
		end
		if chances.resourcefulness > 0 then
			tip:AddDoubleLine(format("Resourcefulness %.0f%% x %.0f%% saved", chances.resourcefulness * 100,
				procs.savedShare * 100), signedMoney(procs.resourcefulness * count), 1, 1, 1, 1, 1, 1)
			tip:AddLine("  " .. ns.Procs.SourceText(procs.resourcefulnessProcs), 0.53, 0.53, 0.53)
		end
	end
end

-- How old the oldest Auctionator price on the panel is: ", seen today",
-- ", oldest 4 days ago" (in red once it's stale), or "" when prices come from TSM.
-- Also true when it's old enough to show in red.
local function priceAgeText(model)
	-- An old auction house scan says more than any one price: it comes first, in red.
	local scan = ns.Reminder.FooterText()
	if scan ~= "" then return "|r" .. scan, true end
	local oldest
	local function consider(age)
		if age == false then
			oldest = false
		elseif age and oldest ~= false and (not oldest or age > oldest) then
			oldest = age
		end
	end
	for _, material in ipairs(model.materials or {}) do
		if material.price then consider(ns.Prices.MaterialAge(material.itemID)) end
	end
	if model.output and model.output.sale then consider(ns.Prices.SaleAge(model.output.link)) end
	if oldest == nil then return "" end
	if oldest == 0 then return ", seen today" end
	local text = ", oldest " .. ns.Prices.AgeText(oldest)
	if oldest == false or oldest >= C.STALE_DAYS then return "|r" .. Color("warning", text), true end
	return text
end

-- What the Return line means, on hover.
local function returnTooltip(tip)
	tip:SetText("Return")
	tip:AddLine("Your profit as a share of what the materials cost: +25% means every 100 gold of materials "
		.. "makes 25 gold.", 1, 1, 1, true)
	tip:AddLine("A low return leaves little room: a small drop in the item's price, or a small rise in the "
		.. "materials', turns the craft into a loss.", 0.53, 0.53, 0.53, true)
end

-- The answer, under the title: the expected profit in the big font, with what a
-- craft makes without procs under it in grey. Without procs to expect: Profit/Loss.
-- On the crafting page the Crafts box is over it, and the amounts are for that
-- many crafts ("x10" after the label).
local function drawHeadline(model)
	if model.isProcessing then
		addGap()
		local top = contentHeight
		contentHeight = contentHeight + C.HERO_PAD
		addCraftsRow()
		local times = count > 1 and (" " .. Color("muted", "x" .. count)) or ""
		local summary = ns.SessionLog and ns.SessionLog.RecipeSummary and ns.SessionLog.RecipeSummary(model.recipeID)
		local casts = summary and (summary.casts or summary.ops) or 0
		if summary and casts > 0 then
			local amount = summary.profit or 0
			profitRow = addRow(amount >= 0 and "Session profit" or "Session loss",
				Color(ns.AmountColor(amount), Money(amount)), fonts.total)
			addRow(Color("muted", format("%d cast%s · In %s · Out %s", casts, casts == 1 and "" or "s",
				Money(summary.cost or 0), Money(summary.value or 0))))
			local share = ns.Format.ReturnShare(amount, summary.cost)
			if share then addRow(Color("muted", "Return"), ns.Format.Return(share)) end
			contentHeight = contentHeight + C.HERO_PAD - 2
			local tint = amount >= 0 and C.PROFIT_TINT or C.LOSS_TINT
			gradient(addBand(top, contentHeight - top, C.BOX_INSET), "HORIZONTAL", tint, 0.10, tint, 0)
			gradient(addBand(top, contentHeight - top, C.BOX_INSET, 2), "HORIZONTAL", tint, 0.55, tint, 0.55)
		else
			profitRow = addRow("Input cost" .. times,
				model.cost > 0 and Money(model.cost * count) or Color("muted", "Pick target"), fonts.total)
			addRow(Color("muted", "Tracks exact inputs & outputs as you process"))
			contentHeight = contentHeight + C.HERO_PAD - 2
			gradient(addBand(top, contentHeight - top, C.BOX_INSET), "HORIZONTAL", { 0.4, 0.7, 1 }, 0.08, { 0.4, 0.7, 1 }, 0)
			gradient(addBand(top, contentHeight - top, C.BOX_INSET, 2), "HORIZONTAL", { 0.4, 0.7, 1 }, 0.45, { 0.4, 0.7, 1 }, 0.45)
		end
		return
	end
	local total = model.total
	local procs = model.procs
	local expecting = procs and procs.total > 0
	local amount = expecting and model.expected or total
	if not amount then return end
	addGap()
	-- In a box of its own, green for a profit and red for a loss.
	local top = contentHeight
	contentHeight = contentHeight + C.HERO_PAD
	if model.kind == "craft" then addCraftsRow() end
	local times = count > 1 and (" " .. Color("muted", "x" .. count)) or ""
	if expecting then
		profitRow = addRow((amount >= 0 and "Expected profit" or "Expected loss") .. times,
			Color(ns.AmountColor(amount), Money(amount * count)), fonts.total, nop, expectedTooltip(model))
		addRow(Color("muted", "Without procs"), Color("muted", Money(total * count)), nil, nop, expectedTooltip(model))
	else
		-- WoW Forever labels the result as net profit or loss.
		local net = not ns.QUALITY_CRAFTING
		local label = amount >= 0 and (net and "Net profit" or "Profit") or (net and "Net loss" or "Loss")
		profitRow = addRow(label .. times,
			Color(ns.AmountColor(amount), Money(amount * count)), fonts.total)
	end
	-- How much that is for the gold the materials take: the same for any number of crafts.
	local share = model.kind == "craft" and ns.Format.ReturnShare(amount, model.cost)
	if share then addRow(Color("muted", "Return"), ns.Format.Return(share), nil, nop, returnTooltip) end
	contentHeight = contentHeight + C.HERO_PAD - 2
	local tint = amount >= 0 and C.PROFIT_TINT or C.LOSS_TINT
	gradient(addBand(top, contentHeight - top, C.BOX_INSET), "HORIZONTAL", tint, 0.10, tint, 0)
	gradient(addBand(top, contentHeight - top, C.BOX_INSET, 2), "HORIZONTAL", tint, 0.55, tint, 0.55)
end

C.INFO_ICON = "|TInterface\\Common\\help-i:20:20|t"

-- The footer's tooltip: this session and its luck (when `session`), then the
-- notes about how the panel got its numbers.
local function footerTooltip(session, notes)
	return function(tip)
		tip:SetText(session and "This session" or "Notes")
		if session then
			tip:AddLine("What your crafts made since you logged in on this character.", 1, 1, 1, true)
			ns.Procs.AddLuckLines(tip)
		end
		if #notes > 0 then
			tip:AddLine(" ")
			for _, text in ipairs(notes) do tip:AddLine(text, 0.53, 0.53, 0.53, true) end
		end
		if session then
			tip:AddLine(" ")
			tip:AddLine(Color("simulated", "Right-click: reset session to zero"))
		end
	end
end

-- The bottom: problems you should see stay in sight (materials without a price,
-- old prices, what-if qualities); then one line with this session's total and
-- luck, whose tooltip holds the other notes.
local function drawFooter(model)
	local notes, quiet = model.notes, {}
	if notes.estimated then
		quiet[#quiet + 1] = notes.filled and (model.kind == "order"
				and "Missing materials: priced at the qualities the Patron tab picks."
				or "Missing materials: priced at the qualities your crafting strategy picks.")
			or "Missing materials: cheapest quality assumed."
	end
	for _, text in ipairs(notes) do quiet[#quiet + 1] = text end
	local ageText, stale = priceAgeText(model)
	local pricesText = "Prices: " .. ns.Prices.SourceLabel() .. ageText
	local session = ns.db.session
	local showSession = ns.db.showSession and session.crafts > 0

	-- The bottom of the panel is a darker strip, under a line.
	addGap()
	local top = contentHeight
	addRule(C.EDGE)
	contentHeight = contentHeight + Layout.DIVIDER_GAP + 2
	if notes.missing then
		addRow(Color("warning", format("%d material(s) have no price, so profit is too high", notes.missing)))
	end
	if model.simulating then
		addRow(Color("simulated", "Simulating other qualities. Click here to go back to what's in the form."),
			nil, nil, ns.Simulation.Reset, resetTooltip)
	end
	-- The prices line stays in sight when they're old, and is the last line without
	-- a session total; the other notes are in its tooltip.
	if stale or not showSession then
		local hasNotes = #quiet > 0
		addRow(Color("muted", pricesText), hasNotes and C.INFO_ICON or nil, nil, hasNotes and nop or nil,
			hasNotes and footerTooltip(false, quiet) or nil)
	end
	if showSession then
		local sessionNotes = { unpack(quiet) }
		if not stale then sessionNotes[#sessionNotes + 1] = pricesText end
		local dot = " " .. Color("muted", "·") .. " "
		local luck = ns.Procs.LuckText()
		addRow(format("%s %s%s%d craft%s%s", Color("heading", "Session"), signedMoney(session.total), dot,
			session.crafts, session.crafts == 1 and "" or "s", luck and (dot .. luck) or ""),
			C.INFO_ICON, nil, function(mouseButton)
				if mouseButton == "RightButton" then ns.Results.ConfirmResetSession() end
			end, footerTooltip(true, sessionNotes))
	end
	local autoTop = contentHeight
	addAutoRow()
	if ns.SessionLogWindow and ns.SessionLogWindow.Toggle then
		local btn = frame.sessionLogBtn
		if not btn then
			btn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
			btn:SetFrameLevel(frame:GetFrameLevel() + 4)
			btn:SetText("Session log")
			local fs = btn:GetFontString()
			local bw = fs and fs.GetUnboundedStringWidth and (fs:GetUnboundedStringWidth() + 20) or 86
			btn:SetSize(math.max(80, bw), 20)
			btn:SetScript("OnClick", function() ns.SessionLogWindow.Toggle() end)
			btn:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_LEFT")
				GameTooltip:SetText("Craft Session Log")
				GameTooltip:AddLine("Open a breakdown of everything crafted, processed, ordered, or disenchanted this session.",
					1, 1, 1, true)
				GameTooltip:Show()
			end)
			btn:SetScript("OnLeave", GameTooltip_Hide)
			frame.sessionLogBtn = btn
		end
		btn:ClearAllPoints()
		btn:SetPoint("RIGHT", frame, "TOPRIGHT", -Layout.PAD_SIDE + 2, -Layout.PAD_TOP - autoTop - C.CHECK_ROW / 2)
		btn:Show()
		frame.sessionLogBtnUsed = true
	end
	local band = addBand(top, contentHeight + Layout.PAD_BOTTOM - C.EDGE - top, C.EDGE)
	gradient(band, "HORIZONTAL", { 0, 0, 0 }, 0.35, { 0, 0, 0 }, 0.35)
end

-- " (after 10% cut)", in grey, for an amount shown after a cut. Empty when
-- there's no cut.
local function cutNote(cut, gross, name)
	if not (cut and cut > 0 and gross > 0) then return "" end
	return " " .. Color("muted", format("(after %d%% %s)", math.floor(cut / gross * 100 + 0.5), name))
end

-- What the row's materials are, for its tooltip.
local function bestExplanation(kind, best)
	-- What the concentration strategy picked them for, when they spend any.
	local goal = best.concentration and ns.OptimizesFor()
	if kind == "order" then
		if goal == "gold" then
			return format("The materials that reach the order's minimum quality and earn the most gold for each "
				.. "concentration point (it takes %d).", best.concentration)
		elseif goal then
			return format("The materials that reach the order's minimum quality with the least concentration (%d), "
				.. "and the cheapest of those.", best.concentration)
		end
		return "The cheapest materials that still reach the order's minimum quality."
	end
	local strategy = ns.Strategy()
	local text = format("Crafting strategy: %s. %s", strategy[2], strategy[4])
	if goal == "gold" and strategy[1] ~= "cheapest" then
		text = text .. format(" Concentration strategy: the materials that make that rank and earn the most gold "
			.. "for each concentration point (it takes %d).", best.concentration)
	elseif goal and strategy[1] ~= "cheapest" then
		text = text .. format(" Concentration strategy: the materials that reach that rank with the least "
			.. "concentration (%d), the cheapest of those.", best.concentration)
	end
	return text
end

-- A rank's quality icon, or "rank 3".
local function rankIcon(recipeID, rank)
	return ns.Blizzard.ItemQualityMarkup(recipeID, rank) or ("rank " .. rank)
end

local function bestTooltip(kind, best, recipeID)
	return function(tip)
		tip:SetText(kind == "order" and "Use the most profitable materials" or "Use Craftonomics materials")
		tip:AddLine("Puts these in the form:", 1, 1, 1)
		for _, pick in ipairs(best.list) do tip:AddLine(Item(pick.itemID, pick.qty), 1, 1, 1) end
		if best.concentrate then
			tip:AddLine(best.concentration and format("and turns on concentration (%d).", best.concentration)
				or "and turns on concentration, which it needs.", 1, 1, 1, true)
		end
		tip:AddLine(bestExplanation(kind, best) .. " What you own counts at what it would sell for.", 0.53, 0.53, 0.53, true)
		if best.toQuality then
			tip:AddLine(format("Makes %s instead of %s.", rankIcon(recipeID, best.toQuality),
				rankIcon(recipeID, best.fromQuality)), 1, 1, 1, true)
		end
		-- For the crafts shown, like the row.
		local gain = best.gain * count
		if best.gain > 0 then
			tip:AddDoubleLine("You come out ahead", signedMoney(gain), 1, 1, 1, 1, 1, 1)
		elseif best.toQuality and best.toQuality > best.fromQuality then
			tip:AddDoubleLine("Costs more, makes a better rank", signedMoney(gain), 1, 1, 1, 1, 1, 1)
		elseif best.savesConcentration then
			tip:AddDoubleLine("Costs more, saves concentration", signedMoney(gain), 1, 1, 1, 1, 1, 1)
		elseif best.usesOwned then
			tip:AddDoubleLine("Costs more, uses what you own", signedMoney(gain), 1, 1, 1, 1, 1, 1)
		elseif best.savesCost then
			tip:AddDoubleLine("Cheaper materials, lower rank", signedMoney(gain), 1, 1, 1, 1, 1, 1)
		end
	end
end

-- A row that puts Craftonomics' materials in the form, when it has others: on an
-- order the most profitable ones, on the crafting page the crafting strategy's.
-- With "Use Craftonomics Reagents" on, it only shows when something couldn't go
-- in (you're short of it) or you changed a slot since.
local function drawBest(model)
	local best = model.best
	if not best then return end
	addGap()
	local text = Color("simulated", model.kind == "order" and "Use the most profitable materials" or "Use Craftonomics materials")
	if best.toQuality then text = text .. " " .. rankIcon(model.key, best.toQuality) end
	if best.gain > 0 then text = text .. " " .. signedMoney(best.gain * count) end
	addRow(text, nil, nil, function() ns.Best.Use(best) end, bestTooltip(model.kind, best, model.key))
end

-- What concentration spends on the crafts shown, or the rank it would reach.
local function drawConcentration(model)
	local concentration = model.concentration
	if not concentration then return end
	local needed = concentration.points * count
	local points = concentration.icon and format("%d |T%s:%d|t", needed, concentration.icon, Layout.ICON_SIZE)
		or format("%d concentration", needed)
	local short = concentration.short or (concentration.have ~= nil and concentration.have < needed)
	if short then points = Color("warning", points .. " (not enough)") end
	if concentration.on then
		addRow("Uses " .. points)
	else
		addRow(format("%s makes %s", points, rankIcon(model.key, concentration.quality)),
			concentration.gain and signedMoney(concentration.gain * count) or nil)
	end
end

-- How well the item sells, from TSM: the share of its auctions that sell (with
-- TSM's region-wide daily sales inline when available). On an alt with saved TSM
-- prices, which don't carry sale rate, how many sell a day in your region.
local function drawDemand(output, marketRow)
	if not output.link then return end
	local perDay = ns.Prices.HasTSM() and ns.Prices.SoldPerDay and ns.Prices.SoldPerDay(output.link) or nil
	local perDayText = perDay and (ns.Format.SoldPerDay and ns.Format.SoldPerDay(perDay)
		or (perDay < 10 and format("%.1f", perDay) or BreakUpLargeNumbers(math.floor(perDay + 0.5)))) or nil

	local function demandTooltip(rate, tsm, sold, total)
		local showPerDay = tsm and perDay or nil
		if not (rate or showPerDay) then return nil end
		return function(tip)
			tip:SetText(showPerDay and "Sale rate & volume" or "Sale rate")
			if rate then
				local rateVal = ns.Format.SaleRate(rate)
				if not tsm and sold and total then
					rateVal = rateVal .. " " .. Color("muted", format("(%d/%d)", sold, total))
				end
				tip:AddDoubleLine(tsm and "TSM sale rate" or "Your sale rate", rateVal, 1, 1, 1, 1, 1, 1)
			end
			if showPerDay then
				tip:AddDoubleLine("Region sold per day " .. Color("muted", "(TSM)"), perDayText, 1, 1, 1, 1, 1, 1)
				tip:AddLine(" ")
				tip:AddLine("Region-wide average daily sales across all realms in TSM — your realm's share will be smaller.",
					0.7, 0.7, 0.7, true)
				local batch = math.max(math.floor((output.made or 1) * count + 0.5), 1)
				if count > 1 and showPerDay > 0 and batch > showPerDay then
					tip:AddLine(" ")
					tip:AddLine(format("Crafting %s items is about %.1f days of region-wide sales.",
						BreakUpLargeNumbers(batch), batch / showPerDay), 1, 0.82, 0, true)
				end
			end
		end
	end

	if ns.Prices.HasSaleRate() then
		local rate, rateFrom, sold, total = ns.Prices.SaleRate(output.link, output.itemID)
		local tsm = (rateFrom or ns.Prices.SaleRateSource()) == "tsm"
		local label = tsm and ("Sale rate " .. Color("muted", "(TSM)")) or "Your sale rate"
		local value
		if rate then
			value = ns.Format.SaleRate(rate)
			if not tsm and sold and total then
				value = value .. " " .. Color("muted", format("(%d/%d)", sold, total))
			elseif tsm and perDayText then
				value = value .. Color("muted", " · ") .. perDayText .. Color("muted", "/day")
			end
		elseif tsm and perDayText then
			value = perDayText .. Color("muted", "/day")
		else
			value = Color("muted", "-")
		end
		local tipFn = demandTooltip(rate, tsm, sold, total)
		marketRow(label, value, nil, tipFn and nop or nil, tipFn)
	elseif ns.Prices.HasTSM() then
		local tipFn = demandTooltip(nil, true)
		marketRow("Sells per day " .. Color("muted", "(TSM)"), perDayText or Color("muted", "-"),
			nil, tipFn and nop or nil, tipFn)
	end
	-- How far its market value is from its historical price, from TSM or scan history.
	if ns.Prices.HasTrend() then
		local trend, trendFrom = ns.Prices.Trend(output.link, output.itemID)
		local label = (trendFrom or ns.Prices.TrendSource()) == "tsm" and ("Trend " .. Color("muted", "(TSM)")) or "Trend"
		marketRow(label, trend and ns.Format.Trend(trend) or Color("muted", "-"))
		if ns.Prices.LowestVsMarket and ns.Format and ns.Format.VsMarket then
			local vsMkt, lowestFrom, marketFrom, lowest, market = ns.Prices.LowestVsMarket(output.link, output.itemID)
			local vsLabel = (marketFrom or ns.Prices.TrendSource()) == "tsm"
				and ("vs Mkt " .. Color("muted", "(TSM)")) or "vs Mkt"
			local vsValue = vsMkt and ns.Format.VsMarket(vsMkt) or Color("muted", "-")
			local tipFn = vsMkt and function(tip)
				tip:SetText("Lowest vs Market")
				tip:AddLine("How far the current lowest auction sits from the 14-day Market Value.", 1, 1, 1, true)
				if lowest or market then tip:AddLine(" ") end
				if lowest then
					local fromName = lowestFrom == "tsm" and "TSM"
						or (lowestFrom and ns.Prices.SourceName and ns.Prices.SourceName(lowestFrom, false))
					tip:AddDoubleLine("Lowest auction" .. (fromName and (" " .. Color("muted", "(" .. fromName .. ")")) or ""),
						Money(lowest), 1, 1, 1, 1, 1, 1)
				end
				if market then
					local mName = marketFrom == "tsm" and "TSM"
						or (marketFrom and ns.Prices.SourceName and ns.Prices.SourceName(marketFrom, false))
					tip:AddDoubleLine("Market value" .. (mName and (" " .. Color("muted", "(" .. mName .. ")")) or ""),
						Money(market), 1, 1, 1, 1, 1, 1)
				end
				if ns.Format.LowestVsMarket then
					tip:AddDoubleLine("Difference", ns.Format.LowestVsMarket(vsMkt), 1, 1, 1, 1, 1, 1)
				end
				if vsMkt >= 30 then
					tip:AddLine(" ")
					tip:AddLine("Well above market value — could be a good selling opportunity or a temporary reset.", 0.4, 0.8, 1, true)
				end
			end or nil
			marketRow(vsLabel, vsValue, nil, tipFn and nop or nil, tipFn)
		end
	end
end

-- From this share of the profit, the auction house deposit is called high.
C.HIGH_DEPOSIT = 0.25
-- With TSM's sale rate for the item, a high deposit only matters under this: an
-- item that mostly sells gives its deposit back.
C.LOW_SALE_RATE = 0.60

-- A warning when the auction house deposit for what the crafts shown make is high
-- against their profit, and the item often doesn't sell: you only get a deposit
-- back when the auction sells. For the duration the Sell tab is on, or the longest
-- when none was picked. Without a sale rate to go by (no TSM, or it has none for
-- the item), a high deposit is enough.
local function drawDeposit(model, marketRow)
	local output = model.output
	local profit = (model.procs and model.procs.total > 0 and model.expected or model.total or 0) * count
	if not (output and output.itemID and output.sale) or output.soldToVendor or output.soldToDisenchant or profit <= 0 then return end
	local durations = ns.AUCTION_DURATIONS
	local duration = ns.Prices.DepositDuration and ns.Prices.DepositDuration()
		or (durations[ns.db.sellDuration] and ns.db.sellDuration or #durations)
	local qty = math.max(math.floor(output.made * count + 0.5), 1)
	local deposit = ns.Prices.Deposit(output.itemID, duration, qty)
	if not deposit or deposit < C.HIGH_DEPOSIT * profit then return end
	local rate, rateFrom, sold, total
	if ns.Prices.HasSaleRate() then rate, rateFrom, sold, total = ns.Prices.SaleRate(output.link, output.itemID) end
	local minSamples = ns.Sales and ns.Sales.MIN_DECISION_SAMPLES or 3
	local trustedRate = rate and (rateFrom == "tsm" or (total or 0) >= minSamples)
	if trustedRate and rate >= C.LOW_SALE_RATE then return end
	local share = math.floor(deposit / profit * 100 + 0.5)
	marketRow(Color("missing", "High AH deposit ") .. Color("muted", format("(%s)", durations[duration])),
		Color("missing", Money(deposit)), nil, nop, function(tip)
			tip:SetText("High AH deposit")
			tip:AddLine(format("Putting what %s make on the auction house for %s takes a deposit of %s. That's %d%% of "
				.. "the profit.", craftsText(), durations[duration], Money(deposit), share), 1, 1, 1, true)
			tip:AddLine("You get it back when the auction sells, and lose it when it runs out unsold.", 1, 1, 1, true)
			if rate then
				local prefix = rateFrom == "tsm" and "TSM's sale rate for it: " or "Your sale rate for it: "
				local value = ns.Format.SaleRate(rate)
				if rateFrom ~= "tsm" and sold and total then
					value = value .. " " .. Color("muted", format("(%d/%d)", sold, total))
				end
				tip:AddLine(prefix .. value, 1, 1, 1)
				if trustedRate then
					tip:AddLine(format("Shown from %d%% of the profit, when the sale rate is under %d%%.", C.HIGH_DEPOSIT * 100,
						C.LOW_SALE_RATE * 100), 0.53, 0.53, 0.53, true)
				else
					tip:AddLine(format("Shown from %d%% of the profit (needs %d+ finished auctions to hide).", C.HIGH_DEPOSIT * 100,
						minSamples), 0.53, 0.53, 0.53, true)
				end
			else
				tip:AddLine(format("Shown from %d%% of the profit.", C.HIGH_DEPOSIT * 100), 0.53, 0.53, 0.53)
			end
		end)
end

-- Expected AH deposit lost before selling (from sale rate): deposit * (1/rate - 1).
local function drawExpectedDeposit(model, marketRow)
	if not ns.db.panelExpectedDeposit then return end
	local output = model.output
	if not (output and output.itemID and output.sale) or output.soldToVendor or output.soldToDisenchant then return end
	local durations = ns.AUCTION_DURATIONS
	local duration = ns.Prices.DepositDuration and ns.Prices.DepositDuration()
		or (durations[ns.db.sellDuration] and ns.db.sellDuration or #durations)
	local qty = math.max(math.floor(output.made * count + 0.5), 1)
	local deposit = ns.Prices.Deposit(output.itemID, duration, qty)
	if not deposit then return end
	if not ns.Prices.HasSaleRate() then return end
	local rate, rateFrom, sold, total = ns.Prices.SaleRate(output.link, output.itemID)
	local minSamples = ns.Sales and ns.Sales.MIN_DECISION_SAMPLES or 3
	if not (rate and rate > 0 and (rateFrom == "tsm" or (total or 0) >= minSamples)) then return end
	local expected = ns.Prices.ExpectedDeposit and ns.Prices.ExpectedDeposit(deposit, rate)
	if not expected then return end
	local profit = (model.procs and model.procs.total > 0 and model.expected or model.total or 0) * count
	local high = profit > 0 and expected >= C.HIGH_DEPOSIT * profit
	local label = "Expected deposit " .. Color("muted", format("(%s)", durations[duration]))
	local value = expected == 0 and Color("muted", "None (100%)")
		or (high and Color("missing", Money(expected)) or Money(expected))
	marketRow(label, value, nil, nop, function(tip)
		tip:SetText("Expected AH deposit")
		local avgListings = 1 / rate
		local lostListings = math.max(avgListings - 1, 0)
		tip:AddLine(format("At a %.0f%% sale rate, selling takes about %.1f listings on average (losing %.1f "
			.. "deposits, since the final sale refunds yours).", rate * 100, avgListings, lostListings), 1, 1, 1, true)
		local prefix = rateFrom == "tsm" and "TSM sale rate: " or "Your sale rate: "
		local rateVal = ns.Format.SaleRate(rate)
		if rateFrom ~= "tsm" and sold and total then
			rateVal = rateVal .. " " .. Color("muted", format("(%d/%d)", sold, total))
		end
		tip:AddLine(prefix .. rateVal, 1, 1, 1)
		tip:AddLine(" ")
		for d = 1, #durations do
			local dep = ns.Prices.Deposit(output.itemID, d, qty)
			if dep then
				local exp = ns.Prices.ExpectedDeposit(dep, rate)
				tip:AddDoubleLine(durations[d] .. " " .. Color("muted", format("(%s each)", Money(dep))),
					Money(exp), 1, 1, 1, 1, 1, 1)
			end
		end
		if model.total then
			tip:AddLine(" ")
			if ns.db.subtractExpectedDeposit and output.expectedDeposit and output.expectedDeposit > 0 then
				tip:AddLine("Already subtracted from profit.", 0.53, 0.53, 0.53, true)
			else
				tip:AddDoubleLine("Profit after expected deposit", signedMoney(profit - expected), 1, 1, 1, 1, 1, 1)
			end
		end
	end)
end

C.DISENCHANT_SOURCES = { tsm = "TSM", auctionator = "Auctionator" }

-- For a recipe that makes an item: recommends how to dispose of it (Disenchant,
-- Auction House, or Vendor — noting the best selling fallback when Disenchant wins,
-- for players without Enchanting), shows any Disenchant advantage row, and returns
-- a Market details drawer for the disenchant value when available.
local function drawDisenchant(model)
	local output = model.output
	if not (output and output.link) then return end
	local info, made = output.saleInfo, output.made or 1
	local isBoP = output.bop == true or (info and info.bop == true)
	local ahNet = not isBoP and (info and info.ahNet
		or (not info and not output.soldToVendor and not output.soldToDisenchant and output.sale
			and (output.sale - (output.ahCut or 0) - (output.expectedDeposit or 0)))) or nil
	local vendor = info and info.vendorProceeds
	if not vendor and ns.Prices and ns.Prices.VendorSell then
		local v = ns.Prices.VendorSell(output.link, output.itemID)
		if v and v > 0 then vendor = v * made end
	end
	if not (vendor and vendor > 0) then vendor = nil end
	local deEnabled = ns.db and ns.db.disenchantFloor == true
	local each, source
	if (deEnabled or ns.db.disenchant) and ns.Prices and ns.Prices.Disenchant then
		each, source = ns.Prices.Disenchant(output.link)
	end
	local deValue = (each and each > 0) and (each * made) or nil
	local bestSell, bestSellVal
	if ahNet and (not vendor or ahNet >= vendor) then
		bestSell, bestSellVal = "Auction House", ahNet
	elseif vendor then
		bestSell, bestSellVal = "Vendor", vendor
	elseif output.sale and not output.soldToDisenchant then
		if output.soldToVendor then
			bestSell, bestSellVal = "Vendor", output.net or vendor
		else
			bestSell, bestSellVal = "Auction House", output.net or ahNet
		end
	end
	local canRecommendDE = deEnabled and (not isBoP or (ns.CraftMetrics and ns.CraftMetrics.KnowsDisenchant and ns.CraftMetrics.KnowsDisenchant()))
	local deWins = canRecommendDE and deValue ~= nil and deValue > (bestSellVal or 0)
	if deWins or bestSell then
		local recText
		if deWins then
			recText = Color("good", "Disenchant")
				.. (bestSell == "Auction House" and (" " .. Color("muted", "(or AH)"))
				or bestSell == "Vendor" and (" " .. Color("muted", "(or Vendor)")) or "")
		elseif bestSell == "Vendor" then
			recText = Color("warning", "Vendor")
		else
			recText = Color("good", "Auction House")
		end
		addRow("Recommended", recText, nil, nop, function(tip)
			tip:SetText("Recommended")
			local opts = {}
			if canRecommendDE and deValue then opts[#opts + 1] = { key = "de", label = "Disenchant (average)", val = deValue } end
			if ahNet then opts[#opts + 1] = { key = "ah", label = "Auction House" .. ((output.ahCut or output.expectedDeposit) and " (after fees)" or ""), val = ahNet } end
			if vendor then opts[#opts + 1] = { key = "vendor", label = "Vendor", val = vendor } end
			table.sort(opts, function(a, b) return a.val > b.val end)
			local winnerKey = opts[1] and opts[1].key
			local fallbackKey = bestSell == "Vendor" and "vendor" or (bestSell == "Auction House" and "ah" or nil)
			for _, opt in ipairs(opts) do
				local bright = opt.key == winnerKey or (deWins and opt.key == fallbackKey)
				local c = bright and 1 or 0.53
				tip:AddDoubleLine(opt.label, Money(opt.val * count), c, c, c, c, c, c)
			end
			tip:AddLine(" ")
			if deWins and bestSell == "Auction House" then
				tip:AddLine(format("Disenchanting pays %s more on average than the auction house.\nWithout Enchanting, sell on the auction house.",
					Money((deValue - bestSellVal) * count)), 1, 1, 1, true)
			elseif deWins and bestSell == "Vendor" then
				tip:AddLine(format("Disenchanting pays %s more on average than vendoring.\nWithout Enchanting, sell to a vendor.",
					Money((deValue - bestSellVal) * count)), 1, 1, 1, true)
			elseif deWins then
				tip:AddLine("No auction or vendor price to compare with; disenchanting is the only priced option.", 0.53, 0.53, 0.53, true)
			elseif bestSell == "Vendor" and isBoP and canRecommendDE and deValue then
				tip:AddLine(format("Bind on Pickup — cannot be sold on the auction house. Vendor pays %s more than disenchanting.",
					Money((vendor - deValue) * count)), 1, 1, 1, true)
			elseif bestSell == "Vendor" and isBoP then
				tip:AddLine("Bind on Pickup — cannot be sold on the auction house; vendor sell price is used.", 1, 1, 1, true)
			elseif bestSell == "Vendor" and ahNet then
				tip:AddLine(format("Vendor pays %s more than selling on the auction house after fees.",
					Money((vendor - ahNet) * count)), 1, 1, 1, true)
			elseif bestSell == "Vendor" then
				tip:AddLine("No auction house price for this item; sell to a vendor.", 1, 1, 1, true)
			elseif vendor and canRecommendDE and deValue then
				tip:AddLine("Auction house pays more after fees than vendoring or disenchanting.", 1, 1, 1, true)
			elseif canRecommendDE and deValue then
				tip:AddLine(format("Auction house pays %s more after fees than disenchanting.",
					Money((bestSellVal - deValue) * count)), 1, 1, 1, true)
			elseif vendor then
				tip:AddLine(format("Auction house pays %s more after fees than vendoring.",
					Money((bestSellVal - vendor) * count)), 1, 1, 1, true)
			else
				tip:AddLine("Sell on the auction house.", 1, 1, 1, true)
			end
		end)
	end
	if not deValue then return end
	local net = deValue - (model.cost or 0)
	local better = bestSellVal and (deValue - bestSellVal) or nil
	local function deTooltip(tip)
		tip:SetText("Disenchant value")
		tip:AddLine(format("What disenchanting what %s make gives on average, at %s's prices. One item can give more "
			.. "or less: disenchanting doesn't give the same every time.", craftsText(), C.DISENCHANT_SOURCES[source]),
			1, 1, 1, true)
		-- Each material it can give: its chance, and how many.
		local into = ns.Prices.DisenchantsInto(output.link)
		if into then
			tip:AddLine(" ")
			tip:AddLine("One item disenchants into", 1, 0.82, 0)
			for _, line in ipairs(into) do tip:AddLine(line, 0.8, 0.8, 0.8) end
			tip:AddLine(" ")
		end
		if not bestSellVal then
			tip:AddLine("The item has no auction price to compare it with.", 0.53, 0.53, 0.53, true)
		elseif better > 0 then
			tip:AddLine(format("Selling it makes %s less.", Money(better * count)), 1, 1, 1, true)
		elseif better < 0 then
			tip:AddLine(format("Selling it makes %s more.", Money(-better * count)), 1, 1, 1, true)
		end
		tip:AddLine("Procs aren't counted, in either.", 0.53, 0.53, 0.53, true)
	end
	if canRecommendDE and better and better > 0 then
		addRow("Disenchant advantage", signedMoney(better * count), nil, nop, deTooltip)
	end
	if not ns.db.disenchant then return end
	return function(marketRow)
		marketRow("Disenchant value " .. Color("muted", format("(%s)", C.DISENCHANT_SOURCES[source])), Money(deValue * count),
			nil, nop, deTooltip)
		marketRow((net >= 0 and "Profit" or "Loss") .. " if disenchanted", signedMoney(net * count), nil, nop, deTooltip)
	end
end

-- WoW Forever: what a skill point costs with this recipe, with its color and chance.
-- Not for a grey recipe: it gives no skill-ups, so there's nothing to say.
local function drawSkillup(model)
	-- An enchant makes nothing to sell: its skill point costs the materials.
	local output = model.output
	if not (ns.SKILLUPS and model.recipeID and model.kind == "craft") then return end
	local sale = output and (output.net or (output.sale and (output.sale - (output.ahCut or 0) - (output.expectedDeposit or 0))))
	local cost, chance, color, _, base = ns.Skillups.Cost(model.recipeID, model.cost or 0, sale,
		output and output.itemID, output and output.made)
	if not color or color == "grey" or not (chance and chance > 0) then return end
	addRow("Per skill-up  " .. Color("muted", "(") .. ns.Skillups.ChanceText(chance, color) .. Color("muted", ")"),
		ns.Skillups.CostText(cost), nil, nop, function(tip)
			tip:SetText("Per skill-up")
			local bonus, rank = 0, 0
			if ns.Skillups.LegacyBonus then bonus, rank = ns.Skillups.LegacyBonus() end
			if bonus > 0 and base and base > 0 and base < 1 then
				tip:AddDoubleLine("Base chance", format("%.0f%%", base * 100), 1, 1, 1, 1, 1, 1)
				tip:AddDoubleLine(format("Working Overtime (Rank %d/5)", rank),
					format("+%d%%", math.floor(bonus * 100 + 0.5)), 1, 1, 1, 0.4, 0.8, 1)
				tip:AddDoubleLine("Effective chance", format("%.0f%%", chance * 100), 1, 1, 1, 1, 1, 1)
			else
				tip:AddDoubleLine("Skill-up chance", ns.Skillups.ChanceText(chance, color), 1, 1, 1, 1, 1, 1)
			end
			tip:AddDoubleLine("Cost per skill-up", ns.Skillups.CostText(cost), 1, 1, 1, 1, 1, 1)
		end)
end

-- Market details open and close with a click on their heading, and stay as you
-- left them (open until you close them).
local function toggleMarket(mouseButton)
	if mouseButton ~= "LeftButton" then return end
	ns.db.marketOpen = not ns.db.marketOpen
	Panel.Refresh()
end

local function drawMarket(model, disenchantDetails)
	local hasRows = false
	local marketExpanded = ns.db.marketOpen
	local function marketRow(...)
		if not hasRows then
			addGap()
			local icon = marketExpanded and "UI-MinusButton-Up" or "UI-PlusButton-Up"
			addRow("Market details", "|TInterface\\Buttons\\" .. icon .. ":16:16|t", fonts.heading, toggleMarket)
			hasRows = true
		end
		if marketExpanded then addRow(...) end
	end
	if not (model.output and model.output.bop) then
		drawDemand(model.output, marketRow)
		drawDeposit(model, marketRow)
		drawExpectedDeposit(model, marketRow)
	end
	if disenchantDetails then disenchantDetails(marketRow) end
end

local function saleProceedsLabel(output)
	if output.soldToDisenchant then return "Sale proceeds " .. Color("muted", "(disenchant)") end
	if output.soldToVendor then return "Sale proceeds " .. Color("muted", "(vendor)") end
	if output.ahCut and output.expectedDeposit then
		return "Sale proceeds " .. Color("muted", "(after fees)")
	end
	if output.ahCut then return "Sale proceeds" .. cutNote(output.ahCut, output.sale, "AH cut") end
	if output.expectedDeposit then return "Sale proceeds " .. Color("muted", "(after deposit)") end
	return "Sale proceeds"
end

local function saleProceedsTooltip(output)
	local info = output.saleInfo
	if not info or (not info.soldToVendor and not info.soldToDisenchant and (info.rawAhCut or 0) <= 0 and (info.rawExpectedDeposit or 0) <= 0) then return end
	return function(tip)
		tip:SetText("Sale proceeds")
		if info.soldToDisenchant then
			tip:AddDoubleLine("Disenchant value (average)", Money(info.disenchantProceeds * count), 1, 1, 1, 1, 1, 1)
			if info.ahNet then
				tip:AddDoubleLine("AH proceeds after fees", Money(info.ahNet * count), 0.53, 0.53, 0.53, 0.53, 0.53, 0.53)
			end
			if info.vendorProceeds then
				tip:AddDoubleLine("Vendor sell price", Money(info.vendorProceeds * count), 0.53, 0.53, 0.53, 0.53, 0.53, 0.53)
			end
			tip:AddLine(" ")
			tip:AddLine("Disenchanting pays more on average than selling, so the disenchant value is used with no AH fees.",
				0.53, 0.53, 0.53, true)
			return
		end
		if info.bop then
			tip:AddDoubleLine("Vendor sell price", Money(info.vendorProceeds * count), 1, 1, 1, 1, 1, 1)
			tip:AddLine(" ")
			tip:AddLine("Bind on Pickup items cannot be sold on the auction house, so the vendor sell price is used with no AH fees.",
				0.53, 0.53, 0.53, true)
			return
		end
		if output.sale then
			tip:AddDoubleLine("Auction house price", Money(output.sale * count), 1, 1, 1, 1, 1, 1)
		end
		if info.rawAhCut and info.rawAhCut > 0 then
			tip:AddDoubleLine(format("Auction house cut (%d%%)", ns.AH_CUT * 100),
				Money(-info.rawAhCut * count), 1, 1, 1, 1, 1, 1)
		end
		if info.rawExpectedDeposit and info.rawExpectedDeposit > 0 then
			local durText = ns.AUCTION_DURATIONS[info.duration] or ""
			local rateText = info.saleRate and format(", %.0f%%", info.saleRate * 100) or ""
			tip:AddDoubleLine(format("Expected AH deposit (%s%s)", durText, rateText),
				Money(-info.rawExpectedDeposit * count), 1, 1, 1, 1, 1, 1)
		end
		if info.soldToVendor then
			if info.ahNet then
				tip:AddDoubleLine("AH proceeds after fees", Money(info.ahNet * count), 0.53, 0.53, 0.53, 0.53, 0.53, 0.53)
			end
			if info.vendorProceeds then
				tip:AddDoubleLine("Vendor sell price", Money(info.vendorProceeds * count), 1, 1, 1, 1, 1, 1)
			end
			tip:AddLine(" ")
			tip:AddLine("Vendor pays more than selling on the auction house after fees, so the vendor price is used with no AH fees.",
				0.53, 0.53, 0.53, true)
		elseif info.vendorProceeds then
			tip:AddDoubleLine("Vendor sell price", Money(info.vendorProceeds * count), 0.53, 0.53, 0.53, 0.53, 0.53, 0.53)
		end
	end
end

C.WARNING_ICON = format("|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:%d:%d:0:-1|t ", Layout.ICON_SIZE - 2, Layout.ICON_SIZE - 2)
local dismissedListMetric = nil

-- Reminds the player when the profession window's recipe list isn't showing
-- profits (e.g. Crafting cost or skill-up cost), with click to dismiss and
-- right-click to switch back to Profit.
local function drawListMetricWarning()
	if not (ns.RecipeProfit and ns.RecipeProfit.ActiveMetric) then return end
	local m, info = ns.RecipeProfit.ActiveMetric()
	if not (m and m ~= "profit" and info) then
		dismissedListMetric = nil
		return
	end
	if dismissedListMetric == m then return end
	addGap()
	addRow(C.WARNING_ICON .. Color("warning", format("Recipe list shows %s (not profit)", info.label)), nil, nil, function(mouseButton)
		if mouseButton == "RightButton" then
			if ns.RecipeProfit and ns.RecipeProfit.SetMetric then
				ns.RecipeProfit.SetMetric("profit")
			else
				ns.Options.Set("listMetric", "profit")
			end
		else
			dismissedListMetric = m
			if GameTooltip then GameTooltip:Hide() end
			Panel.Refresh()
		end
	end, function(tip)
		tip:SetText(info.label)
		tip:AddLine("The recipe list on the left is showing " .. info.label:lower() .. " instead of profit.", 1, 1, 1, true)
		tip:AddLine(" ")
		tip:AddLine(Color("simulated", "Click: dismiss for now"))
		tip:AddLine(Color("simulated", "Right-click: switch recipe list back to Profit"))
	end)
end

local function drawCraft(model)
	local output = model.output
	local sub = output and format("Makes %sx %s", output.qtyText, output.link) or nil
	if not sub and model.isProcessing then
		if model.salvageTarget then
			sub = format("Processes %dx %s", model.salvageTarget.qty,
				model.salvageTarget.link or ns.Format.Item(model.salvageTarget.itemID, 1))
		else
			sub = "Processing · tracks actual results"
		end
	end
	drawHeader(model, sub, (output and output.link) or (model.salvageTarget and model.salvageTarget.link))
	drawBack(model)
	drawListMetricWarning()
	drawHeadline(model)
	local disenchantDetails
	if output then
		addGap()
		if output.sale then
			local net = output.net or (output.sale - (output.ahCut or 0) - (output.expectedDeposit or 0))
			addRow(saleProceedsLabel(output), Money(net * count), nil, nop, saleProceedsTooltip(output))
		elseif output.bop then
			addRow("Sale proceeds", Color("muted", "Bind on Pickup"))
		else
			addRow("Sale proceeds", Color("warning", "no price"))
		end
	end
	if #model.materials > 0 then addRow("Material cost", Money(-model.cost * count)) end
	if output and not output.bop then
		local breakEvenDeposit = ns.db.subtractExpectedDeposit and output.saleInfo and output.saleInfo.rawExpectedDeposit or nil
		local breakEven, breakEvenProcs = ns.Model.BreakEven(model.cost, output.made, ns.db.ahCut, model.procs, breakEvenDeposit)
		if breakEven then
			local shown = breakEvenProcs or breakEven
			local feeNote = (ns.db.ahCut and breakEvenDeposit and breakEvenDeposit > 0)
				and " after the 5% auction house cut and expected deposit"
				or (ns.db.ahCut and " after the 5% auction house cut"
				or (breakEvenDeposit and breakEvenDeposit > 0 and " after expected deposit" or ""))
			addRow(Color("muted", "Break-even price"), Color("muted", Money(shown)), nil, nop, function(tip)
				tip:SetText("Break-even price")
				tip:AddLine(format("The lowest auction house price for one item that doesn't lose gold%s.", feeNote),
					1, 1, 1, true)
				if breakEvenProcs then
					tip:AddLine(" ")
					tip:AddDoubleLine("With average procs", Money(breakEvenProcs), 1, 1, 1, 1, 1, 1)
					tip:AddDoubleLine("Without procs", Money(breakEven), 1, 1, 1, 1, 1, 1)
				end
			end)
		end
	end
	if output then
		disenchantDetails = drawDisenchant(model)
	end
	drawMaterials(model)
	drawSkillup(model)
	if output then
		drawConcentration(model)
	end
	-- Right above the blue row, which follows it. (Orders have their own rule.)
	local legacy = model.isLegacy == true or not ns.QUALITY_CRAFTING
	addGap()
	addStrategyDropdown(legacy)
	-- Only on Dragonflight, The War Within and Midnight recipes, where quality
	-- reagents, ranks and concentration exist. Legacy crafting uses the same
	-- Buy missing / Craft myself / Cheapest way flow as WoW Forever.
	if ns.QUALITY_CRAFTING and not legacy then
		addConcentrationDropdown(ns.db.craftStrategy == "cheapest"
			and "Crafting strategy is set to Cheapest materials, so this changes nothing for this recipe."
			or not model.hasQualities and "This recipe has no quality ranks to concentrate for."
			or model.ways == 0 and "This recipe has no materials or ranks to choose between, so this changes nothing for it."
			or nil)
	end
	addVendorRow()
	if legacy and ns.Chains and ns.Chains.Active and ns.Chains.Active() then addCooldownRow() end
	drawBest(model)
	drawProcs(model)
	if output then drawMarket(model, disenchantDetails) end
	drawFooter(model)
end

-- An order's income: the commission after the cut and the rewards that sell, with
-- their sum on the heading. A reward that could sell but has no price gets a line
-- that says so. Rewards that don't sell share one grey line of icons, named in
-- its tooltip.
local function drawIncome(model)
	local income, sellable, unpriced, other = model.receive, {}, {}, {}
	for _, reward in ipairs(model.rewards) do
		if reward.value then
			income = income + reward.value
			sellable[#sellable + 1] = reward
		elseif reward.unpriced then
			unpriced[#unpriced + 1] = reward
		else
			other[#other + 1] = reward
		end
	end
	addGap()
	addHeading("Income", Color(ns.AmountColor(income), Money(income)))
	-- One line, after the consortium's cut.
	addRow("Commission" .. cutNote(model.consortiumCut, model.commission, "cut"), Money(model.receive))
	for _, reward in ipairs(sellable) do
		local label = reward.currency and ns.Format.Currency(reward.currency, reward.qty) or Item(reward.itemID, reward.qty)
		if reward.estimated and reward.estimate then
			local est = reward.estimate
			addRow(label .. Color("muted", " (estimated)"), Money(reward.value), nil, nop, function(tip)
				tip:SetText("Estimated reward value")
				tip:AddLine(format("From %d bag%s opened (live AH prices).", est.opens, est.opens == 1 and "" or "s"),
					0.53, 0.53, 0.53, true)
				for i = 1, math.min(6, #est.breakdown) do
					local drop = est.breakdown[i]
					if drop.expected > 0 then
						local name = (ns.Format and ns.Format.ItemName and ns.Format.ItemName(drop.itemID))
							or ("Item " .. drop.itemID)
						tip:AddDoubleLine(format("%s  %.0f%% (%.2f/bag)", name, drop.pct * 100, drop.avgQty),
							Money(drop.expected), 1, 1, 1, 1, 1, 1)
					end
				end
			end)
		else
			addRow(label, Money(reward.value))
		end
	end
	for _, reward in ipairs(unpriced) do
		addRow(Item(reward.itemID, reward.qty), Color("warning", "no price"), nil, nop, function(tip)
			tip:SetText("No price")
			tip:AddLine("This reward can be sold, but your price source has no price for it, so the profit doesn't count it.",
				1, 1, 1, true)
		end)
	end
	if #other > 0 then
		local icons = {}
		for _, reward in ipairs(other) do
			local icon = reward.currency and reward.currency.iconFileID or C_Item.GetItemIconByID(reward.itemID)
			icons[#icons + 1] = format("%dx |T%s:%d|t", reward.qty, icon or 134400, Layout.ICON_SIZE)
		end
		addRow(Color("muted", "Rewards") .. "  " .. table.concat(icons, "  "), Color("muted", "not sellable"), nil, nop,
			function(tip)
				tip:SetText("Rewards that don't sell")
				for _, reward in ipairs(other) do
					local lineLabel = reward.currency and ns.Format.Currency(reward.currency, reward.qty)
						or Item(reward.itemID, reward.qty)
					local est = reward.estimate
					if est and est.value > 0 then
						lineLabel = lineLabel .. "  " .. Color("muted", format("est. %s (%d bag%s)",
							Money(est.value * reward.qty), est.opens, est.opens == 1 and "" or "s"))
					end
					tip:AddLine(lineLabel, 1, 1, 1)
				end
				tip:AddLine(" ")
				tip:AddLine("Turn on Count estimated value of patron bags and Moxie in Patron orders options to include "
					.. "learned bag values.", 0.4, 0.8, 1, true)
			end)
	end
end

local function drawOrder(model)
	drawHeader(model, model.recipeName)
	drawHeadline(model)
	drawIncome(model)

	drawMaterials(model)
	-- Right above the blue row, which follows them: the order's own choices.
	if #model.materials > 0 and not model.isRecraft then
		addGap()
		addOrderChoices(model)
		addVendorRow()
	end
	drawBest(model)
	if #model.materials == 0 then
		addGap()
		addRow(Color("good", "Customer provides all materials"))
	end

	local quality = model.simulatedQuality
	if quality then
		-- Set apart from the costs, in the same blue as the "simulated" tags.
		addGap()
		-- Say when the form's concentration is what reaches it.
		local concentration = quality.concentration
			and Color("simulated", format(" (%d concentration)",quality.concentration)) or ""
		addRow(Color("simulated", "Simulated quality:") .. " " .. quality.markup .. concentration)
		if quality.belowMinimum then
			addRow(Color("loss", "Below the order's minimum quality (") .. quality.belowMinimum .. Color("loss", ")"))
		end
	end

	drawProcs(model)
	drawFooter(model)
end

---------------------------------------------------------------------------
-- Rendering
---------------------------------------------------------------------------

local function buildModel()
	local db = ns.db
	local page = ns.Blizzard.ActivePage()
	if page == "order" and db.orders then
		local ctx = ns.Blizzard.OrderContext()
		return ctx and ns.Model.Order(ctx)
	elseif page == "craft" and db.crafting then
		local ctx = ns.Blizzard.CraftContext()
		if ctx then return ns.Model.Craft(ctx) end
	end
end

-- Every item the model shows, by itemID: its name arriving from the server
-- redraws the panel.
local function itemsOf(model)
	local items = {}
	local function add(list)
		for _, entry in pairs(list or {}) do
			if entry.itemID then items[entry.itemID] = true end
		end
	end
	add(model.materials)
	add(model.missing)
	add(model.rewards)
	add(model.cheaper)
	add(model.best and model.best.list)
	if model.output and model.output.link then
		local itemID = C_Item.GetItemInfoInstant(model.output.link)
		if itemID then items[itemID] = true end
	end
	return items
end
local shownItems = {}

-- A redraw can change the row under the mouse (tracked, simulated...), so its
-- tooltip is drawn again, or hidden if the row isn't clickable any more.
local function refreshTooltip()
	for _, row in ipairs(rows) do
		local button = row.button
		if button and GameTooltip:IsOwned(button) then
			if button:IsVisible() and button.tooltip then
				button:GetScript("OnEnter")(button)
			else
				GameTooltip:Hide()
			end
			return
		end
	end
end

-- Whether the panel is open while the profession window is. Each time that
-- window opens it starts as the "Open with the profession window" option says;
-- the Craftonomics button on the window then opens or closes it.
local open = true

-- Redraws right away. Prefer Panel.Refresh, which batches redraws.
function Panel.Render()
	refreshQueued = false
	if not frame then return end
	local model, waiting = buildModel()
	-- A recipe with many material mixes takes a few frames to work out: the panel
	-- shows what it had until then.
	if waiting then
		Panel.Refresh()
		return
	end
	rowCount, dividerCount, bandCount, contentHeight, profitRow, procRow = 0, 0, 0, 0, nil, nil
	rowButtonUsed, craftsBoxUsed, craftButtonUsed = false, false, false
	frame.sessionLogBtnUsed = false
	wipe(dropdownsUsed)
	wipe(checksUsed)
	-- The Crafts box is for the recipe it was typed on: another one starts at 1.
	-- One you came to from a material, or went back to, starts on what you're
	-- short of there, or on what it was on.
	local crafting = model ~= nil and model.kind == "craft"
	if crafting and model.key ~= craftsKey then
		local start = activeCraftCount(model.key) or ((headingTo == model.key and GetTime() <= headingUntil) and headingCrafts or 1)
		-- The amount box next to Create follows the new number, not the old one.
		if crafts > 1 or start > 1 then ns.Blizzard.SetCraftAmount(start, model.key) end
		crafts, craftsKey = start, model.key
		if craftsBox then craftsBox:ClearFocus() end
	end
	count = crafting and crafts or 1
	shownMissing = model and (count > 1 and model.missingFor(count) or model.missing)
	-- Before the rows, which leave room for it.
	ns.BestCraftsList.UpdateTab()

	Panel.current = model
	shownItems = model and itemsOf(model) or {}
	if not (model and open) then
		if crafting then updateTrail(model) end
		frame:Hide()
		refreshTooltip()
		ns.Best.Check(model)
		return
	end
	if model.kind == "order" then drawOrder(model) else drawCraft(model) end

	for i = rowCount + 1, #rows do
		rows[i].left:Hide()
		rows[i].right:Hide()
		if rows[i].button then rows[i].button:Hide() end
		if rows[i].cart then rows[i].cart:Hide() end
	end
	for i = dividerCount + 1, #dividers do dividers[i]:Hide() end
	for i = bandCount + 1, #bands do bands[i]:Hide() end
	if rowButton and not rowButtonUsed then rowButton:Hide() end
	if frame.sessionLogBtn and not frame.sessionLogBtnUsed then frame.sessionLogBtn:Hide() end
	if craftButton and not craftButtonUsed then
		craftButton:Hide()
		maxButton:Hide()
	end
	if craftsBox and not craftsBoxUsed then
		craftsBox:Hide()
		if craftsDec then craftsDec:Hide() end
		if craftsInc then craftsInc:Hide() end
		if queueButton then queueButton:Hide() end
	end
	for key, check in pairs(checks) do
		if not checksUsed[key] then check:Hide() end
	end
	for name, dropdown in pairs(dropdowns) do
		if not dropdownsUsed[name] then dropdown:Hide() end
	end
	frame:SetHeight(Layout.PAD_TOP + contentHeight + Layout.PAD_BOTTOM)
	frame:Show()
	refreshTooltip()
	ns.Best.Check(model)
end

-- Opens the panel, or closes it: the Craftonomics button on the profession window.
-- It stays that way until the profession window is opened again.
function Panel.Toggle()
	open = not open
	Panel.Render()
end

-- Records when a multi-craft batch starts so switching recipes and coming back restores what's left.
function Panel.CraftStarted(recipeID, amount)
	if not recipeID then return end
	amount = math.max(1, math.min(math.floor(tonumber(amount) or 1), ns.Shopping.MAX_CRAFTS))
	if amount > 1 then
		activeBatch.recipeID, activeBatch.left, activeBatch.at = recipeID, amount, GetTime()
		if craftsKey == recipeID and crafts ~= amount then setCrafts(amount, true) end
	else
		activeBatch.recipeID, activeBatch.left = nil, 0
	end
end

function Panel.CraftStopped(recipeID)
	if not recipeID or recipeID == activeBatch.recipeID then activeBatch.recipeID, activeBatch.left = nil, 0 end
end

-- Redraws once at the end of this frame, however many times it's called.
-- A craft of `recipeID` finished. Updates the active batch count and, when that's
-- the recipe the Crafts box is for, counts the box and panel down together.
function Panel.Crafted(recipeID, remaining)
	if not recipeID then return end
	if recipeID == activeBatch.recipeID then
		activeBatch.left = remaining ~= nil and math.max(math.floor(remaining), 0) or math.max(activeBatch.left - 1, 0)
		activeBatch.at = GetTime()
		if activeBatch.left <= 0 then activeBatch.recipeID, activeBatch.left = nil, 0 end
	end
	if recipeID ~= craftsKey then return end
	if remaining and remaining >= 1 then
		crafts = math.min(math.floor(remaining), ns.Shopping.MAX_CRAFTS)
	elseif crafts > 1 then
		crafts = crafts - 1
	else
		return
	end
	ns.Blizzard.SetCraftAmount(crafts, craftsKey)
	Panel.Refresh()
end

-- Opens `recipeID` (switching professions if needed) and pre-fills `craftsCount` in the Crafts box.
function Panel.OpenRecipe(recipeID, professionID, craftsCount)
	if not recipeID then return false end
	if not ns.Blizzard.OpenRecipe(recipeID, professionID) then return false end
	if craftsCount then
		local amount = math.max(1, math.min(math.floor(craftsCount), ns.Shopping.MAX_CRAFTS))
		headingTo, headingUntil, headingCrafts = recipeID, GetTime() + C.HEADING_SECONDS, amount
		if craftsKey == recipeID then setCrafts(amount) end
	end
	return true
end

function Panel.Refresh()
	if refreshQueued or not frame then return end
	refreshQueued = true
	C_Timer.After(0, Panel.Render)
end

function Panel.Frame()
	return frame
end

-- Where the proc animation starts: "This craft made", or the Profit/Loss amount, or nil.
function Panel.ProfitAnchor()
	local row = procRow or profitRow
	return row and row.right
end

---------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------

-- Puts the panel at its saved spot (relative to the profession window) and size.
function Panel.Place()
	if not frame then return end
	-- By default clear of Forever's side tabs, as far from them as from the window elsewhere.
	local pos = ns.db.pos or { x = Layout.DEFAULT_POS.x + ns.Blizzard.SideTabsWidth(), y = Layout.DEFAULT_POS.y }
	frame:SetScale(ns.db.scale)
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", ProfessionsFrame, "TOPRIGHT", pos.x, pos.y)
end

-- The panel's close button, and the room it takes left of the corner: the
-- options button sits that much further in (see Layout.GEAR_SPACE, which has
-- room for both).
C.CLOSE_SIZE, C.CLOSE_SPACE = 22, 18

-- The Craftonomics button on the profession window's title bar, left of where
-- the window's own buttons and other addons' sit: it opens and closes the panel.
C.TOGGLE_WIDTH, C.TOGGLE_HEIGHT = 92, 20
C.TOGGLE_X, C.TOGGLE_Y = -30, -1 -- minimum inset from the window's top right corner

local function createToggle()
	local toggle = CreateFrame("Button", nil, ProfessionsFrame, "UIPanelButtonTemplate")
	toggle:SetSize(C.TOGGLE_WIDTH, C.TOGGLE_HEIGHT)
	Panel.ToggleButton = function() return toggle end
	-- Over the title bar's art and TitleContainer drag handle (OneForAll etc.),
	-- and clear of CloseButton, MaximizeMinimize, and corner addon buttons (TSM).
	if ns.Blizzard.PlaceTitleButton then
		ns.Blizzard.PlaceTitleButton(toggle, "RIGHT", -C.TOGGLE_X, C.TOGGLE_Y)
	else
		toggle:SetPoint("TOPRIGHT", ProfessionsFrame, "TOPRIGHT", C.TOGGLE_X, C.TOGGLE_Y)
		if ns.Blizzard.RaiseTitleButton then
			ns.Blizzard.RaiseTitleButton(toggle)
		elseif ProfessionsFrame.CloseButton then
			toggle:SetFrameLevel(ProfessionsFrame.CloseButton:GetFrameLevel() + 5)
		end
	end
	toggle:SetText("Craftonomics")
	toggle:SetScript("OnClick", Panel.Toggle)
	toggle:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Craftonomics")
		GameTooltip:AddLine("Click: open or close the Craftonomics panel.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	toggle:SetScript("OnLeave", GameTooltip_Hide)
	-- Each time the window opens, the panel starts open or closed as the option says.
	open = ns.db.panelAuto == true
	ProfessionsFrame:HookScript("OnShow", function()
		open = ns.db.panelAuto == true
		if not ns.Blizzard.PlaceTitleButton and ns.Blizzard.RaiseTitleButton then
			ns.Blizzard.RaiseTitleButton(toggle)
			C_Timer.After(0, function() ns.Blizzard.RaiseTitleButton(toggle) end)
		end
	end)
	-- The Back row's way back ends when the window closes (not when it only
	-- switches to another profession).
	ns.Blizzard.WatchWindowClosed(function()
		wipe(trail)
		headingTo = nil
	end)
end

local function createFrame()
	frame = CreateFrame("Frame", "CraftonomicsPanel", ProfessionsFrame, "BackdropTemplate")
	frame:SetWidth(Layout.WIDTH)
	-- On top of the profession window, should it be dragged over it: a frame level
	-- alone isn't enough (Blizzard raises the window's own layers when it's clicked),
	-- so a higher strata. Also above other addons' buttons on its edge (AllTheThings).
	frame:SetFrameStrata("HIGH")
	frame:SetBackdrop({
		bgFile = C.WHITE,
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	frame:SetBackdropColor(0.14, 0.12, 0.10, 1)
	frame:SetBackdropBorderColor(unpack(Layout.BORDER))
	frame:Hide()

	-- Drag to move (unless locked); the spot is remembered relative to the profession window.
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self)
		if not ns.db.locked then self:StartMoving() end
	end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		-- Offsets are in the panel's own (scaled) coordinates.
		local scale = self:GetEffectiveScale()
		local parentScale = ProfessionsFrame:GetEffectiveScale()
		ns.db.pos = {
			x = (self:GetLeft() * scale - ProfessionsFrame:GetRight() * parentScale) / scale,
			y = (self:GetTop() * scale - ProfessionsFrame:GetTop() * parentScale) / scale,
		}
		Panel.Place()
	end)

	-- In the corner: closes the panel, as the Craftonomics button on the profession
	-- window does (which opens it again).
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetSize(C.CLOSE_SIZE, C.CLOSE_SIZE)
	close:SetPoint("TOPRIGHT", -3, -4)
	close:SetScript("OnClick", function()
		if open then Panel.Toggle() end
	end)
	close:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Close")
		GameTooltip:AddLine("The Craftonomics button at the top of the profession window opens the panel again.",
			1, 1, 1, true)
		GameTooltip:Show()
	end)
	close:SetScript("OnLeave", GameTooltip_Hide)

	local gear = CreateFrame("Button", nil, frame)
	gear:SetSize(16, 16)
	gear:SetPoint("TOPRIGHT", -(8 + C.CLOSE_SPACE), -8)
	gear:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
	gear:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	gear:SetScript("OnClick", ns.Options.Open)
	gear:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Craftonomics options")
		GameTooltip:Show()
	end)
	gear:SetScript("OnLeave", GameTooltip_Hide)

	createToggle()

	-- Item names arrive from the server after first use; redraw when they do.
	frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	-- The missing materials button follows what you own.
	frame:RegisterEvent("BAG_UPDATE_DELAYED")
	frame:SetScript("OnEvent", function(self, event, itemID)
		-- Other items' names (the Best crafts list loads hundreds) change nothing here.
		if event == "GET_ITEM_INFO_RECEIVED" and not shownItems[itemID] then return end
		-- What you own changes which materials are the most profitable.
		if event == "BAG_UPDATE_DELAYED" then ns.Planner.Reset() end
		if self:IsShown() then Panel.Refresh() end
	end)

	Panel.Place()
end

-- Creates the panel and starts following the profession window. Safe to call
-- more than once.
function Panel.Init()
	if frame or not ns.Blizzard.IsLoaded() then return end
	createFrame()
	ns.Blizzard.Watch(Panel.Refresh, frame)
	ns.Blizzard.WatchCraftAmount(function(amount) setCrafts(amount, true) end)
	ns.Blizzard.WatchCreate(updateCraftButton)
	ns.Results.Init()
end
