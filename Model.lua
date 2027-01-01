-- Craftonomics: the math. Builds a plain table describing what the panel should
-- show for a craft or an order. No drawing here; Panel.lua draws these tables.
--
-- Model fields shared by both kinds:
--   kind          "craft" | "order"
--   key           recipeID or orderID (procs are matched against it)
--   recipeID
--   title
--   materials     see Model.Materials
--   missing       what's missing for one craft, see Model.Missing
--   missingFor    function(crafts) -> what's missing for that many crafts
--   listSource    who its materials are for on the shopping list (see Shopping.lua)
--   shoppable     there are materials you supply that the shopping list can buy
--   cost         what the listed materials cost (simulated ones included)
--   total         forecast profit; with nothing to sell, a loss of what the materials cost
--   realCost      what the materials in the form cost (procs use this)
--   realProfit    forecast profit with the form's materials, or nil while simulating
--   canSimulate   materials can be clicked for what-if qualities
--   simulating    some materials are what-if qualities
--   best          more profitable materials than the form's, or nil
--   notes         { estimated = bool, missing = count, [1..n] = extra notes }
--   procs         what multicraft and resourcefulness add on average (Procs.Expected);
--                 on orders resourcefulness only. Nil on recrafts
--   expected      profit with that counted
-- Orders also have:
--   provided      the basic materials the customer sent, { { itemID, qty, price } }
local _, ns = ...

local Model = {}
ns.Model = Model

-- The profit to show and rank by: with Count procs in profits on,
-- the expected profit.
function Model.Shown(model)
	return ns.db.countProcs and model.expected or model.total
end

-- The cheapest quality of a material, for slots the form leaves empty.
local function cheapestQuality(slot)
	local bestID, bestPrice
	for _, reagent in ipairs(slot.reagents) do
		if reagent.itemID then
			local price = ns.Prices.Material(reagent.itemID)
			if not bestID or (price and (not bestPrice or price < bestPrice)) then
				bestID, bestPrice = reagent.itemID, price
			end
		end
	end
	return bestID
end

-- What the form puts in a slot. Empty required slots (you don't own the
-- material yet) get the quality `fill` (slotIndex -> itemID) has for them, or the
-- cheapest one, marked as missing. (Model.Materials also lets `fill` swap out
-- what a slot holds.)
local function formPicks(slotIndex, slot, transaction, fill)
	local picks = ns.Blizzard.Allocated(transaction, slotIndex)
	if #picks == 0 and slot.required and slot.reagentType == Enum.CraftingReagentType.Basic then
		local itemID = fill and fill[slotIndex] or cheapestQuality(slot)
		if itemID then picks[1] = { itemID = itemID, qty = slot.quantityRequired, missing = true } end
	end
	return picks
end

