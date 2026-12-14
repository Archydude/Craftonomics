-- Craftonomics: shared disposal recommendations (Auction House / Vendor /
-- Disenchant), recipe cast-time & chain-time calculation, and Profit/sec
-- formatting. Used by RecipeProfit, BestCrafts, BestCraftsList, AllRecipes,
-- and AllRecipesWindow.
local _, ns = ...

local CraftMetrics = {}
ns.CraftMetrics = CraftMetrics

local format = string.format

local DISENCHANT_SPELL = 13262
local ENCHANTING_ID = 333
local BOP_BIND = (Enum and Enum.ItemBind and Enum.ItemBind.OnAcquire) or 1
local DEFAULT_CAST_SECONDS = 1.5
local MIN_POSITIVE_CAST = 0.25
local DEFAULT_DISENCHANT_SECONDS = 1.5
local GOLD = 10000

local ICON_PATHS = {
	ah = "Interface\\Minimap\\Tracking\\Auctioneer",
	vendor = "Interface\\GossipFrame\\VendorGossipIcon",
	disenchant = "Interface\\Icons\\INV_Enchant_Disenchant",
}

local LABELS = {
	ah = "Auction House",
	vendor = "Vendor",
	disenchant = "Disenchant",
}

local SORT_RANKS = {
	ah = 1,
	vendor = 2,
	disenchant = 3,
}

-- Whether the current character knows Disenchant (or Enchanting).
function CraftMetrics.KnowsDisenchant()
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

function CraftMetrics.IsBindOnPickup(link, itemID)
	local ref = link or itemID
	if not (ref and C_Item and C_Item.GetItemInfo) then return false end
	return select(14, C_Item.GetItemInfo(ref)) == BOP_BIND
end

function CraftMetrics.DisposalIcon(method, size)
	local path = method and ICON_PATHS[method]
	if not path then return nil end
	return format("|T%s:%d|t", path, size or 13)
end

function CraftMetrics.DisposalLabel(method)
	return method and LABELS[method] or nil
end

function CraftMetrics.DisposalRank(method)
	return method and SORT_RANKS[method] or nil
end

-- Recommended disposal method for a crafted item:
-- { method = "ah"|"vendor"|"disenchant", proceeds, deValue, label } or nil.
-- `opts`: { link, itemID, made, sale, saleInfo, soldToVendor, soldToDisenchant, ahNet, vendorProceeds, disenchantProceeds }
-- Disenchant is only recommended when `ns.db.disenchantFloor` is enabled (opt-in)
-- so players without an enchanter never see a Disenchant icon alongside AH profit.
function CraftMetrics.Disposal(opts)
	if not opts then return nil end
	local link = opts.link or (opts.itemID and ("item:" .. opts.itemID))
	local made = (opts.made and opts.made > 0) and opts.made or 1
	local best, bestVal, deValue
	local info = opts.saleInfo
	if (info and info.soldToDisenchant) or opts.soldToDisenchant == true then
		best = "disenchant"
		deValue = (info and info.disenchantProceeds) or opts.disenchantProceeds or opts.sale
		bestVal = deValue
	elseif info then
		best = info.soldToVendor and "vendor" or "ah"
		bestVal = opts.sale or (info.soldToVendor and info.vendorProceeds or info.ahNet)
	elseif opts.soldToVendor ~= nil then
		best = opts.soldToVendor and "vendor" or "ah"
		bestVal = opts.sale or (opts.soldToVendor and opts.vendorProceeds or opts.ahNet)
	elseif opts.sale then
		best, bestVal = "ah", opts.sale
	elseif link and ns.Prices and ns.Prices.VendorSell then
		local v = ns.Prices.VendorSell(link, opts.itemID)
		if v and v > 0 then best, bestVal = "vendor", v * made end
	end

	if best ~= "disenchant" and ns.db and ns.db.disenchantFloor == true and link and ns.Prices and ns.Prices.Disenchant
		and (not CraftMetrics.IsBindOnPickup(link, opts.itemID) or CraftMetrics.KnowsDisenchant()) then
		local each = ns.Prices.Disenchant(link)
		if each and each > 0 then
			deValue = each * made
			if deValue > (bestVal or 0) then
				best, bestVal = "disenchant", deValue
			end
		end
	end

	if not best then return nil end
	return {
		method = best,
		proceeds = bestVal,
		deValue = deValue,
		label = LABELS[best],
	}
