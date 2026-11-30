-- Craftonomics: what one craft makes, on each recipe's row of the profession
-- window's own recipe list. The number is the Best crafts list's (see
-- BestCrafts.RowOf): at the rank and with the materials the crafting strategy
-- picks, so only recipes you know have one.
local _, ns = ...

local RecipeProfit = {}
ns.RecipeProfit = RecipeProfit

local Color, Money = ns.Color, ns.Format.Money
local format = string.format

local GAP = 6             -- between a recipe's name and its profit
local RIGHT_PAD = 4       -- the profit to the row's right edge
local LABEL_PAD = 10      -- what the game keeps free next to a recipe's name
local MIN_NAME_WIDTH = 60 -- a row whose name would get narrower than this shows no profit
local REFRESH_DELAY = 0.3 -- redraws are batched this long
local SCAN_DELAY = 0.3    -- a profession that just showed is scanned after this long
local GOLD = 10000        -- copper
local TOGGLE_WIDTH, TOGGLE_HEIGHT = 86, 20
local TOGGLE_X, TOGGLE_Y = 66, -1 -- top-left of the profession window title bar, right of the portrait

local scrollBox       -- the game's recipe list
local toggle          -- top-bar button toggling Profit vs Crafting cost on the recipe list
local filterDropdown  -- Blizzard's Filter dropdown on the recipe list
local rangeRow, rateMinBox, rateMaxBox -- Min/Max (%) input controls injected into the Filter submenu
local menuHooked = false
local texts = {}      -- recipe row (the game's frame) -> our text on it
local narrowed = {}   -- rows whose name we made room next to
local refreshQueued, scanQueued, pendingMissing = false, false, nil
local stale = false   -- the window was closed since the prices were asked for

local function enabled()
	return ns.db.listProfit
end

local METRIC_INFO = {
	profit = {
		button = "List: Profit",
		label = "Profit",
		tip = "Showing craft profit on each recipe row.",
	},
	cost = {
		button = "List: Cost",
		label = "Crafting cost",
		tip = "Showing material crafting cost per craft on each recipe row.",
	},
	skillup = {
		button = "List: Net skill-up",
		label = "Net skill-up cost",
		tip = "Showing average net gold cost per skill point (materials minus resale or vendor value, divided by skill-up chance). Grey recipes are left blank.",
	},
	rawSkillup = {
		button = "List: Raw skill-up",
		label = "Raw skill-up cost",
		tip = "Showing average raw material cost per skill point (materials divided by skill-up chance, ignoring resale value). Grey recipes are left blank.",
	},
}

local function availableMetrics()
	if ns.SKILLUPS then return { "profit", "cost", "skillup", "rawSkillup" } end
	return { "profit", "cost" }
end

local function metric()
	local saved = ns.db.listMetric
	if saved == "cost" then return "cost" end
	if ns.SKILLUPS and (saved == "skillup" or saved == "rawSkillup") then return saved end
	return "profit"
end

-- Whether the profits/costs can show now: your own profession's recipe list.
local function wanted()
	return enabled() and scrollBox ~= nil and scrollBox:IsVisible() and ns.Blizzard.IsOwnProfession()
end

local function formatAmount(amount)
	if ns.QUALITY_CRAFTING and math.abs(amount) >= GOLD then amount = math.floor(amount / GOLD + 0.5) * GOLD end
	return Money(amount)
end

-- The profit as a row shows it: in whole gold from 1 gold up where prices are
-- big, green or red. Grey with a "?" when a material has no price, since the
-- profit is too high then. Nil without a price for what the recipe makes.
local function profitText(row)
	local profit = ns.db.countProcs and row.expected or row.profit
	if not profit then return end
	local text = (profit > 0 and "+" or "") .. formatAmount(profit)
	if row.unpriced > 0 then return Color("muted", text .. "?") end
	return Color(ns.AmountColor(profit), text)
end

-- A material/skill-up cost formatted as a negative amount in light blue (or
-- muted with "?" when some materials lack prices). Blank when zero/free.
local function costAmountText(amount, unpriced)
	if not amount then return end
	if (unpriced or 0) > 0 then
		return Color("muted", amount > 0 and (formatAmount(-amount) .. "?") or "?")
	end
	if amount <= 0 then return end
	return Color("simulated", formatAmount(-amount))
end

-- What the materials for one craft cost, in light blue with a minus (or muted
-- with "?" when any material has no price). Shows for recipes without a sale price too.
local function costText(row)
	return costAmountText(row.cost, row.unpriced)
end

-- Average net gold cost per skill point on WoW Forever, in light blue ("Free"
-- when selling/vendoring covers the craft). Blank for grey recipes.
local function skillupText(row)
	local s = row.skillup
	if not (s and s.cost) then return end
	if (row.unpriced or 0) > 0 then
		if s.cost <= 0 then return Color("muted", "Free?") end
		return Color("muted", formatAmount(-s.cost) .. "?")
	end
	if s.cost <= 0 then return Color("simulated", "Free") end
	return Color("simulated", formatAmount(-s.cost))
end

-- Average raw material cost per skill point on WoW Forever (materials / chance),
-- ignoring resale value. Blank for grey recipes or free materials.
local function rawSkillupText(row)
	return costAmountText(row.skillup and row.skillup.rawCost, row.unpriced)
end

local function rowText(row)
	local m = metric()
	if m == "cost" then return costText(row) end
	if m == "skillup" then return skillupText(row) end
	if m == "rawSkillup" then return rawSkillupText(row) end
	return profitText(row)
end

-- Sets how wide a row's name is, as the game does when it fills the row in, with
-- `taken` more kept free on the right. False when that leaves the name too little.
local function fitName(frame, taken)
	local label, width = frame.Label, frame:GetWidth()
	local locked = frame.LockedIcon:IsShown() and frame.LockedIcon:GetWidth() or 0
	local count = frame.Count:IsShown() and frame.Count:GetStringWidth() or 0
	local room = width - (locked + count + LABEL_PAD + frame.SkillUps:GetWidth() + taken)
	if taken > 0 and room < MIN_NAME_WIDTH then return false end
	label:SetWidth(width)
	label:SetWidth(math.min(room, label:GetStringWidth()))
	return true
end

-- A row's recipe, as the game shows it there: the highest rank you know of a
-- recipe that has ranks. Nil for a row that isn't a recipe's.
local function recipeOf(frame)
	local node = frame.GetElementData and frame:GetElementData()
	local data = node and node.GetData and node:GetData()
	local info = data and data.recipeInfo
	if not info then return end
	local highest = Professions and Professions.GetHighestLearnedRecipe and Professions.GetHighestLearnedRecipe(info)
	return highest or info
end

local function scanSoon(recipeID)
	if recipeID and not pendingMissing then pendingMissing = recipeID end
	if scanQueued then return end
	scanQueued = true
	C_Timer.After(SCAN_DELAY, function()
		local missing = pendingMissing
		scanQueued, pendingMissing = false, nil
		if wanted() then ns.BestCrafts.Ensure(missing) end
	end)
end

local function textOn(frame)
	local text = texts[frame]
	if not text then
		-- The font of the row's name, where the game has it.
		text = frame:CreateFontString(nil, "OVERLAY",
			GameFontHighlight_NoShadow and "GameFontHighlight_NoShadow" or "GameFontHighlight")
		text:SetDrawLayer("OVERLAY", 1) -- with the row's name, under its highlight
		text:SetJustifyH("RIGHT")
		text:SetWordWrap(false)
		texts[frame] = text
	end
	return text
end

-- Takes a row's profit off, and gives its name the room back.
local function clearRow(frame)
	local text = texts[frame]
	if text then text:Hide() end
	if narrowed[frame] then
		narrowed[frame] = nil
		fitName(frame, 0)
	end
end

-- Draws one row of the recipe list: its profit at the right, the name cut short
-- before it.
local function drawRow(frame)
	-- Only recipe rows have these; categories and dividers don't.
	if not (type(frame) == "table" and frame.Label and frame.Count and frame.LockedIcon and frame.SkillUps) then return end
	local info = recipeOf(frame)
	if not (info and wanted()) then return clearRow(frame) end
	local row = ns.BestCrafts.RowOf(info.recipeID)
	if not row then
		scanSoon(info.recipeID)
		return clearRow(frame)
	end
	local shown = rowText(row)
	if not shown then return clearRow(frame) end
	local text = textOn(frame)
	text:SetText(shown)
	if not fitName(frame, text:GetStringWidth() + GAP) then return clearRow(frame) end
	narrowed[frame] = true
	local locked = frame.LockedIcon:IsShown() and frame.LockedIcon:GetWidth() or 0
	text:ClearAllPoints()
	text:SetPoint("RIGHT", frame, "RIGHT", -(RIGHT_PAD + locked), 0)
	text:Show()
end

local function nextMetric(current)
	local list = availableMetrics()
	for i, key in ipairs(list) do
		if key == current then return list[(i % #list) + 1] end
	end
	return list[1]
end

local function updateToggle()
	if not toggle then return end
	local info = METRIC_INFO[metric()]
	toggle:SetText(info.button)
	if toggle.SetWidth then
		local width = math.max(TOGGLE_WIDTH, (toggle.GetTextWidth and toggle:GetTextWidth() or 0) + 22)
		toggle:SetWidth(width)
	end
	if ns.Blizzard.RaiseTitleButton then ns.Blizzard.RaiseTitleButton(toggle) end
	toggle:SetShown(wanted())
end

local function showToggleTooltip(self)
	if not GameTooltip then return end
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	local current = metric()
	local info = METRIC_INFO[current]
	local nextInfo = METRIC_INFO[nextMetric(current)]
	local list = availableMetrics()
	GameTooltip:SetText("Recipe list: " .. info.label)
	local hint = info.tip .. "\n\nLeft-click: switch to " .. nextInfo.label .. "."
	if #list > 2 then hint = hint .. "\nRight-click: pick directly." end
	GameTooltip:AddLine(hint, 1, 1, 1, true)
	GameTooltip:Show()
end

-- The active recipe list metric key and metadata when the list overlay is on.
function RecipeProfit.ActiveMetric()
	if not enabled() then return end
	local m = metric()
	return m, METRIC_INFO[m]
end

function RecipeProfit.SetMetric(mode)
	local valid = false
	for _, key in ipairs(availableMetrics()) do
		if key == mode then valid = true; break end
	end
	if not valid then mode = "profit" end
	if ns.Options and ns.Options.Set then
		ns.Options.Set("listMetric", mode)
	else
		ns.db.listMetric = mode
		if ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
	end
	updateToggle()
	RecipeProfit.Render()
	if toggle and GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(toggle) then
		showToggleTooltip(toggle)
	end
end

function RecipeProfit.ToggleMetric()
	RecipeProfit.SetMetric(nextMetric(metric()))
end

local function openToggleMenu(owner)
	if not (MenuUtil and MenuUtil.CreateContextMenu) then return false end
	MenuUtil.CreateContextMenu(owner, function(_, root)
		for _, key in ipairs(availableMetrics()) do
			local target = key
			root:CreateRadio(METRIC_INFO[target].label, function() return metric() == target end, function()
				RecipeProfit.SetMetric(target)
			end)
		end
	end)
	return true
end

function RecipeProfit.ToggleButton()
	return toggle
end

local function createToggle()
	if toggle or not (ProfessionsFrame and CreateFrame) then return end
	toggle = CreateFrame("Button", nil, ProfessionsFrame, "UIPanelButtonTemplate")
	toggle:SetSize(TOGGLE_WIDTH, TOGGLE_HEIGHT)
	toggle:SetPoint("TOPLEFT", ProfessionsFrame, "TOPLEFT", TOGGLE_X, TOGGLE_Y)
	if ns.Blizzard.RaiseTitleButton then
		ns.Blizzard.RaiseTitleButton(toggle)
	elseif ProfessionsFrame.CloseButton and ProfessionsFrame.CloseButton.GetFrameLevel then
		toggle:SetFrameLevel(ProfessionsFrame.CloseButton:GetFrameLevel() + 5)
	end
	if toggle.RegisterForClicks then toggle:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
	toggle:SetScript("OnClick", function(self, button)
		if button == "RightButton" and openToggleMenu(self) then return end
		RecipeProfit.ToggleMetric()
	end)
	toggle:SetScript("OnEnter", showToggleTooltip)
	toggle:SetScript("OnLeave", GameTooltip_Hide)
	if ProfessionsFrame.HookScript then
		ProfessionsFrame:HookScript("OnShow", function()
			if ns.Blizzard.RaiseTitleButton then
				ns.Blizzard.RaiseTitleButton(toggle)
				C_Timer.After(0, function() ns.Blizzard.RaiseTitleButton(toggle) end)
			end
		end)
	end
	updateToggle()
end

function RecipeProfit.Render()
	refreshQueued = false
	updateToggle()
	if not (scrollBox and scrollBox:IsVisible()) then return end
	-- A window opened again asks the price addons again.
	if stale and wanted() then
		stale = false
		ns.BestCrafts.Reprice(true)
	end
	if wanted() and ns.BestCrafts.IsStale and ns.BestCrafts.IsStale() then
		ns.BestCrafts.Ensure()
	end
	scrollBox:ForEachFrame(drawRow)
end

-- Redraws once shortly, however many times it's called.
function RecipeProfit.Refresh()
	updateToggle()
	if refreshQueued or not (scrollBox and scrollBox:IsVisible()) then return end
	refreshQueued = true
	C_Timer.After(REFRESH_DELAY, RecipeProfit.Render)
end

-- The game filled a row in. The row is the first frame among what it passes.
local function onRowFilled(...)
	for i = 1, select("#", ...) do
		local arg = select(i, ...)
		if type(arg) == "table" and arg.GetElementData and arg.GetObjectType then return drawRow(arg) end
	end
end

---------------------------------------------------------------------------
-- Native recipe list Sale Rate filter (injected into Blizzard's Filter menu)
---------------------------------------------------------------------------

local function normalizeBound(v)
	if type(v) ~= "number" then return false end
	return math.max(0, math.min(100, math.floor(v + 0.5)))
end

local function parseRateBound(text)
	if type(text) ~= "string" then return false end
	local trimmed = text:match("^%s*(.-)%s*$")
	if trimmed == "" then return false end
	local num = tonumber(trimmed)
	if not num then return false end
	return normalizeBound(num)
end

local function currentProfessionID()
	if C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo and ns.Blizzard and ns.Blizzard.ShownBaseProfession then
		local base = ns.Blizzard.ShownBaseProfession()
		if base then return base end
	end
	local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
	local info = page and page.professionInfo
	local id = info and (info.parentProfessionID and info.parentProfessionID > 0 and info.parentProfessionID or info.professionID)
	return (id and id > 0) and id or nil
end

local function saleRateBounds(profID)
	if not (ns.Prices and ns.Prices.HasSaleRate and ns.Prices.HasSaleRate()) then return nil, nil end
	profID = profID or currentProfessionID()
	local map = ns.db and ns.db.listRateByProf
	local entry = profID and map and map[profID]
	if not entry then return nil, nil end
	local lo = type(entry.min) == "number" and entry.min or nil
	local hi = type(entry.max) == "number" and entry.max or nil
	return lo, hi
end

local function rateFilterActive()
	local lo, hi = saleRateBounds()
	return lo ~= nil or hi ~= nil
end

local function rateSourceLabel()
	if ns.Prices and ns.Prices.SaleRateSource and ns.Prices.SaleRateSource() == "tsm" then
		return "TSM Sale Rate"
	end
	return "Your Sale Rate"
end

local function rateMenuLabel()
	local label = rateSourceLabel()
	local lo, hi = saleRateBounds()
	if lo and hi then return format("%s (%d%%-%d%%)", label, lo, hi) end
	if lo then return format("%s (%d%%+)", label, lo) end
	if hi then return format("%s (0%%-%d%%)", label, hi) end
	return label
end

local function recipeSaleRate(recipeID)
	if not (recipeID and ns.Prices and ns.Prices.SaleRate) then return nil end
	local itemID, link
	local row = ns.BestCrafts and ns.BestCrafts.RowOf and ns.BestCrafts.RowOf(recipeID)
	if row and row.output then
		itemID, link = row.output.itemID, row.output.link
	end
	if not itemID and C_TradeSkillUI and C_TradeSkillUI.GetRecipeOutputItemData then
		local ok, out = pcall(C_TradeSkillUI.GetRecipeOutputItemData, recipeID)
		if ok and out then itemID, link = out.itemID, out.hyperlink end
	end
	if not itemID and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then
		local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
		if ok and schem then itemID = schem.outputItemID end
	end
	if not itemID and ns.ENCHANT_SCROLLS then itemID = ns.ENCHANT_SCROLLS[recipeID] end
	if not itemID then return nil end
	return ns.Prices.SaleRate(link or ("item:" .. itemID), itemID)
end

local function passesRateFilter(recipeInfo, lo, hi)
	local highest = Professions and Professions.GetHighestLearnedRecipe and Professions.GetHighestLearnedRecipe(recipeInfo)
	local info = highest or recipeInfo
	local rate = info and recipeSaleRate(info.recipeID)
	if not rate then return false end
	local percent = math.floor(rate * 100 + 0.5)
	if lo and percent < lo then return false end
	if hi and percent > hi then return false end
	return true
end

local function pruneNode(node, lo, hi, isRoot)
	local children = node.GetNodes and node:GetNodes()
	if not children then return false, false end
	local hasDirectRecipe, hasSubcategory, hasUnlearnedCategory, removed = false, false, false, false
	for i = #children, 1, -1 do
		local child = children[i]
		local data = child.GetData and child:GetData()
		if data and data.recipeInfo then
			if not passesRateFilter(data.recipeInfo, lo, hi) then
				node:Remove(child, true)
				removed = true
			else
				hasDirectRecipe = true
			end
		elseif data and data.categoryInfo then
			local kept, childRemoved = pruneNode(child, lo, hi, false)
			if childRemoved then removed = true end
			if not kept then
				node:Remove(child, true)
				removed = true
			else
				hasSubcategory = true
				if data.categoryInfo.unlearned then hasUnlearnedCategory = true end
			end
		end
	end
	if (not isRoot and hasSubcategory and not hasDirectRecipe) or (isRoot and not hasUnlearnedCategory) then
		children = node:GetNodes()
		for i = #children, 1, -1 do
			local child = children[i]
			local data = child.GetData and child:GetData()
			if data and ((not isRoot and (data.topPadding or data.bottomPadding)) or (isRoot and data.isDivider)) then
				node:Remove(child, true)
				removed = true
			end
		end
	end
	return hasDirectRecipe or hasSubcategory, removed
end

local function filterDataProvider(dataProvider, list)
	local dropdown = filterDropdown or (ns.Blizzard.FilterDropdown and ns.Blizzard.FilterDropdown())
	if dropdown and dropdown.ValidateResetState then dropdown:ValidateResetState() end
	if not (dataProvider and dataProvider.GetRootNode) then return end
	local lo, hi = saleRateBounds()
	if not (lo or hi) then return end
	local root = dataProvider:GetRootNode()
	local _, removed = pruneNode(root, lo, hi, true)
	if removed and dataProvider.Invalidate then dataProvider:Invalidate() end
	if list and list.NoResultsText and dataProvider.IsEmpty then
		list.NoResultsText:SetShown(dataProvider:IsEmpty())
	end
end

local function applyRateFilter(lo, hi, syncBoxes)
	local profID = currentProfessionID()
	local minVal, maxVal = normalizeBound(lo), normalizeBound(hi)
	if ns.db and profID then
		ns.db.listRateByProf = ns.db.listRateByProf or {}
		if minVal or maxVal then
			ns.db.listRateByProf[profID] = { min = minVal, max = maxVal }
		else
			ns.db.listRateByProf[profID] = nil
		end
	end
	if syncBoxes and rateMinBox and rateMaxBox then
		local curLo, curHi = saleRateBounds(profID)
		rateMinBox:SetText(curLo and tostring(curLo) or "")
		rateMaxBox:SetText(curHi and tostring(curHi) or "")
	end
	local dropdown = filterDropdown or (ns.Blizzard.FilterDropdown and ns.Blizzard.FilterDropdown())
	if dropdown and dropdown.ValidateResetState then dropdown:ValidateResetState() end
	if ns.Blizzard.RefreshRecipeList then ns.Blizzard.RefreshRecipeList() end
end

local function showFilterTip(self)
	if not GameTooltip then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText(self.tipTitle or rateSourceLabel())
	if self.tipText then GameTooltip:AddLine(self.tipText, 1, 1, 1, true) end
	GameTooltip:Show()
end

local function makeRateBox(parent, title, tip, onEnter, onLeave, onTab)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(42, 22)
	box:SetAutoFocus(false)
	box:SetNumeric(true)
	box:SetMaxLetters(3)
	box:SetJustifyH("CENTER")
	box:SetFontObject("GameFontHighlight")
	box:SetScript("OnEnterPressed", box.ClearFocus)
	box:SetScript("OnEscapePressed", box.ClearFocus)
	box:SetScript("OnTabPressed", onTab)
	box:SetScript("OnTextChanged", function(_, userInput)
		if not userInput then return end
		applyRateFilter(parseRateBound(rateMinBox:GetText()), parseRateBound(rateMaxBox:GetText()), false)
	end)
	box.tipTitle, box.tipText = title, tip
	box:SetScript("OnEnter", onEnter or showFilterTip)
	box:SetScript("OnLeave", onLeave or GameTooltip_Hide)
	return box
end

local function ensureRangeRow()
	if rangeRow then return rangeRow end
	rangeRow = CreateFrame("Frame", nil, UIParent)
	rangeRow:SetSize(206, 28)
	rangeRow:Hide()

	local minLabel = rangeRow:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	minLabel:SetPoint("LEFT", rangeRow, "LEFT", 8, 0)
	minLabel:SetText("Min")

	rateMinBox = makeRateBox(rangeRow, "Lowest Sale Rate",
		"Lists only recipes whose item's Sale Rate is at least this, in percent (0-100). Leave empty for any. Recipes with no sale rate are hidden while either box has a number.",
		nil, nil, function() if rateMaxBox then rateMaxBox:SetFocus() end end)
	rateMinBox:SetPoint("LEFT", minLabel, "RIGHT", 8, 0)

	local toLabel = rangeRow:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	toLabel:SetPoint("LEFT", rateMinBox, "RIGHT", 6, 0)
	toLabel:SetText("to")

	rateMaxBox = makeRateBox(rangeRow, "Highest Sale Rate",
		"Lists only recipes whose item's Sale Rate is at most this, in percent (0-100). Leave empty for any. Recipes with no sale rate are hidden while either box has a number.",
		nil, nil, function() if rateMinBox then rateMinBox:SetFocus() end end)
	rateMaxBox:SetPoint("LEFT", toLabel, "RIGHT", 10, 0)

	local pctLabel = rangeRow:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	pctLabel:SetPoint("LEFT", rateMaxBox, "RIGHT", 4, 0)
	pctLabel:SetText("%")
	return rangeRow
end

local function hookFilterMenu()
	if menuHooked or not (Menu and Menu.ModifyMenu) then return end
	menuHooked = true
	Menu.ModifyMenu("MENU_PROFESSIONS_FILTER", function(ownerRegion, rootDescription)
		local dropdown = filterDropdown or (ns.Blizzard.FilterDropdown and ns.Blizzard.FilterDropdown())
		if not dropdown or ownerRegion ~= dropdown then return end
		if not (ns.Prices and ns.Prices.HasSaleRate and ns.Prices.HasSaleRate()) then return end
		rootDescription:CreateDivider()
		local sub = rootDescription:CreateButton(rateMenuLabel())
		sub:CreateTitle(rateSourceLabel() .. " (%)")
		if sub.CreateFrame then
			local rowDesc = sub:CreateFrame()
			rowDesc:AddInitializer(function(frame)
				frame:SetSize(206, 28)
				local row = ensureRangeRow()
				row:SetParent(frame)
				row:ClearAllPoints()
				row:SetAllPoints(frame)
				local lo, hi = saleRateBounds()
				rateMinBox:SetText(lo and tostring(lo) or "")
				rateMaxBox:SetText(hi and tostring(hi) or "")
				row:Show()
			end)
			if rowDesc.AddResetter then
				rowDesc:AddResetter(function()
					if rateMinBox then rateMinBox:ClearFocus() end
					if rateMaxBox then rateMaxBox:ClearFocus() end
					if rangeRow then
						rangeRow:Hide()
						rangeRow:SetParent(UIParent)
					end
				end)
			end
		end
		sub:CreateDivider()
		sub:CreateButton("10%+", function() applyRateFilter(10, false, true) end)
		sub:CreateButton("25%+", function() applyRateFilter(25, false, true) end)
		sub:CreateButton("50%+", function() applyRateFilter(50, false, true) end)
		sub:CreateDivider()
		local clearBtn = sub:CreateButton("Clear", function() applyRateFilter(false, false, true) end)
		if clearBtn and clearBtn.SetEnabled then clearBtn:SetEnabled(rateFilterActive()) end
	end)
end

function RecipeProfit.SetSaleRateFilter(minRate, maxRate)
	applyRateFilter(minRate, maxRate, true)
end

function RecipeProfit.SaleRateFilter(profID)
	return saleRateBounds(profID)
end

-- Follows the game's recipe list. Safe to call more than once.
function RecipeProfit.Init()
	if scrollBox or not ns.Blizzard.IsLoaded() then return end
	local event = ScrollBoxListMixin and ScrollBoxListMixin.Event and ScrollBoxListMixin.Event.OnInitializedFrame
	local list = ns.Blizzard.RecipeList()
	if not (event and list and list.ScrollBox and list.ScrollBox.RegisterCallback) then return end
	scrollBox = list.ScrollBox
	createToggle()
	scrollBox:RegisterCallback(event, onRowFilled, RecipeProfit)
	scrollBox:HookScript("OnShow", RecipeProfit.Refresh)
	scrollBox:HookScript("OnHide", updateToggle)
	ns.BestCrafts.Watch(RecipeProfit.Refresh, wanted)
	ns.Blizzard.WatchWindowClosed(function() stale = true end)
	if ns.Blizzard.WatchRecipeFilter then
		filterDropdown = ns.Blizzard.WatchRecipeFilter(filterDataProvider, function()
			if rateFilterActive() then applyRateFilter(false, false, true) end
		end, rateFilterActive)
	end
	hookFilterMenu()
	if rateFilterActive() then
		if filterDropdown and filterDropdown.ValidateResetState then filterDropdown:ValidateResetState() end
		local current = scrollBox.GetDataProvider and scrollBox:GetDataProvider()
		if current then filterDataProvider(current, list) end
	end

	-- What you own changes which materials a craft uses.
	local events = CreateFrame("Frame")
	events:RegisterEvent("BAG_UPDATE_DELAYED")
	events:SetScript("OnEvent", RecipeProfit.Refresh)
	RecipeProfit.Refresh()
end
