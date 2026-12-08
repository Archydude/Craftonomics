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
-- `opts`: { link, itemID, made, sale, saleInfo, soldToVendor, ahNet, vendorProceeds }
function CraftMetrics.Disposal(opts)
	if not opts then return nil end
	local link = opts.link or (opts.itemID and ("item:" .. opts.itemID))
	local made = (opts.made and opts.made > 0) and opts.made or 1
	local best, bestVal
	local info = opts.saleInfo
	if info then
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

	local deValue
	if (not ns.db or ns.db.disenchant ~= false) and link and ns.Prices and ns.Prices.Disenchant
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