end

-- Raw cast time in seconds for a spell/recipe ID, or nil when unavailable.
local function rawSpellSeconds(spellID)
	if not spellID then return nil end
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
		if ok and type(info) == "table" and type(info.castTime) == "number" then
			return info.castTime / 1000
		end
	end
	if GetSpellInfo then
		local ok, _, _, _, castTime = pcall(GetSpellInfo, spellID)
		if ok and type(castTime) == "number" then
			return castTime / 1000
		end
	end
	return nil
end

-- Effective cast time in seconds for one craft of `recipeID`.
-- Preserves fast positive cast times (e.g. Retail Crafting Speed) down to
-- MIN_POSITIVE_CAST, and falls back to DEFAULT_CAST_SECONDS (1.5s GCD) for
-- instant/unknown spells so Profit/sec never divides by zero.
function CraftMetrics.SpellSeconds(recipeID)
	local sec = rawSpellSeconds(recipeID)
	if sec and sec > 0 then return math.max(sec, MIN_POSITIVE_CAST) end
	return DEFAULT_CAST_SECONDS
end

function CraftMetrics.DisenchantSeconds()
	local sec = rawSpellSeconds(DISENCHANT_SPELL)
	if sec and sec > 0 then return math.max(sec, MIN_POSITIVE_CAST) end
	return DEFAULT_DISENCHANT_SECONDS
end

-- Total time in seconds to complete one craft of `recipeID`, optionally adding
-- recursive intermediate craft times (when `includeChains` is true and
-- Chains.Active() crafts those materials) and Disenchant cast time for `made`
-- items (when `includeDisenchant` is true).
-- `materials` is a list of `{ itemID, qty }`.
-- Returns { total, craft, intermediates, disenchant }.
function CraftMetrics.TotalTime(recipeID, materials, made, includeChains, includeDisenchant)
	local craft = CraftMetrics.SpellSeconds(recipeID)
	local intermediates = 0
	if includeChains and materials and ns.Chains and ns.Chains.Active and ns.Chains.Active()
		and ns.Chains.Crafted then
		local working = {}
		local function subTime(itemID, qty)
			if not (itemID and qty and qty > 0) or working[itemID] then return 0 end
			local sub = ns.Chains.Crafted(itemID)
			if not sub then return 0 end
			working[itemID] = true
			local subMade = (sub.made and sub.made > 0) and sub.made or 1
			local crafts = qty / subMade
			local t = CraftMetrics.SpellSeconds(sub.recipeID)
			for _, m in ipairs(sub.materials or {}) do
				t = t + subTime(m.itemID, m.qty)
			end
			working[itemID] = nil
			return crafts * t
		end
		for _, m in ipairs(materials) do
			intermediates = intermediates + subTime(m.itemID, m.qty)
		end
	end
	local count = (made and made > 0) and made or 1
	local de = includeDisenchant and (count * CraftMetrics.DisenchantSeconds()) or 0
	return {
		total = craft + intermediates + de,
		craft = craft,
		intermediates = intermediates,
		disenchant = de,
	}
end

