-- Craftonomics: per-character craft queue for WoW Forever. Tracks queued
-- recipes and remaining counts, evaluates how many you can make from bags/bank,
-- auto-counts down as you craft, and shops for missing materials across the
-- whole queue at once.
local _, ns = ...

local CraftQueue = {}
ns.CraftQueue = CraftQueue

local format = string.format

local PRESET_CRAFTS = { 1, 5, 10 }
local customCrafts

local function maxCrafts()
	return (ns.Shopping and ns.Shopping.MAX_CRAFTS) or 999
end

local function clampQty(qty)
	qty = math.floor(tonumber(qty) or 1)
	return math.max(1, math.min(qty, maxCrafts()))
end

local function clampNonNeg(qty)
	qty = math.floor(tonumber(qty) or 0)
	return math.max(0, math.min(qty, maxCrafts()))
end

local function say(text)
	if ns.Shopping and ns.Shopping.Say then
		ns.Shopping.Say(text)
	else
		print(ns.Color("heading", "Craftonomics:") .. " " .. text)
	end
end

local function craftsText(qty)
	if ns.Shopping and ns.Shopping.CraftsText then return ns.Shopping.CraftsText(qty) end
	return format("%d craft%s", qty, qty == 1 and "" or "s")
end

local function queueList()
	CraftonomicsCharDB = CraftonomicsCharDB or {}
	CraftonomicsCharDB.craftQueue = CraftonomicsCharDB.craftQueue or {}
	return CraftonomicsCharDB.craftQueue
end

local function notify()
	if ns.CraftQueueWindow and ns.CraftQueueWindow.Refresh then ns.CraftQueueWindow.Refresh() end
	if ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
end

local function findIndex(list, recipeID)
	for i, entry in ipairs(list) do
		if entry.recipeID == recipeID then return i, entry end
	end
end

local function resolveProfession(recipeID, info)
	local profID = info and info.professionID
	local profName = info and info.professionName
	if C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoByRecipeID then
		local ok, part = pcall(C_TradeSkillUI.GetProfessionInfoByRecipeID, recipeID)
		if ok and part then
			local parent = part.parentProfessionID and part.parentProfessionID > 0 and part.parentProfessionID
			local baseID = parent or (part.professionID and part.professionID > 0 and part.professionID)
			if not profID and baseID then profID = baseID end
			if not profName or profName == "" then
				if part.parentProfessionName and part.parentProfessionName ~= "" then
					profName = part.parentProfessionName
				elseif profID and C_TradeSkillUI.GetTradeSkillDisplayName then
					local okName, display = pcall(C_TradeSkillUI.GetTradeSkillDisplayName, profID)
					if okName and display and display ~= "" then profName = display end
				elseif part.professionName and part.professionName ~= "" then
					profName = part.professionName
				end
			end
		end
	end
	if (not profID or not profName or profName == "") and C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
		local ok, base = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
		if ok and base then
			if not profID and base.professionID and base.professionID > 0 then profID = base.professionID end
			if (not profName or profName == "") and base.professionName and base.professionName ~= "" then
				profName = base.professionName
			end
		end
	end
	if (not profName or profName == "") and profID and C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName then
		local ok, display = pcall(C_TradeSkillUI.GetTradeSkillDisplayName, profID)
		if ok and display and display ~= "" then profName = display end
	end
	return profID, (profName and profName ~= "") and profName or "Professions"
end

-- Cached lookup of this character's scanned recipes by recipeID.
local scannedByID, scannedVersion
local function scanEntryFor(recipeID)
	if not (ns.Scans and ns.Scans.Mine) then return end
	local ver = ns.Scans.Version and ns.Scans.Version() or 0
	if not scannedByID or scannedVersion ~= ver then
		scannedByID, scannedVersion = {}, ver
		for _, entry in ipairs(ns.Scans.Mine()) do
			if entry.recipeID and not scannedByID[entry.recipeID] then
				scannedByID[entry.recipeID] = entry
			end
		end
	end
	return scannedByID[recipeID]
