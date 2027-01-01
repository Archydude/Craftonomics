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

local MIN_RETURN_BOUND, MAX_RETURN_BOUND = -1000, 100000
local MIN_VSMKT_BOUND, MAX_VSMKT_BOUND = -100, 100000
local DISENCHANT_SPELL = 13262
local ENCHANTING_ID = 333
local BOP_BIND = (Enum and Enum.ItemBind and Enum.ItemBind.OnAcquire) or 1
local VENDOR_ICON = ns.IconMarkup(ns.ICONS.VENDOR, 13)
local AH_ICON = ns.IconMarkup(ns.ICONS.AH, 13)
local DISENCHANT_ICON = ns.IconMarkup(ns.ICONS.DISENCHANT, 13)

local scrollBox       -- the game's recipe list
local toggle          -- top-bar button toggling Profit vs Crafting cost on the recipe list
local filterDropdown  -- Blizzard's Filter dropdown on the recipe list
local rangeRow, rateMinBox, rateMaxBox -- Sale Rate Min/Max (%) input controls injected into the Filter submenu
local retRangeRow, retMinBox, retMaxBox -- Return Min/Max (%) input controls injected into the Filter submenu
local vsMktRangeRow, vsMktMinBox, vsMktMaxBox -- vs Mkt Min/Max (%) input controls injected into the Filter submenu
local menuHooked = false
local texts = {}      -- recipe row (the game's frame) -> our text on it
local narrowed = {}   -- rows whose name we made room next to
local refreshQueued, scanQueued, pendingMissing = false, false, nil
local stale = false   -- the window was closed since the prices were asked for
local refilterOnScan = false
local returnFilterActive, vsMarketFilterActive, vendorFilterActive

local function enabled()
	return ns.db.listProfit
end

local METRIC_INFO = {
	profit = {
		button = "List: Profit",
		label = "Profit",
		tip = "Showing craft profit on each recipe row.",
	},
	profitPerSec = {
		button = "List: Profit/sec",
		label = "Profit per second",
		tip = "Showing craft profit per second of crafting time on each recipe row. Under Craft myself or Cheapest way, includes intermediate crafting time (and Disenchant cast time when Disenchant is recommended).",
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
	if ns.SKILLUPS then return { "profit", "profitPerSec", "cost", "skillup", "rawSkillup" } end
	return { "profit", "profitPerSec", "cost" }
end

local function metric()
	local saved = ns.db.listMetric
	if saved == "profitPerSec" or saved == "cost" then return saved end
	if ns.SKILLUPS and (saved == "skillup" or saved == "rawSkillup") then return saved end
	return "profit"
end

-- Whether the profits/costs can show now: your own profession's recipe list.
local function wanted()
	return enabled() and scrollBox ~= nil and scrollBox:IsVisible() and ns.Blizzard.IsOwnProfession()
end

local function needsScanForFilter()
	return (returnFilterActive and returnFilterActive())
		or (ns.QUALITY_CRAFTING and vsMarketFilterActive and vsMarketFilterActive())
		or (vendorFilterActive and vendorFilterActive())
end

-- Whether BestCrafts scan data is needed now (for row overlays, Return, or Sell to filtering).
local function scanWanted()
	return (enabled() or needsScanForFilter())
		and scrollBox ~= nil and scrollBox:IsVisible() and ns.Blizzard.IsOwnProfession()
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

-- Profit per second of crafting time (including chained intermediate craft
-- time and Disenchant cast time when applicable).
local function profitPerSecText(row)
	local rate = row.profitPerSec
	if not rate and ns.CraftMetrics then
		local entry = row.entry
		local schem = entry and entry.schematic
		local made = schem and (((schem.quantityMin or 1) + (schem.quantityMax or 1)) / 2) or 1
		local disp = row.disposal or (row.output and ns.CraftMetrics.Disposal({
			link = row.output.link, itemID = row.output.itemID, made = made,
			sale = row.sale, saleInfo = row.saleInfo,
		}))
		local isDE = disp and disp.method == "disenchant" or false
		local timeInfo = row.craftTime or ns.CraftMetrics.TotalTime(entry and entry.recipeID, nil, made, true, isDE)
		rate = ns.CraftMetrics.ProfitPerSec(ns.db.countProcs and row.expected or row.profit, row.cost, row.procs, disp, timeInfo)
	end
	if not rate then return end
	local text = ns.CraftMetrics and ns.CraftMetrics.FormatPerSec(rate, ns.QUALITY_CRAFTING)
		or ((rate > 0 and "+" or "") .. formatAmount(rate) .. "/s")
	if (row.unpriced or 0) > 0 then return Color("muted", text .. "?") end
	return Color(ns.AmountColor(rate), text)
end

local function knowsDisenchant()
	if ns.CraftMetrics then return ns.CraftMetrics.KnowsDisenchant() end
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, known = pcall(C_SpellBook.IsSpellKnown, DISENCHANT_SPELL)
		if ok and known then return true end
	end
	if _G.IsPlayerSpell and _G.IsPlayerSpell(DISENCHANT_SPELL) then return true end
	if IsSpellKnown and IsSpellKnown(DISENCHANT_SPELL) then return true end
	if GetProfessions and GetProfessionInfo then
		local p1, p2 = GetProfessions()
		for _, slot in ipairs({ p1, p2 }) do
			if select(7, GetProfessionInfo(slot)) == ENCHANTING_ID then return true end
		end
	end
	return false
end

local function isBindOnPickup(link, itemID)
	if ns.CraftMetrics then return ns.CraftMetrics.IsBindOnPickup(link, itemID) end
	local ref = link or itemID
	if not (ref and C_Item and C_Item.GetItemInfo) then return false end
	return select(14, C_Item.GetItemInfo(ref)) == BOP_BIND
end

local function disposalIcon(row)
	if row and row.disposal and row.disposal.method and ns.CraftMetrics then
		return ns.CraftMetrics.DisposalIcon(row.disposal.method, 13)
	end
	local out = row and row.output
	if not out then return end
	local link = out.link or (out.itemID and ("item:" .. out.itemID))
	local schem = row.entry and row.entry.schematic
	local made = schem and (((schem.quantityMin or 1) + (schem.quantityMax or 1)) / 2) or 1
	if ns.CraftMetrics then
		local disp = ns.CraftMetrics.Disposal({
			link = link, itemID = out.itemID, made = made, sale = row.sale, saleInfo = row.saleInfo,
		})
		return disp and ns.CraftMetrics.DisposalIcon(disp.method, 13) or nil
	end
	local best, bestVal
	local info = row.saleInfo
	if info then
		best = info.soldToVendor and "vendor" or "ah"
		bestVal = row.sale or (info.soldToVendor and info.vendorProceeds or info.ahNet)
	elseif row.sale then
		best, bestVal = "ah", row.sale
	elseif link and ns.Prices and ns.Prices.VendorSell then
		local v = ns.Prices.VendorSell(link, out.itemID)
		if v and v > 0 then best, bestVal = "vendor", v * made end
	end
	if ns.db and ns.db.disenchantFloor == true and link and ns.Prices and ns.Prices.Disenchant
		and (not isBindOnPickup(link, out.itemID) or knowsDisenchant()) then
		local each = ns.Prices.Disenchant(link)
		if each and each > 0 and (each * made) > (bestVal or 0) then return DISENCHANT_ICON end
	end
	if best == "vendor" then return VENDOR_ICON end
	if best == "ah" then return AH_ICON end
end

local function rowText(row)
	local m = metric()
	if m == "profitPerSec" then return profitPerSecText(row) end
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
		if scanWanted() then ns.BestCrafts.Ensure(missing) end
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

local function rowFor(info)
	if not (info and info.recipeID) then return nil end
	local row = ns.BestCrafts and ns.BestCrafts.RowOf and ns.BestCrafts.RowOf(info.recipeID)
	if not row and info.craftonomicsUnlearned and ns.Unlearned and ns.Unlearned.PriceRow then
		row = ns.Unlearned.PriceRow(info.recipeID)
	end
	return row
end

-- Draws one row of the recipe list: its profit at the right, the name cut short
-- before it.
local function drawRow(frame)
	-- Only recipe rows have these; categories and dividers don't.
	if not (type(frame) == "table" and frame.Label and frame.Count and frame.LockedIcon and frame.SkillUps) then return end
	local info = recipeOf(frame)
	if not (info and wanted()) then return clearRow(frame) end
	local row = rowFor(info)
	if not row then
		if not info.craftonomicsUnlearned then scanSoon(info.recipeID) end
		return clearRow(frame)
	end
	local shown = rowText(row)
	if not shown then return clearRow(frame) end
	local icon = disposalIcon(row)
	if icon then shown = shown .. " " .. icon end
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
	if ns.Blizzard.PlaceTitleButton then
		ns.Blizzard.PlaceTitleButton(toggle, "LEFT", TOGGLE_X, TOGGLE_Y)
	elseif ns.Blizzard.RaiseTitleButton then
		ns.Blizzard.RaiseTitleButton(toggle)
	end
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
	hint = hint .. "\n\nRow icons: " .. AH_ICON .. " Auction House  " .. VENDOR_ICON .. " Vendor  " .. DISENCHANT_ICON .. " Disenchant."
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
	if ns.Blizzard.PlaceTitleButton then
		ns.Blizzard.PlaceTitleButton(toggle, "LEFT", TOGGLE_X, TOGGLE_Y)
	else
		toggle:SetPoint("TOPLEFT", ProfessionsFrame, "TOPLEFT", TOGGLE_X, TOGGLE_Y)
		if ns.Blizzard.RaiseTitleButton then
			ns.Blizzard.RaiseTitleButton(toggle)
		elseif ProfessionsFrame.CloseButton and ProfessionsFrame.CloseButton.GetFrameLevel then
			toggle:SetFrameLevel(ProfessionsFrame.CloseButton:GetFrameLevel() + 5)
		end
		if ProfessionsFrame.HookScript then
			ProfessionsFrame:HookScript("OnShow", function()
				if ns.Blizzard.RaiseTitleButton then
					ns.Blizzard.RaiseTitleButton(toggle)
					C_Timer.After(0, function() ns.Blizzard.RaiseTitleButton(toggle) end)
				end
			end)
		end
	end
	if toggle.RegisterForClicks then toggle:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
	toggle:SetScript("OnClick", function(self, button)
		if button == "RightButton" and openToggleMenu(self) then return end
		RecipeProfit.ToggleMetric()
	end)
	toggle:SetScript("OnEnter", showToggleTooltip)
	toggle:SetScript("OnLeave", GameTooltip_Hide)
	updateToggle()
end

function RecipeProfit.Render()
	refreshQueued = false
	updateToggle()
	if not (scrollBox and scrollBox:IsVisible()) then return end
	-- A window opened again asks the price addons again.
	if stale and scanWanted() then
		stale = false
		ns.BestCrafts.Reprice(true)
		if needsScanForFilter() then refilterOnScan = true end
	end
	if scanWanted() and ns.BestCrafts.IsStale and ns.BestCrafts.IsStale() then
		ns.BestCrafts.Ensure()
	end
	if refilterOnScan then
		refilterOnScan = false
		if needsScanForFilter() and ns.Blizzard.RefreshRecipeList then
			ns.Blizzard.RefreshRecipeList()
		end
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
		if type(arg) == "table" and arg.GetElementData and arg.GetObjectType then
			if ns.Unlearned and ns.Unlearned.BindRow then
				ns.Unlearned.BindRow(arg, arg:GetElementData())
			end
			return drawRow(arg)
		end
	end
end

---------------------------------------------------------------------------
-- Native recipe list filters (Sale Rate & Return, in Blizzard's Filter menu)
---------------------------------------------------------------------------

local function normalizeBound(v)
	if type(v) ~= "number" then return false end
	return math.max(0, math.min(100, math.floor(v + 0.5)))
end

local function normalizeReturnBound(v)
	if type(v) ~= "number" then return false end
	return math.max(MIN_RETURN_BOUND, math.min(MAX_RETURN_BOUND, math.floor(v + 0.5)))
end

local function normalizeVsMarketBound(v)
	if type(v) ~= "number" then return false end
	return math.max(MIN_VSMKT_BOUND, math.min(MAX_VSMKT_BOUND, math.floor(v + 0.5)))
end

local function parseRateBound(text)
	if type(text) ~= "string" then return false end
	local trimmed = text:match("^%s*(.-)%s*$")
	if trimmed == "" then return false end
	local num = tonumber(trimmed)
	if not num then return false end
	return normalizeBound(num)
end

local function parseSignedPercent(text, normalizer)
	if type(text) ~= "string" then return false end
	local trimmed = text:match("^%s*(.-)%s*%%?%s*$")
	if not trimmed or trimmed == "" then return false end
	local num = tonumber(trimmed)
	if not num then return false end
	return normalizer(num)
end

local function parseReturnBound(text)
	return parseSignedPercent(text, normalizeReturnBound)
end

local function parseVsMarketBound(text)
	return parseSignedPercent(text, normalizeVsMarketBound)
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

local function savedBounds(dbKey, profID)
	profID = profID or currentProfessionID()
	local map = ns.db and ns.db[dbKey]
	local entry = profID and map and map[profID]
	if not entry then return nil, nil end
	local lo = type(entry.min) == "number" and entry.min or nil
	local hi = type(entry.max) == "number" and entry.max or nil
	return lo, hi
end

local function saleRateBounds(profID)
	if not (ns.Prices and ns.Prices.HasSaleRate and ns.Prices.HasSaleRate()) then return nil, nil end
	return savedBounds("listRateByProf", profID)
end

local function returnBounds(profID)
	return savedBounds("listReturnByProf", profID)
end

local function vsMarketBounds(profID)
	if not (ns.Prices and ns.Prices.HasTrend and ns.Prices.HasTrend()) then return nil, nil end
	return savedBounds("listVsMarketByProf", profID)
end

local function rateFilterActive()
	local lo, hi = saleRateBounds()
	return lo ~= nil or hi ~= nil
end

returnFilterActive = function()
	local lo, hi = returnBounds()
	return lo ~= nil or hi ~= nil
end

vsMarketFilterActive = function()
	local lo, hi = vsMarketBounds()
	return lo ~= nil or hi ~= nil
end

local function normalizeVendorMode(mode)
	return ns.SellFilter and ns.SellFilter.Normalize(mode) or nil
end

local function vendorMode(profID)
	profID = profID or currentProfessionID()
	local map = ns.db and ns.db.listVendorByProf
	return profID and map and normalizeVendorMode(map[profID]) or nil
end

vendorFilterActive = function()
	return vendorMode() ~= nil
end

local function anyFilterActive()
	return rateFilterActive() or returnFilterActive() or vsMarketFilterActive() or vendorFilterActive()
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

local function returnMenuLabel()
	local lo, hi = returnBounds()
	if lo and hi then
		if lo < 0 or hi < 0 then return format("Return (%d%% to %d%%)", lo, hi) end
		return format("Return (%d%%-%d%%)", lo, hi)
	end
	if lo then return format("Return (%d%%+)", lo) end
	if hi then return format("Return (<=%d%%)", hi) end
	return "Return"
end

local function signedPercent(v)
	return v > 0 and format("+%d%%", v) or format("%d%%", v)
end

local function vsMarketMenuLabel()
	local lo, hi = vsMarketBounds()
	if lo and hi then return format("vs Mkt (%s to %s)", signedPercent(lo), signedPercent(hi)) end
	if lo then return format("vs Mkt (%s+)", signedPercent(lo)) end
	if hi then return format("vs Mkt (<=%s)", signedPercent(hi)) end
	return "vs Mkt"
end

local function vendorMenuLabel()
	return ns.SellFilter and ns.SellFilter.Label(vendorMode()) or "Sell to"
end

local function recipeSaleRate(recipeID, info)
	if not (recipeID and ns.Prices and ns.Prices.SaleRate) then return nil end
	local itemID, link
	local row = rowFor(info or { recipeID = recipeID })
	if row and ((row.disposal and (row.disposal.method == "vendor" or row.disposal.method == "disenchant"))
		or (row.saleInfo and (row.saleInfo.soldToVendor or row.saleInfo.soldToDisenchant))) then
		return 1
	end
	if row and row.output then
		itemID, link = row.output.itemID, row.output.link
	end
	if not itemID and not (info and info.craftonomicsUnlearned) and C_TradeSkillUI and C_TradeSkillUI.GetRecipeOutputItemData then
		local ok, out = pcall(C_TradeSkillUI.GetRecipeOutputItemData, recipeID)
		if ok and out then itemID, link = out.itemID, out.hyperlink end
	end
	if not itemID and not (info and info.craftonomicsUnlearned) and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then
		local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
		if ok and schem then itemID = schem.outputItemID end
	end
	if not itemID and ns.ENCHANT_SCROLLS then itemID = ns.ENCHANT_SCROLLS[recipeID] end
	if not itemID then return nil end
	return ns.Prices.SaleRate(link or ("item:" .. itemID), itemID)
end

local function resolvedRecipeInfo(recipeInfo)
	local highest = Professions and Professions.GetHighestLearnedRecipe and Professions.GetHighestLearnedRecipe(recipeInfo)
	return highest or recipeInfo
end

local function passesRateFilter(info, lo, hi)
	local rate = info and recipeSaleRate(info.recipeID, info)
	if not rate then return false end
	local percent = math.floor(rate * 100 + 0.5)
	if lo and percent < lo then return false end
	if hi and percent > hi then return false end
	return true
end

local function recipeReturnPercent(recipeID, info)
	local row = rowFor(info or { recipeID = recipeID })
	if not row then return nil, true end
	local profit = (ns.db and ns.db.countProcs) and row.expected or row.profit
	local cost = row.cost
	local share = (ns.Format and ns.Format.ReturnShare) and ns.Format.ReturnShare(profit, cost)
		or ((profit and cost and cost > 0) and (profit / cost) or nil)
	if not share then return nil, false end
	local mag = math.floor(math.abs(share) * 100 + 0.5)
	return (share < 0 and -mag or mag), false
end

local function passesReturnFilter(info, lo, hi)
	local pct, missing = recipeReturnPercent(info and info.recipeID, info)
	if missing and info and info.learned ~= false then scanSoon(info.recipeID) end
	if not pct then return false end
	if lo and pct < lo then return false end
	if hi and pct > hi then return false end
	return true
end

local function recipeVsMarketPercent(recipeID, info)
	if not (recipeID and ns.Prices and ns.Prices.LowestVsMarket) then return nil, false end
	local row = rowFor(info or { recipeID = recipeID })
	if row and row.vsMarket ~= nil then return row.vsMarket, false end
	local itemID, link
	if row and row.output then
		itemID, link = row.output.itemID, row.output.link
	end
	if not itemID and not (info and info.craftonomicsUnlearned) and C_TradeSkillUI and C_TradeSkillUI.GetRecipeOutputItemData then
		local ok, out = pcall(C_TradeSkillUI.GetRecipeOutputItemData, recipeID)
		if ok and out then itemID, link = out.itemID, out.hyperlink end
	end
	if not itemID and not (info and info.craftonomicsUnlearned) and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then
		local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
		if ok and schem then itemID = schem.outputItemID end
	end
	if not itemID and ns.ENCHANT_SCROLLS then itemID = ns.ENCHANT_SCROLLS[recipeID] end
	local missing = (row == nil) and ns.QUALITY_CRAFTING == true
	if not itemID then return nil, missing end
	return ns.Prices.LowestVsMarket(link or ("item:" .. itemID), itemID), missing
end

local function passesVsMarketFilter(info, lo, hi)
	local pct, missing = recipeVsMarketPercent(info and info.recipeID, info)
	if missing and info and info.learned ~= false then scanSoon(info.recipeID) end
	if pct == nil then return false end
	if lo and pct < lo then return false end
	if hi and pct > hi then return false end
	return true
end

local function rowSellMethod(row)
	if not row then return nil end
	local deOn = ns.db and ns.db.disenchantFloor == true
	if row.disposal and row.disposal.method then
		if row.disposal.method ~= "disenchant" or deOn then return row.disposal.method end
	end
	local saleInfo = row.saleInfo
	if saleInfo and saleInfo.soldToDisenchant and deOn then return "disenchant" end
	if deOn then
		local out = row.output
		local link = out and (out.link or (out.itemID and ("item:" .. out.itemID)))
		local each = link and ns.Prices and ns.Prices.Disenchant and ns.Prices.Disenchant(link)
		if each and each > 0 then
			local schem = row.entry and row.entry.schematic
			local made = schem and (((schem.quantityMin or 1) + (schem.quantityMax or 1)) / 2) or 1
			local selling = row.sale
			if selling == nil then
				local vendorUnit = ns.Prices.VendorSell and ns.Prices.VendorSell(link, out and out.itemID)
				selling = vendorUnit and (vendorUnit * made) or 0
			end
			if (each * made) > selling then return "disenchant" end
		end
	end
	if not saleInfo then return nil end
	if saleInfo.soldToVendor then return "vendor" end
	return "ah"
end

local function passesVendorFilter(info, sellFilter)
	local row = rowFor(info)
	if not row then
		if info and info.learned ~= false then scanSoon(info.recipeID) end
		return false
	end
	if not ns.SellFilter then return true end
	return ns.SellFilter.Matches(sellFilter, rowSellMethod(row))
end

local function passesFilters(recipeInfo, rateLo, rateHi, retLo, retHi, vsLo, vsHi, sellTo)
	local info = resolvedRecipeInfo(recipeInfo)
	if (rateLo or rateHi) and not passesRateFilter(info, rateLo, rateHi) then return false end
	if (retLo or retHi) and not passesReturnFilter(info, retLo, retHi) then return false end
	if (vsLo or vsHi) and not passesVsMarketFilter(info, vsLo, vsHi) then return false end
	if sellTo and not passesVendorFilter(info, sellTo) then return false end
	return true
end

local function pruneNode(node, rateLo, rateHi, retLo, retHi, vsLo, vsHi, sellTo, isRoot)
	local children = node.GetNodes and node:GetNodes()
	if not children then return false, false end
	local hasDirectRecipe, hasSubcategory, hasUnlearnedCategory, removed = false, false, false, false
	for i = #children, 1, -1 do
		local child = children[i]
		local data = child.GetData and child:GetData()
		if data and data.recipeInfo then
			if not passesFilters(data.recipeInfo, rateLo, rateHi, retLo, retHi, vsLo, vsHi, sellTo) then
				node:Remove(child, true)
				removed = true
			else
				hasDirectRecipe = true
			end
		elseif data and data.categoryInfo then
			local kept, childRemoved = pruneNode(child, rateLo, rateHi, retLo, retHi, vsLo, vsHi, sellTo, false)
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

local function filterDataProvider(dataProvider, list, retainScrollPosition)
	local dropdown = filterDropdown or (ns.Blizzard.FilterDropdown and ns.Blizzard.FilterDropdown())
	if dropdown and dropdown.ValidateResetState then dropdown:ValidateResetState() end
	if not (dataProvider and dataProvider.GetRootNode) then return end
	local injected = ns.Unlearned and ns.Unlearned.Inject and ns.Unlearned.Inject(dataProvider, list) or false
	local rateLo, rateHi = saleRateBounds()
	local retLo, retHi = returnBounds()
	local vsLo, vsHi = vsMarketBounds()
	local sellTo = vendorMode()
	if not (rateLo or rateHi or retLo or retHi or vsLo or vsHi or sellTo) then
		if injected then
			if dataProvider.Invalidate then dataProvider:Invalidate() end
			if list and list.NoResultsText and dataProvider.IsEmpty then
				list.NoResultsText:SetShown(dataProvider:IsEmpty())
			end
			if ns.Unlearned and ns.Unlearned.RestoreScroll then
				ns.Unlearned.RestoreScroll(list, retainScrollPosition)
			end
		end
		return
	end
	local root = dataProvider:GetRootNode()
	local _, removed = pruneNode(root, rateLo, rateHi, retLo, retHi, vsLo, vsHi, sellTo, true)
	if (injected or removed) and dataProvider.Invalidate then dataProvider:Invalidate() end
	if list and list.NoResultsText and dataProvider.IsEmpty then
		list.NoResultsText:SetShown(dataProvider:IsEmpty())
	end
	if injected and ns.Unlearned and ns.Unlearned.RestoreScroll then
		ns.Unlearned.RestoreScroll(list, retainScrollPosition)
	end
end

local function saveProfBounds(dbKey, profID, lo, hi)
	if not (ns.db and profID) then return end
	ns.db[dbKey] = ns.db[dbKey] or {}
	if lo or hi then
		ns.db[dbKey][profID] = { min = lo, max = hi }
	else
		ns.db[dbKey][profID] = nil
	end
end

local function syncFilterBoxes(minBox, maxBox, lo, hi)
	if not (minBox and maxBox) then return end
	minBox:SetText(lo ~= nil and tostring(lo) or "")
	maxBox:SetText(hi ~= nil and tostring(hi) or "")
end

local function refreshFilterState()
	local dropdown = filterDropdown or (ns.Blizzard.FilterDropdown and ns.Blizzard.FilterDropdown())
	if dropdown and dropdown.ValidateResetState then dropdown:ValidateResetState() end
	if ns.Blizzard.RefreshRecipeList then ns.Blizzard.RefreshRecipeList() end
end

local function applyRateFilter(lo, hi, syncBoxes)
	local profID = currentProfessionID()
	saveProfBounds("listRateByProf", profID, normalizeBound(lo), normalizeBound(hi))
	if syncBoxes then syncFilterBoxes(rateMinBox, rateMaxBox, saleRateBounds(profID)) end
	refreshFilterState()
end

local function applyReturnFilter(lo, hi, syncBoxes)
	local profID = currentProfessionID()
	saveProfBounds("listReturnByProf", profID, normalizeReturnBound(lo), normalizeReturnBound(hi))
	if syncBoxes then syncFilterBoxes(retMinBox, retMaxBox, returnBounds(profID)) end
	refreshFilterState()
end

local function applyVsMarketFilter(lo, hi, syncBoxes)
	local profID = currentProfessionID()
	saveProfBounds("listVsMarketByProf", profID, normalizeVsMarketBound(lo), normalizeVsMarketBound(hi))
	if syncBoxes then syncFilterBoxes(vsMktMinBox, vsMktMaxBox, vsMarketBounds(profID)) end
	refreshFilterState()
end

local function saveProfVendor(profID, mode)
	if not (ns.db and profID) then return end
	ns.db.listVendorByProf = ns.db.listVendorByProf or {}
	ns.db.listVendorByProf[profID] = normalizeVendorMode(mode)
end

local function applyVendorFilter(mode)
	saveProfVendor(currentProfessionID(), mode)
	refreshFilterState()
end

local function clearAllFilters()
	local profID = currentProfessionID()
	local changed = false
	if rateFilterActive() then
		saveProfBounds("listRateByProf", profID, false, false)
		syncFilterBoxes(rateMinBox, rateMaxBox, nil, nil)
		changed = true
	end
	if returnFilterActive() then
		saveProfBounds("listReturnByProf", profID, false, false)
		syncFilterBoxes(retMinBox, retMaxBox, nil, nil)
		changed = true
	end
	if vsMarketFilterActive() then
		saveProfBounds("listVsMarketByProf", profID, false, false)
		syncFilterBoxes(vsMktMinBox, vsMktMaxBox, nil, nil)
		changed = true
	end
	if vendorFilterActive() then
		saveProfVendor(profID, nil)
		changed = true
	end
	if changed then refreshFilterState() end
end

local function showFilterTip(self)
	if not GameTooltip then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText(self.tipTitle or rateSourceLabel())
	if self.tipText then GameTooltip:AddLine(self.tipText, 1, 1, 1, true) end
	GameTooltip:Show()
end

local function makeFilterBox(parent, width, maxLetters, numeric, title, tip, onChange, onTab)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(width, 22)
	box:SetAutoFocus(false)
	if numeric then box:SetNumeric(true) end
	box:SetMaxLetters(maxLetters)
	box:SetJustifyH("CENTER")
	box:SetFontObject("GameFontHighlight")
	box:SetScript("OnEnterPressed", box.ClearFocus)
	box:SetScript("OnEscapePressed", box.ClearFocus)
	box:SetScript("OnTabPressed", onTab)
	box:SetScript("OnTextChanged", function(_, userInput)
		if not userInput then return end
		onChange()
	end)
	box.tipTitle, box.tipText = title, tip
	box:SetScript("OnEnter", showFilterTip)
	box:SetScript("OnLeave", GameTooltip_Hide)
	return box
end

local function buildRangeRow(width, boxWidth, maxLetters, numeric, minTitle, minTip, maxTitle, maxTip, onChange)
	local row = CreateFrame("Frame", nil, UIParent)
	row:SetSize(width, 28)
	row:Hide()

	local minLabel = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	minLabel:SetPoint("LEFT", row, "LEFT", 8, 0)
	minLabel:SetText("Min")

	local minBox, maxBox
	minBox = makeFilterBox(row, boxWidth, maxLetters, numeric, minTitle, minTip, onChange,
		function() if maxBox then maxBox:SetFocus() end end)
	minBox:SetPoint("LEFT", minLabel, "RIGHT", 8, 0)

	local toLabel = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	toLabel:SetPoint("LEFT", minBox, "RIGHT", 6, 0)
	toLabel:SetText("to")

	maxBox = makeFilterBox(row, boxWidth, maxLetters, numeric, maxTitle, maxTip, onChange,
		function() if minBox then minBox:SetFocus() end end)
	maxBox:SetPoint("LEFT", toLabel, "RIGHT", 10, 0)

	local pctLabel = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	pctLabel:SetPoint("LEFT", maxBox, "RIGHT", 4, 0)
	pctLabel:SetText("%")
	return row, minBox, maxBox
end

local function ensureRangeRow()
	if rangeRow then return rangeRow end
	rangeRow, rateMinBox, rateMaxBox = buildRangeRow(206, 42, 3, true,
		"Lowest Sale Rate",
		"Lists only recipes whose item's Sale Rate is at least this, in percent (0-100). Leave empty for any. Recipes with no sale rate are hidden while either box has a number.",
		"Highest Sale Rate",
		"Lists only recipes whose item's Sale Rate is at most this, in percent (0-100). Leave empty for any. Recipes with no sale rate are hidden while either box has a number.",
		function() applyRateFilter(parseRateBound(rateMinBox:GetText()), parseRateBound(rateMaxBox:GetText()), false) end)
	return rangeRow
end

local function ensureReturnRangeRow()
	if retRangeRow then return retRangeRow end
	retRangeRow, retMinBox, retMaxBox = buildRangeRow(222, 50, 6, false,
		"Lowest Return (%)",
		"Lists only recipes whose craft return (profit divided by material cost) is at least this percent (for example -50 or 25). Leave empty for any. Unpriced recipes are hidden while either box has a number.",
		"Highest Return (%)",
		"Lists only recipes whose craft return (profit divided by material cost) is at most this percent (for example 100 or 500). Leave empty for any. Unpriced recipes are hidden while either box has a number.",
		function() applyReturnFilter(parseReturnBound(retMinBox:GetText()), parseReturnBound(retMaxBox:GetText()), false) end)
	return retRangeRow
end

local function ensureVsMarketRangeRow()
	if vsMktRangeRow then return vsMktRangeRow end
	vsMktRangeRow, vsMktMinBox, vsMktMaxBox = buildRangeRow(222, 50, 6, false,
		"Lowest vs Mkt (%)",
		"Lists only recipes whose current lowest auction vs 14-day Market Value is at least this percent (for example -20 or +25 to find currently spiked/high prices). Leave empty for any. Recipes with no vs Mkt value are hidden while either box has a number.",
		"Highest vs Mkt (%)",
		"Lists only recipes whose current lowest auction vs 14-day Market Value is at most this percent (for example -15 to find underpriced items, or +10 to avoid spikes). Leave empty for any. Recipes with no vs Mkt value are hidden while either box has a number.",
		function() applyVsMarketFilter(parseVsMarketBound(vsMktMinBox:GetText()), parseVsMarketBound(vsMktMaxBox:GetText()), false) end)
	return vsMktRangeRow
end

local function attachRangeRow(sub, width, ensureRow, getBoxes, getBounds)
	if not sub.CreateFrame then return end
	local rowDesc = sub:CreateFrame()
	rowDesc:AddInitializer(function(frame)
		frame:SetSize(width, 28)
		local row = ensureRow()
		row:SetParent(frame)
		row:ClearAllPoints()
		row:SetAllPoints(frame)
		local minBox, maxBox = getBoxes()
		syncFilterBoxes(minBox, maxBox, getBounds())
		row:Show()
	end)
	if rowDesc.AddResetter then
		rowDesc:AddResetter(function()
			local minBox, maxBox = getBoxes()
			if minBox then minBox:ClearFocus() end
			if maxBox then maxBox:ClearFocus() end
			local row = ensureRow()
			row:Hide()
			row:SetParent(UIParent)
		end)
	end
end

local function hookFilterMenu()
	if menuHooked or not (Menu and Menu.ModifyMenu) then return end
	menuHooked = true
	Menu.ModifyMenu("MENU_PROFESSIONS_FILTER", function(ownerRegion, rootDescription)
		local dropdown = filterDropdown or (ns.Blizzard.FilterDropdown and ns.Blizzard.FilterDropdown())
		if not dropdown or ownerRegion ~= dropdown then return end
		rootDescription:CreateDivider()
		if ns.Unlearned and ns.Unlearned.IsEnabled and ns.Unlearned.IsEnabled() and rootDescription.CreateCheckbox then
			local chk = rootDescription:CreateCheckbox("Unlearned", function()
				return ns.Unlearned.IsShown()
			end, function()
				ns.Unlearned.SetShown(not ns.Unlearned.IsShown())
			end)
			if chk and chk.SetTooltip then
				chk:SetTooltip(function(tooltip)
					GameTooltip_SetTitle(tooltip, "Unlearned")
					GameTooltip_AddNormalLine(tooltip, "Show unlearned recipes with where to get them, required skill, and live Craftonomics profit details.")
				end)
			end
		end
		if ns.Prices and ns.Prices.HasSaleRate and ns.Prices.HasSaleRate() then
			local sub = rootDescription:CreateButton(rateMenuLabel())
			sub:CreateTitle(rateSourceLabel() .. " (%)")
			attachRangeRow(sub, 206, ensureRangeRow, function() return rateMinBox, rateMaxBox end, saleRateBounds)
			sub:CreateDivider()
			sub:CreateButton("10%+", function() applyRateFilter(10, false, true) end)
			sub:CreateButton("25%+", function() applyRateFilter(25, false, true) end)
			sub:CreateButton("50%+", function() applyRateFilter(50, false, true) end)
			sub:CreateDivider()
			local clearBtn = sub:CreateButton("Clear", function() applyRateFilter(false, false, true) end)
			if clearBtn and clearBtn.SetEnabled then clearBtn:SetEnabled(rateFilterActive()) end
		end
		local retSub = rootDescription:CreateButton(returnMenuLabel())
		retSub:CreateTitle("Return (%)")
		attachRangeRow(retSub, 222, ensureReturnRangeRow, function() return retMinBox, retMaxBox end, returnBounds)
		retSub:CreateDivider()
		retSub:CreateButton("0%+ (Profitable)", function() applyReturnFilter(0, false, true) end)
		retSub:CreateButton("25%+", function() applyReturnFilter(25, false, true) end)
		retSub:CreateButton("50%+", function() applyReturnFilter(50, false, true) end)
		retSub:CreateButton("100%+", function() applyReturnFilter(100, false, true) end)
		retSub:CreateDivider()
		local clearRetBtn = retSub:CreateButton("Clear", function() applyReturnFilter(false, false, true) end)
		if clearRetBtn and clearRetBtn.SetEnabled then clearRetBtn:SetEnabled(returnFilterActive()) end
		if ns.Prices and ns.Prices.HasTrend and ns.Prices.HasTrend() then
			local vsSub = rootDescription:CreateButton(vsMarketMenuLabel())
			vsSub:CreateTitle("vs Mkt (%)")
			attachRangeRow(vsSub, 222, ensureVsMarketRangeRow, function() return vsMktMinBox, vsMktMaxBox end, vsMarketBounds)
			vsSub:CreateDivider()
			vsSub:CreateButton("+25%+ (Above market)", function() applyVsMarketFilter(25, false, true) end)
			vsSub:CreateButton("+10%+ (High)", function() applyVsMarketFilter(10, false, true) end)
			vsSub:CreateButton("-10% to +10% (Normal)", function() applyVsMarketFilter(-10, 10, true) end)
			vsSub:CreateButton("<=-10% (Below market)", function() applyVsMarketFilter(false, -10, true) end)
			vsSub:CreateButton("<=-25% (Cheap)", function() applyVsMarketFilter(false, -25, true) end)
			vsSub:CreateDivider()
			local clearVsBtn = vsSub:CreateButton("Clear", function() applyVsMarketFilter(false, false, true) end)
			if clearVsBtn and clearVsBtn.SetEnabled then clearVsBtn:SetEnabled(vsMarketFilterActive()) end
		end
		local sellSub = rootDescription:CreateButton(vendorMenuLabel())
		sellSub:CreateTitle("Recommended sale")
		local vendorTip = "Show recipes where selling to a vendor beats selling on the auction house after fees."
		if ns.db and ns.db.vendorFloor == false then
			vendorTip = vendorTip .. "\n\nNote: Vendor sell floor is currently off in Craftonomics settings, so no recipes are recommended for vendoring."
		end
		local sellTips = {
			ah = "Show recipes where selling on the auction house after fees pays the most.",
			vendor = vendorTip,
			disenchant = "Show recipes where disenchanting the crafted item pays more on average than selling it on the auction house or to a vendor.",
		}
		for _, m in ipairs(ns.SellFilter.Available()) do
			local key, label, tip = m.key, m.label, sellTips[m.key]
			local opt
			if sellSub.CreateCheckbox then
				opt = sellSub:CreateCheckbox(label, function()
					return ns.SellFilter.IsChecked(vendorMode(), key)
				end, function()
					applyVendorFilter(ns.SellFilter.Toggle(vendorMode(), key))
				end)
			else
				opt = sellSub:CreateButton(label, function()
					applyVendorFilter(ns.SellFilter.Toggle(vendorMode(), key))
				end)
			end
			if opt and tip and opt.SetTooltip then
				opt:SetTooltip(function(tooltip)
					GameTooltip_SetTitle(tooltip, label)
					GameTooltip_AddNormalLine(tooltip, tip)
				end)
			end
		end
		sellSub:CreateDivider()
		local showAllSell = sellSub:CreateButton("Show all", function()
			applyVendorFilter(nil)
			return MenuResponse and MenuResponse.Refresh
		end)
		if showAllSell and showAllSell.SetEnabled then showAllSell:SetEnabled(vendorFilterActive()) end
		if rootDescription.CreateCheckbox then
			local deChk = rootDescription:CreateCheckbox("Use disenchant value", function()
				return ns.db and ns.db.disenchantFloor == true
			end, function()
				local nextVal = not (ns.db and ns.db.disenchantFloor == true)
				if ns.Options and ns.Options.Set then
					ns.Options.Set("disenchantFloor", nextVal)
				elseif ns.db then
					ns.db.disenchantFloor = nextVal
					RecipeProfit.RefreshFilter()
					RecipeProfit.Refresh()
				end
				return MenuResponse and MenuResponse.Close
			end)
			if deChk and deChk.SetTooltip then
				deChk:SetTooltip(function(tooltip)
					GameTooltip_SetTitle(tooltip, "Use disenchant value as sale price")
					GameTooltip_AddNormalLine(tooltip, "Use the average disenchant value (from TSM or Auctionator) as the sale price when disenchanting beats the auction house (after fees) and vendor price, and recommend Disenchant.")
				end)
			end
		end
	end)
end

function RecipeProfit.SetSaleRateFilter(minRate, maxRate)
	applyRateFilter(minRate, maxRate, true)
end

function RecipeProfit.SaleRateFilter(profID)
	return saleRateBounds(profID)
end

function RecipeProfit.SetReturnFilter(minRet, maxRet)
	applyReturnFilter(minRet, maxRet, true)
end

function RecipeProfit.ReturnFilter(profID)
	return returnBounds(profID)
end

function RecipeProfit.SetVsMarketFilter(minPct, maxPct)
	applyVsMarketFilter(minPct, maxPct, true)
end

function RecipeProfit.VsMarketFilter(profID)
	return vsMarketBounds(profID)
end

function RecipeProfit.SetVendorFilter(mode)
	applyVendorFilter(mode)
end

function RecipeProfit.VendorFilter(profID)
	return vendorMode(profID)
end

function RecipeProfit.RefreshFilter()
	if ns.db and ns.db.listVendorByProf then
		for profID, raw in pairs(ns.db.listVendorByProf) do
			ns.db.listVendorByProf[profID] = normalizeVendorMode(raw)
		end
	end
	refreshFilterState()
end

local function onBestCraftsChanged()
	if needsScanForFilter() and scrollBox and scrollBox:IsVisible() and ns.Blizzard.IsOwnProfession() then
		refilterOnScan = true
	end
	RecipeProfit.Refresh()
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
	ns.BestCrafts.Watch(onBestCraftsChanged, scanWanted)
	ns.Blizzard.WatchWindowClosed(function() stale = true end)
	if ns.Blizzard.WatchRecipeFilter then
		filterDropdown = ns.Blizzard.WatchRecipeFilter(filterDataProvider, clearAllFilters, anyFilterActive)
	end
	hookFilterMenu()
	if anyFilterActive() then
		if filterDropdown and filterDropdown.ValidateResetState then filterDropdown:ValidateResetState() end
		local current = scrollBox.GetDataProvider and scrollBox:GetDataProvider()
		if current then filterDataProvider(current, list) end
	end

	-- What you own changes which materials a craft uses; spells change whether Disenchant shows.
	local events = CreateFrame("Frame")
	events:RegisterEvent("BAG_UPDATE_DELAYED")
	events:RegisterEvent("SPELLS_CHANGED")
	events:SetScript("OnEvent", RecipeProfit.Refresh)
	RecipeProfit.Refresh()
end