-- Profit per second (in copper/sec), plus the effective profit and total time
-- used. When disposal is Disenchant, uses DE profit and includes DE cast time
-- (scaling both for expected multicraft extras when Count procs is enabled).
function CraftMetrics.ProfitPerSec(profit, cost, procs, disposal, timeInfo)
	if not (timeInfo and timeInfo.total and timeInfo.total > 0) then return nil end
	local effectiveProfit = profit
	local effectiveTime = timeInfo.total
	if disposal and disposal.method == "disenchant" and disposal.deValue and cost ~= nil then
		local deProceeds = disposal.deValue
		local extraTime = 0
		local resSave = 0
		if ns.db and ns.db.countProcs and procs then
			resSave = procs.resourcefulness or 0
			local mc = procs.chances and procs.chances.multicraft or 0
			local extraPer = procs.extraPerItem or 0
			if mc > 0 and extraPer > 0 then
				local extraShare = mc * extraPer
				deProceeds = deProceeds * (1 + extraShare)
				extraTime = (timeInfo.disenchant or 0) * extraShare
			end
		end
		effectiveProfit = deProceeds - cost + resSave
		effectiveTime = effectiveTime + extraTime
	end
	if effectiveProfit == nil or effectiveTime <= 0 then return nil end
	return effectiveProfit / effectiveTime, effectiveProfit, effectiveTime
end

-- Compact signed copper/sec string: "+3s 33c/s", "-15c/s", "+<1c/s".
function CraftMetrics.FormatPerSec(copperPerSec, wholeGold)
	if not copperPerSec then return nil end
	local rounded = math.floor(copperPerSec + 0.5)
	if rounded == 0 and copperPerSec ~= 0 then
		local tiny = GetMoneyString(1, true)
		return (copperPerSec > 0 and "+<" or "-<") .. tiny .. "/s"
	end
	local amount = rounded
	if wholeGold and math.abs(amount) >= GOLD then
		amount = math.floor(amount / GOLD + 0.5) * GOLD
	end
	local text = ns.Format.Money(amount)
	return (amount > 0 and "+" or "") .. text .. "/s"
end

-- Signed per-hour string for tooltips: "+120g/hr".
function CraftMetrics.FormatPerHour(copperPerSec)
	if not copperPerSec then return nil end
	local perHour = math.floor(copperPerSec * 3600 + 0.5)
	local text
	if math.abs(perHour) >= GOLD then
		local gold = math.floor(math.abs(perHour) / GOLD + 0.5)
		text = (perHour < 0 and "-" or "+") .. GetMoneyString(gold * GOLD, true)
	else
		text = (perHour > 0 and "+" or "") .. ns.Format.Money(perHour)
	end
	return text .. "/hr"
end

-- Human-readable craft duration: "3.0s", "12.5s", "1m 15s".
function CraftMetrics.FormatSeconds(seconds)
	if not seconds then return nil end
	if seconds >= 60 then
		local mins = math.floor(seconds / 60)
		local rem = math.floor(seconds - mins * 60 + 0.5)
		if rem == 60 then mins, rem = mins + 1, 0 end
		return rem > 0 and format("%dm %ds", mins, rem) or format("%dm", mins)
	end
	local rounded = math.floor(seconds * 10 + 0.5) / 10
	if rounded == math.floor(rounded) then return format("%ds", rounded) end
	return format("%.1fs", rounded)
end

local REQ_SPELL_FOCUS = (Enum and Enum.RecipeRequirementType and Enum.RecipeRequirementType.SpellFocus) or 0
local REQ_AREA = (Enum and Enum.RecipeRequirementType and Enum.RecipeRequirementType.Area) or 2
local QUESTION_MARK_ICON = 134400
local stationCache = {}
local stationIconCache = {}

-- Craftable / deployable station items whose exact localized name can match a
-- station directly via C_Item.GetItemNameByID -> C_Item.GetItemIconByID.
local FOREVER_STATION_ITEMS = {
	279988, -- Anvil
	279945, -- Sewing Machine
	279943, -- Spinning Wheel
	279955, -- Master Forge
	279941, -- Tanning Rack
	279959, -- Loom
	279982, -- Iron Oven
	279989, -- Anarchist's Workbench
	279990, -- Alchemy Laboratory
	279987, -- Arcane Forge
	279970, -- Fermenter
	279952, -- Molten Foundry
	279938, -- Trapper's Workbench
	279951, -- Plague Doctor's Laboratory
}
local RETAIL_STATION_ITEMS = {
	198265, -- Portable Alchemist's Lab Bench
	198268, -- Portable Tinker's Workbench
	244653, -- Orcish Scribe's Drafting Table
	171320, -- Void Focus
	203757, -- Brazier of Madness
	87216,  -- Thermal Anvil
}

