-- Craftonomics: per-character craft queue for Retail and WoW Forever. Tracks
-- queued recipes and remaining counts, evaluates how many you can make from
-- bags/bank/warband bank, auto-counts down as you craft, and shops for missing
-- materials across the whole queue at once.
local _, ns = ...

local CraftQueue = {}
ns.CraftQueue = CraftQueue

local format = string.format

local PRESET_CRAFTS = { 1, 5, 10 }
local SCAN_OWNER = "craftqueue"
local CACHE_FRESH_SECONDS = 30
local customCrafts

-- Live AH tier snapshots kept in memory until logout or ClearLivePrices:
-- itemID -> { commodity, rows, totalAvail, lowest, at }.
local liveDepth = {}
local liveScannedAt = nil
local scanState = nil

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

local function validIcon(icon)
	return (icon and icon ~= 0 and icon ~= "") and icon or nil
end

local function findIndex(list, recipeID)
	for i, entry in ipairs(list) do
		if entry.recipeID == recipeID then return i, entry end
	end
end

local function partitionByProfession(list)
	local order, byProf = {}, {}
	for _, entry in ipairs(list) do
		local prof = entry.professionName or "Professions"
		local group = byProf[prof]
		if not group then
			group = {}
			byProf[prof] = group
			order[#order + 1] = prof
		end
		group[#group + 1] = entry
	end
	return order, byProf
end

local function flattenGroups(list, order, byProf)
	local n = 0
	for _, prof in ipairs(order) do
		for _, entry in ipairs(byProf[prof]) do
			n = n + 1
			list[n] = entry
		end
	end
	for i = #list, n + 1, -1 do list[i] = nil end
end

local function resolveProfession(recipeID, info)
	local profID = info and info.professionID
	local profName = info and info.professionName
	if C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoByRecipeID then
		local ok, part = pcall(C_TradeSkillUI.GetProfessionInfoByRecipeID, recipeID)
		if ok and part then
			local parent = part.parentProfessionID and part.parentProfessionID > 0 and part.parentProfessionID
			local baseID = parent or (part.professionID and part.professionID > 0 and part.professionID)
			if parent then
				profID = parent
				if part.parentProfessionName and part.parentProfessionName ~= "" then
					profName = part.parentProfessionName
				elseif profID ~= (info and info.professionID) then
					profName = nil
				end
			elseif not profID and baseID then
				profID = baseID
			end
			if (not profName or profName == "") then
				if part.parentProfessionName and part.parentProfessionName ~= "" then
					profName = part.parentProfessionName
				elseif profID and C_TradeSkillUI.GetTradeSkillDisplayName then
					local okName, display = pcall(C_TradeSkillUI.GetTradeSkillDisplayName, profID)
					if okName and display and display ~= "" then profName = display end
				elseif not parent and part.professionName and part.professionName ~= "" then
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

local function copyPicks(picks)
	if type(picks) ~= "table" then return nil end
	local out = {}
	for slotIndex, itemID in pairs(picks) do
		local idx = tonumber(slotIndex)
		local id = tonumber(itemID)
		if idx and id and id > 0 then out[idx] = id end
	end
	return next(out) and out or nil
end

local function picksEqual(a, b)
	if not a and not b then return true end
	if not a or not b then return false end
	for k, v in pairs(a) do
		if b[k] ~= v then return false end
	end
	for k in pairs(b) do
		if a[k] == nil then return false end
	end
	return true
end

local function validPicksFor(picks, schematic)
	if not (type(picks) == "table" and schematic and schematic.reagentSlotSchematics) then return nil end
	local valid = {}
	for slotIndex, itemID in pairs(picks) do
		local slot = schematic.reagentSlotSchematics[slotIndex]
		if slot and slot.reagents then
			for _, reagent in ipairs(slot.reagents) do
				if reagent.itemID == itemID then
					valid[slotIndex] = itemID
					break
				end
			end
		end
	end
	return next(valid) and valid or nil
end

local function picksFor(entry, schematic, liveRow)
	local picks = validPicksFor(entry and entry.picks, schematic)
	if picks then return picks end
	if ns.QUALITY_CRAFTING and liveRow and liveRow.picks then
		return validPicksFor(liveRow.picks, schematic)
	end
end

-- Whether Craft Queue is active in this game version.
function CraftQueue.Enabled()
	return true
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
			e.icon = validIcon(e.icon)
			e.picks = copyPicks(e.picks)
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
-- professionName, mats, qtyMin, qtyMax, picks, quality, outputLink }) to the queue. Separate from shopping.
function CraftQueue.Add(info, qty)
	if not CraftQueue.Enabled() then return false end
	local recipeID = info and tonumber(info.recipeID)
	if not recipeID then return false end
	local add = clampQty(qty or 1)
	local profID, profName = resolveProfession(recipeID, info)
	local list = queueList()
	local _, entry = findIndex(list, recipeID)
	local mats = normalizeMats(info.mats)
	local picks = copyPicks(info.picks)
	local icon = validIcon(info.icon)
	if entry then
		entry.qty = clampQty(entry.qty + add)
		if info.name and info.name ~= "" then entry.name = info.name end
		if icon then entry.icon = icon end
		if info.itemID then entry.itemID = info.itemID end
		if profID then entry.professionID = profID end
		if profName and profName ~= "" then entry.professionName = profName end
		if mats then entry.mats = mats end
		if info.qtyMin then entry.qtyMin = info.qtyMin end
		if info.qtyMax then entry.qtyMax = info.qtyMax end
		if picks then entry.picks = picks end
		if info.quality then entry.quality = info.quality end
		if info.outputLink then entry.outputLink = info.outputLink end
		say(format("Queued +%dx %s (%d in queue).", add, entry.name or "Craft", entry.qty))
	else
		entry = {
			recipeID = recipeID,
			qty = add,
			name = (info.name and info.name ~= "") and info.name or ("Recipe " .. recipeID),
			icon = icon,
			itemID = info.itemID,
			professionID = profID,
			professionName = profName,
			mats = mats,
			qtyMin = info.qtyMin or 1,
			qtyMax = info.qtyMax or info.qtyMin or 1,
			picks = picks,
			quality = info.quality,
			outputLink = info.outputLink,
		}
		list[#list + 1] = entry
		say(format("Queued %dx %s.", add, entry.name))
	end
	notify()
	return true
end

function CraftQueue.AddFromModel(model, qty)
	if not (model and model.kind == "craft" and model.recipeID) then return false end
	local mats, picks, splitSlots = {}, {}, {}
	local isQualitySlot = ns.Blizzard and ns.Blizzard.IsQualitySlot
	for _, mat in ipairs(model.materials or {}) do
		if mat.itemID and mat.qty and mat.qty > 0 then
			mats[#mats + 1] = { itemID = mat.itemID, qty = mat.qty }
			if mat.slotIndex and mat.slot and isQualitySlot and isQualitySlot(mat.slot) then
				if picks[mat.slotIndex] or splitSlots[mat.slotIndex] then
					picks[mat.slotIndex] = nil
					splitSlots[mat.slotIndex] = true
				else
					picks[mat.slotIndex] = mat.itemID
				end
			end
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
		outputLink = model.output and model.output.link,
		quality = (model.output and model.output.quality) or (model.plan and model.plan.quality),
		picks = next(picks) and picks or nil,
		mats = mats,
		qtyMin = qtyMin,
		qtyMax = qtyMax,
	}, qty)