-- The materials you supply:
--   { itemID, qty, price, estimated, simulated, slotIndex, slot, formItemID }
-- `provided` marks slots someone else fills (the customer, on an order).
-- `overrides` (slotIndex -> itemID) swaps in what-if qualities; `fill` (the same)
-- picks the quality of empty slots (see formPicks).
-- formItemID is what the form has in that slot, so a click can tell when it's
-- back to the real thing.
function Model.Materials(schematic, transaction, provided, overrides, fill)
	local list, byItem = {}, {}
	local function add(itemID, qty, slotIndex, slot, flag, formItemID)
		local entry = byItem[itemID]
		if not entry then
			entry = {
				itemID = itemID, qty = 0, price = ns.Prices.Material(itemID),
				estimated = flag == "missing", simulated = flag == "simulated",
				slotIndex = slotIndex, slot = slot, formItemID = formItemID,
			}
			byItem[itemID] = entry
			list[#list + 1] = entry
		end
		entry.qty = entry.qty + qty
	end

	for slotIndex, slot in ipairs(schematic.reagentSlotSchematics) do
		if not provided[slotIndex] then
			local picks = formPicks(slotIndex, slot, transaction, fill)
			-- A slot split over several qualities has no single "form" quality.
			local formItemID = #picks == 1 and picks[1].itemID or nil
			local override = overrides and overrides[slotIndex]
			-- `fill` can also swap out what the form holds (see shortFill).
			local swap = not override and fill and fill[slotIndex]
			if override then
				add(override, slot.quantityRequired, slotIndex, slot, "simulated", formItemID)
			elseif swap and not (#picks == 1 and picks[1].itemID == swap) then
				add(swap, slot.quantityRequired, slotIndex, slot, "missing", formItemID)
			else
				for _, pick in ipairs(picks) do
					add(pick.itemID, pick.qty, slotIndex, slot, pick.missing and "missing" or nil, formItemID)
				end
			end
		end
	end
	return list
end

-- How many of an item you have where crafting takes it from: bags, bank,
-- warband bank.
local function owned(itemID)
	return C_Item.GetItemCount(itemID, true, false, true, true) or 0
end
Model.Owned = owned

-- Whether crafting takes materials out of your bank. Not on WoW Forever: there
-- it only takes what's in your bags, and the rest has to be fetched first.
Model.CRAFTS_FROM_BANK = ns.QUALITY_CRAFTING

-- How many of an item are in your bags, and how many more you have elsewhere
-- (your bank).
function Model.InBags(itemID)
	local bags = C_Item.GetItemCount(itemID) or 0
	return bags, math.max(owned(itemID) - bags, 0)
end

-- What using `qty` of a material really costs you, or nil without a price. What
-- you'd buy costs its price; what you already own costs what you'd get selling it
-- instead (after the auction house cut, when that option is on).
function Model.EffectiveCost(itemID, qty)
	local price = ns.Prices.Material(itemID)
	if not price then return end
	local own = math.min(owned(itemID), qty)
	local keep = ns.db.ahCut and (1 - ns.AH_CUT) or 1
	return own * price * keep + (qty - own) * price
end

-- The gold you'd spend on `qty` of a material, past what you own, or nil when
-- you'd have to buy some and it has no price.
function Model.BuyCost(itemID, qty)
	local missing = math.max(qty - owned(itemID), 0)
	if missing == 0 then return 0 end
	local price = ns.Prices.Material(itemID)
	return price and missing * price
end

-- For an order you have open: in each slot you fill from your bags, the rank that's
-- cheaper to buy than to use yours, and still meets the order's minimum quality.
-- slotIndex -> { itemID, saves, buyCost, ownValue }. Slots you've picked a quality
-- for, or that are missing, are left alone. With the Patron orders list's `plan`
-- for the order, only the rank it picks is suggested, so this never goes against
-- it (the concentration strategy can pick a dearer rank on purpose).
local function cheaperRanks(ctx, materials, picks, plan)
	local planned = plan and not plan.unreachable and plan.overrides or {}
	local order, schematic, transaction, recipeInfo = ctx.order, ctx.schematic, ctx.transaction, ctx.recipeInfo
	local minQuality = order.minQuality or 0
	local needsQuality = minQuality > 1
	if needsQuality and not (recipeInfo and recipeInfo.supportsQualities) then return {} end

	local inSlot = {}
	for _, material in ipairs(materials) do
		if material.slot and ns.Blizzard.IsQualitySlot(material.slot) then
			local list = inSlot[material.slotIndex] or {}
			list[#list + 1] = material
			inSlot[material.slotIndex] = list
		end
	end

	local found = {}
	for slotIndex, list in pairs(inSlot) do
		local skip, ownValue, usedIDs = false, 0, {}
		for _, material in ipairs(list) do
			if material.simulated or material.estimated then skip = true end
			local value = Model.EffectiveCost(material.itemID, material.qty)
			if not value then skip = true else ownValue = ownValue + value end
			usedIDs[material.itemID] = true
		end
		if not skip then
			local slot = list[1].slot
			for _, reagent in ipairs(slot.reagents) do
				local itemID = reagent.itemID
				local allowed = not planned[slotIndex] or planned[slotIndex] == itemID
				local buyCost = itemID and allowed and not usedIDs[itemID] and Model.EffectiveCost(itemID, slot.quantityRequired)
				local saves = buyCost and ownValue - buyCost
				if saves and saves > 0 and (not found[slotIndex] or saves > found[slotIndex].saves) then
					local meets = true
					if needsQuality then
						local overrides = {}
						for k, v in pairs(picks or {}) do overrides[k] = v end
						overrides[slotIndex] = itemID
						-- Without your skill boosters: the cheaper rank has to do it on its own.
						local quality = ns.Blizzard.PredictQuality(recipeInfo.recipeID, schematic, transaction, overrides, ctx.provided)
						meets = quality ~= nil and quality >= minQuality
					end
					if meets then
						found[slotIndex] = { itemID = itemID, saves = saves, buyCost = buyCost, ownValue = ownValue }
					end
				end
			end
		end
	end
	return found
end
Model.Owned = owned

-- What you're short of for several recipes at once: { { itemID, qty } ... }.
-- `jobs` is a list of { schematic, provided, overrides, crafts }. What you own
-- counts once across all of them, so two orders needing the same material don't
-- both count the same stack. Every quality you own counts toward a slot, as in
-- the form, and the cheapest quality is the one to buy. A what-if pick
-- (`overrides`) counts and buys only that quality.
-- With `stock` (itemID -> how many are left, filled in from your bags the first
-- time an item comes up), what this takes is left out of it for the next call,
-- so jobs worked out one at a time share what you own too.
function Model.MissingForAll(jobs, stock)
	-- One need per set of qualities that can fill a slot.
	local needs, byKey = {}, {}
	for _, job in ipairs(jobs) do
		for slotIndex, slot in ipairs(job.schematic.reagentSlotSchematics) do
			if slot.required and not job.provided[slotIndex] then
				local buyID = job.overrides and job.overrides[slotIndex]
				local counts = {}
				if buyID then
					counts[1] = buyID
				else
					for _, reagent in ipairs(slot.reagents) do
						if reagent.itemID then counts[#counts + 1] = reagent.itemID end
					end
					buyID = cheapestQuality(slot)
				end
				if buyID then
					local key = table.concat(counts, ",")
					local need = byKey[key]
					if not need then
						need = { counts = counts, itemID = buyID, qty = 0 }
						byKey[key] = need
						needs[#needs + 1] = need
					end
					need.qty = need.qty + slot.quantityRequired * (job.crafts or 1)
				end
			end
		end
	end

	local function inBagsOnly(id) return (Model.InBags(id)) end
	local function inBankOnly(id) return select(2, Model.InBags(id)) end

	-- Craft myself: what you can craft becomes its own materials.
	if ns.Chains.Active() then
		local chainUsed, chainBankUsed
		if stock then
			stock.chainUsed = stock.chainUsed or {}
			stock.chainBankUsed = stock.chainBankUsed or {}
			chainUsed, chainBankUsed = stock.chainUsed, stock.chainBankUsed
		end
		return Model.CRAFTS_FROM_BANK and ns.Chains.Missing(needs, owned, nil, chainUsed, chainBankUsed)
			or ns.Chains.Missing(needs, inBagsOnly, inBankOnly, chainUsed, chainBankUsed)
	end

	local available = Model.CRAFTS_FROM_BANK and owned or inBagsOnly
	stock = stock or {}
	local list, byItem = {}, {}
	for _, need in ipairs(needs) do
		local short = need.qty
		for _, itemID in ipairs(need.counts) do
			if short <= 0 then break end
			local left = stock[itemID]
			if left == nil then left = available(itemID) end
			local used = math.min(left, short)
			stock[itemID] = left - used
			short = short - used
		end
		if short > 0 then
			local entry = byItem[need.itemID]
			if not entry then
				entry = { itemID = need.itemID, qty = 0 }
				byItem[need.itemID] = entry
				list[#list + 1] = entry
			end
			entry.qty = entry.qty + short
		end
	end
	return list
end

-- What you're short of for `crafts` crafts (default 1) of one recipe.
function Model.Missing(schematic, provided, overrides, crafts)
	return Model.MissingForAll({ { schematic = schematic, provided = provided, overrides = overrides, crafts = crafts } })
end

-- Shopping fields of a model: what's missing for one craft, a function for any
-- number of crafts, and whether there's anything you supply that can be bought.
local function addShopping(model, schematic, provided, overrides)
	model.missing = Model.Missing(schematic, provided, overrides)
	model.missingFor = function(crafts) return Model.Missing(schematic, provided, overrides, crafts) end
	model.shoppable = false
	for slotIndex, slot in ipairs(schematic.reagentSlotSchematics) do
		if slot.required and not provided[slotIndex] and cheapestQuality(slot) then
			model.shoppable = true
			break
		end
	end
end

-- Total cost of a material list. With `notes`, also records missing materials
-- and ones without a price.
local function costOf(materials, notes)
	local cost = 0
	for _, material in ipairs(materials) do
		if material.price then
			cost = cost + material.price * material.qty
		elseif notes and not (ns.Prices and ns.Prices.IsBoundMaterial and ns.Prices.IsBoundMaterial(material.itemID)) then
			notes.missing = (notes.missing or 0) + 1
		end
		if notes and material.estimated then notes.estimated = true end
	end
	return cost
end

-- What the basic materials in a list (see Model.Materials) cost: the ones
-- resourcefulness can save.
function Model.BasicCost(materials)
	local cost = 0
	for _, material in ipairs(materials) do
		if material.price and material.slot and material.slot.reagentType == Enum.CraftingReagentType.Basic then
			cost = cost + material.price * material.qty
		end
	end
	return cost
end

-- The lowest auction house listing price for one item that doesn't lose gold
-- (after the 5% AH cut when `ahCut` is on, and `expectedDeposit` per craft when
-- subtracted). Returns the plain break-even price, and a second value counting
-- average multicraft and resourcefulness when `procs` adds any bonus. Nil when
-- `cost` or `made` isn't positive.
function Model.BreakEven(cost, made, ahCut, procs, expectedDeposit)
	if not (cost and cost > 0 and made and made > 0) then return end
	local keep = ahCut and (1 - ns.AH_CUT) or 1
	local dep = (expectedDeposit and expectedDeposit > 0) and expectedDeposit or 0
	local plain = (cost + dep) / (made * keep)
	if not (procs and procs.total and procs.total > 0) then return plain end
	local extra = (procs.chances and procs.chances.multicraft or 0) * (procs.extraPerItem or 0)
	local effectiveCost = math.max(cost - (procs.resourcefulness or 0), 0) + dep * (1 + extra)
	local withProcs = effectiveCost / (made * (1 + extra) * keep)
	return plain, withProcs
end

-- How an item binds when it can still be sold: not at all, when equipped or when used.
local SELLABLE_BINDS = { [0] = true, [2] = true, [3] = true }

-- Whether an item can be sold at all. False too while the game doesn't have the item yet.
local function canBeSold(link)
	local bind = select(14, C_Item.GetItemInfo(link))
	return bind ~= nil and SELLABLE_BINDS[bind] == true
end

-- The basic materials the customer sent for an order: { { itemID, qty, price } }.
-- Resourcefulness saves these too, and what it saves comes back to you.
local function providedBasics(order, schematic)
	local list = {}
	for _, sent in ipairs(order.reagents or {}) do
		local slot = schematic.reagentSlotSchematics[sent.slotIndex]
		local info = sent.reagentInfo
		local itemID = info and (info.reagent and info.reagent.itemID or info.itemID)
		if itemID and slot and slot.reagentType == Enum.CraftingReagentType.Basic then
			list[#list + 1] = { itemID = itemID, qty = info.quantity or slot.quantityRequired, price = ns.Prices.Material(itemID) }
		end
	end
	return list
end

-- The slots where the form holds another quality than the Patron orders list's
-- `plan` picks because you're short of the picked one (Blizzard tops it up with
-- what you have): slotIndex -> the picked itemID, or nil. They're priced and
-- bought at the picked quality, since that's what you'd craft once you've bought
-- it. Slots with a what-if pick are left alone.
local function shortFill(transaction, schematic, plan, picks)
	local fill
	for slotIndex, itemID in pairs(plan.overrides) do
		local inForm = ns.Blizzard.Allocated(transaction, slotIndex)
		local holds = #inForm == 1 and inForm[1].itemID == itemID
		if not picks[slotIndex] and #inForm > 0 and not holds
			and owned(itemID) < schematic.reagentSlotSchematics[slotIndex].quantityRequired then
			fill = fill or {}
			fill[slotIndex] = itemID
		end
	end
	return fill
end

-- Whether the form has something other than `overrides` (slotIndex -> itemID,
-- the full amount each) in those slots.
local function differsFromForm(schematic, transaction, overrides)
	for slotIndex, itemID in pairs(overrides) do
		local inForm = ns.Blizzard.Allocated(transaction, slotIndex)
		local qty = schematic.reagentSlotSchematics[slotIndex].quantityRequired
		if not (#inForm == 1 and inForm[1].itemID == itemID and inForm[1].qty == qty) then return true end
	end
	return false
end

-- For the recipe on the crafting page: the crafting strategy's materials (see
-- Same shape as bestMaterials below, plus fromQuality/toQuality when they make
-- another rank than the form; turns on concentration when the plan needs it.
local function bestCraftMaterials(ctx, model)
	local schematic, transaction = ctx.schematic, ctx.transaction
	local plan = ns.Planner.ForCraft(ctx)
	if not plan then return end
	local formIsConc = ns.Blizzard.IsConcentrating(transaction)
	local planConc = plan.concentration or 0
	local concentrate = planConc > 0 and not formIsConc
	if not (concentrate or differsFromForm(schematic, transaction, plan.overrides)) then return end

	local planned = Model.Craft({ recipeInfo = ctx.recipeInfo, schematic = schematic, transaction = transaction,
		isRecraft = ctx.isRecraft, overrides = plan.overrides, procs = ns.db.countProcs,
		concentrate = planConc > 0 })
	local formShown = model.realProfit
	if ns.db.countProcs and model.procs then
		local resRate = model.procs.chances and model.procs.savedShare
			and (model.procs.chances.resourcefulness * model.procs.savedShare) or 0
		formShown = model.realProfit + model.procs.total + (model.realCost - model.cost) * resRate
	end
	local plannedShown = Model.Shown(planned)
	-- With no sale price, both are a loss of what the materials cost: the gain is what they save.
	local gain = plannedShown - formShown
	-- Worth it even when it costs more, if it makes a better rank than the form.
	local formQuality = plan.quality and ns.Blizzard.PredictQuality(ctx.recipeInfo.recipeID, schematic, transaction, {})
	local otherRank = formQuality and plan.quality ~= formQuality
	local betterRank = otherRank and plan.quality > formQuality
	-- Or, with a concentration strategy that picks for it, when it takes less than the form does.
	local formConc = formIsConc
		and (ns.Blizzard.FormConcentrationCost(ctx.recipeInfo.recipeID, schematic, transaction) or 0) or 0
	local savesConcentration = ns.db.craftStrategy ~= "cheapest" and ns.OptimizesFor() and formConc > planConc
		and (planConc > 0 or plannedShown > 0 or formShown <= 0)
	-- Or, with "Use what I own", whatever it's worth: spending less is the point.
	local usesOwned = ns.db.craftStrategy == "owned"
	-- Or, with "Cheapest materials", whenever the planned materials cost less than the form's.
	local savesCost = ns.db.craftStrategy == "cheapest" and planned.cost < model.realCost
	if gain <= 0 and not betterRank and not savesConcentration and not usesOwned and not savesCost then return end
	return { picks = plan.overrides, list = plan.picks, concentrate = concentrate, concentration = plan.concentration,
		savesConcentration = savesConcentration and true or false, usesOwned = usesOwned, savesCost = savesCost, gain = gain,
		fromQuality = otherRank and formQuality or nil, toQuality = otherRank and plan.quality or nil }
end

-- What the item at `quality` sells for, capped at what any better rank sells for
-- (see Prices.CapRanks). Also the rank that set the cap, when it did, and the
-- price before the cap.
local function cappedSale(ctx, link, itemID, quality)
	local price = ns.Prices.Sale(link, itemID)
	local qualityIDs = ctx.recipeInfo.qualityIDs
	if not (price and quality and qualityIDs) then return price end
	local sales = { [quality] = price }
	for rank = quality + 1, #qualityIDs do
		local higherLink, higherID = ns.Blizzard.OutputAtQuality(ctx.recipeInfo, ctx.transaction, rank)
		sales[rank] = higherLink and ns.Prices.Sale(higherLink, higherID)
	end
	local capped, cappedBy = ns.Prices.CapRanks(sales, #qualityIDs)
	return capped[quality], cappedBy[quality], price
end

-- The note for a sale price a better rank capped.
function Model.CappedNote(recipeID, rank, listed)
	local icon = ns.Blizzard.ItemQualityMarkup(recipeID, rank) or ("rank " .. rank)
	return string.format("Priced as %s sells: this rank is listed at %s, but the better rank sells for less.",
		icon, ns.Format.Money(listed))
end

-- The crafting strategy's quality (see Planner.ForCraft) for each of the form's
-- empty slots that `picks` (what-if qualities) doesn't set: slotIndex -> itemID,
-- or nil when there are none. So a craft you're still missing materials for is
-- priced, and shopped for, as the strategy would craft it.
local function strategyFill(transaction, plan, picks)
	if not plan then return end
	local fill
	for slotIndex, itemID in pairs(plan.overrides) do
		if not picks[slotIndex] and #ns.Blizzard.Allocated(transaction, slotIndex) == 0 then
			fill = fill or {}
			fill[slotIndex] = itemID
		end
	end
	return fill
end

-- `a` with `b` laid over it, as a new table.
local function merged(a, b)
	local result = {}
	for k, v in pairs(a or {}) do result[k] = v end
	for k, v in pairs(b or {}) do result[k] = v end
	return result
end

-- Model.Materials for a craft: with `scroll`, also the vellum it goes on, which
-- isn't one of the recipe's slots.
local function craftMaterials(scroll, ...)
	local list = Model.Materials(...)
	if scroll then list[#list + 1] = { itemID = ns.VELLUM_ITEM, qty = 1, price = ns.Prices.Material(ns.VELLUM_ITEM) } end
	return list
end

-- What concentration does for the craft the game described in `info`, or nil when
-- it does nothing: { points, on, short = you have too little, have = how much you
-- have, icon = the currency's, quality = the rank it would lift this to, gain =
-- what that rank adds per craft }. No `quality` or `gain` while it's on, since the
-- craft already counts it.
local function concentrationOf(ctx, info, quality, model, sold)
	local points = info and info.concentrationCost or 0
	if points <= 0 then return end
	local on = ns.Blizzard.IsConcentrating(ctx.transaction)
	local qualityIDs = ctx.recipeInfo.qualityIDs
	if not on and not (quality and qualityIDs and quality < #qualityIDs) then return end
	local currency = info.concentrationCurrencyID and C_CurrencyInfo.GetCurrencyInfo(info.concentrationCurrencyID)
	local found = { points = points, on = on, short = currency ~= nil and currency.quantity < points,
		have = currency and currency.quantity, icon = currency and currency.iconFileID }
	if on then return found end

	found.quality = quality + 1
	local output = model.output
	local link, itemID = ns.Blizzard.OutputAtQuality(ctx.recipeInfo, ctx.transaction, found.quality)
	local price = link and output and output.sale and cappedSale(ctx, link, itemID, found.quality)
	if price then
		local made = ((sold.quantityMin or 1) + (sold.quantityMax or 1)) / 2
		local nextNet = ns.Prices.NetProceeds and ns.Prices.NetProceeds(link, itemID, price, made)
		local currentNet = output.net or (output.sale - (output.ahCut or 0) - (output.expectedDeposit or 0))
		local gain
		if nextNet then
			gain = nextNet - currentNet
		else
			local keep = ns.db.ahCut and (1 - ns.AH_CUT) or 1
			gain = price * made * keep - currentNet
		end
		if gain > 0 then found.gain = gain end
	end
	return found
end

-- The recipe selected on the crafting page. With ctx.overrides (slotIndex ->
-- itemID), prices those qualities instead of the form's, for comparing; with
-- ctx.procs too, counting what procs add like the form's own model. Nil and
-- true while the crafting strategy's plan is still being worked out (see
-- Planner.ForCraft).
function Model.Craft(ctx)
	local recipeInfo, schematic, transaction = ctx.recipeInfo, ctx.schematic, ctx.transaction
	local planning = ctx.overrides ~= nil
	local simulating = not planning and ns.Simulation.UseFor("craft:" .. recipeInfo.recipeID)
	local picks = planning and ctx.overrides or ns.Simulation.picks
	local isLegacy = (ns.IsLegacyRecipe and ns.IsLegacyRecipe(recipeInfo.recipeID, schematic, recipeInfo))
		or not ns.QUALITY_CRAFTING
	local notes = {}
	local model = {
		kind = "craft",
		key = recipeInfo.recipeID,
		recipeID = recipeInfo.recipeID,
		title = schematic.name or "Craft",
		icon = schematic.icon,
		canSimulate = not isLegacy,
		simulating = simulating,
		concentrating = ns.Blizzard.IsConcentrating(transaction), -- Concentrate is on in the form
		hasQualities = schematic.hasCraftingOperationInfo == true and recipeInfo.qualityIDs ~= nil and #recipeInfo.qualityIDs > 1,
		isLegacy = isLegacy,
		notes = notes,
	}

	-- What the crafting strategy would craft; its qualities fill the empty slots.
	local plan
	if not planning then
		local pending
		plan, pending = ns.Planner.ForCraft(ctx)
		if pending then return nil, true end
	end
	-- How many material mixes make the rank it picked: with one, or none to pick
	-- from, the concentration strategy has nothing to choose between.
	model.ways = plan and plan.ways or 0
	local fill = strategyFill(transaction, plan, picks)
	-- And the slots the form tops up with another quality because you're short of
	-- the strategy's: what you can craft right now (realCost) still uses those.
	local short = plan and plan.overrides and shortFill(transaction, schematic, plan, picks or {}) or nil
	local filled = short and merged(fill, short) or fill

	-- An enchant on a vellum makes a scroll: what you sell, and what you shop for.
	local scroll = not ctx.isRecraft and ns.Blizzard.MakesScroll(recipeInfo.recipeID, transaction)
	local sold = scroll and ns.Blizzard.ScrollSchematic(schematic) or schematic

	local isSalvage = not ctx.isRecraft and ns.Processing and ns.Processing.IsSalvageRecipe
		and ns.Processing.IsSalvageRecipe(recipeInfo.recipeID, schematic, recipeInfo) or false
	local isProcessing = not ctx.isRecraft and (isSalvage or (ns.Processing and ns.Processing.IsProcessingRecipe
		and ns.Processing.IsProcessingRecipe(recipeInfo.recipeID, schematic, recipeInfo))) or false
	if isProcessing then
		model.isProcessing = true
		model.canSimulate = false
	end

	local link, itemID, quality
	if scroll or (not ctx.isRecraft and not isProcessing and schematic.recipeType == Enum.TradeskillRecipeType.Item) then
		local predicted
		link, itemID, predicted, quality = ns.Blizzard.ExpectedOutput(ctx, merged(picks, filled))
		if not predicted then
			notes[#notes + 1] = "The game couldn't predict the quality for these materials, so the sale price uses the form's quality."
		end
	end

	if link then
		local qtyMin, qtyMax = sold.quantityMin or 1, sold.quantityMax or 1
		local bop = (recipeInfo and recipeInfo.bopOutput == true)
			or (ns.Prices and ns.Prices.IsBindOnPickup and ns.Prices.IsBindOnPickup(link, itemID)) or false
		local price, cappedBy, listed
		if not bop then
			price, cappedBy, listed = cappedSale(ctx, link, itemID, quality)
			if cappedBy then notes[#notes + 1] = Model.CappedNote(recipeInfo.recipeID, cappedBy, listed) end
		end
		local made = (qtyMin + qtyMax) / 2
		local output = {
			link = link, itemID = itemID, made = made, bop = bop,
			qtyText = qtyMin == qtyMax and tostring(qtyMin) or (qtyMin .. "-" .. qtyMax),
		}
		model.output = output
		if bop and ns.Prices.NetProceeds then
			local net, info = ns.Prices.NetProceeds(link, itemID, nil, made, true)
			if net and info then
				output.sale = info.gross
				output.soldToVendor = info.soldToVendor or false
				output.soldToDisenchant = info.soldToDisenchant or false
				output.vendorProceeds = info.vendorProceeds
				output.disenchantProceeds = info.disenchantProceeds
				output.saleInfo = info
				output.net = net
				model.total = net
				if qtyMin ~= qtyMax then notes[#notes + 1] = "Average amount used for the sale price." end
			else
				notes[#notes + 1] = "Crafted item is Bind on Pickup and cannot be sold."
			end
		elseif price then
			if ns.Prices.NetProceeds then
				local net, info = ns.Prices.NetProceeds(link, itemID, price, made)
				output.sale = info.gross
				output.ahCut = info.ahCut > 0 and info.ahCut or nil
				output.expectedDeposit = info.expectedDeposit > 0 and info.expectedDeposit or nil
				output.soldToVendor = info.soldToVendor or false
				output.soldToDisenchant = info.soldToDisenchant or false
				output.vendorProceeds = info.vendorProceeds
				output.disenchantProceeds = info.disenchantProceeds
				output.saleInfo = info
				output.net = net
				model.total = net
			else
				output.sale = price * made
				model.total = output.sale
				if ns.db.ahCut then
					output.ahCut = output.sale * ns.AH_CUT
					model.total = output.sale - output.ahCut
				end
				output.net = model.total
			end
			if qtyMin ~= qtyMax then notes[#notes + 1] = "Average amount used for the sale price." end
		elseif ns.db and ns.db.disenchantFloor and ns.Prices.NetProceeds then
			local net, info = ns.Prices.NetProceeds(link, itemID, nil, made, false)
			if net and info then
				output.sale = info.gross
				output.soldToVendor = info.soldToVendor or false
				output.soldToDisenchant = info.soldToDisenchant or false
				output.vendorProceeds = info.vendorProceeds
				output.disenchantProceeds = info.disenchantProceeds
				output.saleInfo = info
				output.net = net
				model.total = net
				if qtyMin ~= qtyMax then notes[#notes + 1] = "Average amount used for the sale price." end
			else
				notes[#notes + 1] = "No auction price for this item, so the loss is what the materials cost."
			end
		else
			notes[#notes + 1] = "No auction price for this item, so the loss is what the materials cost."
		end
	elseif ctx.isRecraft then
		notes[#notes + 1] = "Recraft: the loss is what the materials cost."
	elseif isProcessing then
		-- Processing recipes (Prospecting, Milling, Shattering, Thaumaturgy, Unraveling)
		-- track actual consumed inputs and received outputs as each cast finishes.
	else
		notes[#notes + 1] = "Nothing to sell from this recipe: the loss is what the materials cost."
	end
	if recipeInfo and recipeInfo.bopOutput and not (model.output and model.output.bop and not model.output.sale) then
		notes[#notes + 1] = "Crafted item is Bind on Pickup."
	end

	model.materials = craftMaterials(scroll, schematic, transaction, {}, picks, filled)
	if isSalvage and ns.Processing and ns.Processing.SalvageTarget then
		local targetID, targetLink = ns.Processing.SalvageTarget(transaction)
		if targetID then
			local targetQty = math.max(schematic.quantityMax or schematic.quantityMin or 1, 1)
			model.salvageTarget = { itemID = targetID, qty = targetQty, link = targetLink }
			table.insert(model.materials, 1, {
				itemID = targetID,
				qty = targetQty,
				price = ns.Prices.Material(targetID),
				isSalvage = true,
			})
		else
			notes[#notes + 1] = "Pick a target item in the profession window to price its input cost."
		end
	end
	model.cost = costOf(model.materials, notes)
	notes.filled = filled ~= nil
	-- The shopping list buys the strategy's qualities when the form can't make its
	-- rank (or has empty slots); otherwise any quality you own counts. What-if
	-- picks always win: they're the ranks you chose.
	local shopPicks = picks
	if plan and not simulating and (filled or plan.quality and
		(ns.Blizzard.PredictQuality(recipeInfo.recipeID, schematic, transaction, {}) or 0) < plan.quality) then
		shopPicks = plan.overrides
	end
	addShopping(model, sold, {}, shopPicks)
	model.listSource = ns.Shopping.RecipeSource(recipeInfo.recipeID)
	model.total = (model.total or 0) - model.cost

	-- What multicraft and resourcefulness add on average (see Procs.Expected). For
	-- picked qualities (ctx.overrides) only when ctx.procs asks.
	if not ctx.isRecraft and (ctx.procs or not planning) then
		local info = ns.Blizzard.CraftInfo(ctx, merged(picks, filled))
		local chances = ns.Procs.Chances(info)
		if not planning then model.concentration = concentrationOf(ctx, info, quality, model, sold) end
		local output = model.output
		local sale = output and (output.net or (output.sale and output.sale - (output.ahCut or 0) - (output.expectedDeposit or 0)))
		model.procs = ns.Procs.Expected(ns.Procs.ProfessionOf(recipeInfo.recipeID), chances, sale,
			Model.BasicCost(model.materials))
		model.expected = model.total + model.procs.total
	end

	-- Real crafts use what's in the form, never the what-if picks, nor the
	-- strategy's qualities you're short of.
	model.realCost = (simulating or short) and costOf(craftMaterials(scroll, schematic, transaction, {}, nil, fill)) or model.cost
	model.realProfit = not simulating and (model.total + model.cost - model.realCost) or nil
	if not (planning or simulating) then model.best = bestCraftMaterials(ctx, model) end
	return model
end

---------------------------------------------------------------------------
-- Auto-learned drop rates and live AH valuation for patron & Moxie bags
---------------------------------------------------------------------------

-- True when `itemID` is a tracked patron reward bag or 600-Moxie vendor bag.
function Model.IsTrackedBag(itemID)
	if not itemID then return false end
	if ns.PATRON_BAGS and ns.PATRON_BAGS[itemID] then return true end
	if ns.db and ns.db.bagDrops and ns.db.bagDrops[itemID] then return true end
	return ns.db and ns.db.seenPatronBags and ns.db.seenPatronBags[itemID] == true or false
end

-- Remembers non-sellable, non-knowledge patron rewards so any newly added bag
-- item ID can be learned automatically if you open it later.
function Model.RecordSeenPatronBag(itemID)
	local seen = ns.db and ns.db.seenPatronBags
	if not (seen and type(itemID) == "number" and itemID > 0) then return end
	if ns.KNOWLEDGE_ITEMS and ns.KNOWLEDGE_ITEMS[itemID] then return end
	seen[itemID] = true
end

-- Records one opened container's looted items (`itemID -> qty`), incrementing
-- open count, total quantity, and how many opens dropped each item.
function Model.RecordBagOpen(bagID, lootedItems, openCount, dropCounts)
	if not (ns.db and type(bagID) == "number" and bagID > 0 and type(lootedItems) == "table") then return end
	local hasAny = false
	for _, qty in pairs(lootedItems) do
		if type(qty) == "number" and qty > 0 then
			hasAny = true
			break
		end
	end
	if not hasAny then return end

	local opensToAdd = (type(openCount) == "number" and openCount >= 1) and math.floor(openCount) or 1
	ns.db.bagDrops = ns.db.bagDrops or {}
	local entry = ns.db.bagDrops[bagID]
	if not entry then
		entry = { opens = 0, items = {}, drops = {} }
		ns.db.bagDrops[bagID] = entry
	end
	entry.items = entry.items or {}
	entry.drops = entry.drops or {}
	entry.opens = (entry.opens or 0) + opensToAdd
	for itemID, qty in pairs(lootedItems) do
		if type(itemID) == "number" and itemID > 0 and type(qty) == "number" and qty > 0 then
			entry.items[itemID] = (entry.items[itemID] or 0) + qty
			local dropped = (type(dropCounts) == "table" and type(dropCounts[itemID]) == "number" and dropCounts[itemID] > 0)
				and math.min(math.floor(dropCounts[itemID]), opensToAdd) or 1
			entry.drops[itemID] = (entry.drops[itemID] or 0) + dropped
		end
	end
	return entry.opens
end

-- Clears learned bag drops for `bagID`, or all bags when `bagID` is nil.
function Model.ResetBagDrops(bagID)
	local drops = ns.db and ns.db.bagDrops
	if not drops then return end
	if bagID then
		drops[bagID] = nil
	elseif wipe then
		wipe(drops)
	else
		for k in pairs(drops) do drops[k] = nil end
	end
end

local function isBoundItem(itemID)
	local bind = C_Item and C_Item.GetItemInfo and select(14, C_Item.GetItemInfo(itemID))
	return bind ~= nil and not SELLABLE_BINDS[bind]
end

-- Expected gold value and per-item drop breakdown for `bagID`, priced at current
-- live AH sale prices (with `ahCut` applied). Nil when no opens have been learned.
function Model.BagEstimate(bagID)
	local entry = ns.db and ns.db.bagDrops and ns.db.bagDrops[bagID]
	local opens = entry and entry.opens
	if not (opens and opens > 0) then return end

	local keep = ns.db.ahCut and (1 - ns.AH_CUT) or 1
	local breakdown, total, unpriced = {}, 0, 0
	for itemID, totalQty in pairs(entry.items or {}) do
		local dropCount = (entry.drops and entry.drops[itemID]) or opens
		local pct = math.min(dropCount / opens, 1)
		local avgQty = totalQty / opens
		local bound = isBoundItem(itemID)
		local rawPrice = not bound and ns.Prices.Sale("item:" .. itemID, itemID) or nil
		local unitPrice = rawPrice and (rawPrice * keep) or nil
		local expected = unitPrice and (avgQty * unitPrice) or 0
		total = total + expected
		if not bound and not unitPrice then unpriced = unpriced + 1 end
		breakdown[#breakdown + 1] = {
			itemID = itemID,
			dropCount = dropCount,
			totalQty = totalQty,
			pct = pct,
			avgQty = avgQty,
			unitPrice = unitPrice,
			expected = expected,
			bound = bound or nil,
		}
	end
	table.sort(breakdown, function(a, b)
		if a.expected ~= b.expected then return a.expected > b.expected end
		if a.avgQty ~= b.avgQty then return a.avgQty > b.avgQty end
		return a.itemID < b.itemID
	end)
	return { value = total, opens = opens, breakdown = breakdown, unpriced = unpriced }
end

-- Live AH estimate per 1 Moxie for `currencyID`, derived from its 600-Moxie Surplus bag.
function Model.MoxieEstimate(currencyID)
	local map = ns.MOXIE_BAGS and ns.MOXIE_BAGS[currencyID]
	if not map then return end
	local est = Model.BagEstimate(map.bagID)
	if not est then return end
	return {
		value = est.value / map.cost,
		bagID = map.bagID,
		bagValue = est.value,
		cost = map.cost,
		opens = est.opens,
		breakdown = est.breakdown,
		unpriced = est.unpriced,
	}
end

-- For an order open in the form: the materials that make it the most gold while
-- still reaching its minimum quality (the same picks as the Patron orders list),
-- when the form has something else. { picks = slotIndex -> itemID, list = { {
-- itemID, qty } ... }, concentrate, concentration = what it takes or nil, gain =
-- gold more than the form makes }, or nil.
local function bestMaterials(ctx, model)
	local order, schematic, transaction = ctx.order, ctx.schematic, ctx.transaction
	local plan = ns.Planner.ForOrder(order, schematic, ctx.provided)
	if not (plan and plan.overrides and next(plan.overrides)) or plan.unreachable then return end
	-- Patron orders kept off concentration ("Don't use concentration"): these
	-- materials only reach the minimum with it, so nothing is offered.
	if plan.concentration and ns.db.concentrationFor == "none" and order.orderType == Enum.CraftingOrderType.Npc then
		return
	end

	local concentrate = plan.concentration ~= nil and not ns.Blizzard.IsConcentrating(transaction)
	if not (concentrate or differsFromForm(schematic, transaction, plan.overrides)) then return end

	local planned = Model.Order({ order = order, schematic = schematic, provided = ctx.provided, overrides = plan.overrides })
	local gain = planned.total - model.realProfit
	-- Also worth it when it makes less, if the form misses the minimum quality.
	-- The form is judged without your skill boosters, like the plan.
	local minQuality = order.minQuality or 0
	local belowMinimum = minQuality > 1 and ctx.recipeInfo
		and (ns.Blizzard.PredictQuality(ctx.recipeInfo.recipeID, schematic, transaction, {}, ctx.provided) or 0) < minQuality
	-- Or, with a concentration strategy that picks for it, when it takes less than the form does.
	local savesConcentration = ns.OptimizesFor() and plan.concentration and ctx.recipeInfo
		and ns.Blizzard.IsConcentrating(transaction)
		and (ns.Blizzard.FormConcentrationCost(ctx.recipeInfo.recipeID, schematic, transaction, ctx.provided) or 0)
			> plan.concentration
	if gain <= 0 and not belowMinimum and not savesConcentration then return end
	return { picks = plan.overrides, list = plan.picks, concentrate = concentrate, concentration = plan.concentration,
		savesConcentration = savesConcentration and true or false, gain = gain }
end

-- The open crafting order, or one listed on the Patron tab.
function Model.Order(ctx)
	local order, schematic, transaction = ctx.order, ctx.schematic, ctx.transaction
	-- What-if needs the order screen's form; not on recrafts, where the customer's item decides.
	local canSimulate = (ctx.live and transaction and not order.isRecraft and schematic.hasCraftingOperationInfo) and true or false
	local simulating = canSimulate and ns.Simulation.UseFor("order:" .. tostring(order.orderID)) or false
	-- Without the form, ctx.overrides can set qualities (the Patron list's picks
	-- for an order's minimum quality).
	local picks = canSimulate and ns.Simulation.picks or ctx.overrides
	local notes = {}
	local model = {
		kind = "order",
		key = order.orderID,
		orderType = order.orderType,
		recipeID = order.spellID,
		title = "Crafting Order",
		icon = schematic and schematic.icon,
		recipeName = schematic and schematic.name,
		commission = order.tipAmount,
		consortiumCut = order.consortiumCut,
		receive = order.tipAmount - order.consortiumCut,
		minQuality = order.minQuality,
		isRecraft = order.isRecraft,
		canSimulate = canSimulate,
		simulating = simulating,
		notes = notes,
	}

	local recipeInfo = ctx.recipeInfo
	-- The Patron orders list's picks for this order (see Planner.ForOrder). Like the
	-- crafting strategy's on the crafting page, they fill the slots the form leaves
	-- empty (materials you don't have enough of), so those are priced and bought at
	-- the quality the list picked, not the cheapest.
	local plan = canSimulate and not simulating and recipeInfo and ns.Planner.ForOrder(order, schematic, ctx.provided)
	local usable = plan and plan.overrides and not plan.unreachable
	local fill = usable and strategyFill(transaction, plan, picks or {}) or nil
	-- And the slots the form tops up with another quality because you're short of
	-- the picked one: what you can craft right now (realCost) still uses those.
	local short = usable and shortFill(transaction, schematic, plan, picks or {}) or nil
	local filled = short and merged(fill, short) or fill
	model.materials = Model.Materials(schematic, transaction, ctx.provided, picks, filled)
	model.cost = costOf(model.materials, notes)
	notes.filled = filled ~= nil
	-- When the form doesn't reach the order's minimum quality (without your skill
	-- boosters), the shopping list buys the ranks that do: the list's picks.
	-- Otherwise any rank you own counts, and the cheapest one is bought, except in
	-- the slots the picks fill. What-if picks always win: they're the ranks you chose.
	local shopPicks = filled and merged(picks, filled) or picks
	if plan and plan.minQuality and plan.overrides and next(plan.overrides) and not plan.unreachable
		and (ns.Blizzard.PredictQuality(recipeInfo.recipeID, schematic, transaction, {}, ctx.provided) or 0) < plan.minQuality then
		shopPicks = plan.overrides
	end
	addShopping(model, schematic, ctx.provided, shopPicks)
	model.listSource = ns.Shopping.OrderSource(order.orderID)
	model.cheaper = canSimulate and cheaperRanks(ctx, model.materials, picks, plan) or {}

	-- While simulating: the quality the picked materials give, and whether it meets
	-- the order. Only for items that come in qualities; others are always "quality 1".
	if simulating and recipeInfo and recipeInfo.supportsQualities then
		local quality, concentration = ns.Blizzard.PredictQuality(recipeInfo.recipeID, schematic, transaction, picks)
		local markup = quality and ns.Blizzard.ItemQualityMarkup(order.spellID, quality)
		if markup then
			model.simulatedQuality = {
				markup = markup,
				-- The concentration that quality spends, or nil without it.
				concentration = concentration,
				-- Icon of the order's minimum quality, when the pick falls short of it.
				belowMinimum = (order.minQuality or 0) > 1 and quality < order.minQuality
					and ns.Blizzard.ItemQualityMarkup(order.spellID, order.minQuality) or nil,
			}
		elseif not quality then
			notes[#notes + 1] = "The game couldn't predict the quality for these materials."
		end
	end

	-- What an NPC (patron) order gives on top of the commission. Sellable items
	-- count toward profit; non-sellable rewards and Moxie only count when
	-- countPatronBags is enabled and use learned drops priced live from the AH.
	model.rewards = {}
	model.knowledge = 0
	local rewardsValue, estimatedValue = 0, 0
	local countBags = ns.db.countPatronBags == true
	for _, reward in ipairs(order.npcOrderRewards or {}) do
		local qty = reward.count or 1
		local itemID = reward.itemLink and C_Item.GetItemInfoInstant(reward.itemLink)
		if itemID then
			local price = ns.Prices.Sale(reward.itemLink, itemID)
			local sellable = canBeSold(reward.itemLink)
			local value = price and price * qty or nil
			local estimated, estimate
			if not value then
				if not sellable then Model.RecordSeenPatronBag(itemID) end
				estimate = Model.BagEstimate(itemID)
				if countBags and estimate and estimate.value > 0 then
					value = estimate.value * qty
					estimated = true
				end
			end
			local knowledge = ns.KNOWLEDGE_ITEMS and ns.KNOWLEDGE_ITEMS[itemID]
			rewardsValue = rewardsValue + (value or 0)
			if estimated and value then estimatedValue = estimatedValue + value end
			model.knowledge = model.knowledge + (knowledge or 0) * qty
			model.rewards[#model.rewards + 1] = {
				itemID = itemID,
				qty = qty,
				value = value,
				estimated = estimated,
				estimate = estimate,
				knowledge = knowledge,
				unpriced = not value and sellable or nil,
			}
		elseif reward.currencyType then
			local currency = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo
				and C_CurrencyInfo.GetCurrencyInfo(reward.currencyType)
			local estimate = Model.MoxieEstimate(reward.currencyType)
			local value, estimated
			if countBags and estimate and estimate.value > 0 then
				value = estimate.value * qty
				estimated = true
			end
			if currency or value then
				rewardsValue = rewardsValue + (value or 0)
				if estimated and value then estimatedValue = estimatedValue + value end
				model.rewards[#model.rewards + 1] = {
					currency = currency or { name = "Currency " .. reward.currencyType },
					currencyType = reward.currencyType,
					qty = qty,
					value = value,
					estimated = estimated,
					estimate = estimate,
				}
			end
		end
	end

	model.estimatedRewardsValue = estimatedValue
	model.sellableRewardsValue = rewardsValue - estimatedValue
	model.total = model.receive - model.cost + rewardsValue

	-- What resourcefulness gives back on average (see Procs.Expected): of what you
	-- supply, and of what the customer sent, which comes back to you too. The
	-- customer gets the item, so multicraft adds nothing.
	model.provided = providedBasics(order, schematic)
	if not order.isRecraft then
		local chances = ctx.transaction and recipeInfo and ns.Procs.Chances(ns.Blizzard.CraftInfo(ctx, merged(picks, filled)))
			or ns.Procs.RecipeChances(order.spellID)
		chances.multicraft = 0
		model.procs = ns.Procs.Expected(ns.Procs.ProfessionOf(order.spellID), chances, nil,
			Model.BasicCost(model.materials) + costOf(model.provided))
		model.expected = model.total + model.procs.total
	end

	-- Real crafts use what's in the form, never the what-if picks, nor the picked
	-- qualities you're short of.
	model.realCost = (simulating and costOf(Model.Materials(schematic, transaction, ctx.provided)))
		or (short and costOf(Model.Materials(schematic, transaction, ctx.provided, nil, fill)))
		or model.cost
	model.realProfit = model.receive - model.realCost + rewardsValue
	model.best = canSimulate and bestMaterials(ctx, model) or nil
	return model
end