end

local function normalizeMats(mats)
	if type(mats) ~= "table" or #mats == 0 then return nil end
	local out = {}
	for _, mat in ipairs(mats) do
		local id = tonumber(mat.itemID)
		local qty = tonumber(mat.qty)
		if id and qty and qty > 0 then
			out[#out + 1] = { itemID = id, qty = qty }
		end
	end
	return #out > 0 and out or nil
end

local function buildSyntheticSchematic(entry)
	local mats = entry and entry.mats
	if type(mats) ~= "table" or #mats == 0 then return end
	local slots = {}
	for i, mat in ipairs(mats) do
		if mat.itemID and mat.qty and mat.qty > 0 then
			slots[i] = {
				required = true,
				quantityRequired = mat.qty,
				reagents = { { itemID = mat.itemID } },
			}
		end
	end
	if #slots == 0 then return end
	return {
		quantityMin = math.max(tonumber(entry.qtyMin) or 1, 1),
		quantityMax = math.max(tonumber(entry.qtyMax) or tonumber(entry.qtyMin) or 1, 1),
		reagentSlotSchematics = slots,
	}
end

-- Whether Craft Queue is active in this game version (WoW Forever).
function CraftQueue.Enabled()
	return not ns.QUALITY_CRAFTING
end

-- Cleans up persisted queue entries on addon load.
function CraftQueue.Init()
	local list = queueList()
	for i = #list, 1, -1 do
		local e = list[i]
		if type(e) ~= "table" or not tonumber(e.recipeID) or not tonumber(e.qty) or e.qty < 0 then
			table.remove(list, i)
		else
			e.recipeID = tonumber(e.recipeID)
			e.qty = clampNonNeg(e.qty)
			e.professionName = (type(e.professionName) == "string" and e.professionName ~= "")
				and e.professionName or "Professions"
		end
	end
end

function CraftQueue.Entries()
	if not CraftQueue.Enabled() then return {} end
	return queueList()
end

function CraftQueue.Count()
	if not CraftQueue.Enabled() then return 0 end
	return #queueList()
end

function CraftQueue.TotalCrafts()
	if not CraftQueue.Enabled() then return 0 end
	local total = 0
	for _, entry in ipairs(queueList()) do
		total = total + (entry.qty or 0)
	end
	return total
end

function CraftQueue.QtyOf(recipeID)
	if not (CraftQueue.Enabled() and recipeID) then return 0 end
	local _, entry = findIndex(queueList(), recipeID)
	return entry and entry.qty or 0
end

-- Adds `qty` crafts of `info` ({ recipeID, name, icon, itemID, professionID,
-- professionName, mats, qtyMin, qtyMax }) to the queue. Separate from shopping.
function CraftQueue.Add(info, qty)
	if not CraftQueue.Enabled() then return false end
	local recipeID = info and tonumber(info.recipeID)
	if not recipeID then return false end
	local add = clampQty(qty or 1)
	local profID, profName = resolveProfession(recipeID, info)
	local list = queueList()
	local _, entry = findIndex(list, recipeID)
	local mats = normalizeMats(info.mats)
	if entry then
		entry.qty = clampQty(entry.qty + add)
		if info.name and info.name ~= "" then entry.name = info.name end
		if info.icon then entry.icon = info.icon end
		if info.itemID then entry.itemID = info.itemID end
		if profID then entry.professionID = profID end
		if profName and profName ~= "" then entry.professionName = profName end
		if mats then entry.mats = mats end
		if info.qtyMin then entry.qtyMin = info.qtyMin end
		if info.qtyMax then entry.qtyMax = info.qtyMax end
		say(format("Queued +%dx %s (%d in queue).", add, entry.name or "Craft", entry.qty))
	else
		entry = {
			recipeID = recipeID,
			qty = add,
			name = (info.name and info.name ~= "") and info.name or ("Recipe " .. recipeID),
			icon = info.icon,
			itemID = info.itemID,
			professionID = profID,
			professionName = profName,
			mats = mats,
			qtyMin = info.qtyMin or 1,
			qtyMax = info.qtyMax or info.qtyMin or 1,
		}
		list[#list + 1] = entry
		say(format("Queued %dx %s.", add, entry.name))
	end
	notify()
	return true
end

function CraftQueue.AddFromModel(model, qty)
	if not (model and model.kind == "craft" and model.recipeID) then return false end
	local mats = {}
	for _, mat in ipairs(model.materials or {}) do
		if mat.itemID and mat.qty and mat.qty > 0 then
			mats[#mats + 1] = { itemID = mat.itemID, qty = mat.qty }
		end
	end
	local qtyMin, qtyMax = 1, 1
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then
		local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, model.recipeID, false)
		if ok and schem then
			qtyMin = schem.quantityMin or 1
			qtyMax = schem.quantityMax or qtyMin
		end
	end
	return CraftQueue.Add({
		recipeID = model.recipeID,
		name = model.title,
		icon = model.icon,
		itemID = model.output and model.output.itemID,
		mats = mats,
		qtyMin = qtyMin,
		qtyMax = qtyMax,
	}, qty)
end

function CraftQueue.BestRowInfo(row)
	local entry = row and row.entry
	if not (entry and entry.recipeID) then return end
	local mats = {}
	for _, other in ipairs(entry.others or {}) do
		if other.itemIDs and other.itemIDs[1] and other.qty and other.qty > 0 then
			mats[#mats + 1] = { itemID = other.itemIDs[1], qty = other.qty }
		end
	end
	local schem = entry.schematic or {}
	return {
		recipeID = entry.recipeID,
		name = row.itemName or entry.name,
		icon = entry.icon,
		itemID = row.output and row.output.itemID,
		professionID = entry.professionID,
		mats = mats,
		qtyMin = schem.quantityMin or 1,
		qtyMax = schem.quantityMax or schem.quantityMin or 1,
	}
end

function CraftQueue.AddFromBestRow(row, qty)
	local info = CraftQueue.BestRowInfo(row)
	if not info then return false end
	return CraftQueue.Add(info, qty)
end

function CraftQueue.SetQty(recipeID, qty)
	if not CraftQueue.Enabled() then return false end
	local _, entry = findIndex(queueList(), recipeID)
	if not entry then return false end
	entry.qty = clampNonNeg(qty)
	notify()
	return true
end

function CraftQueue.Adjust(recipeID, delta)
	if not CraftQueue.Enabled() then return false end
	local _, entry = findIndex(queueList(), recipeID)
	if not entry then return false end
	return CraftQueue.SetQty(recipeID, (entry.qty or 0) + (delta or 0))
end

function CraftQueue.Remove(recipeID)
	if not CraftQueue.Enabled() then return false end
	local list = queueList()
	local index = findIndex(list, recipeID)
	if not index then return false end
	table.remove(list, index)
	notify()
	return true
end

function CraftQueue.Clear(professionName)
	if not CraftQueue.Enabled() then return 0 end
	local list = queueList()
	if #list == 0 then return 0 end
	local removed = 0
	if not professionName then
		removed = #list
		wipe(list)
		say(format("Cleared Craft Queue (%d recipe%s).", removed, removed == 1 and "" or "s"))
	else
		for i = #list, 1, -1 do
			if (list[i].professionName or "Professions") == professionName then
				table.remove(list, i)
				removed = removed + 1
			end
		end
		if removed > 0 then
			say(format("Cleared %s from Craft Queue.", professionName))
		end
	end
	notify()
	return removed
end

-- Auto-decrements when a queued recipe finishes crafting, stopping at 0 so the row stays visible.
function CraftQueue.Crafted(recipeID)
	if not (CraftQueue.Enabled() and recipeID) then return false end
	local _, entry = findIndex(queueList(), recipeID)
	if not entry or (entry.qty or 0) <= 0 then return false end
	entry.qty = entry.qty - 1
	if entry.qty <= 0 then
		entry.qty = 0
		say(ns.Color("good", format("Finished queued %s.", entry.name or "craft")))
	end
	notify()
	return true
end

-- Resolves a recipe schematic usable with Model.Missing / Model.MissingForAll.
function CraftQueue.SchematicFor(entry)
	if not entry then return end
	local scan = scanEntryFor(entry.recipeID)
	if scan and scan.schematic and scan.schematic.reagentSlotSchematics then
		return scan.schematic, scan
	end
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then
		local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, entry.recipeID, false)
		if ok and schem and schem.reagentSlotSchematics and #schem.reagentSlotSchematics > 0 then
			return schem, scan
		end
	end
	return buildSyntheticSchematic(entry), scan
end

local function countCraftable(schematic, useBank)
	if not (schematic and schematic.reagentSlotSchematics) then return 0 end
	local total
	for _, slot in ipairs(schematic.reagentSlotSchematics) do
		if slot.required and slot.quantityRequired and slot.quantityRequired > 0 then
			local have = 0
			for _, reagent in ipairs(slot.reagents or {}) do
				if reagent.itemID then
					local bags, bank = ns.Model.InBags(reagent.itemID)
					have = have + bags + (useBank and bank or 0)
				end
			end
			local can = math.floor(have / slot.quantityRequired)
			total = total and math.min(total, can) or can
		end
	end
	return total or 0
end

local function estimateCostAndProfit(entry, schematic, scan)
	if not (schematic and schematic.reagentSlotSchematics and ns.Prices) then return nil, nil end
	local unitCost = 0
	for _, slot in ipairs(schematic.reagentSlotSchematics) do
		if slot.required and slot.quantityRequired and slot.quantityRequired > 0 then
			local best
			for _, reagent in ipairs(slot.reagents or {}) do
				local price = reagent.itemID and ns.Prices.Material(reagent.itemID)
				if price and (not best or price < best) then best = price end
			end
			if not best then
				unitCost = nil
				break
			end
			unitCost = unitCost + best * slot.quantityRequired
		end
	end
	if not unitCost then return nil, nil end
	local totalCost = unitCost * entry.qty
	local itemID = entry.itemID or (scan and scan.outputs and scan.outputs[1] and scan.outputs[1].itemID)
	if not itemID then return totalCost, nil end
	local link = (scan and scan.outputs and scan.outputs[1] and scan.outputs[1].link) or ("item:" .. itemID)
	local sale = ns.Prices.Sale(link, itemID)
	if not sale then return totalCost, nil end
	local made = ((schematic.quantityMin or 1) + (schematic.quantityMax or schematic.quantityMin or 1)) / 2
	local net = ns.Prices.NetProceeds and ns.Prices.NetProceeds(link, itemID, sale, made)
		or (made * sale * (ns.db and ns.db.ahCut and (1 - ns.AH_CUT) or 1))
	return totalCost, (net - unitCost) * entry.qty
end

-- Returns evaluation table for one queued entry: { schematic, canMake,
-- canMakeWithBank, missing, cost, profit, status }.
function CraftQueue.EvaluateEntry(entry)
	local schematic, scan = CraftQueue.SchematicFor(entry)
	local qty = entry and entry.qty or 0
	if qty <= 0 then
		return {
			schematic = schematic,
			canMake = schematic and countCraftable(schematic, false) or 0,
			canMakeWithBank = schematic and countCraftable(schematic, true) or 0,
			missing = {},
			status = "done",
		}
	end
	if not schematic then
		return {
			canMake = 0,
			canMakeWithBank = 0,
			missing = {},
			status = "unknown",
		}
	end
	local canMake = countCraftable(schematic, false)
	local canWithBank = countCraftable(schematic, true)
	local missing = ns.Model.Missing(schematic, {}, nil, qty)
	local cost, profit = estimateCostAndProfit(entry, schematic, scan)
	local status
	if canMake >= entry.qty then
		status = "ready"
	elseif canWithBank >= entry.qty then
		status = "bank"
	elseif canMake > 0 then
		status = "partial"
	elseif canWithBank > 0 then
		status = "bankPartial"
	else
		status = "missing"
	end
	return {
		schematic = schematic,
		canMake = canMake,
		canMakeWithBank = canWithBank,
		missing = missing,
		cost = cost,
		profit = profit,
		status = status,
	}
end

-- Computes combined missing materials across the whole queue (or one
-- profession), sharing bag/bank stock and following Chains across jobs.
function CraftQueue.MissingForQueue(professionName)
	local jobs, totalCrafts, recipeCount, unresolved = {}, 0, 0, 0
	for _, entry in ipairs(CraftQueue.Entries()) do
		if (entry.qty or 0) > 0 and (not professionName or (entry.professionName or "Professions") == professionName) then
			recipeCount = recipeCount + 1
			totalCrafts = totalCrafts + entry.qty
			local schematic = CraftQueue.SchematicFor(entry)
			if schematic then
				jobs[#jobs + 1] = { schematic = schematic, provided = {}, overrides = nil, crafts = entry.qty }
			else
				unresolved = unresolved + 1
			end
		end
	end
	if #jobs == 0 then return {}, totalCrafts, recipeCount, unresolved end
	return ns.Model.MissingForAll(jobs), totalCrafts, recipeCount, unresolved
end

local function mergeMissing(lists)
	local merged, byID = {}, {}
	for _, list in ipairs(lists) do
		for _, mat in ipairs(list or {}) do
			local entry = byID[mat.itemID]
			if not entry then
				entry = { itemID = mat.itemID, qty = 0 }
				byID[mat.itemID] = entry
				merged[#merged + 1] = entry
			end
			entry.qty = entry.qty + mat.qty
		end
	end
	return merged
end

local function addUnique(list, seen, value)
	if value and not seen[value] then
		seen[value] = true
		list[#list + 1] = value
	end
end

-- Computes per-shopping-list missing & remaining-to-add groups across active
-- queued recipes, sharing bag/bank stock across all groups.
function CraftQueue.ShopGroups(professionName)
	local byList, order, stock = {}, {}, {}
	local totalCrafts, recipeCount, unresolved = 0, 0, 0
	local perProf = ns.db and ns.db.listPerProfession
	local target = ns.Shopping and ns.Shopping.ListTarget and ns.Shopping.ListTarget()
	for _, entry in ipairs(CraftQueue.Entries()) do
		local prof = entry.professionName or "Professions"
		if (entry.qty or 0) > 0 and (not professionName or prof == professionName) then
			recipeCount = recipeCount + 1
			totalCrafts = totalCrafts + entry.qty
			local profArg = perProf and prof or professionName
			local listName = ns.Shopping.ListName(profArg)
			local group = byList[listName]
			if not group then
				group = {
					listName = listName,
					profName = profArg,
					source = profArg and ("queue:" .. profArg) or "queue",
					covered = {},
					coveredSeen = {},
					jobs = {},
					crafts = 0,
				}
				addUnique(group.covered, group.coveredSeen, group.source)
				addUnique(group.covered, group.coveredSeen, "queue")
				byList[listName] = group
				order[#order + 1] = group
			end
			addUnique(group.covered, group.coveredSeen, "queue:" .. prof)
			if ns.Shopping.RecipeSource then
				addUnique(group.covered, group.coveredSeen, ns.Shopping.RecipeSource(entry.recipeID))
			end
			group.crafts = group.crafts + entry.qty
			local schematic = CraftQueue.SchematicFor(entry)
			if schematic then
				group.jobs[#group.jobs + 1] = { schematic = schematic, provided = {}, overrides = nil, crafts = entry.qty }
			else
				unresolved = unresolved + 1
			end
		end
	end

	local groups = {}
	for _, group in ipairs(order) do
		group.missing = #group.jobs > 0 and ns.Model.MissingForAll(group.jobs, stock) or {}
		group.toAdd = (target == "own" or target == "auctionator") and ns.Shopping.ToAddCovered
			and ns.Shopping.ToAddCovered(group.missing, group.listName, group.covered)
			or group.missing
		group.forText = group.profName
			and format("%s queue (%s)", group.profName, craftsText(group.crafts))
			or format("craft queue (%s)", craftsText(group.crafts))
		groups[#groups + 1] = group
	end
	return groups, totalCrafts, recipeCount, unresolved
end

-- Returns combined totals & lists: missingTotal, toAddTotal, toAddList, missingList, totalCrafts.
function CraftQueue.ShopSummary(professionName)
	local groups, totalCrafts = CraftQueue.ShopGroups(professionName)
	local allMissing, allToAdd = {}, {}
	for _, group in ipairs(groups) do
		allMissing[#allMissing + 1] = group.missing
		allToAdd[#allToAdd + 1] = group.toAdd
	end
	local missingList = mergeMissing(allMissing)
	local toAddList = mergeMissing(allToAdd)
	local missingTotal = ns.Shopping and ns.Shopping.Total and ns.Shopping.Total(missingList) or 0
	local toAddTotal = ns.Shopping and ns.Shopping.Total and ns.Shopping.Total(toAddList) or 0
	return missingTotal, toAddTotal, toAddList, missingList, totalCrafts
end

-- Sends only not-yet-covered missing materials for the queue (or one profession)
-- to each matching shopping list, or copies one combined TSM search.
function CraftQueue.ShopForQueue(professionName)
	if not CraftQueue.Enabled() then return end
	local groups, totalCrafts, recipeCount, unresolved = CraftQueue.ShopGroups(professionName)
	if recipeCount == 0 then
		say("Your craft queue is empty.")
		return
	end
	local allMissing, toAddTotal, missingTotal = {}, 0, 0
	for _, group in ipairs(groups) do
		allMissing[#allMissing + 1] = group.missing
		missingTotal = missingTotal + ns.Shopping.Total(group.missing)
		toAddTotal = toAddTotal + ns.Shopping.Total(group.toAdd)
	end
	if missingTotal == 0 and unresolved > 0 then
		say(ns.Color("warning", "Open the queued recipe's profession once so Craftonomics can read its materials."))
		return
	end
	local forText = professionName
		and format("%s queue (%s)", professionName, craftsText(totalCrafts))
		or format("craft queue (%s)", craftsText(totalCrafts))
	if ns.Shopping.ListTarget() == "tsm" then
		ns.Shopping.AddMissing(mergeMissing(allMissing), forText)
		return
	end
	if missingTotal == 0 then
		say(format("Nothing missing for %s.", forText))
		return
	end
	if toAddTotal == 0 then
		local phrase = #groups == 1 and ns.Shopping.ListPhrase(groups[1].listName):gsub("^%l", string.upper)
			or "Your shopping lists"
		say(format("%s already %s what's missing for %s.", phrase, #groups == 1 and "has" or "have", forText))
		return
	end
	for _, group in ipairs(groups) do
		if #group.toAdd > 0 then
			ns.Shopping.AddParts({ { source = group.source, covered = group.covered, missing = group.missing } },
				group.forText, group.listName)
		end
	end
end

function CraftQueue.ShopForEntry(entry)
	if not (CraftQueue.Enabled() and entry) or (entry.qty or 0) <= 0 then return end
	local schematic = CraftQueue.SchematicFor(entry)
	if not schematic then
		say(ns.Color("warning", "Open this recipe's profession once so Craftonomics can read its materials."))
		return
	end
	local missing = ns.Model.Missing(schematic, {}, nil, entry.qty)
	local profArg = (ns.db and ns.db.listPerProfession) and entry.professionName or nil
	local listName = ns.Shopping.ListName(profArg)
	local source = ns.Shopping and ns.Shopping.RecipeSource and ns.Shopping.RecipeSource(entry.recipeID)
	local prof = entry.professionName or "Professions"
	local covered = { source, "queue:" .. prof, "queue" }
	ns.Shopping.AddParts({ { source = source, covered = covered, missing = missing } }, craftsText(entry.qty), listName)
end

---------------------------------------------------------------------------
-- Menus and custom amount popups
---------------------------------------------------------------------------

local function popupEditBox(popup)
	return popup.GetEditBox and popup:GetEditBox() or popup.editBox
end

local function acceptCustomAdd(text, info)
	local qty = tonumber(text)
	if not qty or qty < 1 then return end
	qty = clampQty(qty)
	customCrafts = qty
	CraftQueue.Add(info, qty)
end

StaticPopupDialogs.CRAFTONOMICS_QUEUE_CRAFTS = {
	text = "Queue how many crafts?",
	button1 = OKAY,
	button2 = CANCEL,
	hasEditBox = true,
	maxLetters = #tostring(999),
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	OnShow = function(self)
		local editBox = popupEditBox(self)
		editBox:SetNumeric(true)
		editBox:SetText(tostring(customCrafts or ""))
		editBox:HighlightText()
	end,
	OnAccept = function(self, info)
		acceptCustomAdd(popupEditBox(self):GetText(), info)
	end,
	EditBoxOnEnterPressed = function(editBox, info)
		acceptCustomAdd(editBox:GetText(), info)
		editBox:GetParent():Hide()
	end,
	EditBoxOnEscapePressed = function(editBox)
		editBox:GetParent():Hide()
	end,
}

local function acceptSetAmount(text, entry)
	local qty = tonumber(text)
	if not qty then return end
	CraftQueue.SetQty(entry.recipeID, qty)
end

StaticPopupDialogs.CRAFTONOMICS_QUEUE_SET = {
	text = "Set queued crafts for %s:",
	button1 = OKAY,
	button2 = CANCEL,
	hasEditBox = true,
	maxLetters = #tostring(999),
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	OnShow = function(self, entry)
		local editBox = popupEditBox(self)
		editBox:SetNumeric(true)
		editBox:SetText(tostring(entry and entry.qty or 1))
		editBox:HighlightText()
	end,
	OnAccept = function(self, entry)
		acceptSetAmount(popupEditBox(self):GetText(), entry)
	end,
	EditBoxOnEnterPressed = function(editBox, entry)
		acceptSetAmount(editBox:GetText(), entry)
		editBox:GetParent():Hide()
	end,
	EditBoxOnEscapePressed = function(editBox)
		editBox:GetParent():Hide()
	end,
}

function CraftQueue.PromptCustomAdd(info)
	StaticPopup_Show("CRAFTONOMICS_QUEUE_CRAFTS", nil, nil, info)
end

function CraftQueue.PromptSetAmount(entry)
	if not entry then return end
	StaticPopup_Show("CRAFTONOMICS_QUEUE_SET", entry.name or "Craft", nil, entry)
end

-- Submenu items for BestCraftsList row actions: presets, custom amount, and opening the queue.
function CraftQueue.AddQueueCounts(root, info)
	root:CreateTitle("Add to Craft Queue")
	local counts = { unpack(PRESET_CRAFTS) }
	if customCrafts and not tContains(counts, customCrafts) then
		counts[#counts + 1] = customCrafts
		table.sort(counts)
	end
	for _, qty in ipairs(counts) do
		root:CreateButton(craftsText(qty), function() CraftQueue.Add(info, qty) end)
	end
	root:CreateButton("Other amount...", function() CraftQueue.PromptCustomAdd(info) end)
	root:CreateDivider()
	root:CreateButton("Open Craft Queue", function()
		if ns.CraftQueueWindow then ns.CraftQueueWindow.Show() end
	end)
end
