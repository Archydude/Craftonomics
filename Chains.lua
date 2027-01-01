-- Craftonomics: the "Craft myself" crafting strategy, on WoW Forever. A material
-- one of this character's recipes makes costs what crafting it costs: its own
-- materials, priced the same way, down to the ones that have to be bought. The
-- shopping list buys those instead of the material. "Cheapest way" does that
-- only for the materials that cost less to craft than to buy. A profession's recipes count
-- once its Best crafts list has been opened (they come from its saved scan, see
-- Scans.lua), so Engineering can use Mining's smelting.
local _, ns = ...

local Chains = {}
ns.Chains = Chains

-- How many steps down the shopping list follows materials of materials. Real
-- chains are two or three deep; this stops a loop of recipes making each other.
local MAX_DEPTH = 6
local COOLDOWN_MIN_MS = 60000

-- Whether `recipeID` has a craft cooldown longer than a minute (e.g. transmutes,
-- Mooncloth), so "Cheapest way" skips it and doesn't skew material costs.
function Chains.HasCooldown(recipeID)
	if not recipeID then return false end
	if ns.COOLDOWN_RECIPES and ns.COOLDOWN_RECIPES[recipeID] then return true end
	if GetSpellBaseCooldown then
		local cooldown = GetSpellBaseCooldown(recipeID)
		if cooldown and cooldown > COOLDOWN_MIN_MS then return true end
	end
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown then
		local ok, cooldown = pcall(C_TradeSkillUI.GetRecipeCooldown, recipeID)
		if ok and cooldown and cooldown > 60 then return true end
	end
	return false
end

-- itemID -> the recipe of this character's that makes it: { name, recipeID,
-- professionID = the profession it belongs to, made = how
-- many one craft makes on average, madeAtLeast, cooldown, materials = { { itemID, qty } ... } }.
-- Built when first needed, and again after a scan is saved.
local byItem

-- Materials whose crafting cost is being worked out right now: a recipe that
-- needs its own item (or one that leads back to it) is bought there instead.
local working = {}

local function legacyStrategy()
	if ns.Strategy then return ns.Strategy(true)[1] end
	return ns.QUALITY_CRAFTING and (ns.db and ns.db.legacyCraftStrategy) or (ns.db and ns.db.craftStrategy)
end

-- Whether the legacy crafting strategy crafts materials: Craft myself, or Cheapest way
-- (on WoW Forever and on Retail legacy Classic-Shadowlands recipes).
function Chains.Active()
	local strategy = legacyStrategy()
	return strategy == "craft" or strategy == "mix"
end

-- Forgets the recipes: after a scan is saved, they're read again.
function Chains.Reset()
	byItem = nil
end

