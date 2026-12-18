-- Craftonomics: current-session crafting, processing, order, and disenchant log.
-- Keeps exact running per-recipe and per-material totals in ns.db.session
-- (persisting across /reload and resetting on fresh login or manual Reset),
-- alongside a bounded chronological activity log of individual casts.
local _, ns = ...

local SessionLog = {}
ns.SessionLog = SessionLog

local format = string.format
local MAX_LOG = 500

local watchers = {}

local function notify()
	for _, fn in ipairs(watchers) do
		pcall(fn)
	end
end

function SessionLog.Watch(fn)
	if type(fn) ~= "function" then return end
	for _, existing in ipairs(watchers) do
		if existing == fn then return end
	end
	watchers[#watchers + 1] = fn
end

local function itemLabel(itemID, fallback)
	if fallback and fallback ~= "" and fallback ~= "?" then return fallback end
	if itemID and itemID > 0 then
		if ns.Ledger and ns.Ledger.ItemName then
			local n = ns.Ledger.ItemName(itemID)
			if n and n ~= "" and n ~= "?" then return n end
		end
		if C_Item and C_Item.GetItemNameByID then
			local n = C_Item.GetItemNameByID(itemID)
			if n and n ~= "" then return n end
		end
		return "Item #" .. tostring(itemID)
	end
	return "Unknown"
end

local function validIcon(tex)
	return (tex and tex ~= 0 and tex ~= "") and tex or nil
end

-- Ensures ns.db.session has all fields needed for the session log.
function SessionLog.Ensure()
	if not ns.db then return nil end
	local s = ns.db.session
	if type(s) ~= "table" then
		s = { total = 0, crafts = 0 }
		ns.db.session = s
	end
	s.total = s.total or 0
	s.crafts = s.crafts or 0
	s.log = s.log or {}
	s.byRecipe = s.byRecipe or {}
	s.materialsIn = s.materialsIn or {}
	s.materialsOut = s.materialsOut or {}
	-- Repair any legacy "Recipe #0" placeholder titles and zero/empty icons in the current session.
	for _, group in pairs(s.byRecipe) do
		if group then
			if not validIcon(group.icon) then group.icon = nil end
			if group.name == "Recipe #0" then
				local outID, outName
				for key, out in pairs(group.outputs or {}) do
					outID = (out and tonumber(out.itemID)) or tonumber(tostring(key):match("^(%d+)"))
					outName = out and out.name
					if outID and outID > 0 then break end
				end
				if outID and outID > 0 then
					group.name = itemLabel(outID, outName)
				end
			end
		end
	end
	for _, entry in ipairs(s.log) do
		if entry then
			if not validIcon(entry.icon) then entry.icon = nil end
			if entry.name == "Recipe #0" and entry.outputs and entry.outputs[1] then
				entry.name = itemLabel(entry.outputs[1].itemID, entry.outputs[1].name)
			end
		end
	end
	return s
end

-- Clears the current session's totals, recipe summaries, and activity log.
function SessionLog.Reset()
	if not ns.db then return end
	ns.db.session = {
		total = 0,
		crafts = 0,
		log = {},
		byRecipe = {},
		materialsIn = {},
		materialsOut = {},
	}
	notify()
end

local function groupKeyAndTitle(op)
	local kind = op.kind or "craft"
	local recipeID = op.recipeID or 0
	local baseName = op.name
	if baseName == "" or baseName == "Recipe #0" then baseName = nil end
	if not baseName and recipeID > 0 and C_Spell and C_Spell.GetSpellName then
		baseName = C_Spell.GetSpellName(recipeID)
	end
	if kind == "process" then
		local inID = op.primaryInputID or (op.inputs and op.inputs[1] and op.inputs[1].itemID) or 0
		local title = baseName or "Processing"
		if inID > 0 then
			local inName = itemLabel(inID, op.primaryInputName or (op.inputs and op.inputs[1] and op.inputs[1].name))
			if inName and not title:lower():find(inName:lower(), 1, true) then
				local icon = not inName:find("|A:", 1, true) and ns.Blizzard and ns.Blizzard.ReagentQualityMarkup
					and ns.Blizzard.ReagentQualityMarkup(inID) or nil
				title = title .. ": " .. inName .. (icon and (" " .. icon) or "")
			end
		end
		return format("process:%d:%d", recipeID, inID), title, inID > 0 and inID or nil
	elseif kind == "disenchant" then
		local cost = op.cost or 0
		if cost > 0 and op.primaryInputID and op.primaryInputID > 0 then
			local inName = itemLabel(op.primaryInputID, op.primaryInputName)
			return format("disenchant:%d", op.primaryInputID), "Disenchant: " .. inName, op.primaryInputID
		end
		return "disenchant:0", "Disenchant (looted gear)", nil
	else
		local outID = op.outputs and op.outputs[1] and op.outputs[1].itemID or 0
		local title = baseName or (outID > 0 and itemLabel(outID, op.outputs[1].name)) or (kind == "order" and "Crafting order" or "Craft")
		local idPart = recipeID > 0 and recipeID or outID
		return format("%s:%d", kind, idPart), title, nil
	end
end

local function copyList(list, isOutput)
	local out = {}
	for _, entry in ipairs(list or {}) do
		if entry and entry.itemID and entry.itemID > 0 and (entry.qty or 0) > 0 then
			if isOutput then
				out[#out + 1] = {
					itemID = entry.itemID,
					name = itemLabel(entry.itemID, entry.name),
					rank = entry.rank or 0,
					qty = entry.qty,
					unit = entry.unit or 0,
					value = entry.value or ((entry.unit or 0) * entry.qty),
					sellTo = entry.sellTo,
					multicraft = entry.multicraft or 0,
				}
			else
				out[#out + 1] = {
					itemID = entry.itemID,
					name = itemLabel(entry.itemID, entry.name),
					qty = entry.qty,
					unit = entry.unit or 0,
					cost = entry.cost or ((entry.unit or 0) * entry.qty),
				}
			end
		end
	end
	return out
end

-- Records one completed operation (`craft`, `order`, `process`, or `disenchant`).
function SessionLog.Record(op)
	if not op then return end
	local s = SessionLog.Ensure()
	if not s then return end

	local t = op.t or time()
	local kind = op.kind or "craft"
	local recipeID = op.recipeID or 0
	local cost = op.cost or 0
	local value = op.value or 0
	local profit = op.profit ~= nil and op.profit or (value - cost)
	local inputs = copyList(op.inputs, false)
	local outputs = copyList(op.outputs, true)
	local returned = {}
	for _, ret in ipairs(op.returned or {}) do
		if ret and ret.itemID and ret.itemID > 0 and (ret.qty or 0) > 0 then
			returned[#returned + 1] = {
				itemID = ret.itemID,
				name = itemLabel(ret.itemID, ret.name),
				qty = ret.qty,
				value = ret.value or 0,
			}
		end
	end

	local key, title, primaryInputID = groupKeyAndTitle(op)
	local icon = validIcon(op.icon)
	if not icon then
		if primaryInputID then
			icon = validIcon(C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(primaryInputID))
		elseif outputs[1] and outputs[1].itemID then
			icon = validIcon(C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(outputs[1].itemID))
		elseif recipeID > 0 and C_Spell and C_Spell.GetSpellTexture then
			icon = validIcon(C_Spell.GetSpellTexture(recipeID))
		end
	end

	local group = s.byRecipe[key]
	if not group then
		group = {
			key = key,
			kind = kind,
			recipeID = recipeID,
			primaryInputID = primaryInputID,
			name = title,
			icon = icon,
			profession = op.profession,
			casts = 0,
			cost = 0,
			value = 0,
			profit = 0,
			multicraft = 0,
			lastAt = t,
			inputs = {},
			outputs = {},
			returned = {},
		}
		s.byRecipe[key] = group
	end
	group.casts = group.casts + 1
	group.cost = group.cost + cost
	group.value = group.value + value
	group.profit = group.profit + profit
	group.multicraft = (group.multicraft or 0) + (op.multicraft or 0)
	if t > (group.lastAt or 0) then group.lastAt = t end
	if not validIcon(group.icon) and icon then group.icon = icon end
	if not group.profession and op.profession then group.profession = op.profession end

	for _, inp in ipairs(inputs) do
		local gIn = group.inputs[inp.itemID]
		if not gIn then
			gIn = { itemID = inp.itemID, name = inp.name, qty = 0, cost = 0 }
			group.inputs[inp.itemID] = gIn
		end
		gIn.qty = gIn.qty + inp.qty
		gIn.cost = gIn.cost + inp.cost
		if inp.name and inp.name ~= "" then gIn.name = inp.name end

		local mIn = s.materialsIn[inp.itemID]
		if not mIn then
			mIn = { itemID = inp.itemID, name = inp.name, qty = 0, cost = 0 }
			s.materialsIn[inp.itemID] = mIn
		end
		mIn.qty = mIn.qty + inp.qty
		mIn.cost = mIn.cost + inp.cost
	end

	local function mergeSellTo(current, incoming)
		if not incoming then return current end
		if not current then return incoming end
		return current == incoming and current or "mixed"
	end

	for _, out in ipairs(outputs) do
		local oKey = format("%d:%d", out.itemID, out.rank or 0)
		local gOut = group.outputs[oKey]
		if not gOut then
			gOut = { itemID = out.itemID, rank = out.rank or 0, name = out.name, qty = 0, value = 0, sellTo = out.sellTo }
			group.outputs[oKey] = gOut
		else
			gOut.sellTo = mergeSellTo(gOut.sellTo, out.sellTo)
		end
		gOut.qty = gOut.qty + out.qty
		gOut.value = gOut.value + out.value
		if out.name and out.name ~= "" then gOut.name = out.name end

		local mOut = s.materialsOut[oKey]
		if not mOut then
			mOut = { itemID = out.itemID, rank = out.rank or 0, name = out.name, qty = 0, value = 0, sellTo = out.sellTo }
			s.materialsOut[oKey] = mOut
		else
			mOut.sellTo = mergeSellTo(mOut.sellTo, out.sellTo)
		end
		mOut.qty = mOut.qty + out.qty
		mOut.value = mOut.value + out.value
	end

	for _, ret in ipairs(returned) do
		local gRet = group.returned[ret.itemID]
		if not gRet then
			gRet = { itemID = ret.itemID, name = ret.name, qty = 0, value = 0 }
			group.returned[ret.itemID] = gRet
		end
		gRet.qty = gRet.qty + ret.qty
		gRet.value = gRet.value + ret.value
	end

	local log = s.log
	log[#log + 1] = {
		t = t,
		kind = kind,
		recipeID = recipeID,
		primaryInputID = primaryInputID,
		name = title,
		icon = icon,
		profession = op.profession,
		inputs = inputs,
		outputs = outputs,
		returned = returned,
		multicraft = op.multicraft or 0,
		cost = cost,
		value = value,
		profit = profit,
		unpricedInput = op.unpricedInput or nil,
		unpricedOutput = op.unpricedOutput or nil,
	}
	while #log > MAX_LOG do
		table.remove(log, 1)
	end

	notify()
end

-- Session summary for one recipeID (used by the profession side panel on
-- Processing recipes). Returns nil when the recipe hasn't been cast this session.
function SessionLog.RecipeSummary(recipeID)
	if not (recipeID and recipeID > 0 and ns.db and ns.db.session and ns.db.session.byRecipe) then
		return nil
	end
	local casts, cost, value, profit = 0, 0, 0, 0
	for _, group in pairs(ns.db.session.byRecipe) do
		if group.recipeID == recipeID then
			casts = casts + (group.casts or 0)
			cost = cost + (group.cost or 0)
			value = value + (group.value or 0)
			profit = profit + (group.profit or 0)
		end
	end
	if casts == 0 then return nil end
	return {
		casts = casts,
		cost = cost,
		value = value,
		profit = profit,
		roi = cost > 0 and (profit / cost) or nil,
	}
end

local function matchesEntry(entry, kindFilter, search)
	if kindFilter and kindFilter ~= "all" and entry.kind ~= kindFilter then return false end
	if not search or search == "" then return true end
	if (entry.name or ""):lower():find(search, 1, true) then return true end
	if (entry.profession or ""):lower():find(search, 1, true) then return true end
	for _, inp in pairs(entry.inputs or {}) do
		if (inp.name or itemLabel(inp.itemID)):lower():find(search, 1, true) then return true end
	end
	for _, out in pairs(entry.outputs or {}) do
		if (out.name or itemLabel(out.itemID)):lower():find(search, 1, true) then return true end
	end
	return false
end

local function sortedInputs(map)
	local list = {}
	for _, entry in pairs(map or {}) do
		local qty = entry.qty or 0
		local cost = entry.cost or 0
		list[#list + 1] = {
			itemID = entry.itemID,
			name = itemLabel(entry.itemID, entry.name),
			qty = qty,
			cost = cost,
			unit = qty > 0 and (cost / qty) or 0,
		}
	end
	table.sort(list, function(a, b)
		if a.cost ~= b.cost then return a.cost > b.cost end
		if a.qty ~= b.qty then return a.qty > b.qty end
		return a.itemID < b.itemID
	end)
	return list
end

local function sortedOutputs(map, totalValue)
	local list = {}
	for _, entry in pairs(map or {}) do
		local qty = entry.qty or 0
		local value = entry.value or 0
		list[#list + 1] = {
			itemID = entry.itemID,
			rank = entry.rank or 0,
			name = itemLabel(entry.itemID, entry.name),
			qty = qty,
			value = value,
			sellTo = entry.sellTo,
			unit = qty > 0 and (value / qty) or 0,
			share = (totalValue or 0) > 0 and (value / totalValue) or 0,
		}
	end
	table.sort(list, function(a, b)
		if a.value ~= b.value then return a.value > b.value end
		if a.qty ~= b.qty then return a.qty > b.qty end
		if a.itemID ~= b.itemID then return a.itemID < b.itemID end
		return (a.rank or 0) > (b.rank or 0)
	end)
	return list
end

local function sortedReturned(map)
	local list = {}
	for _, entry in pairs(map or {}) do
		local qty = entry.qty or 0
		local value = entry.value or 0
		list[#list + 1] = {
			itemID = entry.itemID,
			name = itemLabel(entry.itemID, entry.name),
			qty = qty,
			value = value,
			unit = qty > 0 and (value / qty) or 0,
		}
	end
	table.sort(list, function(a, b)
		if a.value ~= b.value then return a.value > b.value end
		if a.qty ~= b.qty then return a.qty > b.qty end
		return a.itemID < b.itemID
	end)
	return list
end

-- Grouped session summary for the Summary view + totals across matching groups.
function SessionLog.Summary(kindFilter, search)
	local s = SessionLog.Ensure()
	local q = search and search:lower() or ""
	local list = {}
	local totals = { casts = 0, ops = 0, cost = 0, value = 0, profit = 0, sellTo = {} }
	if not s then return list, totals end
	for _, group in pairs(s.byRecipe) do
		if matchesEntry(group, kindFilter, q) then
			local outs = sortedOutputs(group.outputs, group.value)
			for _, out in ipairs(outs) do
				if out.sellTo == "vendor" or out.sellTo == "disenchant" or out.sellTo == "ah" then
					totals.sellTo[out.sellTo] = true
				elseif out.sellTo == "mixed" then
					totals.sellTo.mixed = true
				elseif (out.value or 0) > 0 then
					totals.sellTo.ah = true
				end
			end
			local row = {
				key = group.key,
				kind = group.kind,
				recipeID = group.recipeID,
				primaryInputID = group.primaryInputID,
				name = group.name,
				icon = group.icon,
				profession = group.profession,
				casts = group.casts or 0,
				cost = group.cost or 0,
				value = group.value or 0,
				profit = group.profit or 0,
				roi = (group.cost or 0) > 0 and ((group.profit or 0) / group.cost) or nil,
				multicraft = group.multicraft or 0,
				lastAt = group.lastAt or 0,
				inputs = sortedInputs(group.inputs),
				outputs = outs,
				returned = sortedReturned(group.returned),
			}
			list[#list + 1] = row
			totals.casts = totals.casts + row.casts
			totals.ops = totals.ops + 1
			totals.cost = totals.cost + row.cost
			totals.value = totals.value + row.value
			totals.profit = totals.profit + row.profit
		end
	end
	if totals.cost > 0 then totals.roi = totals.profit / totals.cost end
	return list, totals
end

-- Chronological individual operations (newest first) matching `kindFilter` & `search`.
function SessionLog.Activity(kindFilter, search)
	local s = SessionLog.Ensure()
	local q = search and search:lower() or ""
	local list = {}
	if not s then return list end
	for i = #s.log, 1, -1 do
		local entry = s.log[i]
		if matchesEntry(entry, kindFilter, q) then
			list[#list + 1] = entry
		end
	end
	return list
end

-- Aggregated consumed inputs and received outputs across matching summary groups.
function SessionLog.MaterialTotals(kindFilter, search)
	local groups = SessionLog.Summary(kindFilter, search)
	local inMap, outMap = {}, {}
	local totalOutValue = 0
	for _, group in ipairs(groups) do
		for _, inp in ipairs(group.inputs) do
			local acc = inMap[inp.itemID]
			if not acc then
				acc = { itemID = inp.itemID, name = inp.name, qty = 0, cost = 0 }
				inMap[inp.itemID] = acc
			end
			acc.qty = acc.qty + inp.qty
			acc.cost = acc.cost + inp.cost
		end
		for _, out in ipairs(group.outputs) do
			local oKey = format("%d:%d", out.itemID, out.rank or 0)
			local acc = outMap[oKey]
			if not acc then
				acc = { itemID = out.itemID, rank = out.rank or 0, name = out.name, qty = 0, value = 0, sellTo = out.sellTo }
				outMap[oKey] = acc
			elseif out.sellTo then
				if not acc.sellTo then
					acc.sellTo = out.sellTo
				elseif acc.sellTo ~= out.sellTo then
					acc.sellTo = "mixed"
				end
			end
			acc.qty = acc.qty + out.qty
			acc.value = acc.value + out.value
			totalOutValue = totalOutValue + out.value
		end
	end
	return sortedInputs(inMap), sortedOutputs(outMap, totalOutValue)
end

-- Total number of operations recorded this session (for empty state detection).
function SessionLog.TotalCasts()
	local s = SessionLog.Ensure()
	if not s then return 0 end
	local casts = 0
	for _, group in pairs(s.byRecipe) do
		casts = casts + (group.casts or 0)
	end
	return casts
end
