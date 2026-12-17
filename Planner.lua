-- Craftonomics: which material qualities a patron order should use, for the
-- Patron order list: the cheapest ones that still meet the order's minimum
-- quality. "Cheapest" counts what you own at what it would sell for, so a rank
-- you have only loses to a cheaper one when buying that really comes out ahead.
-- Also, for the recipe on the crafting page, the ones the crafting strategy picks
-- (see ns.STRATEGIES).
local _, ns = ...

local format = string.format

local Planner = {}
ns.Planner = Planner

-- Most quality mixes tried for one order (5 slots of 3 qualities). Past that,
-- only the top qualities are tried.
local MAX_MIXES = 243
-- Cost given to a material with no price, so mixes with it are tried last.
local UNPRICED = 1e12
-- Milliseconds the crafting page's plan may spend asking the game in one frame. A
-- recipe with more mixes than that is worked out over the next frames.
local PLAN_BUDGET_MS = 5

-- orderID -> plan, until the order list changes.
local plans = {}
-- The crafting page's plan, and what it was made for (see Planner.ForCraft).
local craftPlan, craftPlanKey
-- recipeID -> concentration currencyID seen from the game, so craftPlanKey tracks remaining concentration.
local concCurrencyByRecipe = {}
-- What the game predicted for each mix of qualities. What you own doesn't change
-- that, so it outlasts the plans: until your skill changes (see skillKey) or the
-- form's other slots do. context -> mix (see mixKey) -> { quality, concentration,
-- currencyID }, or false when the game couldn't say.
local predictions = {}

-- For testing (/craftonomics testquality <rank>): treat every patron order as
-- needing at least this rank. Not saved; a /reload turns it off.
Planner.testMinQuality = nil

-- For testing (/craftonomics testconcentration <amount>): pretend you have this much
-- concentration. Not saved; a /reload turns it off.
Planner.testConcentration = nil

function Planner.SetTestMinQuality(rank)
	Planner.testMinQuality = rank
	wipe(plans)
end

function Planner.Reset()
	wipe(plans)
	craftPlan, craftPlanKey = nil, nil
end

-- Your skill in the recipe's profession, gear and buffs included, as text: the
-- game's answers change with it.
local function skillKey(recipeID)
	local info = C_TradeSkillUI.GetProfessionInfoByRecipeID(recipeID)
	return info and format("%d+%d", info.skillLevel or 0, info.skillModifier or 0) or "?"
end

-- The predictions kept for a context (see predictions).
local function predictionsFor(context)
	local list = predictions[context]
	if not list then
		list = {}
		predictions[context] = list
	end
	return list
end

-- A mix as text: the itemID it picks in each slot.
local function mixKey(slots, mix)
	local parts = {}
	for i, entry in ipairs(slots) do parts[i] = entry.options[mix[i]].itemID end
	return table.concat(parts, ",")
end