local function build()
	byItem = {}
	for _, entry in ipairs(ns.Scans.Mine()) do
		-- On Retail, Chains only indexes legacy (Classic-Shadowlands) recipes;
		-- Dragonflight, TWW and Midnight recipes use quality ranks and procs instead.
		local legacyEntry = not ns.QUALITY_CRAFTING
			or ((not ns.IsLegacySkillLine or ns.IsLegacySkillLine(entry.professionID))
				and (entry.maxRank or 1) <= 1 and #(entry.slots or {}) == 0)
		local output = legacyEntry and entry.outputs[1] or nil
		if output and output.itemID then
			local existing = byItem[output.itemID]
			local cooldown = Chains.HasCooldown(entry.recipeID)
			if not existing or (existing.cooldown and not cooldown) then
				local materials = {}
				for _, other in ipairs(entry.others) do
					-- Legacy and Forever slots take one item each.
					if other.itemIDs[1] then materials[#materials + 1] = { itemID = other.itemIDs[1], qty = other.qty } end
				end
				local schematic = entry.schematic
				local made = ((schematic.quantityMin or 1) + (schematic.quantityMax or 1)) / 2
				if #materials > 0 and made > 0 then
					byItem[output.itemID] = { name = entry.name, recipeID = entry.recipeID,
						professionID = entry.professionID, made = made, cooldown = cooldown,
						madeAtLeast = math.max(schematic.quantityMin or 1, 1), materials = materials }
				end
			end
		end
	end
end

-- The recipe of this character's that makes an item (see byItem), or nil.
function Chains.RecipeFor(itemID)
	if not byItem then build() end
	return byItem[itemID]
end

-- What crafting one of an item costs, or nil when you don't know its recipe or
-- one of its materials has no price.
function Chains.CraftCost(itemID)
	local recipe = Chains.RecipeFor(itemID)
	if not recipe or working[itemID] then return end
	working[itemID] = true
	local total = 0
	for _, material in ipairs(recipe.materials) do
		-- Priced the same way, so its own crafted materials count at their cost too.
		local price = ns.Prices.Material(material.itemID)
		if not price then
			working[itemID] = nil
			return
		end
		total = total + price * material.qty
	end
	working[itemID] = nil
	return total / recipe.made
end

-- What crafting one of an item costs when the crafting strategy crafts it, or nil
-- when it buys it. Craft myself crafts whatever it can price; Cheapest way
-- only crafts what costs less to craft than to buy, or can't be bought. Both skip
-- cooldown-locked recipes unless "Use cooldown crafts for materials" is on.
function Chains.Cost(itemID)
	if not Chains.Active() then return end
	local recipe = Chains.RecipeFor(itemID)
	if not recipe then return end
	if recipe.cooldown and not ns.db.chainCooldowns then return end
	local cost = Chains.CraftCost(itemID)
	if not cost or legacyStrategy() == "craft" then return cost end
	local buy = ns.Prices.Buy(itemID)
	if not buy or cost < buy then return cost end
end

-- The recipe that makes an item when the crafting strategy crafts it (see
-- Chains.Cost), or nil when it buys it. Craft myself also crafts what it can't
-- price (still skipping cooldown recipes unless "Use cooldown crafts for materials" is on).
function Chains.Crafted(itemID)
	if not Chains.Active() then return end
	local recipe = Chains.RecipeFor(itemID)
	if not recipe then return end
	if recipe.cooldown and not ns.db.chainCooldowns then return end
	if legacyStrategy() == "craft" or Chains.Cost(itemID) then return recipe end
end

-- What to buy for `needs` ({ counts = itemIDs that fill it, itemID = the one to
-- buy, qty } ...), crafting what you can: { { itemID, qty } ... }. What you own
-- counts once, at every step down; a crafted material you're short of becomes
-- enough crafts of it for what's missing. When `bankCount` is given (WoW Forever,
-- where crafting only pulls from bags), banked stock is added as-is without
-- recursing into its recipe.
function Chains.Missing(needs, owned, bankCount, used, bankUsed)
	used, bankUsed = used or {}, bankUsed or {}
	local list, byID = {}, {}
	local function buy(itemID, qty)
		local entry = byID[itemID]
		if not entry then
			entry = { itemID = itemID, qty = 0 }
			byID[itemID] = entry
			list[#list + 1] = entry
		end
		entry.qty = entry.qty + qty
	end
	local function need(counts, itemID, qty, depth)
		for _, id in ipairs(counts) do
			local take = math.min(math.max(owned(id) - (used[id] or 0), 0), qty)
			used[id] = (used[id] or 0) + take
			qty = qty - take
		end
		if qty <= 0 then return end
		if bankCount then
			for _, id in ipairs(counts) do
				local takeBank = math.min(math.max(bankCount(id) - (bankUsed[id] or 0), 0), qty)
				if takeBank > 0 then
					bankUsed[id] = (bankUsed[id] or 0) + takeBank
					buy(id, takeBank)
					qty = qty - takeBank
				end
				if qty <= 0 then return end
			end
		end
		local recipe = depth < MAX_DEPTH and Chains.Crafted(itemID)
		if not recipe then return buy(itemID, qty) end
		local crafts = math.ceil(qty / recipe.madeAtLeast)
		for _, material in ipairs(recipe.materials) do
			need({ material.itemID }, material.itemID, material.qty * crafts, depth + 1)
		end
	end
	for _, entry in ipairs(needs) do need(entry.counts, entry.itemID, entry.qty, 0) end
	return list
end