-- Ordered keyword -> { pattern, fallbackIcon, foreverItemID, retailItemID }.
-- Specific multi-word stations come before broader fallbacks.
local STATION_ICONS = {
	{ "master forge", "Interface\\Icons\\Spell_Fire_FlameBlades", 279955, nil },
	{ "arcane forge", "Interface\\Icons\\Spell_Fire_FlameBlades", 279987, nil },
	{ "molten foundry", "Interface\\Icons\\Spell_Fire_FlameBlades", 279952, nil },
	{ "foundry", "Interface\\Icons\\Spell_Fire_FlameBlades", 279952, nil },
	{ "iron oven", "Interface\\Icons\\Spell_Fire_Fire", 279982, nil },
	{ "oven", "Interface\\Icons\\Spell_Fire_Fire", 279982, nil },
	{ "brazier", "Interface\\Icons\\Spell_Fire_Fire", nil, 203757 },
	{ "cooking", "Interface\\Icons\\Spell_Fire_Fire" },
	{ "fire", "Interface\\Icons\\Spell_Fire_Fire" },
	{ "stove", "Interface\\Icons\\Spell_Fire_Fire" },
	{ "hearth", "Interface\\Icons\\Spell_Fire_Fire" },
	{ "thermal anvil", "Interface\\Icons\\Trade_BlackSmithing", nil, 87216 },
	{ "anvil", "Interface\\Icons\\Trade_BlackSmithing", 279988, nil },
	{ "forge", "Interface\\Icons\\Spell_Fire_FlameBlades" },
	{ "furnace", "Interface\\Icons\\Spell_Fire_FlameBlades" },
	{ "kiln", "Interface\\Icons\\Spell_Fire_FlameBlades" },
	{ "ferment", "Interface\\Icons\\INV_Drink_05", 279970, nil },
	{ "brew", "Interface\\Icons\\INV_Drink_05", 279970, nil },
	{ "keg", "Interface\\Icons\\INV_Drink_05" },
	{ "plague", "Interface\\Icons\\Trade_Alchemy", 279951, nil },
	{ "alchem", "Interface\\Icons\\Trade_Alchemy", 279990, 198265 },
	{ "lab", "Interface\\Icons\\Trade_Alchemy", 279990, 198265 },
	{ "cauldron", "Interface\\Icons\\Trade_Alchemy" },
	{ "sewing", "Interface\\Icons\\Trade_LeatherWorking", 279945, nil },
	{ "spinning", "Interface\\Icons\\Trade_Tailoring", 279943, nil },
	{ "loom", "Interface\\Icons\\Trade_Tailoring", 279959, nil },
	{ "tailor", "Interface\\Icons\\Trade_Tailoring" },
	{ "anarchist", "Interface\\Icons\\Trade_Engineering", 279989, nil },
	{ "trapper", "Interface\\Icons\\Trade_LeatherWorking", 279938, nil },
	{ "tinker", "Interface\\Icons\\Trade_Engineering", 279989, 198268 },
	{ "workbench", "Interface\\Icons\\Trade_Engineering", 279989, 198268 },
	{ "engineer", "Interface\\Icons\\Trade_Engineering" },
	{ "tanning", "Interface\\Icons\\Trade_LeatherWorking", 279941, nil },
	{ "leather", "Interface\\Icons\\Trade_LeatherWorking" },
	{ "jewel", "Interface\\Icons\\INV_Misc_Gem_01" },
	{ "gem", "Interface\\Icons\\INV_Misc_Gem_01" },
	{ "drafting", "Interface\\Icons\\INV_Scroll_03", nil, 244653 },
	{ "scribe", "Interface\\Icons\\INV_Scroll_03", nil, 244653 },
	{ "inscript", "Interface\\Icons\\INV_Scroll_03" },
	{ "desk", "Interface\\Icons\\INV_Scroll_03" },
	{ "void focus", "Interface\\Icons\\Trade_Engraving", nil, 171320 },
	{ "enchant", "Interface\\Icons\\Trade_Engraving" },
	{ "lectern", "Interface\\Icons\\Trade_Engraving" },
	{ "incantation", "Interface\\Icons\\Trade_Engraving" },
	{ "altar", "Interface\\Icons\\Trade_Engraving" },
	{ "moonwell", "Interface\\Icons\\Spell_Nature_MoonGlow" },
	{ "well", "Interface\\Icons\\Spell_Nature_MoonGlow" },
	{ "library", "Interface\\Icons\\INV_Misc_Book_09" },
}
local DEFAULT_STATION_ICON = "Interface\\Icons\\INV_Hammer_20"

