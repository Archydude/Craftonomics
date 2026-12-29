-- Craftonomics: WoW Forever unlearned recipes in the profession window.
-- Forever's server omits unlearned recipes from C_TradeSkillUI even when
-- C_TradeSkillUI.SetShowUnlearned(true) is called, and Blizzard's Forever UI
-- removed the Unlearned checkbox from MENU_PROFESSIONS_FILTER. When enabled,
-- Craftonomics injects unlearned recipes from Data\ForeverRecipes.lua into
-- Blizzard's recipe tree, renders a native-styled detail pane when one is
-- clicked (where to get, required skill/level, reputation, reagents, and
-- optional AllTheThings source lines), and feeds Model.Craft so the panel
-- and recipe list show full profit/cost/skill-up math.
local _, ns = ...

local Unlearned = {}
ns.Unlearned = Unlearned

if ns.QUALITY_CRAFTING then
	function Unlearned.IsEnabled() return false end
	function Unlearned.IsShown() return false end
	function Unlearned.SetShown() end
	function Unlearned.IsSelected() return false end
	function Unlearned.SelectedID() return nil end
	function Unlearned.Select() end
	function Unlearned.ClearSelection() end
	function Unlearned.CraftContext() return nil end
	function Unlearned.Inject() return false end
	function Unlearned.RestoreScroll() end
	function Unlearned.BindRow() end
	function Unlearned.PriceRow() return nil end
	function Unlearned.Init() end
	return
end

local format = string.format