-- The slots you fill that come in several qualities:
-- { slotIndex, qty, options = { { itemID, full, cost, buy, quality } ... } cheapest first },
-- where full is that quality's price for the slot, cost what using it really
-- costs you, and buy the gold you'd spend on it.
local function qualitySlots(schematic, provided)
	local list = {}
	for slotIndex, slot in ipairs(schematic.reagentSlotSchematics) do
		if slot.required and not provided[slotIndex] and ns.Blizzard.IsQualitySlot(slot)
			and slot.dataSlotType == Enum.TradeskillSlotDataType.ModifiedReagent then
			local options = {}
			for _, reagent in ipairs(slot.reagents) do
				if reagent.itemID then
					local price = ns.Prices.Material(reagent.itemID)
					options[#options + 1] = {
						itemID = reagent.itemID,
						full = price and price * slot.quantityRequired or UNPRICED,
						pricedFull = price and price * slot.quantityRequired or 0,
						unpriced = price == nil,
						cost = ns.Model.EffectiveCost(reagent.itemID, slot.quantityRequired) or UNPRICED,
						buy = ns.Model.BuyCost(reagent.itemID, slot.quantityRequired) or UNPRICED,
						quality = C_TradeSkillUI.GetItemReagentQualityByItemInfo(reagent.itemID) or 0,
					}
				end
			end
			table.sort(options, function(a, b) return a.cost < b.cost end)
			if #options > 0 then
				list[#list + 1] = { slotIndex = slotIndex, dataSlotIndex = slot.dataSlotIndex, qty = slot.quantityRequired, options = options }
			end
		end
	end
	return list
end

-- Every mix of qualities (mix[i] = option picked for slots[i]), cheapest first,
-- or only the top qualities when there are more than `maxMixes` (default
-- MAX_MIXES) to try. With `byBuy`, the ones that need the least gold spent come
-- first (what you own is free), then the cheapest.
local function mixesOf(slots, maxMixes, byBuy)
	local count = 1
	for _, entry in ipairs(slots) do count = count * #entry.options end
	if count > (maxMixes or MAX_MIXES) then
		local top = { cost = 0, buy = 0, full = 0, pricedFull = 0, unpriced = false }
		for i, entry in ipairs(slots) do
			local best = 1
			for o, option in ipairs(entry.options) do
				if option.quality > entry.options[best].quality then best = o end
			end
			top[i] = best
			local opt = entry.options[best]
			top.cost = top.cost + opt.cost
			top.buy = top.buy + opt.buy
			top.full = top.full + opt.full
			top.pricedFull = top.pricedFull + (opt.pricedFull or 0)
			if opt.unpriced then top.unpriced = true end
		end
		return { top }
	end

	local mixes = { { cost = 0, buy = 0, full = 0, pricedFull = 0, unpriced = false } }
	for i, entry in ipairs(slots) do
		local grown = {}
		for _, mix in ipairs(mixes) do
			for o, option in ipairs(entry.options) do
				local nextMix = {
					cost = mix.cost + option.cost,
					buy = mix.buy + option.buy,
					full = mix.full + option.full,
					pricedFull = mix.pricedFull + (option.pricedFull or 0),
					unpriced = mix.unpriced or option.unpriced or false,
				}
				for j = 1, i - 1 do nextMix[j] = mix[j] end
				nextMix[i] = o
				grown[#grown + 1] = nextMix
			end
		end
		mixes = grown
	end
	table.sort(mixes, function(a, b)
		if byBuy and a.buy ~= b.buy then return a.buy < b.buy end
		return a.cost < b.cost
	end)
	return mixes
end
Planner.QualitySlots, Planner.Mixes = qualitySlots, mixesOf

-- The quality the game predicts for a mix, with what the customer provides, and
-- the concentration that would lift it one rank.
local function predict(order, schematic, slots, mix)
	local reagents = {}
	for _, provided in ipairs(order.reagents or {}) do
		local slot = schematic.reagentSlotSchematics[provided.slotIndex]
		if slot and slot.dataSlotType == Enum.TradeskillSlotDataType.ModifiedReagent and provided.reagentInfo then
			reagents[#reagents + 1] = provided.reagentInfo
		end
	end
	for i, entry in ipairs(slots) do
		local option = entry.options[mix[i]]
		reagents[#reagents + 1] = { reagent = { itemID = option.itemID }, dataSlotIndex = entry.dataSlotIndex, quantity = entry.qty }
	end
	local ok, info = pcall(C_TradeSkillUI.GetCraftingOperationInfo, order.spellID, reagents, nil, false)
	if ok and info and info.craftingQuality then
		return info.craftingQuality, info.concentrationCost or 0, info.concentrationCurrencyID
	end
end

-- A plan's picks: overrides (slotIndex -> itemID) for pricing and shopping, and
-- the list { itemID, qty } for tooltips.
local function picksOf(slots, mix)
	local overrides, picks = {}, {}
	for i, entry in ipairs(slots) do
		local itemID = entry.options[mix[i]].itemID
		overrides[entry.slotIndex] = itemID
		picks[#picks + 1] = { itemID = itemID, qty = entry.qty }
	end
	return overrides, picks
end

-- For "Most gold per point" (see ns.CONCENTRATION_STRATEGIES): whether making `profit`
-- for `points` of concentration beats `otherProfit` for `otherPoints`. A profit
-- always beats a loss, and of two losses the smaller one wins: a loss earns
-- nothing per point.
local function earnsMore(profit, points, otherProfit, otherPoints)
	if (profit > 0) ~= (otherProfit > 0) then return profit > 0 end
	if profit <= 0 then return profit > otherProfit end
	if (points <= 0) ~= (otherPoints <= 0) then return points <= 0 end
	if points <= 0 then return profit > otherProfit end
	return profit / points > otherProfit / otherPoints
end
Planner.EarnsMore = earnsMore

-- What any mix makes, from `model`: the same craft or order priced with one mix
-- (`mix`). Between mixes only what their materials cost at full price differs, as
-- the panel counts profit, less the share of it resourcefulness gives back when
-- procs count. Returns a function: mix -> profit.
local function earnings(model, mix)
	local procs = ns.db.countProcs and model.expected and model.procs
	local kept = procs and 1 - procs.chances.resourcefulness * procs.savedShare or 1
	local profit = ns.Model.Shown(model)
	local baseFull = mix.pricedFull or mix.full or 0
	return function(other)
		local otherFull = other.pricedFull or other.full or 0
		return profit + (baseFull - otherFull) * kept
	end
end

-- Shares out your concentration among the listed orders that need it to reach
-- their minimum quality, in the order the option sets: "profit" (most gold per
-- concentration point first, orders that lose gold last), "knowledge" (most
-- knowledge per point first, then by profit) or "none" (no order gets any).
-- Orders left without enough get row.noConcentration. Returns { have, used }, or
-- nil when no order needs any or none is spent.
function Planner.SpendConcentration(rows, mode)
	local needing, currencyID = {}, nil
	for _, row in ipairs(rows) do
		row.noConcentration = nil
		local plan = row.plan
		if plan and plan.concentration and not plan.unreachable then
			needing[#needing + 1] = row
			currencyID = currencyID or plan.currencyID
			if mode == "none" then row.noConcentration = true end
		end
	end
	if #needing == 0 or mode == "none" then return end
	local info = currencyID and C_CurrencyInfo.GetCurrencyInfo(currencyID)
	local have = Planner.testConcentration or info and info.quantity
	if not have then return end

	local function perPoint(row, amount) return amount / row.plan.concentration end
	table.sort(needing, function(a, b)
		if mode == "knowledge" then
			local aKnow, bKnow = perPoint(a, a.model.knowledge or 0), perPoint(b, b.model.knowledge or 0)
			if aKnow ~= bKnow then return aKnow > bKnow end
		end
		local aProfit, bProfit = ns.Model.Shown(a.model), ns.Model.Shown(b.model)
		local aGain, bGain = aProfit > 0, bProfit > 0
		if aGain ~= bGain then return aGain end
		return perPoint(a, aProfit) > perPoint(b, bProfit)
	end)

	local left = have
	for _, row in ipairs(needing) do
		if row.plan.concentration <= left then
			left = left - row.plan.concentration
		else
			row.noConcentration = true
		end
	end
	return { have = have, used = have - left }
end

-- Which qualities a patron order should use, or nil when there's nothing to pick
-- (or the game can't predict the quality):
--   { overrides, picks }                             no minimum: the cheapest of each
--   { minQuality, overrides, picks }                 cheapest mix that reaches the minimum
--   { minQuality, overrides, picks, concentration }  only reached with concentration:
--                                                    the cheapest mix that does it, or by the
--                                                    concentration strategy, the mix that takes
--                                                    the least (the cheapest of those) or earns
--                                                    the most gold per point
--   { minQuality, overrides, picks, unreachable }    not even the top qualities reach it
-- With "Patron materials" set to Use what I own, "cheapest" means the least gold
-- spent (what you own is free), then the cheapest. With "Reach the minimum with"
-- set to Concentration, a mix that needs concentration wins over a dearer one that
-- doesn't, which is kept as the plan's `fallback` (same shape, no concentration)
-- for when there's no concentration for it.
function Planner.ForOrder(order, schematic, provided)
	if order.isRecraft then return end
	local cached = plans[order.orderID]
	if cached ~= nil then return cached or nil end

	local slots = qualitySlots(schematic, provided)
	local byBuy = ns.db.patronMaterials == "owned"
	local minQuality = order.minQuality or 0
	if Planner.testMinQuality then minQuality = math.max(minQuality, Planner.testMinQuality) end
	if minQuality <= 1 or not schematic.hasCraftingOperationInfo then
		-- Any quality will do, so each slot takes its cheapest, or with Use what
		-- I own, the one that needs the least bought (the cheapest of those).
		local plan = false
		if #slots > 0 then
			local mix = {}
			for i, entry in ipairs(slots) do
				mix[i] = 1
				if byBuy then
					for o, option in ipairs(entry.options) do
						if option.buy < entry.options[mix[i]].buy then mix[i] = o end
					end
				end
			end
			plan = {}
			plan.overrides, plan.picks = picksOf(slots, mix)
		end
		plans[order.orderID] = plan
		return plan or nil
	end

	local mixes = mixesOf(slots, nil, byBuy)
	local goal = ns.OptimizesFor()
	local known = predictionsFor(format("order:%s:%s", tostring(order.orderID), skillKey(order.spellID)))
	local plan, withConcentration, predicted, best
	-- Whether a mix that needs `concentration` beats `found`, the one kept so far.
	-- Mixes come cheapest first, so a later one only wins on what the option goes for.
	local profitOf -- "gold": what a mix makes (see earnings), priced when two are first compared
	local function beats(mix, concentration, found)
		if goal == "gold" then
			profitOf = profitOf or earnings(ns.Model.Order({ order = order, schematic = schematic, provided = provided,
				overrides = (picksOf(slots, found.mix)) }), found.mix)
			return earnsMore(profitOf(mix), concentration, profitOf(found.mix), found.concentration)
		end
		return goal == "least" and concentration < found.concentration
	end
	for _, mix in ipairs(mixes) do
		local key = mixKey(slots, mix)
		local found = known[key]
		if found == nil then
			local quality, cost, currencyID = predict(order, schematic, slots, mix)
			found = quality and { quality, cost, currencyID } or false
			known[key] = found
		end
		local quality, cost, currencyID
		if found then quality, cost, currencyID = found[1], found[2], found[3] end
		if quality then
			predicted = true
			if quality >= minQuality then
				plan = { mix = mix }
				break
			end
			if quality + 1 >= minQuality and cost > 0
				and (not withConcentration or beats(mix, cost, withConcentration)) then
				withConcentration = { mix = mix, concentration = cost, currencyID = currencyID }
			end
			if not best or quality > best.quality then best = { mix = mix, quality = quality } end
		end
	end

	if not predicted then
		plans[order.orderID] = false
		return
	end
	-- `plan` is the first mix that gets there without concentration. Mixes before
	-- it are cheaper (or need less bought), so a concentration one among them
	-- wins with Concentration first, keeping `plan` to fall back on.
	local fallback
	if ns.db.patronReach == "concentration" and withConcentration then
		plan, fallback = withConcentration, plan
	end
	plan = plan or withConcentration or { mix = best.mix, unreachable = true }
	plan.minQuality = minQuality
	plan.overrides, plan.picks = picksOf(slots, plan.mix)
	plan.mix = nil
	if fallback then
		fallback.minQuality = minQuality
		fallback.overrides, fallback.picks = picksOf(slots, fallback.mix)
		fallback.mix = nil
		plan.fallback = fallback
	end
	plans[order.orderID] = plan
	return plan
end

-- What the game's answers for a crafting page plan depend on: the recipe, your
-- skill, its concentration, the item being recrafted (a recraft needs fewer
-- materials and starts from that item, so it can't share a craft's answers), and
-- what's in the slots the plan doesn't pick (optional and finishing reagents can
-- change the rank).
local function craftContext(recipeID, schematic, transaction, slots, concentrating)
	local recraft = transaction.IsRecraft and transaction:IsRecraft() or false
	local parts = { "craft", recipeID, skillKey(recipeID), tostring(concentrating),
		-- In parentheses: with no item to recraft, it returns nothing, not nil.
		tostring(recraft), tostring((transaction:GetAllocationItemGUID())) }
	local picked = {}
	for _, entry in ipairs(slots) do picked[entry.slotIndex] = true end
	for slotIndex in ipairs(schematic.reagentSlotSchematics) do
		if not picked[slotIndex] then
			for _, pick in ipairs(ns.Blizzard.Allocated(transaction, slotIndex)) do
				parts[#parts + 1] = format("%d=%dx%d", slotIndex, pick.itemID, pick.qty)
			end
		end
	end
	return table.concat(parts, ":")
end

-- What a craft at each rank sells for: `sales` (rank -> the item's price) capped
-- at what better ranks sell for (see Prices.CapRanks), times the average amount
-- a craft makes, after the AH cut, expected deposit (when enabled), and vendor
-- floor (when `outputs` has rank -> { link, itemID }). Also rank -> the rank
-- that set a cap, and rank -> NetProceeds details.
function Planner.RankPrices(sales, maxRank, schematic, outputs)
	local capped, cappedBy = ns.Prices.CapRanks(sales, maxRank)
	local qtyMin, qtyMax = schematic.quantityMin or 1, schematic.quantityMax or 1
	local made = (qtyMin + qtyMax) / 2
	local keep = ns.db.ahCut and (1 - ns.AH_CUT) or 1
	local perCraft, details = {}, {}
	for rank, price in pairs(capped) do
		local out = outputs and outputs[rank]
		if out and ns.Prices.NetProceeds then
			local net, info = ns.Prices.NetProceeds(out.link, out.itemID, price, made)
			perCraft[rank], details[rank] = net, info
		else
			perCraft[rank] = price * made * keep
		end
	end
	if outputs and ns.Prices.NetProceeds then
		local checkDE = ns.db and ns.db.disenchantFloor == true
		for rank, out in pairs(outputs) do
			if perCraft[rank] == nil then
				local isBoP = ns.Prices.IsBindOnPickup and ns.Prices.IsBindOnPickup(out.link, out.itemID) or false
				if isBoP or checkDE then
					local net, info = ns.Prices.NetProceeds(out.link, out.itemID, nil, made, isBoP)
					if net and info then perCraft[rank], details[rank] = net, info end
				end
			end
		end
	end
	return perCraft, cappedBy, details
end

-- Picking one of `options` ({ cost, quality } each, cost being what its materials
-- really cost you) to craft. Each returns nil without options.

-- The highest rank they reach, the cheapest way. A lower rank is never the one to
-- make when a better one is in reach: buyers want the best, whatever a lower rank
-- happens to be listed at.
function Planner.HighestRank(options)
	local best
	for _, option in ipairs(options) do
		if option.quality and (not best or option.quality > best.quality
			or (option.quality == best.quality and option.cost < best.cost)) then
			best = option
		end
	end
	return best
end

-- Whether `a` beats `b` for Planner.FromOwned.
local function ownedBeats(a, b)
	if not a.short ~= not b.short then return not a.short end
	if a.quality ~= b.quality then return a.quality > b.quality end
	if a.buy ~= b.buy then return a.buy < b.buy end
	return a.cost < b.cost
end

-- The highest rank you own everything for (`short` says you don't), even below
-- what you could reach by buying. Short for all of them: the highest rank they
-- reach. Either way spending the least on what you don't own (`buy`), then the
-- cheapest way.
function Planner.FromOwned(options)
	local best
	for _, option in ipairs(options) do
		if option.quality and (not best or ownedBeats(option, best)) then best = option end
	end
	return best
end

-- The cheapest, the higher rank on a tie.
function Planner.Cheapest(options)
	local best
	for _, option in ipairs(options) do
		if option.quality and (not best or option.cost < best.cost
			or (option.cost == best.cost and option.quality > best.quality)) then
			best = option
		end
	end
	return best
end

-- The one the crafting strategy picks (ns.db.craftStrategy).
function Planner.Choose(options)
	if ns.db.craftStrategy == "cheapest" then return Planner.Cheapest(options) end
	if ns.db.craftStrategy == "owned" then return Planner.FromOwned(options) end
	return Planner.HighestRank(options)
end

local function haveConcentration(currencyID)
	if Planner.testConcentration ~= nil then return Planner.testConcentration end
	if not currencyID then return nil end
	local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(currencyID)
	return info and info.quantity or nil
end

local function wantsConcentration(transaction)
	if ns.Blizzard.IsConcentrating(transaction) then return true end
	return ns.AutoConcentrate ~= nil and ns.AutoConcentrate()
		and not (ns.Best and ns.Best.ManualConcOff and ns.Best.ManualConcOff())
end

-- The plan, or nil. Also true when this frame's share of asking the game
-- (PLAN_BUDGET_MS) ran out before every mix was asked about.
local function planCraft(ctx, slots, context, baseContext, concentrating)
	local recipeInfo, schematic, transaction = ctx.recipeInfo, ctx.schematic, ctx.transaction
	local function planOf(mix, quality, concentration, ways)
		local plan = { quality = quality, concentration = concentration, ways = ways }
		plan.overrides, plan.picks = picksOf(slots, mix)
		return plan
	end
	if not (schematic.hasCraftingOperationInfo and recipeInfo.qualityIDs) then
		-- The item has no ranks, so each slot takes its cheapest.
		local mix = {}
		for i = 1, #slots do mix[i] = 1 end
		return planOf(mix)
	end

	-- Each rank the mixes reach: its cheapest mix, or by the concentration strategy,
	-- the one that takes the least or earns the most gold per point, or with "Use
	-- what I own", the one that spends the least (mixes come cheapest first, so a
	-- later one only wins on those).
	local goal = ns.OptimizesFor()
	local ownedFirst = ns.db.craftStrategy == "owned"
	local cheapestOnly = ns.db.craftStrategy == "cheapest"
	-- "gold": rank -> what a mix that makes it earns (see earnings), priced when two are first compared.
	local profits = {}
	local function profitFor(quality, found)
		local profitOf = profits[quality]
		if not profitOf then
			profitOf = earnings(ns.Model.Craft({ recipeInfo = recipeInfo, schematic = schematic, transaction = transaction,
				isRecraft = ctx.isRecraft, overrides = (picksOf(slots, found.mix)), procs = true,
				concentrate = (found.concentration or 0) > 0 }), found.mix)
			profits[quality] = profitOf
		end
		return profitOf
	end
	local function beats(mix, quality, concentration, found)
		if ownedFirst and mix.buy ~= found.mix.buy then return mix.buy < found.mix.buy end
		if mix.unpriced ~= found.mix.unpriced then return not mix.unpriced end
		if concentrating and not cheapestOnly then
			local c, fc = concentration or 0, found.concentration or 0
			if goal == "gold" then
				local profitOf = profitFor(quality, found)
				local profit, foundProfit = profitOf(mix), profitOf(found.mix)
				if (c > 0) ~= (fc > 0) then
					-- With concentration active (either Concentrate checked or auto-concentrate),
					-- prefer a profitable concentration mix whenever it earns more gold than 0-conc.
					if c > 0 then
						return (profit > 0 and profit > foundProfit) or (foundProfit <= 0 and profit > foundProfit)
					else
						return (profit > 0 and profit >= foundProfit) or (foundProfit <= 0 and profit > foundProfit)
					end
				end
				if earnsMore(profit, c, foundProfit, fc) then return true end
				if earnsMore(foundProfit, fc, profit, c) then return false end
			elseif goal == "least" and c ~= fc then
				if (c == 0) ~= (fc == 0) then
					local profitOf = profitFor(quality, found)
					local profit, foundProfit = profitOf(mix), profitOf(found.mix)
					if (profit > 0) ~= (foundProfit > 0) then return profit > 0 end
					if profit <= 0 and foundProfit <= 0 and profit ~= foundProfit then return profit > foundProfit end
				end
				return c < fc
			elseif not goal and mix.cost == found.mix.cost and c ~= fc then
				return c < fc
			end
		end
		return false
	end
	local known = predictionsFor(context)
	local deadline = debugprofilestop() + PLAN_BUDGET_MS
	local byQuality = {}
	local ways = {} -- rank -> how many mixes make it
	local waysByBuy = {} -- rank -> { buy -> count }, for "owned"
	local anyFallback = false
	for _, mix in ipairs(mixesOf(slots)) do
		local key = mixKey(slots, mix)
		local predicted = known[key]
		if predicted == nil then
			if debugprofilestop() > deadline then return nil, true end
			local overrides = picksOf(slots, mix)
			local quality, concentration, fellBack, currencyID = ns.Blizzard.PredictQuality(
				recipeInfo.recipeID, schematic, transaction, overrides, nil, concentrating)
			predicted = quality and { quality, concentration, currencyID } or false
			if fellBack then anyFallback = true else known[key] = predicted end
		end
		local quality, concentration, currencyID
		if predicted then quality, concentration, currencyID = predicted[1], predicted[2], predicted[3] end
		if currencyID then concCurrencyByRecipe[recipeInfo.recipeID] = currencyID end
		if concentrating and concentration and concentration > 0 then
			local have = haveConcentration(currencyID)
			if have ~= nil and have < concentration then
				-- Not enough concentration to craft this mix: fall back to its 0-concentration rank.
				local baseKnown = predictionsFor(baseContext)
				local basePred = baseKnown[key]
				if basePred == nil then
					if debugprofilestop() > deadline then return nil, true end
					local overrides = picksOf(slots, mix)
					local bq, _, bfb = ns.Blizzard.PredictQuality(recipeInfo.recipeID, schematic, transaction, overrides, nil, false)
					basePred = bq and { bq } or false
					if bfb then anyFallback = true else baseKnown[key] = basePred end
				end
				quality, concentration = basePred and basePred[1] or nil, nil
			end
		end
		if quality then
			ways[quality] = (ways[quality] or 0) + 1
			if ownedFirst then
				local forRank = waysByBuy[quality]
				if not forRank then
					forRank = {}
					waysByBuy[quality] = forRank
				end
				forRank[mix.buy] = (forRank[mix.buy] or 0) + 1
			end
			local found = byQuality[quality]
			if not found or beats(mix, quality, concentration, found) then
				byQuality[quality] = { mix = mix, cost = mix.cost, buy = mix.buy, short = mix.buy > 0, quality = quality,
					concentration = concentration }
			end
		end
	end
	if not next(byQuality) then return nil, false, anyFallback end

	-- The rank the crafting strategy picks.
	local options = {}
	for _, found in pairs(byQuality) do options[#options + 1] = found end
	local best = Planner.Choose(options)
	local rankWays = ownedFirst and waysByBuy[best.quality][best.buy] or ways[best.quality]
	return planOf(best.mix, best.quality, best.concentration, rankWays), false, anyFallback
end

-- Which qualities the recipe on the crafting page should use, with what's in the
-- form's other slots and concentration (when Blizzard's Concentrate is on, or the
-- concentration strategy auto-enables it): the rank the crafting strategy picks,
-- made the cheapest way (with concentration, by the concentration strategy).
-- { overrides, picks, quality, concentration, ways = how many mixes make that rank }, or nil. Also true while a recipe with many mixes is still being worked out: ask again
-- next frame.
function Planner.ForCraft(ctx)
	local recipeInfo, schematic, transaction = ctx.recipeInfo, ctx.schematic, ctx.transaction
	local slots = qualitySlots(schematic, {})
	if #slots == 0 then return end
	local wantConc = wantsConcentration(transaction)
	local context = craftContext(recipeInfo.recipeID, schematic, transaction, slots, wantConc)
	local baseContext = wantConc and craftContext(recipeInfo.recipeID, schematic, transaction, slots, false) or context
	local stratKey = ns.ConcentrationStrategy and ns.ConcentrationStrategy()[1] or tostring(ns.db.concentrationStrategy)
	local have = wantConc and haveConcentration(concCurrencyByRecipe[recipeInfo.recipeID]) or nil
	local key = format("%s:%s:%s:%s", context, stratKey, ns.db.craftStrategy, tostring(have))
	if key ~= craftPlanKey then
		local plan, pending, fellBack = planCraft(ctx, slots, context, baseContext, wantConc)
		if pending then return nil, true end
		if fellBack then return plan end
		have = wantConc and haveConcentration(concCurrencyByRecipe[recipeInfo.recipeID]) or nil
		key = format("%s:%s:%s:%s", context, stratKey, ns.db.craftStrategy, tostring(have))
		craftPlan, craftPlanKey = plan or false, key
	end
	return craftPlan or nil
end

-- Testing (/craftonomics testplan): prints every mix the crafting page's plan
-- tries, the rank and concentration the game predicts for each, what it makes
-- (and per concentration point), and the plan it picks. False when the crafting
-- page shows no recipe.
function Planner.Explain()
	local ctx = ns.Blizzard.ActivePage() == "craft" and ns.Blizzard.CraftContext()
	if not ctx then return false end
	local recipeInfo, schematic, transaction = ctx.recipeInfo, ctx.schematic, ctx.transaction
	local recipeID = recipeInfo.recipeID
	local function say(...) print("|cffffd100Craftonomics:|r " .. format(...)) end
	local function name(itemID)
		return format("%s (rank %s)", C_Item.GetItemNameByID(itemID) or itemID,
			tostring(C_TradeSkillUI.GetItemReagentQualityByItemInfo(itemID)))
	end
	local concentrating = ns.Blizzard.IsConcentrating(transaction)
	local wantConc = wantsConcentration(transaction)
	say("Recipe %d, recraft %s, item %s, concentrating %s (want %s), strategy %s, concentration strategy %s", recipeID,
		tostring(ctx.isRecraft), tostring((transaction:GetAllocationItemGUID())), tostring(concentrating),
		tostring(wantConc), tostring(ns.db.craftStrategy), tostring(ns.db.concentrationStrategy))
	for _, entry in ipairs(transaction:CreateCraftingReagentInfoTbl()) do
		local itemID = entry.reagent and entry.reagent.itemID
		say("  form: slot %s, %s x%s", tostring(entry.dataSlotIndex), itemID and name(itemID) or "?", tostring(entry.quantity))
	end
	local quality, concentration = ns.Blizzard.PredictQuality(recipeID, schematic, transaction, {})
	say("Form: rank %s, concentration %s", tostring(quality), tostring(concentration))

	local slots = qualitySlots(schematic, {})
	for _, mix in ipairs(mixesOf(slots)) do
		local overrides = picksOf(slots, mix)
		local names = {}
		for i, entry in ipairs(slots) do names[i] = format("%dx %s", entry.qty, name(entry.options[mix[i]].itemID)) end
		quality, concentration = ns.Blizzard.PredictQuality(recipeID, schematic, transaction, overrides, nil, wantConc)
		-- The profit as the panel would show it, and what each concentration point earns.
		local profit = ns.Model.Shown(ns.Model.Craft({ recipeInfo = recipeInfo, schematic = schematic, transaction = transaction,
			isRecraft = ctx.isRecraft, overrides = overrides, procs = true, concentrate = (concentration or 0) > 0 })) / 10000
		local perPoint = concentration and concentration > 0 and format(", %.2fg per point", profit / concentration) or ""
		say("Mix: rank %s, concentration %s, cost %s, profit %.0fg%s: %s", tostring(quality), tostring(concentration),
			tostring(math.floor(mix.cost / 10000)), profit, perPoint, table.concat(names, ", "))
	end
	local plan = Planner.ForCraft(ctx)
	if not plan then return say("Plan: none") or true end
	local names = {}
	for _, pick in ipairs(plan.picks) do names[#names + 1] = format("%dx %s", pick.qty, name(pick.itemID)) end
	say("Plan: rank %s, concentration %s: %s", tostring(plan.quality), tostring(plan.concentration), table.concat(names, ", "))
	return true
end

-- Specializations and profession gear change the game's answers.
local events = CreateFrame("Frame")
events:RegisterEvent("TRAIT_CONFIG_UPDATED")
events:RegisterEvent("PROFESSION_EQUIPMENT_CHANGED")
events:SetScript("OnEvent", function()
	wipe(predictions)
	Planner.Reset()
end)
