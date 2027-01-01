-- Craftonomics: tracks actual material consumption and actual outputs from
-- Retail processing activities (Shattering / Radiant Shatter, Prospecting,
-- Milling, Crushing, Unraveling, Thaumaturgy, Pilfering) and multi-output
-- recipes. Groups TRADE_SKILL_ITEM_CRAFTED_RESULT packets by operationID so
-- input costs are charged once per completed cast (minus Resourcefulness
-- refunds) and every received output stack is priced at its live net value.
local _, ns = ...

local Processing = {}
ns.Processing = Processing

local FLUSH_PROCESS_DELAY = 0.35 -- matches Blizzard's ProfessionsCraftingOutputLog wait
local FLUSH_REGULAR_DELAY = 0.05 -- catches same-frame multi-output CraftRecipe bursts
local DUD_CAST_DELAY = 0.60      -- grace period for zero-output ("dud") salvage casts

local initialized = false
-- Active cast context captured on CraftSalvage / CraftRecipe:
-- { recipeID, name, icon, profession, isSalvage, isProcessing, orderID,
--   inputs = { { itemID, qty, link, isSalvage } }, remaining, startedAt, model }
local activeCast = nil
-- Pending operations buffered by operationID: opID -> { cast, packets, timer, flushed }
local pendingOps = {}
-- Sequence key for packets arriving without operationID (0 or nil).
local syntheticSeq = 0
-- Recipes that have emitted >1 distinct output stack in a single operationID.
local multiOutputRecipes = {}
-- Pending dud-cast timers for active processing spells: array of { recipeID, cast, gotResult, token }
local dudQueue = {}
local dudToken = 0
local onRegularCraft = nil -- callback wired by Results.lua for standard single-output crafts

local function itemName(itemID, link)
	if link and link ~= "" then
		local bracketed = link:match("%[(.-)%]")
		if bracketed and bracketed ~= "" then
			local clean = strtrim((bracketed:gsub("|A.-|a", "")))
			if clean ~= "" then return clean end
		end
	end
	if ns.Format and ns.Format.ItemName then
		local n = ns.Format.ItemName(itemID)
		if n and n ~= "" then return strtrim((n:gsub("|A.-|a", ""))) end
	end
	if C_Item and C_Item.GetItemNameByID then
		local n = C_Item.GetItemNameByID(itemID)
		if n and n ~= "" then return strtrim((n:gsub("|A.-|a", ""))) end
	end
	return "Item #" .. tostring(itemID or 0)
end

local function rankOf(link, craftingQuality)
	if type(craftingQuality) == "number" and craftingQuality > 0 then return craftingQuality end
	if link and C_TradeSkillUI and C_TradeSkillUI.GetItemReagentQualityByItemInfo then
		local q = C_TradeSkillUI.GetItemReagentQualityByItemInfo(link)
		if q and q > 0 then return q end
	end
	if link and C_TradeSkillUI and C_TradeSkillUI.GetItemCraftedQualityByItemInfo then
		local q = C_TradeSkillUI.GetItemCraftedQualityByItemInfo(link)
		if q and q > 0 then return q end
	end
	return 0
end

local function netSaleUnit(link, itemID)
	if not (itemID and ns.Prices) then return 0, false, nil end
	local resolved = link or ("item:" .. itemID)
	local gross = ns.Prices.Sale and ns.Prices.Sale(resolved, itemID) or nil
	if ns.Prices.NetProceeds then
		local net, info = ns.Prices.NetProceeds(resolved, itemID, gross, 1)
		if net and net > 0 then
			local sellTo = info and (info.soldToDisenchant and "disenchant" or (info.soldToVendor and "vendor" or "ah")) or "ah"
			return net, true, sellTo
		end
	elseif gross and gross > 0 then
		local keep = (ns.db and ns.db.ahCut) and (1 - (ns.AH_CUT or 0.05)) or 1
		return gross * keep, true, "ah"
	end
	if ns.Prices.VendorSell then
		local v = ns.Prices.VendorSell(resolved, itemID)
		if v and v > 0 then return v, true, "vendor" end
	end
	return 0, false, nil