local STANDING_NAMES = {
	[1] = "Hated",
	[2] = "Hostile",
	[3] = "Unfriendly",
	[4] = "Neutral",
	[5] = "Friendly",
	[6] = "Honored",
	[7] = "Revered",
	[8] = "Exalted",
}
-- ItemSparse.MinReputation uses Classic reputation tier 4=Friendly .. 7=Exalted
-- (+1 vs Blizzard's 1..8 standing IDs used by _G["FACTION_STANDING_LABEL*"]).
local MIN_REP_STANDING = {
	[4] = "Friendly",
	[5] = "Honored",
	[6] = "Revered",
	[7] = "Exalted",
}

local PRICE_TTL = 5

local catalogs = {}     -- profID -> { entry, ... }
local bySpell = {}      -- recipeID -> entry
local priceCache = {}   -- recipeID -> { row = row, at = GetTime() }
local attCache = {}     -- recipeID -> { sources = {...}, reqSkill = number or nil }

local selectedID
local selectedEntry
local selectedProfID
local pendingRestore
local pendingProfID
local savedScrollOffset = 0
local savedScrollProf
local savedScrollQuery
local restoringScroll = false
local pendingScroll
local detailFrame
local detailWidgets
local initialized = false

local function Color(key, text)
	return ns.Color(key, text)
end

local function isSpellKnown(recipeID)
	if C_Spell and C_Spell.IsSpellKnown and C_Spell.IsSpellKnown(recipeID) then return true end
	if _G.IsPlayerSpell and _G.IsPlayerSpell(recipeID) then return true end
	return false
end

local function spellNameOf(recipeID, itemID)
	local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(recipeID)
	if name and name ~= "" then return name end
	if itemID and itemID > 0 and C_Item and C_Item.GetItemInfo then
		name = C_Item.GetItemInfo(itemID)
		if name and name ~= "" then return name end
	end
	return "Recipe #" .. tostring(recipeID)
end

local function spellIconOf(recipeID, itemID)
	local icon
	if itemID and itemID > 0 and C_Item and C_Item.GetItemIconByID then
		icon = C_Item.GetItemIconByID(itemID)
	end
	if not icon and C_Spell and C_Spell.GetSpellTexture then
		icon = C_Spell.GetSpellTexture(recipeID)
	end
	return ns.RecipeIcon(icon)
end

local function parseMeta(recipeID)
	local raw = ns.RECIPE_META and ns.RECIPE_META[recipeID]
	if not raw then return 0, 0, 0, 0, 0, 0 end
	local catID, itemID, reqSkill, factionID, minRep, flags =
		raw:match("^(%d+):(%d+):(%d+):(%d+):(%d+):(%d+)$")
	return tonumber(catID) or 0, tonumber(itemID) or 0, tonumber(reqSkill) or 0,
		tonumber(factionID) or 0, tonumber(minRep) or 0, tonumber(flags) or 0
end

local function unpackList(list, entries, profID, bopDefault)
	for _, text in ipairs(list or {}) do
		local rID, iID, made, req, packed = text:match("^(%d+):(%d+):([%d.]+):(%d+):(.+)$")
		if rID then
			local recipeID = tonumber(rID)
			local itemID = tonumber(iID) or 0
			local mats = {}
			for mat, qty in packed:gmatch("(%d+)%.(%d+)") do
				mats[#mats + 1] = { itemID = tonumber(mat), qty = tonumber(qty) }
			end
			local catID, recipeItemID, metaSkill, factionID, minRep, flags = parseMeta(recipeID)
			local reqSkill = metaSkill > 0 and metaSkill or (tonumber(req) or 0)
			local catInfo = catID > 0 and ns.RECIPE_CATEGORIES and ns.RECIPE_CATEGORIES[catID]
			local colors = ns.SKILLUPS and ns.SKILLUPS[recipeID]
			local yellow, grey = colors and colors[1], colors and colors[2]
			if yellow == 0 then yellow = nil end
			if grey == 0 then grey = nil end
			local entry = {
				recipeID = recipeID,
				itemID = itemID,
				made = tonumber(made) or 1,
				professionID = profID,
				materials = mats,
				catID = catID,
				catName = catInfo and catInfo[1] or "Other",
				catOrder = catInfo and catInfo[2] or 9999,
				recipeItemID = recipeItemID,
				reqSkill = reqSkill,
				factionID = factionID,
				minRep = minRep,
				bopScroll = (flags % 2) >= 1,
				baseline = (math.floor(flags / 2) % 2) >= 1,
				bopOutput = bopDefault or (math.floor(flags / 4) % 2) >= 1,
				yellow = yellow,
				grey = grey,
			}
			entries[#entries + 1] = entry
			bySpell[recipeID] = entry
		end
	end
end

local function catalogFor(profID)
	if not profID then return {} end
	if not catalogs[profID] then
		local entries = {}
		unpackList(ns.ALL_RECIPES and ns.ALL_RECIPES[profID], entries, profID, false)
		unpackList(ns.BOP_RECIPES and ns.BOP_RECIPES[profID], entries, profID, true)
		catalogs[profID] = entries
	end
	return catalogs[profID]
end

local function entryName(entry)
	if not entry.name or entry.name:match("^Recipe #") then
		entry.name = spellNameOf(entry.recipeID, entry.itemID)
	end
	return entry.name
end

local function entryIcon(entry)
	if not entry.icon or entry.icon == ns.SCROLL_ICON then
		entry.icon = spellIconOf(entry.recipeID, entry.itemID)
	end
	return entry.icon
end

-- Returns sets of learned recipe IDs and lowercase names in the open profession.
local function learnedSet()
	local ids, names = {}, {}
	local list = C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetAllRecipeIDs()
	for _, recipeID in ipairs(list or {}) do
		local info = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(recipeID)
		if info and info.learned then
			ids[recipeID] = true
			if info.name and info.name ~= "" then
				names[info.name:lower()] = true
			end
		end
	end
	return ids, names
end

-- Strips WoW color/texture escape sequences for readable source lines.
local function cleanText(text)
	if type(text) ~= "string" then return "" end
	text = text:gsub("|T.-|t", "")
	text = text:gsub("|A.-|a", "")
	text = text:gsub("|c%x%x%x%x%x%x%x%x", "")
	text = text:gsub("|r", "")
	text = text:gsub("|H.-|h(.-)|h", "%1")
	text = text:gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
	return text
end

local SKIP_SEGMENT = {
	["all the things"] = true,
	["professions"] = true,
	["recipes"] = true,
}

-- Optional AllTheThings source lookup (pcall-guarded, cached per recipeID).
local function attInfoOf(entry)
	local cached = attCache[entry.recipeID]
	if cached then return cached end
	local result = { sources = {}, reqSkill = nil }
	local att = _G.AllTheThings
	if att and type(att.SearchForField) == "function" then
		local seen = {}
		local profLower = ns.RECIPE_PROFESSIONS and ns.RECIPE_PROFESSIONS[entry.professionID]
		profLower = profLower and profLower:lower()
		local selfName = entryName(entry):lower()
		local function scanField(field, id)
			if not (id and id > 0) then return end
			local ok, groups = pcall(att.SearchForField, field, id)
			if not ok or type(groups) ~= "table" then return end
			for _, g in ipairs(groups) do
				if type(g) == "table" then
					-- In AllTheThings, g.requireSkill is the profession SkillLineID (e.g. 185 for Cooking),
					-- NOT the required skill rank; g.learnedAt holds the skill rank when present.
					if not result.reqSkill and type(g.learnedAt) == "number" and g.learnedAt > 0 then
						result.reqSkill = g.learnedAt
					end
					if not result.reqLevel then
						if type(g.lvl) == "number" and g.lvl > 0 then
							result.reqLevel = g.lvl
						elseif type(g.lvl) == "table" and type(g.lvl[1]) == "number" and g.lvl[1] > 0 then
							result.reqLevel = g.lvl[1]
						end
					end
					local parts = {}
					local cur = g
					for _ = 1, 8 do
						local parent = cur.sourceParent or cur.parent
						if not parent or parent == cur then break end
						local label = cleanText(parent.text or parent.name)
						local low = label:lower()
						if label ~= "" and not SKIP_SEGMENT[low] and low ~= profLower and low ~= selfName then
							table.insert(parts, 1, label)
						end
						cur = parent
					end
					if #parts > 0 then
						local line = table.concat(parts, " > ")
						if not seen[line] and #result.sources < 4 then
							seen[line] = true
							result.sources[#result.sources + 1] = line
						end
					end
				end
			end
		end
		scanField("recipeID", entry.recipeID)
		scanField("itemID", entry.recipeItemID)
		attCache[entry.recipeID] = result
	end
	return result
end

local function effectiveReqSkill(entry)
	if entry.reqSkill and entry.reqSkill > 0 then return entry.reqSkill end
	local att = attInfoOf(entry)
	return att and att.reqSkill or 0
end

local function currentProfessionSkill()
	local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
	return base and base.skillLevel or 0, base and (base.professionName or base.parentProfessionName)
end

-- Invalidates cached recipe-list pricing rows.
function Unlearned.InvalidatePrices()
	wipe(priceCache)
end

-- Computes list-row pricing metrics matching BestCrafts rows for RecipeProfit.lua.
function Unlearned.PriceRow(recipeID)
	local now = GetTime and GetTime() or 0
	local cached = priceCache[recipeID]
	if cached and (now - cached.at) < PRICE_TTL then
		return cached.row
	end
	local entry = bySpell[recipeID]
	if not entry then return nil end

	local itemLoaded = true
	if entry.itemID > 0 and C_Item and C_Item.GetItemInfo then
		if not C_Item.GetItemInfo(entry.itemID) then
			itemLoaded = false
			if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(entry.itemID) end
		end
	end

	local cost, unpriced = 0, 0
	for _, mat in ipairs(entry.materials) do
		local p = ns.Prices and ns.Prices.Material and ns.Prices.Material(mat.itemID)
		if p then
			cost = cost + p * mat.qty
		elseif not (ns.Prices and ns.Prices.IsBoundMaterial and ns.Prices.IsBoundMaterial(mat.itemID)) then
			unpriced = unpriced + 1
		end
	end

	local link = entry.itemID > 0 and ("item:" .. entry.itemID) or nil
	local sale, saleInfo, deValue
	if link then
		local ahUnit = not entry.bopOutput and ns.Prices and ns.Prices.Sale and ns.Prices.Sale(link, entry.itemID) or nil
		if ns.Prices and ns.Prices.NetProceeds then
			local net, info = ns.Prices.NetProceeds(link, entry.itemID, ahUnit, entry.made)
			sale, saleInfo = net, info
		elseif ahUnit then
			local gross = ahUnit * entry.made
			sale = ns.db and ns.db.ahCut and (gross * (1 - ns.AH_CUT)) or gross
		end
		if ns.Prices and ns.Prices.Disenchant then
			local each = ns.Prices.Disenchant(link)
			if each and each > 0 then deValue = each * entry.made end
		end
	end

	local profit
	if sale ~= nil then
		profit = sale - cost
	elseif entry.itemID == 0 then
		profit = -cost
	end

	local skillup
	if ns.SKILLUPS and ns.Skillups and ns.Skillups.Cost then
		local scost, chance, color, points = ns.Skillups.Cost(recipeID, cost, sale, entry.itemID > 0 and entry.itemID or nil, entry.made)
		if chance then
			skillup = { cost = scost, chance = chance, color = color, points = points }
		end
	end

	local disposal, craftTime, profitPerSec, effectiveProfit, effectiveTime
	if ns.CraftMetrics then
		disposal = link and ns.CraftMetrics.Disposal({
			link = link,
			itemID = entry.itemID,
			made = entry.made,
			sale = sale,
			saleInfo = saleInfo,
		}) or nil
		local isDE = disposal and disposal.method == "disenchant" or false
		craftTime = ns.CraftMetrics.TotalTime(recipeID, entry.materials, entry.made, true, isDE)
		profitPerSec, effectiveProfit, effectiveTime = ns.CraftMetrics.ProfitPerSec(
			profit, cost, nil, disposal, craftTime)
	end

	local row = {
		profit = profit,
		cost = cost,
		unpriced = unpriced,
		sale = sale,
		saleInfo = saleInfo,
		deValue = deValue,
		disposal = disposal,
		craftTime = craftTime,
		profitPerSec = profitPerSec,
		effectiveProfit = effectiveProfit,
		effectiveTime = effectiveTime,
		output = link and { itemID = entry.itemID, link = link } or nil,
		entry = { recipeID = recipeID, schematic = { quantityMin = entry.made, quantityMax = entry.made } },
		skillup = skillup,
	}
	if itemLoaded then
		priceCache[recipeID] = { row = row, at = now }
	end
	return row
end

local function matchesSearch(entry, query)
	if not query or query == "" then return true end
	local name = entryName(entry):lower()
	if name:find(query, 1, true) then return true end
	if entry.itemID > 0 and C_Item and C_Item.GetItemInfo then
		local iname = C_Item.GetItemInfo(entry.itemID)
		if iname and iname:lower():find(query, 1, true) then return true end
	end
	if entry.recipeItemID > 0 and C_Item and C_Item.GetItemInfo then
		local sname = C_Item.GetItemInfo(entry.recipeItemID)
		if sname and sname:lower():find(query, 1, true) then return true end
	end
	if C_Item and C_Item.GetItemInfo then
		for _, mat in ipairs(entry.materials) do
			local mname = C_Item.GetItemInfo(mat.itemID)
			if mname and mname:lower():find(query, 1, true) then return true end
		end
	end
	return false
end

local function passesNativeFilters(entry, query, onlySkillUp, onlyMakeable, currentSkill)
	if not matchesSearch(entry, query) then return false end
	if onlySkillUp then
		if not entry.grey or entry.grey <= currentSkill then return false end
	end
	if onlyMakeable and ns.Model and ns.Model.Owned then
		for _, mat in ipairs(entry.materials) do
			if (ns.Model.Owned(mat.itemID) or 0) < mat.qty then
				return false
			end
		end
	end
	return true
end

function Unlearned.IsEnabled()
	return not ns.QUALITY_CRAFTING
end

function Unlearned.IsShown()
	return not ns.QUALITY_CRAFTING and ns.db ~= nil and ns.db.showUnlearned == true
end

function Unlearned.SelectedID()
	return selectedID
end

function Unlearned.IsSelected()
	return selectedID ~= nil and selectedEntry ~= nil
end

local function buildSyntheticRecipeInfo(entry, withIcon)
	return {
		recipeID = entry.recipeID,
		name = entryName(entry),
		icon = withIcon and entryIcon(entry) or entry.icon,
		learned = false,
		craftonomicsUnlearned = true,
		bopOutput = entry.bopOutput,
		supportsQualities = false,
		isRecraft = false,
		isDummyRecipe = false,
		isSalvageRecipe = false,
		canSkillUp = false,
		categoryID = entry.catID,
	}
end

local function buildSyntheticContext(entry)
	if not entry then return nil end
	local name = entryName(entry)
	local icon = entryIcon(entry)
	local slots = {}
	for i, mat in ipairs(entry.materials) do
		slots[i] = {
			slotIndex = i,
			required = true,
			quantityRequired = mat.qty,
			reagentType = Enum.CraftingReagentType and Enum.CraftingReagentType.Basic or 1,
			reagents = { { itemID = mat.itemID } },
		}
	end
	local recipeType = Enum.TradeskillRecipeType and Enum.TradeskillRecipeType.Item or 1
	if entry.itemID == 0 then
		recipeType = Enum.TradeskillRecipeType and Enum.TradeskillRecipeType.Enchant or 2
	end
	local schematic = {
		recipeID = entry.recipeID,
		name = name,
		icon = icon,
		quantityMin = entry.made,
		quantityMax = entry.made,
		recipeType = recipeType,
		hasCraftingOperationInfo = false,
		outputItemID = entry.itemID > 0 and entry.itemID or nil,
		reagentSlotSchematics = slots,
	}
	local transaction = {
		GetAllocations = function() return nil end,
		IsApplyingConcentration = function() return false end,
		GetAllocationItemGUID = function() return nil end,
		CreateCraftingReagentInfoTbl = function() return {} end,
		IsRecraft = function() return false end,
		GetEnchantAllocation = function() return nil end,
	}
	return {
		recipeInfo = buildSyntheticRecipeInfo(entry, true),
		schematic = schematic,
		transaction = transaction,
		isRecraft = false,
		unlearned = true,
	}
end

function Unlearned.CraftContext()
	if not selectedEntry then return nil end
	return buildSyntheticContext(selectedEntry)
end

-- Injects unlearned recipe categories & rows into Blizzard's tree dataProvider.
function Unlearned.Inject(dataProvider, list)
	if ns.QUALITY_CRAFTING or not Unlearned.IsShown() then return false end
	if not (dataProvider and dataProvider.GetRootNode and ns.Blizzard.IsOwnProfession()) then return false end
	local profID = ns.Blizzard.ShownBaseProfession()
	if not profID then return false end
	if selectedEntry and selectedProfID == profID then
		pendingRestore, pendingProfID = selectedEntry, selectedProfID
		if C_Timer and C_Timer.After then
			C_Timer.After(0, function() pendingRestore, pendingProfID = nil, nil end)
		end
	end

	local entries = catalogFor(profID)
	if #entries == 0 then return false end

	local learnedIDs, learnedNames = learnedSet()
	local query = ""
	if list and list.SearchBox and list.SearchBox.GetText then
		query = (list.SearchBox:GetText() or ""):lower():match("^%s*(.-)%s*$") or ""
	elseif C_TradeSkillUI.GetRecipeItemNameFilter then
		query = (C_TradeSkillUI.GetRecipeItemNameFilter() or ""):lower():match("^%s*(.-)%s*$") or ""
	end
	local onlySkillUp = C_TradeSkillUI.GetOnlyShowSkillUpRecipes and C_TradeSkillUI.GetOnlyShowSkillUpRecipes() or false
	local onlyMakeable = C_TradeSkillUI.GetOnlyShowMakeableRecipes and C_TradeSkillUI.GetOnlyShowMakeableRecipes() or false
	local currentSkill = currentProfessionSkill()

	local byCat = {}
	local catList = {}
	for _, entry in ipairs(entries) do
		local name = entryName(entry)
		local known = learnedIDs[entry.recipeID] or learnedNames[name:lower()] or isSpellKnown(entry.recipeID)
		if not known and passesNativeFilters(entry, query, onlySkillUp, onlyMakeable, currentSkill) then
			local cid = entry.catID or 0
			local bucket = byCat[cid]
			if not bucket then
				bucket = { id = cid, name = entry.catName or "Other", order = entry.catOrder or 9999, recipes = {} }
				byCat[cid] = bucket
				catList[#catList + 1] = bucket
			end
			bucket.recipes[#bucket.recipes + 1] = entry
		end
	end
	if #catList == 0 then return false end

	table.sort(catList, function(a, b)
		if a.order ~= b.order then return a.order < b.order end
		return a.name < b.name
	end)

	local root = dataProvider:GetRootNode()
	local existingNodes = root.GetNodes and root:GetNodes() or {}
	local hasLearned = #existingNodes > 0

	-- TreeNodeMixin:InsertNode calls dataProvider:Invalidate() and Sort() on every
	-- single insert, which would rebuild the live ScrollBox hundreds of times in one
	-- frame. Suppress dataProvider event dispatch during bulk inserts; the caller
	-- invalidates once when done.
	local origTrigger = rawget(dataProvider, "TriggerEvent")
	local origInvalidate = rawget(dataProvider, "Invalidate")
	local hasTrigger = type(dataProvider.TriggerEvent) == "function"
	local hasInvalidate = type(dataProvider.Invalidate) == "function"
	local function noop() end
	if hasTrigger then dataProvider.TriggerEvent = noop end
	if hasInvalidate then dataProvider.Invalidate = noop end

	local ok = pcall(function()
		root:Insert({ isDivider = true, dividerHeight = hasLearned and 38 or 24, group = 3 })
		for _, bucket in ipairs(catList) do
			table.sort(bucket.recipes, function(a, b)
				local sa = (a.reqSkill and a.reqSkill > 0) and a.reqSkill or a.yellow or 9999
				local sb = (b.reqSkill and b.reqSkill > 0) and b.reqSkill or b.yellow or 9999
				if sa ~= sb then return sa < sb end
				return entryName(a) < entryName(b)
			end)
			local catNode = root:Insert({
				categoryInfo = {
					categoryID = bucket.id,
					name = bucket.name,
					uiOrder = bucket.order,
					group = 4,
					unlearned = true,
				},
				group = 4,
			})
			catNode:Insert({ topPadding = true, order = -1 })
			for _, entry in ipairs(bucket.recipes) do
				catNode:Insert({ recipeInfo = buildSyntheticRecipeInfo(entry, false), order = 0 })
			end
			catNode:Insert({ bottomPadding = true, order = 1 })
		end
	end)

	if hasTrigger then dataProvider.TriggerEvent = origTrigger end
	if hasInvalidate then dataProvider.Invalidate = origInvalidate end
	if ok then
		dataProvider._craftonomicsUnlearned = true
		-- Keep OnScroll from overwriting savedScrollOffset while the caller's
		-- dataProvider:Invalidate() and page:Init() finish rebuilding ScrollBox.
		restoringScroll = true
	end
	return ok
end

local function currentSearchQuery(list)
	if list and list.SearchBox and list.SearchBox.GetText then
		return (list.SearchBox:GetText() or ""):lower():match("^%s*(.-)%s*$") or ""
	end
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeItemNameFilter then
		return (C_TradeSkillUI.GetRecipeItemNameFilter() or ""):lower():match("^%s*(.-)%s*$") or ""
	end
	return ""
end

local function clearSavedScroll()
	savedScrollOffset = 0
	savedScrollProf = nil
	savedScrollQuery = nil
	pendingScroll = nil
	restoringScroll = false
end

local function applySavedScroll(ps)
	if not ps then return end
	local sb = ps.sb
	if not (sb and sb:IsVisible()) then return end
	if ns.Blizzard.ShownBaseProfession() ~= ps.prof or currentSearchQuery(ps.list) ~= ps.query then return end
	restoringScroll = true
	if sb.FullUpdate then pcall(sb.FullUpdate, sb, true) end
	if sb.ScrollToOffset then pcall(sb.ScrollToOffset, sb, ps.target, true) end
	savedScrollOffset = ps.target
	savedScrollProf = ps.prof
	savedScrollQuery = ps.query
end

-- Restores the scroll offset after Blizzard's SetDataProvider clamped it to the
-- learned-only range before Unlearned.Inject appended the unlearned rows.
-- Also survives same-profession / same-query refreshes where Blizzard passes
-- DiscardScrollPosition (e.g. while SearchBox has text or after Reset()).
function Unlearned.RestoreScroll(list)
	if ns.QUALITY_CRAFTING or not (list and list.ScrollBox) then
		restoringScroll = false
		return
	end
	local profNow = ns.Blizzard.ShownBaseProfession()
	local queryNow = currentSearchQuery(list)
	if profNow ~= savedScrollProf or queryNow ~= savedScrollQuery then
		savedScrollOffset = 0
		savedScrollProf = profNow
		savedScrollQuery = queryNow
		pendingScroll = nil
		restoringScroll = false
		return
	end
	local target = savedScrollOffset
	if not (target and target > 0) then
		pendingScroll = nil
		restoringScroll = false
		return
	end
	local sb = list.ScrollBox
	if not sb.ScrollToOffset then
		restoringScroll = false
		return
	end
	local ps = { list = list, sb = sb, target = target, prof = profNow, query = queryNow }
	pendingScroll = ps
	applySavedScroll(ps)
	if C_Timer and C_Timer.After then
		C_Timer.After(0, function()
			if pendingScroll == ps then
				applySavedScroll(ps)
				pendingScroll = nil
			end
			restoringScroll = false
		end)
	else
		restoringScroll = false
	end
end

local function updateListSelection()
	local list = ns.Blizzard.RecipeList and ns.Blizzard.RecipeList()
	local sb = list and list.ScrollBox
	if not (sb and sb.ForEachFrame) then return end
	sb:ForEachFrame(function(frame)
		local node = frame.GetElementData and frame:GetElementData()
		local data = node and node.GetData and node:GetData()
		local info = data and data.recipeInfo
		if info and info.craftonomicsUnlearned and frame.SetSelected then
			frame:SetSelected(selectedID == info.recipeID)
		end
	end)
end

local function hideCraftingControls(page)
	if not page then return end
	if page.SchematicForm then page.SchematicForm:Hide() end
	if page.CreateButton then page.CreateButton:Hide() end
	if page.CreateAllButton then page.CreateAllButton:Hide() end
	if page.CreateMultipleInputBox then page.CreateMultipleInputBox:Hide() end
	if page.GamepadCreateMultiple then page.GamepadCreateMultiple:Hide() end
end

local function factionStandingOf(factionID)
	local rep = _G.C_Reputation
	if rep and rep.GetFactionDataByID then
		local data = rep.GetFactionDataByID(factionID)
		if data then return data.reaction, data.name end
	end
	if _G.GetFactionInfoByID then
		local name, _, standing = _G.GetFactionInfoByID(factionID)
		if standing then return standing, name end
	end
end

local function formatSourceSummary(entry)
	local att = attInfoOf(entry)
	if att and #att.sources > 0 then
		return table.concat(att.sources, "\n"), true
	end
	local profName = (ns.RECIPE_PROFESSIONS and ns.RECIPE_PROFESSIONS[entry.professionID]) or "profession"
	if entry.recipeItemID and entry.recipeItemID > 0 then
		if entry.factionID and entry.factionID > 0 then
			return format("Sold by %s vendor (%s).",
				(ns.RECIPE_FACTIONS and ns.RECIPE_FACTIONS[entry.factionID]) or "faction",
				MIN_REP_STANDING[entry.minRep] or "Friendly"), false
		end
		if entry.bopScroll then
			return "Bind on Pickup recipe (vendor, quest, or dungeon/world drop).", false
		end
		return "Tradeable recipe item (world drop, limited vendor, or Auction House).", false
	end
	if entry.baseline then
		return format("Learned automatically with %s.", profName), false
	end
	return format("Taught by %s trainer (or quest / specialization).", profName), false
end

local function ensureDetailFrame()
	if detailFrame then return detailFrame end
	local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
	local form = page and page.SchematicForm
	if not (page and form) then return nil end

	local f = CreateFrame("Frame", "CraftonomicsUnlearnedDetailFrame", page)
	f:SetAllPoints(form)
	if form.GetFrameLevel then f:SetFrameLevel(form:GetFrameLevel() + 5) end
	f:Hide()

	-- Header icon
	local iconBtn = CreateFrame("Button", nil, f)
	iconBtn:SetSize(53, 53)
	iconBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 28, -28)
	local iconTex = iconBtn:CreateTexture(nil, "ARTWORK")
	iconTex:SetAllPoints(iconBtn)
	iconTex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	iconBtn.tex = iconTex

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", iconBtn, "TOPRIGHT", 14, -2)
	title:SetPoint("RIGHT", f, "RIGHT", -20, 0)
	title:SetJustifyH("LEFT")
	title:SetWordWrap(true)
	if title.SetMaxLines then title:SetMaxLines(2) end

	local subtitle = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	subtitle:SetPoint("RIGHT", f, "RIGHT", -20, 0)
	subtitle:SetJustifyH("LEFT")

	local reqText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	reqText:SetPoint("TOPLEFT", iconBtn, "BOTTOMLEFT", 0, -10)
	reqText:SetPoint("RIGHT", f, "RIGHT", -20, 0)
	reqText:SetJustifyH("LEFT")

	local skillupText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	skillupText:SetPoint("TOPLEFT", reqText, "BOTTOMLEFT", 0, -4)
	skillupText:SetPoint("RIGHT", f, "RIGHT", -20, 0)
	skillupText:SetJustifyH("LEFT")

	local repText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	repText:SetPoint("TOPLEFT", skillupText, "BOTTOMLEFT", 0, -4)
	repText:SetPoint("RIGHT", f, "RIGHT", -20, 0)
	repText:SetJustifyH("LEFT")

	local sourceHdr = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	sourceHdr:SetPoint("TOPLEFT", repText, "BOTTOMLEFT", 0, -10)
	sourceHdr:SetText("Where to get:")

	local scrollBtn = CreateFrame("Button", nil, f)
	scrollBtn:SetSize(305, 22)
	scrollBtn:SetPoint("TOPLEFT", sourceHdr, "BOTTOMLEFT", 0, -4)
	local scrollIcon = scrollBtn:CreateTexture(nil, "ARTWORK")
	scrollIcon:SetSize(20, 20)
	scrollIcon:SetPoint("LEFT", scrollBtn, "LEFT", 0, 0)
	scrollIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	local scrollLabel = scrollBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	scrollLabel:SetPoint("LEFT", scrollIcon, "RIGHT", 6, 0)
	scrollLabel:SetPoint("RIGHT", scrollBtn, "RIGHT", 0, 0)
	scrollLabel:SetJustifyH("LEFT")
	scrollLabel:SetWordWrap(false)

	local sourceText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	sourceText:SetPoint("TOPLEFT", scrollBtn, "BOTTOMLEFT", 0, -4)
	sourceText:SetPoint("RIGHT", f, "RIGHT", -20, 0)
	sourceText:SetJustifyH("LEFT")
	sourceText:SetWordWrap(true)
	if sourceText.SetMaxLines then sourceText:SetMaxLines(4) end

	local descText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	descText:SetPoint("TOPLEFT", sourceText, "BOTTOMLEFT", 0, -8)
	descText:SetPoint("RIGHT", f, "RIGHT", -20, 0)
	descText:SetJustifyH("LEFT")
	descText:SetWordWrap(true)
	if descText.SetMaxLines then descText:SetMaxLines(3) end

	local reagentsHdr = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	reagentsHdr:SetPoint("TOPLEFT", descText, "BOTTOMLEFT", 0, -10)
	reagentsHdr:SetText("Reagents:")

	local reagentBtns = {}
	for i = 1, 8 do
		local btn = CreateFrame("Button", nil, f)
		btn:SetSize(156, 30)
		local col = (i - 1) % 2
		local row = math.floor((i - 1) / 2)
		btn:SetPoint("TOPLEFT", reagentsHdr, "BOTTOMLEFT", col * 162, -6 - row * 34)
		local rIcon = btn:CreateTexture(nil, "ARTWORK")
		rIcon:SetSize(26, 26)
		rIcon:SetPoint("LEFT", btn, "LEFT", 0, 0)
		rIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		local rText = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		rText:SetPoint("LEFT", rIcon, "RIGHT", 6, 0)
		rText:SetPoint("RIGHT", btn, "RIGHT", 0, 0)
		rText:SetJustifyH("LEFT")
		rText:SetWordWrap(true)
		if rText.SetMaxLines then rText:SetMaxLines(2) end
		btn.iconTex = rIcon
		btn.text = rText
		btn:SetScript("OnEnter", function(self)
			if not (self.itemID and GameTooltip) then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.itemID) end
			GameTooltip:Show()
		end)
		btn:SetScript("OnLeave", GameTooltip_Hide)
		btn:SetScript("OnClick", function(self)
			if not (self.itemID and IsModifiedClick and IsModifiedClick()) then return end
			local link = select(2, C_Item.GetItemInfo(self.itemID)) or ("item:" .. self.itemID)
			if ns.UI and ns.UI.HandleModifiedItemClick then ns.UI.HandleModifiedItemClick(link) end
		end)
		reagentBtns[i] = btn
	end

	iconBtn:SetScript("OnEnter", function(self)
		if not (selectedEntry and GameTooltip) then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if selectedEntry.itemID > 0 and GameTooltip.SetItemByID then
			GameTooltip:SetItemByID(selectedEntry.itemID)
		elseif GameTooltip.SetSpellByID then
			GameTooltip:SetSpellByID(selectedEntry.recipeID)
		end
		GameTooltip:Show()
	end)
	iconBtn:SetScript("OnLeave", GameTooltip_Hide)
	iconBtn:SetScript("OnClick", function()
		if not (selectedEntry and IsModifiedClick and IsModifiedClick()) then return end
		local link
		if selectedEntry.itemID > 0 then
			link = select(2, C_Item.GetItemInfo(selectedEntry.itemID)) or ("item:" .. selectedEntry.itemID)
		elseif C_Spell and C_Spell.GetSpellLink then
			link = C_Spell.GetSpellLink(selectedEntry.recipeID)
		end
		if link and ns.UI and ns.UI.HandleModifiedItemClick then ns.UI.HandleModifiedItemClick(link) end
	end)

	scrollBtn:SetScript("OnEnter", function(self)
		if not (self.itemID and GameTooltip) then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.itemID) end
		GameTooltip:Show()
	end)
	scrollBtn:SetScript("OnLeave", GameTooltip_Hide)
	scrollBtn:SetScript("OnClick", function(self)
		if not (self.itemID and IsModifiedClick and IsModifiedClick()) then return end
		local link = select(2, C_Item.GetItemInfo(self.itemID)) or ("item:" .. self.itemID)
		if ns.UI and ns.UI.HandleModifiedItemClick then ns.UI.HandleModifiedItemClick(link) end
	end)

	detailFrame = f
	detailWidgets = {
		iconBtn = iconBtn,
		title = title,
		subtitle = subtitle,
		reqText = reqText,
		skillupText = skillupText,
		repText = repText,
		sourceHdr = sourceHdr,
		scrollBtn = scrollBtn,
		scrollIcon = scrollIcon,
		scrollLabel = scrollLabel,
		sourceText = sourceText,
		descText = descText,
		reagentsHdr = reagentsHdr,
		reagentBtns = reagentBtns,
	}
	return f
end

local function renderDetail(entry)
	local f = ensureDetailFrame()
	local w = detailWidgets
	if not (f and w and entry) then return end

	if entry.itemID > 0 and C_Item and C_Item.RequestLoadItemDataByID then
		C_Item.RequestLoadItemDataByID(entry.itemID)
	end
	if entry.recipeItemID > 0 and C_Item and C_Item.RequestLoadItemDataByID then
		C_Item.RequestLoadItemDataByID(entry.recipeItemID)
	end

	local name = entryName(entry)
	w.iconBtn.tex:SetTexture(entryIcon(entry))
	if entry.itemID > 0 and ns.Format and ns.Format.RarityColored then
		w.title:SetText(ns.Format.RarityColored(entry.itemID, name))
	else
		w.title:SetText(Color("heading", name))
	end

	local tags = { Color("missing", "Unlearned Recipe") }
	if entry.bopOutput then tags[#tags + 1] = Color("muted", "Bind on Pickup") end
	if entry.made and entry.made > 1 then
		tags[#tags + 1] = Color("muted", "Makes " .. tostring(entry.made))
	end
	w.subtitle:SetText(table.concat(tags, Color("muted", "  •  ")))

	-- Required profession skill & character level
	local curSkill, profName = currentProfessionSkill()
	local reqSkill = effectiveReqSkill(entry)
	local reqParts = {}
	if reqSkill > 0 then
		local met = curSkill >= reqSkill
		reqParts[#reqParts + 1] = Color(met and "good" or "loss",
			format("Requires %s (%d)", profName or (ns.RECIPE_PROFESSIONS[entry.professionID] or "Skill"), reqSkill))
	elseif entry.baseline then
		reqParts[#reqParts + 1] = Color("muted", "Requires: Baseline skill")
	else
		reqParts[#reqParts + 1] = Color("muted", "Requires: Trainer / Quest")
	end

	local minLvl
	if entry.itemID > 0 and C_Item and C_Item.GetItemInfo then
		minLvl = select(5, C_Item.GetItemInfo(entry.itemID))
	end
	if (not minLvl or minLvl <= 1) and entry.recipeItemID > 0 and C_Item and C_Item.GetItemInfo then
		minLvl = select(5, C_Item.GetItemInfo(entry.recipeItemID))
	end
	if (not minLvl or minLvl <= 1) then
		local att = attInfoOf(entry)
		minLvl = att and att.reqLevel
	end
	if minLvl and minLvl > 1 then
		local playerLvl = _G.UnitLevel and _G.UnitLevel("player") or 0
		reqParts[#reqParts + 1] = Color(playerLvl >= minLvl and "good" or "loss", "Level " .. tostring(minLvl))
	end
	w.reqText:SetText(table.concat(reqParts, Color("muted", "  |  ")))

	-- Skill-ups
	local skillupLine = ns.Skillups and ns.Skillups.BreakpointsText and ns.Skillups.BreakpointsText(entry.recipeID)
	if skillupLine then
		w.skillupText:SetText(skillupLine)
		w.skillupText:Show()
	else
		w.skillupText:SetText("")
		w.skillupText:Hide()
	end

	-- Reputation
	w.sourceHdr:ClearAllPoints()
	if entry.factionID and entry.factionID > 0 then
		local facName = (ns.RECIPE_FACTIONS and ns.RECIPE_FACTIONS[entry.factionID]) or ("Faction #" .. entry.factionID)
		local repLabel = MIN_REP_STANDING[entry.minRep] or STANDING_NAMES[(entry.minRep or 0) + 1] or "Friendly"
		local standing = factionStandingOf(entry.factionID)
		local met = standing and standing >= ((entry.minRep or 4) + 1)
		w.repText:ClearAllPoints()
		w.repText:SetPoint("TOPLEFT", w.skillupText:IsShown() and w.skillupText or w.reqText, "BOTTOMLEFT", 0, -4)
		w.repText:SetPoint("RIGHT", f, "RIGHT", -20, 0)
		w.repText:SetText(Color(met and "good" or "missing", format("Reputation: %s - %s", facName, repLabel)))
		w.repText:Show()
		w.sourceHdr:SetPoint("TOPLEFT", w.repText, "BOTTOMLEFT", 0, -10)
	else
		w.repText:SetText("")
		w.repText:Hide()
		local anchor = w.skillupText:IsShown() and w.skillupText or w.reqText
		w.sourceHdr:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
	end

	-- Teaching item ("Where to get")
	w.sourceText:ClearAllPoints()
	if entry.recipeItemID and entry.recipeItemID > 0 then
		w.scrollBtn.itemID = entry.recipeItemID
		local itemName, itemLink, _, _, _, _, _, _, _, itemTex = C_Item.GetItemInfo(entry.recipeItemID)
		local scrollIcon = itemTex or (C_Item.GetItemIconByID and C_Item.GetItemIconByID(entry.recipeItemID)) or ns.SCROLL_ICON
		w.scrollIcon:SetTexture(scrollIcon)
		local display = itemLink or (itemName and (ns.Format and ns.Format.RarityColored(entry.recipeItemID, itemName) or itemName))
			or ("Recipe Item #" .. entry.recipeItemID)
		local priceBits = {}
		if entry.bopScroll then
			priceBits[#priceBits + 1] = Color("muted", "(BoP)")
		else
			local ah = ns.Prices and ns.Prices.Material and ns.Prices.Material(entry.recipeItemID)
			if not ah and ns.Prices and ns.Prices.Sale then
				ah = ns.Prices.Sale("item:" .. entry.recipeItemID, entry.recipeItemID)
			end
			if ah and ns.Format and ns.Format.Money then
				priceBits[#priceBits + 1] = Color("heading", "AH " .. ns.Format.Money(ah))
			end
		end
		local vendor = ns.Prices and ns.Prices.Vendor and ns.Prices.Vendor(entry.recipeItemID)
		if vendor and ns.Format and ns.Format.Money then
			priceBits[#priceBits + 1] = Color("good", "Vendor " .. ns.Format.Money(vendor))
		end
		local suffix = #priceBits > 0 and ("  " .. table.concat(priceBits, " ")) or ""
		w.scrollLabel:SetText(display .. suffix)
		w.scrollBtn:Show()
		w.sourceText:SetPoint("TOPLEFT", w.scrollBtn, "BOTTOMLEFT", 0, -4)
	else
		w.scrollBtn.itemID = nil
		w.scrollBtn:Hide()
		w.sourceText:SetPoint("TOPLEFT", w.sourceHdr, "BOTTOMLEFT", 0, -4)
	end
	w.sourceText:SetPoint("RIGHT", f, "RIGHT", -20, 0)

	local srcText = formatSourceSummary(entry)
	w.sourceText:SetText(Color("muted", srcText))

	-- Spell description
	local desc = C_Spell and C_Spell.GetSpellDescription and C_Spell.GetSpellDescription(entry.recipeID)
	w.reagentsHdr:ClearAllPoints()
	if desc and desc ~= "" then
		w.descText:SetText(desc)
		w.descText:Show()
		w.reagentsHdr:SetPoint("TOPLEFT", w.descText, "BOTTOMLEFT", 0, -10)
	else
		w.descText:SetText("")
		w.descText:Hide()
		w.reagentsHdr:SetPoint("TOPLEFT", w.sourceText, "BOTTOMLEFT", 0, -10)
	end

	-- Reagents grid
	for i, btn in ipairs(w.reagentBtns) do
		local mat = entry.materials[i]
		if mat then
			if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(mat.itemID) end
			btn.itemID = mat.itemID
			local rName, _, _, _, _, _, _, _, _, rTex = C_Item.GetItemInfo(mat.itemID)
			btn.iconTex:SetTexture(rTex or (C_Item.GetItemIconByID and C_Item.GetItemIconByID(mat.itemID)) or ns.SCROLL_ICON)
			local owned = (ns.Model and ns.Model.Owned and ns.Model.Owned(mat.itemID)) or 0
			local countColor = owned >= mat.qty and "good" or "loss"
			btn.text:SetText(format("%s %s", Color(countColor, owned .. "/" .. mat.qty), rName or ("Item #" .. mat.itemID)))
			btn:Show()
		else
			btn.itemID = nil
			btn:Hide()
		end
	end

	f:Show()
end

function Unlearned.Select(recipeInfo)
	if ns.QUALITY_CRAFTING or not recipeInfo then return end
	local entry = bySpell[recipeInfo.recipeID]
	if not entry then return end

	local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
	local list = page and page.RecipeList
	if list and list.ClearSelectedRecipe then pcall(list.ClearSelectedRecipe, list) end

	selectedID = entry.recipeID
	selectedEntry = entry
	selectedProfID = ns.Blizzard.ShownBaseProfession()

	updateListSelection()
	hideCraftingControls(page)
	renderDetail(entry)
	if ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
end

function Unlearned.ClearSelection()
	if not (selectedID or selectedEntry) then return end
	selectedID = nil
	selectedEntry = nil
	selectedProfID = nil
	if detailFrame then detailFrame:Hide() end
	local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
	if page and page.SchematicForm then page.SchematicForm:Show() end
	updateListSelection()
	if page and page:IsVisible() and page.ValidateControls then
		pcall(page.ValidateControls, page)
	end
	if ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
end

function Unlearned.SetShown(shown)
	if not ns.db then return end
	ns.db.showUnlearned = shown and true or false
	if not ns.db.showUnlearned then
		clearSavedScroll()
		Unlearned.ClearSelection()
	end
	local dropdown = ns.Blizzard.FilterDropdown and ns.Blizzard.FilterDropdown()
	if dropdown and dropdown.ValidateResetState then dropdown:ValidateResetState() end
	if ns.Blizzard.RefreshRecipeList then ns.Blizzard.RefreshRecipeList() end
end

function Unlearned.BindRow(frame, node)
	if ns.QUALITY_CRAFTING or not (frame and node) then return end
	local data = node.GetData and node:GetData()
	local info = data and data.recipeInfo
	if not (info and info.craftonomicsUnlearned) then return end

	if frame.SetSelected then frame:SetSelected(selectedID == info.recipeID) end
	frame:SetScript("OnClick", function(_, buttonName)
		if buttonName ~= "LeftButton" then return end
		if IsModifiedClick and IsModifiedClick() then
			local entry = bySpell[info.recipeID]
			local link
			if entry and entry.recipeItemID and entry.recipeItemID > 0 then
				link = select(2, C_Item.GetItemInfo(entry.recipeItemID)) or ("item:" .. entry.recipeItemID)
			elseif entry and entry.itemID > 0 then
				link = select(2, C_Item.GetItemInfo(entry.itemID)) or ("item:" .. entry.itemID)
			elseif C_Spell and C_Spell.GetSpellLink then
				link = C_Spell.GetSpellLink(info.recipeID)
			end
			if link and ns.UI and ns.UI.HandleModifiedItemClick then ns.UI.HandleModifiedItemClick(link) end
		else
			Unlearned.Select(info)
			if PlaySound and SOUNDKIT and SOUNDKIT.UI_90_BLACKSMITHING_TREEITEMCLICK then
				pcall(PlaySound, SOUNDKIT.UI_90_BLACKSMITHING_TREEITEMCLICK)
			end
		end
	end)
end

-- Follows Blizzard's profession window so clicking a learned recipe or closing
-- the window clears the unlearned selection, while filter refreshes keep it.
function Unlearned.Init()
	if initialized or ns.QUALITY_CRAFTING or not ns.Blizzard.IsLoaded() then return end
	initialized = true

	if ns.Prices and ns.Prices.ClearCache and hooksecurefunc then
		hooksecurefunc(ns.Prices, "ClearCache", Unlearned.InvalidatePrices)
	end

	local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
	if page and hooksecurefunc then
		if page.SelectRecipe then
			hooksecurefunc(page, "SelectRecipe", function()
				Unlearned.ClearSelection()
			end)
		end
		if page.ValidateControls then
			hooksecurefunc(page, "ValidateControls", function()
				if selectedEntry then hideCraftingControls(page) end
			end)
		end
		if page.Init then
			hooksecurefunc(page, "Init", function()
				local restore, restoreProf = pendingRestore, pendingProfID
				pendingRestore, pendingProfID = nil, nil
				local profNow = ns.Blizzard.ShownBaseProfession()
				if restore and Unlearned.IsShown() and restoreProf == profNow then
					selectedID = restore.recipeID
					selectedEntry = restore
					selectedProfID = profNow
					local list = page.RecipeList
					if list and list.ClearSelectedRecipe then pcall(list.ClearSelectedRecipe, list) end
					hideCraftingControls(page)
					renderDetail(restore)
					updateListSelection()
					if ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
				elseif selectedID and (selectedProfID ~= profNow or not Unlearned.IsShown()) then
					Unlearned.ClearSelection()
				end
				if pendingScroll then
					local ps = pendingScroll
					pendingScroll = nil
					applySavedScroll(ps)
					restoringScroll = false
				end
			end)
		end
	end
	local list = page and page.RecipeList
	local sb = list and list.ScrollBox
	local onScrollEvent = ScrollBoxListMixin and ScrollBoxListMixin.Event and ScrollBoxListMixin.Event.OnScroll or "OnScroll"
	if sb and sb.RegisterCallback and sb.GetDerivedScrollOffset then
		sb:RegisterCallback(onScrollEvent, function()
			if restoringScroll or not Unlearned.IsShown() then return end
			local dp = sb.GetDataProvider and sb:GetDataProvider()
			-- Ignore Blizzard's mid-SetDataProvider clamp before Unlearned.Inject runs.
			if not (dp and dp._craftonomicsUnlearned) then return end
			local offset = sb:GetDerivedScrollOffset()
			if type(offset) == "number" and offset >= 0 then
				savedScrollOffset = offset
				savedScrollProf = ns.Blizzard.ShownBaseProfession()
				savedScrollQuery = currentSearchQuery(list)
			end
		end, Unlearned)
	end
	if ProfessionsFrame and ProfessionsFrame.HookScript then
		ProfessionsFrame:HookScript("OnHide", function()
			clearSavedScroll()
			Unlearned.ClearSelection()
		end)
	end

	local listRefreshDue = false
	local events = CreateFrame("Frame")
	events:RegisterEvent("NEW_RECIPE_LEARNED")
	events:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED")
	events:RegisterEvent("BAG_UPDATE_DELAYED")
	events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	events:SetScript("OnEvent", function(_, event, arg1)
		if event == "NEW_RECIPE_LEARNED" then
			if selectedID and arg1 == selectedID then
				Unlearned.ClearSelection()
			elseif Unlearned.IsShown() and ns.Blizzard.RefreshRecipeList then
				ns.Blizzard.RefreshRecipeList()
			end
		elseif event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
			local profNow = ns.Blizzard.ShownBaseProfession()
			if savedScrollProf and savedScrollProf ~= profNow then clearSavedScroll() end
			if selectedID and selectedProfID ~= profNow then
				Unlearned.ClearSelection()
			end
		elseif event == "GET_ITEM_INFO_RECEIVED" then
			if detailFrame and detailFrame:IsShown() and selectedEntry then
				renderDetail(selectedEntry)
				if ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
			end
			if Unlearned.IsShown() and ProfessionsFrame and ProfessionsFrame:IsVisible()
				and not listRefreshDue and C_Timer and C_Timer.After then
				listRefreshDue = true
				C_Timer.After(0.25, function()
					listRefreshDue = false
					Unlearned.InvalidatePrices()
					if ns.RecipeProfit and ns.RecipeProfit.Refresh then ns.RecipeProfit.Refresh() end
				end)
			end
		elseif detailFrame and detailFrame:IsShown() and selectedEntry then
			renderDetail(selectedEntry)
			if ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
		end
	end)
end