local function stationItemIcon(itemID)
	if not (itemID and C_Item and C_Item.GetItemIconByID) then return nil end
	local ok, tex = pcall(C_Item.GetItemIconByID, itemID)
	if ok and tex and tex ~= 0 and tex ~= QUESTION_MARK_ICON then return tex end
	return nil
end

local function localizedStationItemIcon(low)
	if not (C_Item and C_Item.GetItemNameByID) then return nil end
	local list = ns.QUALITY_CRAFTING and RETAIL_STATION_ITEMS or FOREVER_STATION_ITEMS
	for _, itemID in ipairs(list) do
		local ok, name = pcall(C_Item.GetItemNameByID, itemID)
		if ok and type(name) == "string" and name:lower() == low then
			local tex = stationItemIcon(itemID)
			if tex then return tex end
		end
	end
	return nil
end

function CraftMetrics.StationIcon(station, size)
	if type(station) ~= "string" or station == "" then return nil end
	local low = station:lower()
	local cacheKey = (ns.QUALITY_CRAFTING and "R:" or "F:") .. low
	local tex = stationIconCache[cacheKey]
	if not tex then
		tex = localizedStationItemIcon(low)
		if not tex then
			tex = DEFAULT_STATION_ICON
			for _, rule in ipairs(STATION_ICONS) do
				if low:find(rule[1], 1, true) then
					local itemID = ns.QUALITY_CRAFTING and rule[4] or rule[3]
					tex = stationItemIcon(itemID) or rule[2]
					break
				end
			end
		end
		stationIconCache[cacheKey] = tex
	end
	return format("|T%s:%d|t", tostring(tex), size or 14)
end

function CraftMetrics.StationText(station, size)
	if type(station) ~= "string" or station == "" then return nil end
	local icon = CraftMetrics.StationIcon(station, size)
	return icon and (icon .. " " .. station) or station
end

-- Crafting station or location required for `recipeID` (e.g. "Cooking Fire",
-- "Anvil", "Fermenter", "Moonwell", or Retail crafting tables), excluding bag
-- tools (Totem). Returns nil when the recipe can be crafted anywhere.
function CraftMetrics.Station(recipeID)
	if not recipeID then return nil end
	local cached = stationCache[recipeID]
	if cached ~= nil then return cached or nil end
	if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeRequirements) then return nil end
	local ok, reqs = pcall(C_TradeSkillUI.GetRecipeRequirements, recipeID)
	if not (ok and type(reqs) == "table") then return nil end
	local names, seen = {}, {}
	for _, req in ipairs(reqs) do
		if type(req) == "table" and (req.type == REQ_SPELL_FOCUS or req.type == REQ_AREA)
			and type(req.name) == "string" and req.name ~= "" and not seen[req.name] then
			seen[req.name] = true
			names[#names + 1] = req.name
		end
	end
	local value = #names > 0 and table.concat(names, ", ") or false
	stationCache[recipeID] = value
	return value or nil
end

function CraftMetrics.ClearStationCache()
	wipe(stationCache)
	wipe(stationIconCache)
end