end

-- Resolves the Salvage target item (itemID, link) from an ItemLocationMixin
-- passed to CraftSalvage, or from a Professions transaction's salvage slot.
function Processing.SalvageTarget(transaction, itemTarget)
	if itemTarget then
		local okID, id = pcall(C_Item.GetItemID, itemTarget)
		if okID and id and id > 0 then
			local okLink, link = pcall(C_Item.GetItemLink, itemTarget)
			return id, (okLink and link and link ~= "") and link or nil
		end
	end
	if transaction and transaction.GetSalvageAllocation then
		local okAlloc, alloc = pcall(transaction.GetSalvageAllocation, transaction)
		if okAlloc and alloc then
			local id = alloc.GetItemID and alloc:GetItemID()
			local link = alloc.GetItemLink and alloc:GetItemLink()
			if (not id or id <= 0) and alloc.GetItemLocation then
				local loc = alloc:GetItemLocation()
				if loc then
					local okID, locID = pcall(C_Item.GetItemID, loc)
					if okID and locID and locID > 0 then id = locID end
					if not link then
						local okL, locL = pcall(C_Item.GetItemLink, loc)
						if okL and locL and locL ~= "" then link = locL end
					end
				end
			end
			if id and id > 0 then return id, link end
		end
	end
	return nil, nil
end

-- Whether `recipeID` / `schematic` is a Salvage recipe (Prospecting, Milling,
-- Unraveling, Crushing, Pilfering, Salvage Shatters).
function Processing.IsSalvageRecipe(recipeID, schematic, recipeInfo)
	local salvageType = Enum and Enum.TradeskillRecipeType and Enum.TradeskillRecipeType.Salvage
	if schematic and salvageType and schematic.recipeType == salvageType then return true end
	if recipeInfo and recipeInfo.isSalvageRecipe then return true end
	if recipeID and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
		local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeID)
		if ok and info and info.isSalvageRecipe then return true end
	end
	return false
end

local function hasReagents(schematic)
	if not (schematic and schematic.reagentSlotSchematics) then return false end
	for _, slot in ipairs(schematic.reagentSlotSchematics) do
		if slot and slot.reagents and #slot.reagents > 0 then return true end
	end
	return false
end

-- Whether a recipe has variable/processing outputs rather than a single fixed
-- crafted item (Salvage recipes, Thaumaturgy, Shatters, or any recipe observed
-- emitting multiple distinct outputs per operationID).
function Processing.IsProcessingRecipe(recipeID, schematic, recipeInfo)
	if recipeInfo and (recipeInfo.isDummyRecipe or recipeInfo.isGatheringRecipe) then return false end
	if schematic and schematic.isGatheringRecipe then return false end
	local recipeTypes = Enum and Enum.TradeskillRecipeType
	if schematic and recipeTypes and recipeTypes.Gathering and schematic.recipeType == recipeTypes.Gathering then
		return false
	end
	if Processing.IsSalvageRecipe(recipeID, schematic, recipeInfo) then return true end
	if recipeID and multiOutputRecipes[recipeID] then return true end
	if schematic then
		local rType = schematic.recipeType
		local itemType = recipeTypes and recipeTypes.Item
		local enchantType = recipeTypes and recipeTypes.Enchant
		if schematic.isRecraft then return false end
		if enchantType and rType == enchantType then return false end
		if (not itemType or rType == itemType) and not schematic.outputItemID and hasReagents(schematic) then
			return true
		end
	end
	return false
end