end

function CraftQueue.BestRowInfo(row)
	local entry = row and row.entry
	if not (entry and entry.recipeID) then return end
	local mats = {}
	for _, slot in ipairs(entry.slots or {}) do
		local itemID = (row.picks and row.picks[slot.slotIndex])
			or (slot.options and slot.options[1] and slot.options[1].itemID)
		if itemID and slot.qty and slot.qty > 0 then
			mats[#mats + 1] = { itemID = itemID, qty = slot.qty }
		end
	end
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
		outputLink = row.output and row.output.link,
		quality = row.quality,
		picks = copyPicks(row.picks),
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

-- Moves `recipeID` before (`after` false) or after (`after` true) `targetRecipeID`
-- within its profession group, preserving the order of profession groups.
function CraftQueue.Move(recipeID, targetRecipeID, after)
	if not (CraftQueue.Enabled() and recipeID and targetRecipeID and recipeID ~= targetRecipeID) then return false end
	local list = queueList()
	local order, byProf = partitionByProfession(list)
	local srcProf, srcIdx, tgtIdx
	for _, prof in ipairs(order) do
		for i, entry in ipairs(byProf[prof]) do
			if entry.recipeID == recipeID then srcProf, srcIdx = prof, i; break end
		end
		if srcProf then break end
	end
	if not srcProf then return false end
	local group = byProf[srcProf]
	for i, entry in ipairs(group) do
		if entry.recipeID == targetRecipeID then tgtIdx = i; break end
	end
	if not tgtIdx then return false end
	local dest = after and (tgtIdx + 1) or tgtIdx
	if dest == srcIdx or dest == srcIdx + 1 then return false end
	local entry = table.remove(group, srcIdx)
	if srcIdx < dest then dest = dest - 1 end
	table.insert(group, dest, entry)
	flattenGroups(list, order, byProf)
	notify()
	return true
end

-- Moves `recipeID` by `delta` (-1, 1, "top", or "bottom") within its profession group.
function CraftQueue.MoveStep(recipeID, delta)
	if not (CraftQueue.Enabled() and recipeID) then return false end
	local list = queueList()
	local order, byProf = partitionByProfession(list)
	for _, prof in ipairs(order) do
		local group = byProf[prof]
		for i, entry in ipairs(group) do
			if entry.recipeID == recipeID then
				local dest
				if delta == "top" then dest = 1
				elseif delta == "bottom" then dest = #group
				else dest = math.max(1, math.min(#group, i + (tonumber(delta) or 0))) end
				if dest == i then return false end
				table.remove(group, i)
				table.insert(group, dest, entry)
				flattenGroups(list, order, byProf)
				notify()
				return true
			end
		end
	end
	return false
end

-- Returns whether `recipeID` can move up or down within its profession group.
function CraftQueue.CanMove(recipeID)
	if not (CraftQueue.Enabled() and recipeID) then return false, false end
	local _, byProf = partitionByProfession(queueList())
	for _, group in pairs(byProf) do
		for i, entry in ipairs(group) do
			if entry.recipeID == recipeID then
				return i > 1, i < #group
			end
		end
	end
	return false, false
end

-- Moves profession group `profName` before or after `targetProfName`, keeping
-- each profession's internal recipe order intact.
function CraftQueue.MoveProfession(profName, targetProfName, after)
	if not (CraftQueue.Enabled() and profName and targetProfName and profName ~= targetProfName) then return false end
	local list = queueList()
	local order, byProf = partitionByProfession(list)
	local srcIdx, tgtIdx
	for i, p in ipairs(order) do
		if p == profName then srcIdx = i end
		if p == targetProfName then tgtIdx = i end
	end
	if not (srcIdx and tgtIdx) then return false end
	local dest = after and (tgtIdx + 1) or tgtIdx
	if dest == srcIdx or dest == srcIdx + 1 then return false end
	local moved = table.remove(order, srcIdx)
	if srcIdx < dest then dest = dest - 1 end
	table.insert(order, dest, moved)
	flattenGroups(list, order, byProf)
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
			if ns.Blizzard and ns.Blizzard.MakesScroll and ns.Blizzard.MakesScroll(entry.recipeID)
				and ns.Blizzard.ScrollSchematic then
				schem = ns.Blizzard.ScrollSchematic(schem)
			end
			return schem, scan
		end
	end
	return buildSyntheticSchematic(entry), scan
end

local function resolveEntryContext(entry)
	local schematic, scan = CraftQueue.SchematicFor(entry)
	local liveRow = entry and ns.BestCrafts and ns.BestCrafts.RowOf and ns.BestCrafts.RowOf(entry.recipeID)
	local picks = schematic and picksFor(entry, schematic, liveRow) or nil
	return schematic, scan, picks, liveRow
end

local function countCraftable(schematic, useBank, picks)
	if not (schematic and schematic.reagentSlotSchematics) then return 0 end
	local total
	for slotIndex, slot in ipairs(schematic.reagentSlotSchematics) do
		if slot.required and slot.quantityRequired and slot.quantityRequired > 0 then
			local pickedID = picks and picks[slotIndex]
			local have = 0
			if pickedID then
				local bags, bank = ns.Model.InBags(pickedID)
				have = bags + (useBank and bank or 0)
			else
				for _, reagent in ipairs(slot.reagents or {}) do
					if reagent.itemID then
						local bags, bank = ns.Model.InBags(reagent.itemID)
						have = have + bags + (useBank and bank or 0)
					end
				end
			end
			local can = math.floor(have / slot.quantityRequired)
			total = total and math.min(total, can) or can
		end
	end
	return total or 0
end

local function resolveOutput(entry, scan)
	local out
	if scan and scan.outputs then
		out = (entry.quality and scan.outputs[entry.quality]) or scan.outputs[scan.maxRank or 1] or scan.outputs[1]
	end
	local itemID = entry.itemID or (out and out.itemID)
	local link = entry.outputLink or (out and out.link) or (itemID and ("item:" .. itemID))
	return itemID, link
end

local function isAhMaterial(itemID)
	if not (itemID and itemID > 0) then return false end
	if ns.Prices and ns.Prices.IsBoundMaterial and ns.Prices.IsBoundMaterial(itemID) then return false end
	if ns.Prices and ns.Prices.BuysAtVendor and ns.Prices.BuysAtVendor(itemID) then return false end
	return true
end

local function slotMaterialID(slot, slotIndex, picks)
	local pickedID = picks and picks[slotIndex]
	if pickedID then return pickedID end
	local bestID, bestPrice
	for _, reagent in ipairs(slot.reagents or {}) do
		local id = reagent.itemID
		if id then
			local price = ns.Prices and ns.Prices.Material and ns.Prices.Material(id)
			if price and (not bestPrice or price < bestPrice) then
				bestID, bestPrice = id, price
			elseif not bestID then
				bestID = id
			end
		end
	end
	return bestID
end

-- Walks live AH tiers for `qty` units of `itemID`. Returns nil if `itemID` has
-- not been live-scanned; otherwise returns { total, unit, covered, available,
-- lowest, short, qty, scanned }.
local function tierCostFor(itemID, qty, fallbackUnit)
	local depth = itemID and liveDepth[itemID]
	if not depth then return nil end
	qty = math.max(tonumber(qty) or 0, 0)
	local remaining = qty
	local spent, covered, available = 0, 0, 0
	local lowest, lastUnit
	for _, row in ipairs(depth.rows or {}) do
		if depth.commodity or not row.mine then
			local q = math.max(tonumber(row.qty) or 1, 0)
			local p = tonumber(row.price)
			if q > 0 and p and p > 0 then
				local unit = depth.commodity and p or (p / q)
				if not lowest then lowest = unit end
				lastUnit = unit
				available = available + q
				if remaining > 0 then
					local take = math.min(remaining, q)
					spent = spent + take * unit
					covered = covered + take
					remaining = remaining - take
				end
			end
		end
	end
	local short = remaining > 0
	local tail = lastUnit or fallbackUnit
	local total, weightedUnit
	if qty == 0 then
		total, weightedUnit = 0, lowest or fallbackUnit or 0
	elseif remaining == 0 then
		total, weightedUnit = spent, spent / qty
	elseif tail then
		total = spent + remaining * tail
		weightedUnit = total / qty
	end
	return {
		itemID = itemID,
		total = total,
		unit = weightedUnit,
		covered = covered,
		available = available,
		lowest = lowest,
		short = short,
		qty = qty,
		scanned = true,
	}
end

local function liveSalePrice(link, itemID)
	local depth = itemID and liveDepth[itemID]
	if not (depth and depth.rows and depth.rows[1]) then return nil end
	if depth.commodity then return depth.lowest end
	local targetIlvl
	if ns.QUALITY_CRAFTING and link and C_Item and C_Item.GetDetailedItemLevelInfo then
		local ok, ilvl = pcall(C_Item.GetDetailedItemLevelInfo, link)
		if ok and type(ilvl) == "number" and ilvl > 0 then targetIlvl = ilvl end
	end
	local fallback
	for _, row in ipairs(depth.rows) do
		local p = tonumber(row.price)
		local q = math.max(tonumber(row.qty) or 1, 1)
		if p and p > 0 then
			local unit = p / q
			if not fallback then fallback = unit end
			if targetIlvl and row.itemLevel == targetIlvl then return unit end
		end
	end
	return fallback
end

local function netProceedsFor(link, itemID, sale, made)
	if not sale then return nil end
	if ns.Prices and ns.Prices.NetProceeds then
		return ns.Prices.NetProceeds(link, itemID, sale, made)
	end
	return made * sale * (ns.db and ns.db.ahCut and (1 - ns.AH_CUT) or 1)
end

local MAX_CHAIN_DEPTH = 6

-- Expands a recipe's required materials for `crafts` casts into the leaf
-- materials that will actually be bought under the active crafting strategy
-- (following Chains.Crafted on WoW Forever when "Craft myself" or "Cheapest way"
-- is enabled, matching Prices.Material and Chains.Missing).
local function expandRecipeMaterials(schematic, picks, crafts)
	local leaves, byID = {}, {}
	local useChains = ns.Chains and ns.Chains.Active and ns.Chains.Active()
		and ns.Chains.Crafted ~= nil
	local function addLeaf(id, qty)
		local row = byID[id]
		if not row then
			row = { itemID = id, qty = 0 }
			byID[id] = row
			leaves[#leaves + 1] = row
		end
		row.qty = row.qty + qty
	end
	local function visit(id, qty, depth, seen)
		if useChains and depth < MAX_CHAIN_DEPTH and not seen[id] then
			local recipe = (not ns.Chains.Cost or ns.Chains.Cost(id)) and ns.Chains.Crafted(id)
			if recipe and recipe.materials and (recipe.made or 0) > 0 then
				seen[id] = true
				local scale = qty / recipe.made
				for _, mat in ipairs(recipe.materials) do
					if mat.itemID and (mat.qty or 0) > 0 then
						visit(mat.itemID, mat.qty * scale, depth + 1, seen)
					end
				end
				seen[id] = nil
				return
			end
		end
		addLeaf(id, qty)
	end
	if schematic and schematic.reagentSlotSchematics then
		for slotIndex, slot in ipairs(schematic.reagentSlotSchematics) do
			if slot.required and slot.quantityRequired and slot.quantityRequired > 0 then
				local id = slotMaterialID(slot, slotIndex, picks)
				if id then
					visit(id, slot.quantityRequired * crafts, 0, {})
				end
			end
		end
	end
	return leaves
end

local function leafBaselineUnit(itemID)
	if not (itemID and ns.Prices) then return nil end
	if ns.Prices.Buy then
		local buy = ns.Prices.Buy(itemID)
		if buy then return buy end
	end
	return ns.Prices.Material and ns.Prices.Material(itemID) or nil
end

-- Aggregates total required quantities of every AH material across all active
-- queued recipes and computes one shared tier-weighted unit cost per material
-- so recipes sharing a material never double-count cheap listings.
function CraftQueue.BuildLiveDemand()
	if not next(liveDepth) then return nil end
	local demand = {}
	for _, entry in ipairs(CraftQueue.Entries()) do
		if (entry.qty or 0) > 0 then
			local schematic, _, picks = resolveEntryContext(entry)
			for _, mat in ipairs(expandRecipeMaterials(schematic, picks, entry.qty)) do
				if isAhMaterial(mat.itemID) then
					demand[mat.itemID] = (demand[mat.itemID] or 0) + mat.qty
				end
			end
		end
	end
	local info = {}
	for itemID, totalQty in pairs(demand) do
		if liveDepth[itemID] then
			local buyQty = math.max(math.ceil(totalQty - 1e-9), 1)
			local fallback = leafBaselineUnit(itemID)
			info[itemID] = tierCostFor(itemID, buyQty, fallback)
		end
	end
	return next(info) and info or nil
end

local function estimateCostAndProfit(entry, schematic, scan, picks, liveRow, demandInfo)
	local baseCost, baseProfit
	local matchedLive = liveRow and liveRow.cost and (not entry.picks or picksEqual(picks, liveRow.picks))
	local made = schematic and (((schematic.quantityMin or 1) + (schematic.quantityMax or schematic.quantityMin or 1)) / 2) or 1
	local outItemID, outLink = resolveOutput(entry, scan)
	local leaves = (schematic and schematic.reagentSlotSchematics) and expandRecipeMaterials(schematic, picks, entry.qty) or nil
	local flatSlotCost, allSlotsFlatPriced = 0, true

	if leaves and #leaves > 0 and ns.Prices then
		for _, mat in ipairs(leaves) do
			local price = leafBaselineUnit(mat.itemID)
			if not price then
				allSlotsFlatPriced = false
			else
				flatSlotCost = flatSlotCost + price * mat.qty
			end
		end
	else
		allSlotsFlatPriced = false
	end

	if matchedLive then
		local unitProfit = (ns.db and ns.db.countProcs) and liveRow.expected or liveRow.profit
		baseCost = liveRow.cost * entry.qty
		baseProfit = unitProfit and (unitProfit * entry.qty) or nil
	elseif allSlotsFlatPriced and leaves then
		baseCost = flatSlotCost
		if outItemID then
			local sale = ns.Prices.Sale(outLink, outItemID)
			if sale then
				local net = netProceedsFor(outLink, outItemID, sale, made)
				baseProfit = net and (net * entry.qty - baseCost) or nil
			end
		end
	end

	-- Apply live quantity-weighted material prices and live output sale price when scanned.
	if not next(liveDepth) then return baseCost, baseProfit, nil end
	local liveSlotCost, allSlotsLivePriced, anyMatLive, anyShort = 0, true, false, false
	local matDetails, seenDetail = {}, {}
	if leaves and #leaves > 0 and ns.Prices then
		for _, mat in ipairs(leaves) do
			local id = mat.itemID
			local qtyNeeded = mat.qty
			local flatUnit = leafBaselineUnit(id)
			local tier = id and demandInfo and demandInfo[id]
			if tier then
				anyMatLive = true
				if tier.short then anyShort = true end
				if tier.unit then
					liveSlotCost = liveSlotCost + tier.unit * qtyNeeded
				else
					allSlotsLivePriced = false
				end
				local multiTier = tier.lowest and tier.unit and tier.unit > tier.lowest * 1.005
				local shifted = flatUnit and tier.unit and math.abs(tier.unit - flatUnit) >= 1
					and (math.abs(tier.unit - flatUnit) / math.max(flatUnit, 1)) >= 0.005
				if not seenDetail[id] and (tier.short or multiTier or shifted) then
					seenDetail[id] = true
					matDetails[#matDetails + 1] = {
						itemID = id,
						need = qtyNeeded,
						queueNeed = tier.qty,
						unit = tier.unit,
						lowest = tier.lowest,
						baseUnit = flatUnit,
						available = tier.available,
						short = tier.short,
						multiTier = multiTier or false,
					}
				end
			else
				if flatUnit then
					liveSlotCost = liveSlotCost + flatUnit * qtyNeeded
				else
					allSlotsLivePriced = false
				end
			end
		end
	else
		allSlotsLivePriced = false
	end

	local outLiveSale = outItemID and liveSalePrice(outLink, outItemID) or nil
	if not anyMatLive and not outLiveSale then
		return baseCost, baseProfit, nil
	end

	local liveCost, liveProfit = baseCost, baseProfit
	if matchedLive and allSlotsFlatPriced and allSlotsLivePriced then
		local matDelta = liveSlotCost - flatSlotCost
		local savedShare = (ns.db and ns.db.countProcs and liveRow.procs and liveRow.procs.savedShare) or 0
		local saleDelta = 0
		if outLiveSale and outItemID then
			local baseSale = ns.Prices and ns.Prices.Sale and ns.Prices.Sale(outLink, outItemID)
			local baseNet = baseSale and netProceedsFor(outLink, outItemID, baseSale, made)
			local liveNet = netProceedsFor(outLink, outItemID, outLiveSale, made)
			if baseNet and liveNet then
				saleDelta = (liveNet - baseNet) * entry.qty
				if ns.db and ns.db.countProcs and liveRow.procs and liveRow.procs.multicraft and baseNet > 0 then
					saleDelta = saleDelta + liveRow.procs.multicraft * ((liveNet / baseNet) - 1) * entry.qty
				end
			end
		end
		liveCost = baseCost + matDelta
		if baseProfit then
			liveProfit = baseProfit - matDelta * (1 - savedShare) + saleDelta
		end
	elseif allSlotsLivePriced then
		liveCost = liveSlotCost
		if outItemID then
			local sale = outLiveSale or (ns.Prices and ns.Prices.Sale and ns.Prices.Sale(outLink, outItemID))
			if sale then
				local net = netProceedsFor(outLink, outItemID, sale, made)
				liveProfit = net and (net * entry.qty - liveCost) or nil
			end
		end
	end

	return liveCost, liveProfit, {
		live = true,
		baseCost = baseCost,
		baseProfit = baseProfit,
		outLiveSale = outLiveSale,
		short = anyShort,
		details = matDetails,
	}
end

-- Returns evaluation table for one queued entry: { schematic, canMake,
-- canMakeWithBank, missing, cost, profit, live, status }.
-- Pass `demandInfo` from CraftQueue.BuildLiveDemand() when evaluating the whole
-- queue so shared materials are aggregated once.
function CraftQueue.EvaluateEntry(entry, demandInfo)
	local schematic, scan, picks, liveRow = resolveEntryContext(entry)
	local qty = entry and entry.qty or 0
	local craftsFromBank = ns.Model and ns.Model.CRAFTS_FROM_BANK
	if qty <= 0 then
		local canMake = schematic and countCraftable(schematic, craftsFromBank, picks) or 0
		return {
			schematic = schematic,
			canMake = canMake,
			canMakeWithBank = schematic and (craftsFromBank and canMake or countCraftable(schematic, true, picks)) or 0,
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
	if demandInfo == nil and next(liveDepth) then
		demandInfo = CraftQueue.BuildLiveDemand()
	end
	local canMake = countCraftable(schematic, craftsFromBank, picks)
	local canWithBank = craftsFromBank and canMake or countCraftable(schematic, true, picks)
	local missing = ns.Model.Missing(schematic, {}, picks, qty)
	local cost, profit, live = estimateCostAndProfit(entry, schematic, scan, picks, liveRow, demandInfo)
	local status
	if canMake >= entry.qty then
		status = "ready"
	elseif not craftsFromBank and canWithBank >= entry.qty then
		status = "bank"
	elseif canMake > 0 then
		status = "partial"
	elseif not craftsFromBank and canWithBank > 0 then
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
		live = live,
		status = status,
	}
end

-- Walks live AH tiers for a list of missing `{ itemID, qty }` rows.
-- Returns total, baseTotal, anyLive, shorts ({ { itemID, need, available } }).
function CraftQueue.LiveBuyCost(items)
	local total, baseTotal, anyLive = 0, 0, false
	local shorts = {}
	for _, mat in ipairs(items or {}) do
		local id, qty = mat.itemID, mat.qty or 0
		if id and qty > 0 then
			local baseUnit = ns.Prices and ns.Prices.Buy and ns.Prices.Buy(id)
			if baseUnit then baseTotal = baseTotal + baseUnit * qty end
			if isAhMaterial(id) and liveDepth[id] then
				local tier = tierCostFor(id, qty, baseUnit)
				if tier then
					anyLive = true
					if tier.total then
						total = total + tier.total
					elseif baseUnit then
						total = total + baseUnit * qty
					end
					if tier.short then
						shorts[#shorts + 1] = { itemID = id, need = qty, available = tier.available }
					end
				elseif baseUnit then
					total = total + baseUnit * qty
				end
			elseif baseUnit then
				total = total + baseUnit * qty
			end
		end
	end
	return total, baseTotal, anyLive, shorts
end

function CraftQueue.TierCost(itemID, qty)
	local fallback = ns.Prices and ns.Prices.Material and ns.Prices.Material(itemID)
	return tierCostFor(itemID, qty, fallback)
end

local function storeDepth(itemID, results)
	if not (itemID and results) then return false end
	local rows = results.rows or {}
	local commodity = results.commodity == true
	local totalAvail, lowest = 0, nil
	for _, row in ipairs(rows) do
		if commodity or not row.mine then
			local q = math.max(tonumber(row.qty) or 1, 0)
			local p = tonumber(row.price)
			if q > 0 and p and p > 0 then
				local unit = commodity and p or (p / q)
				if not lowest then lowest = unit end
				totalAvail = totalAvail + q
			end
		end
	end
	liveDepth[itemID] = {
		commodity = commodity,
		rows = rows,
		totalAvail = totalAvail,
		lowest = lowest,
		at = time and time() or 0,
	}
	return rows[1] ~= nil
end

local function collectQueueScanItems()
	local items, seen = {}, {}
	local function addID(id)
		if type(id) == "number" and id > 0 and not seen[id] then
			seen[id] = true
			items[#items + 1] = id
		end
	end
	for _, entry in ipairs(CraftQueue.Entries()) do
		if (entry.qty or 0) > 0 then
			local schematic, scan, picks = resolveEntryContext(entry)
			for _, mat in ipairs(expandRecipeMaterials(schematic, picks, entry.qty)) do
				if isAhMaterial(mat.itemID) then addID(mat.itemID) end
			end
			local outID = resolveOutput(entry, scan)
			if outID and not (ns.BOP_RECIPES and ns.BOP_RECIPES[entry.recipeID]) then
				addID(outID)
			end
		end
	end
	return items
end

function CraftQueue.LiveScanState()
	local count = 0
	for _ in pairs(liveDepth) do count = count + 1 end
	return {
		scanning = scanState ~= nil,
		done = scanState and scanState.done or 0,
		total = scanState and scanState.total or 0,
		hasData = count > 0,
		count = count,
		scannedAt = liveScannedAt,
	}
end

function CraftQueue.StopLiveScan()
	if not scanState then return end
	local hadDone = scanState.done > 0
	scanState = nil
	if ns.AuctionSearch and ns.AuctionSearch.Drop then ns.AuctionSearch.Drop(SCAN_OWNER) end
	if hadDone then liveScannedAt = time and time() or 0 end
	notify()
end

function CraftQueue.ClearLivePrices()
	if scanState then
		scanState = nil
		if ns.AuctionSearch and ns.AuctionSearch.Drop then ns.AuctionSearch.Drop(SCAN_OWNER) end
	end
	wipe(liveDepth)
	liveScannedAt = nil
	notify()
end

-- Scans live AH listings for all queued materials and outputs, keeping depth
-- tiers in memory until logout or ClearLivePrices so Craft Queue recalculates
-- quantity-aware costs and profits.
function CraftQueue.ScanLivePrices()
	local Search = ns.AuctionSearch
	if not (Search and Search.IsOpen and Search.IsOpen()) then
		say("Open the auction house to scan queue prices.")
		return false
	end
	if Search.IsNeutral and Search.IsNeutral() then
		say("Neutral AH prices don't update crafting prices.")
		return false
	end
	local items = collectQueueScanItems()
	if #items == 0 then
		say("No auction house items to scan in your craft queue.")
		return false
	end
	if Search.Drop then Search.Drop(SCAN_OWNER) end
	local cur = { total = #items, done = 0, updated = 0 }
	scanState = cur
	local pending = {}
	for _, id in ipairs(items) do
		local itemKey = { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
		local info = C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(itemKey)
		local commodity = info and info.isCommodity
		local cached
		if Search.Cached then
			if commodity ~= nil then
				cached = Search.Cached(itemKey, commodity, CACHE_FRESH_SECONDS)
			else
				cached = Search.Cached(itemKey, true, CACHE_FRESH_SECONDS)
					or Search.Cached(itemKey, false, CACHE_FRESH_SECONDS)
			end
		end
		if cached then
			cur.done = cur.done + 1
			if storeDepth(id, cached) then cur.updated = cur.updated + 1 end
		else
			pending[#pending + 1] = { id = id, itemKey = itemKey, commodity = commodity }
		end
	end
	if #pending == 0 then
		scanState = nil
		liveScannedAt = time and time() or 0
		notify()
		return true
	end
	notify()
	for _, job in ipairs(pending) do
		Search.Request(SCAN_OWNER, job.itemKey, "auto", function(results)
			if scanState ~= cur then return end
			cur.done = cur.done + 1
			if results and storeDepth(job.id, results) then
				cur.updated = cur.updated + 1
			end
			if cur.done >= cur.total then
				scanState = nil
				liveScannedAt = time and time() or 0
			end
			notify()
		end, job.commodity)
	end
	return true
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
			local schematic, _, picks = resolveEntryContext(entry)
			if schematic then
				group.jobs[#group.jobs + 1] = { schematic = schematic, provided = {}, overrides = picks, crafts = entry.qty }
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
	local schematic, _, picks = resolveEntryContext(entry)
	if not schematic then
		say(ns.Color("warning", "Open this recipe's profession once so Craftonomics can read its materials."))
		return
	end
	local missing = ns.Model.Missing(schematic, {}, picks, entry.qty)
	local profArg = (ns.db and ns.db.listPerProfession) and entry.professionName or nil
	local listName = ns.Shopping.ListName(profArg)
	local source = ns.Shopping and ns.Shopping.RecipeSource and ns.Shopping.RecipeSource(entry.recipeID)
	local prof = entry.professionName or "Professions"
	local covered = { source, "queue:" .. prof, "queue" }
	ns.Shopping.AddParts({ { source = source, covered = covered, missing = missing } }, craftsText(entry.qty), listName)
end

-- Builds { { itemID, qty, isOutput } ... } for Shopping.SearchRecipe from a queued entry.
function CraftQueue.SearchEntriesFor(entry)
	if not entry then return {} end
	local schematic, scan, picks = resolveEntryContext(entry)
	local crafts = math.max(tonumber(entry.qty) or 1, 1)
	local list, byID = {}, {}
	local outID = resolveOutput(entry, scan)
	if outID and not (ns.BOP_RECIPES and ns.BOP_RECIPES[entry.recipeID]) then
		byID[outID] = { itemID = outID, qty = 1, isOutput = true }
		list[#list + 1] = byID[outID]
	end
	if schematic and schematic.reagentSlotSchematics then
		for slotIndex, slot in ipairs(schematic.reagentSlotSchematics) do
			if slot.required and slot.quantityRequired and slot.quantityRequired > 0 then
				local id = slotMaterialID(slot, slotIndex, picks)
				if id and id > 0 then
					local need = slot.quantityRequired * crafts
					if byID[id] then
						if not byID[id].isOutput then byID[id].qty = byID[id].qty + need end
					else
						local row = { itemID = id, qty = need }
						byID[id] = row
						list[#list + 1] = row
					end
				end
			end
		end
	end
	return list
end

function CraftQueue.SearchAHEntry(entry)
	if not (CraftQueue.Enabled() and entry and ns.Shopping and ns.Shopping.SearchRecipe) then return false end
	local entries = CraftQueue.SearchEntriesFor(entry)
	if #entries == 0 then
		say(ns.Color("warning", "Open this recipe's profession once so Craftonomics can read its materials."))
		return false
	end
	local ok, modeOrProblem = ns.Shopping.SearchRecipe(entries, entry.name)
	if not ok and modeOrProblem then say(modeOrProblem) end
	return ok, modeOrProblem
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

local ahEvents = CreateFrame("Frame")
ahEvents:RegisterEvent("AUCTION_HOUSE_SHOW")
ahEvents:RegisterEvent("AUCTION_HOUSE_CLOSED")
ahEvents:SetScript("OnEvent", function(_, event)
	if event == "AUCTION_HOUSE_CLOSED" and scanState then
		CraftQueue.StopLiveScan()
		return
	end
	if ns.CraftQueueWindow and ns.CraftQueueWindow.Refresh then ns.CraftQueueWindow.Refresh() end
end)