-- Builds the list of base inputs consumed by ONE cast of `recipeID`:
-- { { itemID, qty, link, isSalvage } ... }.
function Processing.BuildInputs(recipeID, schematic, itemTarget, craftingReagents, transaction, model)
	local list, byItem, filledSlots = {}, {}, {}
	local function add(itemID, qty, link, isSalvage)
		if not (itemID and itemID > 0 and qty and qty > 0) then return end
		local entry = byItem[itemID]
		if not entry then
			entry = { itemID = itemID, qty = 0, link = link, isSalvage = isSalvage or nil }
			byItem[itemID] = entry
			list[#list + 1] = entry
		end
		entry.qty = entry.qty + qty
		if link and not entry.link then entry.link = link end
		if isSalvage then entry.isSalvage = true end
	end

	local isSalvage = Processing.IsSalvageRecipe(recipeID, schematic)
	if isSalvage then
		local targetID, targetLink = Processing.SalvageTarget(transaction, itemTarget)
		if targetID then
			local targetQty = (schematic and (schematic.quantityMax or schematic.quantityMin)) or 1
			if targetQty <= 0 then targetQty = 1 end
			add(targetID, targetQty, targetLink, true)
		end
	end

	-- Explicit craftingReagents passed to CraftSalvage / CraftRecipe (quality,
	-- optional, and finishing reagents).
	if type(craftingReagents) == "table" then
		for _, info in ipairs(craftingReagents) do
			local r = info and info.reagent
			local id = (r and r.itemID) or (info and info.itemID)
			local qty = info and info.quantity
			if id and id > 0 and qty and qty > 0 then
				add(id, qty, nil, false)
				if info.dataSlotIndex then filledSlots[info.dataSlotIndex] = true end
			end
		end
	end

	-- Fill remaining required slots (plain single-reagent basic slots are omitted
	-- from Blizzard's craftingReagents argument) from transaction, model, or schematic.
	if schematic and schematic.reagentSlotSchematics then
		for slotIndex, slot in ipairs(schematic.reagentSlotSchematics) do
			local dIdx = slot.dataSlotIndex
			if not (dIdx and filledSlots[dIdx]) then
				local usedFromAlloc = false
				if transaction and ns.Blizzard and ns.Blizzard.Allocated then
					local picks = ns.Blizzard.Allocated(transaction, slotIndex)
					if #picks > 0 then
						for _, pick in ipairs(picks) do add(pick.itemID, pick.qty, nil, false) end
						usedFromAlloc = true
					end
				end
				if not usedFromAlloc and slot.required ~= false and slot.reagents and #slot.reagents == 1
					and slot.reagents[1].itemID and (slot.quantityRequired or 0) > 0 then
					add(slot.reagents[1].itemID, slot.quantityRequired, nil, false)
				end
			end
		end
	elseif model and model.materials then
		for _, mat in ipairs(model.materials) do
			add(mat.itemID, mat.qty, nil, mat.isSalvage)
		end
	end

	return list
end

local function activeTransaction()
	if not (ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm) then
		return nil
	end
	return ProfessionsFrame.CraftingPage.SchematicForm.transaction
end

local function recipeMeta(recipeID, schematic)
	local name = schematic and schematic.name
	local icon = schematic and schematic.icon
	local profName
	if recipeID and recipeID > 0 and C_TradeSkillUI then
		if (not name or not icon) and C_TradeSkillUI.GetRecipeInfo then
			local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeID)
			if ok and info then
				name = name or info.name
				icon = icon or info.icon
			end
		end
		if C_TradeSkillUI.GetProfessionInfoByRecipeID then
			local ok, prof = pcall(C_TradeSkillUI.GetProfessionInfoByRecipeID, recipeID)
			if ok and prof and prof.professionName and prof.professionName ~= "" then
				profName = prof.professionName
			end
		end
	end
	return name or ("Recipe #" .. tostring(recipeID or 0)), icon, profName
end

-- Finalizes one completed processing operation (all packets sharing one
-- operationID, or a zero-output dud cast), computing exact consumed inputs,
-- exact received outputs, and actual profit/loss.
local function finalizeProcessOperation(cast, packets)
	local returnedByID = {}
	local returnedList = {}
	local outByKey, outputs = {}, {}
	local multicraftTotal = 0

	for _, data in ipairs(packets or {}) do
		for _, ret in ipairs(data.resourcesReturned or {}) do
			local id = ret.reagent and ret.reagent.itemID
			local qty = ret.quantity or 0
			if id and id > 0 and qty > 0 then
				returnedByID[id] = (returnedByID[id] or 0) + qty
			end
		end
		if not data.firstCraftReward then
			local link = data.hyperlink and data.hyperlink ~= "" and data.hyperlink or nil
			local id = data.itemID and data.itemID > 0 and data.itemID or (link and C_Item and C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(link))
			local qty = data.quantity or 0
			if id and id > 0 and qty > 0 then
				local rank = rankOf(link, data.craftingQuality)
				local key = id .. ":" .. rank
				local entry = outByKey[key]
				if not entry then
					local unit, priced, sellTo = netSaleUnit(link, id)
					entry = {
						itemID = id,
						link = link or ("item:" .. id),
						name = itemName(id, link),
						rank = rank,
						qty = 0,
						unit = unit,
						priced = priced,
						sellTo = sellTo,
						value = 0,
						multicraft = 0,
						bonusCraft = data.bonusCraft or nil,
					}
					outByKey[key] = entry
					outputs[#outputs + 1] = entry
				end
				entry.qty = entry.qty + qty
				entry.value = entry.qty * entry.unit
				if (data.multicraft or 0) > 0 then
					entry.multicraft = entry.multicraft + data.multicraft
					multicraftTotal = multicraftTotal + data.multicraft
				end
			end
		end
	end

	-- Exact consumed inputs = base inputs minus Resourcefulness refunds.
	local consumed, totalCost, unpricedInput = {}, 0, false
	local primaryInputID, primaryInputLink
	for _, inp in ipairs(cast.inputs or {}) do
		if inp.isSalvage or not primaryInputID then
			primaryInputID = inp.itemID
			primaryInputLink = inp.link
		end
		local retQty = math.min(returnedByID[inp.itemID] or 0, inp.qty)
		if retQty > 0 then
			returnedByID[inp.itemID] = (returnedByID[inp.itemID] or 0) - retQty
			local rUnit = ns.Prices and ns.Prices.Material and ns.Prices.Material(inp.itemID) or nil
			returnedList[#returnedList + 1] = {
				itemID = inp.itemID,
				name = itemName(inp.itemID, inp.link),
				qty = retQty,
				value = rUnit and (rUnit * retQty) or 0,
			}
		end
		local spent = inp.qty - retQty
		if spent > 0 then
			local unitPrice = ns.Prices and ns.Prices.Material and ns.Prices.Material(inp.itemID) or nil
			if not unitPrice then unpricedInput = true end
			local lineCost = (unitPrice or 0) * spent
			totalCost = totalCost + lineCost
			consumed[#consumed + 1] = {
				itemID = inp.itemID,
				link = inp.link or ("item:" .. inp.itemID),
				name = itemName(inp.itemID, inp.link),
				qty = spent,
				unit = unitPrice or 0,
				cost = lineCost,
				isSalvage = inp.isSalvage or nil,
			}
		end
	end

	local totalValue, unpricedOutput = 0, false
	for _, out in ipairs(outputs) do
		totalValue = totalValue + out.value
		if not out.priced then unpricedOutput = true end
	end

	local profit = totalValue - totalCost
	local op = {
		t = time(),
		kind = "process",
		recipeID = cast.recipeID or 0,
		name = cast.name or "Processing",
		icon = cast.icon,
		profession = cast.profession,
		primaryInputID = primaryInputID,
		primaryInputName = primaryInputID and itemName(primaryInputID, primaryInputLink) or nil,
		inputs = consumed,
		outputs = outputs,
		returned = returnedList,
		multicraft = multicraftTotal,
		cost = totalCost,
		value = totalValue,
		profit = profit,
		unpricedInput = unpricedInput or nil,
		unpricedOutput = unpricedOutput or nil,
	}

	if ns.Gone and ns.Gone.Crafted then ns.Gone.Crafted() end
	if ns.Ledger and ns.Ledger.RecordProcess then ns.Ledger.RecordProcess(op) end
	if ns.SessionLog and ns.SessionLog.Record then ns.SessionLog.Record(op) end

	if ns.db and ns.db.session then
		ns.db.session.total = (ns.db.session.total or 0) + profit
		ns.db.session.crafts = (ns.db.session.crafts or 0) + 1
	end
	if ns.Panel and ns.Panel.Crafted then
		local remaining
		if activeCast and activeCast.recipeID == cast.recipeID and activeCast.remaining then
			activeCast.remaining = math.max(activeCast.remaining - 1, 0)
			remaining = activeCast.remaining
		end
		ns.Panel.Crafted(cast.recipeID, remaining)
	end
	if ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
	if ns.Patron and ns.Patron.QueueRedraw then ns.Patron.QueueRedraw(true) end
end

-- Combines multiple packets from the same operationID that represent the same
-- crafted item/rank split across bag stack boundaries (e.g., 1 topping off a
-- stack + 1 starting a new stack) into one regular craft payload.
local function mergeRegularPackets(packets)
	local base
	local qty, multicraft = 0, 0
	local returned
	for _, p in ipairs(packets or {}) do
		if not p.firstCraftReward then
			if not base then
				base = {}
				for k, v in pairs(p) do base[k] = v end
			end
			qty = qty + (p.quantity or 0)
			multicraft = multicraft + (p.multicraft or 0)
			if p.resourcesReturned and #p.resourcesReturned > 0 then
				returned = returned or {}
				for _, r in ipairs(p.resourcesReturned) do
					returned[#returned + 1] = r
				end
			end
		end
	end
	if not base then return packets and packets[1] or nil end
	base.quantity = qty
	base.multicraft = multicraft
	if returned then base.resourcesReturned = returned end
	return base
end

local function flushOp(opKey)
	local bucket = pendingOps[opKey]
	if not bucket or bucket.flushed then return end
	bucket.flushed = true
	pendingOps[opKey] = nil

	local packets = bucket.packets
	local cast = bucket.cast
	local distinctOutputs = {}
	for _, p in ipairs(packets) do
		if not p.firstCraftReward then
			if p.itemID and p.itemID > 0 then
				local r = rankOf(p.hyperlink, p.craftingQuality)
				distinctOutputs[p.itemID .. ":" .. r] = true
			end
		end
	end
	local uniqueCount = 0
	for _ in pairs(distinctOutputs) do uniqueCount = uniqueCount + 1 end

	local isMultiOutput = uniqueCount > 1
	if isMultiOutput and cast and cast.recipeID and cast.recipeID > 0 then
		multiOutputRecipes[cast.recipeID] = true
	end

	-- Route as processing when this is a Salvage/processing recipe (and not a
	-- crafting order), OR when a single operationID emitted multiple distinct
	-- output items/ranks (e.g. Thaumaturgy or multi-rank Shattering).
	local asProcess = ns.QUALITY_CRAFTING and cast and not cast.orderID
		and (cast.isProcessing or isMultiOutput)

	if asProcess then
		finalizeProcessOperation(cast, packets)
	elseif onRegularCraft then
		local merged = mergeRegularPackets(packets)
		if merged then onRegularCraft(merged, cast) end
	end
end

-- Flushes any buffered operations belonging to a different operationID immediately
-- so rapid multi-cast processing batches record each cast cleanly in order.
local function flushOtherOps(currentKey)
	local toFlush = {}
	for k in pairs(pendingOps) do
		if k ~= currentKey then toFlush[#toFlush + 1] = k end
	end
	for _, k in ipairs(toFlush) do flushOp(k) end
end

function Processing.FlushAll()
	flushOtherOps(nil)
end

-- Called by Results.lua hooks when C_TradeSkillUI.CraftSalvage or CraftRecipe starts.
function Processing.NoteStart(kind, recipeID, repeatCount, itemTarget, craftingReagents, orderID, model)
	local schematic
	if recipeID and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then
		local ok, s = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
		if ok then schematic = s end
	end
	local isSalvage = kind == "salvage" or Processing.IsSalvageRecipe(recipeID, schematic)
	local isProcessing = (not orderID) and (isSalvage or Processing.IsProcessingRecipe(recipeID, schematic))
	local tx = activeTransaction()
	local inputs = Processing.BuildInputs(recipeID, schematic, itemTarget, craftingReagents, tx, model)
	local name, icon, profName = recipeMeta(recipeID, schematic)
	local total = math.max(math.floor(tonumber(repeatCount) or 1), 1)

	activeCast = {
		recipeID = recipeID,
		name = name,
		icon = icon,
		profession = profName,
		isSalvage = isSalvage,
		isProcessing = isProcessing,
		orderID = orderID,
		inputs = inputs,
		remaining = total,
		startedAt = GetTime(),
		model = model,
	}
	return activeCast
end

function Processing.ClearActive()
	Processing.FlushAll()
	activeCast = nil
	wipe(dudQueue)
end

-- Marks the oldest pending dud-cast entry for `recipeID` as having received an output.
local function markDudReceived(recipeID)
	for _, entry in ipairs(dudQueue) do
		if not entry.gotResult and (not recipeID or entry.recipeID == recipeID) then
			entry.gotResult = true
			return
		end
	end
end

-- Routes a TRADE_SKILL_ITEM_CRAFTED_RESULT payload. Returns true when Processing
-- took ownership (buffered or handled as processing); false when Results.lua
-- should run synchronously immediately (e.g. WoW Forever).
function Processing.OnCraftResult(data)
	if not data then return false end
	if not ns.QUALITY_CRAFTING then return false end

	local opID = data.operationID
	local hasOpID = type(opID) == "number" and opID > 0
	local opKey
	if hasOpID then
		opKey = opID
	else
		syntheticSeq = syntheticSeq + 1
		opKey = "s:" .. syntheticSeq
	end

	-- A new operationID means any earlier buffered operationID is complete.
	if hasOpID then flushOtherOps(opKey) end

	local cast = activeCast
	if not cast then
		-- Cast started outside our hook (e.g. before load): synthesize minimal context.
		local rID = data.recipeID or 0
		local schematic
		if rID > 0 and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then
			local ok, s = pcall(C_TradeSkillUI.GetRecipeSchematic, rID, false)
			if ok then schematic = s end
		end
		local isProc = Processing.IsProcessingRecipe(rID, schematic)
		if not isProc then return false end
		local name, icon, profName = recipeMeta(rID, schematic)
		cast = {
			recipeID = rID, name = name, icon = icon, profession = profName,
			isSalvage = Processing.IsSalvageRecipe(rID, schematic),
			isProcessing = true,
			inputs = Processing.BuildInputs(rID, schematic, nil, nil, activeTransaction(), nil),
		}
	end

	if cast.isProcessing then
		markDudReceived(cast.recipeID)
	elseif not hasOpID then
		-- Standard craft with no operationID: run synchronously in Results.lua.
		return false
	end

	local bucket = pendingOps[opKey]
	if not bucket then
		bucket = { cast = cast, packets = {}, flushed = false }
		pendingOps[opKey] = bucket
	end
	bucket.packets[#bucket.packets + 1] = data

	local delay = (cast.isProcessing or #bucket.packets > 1) and FLUSH_PROCESS_DELAY or FLUSH_REGULAR_DELAY
	local token = (bucket.token or 0) + 1
	bucket.token = token
	C_Timer.After(delay, function()
		if pendingOps[opKey] == bucket and bucket.token == token then
			flushOp(opKey)
		end
	end)
	return true
end

function Processing.SetRegularHandler(fn)
	onRegularCraft = fn
end

function Processing.Init()
	if initialized then return end
	initialized = true
	if not ns.QUALITY_CRAFTING then return end

	local events = CreateFrame("Frame")
	events:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	events:SetScript("OnEvent", function(_, _, unit, _, spellID)
		if unit ~= "player" then return end
		local cast = activeCast
		if not (cast and cast.isProcessing and cast.recipeID and spellID == cast.recipeID) then return end
		-- Snapshot this cast in case it yields zero items ("dud" salvage).
		dudToken = dudToken + 1
		local entry = { recipeID = spellID, cast = cast, gotResult = false, token = dudToken }
		dudQueue[#dudQueue + 1] = entry
		C_Timer.After(DUD_CAST_DELAY, function()
			for i, e in ipairs(dudQueue) do
				if e == entry then
					table.remove(dudQueue, i)
					break
				end
			end
			if not entry.gotResult then
				finalizeProcessOperation(entry.cast, {})
			end
		end)
	end)
end
