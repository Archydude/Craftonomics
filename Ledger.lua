-- Craftonomics: the ledger's records. What you crafted, sold, posted and used up,
-- kept packed as text so a long history stays small in the saved variables, and
-- only unpacked while the Ledger window is open. Which sale paid for which craft
-- isn't kept: Ledger.Analyze works that out each time, oldest craft first.
local _, ns = ...

local Ledger = {}
ns.Ledger = Ledger

local format = string.format

local KEEP_DAYS = 90       -- days kept in full; older ones are rolled up by month
local DAY = 86400
local SEP = "\t"
local PRICE_SLACK = 1      -- copper a sale's price may differ from what was posted
local CRAFT_SLACK = 3600   -- seconds a sale may seem to come before its craft (a mail's time is rough)
local MONEY_FLOOR = 1      -- rounding of the amounts saved, in copper
-- How long an auction lasts, in hours, by the game's number for the time it was
-- posted for: Retail's, or WoW Forever's. One posted before that was saved counts
-- as up for the longest.
local POST_HOURS = ns.QUALITY_CRAFTING and { 12, 24, 48 } or { 2, 8, 24 }
local MAX_POST_HOURS = POST_HOURS[#POST_HOURS]
-- Why a craft of yours is gone without a sale, and which of a craft's counts that
-- adds to: used yourself or destroyed (consumed), mailed, traded or put in the guild
-- bank (given), or written off in the Ledger window (written). One sold to a vendor
-- ("vendor") counts as sold instead.
local GONE_BUCKETS = { used = "consumed", destroyed = "consumed", given = "given", written = "written",
	disenchanted = "consumed" } -- on record that way for a short while, before a disenchant became a craft

-- The Disenchant spell: the recipe on record for what a disenchant gave (see
-- Ledger.RecordDisenchant).
Ledger.DISENCHANT = 13262
-- Enchanting's number in the game, for its name.
local ENCHANTING = 333

-- Kinds of craft. "craft" and "process" sell later; an order counts as sold, for
-- what it paid, when it's done.
Ledger.KINDS = {
	craft = "Regular crafts",
	process = "Processing",
	patron = "Patron orders",
	personal = "Personal orders",
	guild = "Guild orders",
	public = "Public orders",
}
Ledger.KIND_ORDER = { "craft", "process", "patron", "personal", "guild", "public" }

local function isSellableKind(kind)
	return kind == "craft" or kind == "process"
end

-- CraftonomicsDB.ledger = {
--   names = { "Name-Realm" or "Tailoring" ... }, shared by the records below,
--   items = itemID -> name, of what you've crafted,
--   days = day number -> { crafts, sales, posts, used }, each a string of lines:
--     crafts: time, character, profession, recipeID, itemID, rank, qty, kind,
--             value of one item then, materials cost, forecast profit with average
--             procs, profit at craft, forecast profit without procs, what procs really
--             added (older crafts stop at profit at craft), 1 when the materials
--             cost isn't known (crafted with the panel on something else).
--             What a disenchant gave is a craft too, with Ledger.DISENCHANT for
--             its recipe and no forecasts
--     sales:  time, character, item name, qty, gold after the cut, price of one
--     posts:  time, character, itemID, rank, qty, price of one, item name, hours
--             it was posted for (newer ones)
--     pulled: time, character, itemID, qty, price of one: an auction of yours
--             you cancelled
--     used:   time, itemID, qty (your own crafts used up as materials), 1 when the
--             craft they went into counted them at what they cost to make
--     bought: time, character, itemID, rank, qty, gold spent, market price of one
--             then, "auction" or "vendor", item name
--     gone:   time, character, itemID, qty, why (see GONE_BUCKETS, or "vendor"),
--             gold a vendor paid, rank (0 for any): your own crafts that left you
--             some other way than an auction or a craft
--   months = "2026-10" -> { crafts, items, cost, profit, spent }, for days past KEEP_DAYS,
--   seeded = the sales from before the ledger are in,
-- }
local saved
local demo -- made-up records in place of saved, for testing (see Ledger.ToggleDemo)
local nameIndex = {} -- name -> its place in saved.names
local craftedNames = {} -- item name -> true for saved.items
local craftedNameToItems = {} -- item name -> list of itemIDs in saved.items
local costCache -- itemID -> { list = {}, index = 1 }, invalidated on craft-stock mutations
local analyzedCache -- cached Ledger.Load() result while clean and fresh
local ANALYZED_CACHE_TTL = 60
-- In-memory tooltip owned-cost cache (built once in 2ms/frame slices and then
-- updated incrementally in O(1) on every craft, sale, post, cancel, and gone event).
local OC = {
	state = nil,          -- { byKey, byItem, batches, writtenItems, postsByName, postsByItem }
	dirty = true,
	wantRebuild = false,
	job = nil,
	timerGen = 0,
	scheduledDelay = nil,
}
local scheduleOwnedCostRebuild
local eventFrame
local onChange = nop or function() end

local function indexCraftedName(itemID, name)
	if not (itemID and type(name) == "string" and name ~= "") then return end
	craftedNames[name] = true
	local list = craftedNameToItems[name]
	if not list then
		craftedNameToItems[name] = { itemID }
	else
		for i = 1, #list do
			if list[i] == itemID then return end
		end
		list[#list + 1] = itemID
	end
end

local function rebuildCraftedNames(records)
	wipe(craftedNames)
	wipe(craftedNameToItems)
	if not (records and records.items) then return end
	for itemID, name in pairs(records.items) do
		indexCraftedName(itemID, name)
	end
end

local function rememberCraftedItem(itemID, name)
	if not (saved and itemID and name and name ~= "") then return end
	if not saved.items[itemID] then saved.items[itemID] = name end
	indexCraftedName(itemID, saved.items[itemID])
end

local function hasWrittenIn(records)
	if not (records and records.days) then return false end
	for _, day in pairs(records.days) do
		if day.gone and day.gone:find("\twritten\t", 1, true) then return true end
	end
	return false
end

local function cancelOwnedCostTimer()
	OC.timerGen = OC.timerGen + 1
	OC.scheduledDelay = nil
	OC.job = nil
end

local function markOwnedCostDirty(dropSnapshot)
	OC.dirty = true
	if dropSnapshot then
		cancelOwnedCostTimer()
		OC.state = nil
	elseif OC.job then
		-- An explicit full invalidation cancels any in-flight build so it restarts cleanly.
		cancelOwnedCostTimer()
	end
	if scheduleOwnedCostRebuild then scheduleOwnedCostRebuild(0.5) end
end

local function invalidateCaches(dropOwned)
	analyzedCache = nil
	costCache = nil
	markOwnedCostDirty(dropOwned)
end

function Ledger.Watch(changed)
	onChange = changed
end

---------------------------------------------------------------------------
-- Packing
---------------------------------------------------------------------------

local function splitInto(line, parts, prevCount)
	local count, start = 0, 1
	while true do
		local stop = line:find(SEP, start, true)
		count = count + 1
		parts[count] = line:sub(start, stop and stop - 1 or -1)
		if not stop then break end
		start = stop + 1
	end
	for i = count + 1, prevCount do parts[i] = nil end
	return count
end

local function split(line)
	local parts = {}
	splitInto(line, parts, 0)
	return parts
end

local function whole(amount)
	return math.floor((amount or 0) / MONEY_FLOOR + 0.5) * MONEY_FLOOR
end

local function dayOf(t)
	return math.floor(t / DAY)
end

-- A name's place in saved.names, adding it the first time.
local function indexOf(name)
	name = name or "?"
	local index = nameIndex[name]
	if not index then
		index = #saved.names + 1
		saved.names[index] = name
		nameIndex[name] = index
	end
	return index
end

local function appendRaw(list, t, ...)
	analyzedCache = nil
	local day = saved.days[dayOf(t)]
	if not day then
		day = {}
		saved.days[dayOf(t)] = day
	end
	local fields = { t, ... }
	for i = 1, select("#", ...) + 1 do fields[i] = tostring(fields[i]) end
	day[list] = (day[list] or "") .. table.concat(fields, SEP) .. "\n"
end

-- Calls fn with the fields of each line of `text`, reusing one scratch table.
local function eachLine(text, fn)
	if not text then return end
	local fields, prev = {}, 0
	for line in text:gmatch("[^\n]+") do
		prev = splitInto(line, fields, prev)
		fn(fields)
	end
end

local function parseCraft(names, fields)
	local character, profession = tonumber(fields[2]), tonumber(fields[3])
	local itemID = tonumber(fields[5])
	local recipeID, cost = tonumber(fields[4]), tonumber(fields[10])
	-- Before this was saved, a craft with no recipe had no panel to take a cost from.
	local noCost = fields[15] == "1" or (fields[15] == nil and recipeID == 0 and itemID > 0 and cost == 0)
	return {
		t = tonumber(fields[1]), character = names[character], profession = names[profession],
		recipeID = recipeID, itemID = itemID > 0 and itemID or nil, rank = tonumber(fields[6]),
		qty = tonumber(fields[7]), kind = fields[8], unit = tonumber(fields[9]), cost = cost,
		forecast = tonumber(fields[11]), profit = tonumber(fields[12]),
		plain = tonumber(fields[13]), bonus = tonumber(fields[14]), noCost = noCost or nil,
	}
end

local function parseBought(names, fields)
	return { t = tonumber(fields[1]), character = names[tonumber(fields[2])], itemID = tonumber(fields[3]),
		rank = tonumber(fields[4]), qty = tonumber(fields[5]), spent = tonumber(fields[6]), market = tonumber(fields[7]),
		source = fields[8], name = fields[9] }
end

local function parseProcInputs(packed)
	local list = {}
	if not packed or packed == "" then return list end
	for item in packed:gmatch("[^,]+") do
		local id, qty, unit = item:match("^(%d+):(%d+):?(%d*)$")
		id, qty = tonumber(id), tonumber(qty)
		unit = tonumber(unit) or 0
		if id and id > 0 and qty and qty > 0 then
			list[#list + 1] = { itemID = id, qty = qty, unit = unit, cost = unit * qty }
		end
	end
	return list
end

local function parseProcOutputs(packed)
	local list = {}
	if not packed or packed == "" then return list end
	for item in packed:gmatch("[^,]+") do
		local id, rank, qty, unit = item:match("^(%d+):(%d+):(%d+):?(%d*)$")
		id, rank, qty = tonumber(id), tonumber(rank) or 0, tonumber(qty)
		unit = tonumber(unit) or 0
		if id and id > 0 and qty and qty > 0 then
			list[#list + 1] = { itemID = id, rank = rank, qty = qty, unit = unit, value = unit * qty }
		end
	end
	return list
end

local function parseProcess(names, fields)
	local inputs = parseProcInputs(fields[9])
	local outputs = parseProcOutputs(fields[10])
	local primaryInputID = tonumber(fields[11]) or 0
	if primaryInputID == 0 and inputs[1] then primaryInputID = inputs[1].itemID end
	return {
		t = tonumber(fields[1]),
		character = names[tonumber(fields[2])],
		profession = names[tonumber(fields[3])],
		recipeID = tonumber(fields[4]) or 0,
		casts = math.max(tonumber(fields[5]) or 1, 1),
		cost = tonumber(fields[6]) or 0,
		value = tonumber(fields[7]) or 0,
		profit = tonumber(fields[8]) or 0,
		inputs = inputs,
		outputs = outputs,
		primaryInputID = primaryInputID > 0 and primaryInputID or nil,
	}
end

local function byTime(a, b)
	return a.t < b.t
end

-- Only invokes table.sort when an entry is actually out of chronological order;
-- iterating days in numeric key order leaves nearly all lists pre-sorted.
local function sortByTime(list)
	local n = #list
	if n < 2 then return end
	local prev = list[1].t
	for i = 2, n do
		local t = list[i].t
		if t < prev then
			table.sort(list, byTime)
			return
		end
		prev = t
	end
end

local function sortedDayKeys(days)
	local keys = {}
	for k in pairs(days or {}) do keys[#keys + 1] = k end
	table.sort(keys)
	return keys
end

-- Everything in the saved days, unpacked and oldest first: crafts, sales, posts,
-- used, bought, gone, pulled, processes. Pass `skipProcesses = true` when only
-- craft/sales/posts analysis is needed (e.g. tooltip average-cost cache).
function Ledger.Unpack(db, skipProcesses)
	local crafts, sales, posts, used, bought, gone, pulled, processes = {}, {}, {}, {}, {}, {}, {}, {}
	local names = db.names
	local keys = sortedDayKeys(db.days)
	for _, dayKey in ipairs(keys) do
		local day = db.days[dayKey]
		eachLine(day.crafts, function(fields)
			local craft = parseCraft(names, fields)
			-- Older records hold imbues and poisons, which aren't crafts (see RecordCraft).
			if craft.itemID or craft.recipeID > 0 then crafts[#crafts + 1] = craft end
		end)
		eachLine(day.sales, function(fields)
			sales[#sales + 1] = { t = tonumber(fields[1]), character = names[tonumber(fields[2])], name = fields[3],
				qty = tonumber(fields[4]), money = tonumber(fields[5]), unit = tonumber(fields[6]) }
		end)
		eachLine(day.posts, function(fields)
			posts[#posts + 1] = { t = tonumber(fields[1]), character = names[tonumber(fields[2])], itemID = tonumber(fields[3]),
				rank = tonumber(fields[4]), qty = tonumber(fields[5]), unit = tonumber(fields[6]), name = fields[7],
				hours = tonumber(fields[8]) }
		end)
		eachLine(day.pulled, function(fields)
			pulled[#pulled + 1] = { t = tonumber(fields[1]), character = names[tonumber(fields[2])], itemID = tonumber(fields[3]),
				qty = tonumber(fields[4]), unit = tonumber(fields[5]) or 0 }
		end)
		eachLine(day.used, function(fields)
			used[#used + 1] = { t = tonumber(fields[1]), itemID = tonumber(fields[2]), qty = tonumber(fields[3]),
				atCost = fields[4] == "1", character = fields[5] and names[tonumber(fields[5])] or nil }
		end)
		eachLine(day.bought, function(fields) bought[#bought + 1] = parseBought(names, fields) end)
		eachLine(day.gone, function(fields)
			gone[#gone + 1] = { t = tonumber(fields[1]), character = names[tonumber(fields[2])], itemID = tonumber(fields[3]),
				qty = tonumber(fields[4]), reason = fields[5], money = tonumber(fields[6]) or 0, rank = tonumber(fields[7]) or 0 }
		end)
		if not skipProcesses and day.processes then
			eachLine(day.processes, function(fields)
				processes[#processes + 1] = parseProcess(names, fields)
			end)
		end
	end
	sortByTime(crafts)
	sortByTime(sales)
	sortByTime(posts)
	sortByTime(used)
	sortByTime(bought)
	sortByTime(gone)
	sortByTime(pulled)
	if not skipProcesses then sortByTime(processes) end
	return crafts, sales, posts, used, bought, gone, pulled, processes
end

---------------------------------------------------------------------------
-- Working out what sold
---------------------------------------------------------------------------

-- Where to start looking in `list` (oldest first): past the ones at its start with
-- nothing left, which stay that way. Kept on the list, so a long history isn't
-- gone through from the top for every sale.
local function firstLeft(list)
	local first = list.first or 1
	while list[first] and list[first].left <= 0 do first = first + 1 end
	list.first = first
	return first
end

-- One pass of fromOldest with per-(character, rank) cursor tracking so an old
-- unsold craft on another alt or rank never forces repeated linear scans.
local function fromOldestPass(list, t, rank, qty, take, matchChar)
	local r = rank or 0
	local start = firstLeft(list)
	local cursors, ckey
	if matchChar or r ~= 0 then
		cursors = list.cursors
		if not cursors then
			cursors = {}
			list.cursors = cursors
		end
		ckey = (matchChar or "*") .. ":" .. r
		local c = cursors[ckey]
		if c and c > start then start = c end
	end
	local nextCursor = start
	for index = start, #list do
		local craft = list[index]
		if qty <= 0 or craft.t > t then break end
		if craft.left > 0
			and (r == 0 or craft.rank == r)
			and (not matchChar or craft.character == matchChar) then
			local amount = math.min(craft.left, qty)
			craft.left = craft.left - amount
			qty = qty - amount
			if take then take(craft, amount) end
			if craft.left <= 0 and nextCursor == index then nextCursor = index + 1 end
		elseif nextCursor == index then
			nextCursor = index + 1
		end
	end
	if cursors then cursors[ckey] = nextCursor end
	return qty
end

-- Takes up to `qty` from the oldest crafts in `list` made by time `t` that still
-- have some left, of `rank` when it's known. When `character` is given, matches
-- that character's own crafts first; unless `charOnly` is true, any remainder
-- falls back to other characters (e.g. crafting on one alt and selling on another).
-- Returns how many it couldn't place.
local function fromOldest(list, t, rank, qty, take, character, charOnly)
	if not list or qty <= 0 then return qty end
	if character then
		qty = fromOldestPass(list, t, rank, qty, take, character)
		if charOnly or qty <= 0 then return qty end
	end
	return fromOldestPass(list, t, rank, qty, take, nil)
end

-- First post in `list` that still has uncancelled, unsold quantity left and has
-- not expired before `minTime` (sales are processed in ascending time order).
local function firstPostLeft(list, minTime)
	local first = list.first or 1
	while list[first] do
		local post = list[first]
		if post.left <= post.pulled
			or (minTime and minTime > post.t + (post.hours or MAX_POST_HOURS) * 3600 + 2 * CRAFT_SLACK) then
			first = first + 1
		else
			break
		end
	end
	list.first = first
	return first
end

-- The post a sale came from: the same character, item name and price, posted
-- before it, still up (not cancelled or expired), with some left. Mails only
-- name the item, so this is what says which rank sold.
local function findPost(postsByName, sale)
	local list = sale.name and postsByName[sale.name]
	if not list then return end
	local saleT = sale.t
	for index = firstPostLeft(list, saleT), #list do
		local post = list[index]
		if post.t > saleT then return end
		if post.left > post.pulled
			and post.character == sale.character
			and saleT <= post.t + (post.hours or MAX_POST_HOURS) * 3600 + 2 * CRAFT_SLACK
			and math.abs(post.unit - sale.unit) <= PRICE_SLACK then
			return post
		end
	end
end

-- Spreads sales and materials used over the crafts, oldest first. Each regular
-- craft with an item gets left, sold, money (after the cut), used and soldDays.
-- A sale no craft accounts for counts toward what you bought of it (resold and
-- resoldMoney on each purchase). What left you some other way comes off what's
-- left too: sold to a vendor counts as sold (vendored), the rest as consumed, given
-- or written (see GONE_BUCKETS), which add up to gone. Returns the crafts, oldest
-- first, what sold with neither on record ({ qty, money }), the purchases, oldest
-- first, and the posts, each with what's left of it unsold, and `up`: how many of
-- it are on the auction house right now (not sold, not cancelled, its time not
-- over). Each craft gets posted, how many of what's left of it are up, and
-- postedMoney, what they're posted for after the cut.
function Ledger.Analyze(db, skipProcesses)
	local crafts, sales, posts, used, bought, gone, pulled, processes = Ledger.Unpack(db, skipProcesses)
	local byItem, byName, boughtByName, nameToID = {}, {}, {}, {}
	for name, itemID in pairs(db.saleItems or {}) do
		if type(name) == "string" and type(itemID) == "number" and itemID > 0 then nameToID[name] = itemID end
	end
	for itemID, name in pairs(db.items or {}) do
		if type(name) == "string" and type(itemID) == "number" and itemID > 0 and not nameToID[name] then
			nameToID[name] = itemID
		end
	end
	for _, entry in ipairs(bought) do
		entry.left, entry.resold, entry.resoldMoney = entry.qty, 0, 0
		if entry.itemID and entry.name and (entry.rank or 0) == 0 and not nameToID[entry.name] then
			nameToID[entry.name] = entry.itemID
		end
		local list = boughtByName[entry.name]
		if not list then
			list = {}
			boughtByName[entry.name] = list
		end
		list[#list + 1] = entry
	end
	-- When you disenchanted: what was used up at that moment went into it.
	-- Also map timestamps to the crafting character so legacy `used` records
	-- without a saved character still prefer that character's own materials.
	local disenchants, craftCharAt = {}, {}
	for _, craft in ipairs(crafts) do
		if craft.recipeID == Ledger.DISENCHANT then disenchants[craft.t] = true end
		if craft.character then
			local prev = craftCharAt[craft.t]
			if prev == nil then craftCharAt[craft.t] = craft.character
			elseif prev ~= craft.character then craftCharAt[craft.t] = false end
		end
		craft.left, craft.sold, craft.money, craft.used, craft.soldDays = 0, 0, 0, 0, 0
		craft.usedAtCost, craft.disenchanted = 0, 0
		craft.vendored, craft.consumed, craft.given, craft.written = 0, 0, 0, 0
		craft.writtenAt, craft.reclaimedPosted = nil, 0
		craft.posted, craft.postedMoney = 0, 0
		if isSellableKind(craft.kind) and craft.itemID then
			craft.left = craft.qty
			local list = byItem[craft.itemID]
			if not list then
				list = {}
				byItem[craft.itemID] = list
			end
			list[#list + 1] = craft
			local name = db.items[craft.itemID]
			if name then
				local named = byName[name]
				if not named then
					named = {}
					byName[name] = named
				end
				named[#named + 1] = craft
			end
		end
	end
	local postsByName, postsByItem = {}, {}
	for _, post in ipairs(posts) do
		post.left, post.pulled, post.up = post.qty, 0, 0
		if post.name then
			local list = postsByName[post.name]
			if not list then
				list = {}
				postsByName[post.name] = list
			end
			list[#list + 1] = post
		end
		if post.itemID then
			local list = postsByItem[post.itemID]
			if not list then
				list = { maxHours = MAX_POST_HOURS }
				postsByItem[post.itemID] = list
			end
			local h = post.hours or MAX_POST_HOURS
			if h > list.maxHours then list.maxHours = h end
			list[#list + 1] = post
		end
		if post.itemID and post.name and (post.rank or 0) == 0 and not nameToID[post.name] then
			nameToID[post.name] = post.itemID
		end
	end

	-- In time order, so what was used up and what sold take from the same crafts.
	local events = {}
	for _, sale in ipairs(sales) do events[#events + 1] = sale end
	for _, entry in ipairs(used) do
		entry.isUsed = true
		events[#events + 1] = entry
	end
	for _, entry in ipairs(gone) do
		entry.isGone = true
		events[#events + 1] = entry
	end
	for _, entry in ipairs(pulled) do
		entry.isPulled = true
		events[#events + 1] = entry
	end
	sortByTime(events)

	local other = { qty = 0, money = 0 }
	local writtenByItem, writtenByName, inWrittenItem, inWrittenName = {}, {}, {}, {}
	local function trackWritten(craft)
		if craft.itemID and not inWrittenItem[craft] then
			inWrittenItem[craft] = true
			local wl = writtenByItem[craft.itemID]
			if not wl then
				wl = {}
				writtenByItem[craft.itemID] = wl
			end
			wl[#wl + 1] = craft
		end
		local itemName = craft.itemID and db.items[craft.itemID]
		if itemName and not inWrittenName[craft] then
			inWrittenName[craft] = true
			local wn = writtenByName[itemName]
			if not wn then
				wn = {}
				writtenByName[itemName] = wn
			end
			wn[#wn + 1] = craft
		end
	end
	local function firstWritten(wlist)
		local first = wlist.first or 1
		while wlist[first] and wlist[first].written <= 0 do first = first + 1 end
		wlist.first = first
		return first
	end
	for _, event in ipairs(events) do
		if event.isUsed then
			local usedChar = event.character or (craftCharAt[event.t] or nil)
			fromOldest(byItem[event.itemID], event.t, nil, event.qty, function(craft, amount)
				craft.used = craft.used + amount
				if event.atCost then craft.usedAtCost = craft.usedAtCost + amount end
				if event.atCost and disenchants[event.t] then craft.disenchanted = craft.disenchanted + amount end
			end, usedChar, false)
		elseif event.isPulled then
			-- Cancelled: off the newest auction of it at that price that still had some up.
			local qty = event.qty
			local itemPosts = event.itemID and postsByItem[event.itemID]
			if itemPosts then
				local seen, n = itemPosts.seen or 0, #itemPosts
				while seen < n and itemPosts[seen + 1].t <= event.t do seen = seen + 1 end
				itemPosts.seen = seen
				local minPostT = event.t - ((itemPosts.maxHours or MAX_POST_HOURS) * 3600 + CRAFT_SLACK)
				for index = seen, 1, -1 do
					if qty <= 0 then break end
					local post = itemPosts[index]
					if post.t < minPostT then break end
					if event.t <= post.t + (post.hours or MAX_POST_HOURS) * 3600 + CRAFT_SLACK
						and post.character == event.character
						and math.abs(post.unit - event.unit) <= PRICE_SLACK and post.left > post.pulled then
						local amount = math.min(post.left - post.pulled, qty)
						post.pulled = post.pulled + amount
						qty = qty - amount
					end
				end
			end
		elseif event.isGone then
			local each = event.money / event.qty
			local bucket = GONE_BUCKETS[event.reason] or "written"
			local charOnly = event.reason == "written" and event.character ~= nil
			local unplaced = fromOldest(byItem[event.itemID], event.t + CRAFT_SLACK, event.rank, event.qty, function(craft, amount)
				if event.reason == "vendor" then
					-- Sold, for what the vendor paid.
					craft.sold = craft.sold + amount
					craft.vendored = craft.vendored + amount
					craft.money = craft.money + each * amount
					craft.soldDays = craft.soldDays + amount * math.max(event.t - craft.t, 0) / DAY
				else
					craft[bucket] = craft[bucket] + amount
					if event.reason == "written" then
						craft.writtenAt = math.max(craft.writtenAt or 0, event.t)
						trackWritten(craft)
					end
				end
			end, event.character, charOnly)
			local wlist = unplaced > 0 and event.reason == "vendor" and event.character and writtenByItem[event.itemID] or nil
			if wlist then
				for index = firstWritten(wlist), #wlist do
					local craft = wlist[index]
					if unplaced <= 0 then break end
					if craft.written > 0 and craft.t <= event.t + CRAFT_SLACK and craft.character == event.character
						and (event.rank == 0 or craft.rank == event.rank)
						and (not craft.writtenAt or event.t >= craft.writtenAt) then
						local amount = math.min(craft.written, unplaced)
						craft.written = craft.written - amount
						craft.sold = craft.sold + amount
						craft.vendored = craft.vendored + amount
						craft.money = craft.money + each * amount
						craft.soldDays = craft.soldDays + amount * math.max(event.t - craft.t, 0) / DAY
						unplaced = unplaced - amount
					end
				end
			end
		else
			event.itemID, event.rank = nil, 0
			event.crafted, event.resold, event.other = 0, 0, 0
			event.craftedMoney, event.resoldMoney, event.otherMoney = 0, 0, 0
			event.cost, event.costed, event.costedMoney = 0, 0, 0
			local post = findPost(postsByName, event)
			local list, rank = byName[event.name], nil
			if post then
				post.left = math.max(post.left - event.qty, post.pulled)
				list, rank = byItem[post.itemID] or list, post.rank
			end
			local each = event.money / event.qty
			-- A mail's time is rough, so a sale may seem to come a little before its craft.
			local by = event.t + CRAFT_SLACK
			local function creditCraftSale(craft, amount)
				craft.sold = craft.sold + amount
				craft.money = craft.money + each * amount
				craft.soldDays = craft.soldDays + amount * math.max(event.t - craft.t, 0) / DAY
				event.itemID = event.itemID or craft.itemID
				if event.rank == 0 and craft.rank and craft.rank > 0 then event.rank = craft.rank end
				event.crafted = event.crafted + amount
				event.craftedMoney = event.craftedMoney + each * amount
				if not craft.noCost and craft.qty > 0 then
					event.cost = event.cost + craft.cost / craft.qty * amount
					event.costed = event.costed + amount
					event.costedMoney = event.costedMoney + each * amount
				end
			end
			local unplaced = fromOldest(list, by, rank, event.qty, creditCraftSale, event.character, false)
			unplaced = fromOldest(boughtByName[event.name], by, rank, unplaced, function(entry, amount)
				entry.resold = entry.resold + amount
				entry.resoldMoney = entry.resoldMoney + each * amount
				event.itemID = event.itemID or entry.itemID
				if event.rank == 0 and entry.rank and entry.rank > 0 then event.rank = entry.rank end
				event.resold = event.resold + amount
				event.resoldMoney = event.resoldMoney + each * amount
				if entry.qty > 0 then
					event.cost = event.cost + entry.spent / entry.qty * amount
					event.costed = event.costed + amount
					event.costedMoney = event.costedMoney + each * amount
				end
			end, event.character, false)
			-- If a previously written-off craft later sells on that character, reclaim it.
			local wlist = unplaced > 0 and event.character
				and ((post and writtenByItem[post.itemID]) or writtenByName[event.name]) or nil
			if wlist then
				for index = firstWritten(wlist), #wlist do
					local craft = wlist[index]
					if unplaced <= 0 then break end
					if craft.written > 0 and craft.t <= by and craft.character == event.character
						and (not rank or rank == 0 or craft.rank == rank)
						and (not craft.writtenAt or event.t >= craft.writtenAt) then
						local amount = math.min(craft.written, unplaced)
						craft.written = craft.written - amount
						creditCraftSale(craft, amount)
						unplaced = unplaced - amount
					end
				end
			end
			event.other = unplaced
			event.otherMoney = each * unplaced
			if post then
				event.itemID = event.itemID or post.itemID
				if event.rank == 0 and post.rank and post.rank > 0 then event.rank = post.rank end
			end
			event.itemID = event.itemID or nameToID[event.name]
			if event.itemID and (event.rank or 0) == 0 and not nameToID[event.name] then
				nameToID[event.name] = event.itemID
			end
			other.qty = other.qty + unplaced
			other.money = other.money + each * unplaced
		end
	end

	-- What's on the auction house right now, and whose crafts those are: each
	-- auction still up counts toward that character's oldest crafts of the item
	-- with some left. Blizzard's owned-auction snapshot (`db.live`) overrides any
	-- older `posts` records for that character so auctions posted outside
	-- Craftonomics' hooks (e.g. Auctionator) or via confirmation still show.
	local now = time()
	local keep = (ns.db and ns.db.ahCut) and (1 - ns.AH_CUT) or 1
	local boughtFree = {}
	if next(writtenByItem) ~= nil then
		for _, entry in ipairs(bought) do
			if entry.left > 0 and entry.character and entry.itemID and writtenByItem[entry.itemID] then
				local list = boughtFree[entry.itemID]
				if not list then
					list = {}
					boughtFree[entry.itemID] = list
				end
				list[#list + 1] = { character = entry.character, rank = entry.rank or 0, left = entry.left }
			end
		end
	end
	local function assignPosted(character, itemID, rank, qty, unit, postAt)
		if qty <= 0 then return end
		local list = byItem[itemID]
		if not list then return end
		for index = firstLeft(list), #list do
			if qty <= 0 then break end
			local craft = list[index]
			local free = craft.left - craft.posted
			if free > 0 and craft.character == character and (rank == 0 or craft.rank == rank) then
				local amount = math.min(free, qty)
				craft.posted = craft.posted + amount
				craft.postedMoney = craft.postedMoney + amount * unit * keep
				qty = qty - amount
			end
		end
		local wlist = qty > 0 and writtenByItem[itemID] or nil
		if not wlist then return end
		-- Don't reclaim written-off crafts when unsold purchased items cover the post.
		for _, entry in ipairs(boughtFree[itemID] or {}) do
			if qty <= 0 then break end
			if entry.left > 0 and entry.character == character and (rank == 0 or entry.rank == rank) then
				local take = math.min(entry.left, qty)
				entry.left = entry.left - take
				qty = qty - take
			end
		end
		if qty <= 0 then return end
		-- A live auction posted at or after a write-off proves those crafted items still exist.
		for index = firstWritten(wlist), #wlist do
			if qty <= 0 then break end
			local craft = wlist[index]
			if craft.written > 0 and craft.character == character and (rank == 0 or craft.rank == rank)
				and (not postAt or not craft.writtenAt or postAt >= craft.writtenAt) then
				local amount = math.min(craft.written, qty)
				craft.written = craft.written - amount
				craft.reclaimedPosted = craft.reclaimedPosted + amount
				craft.left = craft.left + amount
				craft.posted = craft.posted + amount
				craft.postedMoney = craft.postedMoney + amount * unit * keep
				qty = qty - amount
			end
		end
	end
	for _, post in ipairs(posts) do
		if now < post.t + (post.hours or MAX_POST_HOURS) * 3600 then post.up = math.max(post.left - post.pulled, 0) end
		if post.up > 0 then
			local snap = db.live and db.live[post.character]
			if not snap or post.t > snap.at then
				assignPosted(post.character, post.itemID, post.rank, post.up, post.unit, post.t)
			end
		end
	end
	local numSales = #sales
	for character, snap in pairs(db.live or {}) do
		local live, liveByName = {}, {}
		for _, entry in ipairs(snap.list or {}) do
			if (entry.qty or 0) > 0 and (not entry.expiresAt or now < entry.expiresAt) then
				local copy = {
					itemID = entry.itemID, rank = entry.rank or 0,
					qty = entry.qty, unit = entry.unit or 0, sold = entry.sold,
				}
				live[#live + 1] = copy
				local itemName = db.items[entry.itemID]
				if itemName then
					local bucket = liveByName[itemName]
					if not bucket then
						bucket = {}
						liveByName[itemName] = bucket
					end
					bucket[#bucket + 1] = copy
				end
			end
		end
		if #live > 0 and numSales > 0 then
			local snapAt = snap.at or 0
			local minCutoff = snapAt - 300
			-- Sales are oldest-first; find the first sale at or after minCutoff.
			local startSale = numSales + 1
			for i = numSales, 1, -1 do
				if sales[i].t < minCutoff then break end
				startSale = i
			end
			for i = startSale, numSales do
				local sale = sales[i]
				if sale.character == character then
					local entries = sale.name and liveByName[sale.name]
					if entries then
						local rem = sale.qty
						for _, entry in ipairs(entries) do
							if rem <= 0 then break end
							local cutoff = entry.sold and minCutoff or (snapAt + 300)
							local priceMatch = entry.sold or math.abs(entry.unit - sale.unit) <= PRICE_SLACK
							if entry.qty > 0 and sale.t >= cutoff and priceMatch then
								local take = math.min(entry.qty, rem)
								entry.qty = entry.qty - take
								rem = rem - take
							end
						end
					end
				end
			end
		end
		for _, entry in ipairs(live) do
			if entry.qty > 0 then
				assignPosted(character, entry.itemID, entry.rank, entry.qty, entry.unit, snap.at)
			end
		end
	end

	-- What's known so far of each craft. Procs are luck, so the forecast leaves them
	-- out and so does what it's compared with. Older crafts only have the forecast
	-- with procs, and hasProcs false.
	for _, craft in ipairs(crafts) do
		craft.gone = craft.consumed + craft.given + craft.written
		craft.hasProcs = craft.plain ~= nil
		local forecast, bonus = craft.plain or craft.forecast, craft.bonus or 0
		if isSellableKind(craft.kind) and craft.itemID then
			local share = craft.cost / craft.qty
			local done = craft.sold + craft.used
			craft.pending = craft.left * craft.unit
			if craft.noCost then
				-- What it sold for is known, what it cost isn't: no profit to show.
				craft.earned, craft.expected, craft.procGain = 0, 0, 0
			else
				-- Used in another craft counts as sold to it. For what it was worth then, when
				-- that craft's cost counted it at that; when it counted it at what it cost
				-- to make, the gain is all in that craft's profit and there's none here.
				local worth = craft.used - craft.usedAtCost
				craft.earned = craft.money + (craft.unit - share) * worth - share * craft.sold
				local priced = craft.unit > 0 and (craft.unit - share) * craft.qty or 0
				craft.expected = forecast ~= 0 and forecast or priced
				craft.procGain = bonus * done / craft.qty
				-- Compared with what the panel said, so only when it was open, and only
				-- what was sold or used for what it was worth.
				local compared = craft.sold + worth
				if forecast ~= 0 and compared > 0 then
					craft.compareActual = craft.earned - craft.procGain
					craft.compareForecast = forecast * compared / craft.qty
				end
			end
		else
			craft.earned = craft.profit
			craft.pending = 0
			craft.expected = forecast
			craft.procGain = bonus
			if forecast ~= 0 then
				craft.compareActual, craft.compareForecast = craft.profit - bonus, forecast
			end
			if not isSellableKind(craft.kind) then
				craft.sold = craft.qty
				craft.money = craft.profit + craft.cost
				if forecast ~= 0 then craft.unit = (forecast + math.max(craft.cost + bonus, 0)) / craft.qty end
			end
		end
		-- What resourcefulness returns can beat what you put in: a gain, already in
		-- the profit, not negative spending.
		craft.cost = math.max(craft.cost, 0)
	end
	for _, sale in ipairs(sales) do
		if not sale.itemID and (sale.rank or 0) == 0 then sale.itemID = nameToID[sale.name] end
		sale.unitNet = sale.qty > 0 and (sale.money / sale.qty) or 0
		if sale.crafted == sale.qty then
			sale.source = "craft"
		elseif sale.resold == sale.qty then
			sale.source = "resold"
		elseif sale.other == sale.qty then
			sale.source = "other"
		else
			sale.source = "mixed"
		end
	end
	return crafts, other, bought, posts, sales, processes
end

-- One row per processing operation (recipeID + primaryInputID) in `processes`:
-- { key, recipeID, primaryInputID, profession, casts, cost, value, profit, roi,
--   inputs = { { itemID, qty, cost, unit } ... },
--   outputs = { { itemID, rank, qty, value, unit, share } ... },
--   lastAt, list }.
function Ledger.Processes(processes)
	local groups, list = {}, {}
	for _, entry in ipairs(processes or {}) do
		local key = format("p:%d:%d", entry.recipeID or 0, entry.primaryInputID or 0)
		local group = groups[key]
		if not group then
			group = {
				key = key,
				recipeID = entry.recipeID or 0,
				primaryInputID = entry.primaryInputID,
				profession = entry.profession,
				casts = 0,
				cost = 0,
				value = 0,
				profit = 0,
				lastAt = entry.t or 0,
				inMap = {},
				outMap = {},
				list = {},
			}
			groups[key] = group
			list[#list + 1] = group
		end
		group.casts = group.casts + (entry.casts or 1)
		group.cost = group.cost + (entry.cost or 0)
		group.value = group.value + (entry.value or 0)
		group.profit = group.profit + (entry.profit or 0)
		if (entry.t or 0) > group.lastAt then group.lastAt = entry.t end
		if not group.profession and entry.profession then group.profession = entry.profession end
		for _, inp in ipairs(entry.inputs or {}) do
			local acc = group.inMap[inp.itemID]
			if not acc then
				acc = { itemID = inp.itemID, qty = 0, cost = 0 }
				group.inMap[inp.itemID] = acc
			end
			acc.qty = acc.qty + (inp.qty or 0)
			acc.cost = acc.cost + (inp.cost or ((inp.unit or 0) * (inp.qty or 0)))
		end
		for _, out in ipairs(entry.outputs or {}) do
			local oKey = format("%d:%d", out.itemID, out.rank or 0)
			local acc = group.outMap[oKey]
			if not acc then
				acc = { itemID = out.itemID, rank = out.rank or 0, qty = 0, value = 0 }
				group.outMap[oKey] = acc
			end
			acc.qty = acc.qty + (out.qty or 0)
			acc.value = acc.value + (out.value or ((out.unit or 0) * (out.qty or 0)))
		end
		group.list[#group.list + 1] = entry
	end
	for _, group in ipairs(list) do
		local inputs, outputs = {}, {}
		for _, acc in pairs(group.inMap) do
			acc.unit = acc.qty > 0 and (acc.cost / acc.qty) or 0
			inputs[#inputs + 1] = acc
		end
		table.sort(inputs, function(a, b)
			if a.cost ~= b.cost then return a.cost > b.cost end
			if a.qty ~= b.qty then return a.qty > b.qty end
			return a.itemID < b.itemID
		end)
		for _, acc in pairs(group.outMap) do
			acc.unit = acc.qty > 0 and (acc.value / acc.qty) or 0
			acc.share = group.value > 0 and (acc.value / group.value) or 0
			outputs[#outputs + 1] = acc
		end
		table.sort(outputs, function(a, b)
			if a.value ~= b.value then return a.value > b.value end
			if a.qty ~= b.qty then return a.qty > b.qty end
			if a.itemID ~= b.itemID then return a.itemID < b.itemID end
			return (a.rank or 0) > (b.rank or 0)
		end)
		group.inputs = inputs
		group.outputs = outputs
		group.inMap, group.outMap = nil, nil
		if group.cost > 0 then group.roi = group.profit / group.cost end
	end
	return list
end

-- One row per item and rank in `bought`: { itemID, rank, name, source, qty, spent,
-- unitPaid, unitMarket and vsMarket (against the market price, where there was
-- one), resold, resoldMoney, resaleProfit }.
function Ledger.BoughtItems(bought)
	local groups, list = {}, {}
	for _, entry in ipairs(bought) do
		local key = format("%d:%d", entry.itemID, entry.rank)
		local group = groups[key]
		if not group then
			group = { itemID = entry.itemID, rank = entry.rank, name = entry.name, source = entry.source, qty = 0, spent = 0,
				resold = 0, resoldMoney = 0, resoldCost = 0, marketQty = 0, marketPaid = 0, marketWorth = 0 }
			groups[key] = group
			list[#list + 1] = group
		end
		group.qty = group.qty + entry.qty
		group.spent = group.spent + entry.spent
		group.resold = group.resold + entry.resold
		group.resoldMoney = group.resoldMoney + entry.resoldMoney
		group.resoldCost = group.resoldCost + entry.spent / entry.qty * entry.resold
		if entry.market > 0 then
			group.marketQty = group.marketQty + entry.qty
			group.marketPaid = group.marketPaid + entry.spent
			group.marketWorth = group.marketWorth + entry.market * entry.qty
		end
	end
	for _, group in ipairs(list) do
		group.unitPaid = group.spent / group.qty
		if group.marketWorth > 0 then
			group.unitMarket = group.marketWorth / group.marketQty
			group.vsMarket = (group.marketPaid - group.marketWorth) / group.marketWorth
		end
		if group.resold > 0 then group.resaleProfit = group.resoldMoney - group.resoldCost end
	end
	return list
end

local SOURCE_ORDER = { craft = 1, resold = 2, other = 3, mixed = 4 }

-- One row per item and rank in `sales`: { key, itemID, rank, name, qty, sales,
-- money, gross, unitNet, unitGross, crafted, craftedMoney, resold, resoldMoney,
-- other, otherMoney, cost, costed, costedMoney, lastSold, source, sourceOrder, list }.
function Ledger.SoldItems(sales)
	local groups, list = {}, {}
	for _, entry in ipairs(sales or {}) do
		local idPart = entry.itemID and tostring(entry.itemID) or (entry.name or "?")
		local key = format("s:%s:%d", idPart, entry.rank or 0)
		local group = groups[key]
		if not group then
			group = {
				key = key, itemID = entry.itemID, rank = entry.rank or 0, name = entry.name or "?",
				qty = 0, sales = 0, money = 0, gross = 0,
				crafted = 0, craftedMoney = 0, resold = 0, resoldMoney = 0, other = 0, otherMoney = 0,
				cost = 0, costed = 0, costedMoney = 0, lastSold = entry.t or 0, list = {},
			}
			groups[key] = group
			list[#list + 1] = group
		end
		group.qty = group.qty + (entry.qty or 0)
		group.sales = group.sales + 1
		group.money = group.money + (entry.money or 0)
		group.gross = group.gross + (entry.unit or 0) * (entry.qty or 0)
		group.crafted = group.crafted + (entry.crafted or 0)
		group.craftedMoney = group.craftedMoney + (entry.craftedMoney or 0)
		group.resold = group.resold + (entry.resold or 0)
		group.resoldMoney = group.resoldMoney + (entry.resoldMoney or 0)
		group.other = group.other + (entry.other or 0)
		group.otherMoney = group.otherMoney + (entry.otherMoney or 0)
		group.cost = group.cost + (entry.cost or 0)
		group.costed = group.costed + (entry.costed or 0)
		group.costedMoney = group.costedMoney + (entry.costedMoney or 0)
		if (entry.t or 0) > group.lastSold then group.lastSold = entry.t end
		group.list[#group.list + 1] = entry
	end
	for _, group in ipairs(list) do
		if group.qty > 0 then
			group.unitNet = group.money / group.qty
			group.unitGross = group.gross / group.qty
		else
			group.unitNet, group.unitGross = 0, 0
		end
		if group.crafted == group.qty then
			group.source = "craft"
		elseif group.resold == group.qty then
			group.source = "resold"
		elseif group.other == group.qty then
			group.source = "other"
		else
			group.source = "mixed"
		end
		group.sourceOrder = SOURCE_ORDER[group.source] or 4
	end
	return list
end

local SALE_MAIL_DELAY = 3600
local WEEKDAY_NAMES = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }

-- Breaks `sales` down by estimated buyout hour (1 hour before auction mail arrived)
-- and weekday, finding strongest/weakest posting windows and dead hours.
function Ledger.SaleTiming(sales, metric)
	local bySales = metric == "sales"
	local function valOf(entry)
		return bySales and entry.sales or entry.money
	end
	local function betterHour(a, b)
		if not b then return true end
		local av, bv = valOf(a), valOf(b)
		if av ~= bv then return av > bv end
		if a.money ~= b.money then return a.money > b.money end
		if a.sales ~= b.sales then return a.sales > b.sales end
		return a.hour < b.hour
	end
	local function worseHour(a, b)
		if not b then return true end
		local av, bv = valOf(a), valOf(b)
		if av ~= bv then return av < bv end
		if a.money ~= b.money then return a.money < b.money end
		if a.sales ~= b.sales then return a.sales < b.sales end
		return a.hour < b.hour
	end

	local hours, weekdays = {}, {}
	for h = 0, 23 do
		hours[h] = { hour = h, money = 0, sales = 0, qty = 0, items = {} }
	end
	for d = 1, 7 do
		weekdays[d] = { wday = d, name = WEEKDAY_NAMES[d], money = 0, sales = 0, qty = 0 }
	end

	local totalMoney, totalSales, totalQty = 0, 0, 0
	for _, entry in ipairs(sales or {}) do
		local boughtAt = math.max((entry.t or 0) - SALE_MAIL_DELAY, 0)
		local dt = date("*t", boughtAt)
		local h = dt and tonumber(dt.hour) or 0
		local w = dt and tonumber(dt.wday) or 1
		local hb = hours[h]
		local wb = weekdays[w]
		local money = entry.money or 0
		local qty = entry.qty or 0
		local item = entry.name or "?"
		hb.money = hb.money + money
		hb.sales = hb.sales + 1
		hb.qty = hb.qty + qty
		hb.items[item] = (hb.items[item] or 0) + money
		wb.money = wb.money + money
		wb.sales = wb.sales + 1
		wb.qty = wb.qty + qty
		totalMoney = totalMoney + money
		totalSales = totalSales + 1
		totalQty = totalQty + qty
	end

	local maxHourValue, activeHours = 0, 0
	local bestHour, weakActiveHour
	local activeList = {}
	for h = 0, 23 do
		local hb = hours[h]
		local topName, topMoney = nil, -1
		for name, amount in pairs(hb.items) do
			if amount > topMoney then topName, topMoney = name, amount end
		end
		hb.topItem = topName
		hb.topMoney = topName and topMoney or 0
		hb.items = nil
		local v = valOf(hb)
		if v > maxHourValue then maxHourValue = v end
		if hb.sales > 0 then
			activeHours = activeHours + 1
			activeList[#activeList + 1] = hb
			if betterHour(hb, bestHour) then bestHour = hb end
			if worseHour(hb, weakActiveHour) then weakActiveHour = hb end
		end
	end

	local topHours, slowHours = {}, {}
	for i, hb in ipairs(activeList) do
		topHours[i] = hb
		slowHours[i] = hb
	end
	table.sort(topHours, betterHour)
	table.sort(slowHours, worseHour)

	local bestWindow
	if activeHours > 0 then
		local bestStart, bestVal, bestSec = 0, -1, -1
		for s = 0, 23 do
			local sumVal, sumSec = 0, 0
			for off = 0, 2 do
				local hb = hours[(s + off) % 24]
				sumVal = sumVal + valOf(hb)
				sumSec = sumSec + (bySales and hb.money or hb.sales)
			end
			if sumVal > bestVal or (sumVal == bestVal and sumSec > bestSec) then
				bestStart, bestVal, bestSec = s, sumVal, sumSec
			end
		end
		local span, trimmed = 3, {}
		for off = 0, 2 do trimmed[off + 1] = hours[(bestStart + off) % 24] end
		local first, last = 1, 3
		while first < last and trimmed[first].sales == 0 do first = first + 1 end
		while last > first and trimmed[last].sales == 0 do last = last - 1 end
		span = last - first + 1
		local winStart = trimmed[first].hour
		local winMoney, winSales, winQty = 0, 0, 0
		for i = first, last do
			winMoney = winMoney + trimmed[i].money
			winSales = winSales + trimmed[i].sales
			winQty = winQty + trimmed[i].qty
		end
		bestWindow = { start = winStart, span = span, money = winMoney, sales = winSales, qty = winQty }
	end

	local deadZone, weakWindow
	if activeHours > 0 and activeHours < 24 then
		-- Start counting right after an active hour so a midnight-wrapping dead stretch stays whole.
		local anchor = bestHour.hour
		local bestRunStart, bestRunLen = 0, 0
		local curStart, curLen = nil, 0
		for step = 1, 24 do
			local h = (anchor + step) % 24
			if hours[h].sales == 0 then
				if not curStart then curStart = h end
				curLen = curLen + 1
				if curLen > bestRunLen then
					bestRunStart, bestRunLen = curStart, curLen
				end
			else
				curStart, curLen = nil, 0
			end
		end
		if bestRunLen > 0 then deadZone = { start = bestRunStart, span = bestRunLen } end
	elseif activeHours == 24 then
		local weakStart, weakVal, weakSec = 0, math.huge, math.huge
		local weakMoney, weakSales, weakQty = 0, 0, 0
		for s = 0, 23 do
			local sumVal, sumSec, m, sc, q = 0, 0, 0, 0, 0
			for off = 0, 2 do
				local hb = hours[(s + off) % 24]
				sumVal = sumVal + valOf(hb)
				sumSec = sumSec + (bySales and hb.money or hb.sales)
				m, sc, q = m + hb.money, sc + hb.sales, q + hb.qty
			end
			if sumVal < weakVal or (sumVal == weakVal and sumSec < weakSec) then
				weakStart, weakVal, weakSec = s, sumVal, sumSec
				weakMoney, weakSales, weakQty = m, sc, q
			end
		end
		weakWindow = { start = weakStart, span = 3, money = weakMoney, sales = weakSales, qty = weakQty }
	end

	local bestWeekday, weakWeekday
	local quietWeekdays = {}
	for d = 1, 7 do
		local wb = weekdays[d]
		if wb.sales == 0 then
			quietWeekdays[#quietWeekdays + 1] = wb
		else
			local wVal = valOf(wb)
			if not bestWeekday or wVal > valOf(bestWeekday)
				or (wVal == valOf(bestWeekday) and wb.money > bestWeekday.money) then
				bestWeekday = wb
			end
			if not weakWeekday or wVal < valOf(weakWeekday)
				or (wVal == valOf(weakWeekday) and wb.money < weakWeekday.money) then
				weakWeekday = wb
			end
		end
	end

	return {
		metric = bySales and "sales" or "money",
		hours = hours,
		weekdays = weekdays,
		totalMoney = totalMoney,
		totalSales = totalSales,
		totalQty = totalQty,
		maxHourValue = maxHourValue,
		activeHours = activeHours,
		bestHour = bestHour,
		weakActiveHour = activeHours >= 2 and weakActiveHour or nil,
		bestWindow = bestWindow,
		deadZone = deadZone,
		weakWindow = weakWindow,
		bestWeekday = bestWeekday,
		weakWeekday = weakWeekday,
		quietWeekdays = quietWeekdays,
		topHours = topHours,
		slowHours = slowHours,
	}
end

local SALE_LOAD_BATCH, SALE_LOAD_STEP, SALE_LOAD_GRACE = 50, 0.05, 3
local attemptedSaleNames = {}
local pendingNeed, pendingQueue, pendingIndex, pendingRemaining, pendingToken = nil, nil, 1, 0, 0

local function stopSaleResolver(markAttempted)
	if markAttempted and pendingNeed then
		for name in pairs(pendingNeed) do attemptedSaleNames[name] = true end
	end
	pendingNeed, pendingQueue, pendingIndex, pendingRemaining = nil, nil, 1, 0
	pendingToken = pendingToken + 1
	if eventFrame and eventFrame.UnregisterEvent then pcall(eventFrame.UnregisterEvent, eventFrame, "GET_ITEM_INFO_RECEIVED") end
end

local function onSaleItemInfo(itemID, success)
	if not (success and pendingNeed and pendingRemaining > 0 and itemID and itemID > 0) then return end
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
	if name and pendingNeed[name] then
		if not demo then Ledger.RememberSaleItem(name, itemID) end
		pendingNeed[name] = nil
		pendingRemaining = pendingRemaining - 1
		onChange()
		if pendingRemaining <= 0 then stopSaleResolver(false) end
	end
end

local function pumpSaleItemLoads(token)
	if token ~= pendingToken or not (pendingNeed and pendingQueue) or pendingRemaining <= 0 then return end
	local stopAt = math.min(pendingIndex + SALE_LOAD_BATCH - 1, #pendingQueue)
	for i = pendingIndex, stopAt do
		if pendingRemaining <= 0 or token ~= pendingToken then return end
		local id = pendingQueue[i]
		local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
		if name then
			if pendingNeed[name] then onSaleItemInfo(id, true) end
		elseif C_Item and C_Item.RequestLoadItemDataByID then
			pcall(C_Item.RequestLoadItemDataByID, id)
		end
	end
	if pendingRemaining <= 0 or token ~= pendingToken then return end
	pendingIndex = stopAt + 1
	if pendingIndex <= #pendingQueue then
		C_Timer.After(SALE_LOAD_STEP, function() pumpSaleItemLoads(token) end)
	else
		C_Timer.After(SALE_LOAD_GRACE, function()
			if token == pendingToken then stopSaleResolver(true) end
		end)
	end
end

-- Resolves unknown item names from `names` into itemIDs using WoW's session cache
-- or known ID catalogs (Craftonomics scans & history, vendor history, TSM prices,
-- recipes, Auctionator DB), queuing uncached IDs via RequestLoadItemDataByID when needed.
function Ledger.ResolveSaleItems(names)
	local found = {}
	local records = demo or saved
	if not (names and #names > 0) then return found end
	local known = records and records.saleItems
	local need, remaining = {}, 0
	for _, name in ipairs(names) do
		if type(name) == "string" and name ~= "" and not need[name] then
			local cached = known and known[name]
			if cached and cached > 0 then
				found[name] = cached
			elseif not attemptedSaleNames[name] and not (pendingNeed and pendingNeed[name]) then
				need[name] = true
				remaining = remaining + 1
			end
		end
	end
	if remaining == 0 then return found end

	local function resolve(name, id)
		if not (need[name] and type(id) == "number" and id > 0) then return end
		found[name] = id
		if not demo then Ledger.RememberSaleItem(name, id) end
		need[name] = nil
		remaining = remaining - 1
	end

	if C_Item and C_Item.GetItemInfo and C_Item.GetItemInfoInstant then
		local pending = {}
		for name in pairs(need) do pending[#pending + 1] = name end
		for _, name in ipairs(pending) do
			local _, link = C_Item.GetItemInfo(name)
			local id = link and C_Item.GetItemInfoInstant(link)
			if id then resolve(name, id) end
		end
	end
	if remaining == 0 or not (C_Item and C_Item.GetItemNameByID) then return found end

	local seen, uncached = {}, {}
	local function tryID(id)
		if remaining <= 0 or type(id) ~= "number" or id <= 0 or seen[id] then return end
		seen[id] = true
		local name = C_Item.GetItemNameByID(id)
		if name then
			resolve(name, id)
		else
			uncached[#uncached + 1] = id
		end
	end

	local db = _G.CraftonomicsDB
	for _, save in pairs(db and db.scanPrices or {}) do
		if remaining <= 0 then return found end
		if type(save) == "table" and type(save.prices) == "string" then
			for key in save.prices:gmatch("([^,;]+),%d+,%d+,%d+") do
				tryID(tonumber(key:match("^(%d+)")))
				if remaining <= 0 then return found end
			end
		end
		if type(save) == "table" and type(save.history) == "string" then
			for key in save.history:gmatch("([^=;]+)=[^;]+") do
				tryID(tonumber(key:match("^(%d+)")))
				if remaining <= 0 then return found end
			end
		end
	end
	for id in pairs(db and db.vendorSeen or {}) do
		tryID(id)
		if remaining <= 0 then return found end
	end
	for _, save in pairs(db and db.tsmPrices or {}) do
		if remaining <= 0 then return found end
		if type(save) == "table" and type(save.prices) == "string" then
			for key in save.prices:gmatch("([^,;]+),[^;]*") do
				tryID(tonumber(key:match("^(%d+)")))
				if remaining <= 0 then return found end
			end
		end
	end
	if ns.SavedPrices and ns.SavedPrices.EachTSMItemID then
		ns.SavedPrices.EachTSMItemID(function(id)
			tryID(id)
			if remaining <= 0 then return false end
		end)
		if remaining <= 0 then return found end
	end
	for _, recipes in pairs(ns.ALL_RECIPES or {}) do
		if remaining <= 0 then return found end
		for _, line in ipairs(recipes) do
			local outID, mats = line:match("^%d+:(%d+):[^:]*:[^:]*:?(.*)$")
			tryID(tonumber(outID))
			if remaining <= 0 then return found end
			if mats and mats ~= "" then
				for matID in mats:gmatch("(%d+)%.%d+") do
					tryID(tonumber(matID))
					if remaining <= 0 then return found end
				end
			end
		end
	end
	if ns.Scans and ns.Scans.Entries then
		for _, entry in ipairs(ns.Scans.Entries()) do
			for _, output in pairs(entry.outputs or {}) do
				tryID(output.itemID)
				if remaining <= 0 then return found end
			end
			for _, slot in ipairs(entry.slots or {}) do
				for _, option in ipairs(slot.options or {}) do
					tryID(option.itemID)
					if remaining <= 0 then return found end
				end
			end
			for _, otherEntry in ipairs(entry.others or {}) do
				for _, id in ipairs(otherEntry.itemIDs or {}) do
					tryID(id)
					if remaining <= 0 then return found end
				end
			end
		end
	end
	for _, id in pairs(ns.ENCHANT_SCROLLS or {}) do
		tryID(id)
		if remaining <= 0 then return found end
	end
	local aucDB = Auctionator and Auctionator.Database and Auctionator.Database.db
	if type(aucDB) == "table" then
		for key in pairs(aucDB) do
			tryID(tonumber(tostring(key):match("^(%d+)")))
			if remaining <= 0 then return found end
		end
	end

	if remaining > 0 and #uncached > 0 and C_Item.RequestLoadItemDataByID then
		if pendingNeed then
			for name in pairs(need) do
				if not pendingNeed[name] then
					pendingNeed[name] = true
					pendingRemaining = pendingRemaining + 1
				end
			end
		else
			pendingNeed, pendingRemaining = need, remaining
			pendingQueue, pendingIndex = uncached, 1
			pendingToken = pendingToken + 1
			if eventFrame and eventFrame.RegisterEvent then pcall(eventFrame.RegisterEvent, eventFrame, "GET_ITEM_INFO_RECEIVED") end
			pumpSaleItemLoads(pendingToken)
		end
	elseif remaining > 0 then
		for name in pairs(need) do attemptedSaleNames[name] = true end
	end
	return found
end

-- Totals for a list of crafts: { crafts, items, cost, earned, pending, unsold,
-- sold, money, expected, procs, actual, forecast, unknown, used (with usedAtCost
-- and disenchanted, which are part of it), and gone with its
-- parts vendored, consumed, given and written }. Expected is the profit
-- forecast for all of them, procs what they really added; actual and forecast only
-- count what's done, without procs, so they can be compared. Unknown is how many
-- have no materials cost on record, and so no profit.
--
-- Posted and postedMoney are what's on the auction house of what's left, and what
-- it's posted for after the cut; keptWorth is what the rest of what's left was
-- worth when crafted.
--
-- The crafts with a cost on record add up on their own: knownSold of them sold
-- for knownMoney, their materials cost soldCost, and usedGain is what the ones
-- used in your own crafts made (counted as sold to that craft for what they were
-- worth then), so earned = knownMoney - soldCost + usedGain. knownPosted of
-- them are on the auction house for knownPostedMoney, and those cost postedCost.
-- The ones with no cost on record: unknownSold sold for unknownMoney, and
-- unknownLeft are left, worth unknownWorth when crafted.
function Ledger.Summarize(crafts)
	local total = { crafts = 0, items = 0, cost = 0, earned = 0, pending = 0, unsold = 0, sold = 0, money = 0,
		expected = 0, procs = 0, actual = 0, forecast = 0, unknown = 0, used = 0, usedAtCost = 0, disenchanted = 0,
		gone = 0, vendored = 0, consumed = 0, given = 0, written = 0,
		posted = 0, postedMoney = 0, keptWorth = 0,
		knownSold = 0, knownMoney = 0, soldCost = 0, usedGain = 0, knownPosted = 0, knownPostedMoney = 0, postedCost = 0,
		unknownSold = 0, unknownMoney = 0, unknownLeft = 0, unknownWorth = 0 }
	for _, craft in ipairs(crafts) do
		local posted, postedMoney = craft.posted or 0, craft.postedMoney or 0
		total.posted = total.posted + posted
		total.postedMoney = total.postedMoney + postedMoney
		total.keptWorth = total.keptWorth + (craft.left - posted) * (craft.unit or 0)
		if craft.noCost then
			total.unknownSold = total.unknownSold + craft.sold
			total.unknownMoney = total.unknownMoney + craft.money
			total.unknownLeft = total.unknownLeft + craft.left
			total.unknownWorth = total.unknownWorth + craft.pending
		elseif isSellableKind(craft.kind) and craft.itemID then
			local share = craft.cost / craft.qty
			total.knownSold = total.knownSold + craft.sold
			total.knownMoney = total.knownMoney + craft.money
			total.soldCost = total.soldCost + share * craft.sold
			total.usedGain = total.usedGain + (craft.unit - share) * (craft.used - craft.usedAtCost)
			total.knownPosted = total.knownPosted + posted
			total.knownPostedMoney = total.knownPostedMoney + postedMoney
			total.postedCost = total.postedCost + share * posted
		else
			-- An order, paid when it's done, or a craft that made nothing to sell.
			total.knownSold = total.knownSold + craft.sold
			total.knownMoney = total.knownMoney + craft.earned + craft.cost
			total.soldCost = total.soldCost + craft.cost
		end
		total.crafts = total.crafts + 1
		total.used = total.used + craft.used
		total.usedAtCost = total.usedAtCost + craft.usedAtCost
		total.disenchanted = total.disenchanted + craft.disenchanted
		total.gone = total.gone + craft.gone
		total.vendored = total.vendored + craft.vendored
		total.consumed = total.consumed + craft.consumed
		total.given = total.given + craft.given
		total.written = total.written + craft.written
		if craft.noCost then total.unknown = total.unknown + 1 end
		total.items = total.items + craft.qty
		total.cost = total.cost + craft.cost
		total.earned = total.earned + craft.earned
		total.pending = total.pending + craft.pending
		total.unsold = total.unsold + craft.left
		total.sold = total.sold + craft.sold
		total.money = total.money + craft.money
		total.expected = total.expected + craft.expected
		total.procs = total.procs + craft.procGain
		if craft.compareForecast then
			total.actual = total.actual + craft.compareActual
			total.forecast = total.forecast + craft.compareForecast
		end
	end
	return total
end

-- How far a total landed from its forecast, as a share (-0.09 is 9% under). Nil
-- with nothing to compare.
function Ledger.Off(total)
	if total.forecast == 0 then return end
	return (total.actual - total.forecast) / math.abs(total.forecast)
end

-- `crafts` with the ones in the same minute merged into one, when they're the same
-- item and rank, by the same character, of the same type. `count` says how many
-- each stands for, and `unit` is their average.
function Ledger.Merge(crafts)
	local merged, list = {}, {}
	for _, craft in ipairs(crafts) do
		local key = format("%d:%s:%d:%d:%s:%s:%s", math.floor(craft.t / 60), tostring(craft.itemID), craft.recipeID, craft.rank,
			tostring(craft.character), craft.kind, tostring(craft.noCost))
		local row = merged[key]
		if not row then
			row = {}
			for field, value in pairs(craft) do row[field] = value end
			row.count, row.unit = 1, craft.unit * craft.qty
			merged[key] = row
			list[#list + 1] = row
		else
			row.count = row.count + 1
			row.unit = row.unit + craft.unit * craft.qty
			for _, field in ipairs({ "qty", "cost", "forecast", "profit", "left", "sold", "money", "used", "usedAtCost", "soldDays", "earned", "pending",
				"expected", "procGain", "gone", "vendored", "consumed", "given", "written", "disenchanted", "posted", "postedMoney" }) do
				row[field] = (row[field] or 0) + (craft[field] or 0)
			end
		end
	end
	for _, row in ipairs(list) do row.unit = row.unit / row.qty end
	return list
end

-- One row per item, rank and kind of craft in `crafts`, since a patron order and a
-- personal one for the same item pay nothing alike: { itemID, rank, kind, recipeID,
-- counts as Summarize, plus, per item, unitForecast, unitProcs and unitProfit (of
-- what's done; unitProcs only from crafts that saved it),
-- unitPrice (the sale price or an order's pay expected), unitCost and unitSold, days
-- (to sell, for regular crafts), and margin (the share of what sold that was profit,
-- 0.26 is 26%), and made = its crafts }.
function Ledger.Items(crafts)
	local groups, list = {}, {}
	for _, craft in ipairs(crafts) do
		if craft.itemID then
			local key = format("%d:%d:%s", craft.itemID, craft.rank, craft.kind)
			local group = groups[key]
			if not group then
				group = { itemID = craft.itemID, rank = craft.rank, kind = craft.kind, recipeID = craft.recipeID, made = {} }
				groups[key] = group
				list[#list + 1] = group
			end
			group.made[#group.made + 1] = craft
		end
	end
	for _, group in ipairs(list) do
		local total = Ledger.Summarize(group.made)
		for key, value in pairs(total) do group[key] = value end
		local soldForecast, soldDays, madeForecast, priced, soldCost, listed, done = 0, 0, 0, 0, 0, 0, 0
		local procsDone, procsGain = 0, 0
		-- Only crafts with a cost on record count toward cost, profit and margin.
		local costed, costedMoney = 0, 0
		local ownedQty, ownedCost = 0, 0
		for _, craft in ipairs(group.made) do
			soldForecast = soldForecast + craft.unit * craft.sold
			if not craft.noCost then
				soldCost = soldCost + craft.cost / craft.qty * craft.sold
				-- What was used at its cost made nothing here, so it isn't in the average.
				done = done + craft.sold + craft.used - craft.usedAtCost
				costed = costed + craft.qty
				costedMoney = costedMoney + craft.money
				if (craft.left or 0) > 0 and (craft.qty or 0) > 0 then
					ownedQty = ownedQty + craft.left
					ownedCost = ownedCost + craft.cost / craft.qty * craft.left
				end
			end
			if craft.hasProcs and not craft.noCost then
				procsDone = procsDone + craft.sold + craft.used
				procsGain = procsGain + craft.procGain
			end
			soldDays = soldDays + craft.soldDays
			if isSellableKind(craft.kind) then listed = listed + craft.sold end
			if craft.unit > 0 then
				madeForecast = madeForecast + craft.unit * craft.qty
				priced = priced + craft.qty
			end
		end
		-- What sold is what to compare with, once anything has.
		if priced > 0 then group.unitPrice = madeForecast / priced end
		if total.expected ~= 0 and costed > 0 then group.unitForecast = total.expected / costed end
		if done > 0 then group.unitProfit = total.earned / done end
		if procsDone > 0 then group.unitProcs = procsGain / procsDone end
		if costed > 0 then group.unitCost = total.cost / costed end
		if ownedQty > 0 then
			group.ownedQty = ownedQty
			group.ownedUnitCost = ownedCost / ownedQty
		end
		if listed > 0 then group.days = soldDays / listed end
		if total.sold > 0 then
			group.unitSold = total.money / total.sold
			group.unitPrice = soldForecast / total.sold
			if costedMoney > 0 then group.margin = (costedMoney - soldCost) / costedMoney end
		end
	end
	return list
end

---------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------

local function me()
	if ns.Ranks and ns.Ranks.Me then
		local _, key = ns.Ranks.Me()
		if key then return key end
	end
	local name, realm = UnitFullName("player")
	if not name or name == "" then name = UnitName("player") end
	if not realm or realm == "" then realm = GetNormalizedRealmName and GetNormalizedRealmName() or nil end
	if not realm or realm == "" then realm = GetRealmName and GetRealmName() or nil end
	if name and name ~= "" and realm and realm ~= "" then return name .. "-" .. realm end
	return (name and name ~= "" and name) or "?"
end

-- The rank in an item's link, or `fallback`: crafted items carry it in the link,
-- ranked materials are a separate item each.
local function rankOf(link, fallback)
	if C_TradeSkillUI and C_TradeSkillUI.GetItemCraftedQualityByItemInfo then
		local ok, rank = pcall(C_TradeSkillUI.GetItemCraftedQualityByItemInfo, link)
		if ok and rank and rank > 0 then return rank end
	end
	if C_TradeSkillUI and C_TradeSkillUI.GetItemReagentQualityByItemInfo then
		local ok, rank = pcall(C_TradeSkillUI.GetItemReagentQualityByItemInfo, link)
		if ok and rank and rank > 0 then return rank end
	end
	return fallback or 0
end

-- The item's name in a link, without the rank's icon.
local function nameIn(link)
	local name = link and link:match("%[(.-)%]")
	return name and strtrim((name:gsub("|A.-|a", "")))
end

local function kindOf(model)
	if not model or model.kind ~= "order" then return "craft" end
	local types = Enum.CraftingOrderType
	if model.orderType == types.Npc then return "patron" end
	if model.orderType == types.Personal then return "personal" end
	if model.orderType == types.Guild then return "guild" end
	return "public"
end

-- The kind of a craft with no model, from how it was started (see Results.lua).
local function kindStarted(started)
	if not (started and started.orderID and C_CraftingOrders) then return "craft" end
	local order = C_CraftingOrders.GetClaimedOrder()
	return kindOf({ kind = "order", orderType = order and order.orderType })
end

---------------------------------------------------------------------------
-- O(1) incremental owned-cost state helpers (avoids full Ledger rebuilds)
---------------------------------------------------------------------------

local function ocAdjustTotals(state, itemID, rank, dCost, dQty)
	if not (state and itemID and dQty ~= 0) then return end
	rank = rank or 0
	local key = format("%d:%d", itemID, rank)
	local bucket = state.byKey[key]
	if not bucket and dQty > 0 then
		bucket = { cost = 0, qty = 0 }
		state.byKey[key] = bucket
	end
	if bucket then
		bucket.qty = bucket.qty + dQty
		bucket.cost = bucket.cost + dCost
		if bucket.qty <= 0 then
			state.byKey[key] = nil
		elseif bucket.cost < 0 then
			bucket.cost = 0
		end
	end
	local agg = state.byItem[itemID]
	if not agg and dQty > 0 then
		agg = { cost = 0, qty = 0 }
		state.byItem[itemID] = agg
	end
	if agg then
		agg.qty = agg.qty + dQty
		agg.cost = agg.cost + dCost
		if agg.qty <= 0 then
			state.byItem[itemID] = nil
		elseif agg.cost < 0 then
			agg.cost = 0
		end
	end
end

local function ocFirstBatch(list)
	local first = list.first or 1
	while list[first] and list[first].left <= 0 and list[first].written <= 0 do
		first = first + 1
	end
	list.first = first
	return first
end

function OC.addBatch(state, itemID, t, character, rank, qty, cost, noCost)
	if not (state and itemID and (qty or 0) > 0) then return end
	rank = rank or 0
	local c = noCost and 0 or math.max(cost or 0, 0)
	local list = state.batches[itemID]
	if not list then
		list = { first = 1 }
		state.batches[itemID] = list
	end
	list[#list + 1] = {
		t = t or 0,
		character = character,
		itemID = itemID,
		rank = rank,
		qty = qty,
		left = qty,
		written = 0,
		unitCost = noCost and 0 or (c / qty),
		noCost = noCost or nil,
	}
	if not noCost then ocAdjustTotals(state, itemID, rank, c, qty) end
end

local function ocTakePass(state, list, start, t, rank, qty, character, toWritten)
	local r = rank or 0
	for i = start, #list do
		if qty <= 0 then break end
		local b = list[i]
		if b.t > t then break end
		if b.left > 0 and (r == 0 or b.rank == r) and (not character or b.character == character) then
			local amount = math.min(b.left, qty)
			b.left = b.left - amount
			qty = qty - amount
			if not b.noCost then ocAdjustTotals(state, b.itemID, b.rank, -(b.unitCost * amount), -amount) end
			if toWritten then
				if b.written == 0 then
					state.writtenItems[b.itemID] = (state.writtenItems[b.itemID] or 0) + 1
				end
				b.written = b.written + amount
				b.writtenAt = math.max(b.writtenAt or 0, t)
			end
		end
	end
	return qty
end

local function ocConsumeList(state, list, t, rank, qty, character, charOnly, toWritten, allowReclaim, reclaimCutoff)
	if not (state and list and (qty or 0) > 0) then return qty or 0 end
	local start = ocFirstBatch(list)
	if character then
		qty = ocTakePass(state, list, start, t, rank, qty, character, toWritten)
	end
	if not charOnly and qty > 0 then
		qty = ocTakePass(state, list, start, t, rank, qty, nil, toWritten)
	end
	if allowReclaim and qty > 0 and character then
		local r = rank or 0
		local checkAt = reclaimCutoff or t
		for i = start, #list do
			if qty <= 0 then break end
			local b = list[i]
			if b.t > t then break end
			if b.written > 0 and b.character == character and (r == 0 or b.rank == r)
				and (not b.writtenAt or checkAt >= b.writtenAt) then
				local amount = math.min(b.written, qty)
				b.written = b.written - amount
				if b.written == 0 then
					local rem = (state.writtenItems[b.itemID] or 1) - 1
					state.writtenItems[b.itemID] = rem > 0 and rem or nil
				end
				qty = qty - amount
			end
		end
	end
	ocFirstBatch(list)
	return qty
end

function OC.consume(state, itemID, t, rank, qty, character, charOnly, toWritten, allowReclaim, reclaimCutoff)
	if not (state and itemID) then return qty or 0 end
	local list = state.batches[itemID]
	if not list then return qty or 0 end
	return ocConsumeList(state, list, t, rank, qty, character, charOnly, toWritten, allowReclaim, reclaimCutoff)
end

function OC.trackPost(state, post)
	if not (state and post and post.itemID) then return end
	if post.name then
		local list = state.postsByName[post.name]
		if not list then
			list = {}
			state.postsByName[post.name] = list
		end
		list[#list + 1] = post
	end
	local byItem = state.postsByItem[post.itemID]
	if not byItem then
		byItem = { maxHours = MAX_POST_HOURS }
		state.postsByItem[post.itemID] = byItem
	end
	local h = post.hours or MAX_POST_HOURS
	if h > byItem.maxHours then byItem.maxHours = h end
	byItem[#byItem + 1] = post
end

function OC.pullPost(state, itemID, t, character, qty, unit)
	if not (state and itemID and (qty or 0) > 0) then return end
	local itemPosts = state.postsByItem[itemID]
	if not itemPosts then return end
	local minPostT = t - ((itemPosts.maxHours or MAX_POST_HOURS) * 3600 + CRAFT_SLACK)
	for i = #itemPosts, 1, -1 do
		if qty <= 0 then break end
		local post = itemPosts[i]
		if post.t < minPostT then break end
		if post.t <= t and t <= post.t + (post.hours or MAX_POST_HOURS) * 3600 + CRAFT_SLACK
			and post.character == character and math.abs(post.unit - unit) <= PRICE_SLACK
			and post.left > post.pulled then
			local amount = math.min(post.left - post.pulled, qty)
			post.pulled = post.pulled + amount
			qty = qty - amount
		end
	end
end

function OC.reclaimPosted(state, character, itemID, rank, liveQty, postAt)
	if not (state and character and itemID and (liveQty or 0) > 0) then return end
	if not state.writtenItems[itemID] then return end
	local list = state.batches[itemID]
	if not list then return end
	local r = rank or 0
	local start = ocFirstBatch(list)
	local avail = 0
	for i = start, #list do
		local b = list[i]
		if b.left > 0 and b.character == character and (r == 0 or b.rank == r) then
			avail = avail + b.left
		end
	end
	local excess = liveQty - avail
	if excess <= 0 then return end
	for i = start, #list do
		if excess <= 0 then break end
		local b = list[i]
		if b.written > 0 and b.character == character and (r == 0 or b.rank == r)
			and (not postAt or not b.writtenAt or postAt >= b.writtenAt) then
			local amount = math.min(b.written, excess)
			b.written = b.written - amount
			if b.written == 0 then
				local rem = (state.writtenItems[b.itemID] or 1) - 1
				state.writtenItems[b.itemID] = rem > 0 and rem or nil
			end
			b.left = b.left + amount
			if not b.noCost then ocAdjustTotals(state, b.itemID, b.rank, b.unitCost * amount, amount) end
			excess = excess - amount
		end
	end
end

function OC.consumeSale(state, saleT, character, saleName, qty, unit)
	if not (state and saleName and (qty or 0) > 0) then return end
	local post = findPost(state.postsByName, { t = saleT, character = character, name = saleName, unit = unit })
	local itemID, rank
	if post then
		post.left = math.max(post.left - qty, post.pulled)
		itemID, rank = post.itemID, post.rank
	end
	local by = saleT + CRAFT_SLACK
	if itemID then
		OC.consume(state, itemID, by, rank, qty, character, false, false, state.writtenItems[itemID] ~= nil, saleT)
		return
	end
	local ids = craftedNameToItems[saleName]
	if not ids or #ids == 0 then return end
	if #ids == 1 then
		local id = ids[1]
		OC.consume(state, id, by, rank, qty, character, false, false, state.writtenItems[id] ~= nil, saleT)
		return
	end
	local merged, anyWritten = {}, false
	for _, id in ipairs(ids) do
		local list = state.batches[id]
		if list then
			if state.writtenItems[id] then anyWritten = true end
			for i = ocFirstBatch(list), #list do
				local b = list[i]
				if b.left > 0 or b.written > 0 then merged[#merged + 1] = b end
			end
		end
	end
	if #merged > 0 then
		sortByTime(merged)
		ocConsumeList(state, merged, by, rank, qty, character, false, false, anyWritten, saleT)
		for _, id in ipairs(ids) do
			if state.batches[id] then ocFirstBatch(state.batches[id]) end
		end
	end
end

function OC.peekCost(itemID)
	local state = not OC.dirty and OC.state or nil
	local list = state and itemID and state.batches[itemID]
	if not list then return nil end
	for i = ocFirstBatch(list), #list do
		local b = list[i]
		if b.left > 0 then
			return b.unitCost, b.noCost or false
		end
	end
end

-- Applies an O(1) mutation to OC.state if warm, or queues it onto an in-flight
-- background build if that day was already snapshotted. Never triggers a rebuild.
function OC.mutate(recDay, fn)
	if OC.state and not OC.dirty then
		fn(OC.state)
	elseif OC.job and (not OC.job.hasDay[recDay] or recDay <= OC.job.lastUnpackedDay) then
		OC.job.deferredOps[#OC.job.deferredOps + 1] = fn
	end
end

-- A craft that just finished: the game's result, the model on screen and what
-- Results worked out. With the panel hidden or on another recipe there's no model:
-- no forecast and no materials cost, and `started` says what's known of the craft.
function Ledger.RecordCraft(data, model, result, started)
	if not saved then return end
	local t = time()
	local link = data.hyperlink ~= "" and data.hyperlink or nil
	local itemID = data.itemID
	-- An enchant on a vellum makes the scroll the panel priced.
	if data.isEnchant then
		link = model and model.output and model.output.link
		itemID = link and C_Item.GetItemInfoInstant(link)
	end
	-- A recraft, or a recipe that makes nothing to sell.
	if model and model.kind == "craft" and not model.output and not model.isProcessing then link = nil end
	if not link then itemID = nil end
	-- A shaman's imbue or a rogue's poison reports as an enchant, with no recipe open.
	if not (itemID or model) then return end
	local kind = model and kindOf(model) or kindStarted(started)
	local qty = math.max(data.quantity or 1, 1)
	local unit = result and result.unit
	if not unit and link and kind == "craft" then
		local price = ns.Prices.Sale(link, itemID)
		if ns.Prices.NetProceeds then
			local net = ns.Prices.NetProceeds(link, itemID, price, qty)
			if net and net > 0 then unit = net / qty end
		elseif price then
			unit = ns.db.ahCut and price * (1 - ns.AH_CUT) or price
		end
	end
	local cost = model and (model.realCost or 0) - (result and result.savedValue or 0) or 0
	local actual = result and result.actual or 0
	local recipeID = model and model.recipeID or (started and started.recipeID) or 0
	local profession = recipeID > 0 and C_TradeSkillUI.GetProfessionInfoByRecipeID(recipeID)
	if itemID then
		rememberCraftedItem(itemID, nameIn(link)
			or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)))
	end

	local rank = rankOf(link, data.craftingQuality)
	local meKey = me()
	local meIdx = indexOf(meKey)
	local costWhole = whole(cost)
	local noCost = model == nil
	appendRaw("crafts", t, meIdx, indexOf(profession and profession.professionName), recipeID, itemID or 0,
		rank, qty, kind, whole(unit), costWhole,
		whole(model and ns.Model.Shown(model)), whole(actual), whole(model and model.total), whole(result and result.bonus),
		noCost and 1 or 0)

	-- Your own crafts used as materials aren't waiting to sell. Fall back to the
	-- recipe schematic when crafted with the panel closed so intermediate mats
	-- still get marked as used.
	local returned = {}
	for _, entry in ipairs(data.resourcesReturned or {}) do
		local id = entry.reagent and entry.reagent.itemID
		if id then returned[id] = (returned[id] or 0) + (entry.quantity or 0) end
	end
	local usedMats = model and model.materials
	if not usedMats and recipeID > 0 and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then
		local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
		if ok and schem and schem.reagentSlotSchematics then
			usedMats = {}
			for _, slot in ipairs(schem.reagentSlotSchematics) do
				if slot.required ~= false and slot.reagents and #slot.reagents == 1
					and slot.reagents[1].itemID and (slot.quantityRequired or 0) > 0 then
					usedMats[#usedMats + 1] = { itemID = slot.reagents[1].itemID, qty = slot.quantityRequired }
				end
			end
		end
	end
	local spentList
	for _, material in ipairs(usedMats or {}) do
		if saved.items[material.itemID] then
			local spent = material.qty - (returned[material.itemID] or 0)
			-- Crafted (Craft myself, Cheapest way): this craft's cost counted it at
			-- what it costs to make.
			local atCost = ns.Chains and ns.Chains.Cost and ns.Chains.Cost(material.itemID) ~= nil
			if spent > 0 then
				appendRaw("used", t, material.itemID, spent, atCost and 1 or 0, meIdx)
				spentList = spentList or {}
				spentList[#spentList + 1] = { itemID = material.itemID, qty = spent }
			end
		end
	end
	costCache = nil
	local sellable = itemID and isSellableKind(kind) and qty > 0
	if spentList or sellable then
		OC.mutate(dayOf(t), function(state)
			if spentList then
				for _, entry in ipairs(spentList) do
					OC.consume(state, entry.itemID, t, nil, entry.qty, meKey, false, false, false)
				end
			end
			if sellable then
				OC.addBatch(state, itemID, t, meKey, rank, qty, costWhole, noCost)
			end
		end)
	end
	onChange()
end

-- A sale from the mailbox (see Sales.lua).
function Ledger.RecordSale(sale)
	if not saved or (sale.qty or 0) <= 0 then return end
	if sale.name and not (saved.saleItems and saved.saleItems[sale.name])
		and C_Item and C_Item.GetItemInfo and C_Item.GetItemInfoInstant then
		local _, link = C_Item.GetItemInfo(sale.name)
		local id = link and C_Item.GetItemInfoInstant(link)
		if id then Ledger.RememberSaleItem(sale.name, id) end
	end
	local keep = ns.db.ahCut and (1 - ns.AH_CUT) or 1
	local meKey = me()
	local unitWhole = whole(sale.money / sale.qty)
	appendRaw("sales", sale.t, indexOf(meKey), sale.name, sale.qty, whole(sale.net or sale.money * keep), unitWhole)
	if sale.name and craftedNames[sale.name] then
		costCache = nil
		local saleT, saleName, saleQty = sale.t, sale.name, sale.qty
		OC.mutate(dayOf(saleT), function(state)
			OC.consumeSale(state, saleT, meKey, saleName, saleQty, unitWhole)
		end)
	end
	onChange()
end

-- Something you crafted left you some other way than an auction or a craft (see
-- Gone.lua): `reason` is "vendor" (with what the vendor paid), "used", "destroyed",
-- "given" or "written". `rank` when it's known which.
function Ledger.RecordGone(itemID, qty, reason, money, rank)
	if not (saved and saved.items[itemID]) or (qty or 0) <= 0 then return end
	local t = time()
	local meKey = me()
	local r = rank or 0
	appendRaw("gone", t, indexOf(meKey), itemID, qty, reason, whole(money), r)
	costCache = nil
	OC.mutate(dayOf(t), function(state)
		local isWritten = reason == "written"
		local isVendor = reason == "vendor"
		OC.consume(state, itemID, t + CRAFT_SLACK, r, qty, meKey, isWritten, isWritten,
			isVendor and state.writtenItems[itemID] ~= nil, t)
	end)
	onChange()
end

local function ensureCostCache()
	if costCache then return costCache end
	costCache = {}
	for _, craft in ipairs((Ledger.Analyze(saved))) do
		if craft.itemID and isSellableKind(craft.kind) and craft.left > 0 then
			local bucket = costCache[craft.itemID]
			if not bucket then
				bucket = { list = {}, index = 1 }
				costCache[craft.itemID] = bucket
			end
			bucket.list[#bucket.list + 1] = craft
		end
	end
	return costCache
end

-- What one of an item you crafted cost to make, going by the oldest craft of it
-- with some left, and whether that cost isn't known. Nil when none is left on
-- record: then it wasn't one of your crafts. Consumes one unit from the cache.
local function costToMake(itemID)
	local bucket = ensureCostCache()[itemID]
	while bucket and bucket.index <= #bucket.list do
		local craft = bucket.list[bucket.index]
		if craft.left > 0 then
			local each = craft.cost / craft.qty
			local noCost = craft.noCost or false
			craft.left = craft.left - 1
			if craft.left <= 0 then bucket.index = bucket.index + 1 end
			return each, noCost
		end
		bucket.index = bucket.index + 1
	end
end

local function enchantingName()
	local get = C_TradeSkillUI.GetProfessionInfoBySkillLineID
	local ok, info = pcall(get or error, ENCHANTING)
	local name = ok and info and info.professionName
	return name and name ~= "" and name or "Enchanting"
end

-- A Retail processing operation that just completed (Shattering, Prospecting,
-- Milling, Crushing, Unraveling, Thaumaturgy, Pilfering). Records the full
-- operation in `day.processes` (exact inputs minus Resourcefulness, all outputs,
-- actual profit/loss) and also logs each output stack in `day.crafts` (kind =
-- "process") with proportionally allocated input cost so downstream AH sales
-- and craft-material usage reconcile cleanly without double-counting.
function Ledger.RecordProcess(op)
	if not (saved and op) then return end
	local t = op.t or time()
	local meIdx = indexOf(me())
	local profName = op.profession
	if (not profName or profName == "") and (op.recipeID or 0) > 0
		and C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoByRecipeID then
		local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoByRecipeID, op.recipeID)
		if ok and info and info.professionName and info.professionName ~= "" then
			profName = info.professionName
		end
	end
	local profIdx = indexOf(profName)
	saved.procItems = saved.procItems or {}

	local inParts = {}
	for _, inp in ipairs(op.inputs or {}) do
		if inp.itemID and inp.itemID > 0 and (inp.qty or 0) > 0 then
			local n = inp.name or nameIn(inp.link) or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(inp.itemID))
			if n and n ~= "" and not saved.procItems[inp.itemID] then saved.procItems[inp.itemID] = n end
			inParts[#inParts + 1] = format("%d:%d:%d", inp.itemID, inp.qty, whole(inp.unit or 0))
		end
	end

	local outParts = {}
	local worth, count = 0, 0
	for _, out in ipairs(op.outputs or {}) do
		if out.itemID and out.itemID > 0 and (out.qty or 0) > 0 then
			local n = out.name or nameIn(out.link) or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(out.itemID))
			rememberCraftedItem(out.itemID, n)
			local u = whole(out.unit or 0)
			outParts[#outParts + 1] = format("%d:%d:%d:%d", out.itemID, out.rank or 0, out.qty, u)
			worth = worth + (out.value or (u * out.qty))
			count = count + out.qty
		end
	end

	appendRaw("processes", t, meIdx, profIdx, op.recipeID or 0, 1, whole(op.cost), whole(op.value), whole(op.profit),
		table.concat(inParts, ","), table.concat(outParts, ","), op.primaryInputID or 0)

	-- Mark any consumed inputs that were previously crafted as used up.
	local meKey = me()
	local spentInputs
	for _, inp in ipairs(op.inputs or {}) do
		if inp.itemID and saved.items[inp.itemID] and (inp.qty or 0) > 0 then
			appendRaw("used", t, inp.itemID, inp.qty, 0, meIdx)
			spentInputs = spentInputs or {}
			spentInputs[#spentInputs + 1] = { itemID = inp.itemID, qty = inp.qty }
		end
	end

	-- Record each output stack in `day.crafts` with proportional cost allocation
	-- so downstream auction sales and craft consumption reconcile cleanly.
	local totalCost = op.cost or 0
	local addedOutputs
	for _, out in ipairs(op.outputs or {}) do
		if out.itemID and out.itemID > 0 and (out.qty or 0) > 0 then
			local outVal = out.value or ((out.unit or 0) * out.qty)
			local share = worth > 0 and (outVal / worth) or (count > 0 and (out.qty / count) or 0)
			local allocCost = totalCost * share
			local allocWhole = whole(allocCost)
			local rank = out.rank or 0
			appendRaw("crafts", t, meIdx, profIdx, op.recipeID or 0, out.itemID, rank, out.qty, "process",
				whole(out.unit or 0), allocWhole, 0, whole(outVal - allocCost), "", "", 0)
			addedOutputs = addedOutputs or {}
			addedOutputs[#addedOutputs + 1] = { itemID = out.itemID, rank = rank, qty = out.qty, cost = allocWhole }
		end
	end
	costCache = nil
	if spentInputs or addedOutputs then
		OC.mutate(dayOf(t), function(state)
			if spentInputs then
				for _, inp in ipairs(spentInputs) do
					OC.consume(state, inp.itemID, t, nil, inp.qty, meKey, false, false, false)
				end
			end
			if addedOutputs then
				for _, out in ipairs(addedOutputs) do
					OC.addBatch(state, out.itemID, t, meKey, out.rank, out.qty, out.cost, false)
				end
			end
		end)
	end
	onChange()
end

-- You disenchanted something and got `loot` ({ { itemID, link, qty } ... }, see
-- Gone.lua). Each material is on record as a craft of it, and waits to sell like
-- any other. When what you disenchanted was a craft of yours (`sourceID`), that
-- one went into them as their material: what it cost to make is what they cost,
-- split by what each is worth. Anything else you disenchant cost nothing to make.
function Ledger.RecordDisenchant(sourceID, loot)
	if not saved or #loot == 0 then return end
	local t = time()
	local meKey = me()
	local character, profession = indexOf(meKey), indexOf(enchantingName())
	local cost, unknown, usedOwn = 0, false, false
	if sourceID and saved.items[sourceID] then
		local each, noCost
		if OC.state and not OC.dirty then
			each, noCost = OC.peekCost(sourceID)
		else
			each, noCost = costToMake(sourceID)
		end
		if each then
			cost, unknown, usedOwn = each, noCost, true
			-- Counted at what it cost to make: the profit is all in what it gave.
			appendRaw("used", t, sourceID, 1, 1, character)
		end
	end
	local keep = ns.db.ahCut and (1 - ns.AH_CUT) or 1
	local worth, count = 0, 0
	for _, item in ipairs(loot) do
		local price = ns.Prices.Sale(item.link, item.itemID)
		if ns.Prices.NetProceeds then
			local itemQty = math.max(item.qty or 1, 1)
			local net, info = ns.Prices.NetProceeds(item.link or ("item:" .. item.itemID), item.itemID, price, itemQty)
			item.unit = (net and net > 0) and (net / itemQty) or 0
			item.sellTo = (net and net > 0) and info
				and (info.soldToDisenchant and "disenchant" or (info.soldToVendor and "vendor" or "ah")) or nil
		else
			item.unit = price and price * keep or 0
			item.sellTo = price and "ah" or nil
		end
		worth = worth + item.unit * item.qty
		count = count + item.qty
	end
	local addedLoot
	for _, item in ipairs(loot) do
		local share = worth > 0 and item.unit * item.qty / worth or item.qty / count
		local itemCost = cost * share
		local itemCostWhole = whole(itemCost)
		local rank = rankOf(item.link, 0)
		rememberCraftedItem(item.itemID, nameIn(item.link))
		-- No forecasts: the panel had nothing to say about it.
		appendRaw("crafts", t, character, profession, Ledger.DISENCHANT, item.itemID, rank, item.qty, "craft",
			whole(item.unit), itemCostWhole, 0, whole(item.unit * item.qty - itemCost), "", "", unknown and 1 or 0)
		if (item.qty or 0) > 0 then
			addedLoot = addedLoot or {}
			addedLoot[#addedLoot + 1] = { itemID = item.itemID, rank = rank, qty = item.qty, cost = itemCostWhole }
		end
		if costCache and item.qty > 0 then
			local bucket = costCache[item.itemID]
			if not bucket then
				bucket = { list = {}, index = 1 }
				costCache[item.itemID] = bucket
			end
			bucket.list[#bucket.list + 1] = {
				itemID = item.itemID, kind = "craft", qty = item.qty, left = item.qty,
				cost = itemCostWhole, noCost = unknown,
			}
		end
	end
	if usedOwn or addedLoot then
		OC.mutate(dayOf(t), function(state)
			if usedOwn then
				OC.consume(state, sourceID, t, nil, 1, meKey, false, false, false)
			end
			if addedLoot then
				for _, out in ipairs(addedLoot) do
					OC.addBatch(state, out.itemID, t, meKey, out.rank, out.qty, out.cost, unknown)
				end
			end
		end)
	end
	if ns.SessionLog and ns.SessionLog.Record then
		local srcName = sourceID and (Ledger.ItemName(sourceID) or ("Item #" .. tostring(sourceID))) or nil
		local sessionInputs = sourceID and { {
			itemID = sourceID,
			name = srcName,
			qty = 1,
			unit = cost,
			cost = cost,
		} } or {}
		local sessionOutputs = {}
		for _, item in ipairs(loot) do
			sessionOutputs[#sessionOutputs + 1] = {
				itemID = item.itemID,
				link = item.link or ("item:" .. item.itemID),
				name = nameIn(item.link) or Ledger.ItemName(item.itemID),
				rank = rankOf(item.link, 0),
				qty = item.qty,
				unit = item.unit,
				value = item.unit * item.qty,
				sellTo = item.sellTo,
			}
		end
		ns.SessionLog.Record({
			t = t,
			kind = "disenchant",
			recipeID = Ledger.DISENCHANT,
			name = "Disenchant",
			profession = enchantingName(),
			primaryInputID = sourceID,
			primaryInputName = srcName,
			inputs = sessionInputs,
			outputs = sessionOutputs,
			cost = cost,
			value = worth,
			profit = worth - cost,
		})
	end
	onChange()
end

-- Every item you've crafted: itemID -> its name. Not to be changed.
function Ledger.CraftedItems()
	return saved and saved.items or {}
end

local OWNED_BUDGET_MS = 2.0
local OWNED_FALLBACK_UNITS = 400

local function ocNowMs()
	return debugprofilestop and debugprofilestop() or nil
end

local function ocOverBudget(deadline, units)
	if deadline then return ocNowMs() >= deadline end
	return units >= OWNED_FALLBACK_UNITS
end

local function ocNewEmptyState()
	return { byKey = {}, byItem = {}, batches = {}, writtenItems = {}, postsByName = {}, postsByItem = {} }
end

local function ocCopyRecentPosts(state, posts, now)
	if not posts then return end
	for _, post in ipairs(posts) do
		if post.left > post.pulled and now < post.t + (post.hours or MAX_POST_HOURS) * 3600 + 2 * CRAFT_SLACK then
			OC.trackPost(state, {
				t = post.t, character = post.character, itemID = post.itemID, rank = post.rank or 0,
				qty = post.qty, left = post.left, pulled = post.pulled,
				unit = post.unit, name = post.name, hours = post.hours,
			})
		end
	end
end

local function buildOwnedCostState(crafts, posts)
	local state = ocNewEmptyState()
	for _, craft in ipairs(crafts or {}) do
		local left = craft.left or 0
		local written = craft.written or 0
		if craft.itemID and isSellableKind(craft.kind) and (craft.qty or 0) > 0 and (left > 0 or written > 0) then
			local rank = craft.rank or 0
			local unitCost = craft.noCost and 0 or (math.max(craft.cost or 0, 0) / craft.qty)
			local list = state.batches[craft.itemID]
			if not list then
				list = { first = 1 }
				state.batches[craft.itemID] = list
			end
			list[#list + 1] = {
				t = craft.t or 0, character = craft.character, itemID = craft.itemID, rank = rank,
				qty = craft.qty, left = left, written = written, writtenAt = craft.writtenAt,
				unitCost = unitCost, noCost = craft.noCost or nil,
			}
			if written > 0 then
				state.writtenItems[craft.itemID] = (state.writtenItems[craft.itemID] or 0) + 1
			end
			if left > 0 and not craft.noCost then
				ocAdjustTotals(state, craft.itemID, rank, unitCost * left, left)
			end
		end
	end
	ocCopyRecentPosts(state, posts, time())
	OC.state = state
	OC.dirty = false
	OC.wantRebuild = false
	OC.job = nil
	return state
end

-- Per-field line parsers for the time-sliced owned-cost builder.
local OC_PARSERS = {
	crafts = function(job, fields)
		local t = tonumber(fields[1])
		local character = job.names[tonumber(fields[2])]
		if character then
			local prev = job.craftCharAt[t]
			if prev == nil then job.craftCharAt[t] = character
			elseif prev ~= character then job.craftCharAt[t] = false end
		end
		local kind = fields[8]
		local itemID = tonumber(fields[5]) or 0
		if isSellableKind(kind) and itemID > 0 then
			local recipeID = tonumber(fields[4]) or 0
			local cost = tonumber(fields[10]) or 0
			local noCost = fields[15] == "1" or (fields[15] == nil and recipeID == 0 and cost == 0)
			local qty = tonumber(fields[7]) or 0
			job.crafts[#job.crafts + 1] = {
				t = t, character = character, itemID = itemID,
				rank = tonumber(fields[6]) or 0, qty = qty, left = qty,
				written = 0, posted = 0,
				kind = kind, cost = math.max(cost, 0), noCost = noCost or nil,
			}
		end
	end,
	sales = function(job, fields)
		local name = fields[3]
		if name and job.nameMap[name] then
			job.sales[#job.sales + 1] = {
				t = tonumber(fields[1]), character = job.names[tonumber(fields[2])],
				name = name, qty = tonumber(fields[4]), unit = tonumber(fields[6]),
			}
		end
	end,
	used = function(job, fields)
		local itemID = tonumber(fields[2])
		if itemID and job.items[itemID] then
			job.used[#job.used + 1] = {
				t = tonumber(fields[1]), itemID = itemID, qty = tonumber(fields[3]),
				character = fields[5] and job.names[tonumber(fields[5])] or nil, isUsed = true,
			}
		end
	end,
	gone = function(job, fields)
		local itemID = tonumber(fields[3])
		if itemID and job.items[itemID] then
			job.gone[#job.gone + 1] = {
				t = tonumber(fields[1]), character = job.names[tonumber(fields[2])],
				itemID = itemID, qty = tonumber(fields[4]),
				reason = fields[5], rank = tonumber(fields[7]) or 0, isGone = true,
			}
		end
	end,
	posts = function(job, fields)
		local itemID = tonumber(fields[3])
		if itemID and job.items[itemID] then
			job.posts[#job.posts + 1] = {
				t = tonumber(fields[1]), character = job.names[tonumber(fields[2])],
				itemID = itemID, rank = tonumber(fields[4]) or 0,
				qty = tonumber(fields[5]), left = tonumber(fields[5]), pulled = 0, up = 0,
				unit = tonumber(fields[6]), name = fields[7], hours = tonumber(fields[8]),
			}
		end
	end,
	pulled = function(job, fields)
		local itemID = tonumber(fields[3])
		if itemID and job.items[itemID] then
			job.pulled[#job.pulled + 1] = {
				t = tonumber(fields[1]), character = job.names[tonumber(fields[2])],
				itemID = itemID, qty = tonumber(fields[4]),
				unit = tonumber(fields[5]) or 0, isPulled = true,
			}
		end
	end,
	bought = function(job, fields)
		local itemID = tonumber(fields[3])
		local name = fields[9]
		if (itemID and job.items[itemID]) or (name and job.nameMap[name]) then
			local qty = tonumber(fields[5]) or 0
			job.bought[#job.bought + 1] = {
				t = tonumber(fields[1]), character = job.names[tonumber(fields[2])],
				itemID = itemID, rank = tonumber(fields[4]) or 0,
				qty = qty, left = qty, name = name,
			}
		end
	end,
}

local function newOwnedCostJob(records)
	local items = records.items or {}
	local nameMap, dupName = {}, false
	for _, n in pairs(items) do
		if type(n) == "string" and n ~= "" then
			if nameMap[n] then dupName = true else nameMap[n] = true end
		end
	end
	local hasWritten = hasWrittenIn(records)
	local needPosts = hasWritten or ns.QUALITY_CRAFTING == true or dupName
	local fieldsToRead = { "crafts", "sales", "used", "gone" }
	if needPosts then
		fieldsToRead[#fieldsToRead + 1] = "posts"
		fieldsToRead[#fieldsToRead + 1] = "pulled"
	end
	if hasWritten then
		fieldsToRead[#fieldsToRead + 1] = "bought"
	end
	local keys = sortedDayKeys(records.days)
	local hasDay = {}
	for _, k in ipairs(keys) do hasDay[k] = true end
	return {
		records = records,
		names = records.names or {},
		items = items,
		nameMap = nameMap,
		hasWritten = hasWritten,
		needPosts = needPosts,
		fieldsToRead = fieldsToRead,
		keys = keys,
		hasDay = hasDay,
		lastUnpackedDay = -1,
		phase = "unpack",
		dayIdx = 1,
		curDay = nil,
		fieldIdx = 1,
		strPos = 1,
		scratchParts = {},
		scratchPrev = 0,
		sub = 1,
		cursor = 1,
		crafts = {},
		sales = {},
		posts = {},
		used = {},
		gone = {},
		pulled = {},
		bought = {},
		craftCharAt = {},
		byItem = {},
		byName = {},
		postsByName = {},
		postsByItem = {},
		boughtByName = {},
		events = {},
		writtenByItem = {},
		writtenByName = {},
		inWrittenItem = {},
		inWrittenName = {},
		deferredOps = {},
		outState = nil,
	}
end

local function jobTrackWritten(job, craft)
	if craft.itemID and not job.inWrittenItem[craft] then
		job.inWrittenItem[craft] = true
		local wl = job.writtenByItem[craft.itemID]
		if not wl then
			wl = {}
			job.writtenByItem[craft.itemID] = wl
		end
		wl[#wl + 1] = craft
	end
	local itemName = craft.itemID and job.items[craft.itemID]
	if itemName and not job.inWrittenName[craft] then
		job.inWrittenName[craft] = true
		local wn = job.writtenByName[itemName]
		if not wn then
			wn = {}
			job.writtenByName[itemName] = wn
		end
		wn[#wn + 1] = craft
	end
end

local function jobFirstWritten(wlist)
	local first = wlist.first or 1
	while wlist[first] and wlist[first].written <= 0 do first = first + 1 end
	wlist.first = first
	return first
end

-- Advances `job` by up to one frame budget (2ms when debugprofilestop exists, or
-- OWNED_FALLBACK_UNITS in headless tests). Returns true when complete.
local function stepOwnedCostJob(job, useBudget)
	local startMs = useBudget and ocNowMs() or nil
	local deadline = startMs and (startMs + OWNED_BUDGET_MS) or nil
	local units = 0

	while true do
		local phase = job.phase
		if phase == "unpack" then
			while job.dayIdx <= #job.keys do
				if job.curDay == nil then
					local dayKey = job.keys[job.dayIdx]
					job.lastUnpackedDay = dayKey
					local raw = job.records.days[dayKey]
					job.curDay = raw and {
						crafts = raw.crafts, sales = raw.sales, used = raw.used, gone = raw.gone,
						posts = raw.posts, pulled = raw.pulled, bought = raw.bought,
					} or false
					job.fieldIdx = 1
					job.strPos = 1
				end
				if job.curDay then
					while job.fieldIdx <= #job.fieldsToRead do
						local fname = job.fieldsToRead[job.fieldIdx]
						local text = job.curDay[fname]
						if text then
							local len = #text
							local pos = job.strPos
							local parts, prev = job.scratchParts, job.scratchPrev
							local parser = OC_PARSERS[fname]
							while pos <= len do
								local nl = text:find("\n", pos, true)
								local lineEnd = nl and (nl - 1) or len
								if lineEnd >= pos then
									prev = splitInto(text:sub(pos, lineEnd), parts, prev)
									parser(job, parts)
									units = units + 1
									if useBudget and units % 128 == 0 and ocOverBudget(deadline, units) then
										job.strPos = nl and (nl + 1) or (len + 1)
										job.scratchPrev = prev
										return false
									end
								end
								pos = nl and (nl + 1) or (len + 1)
							end
							job.scratchPrev = prev
						end
						job.fieldIdx = job.fieldIdx + 1
						job.strPos = 1
					end
				end
				job.curDay = nil
				job.dayIdx = job.dayIdx + 1
				if useBudget and ocOverBudget(deadline, units) then return false end
			end
			job.phase, job.sub, job.cursor = "index", 1, 1

		elseif phase == "index" then
			if job.sub == 1 then
				sortByTime(job.crafts)
				sortByTime(job.sales)
				sortByTime(job.used)
				sortByTime(job.gone)
				if job.needPosts then
					sortByTime(job.posts)
					sortByTime(job.pulled)
				end
				if job.hasWritten then sortByTime(job.bought) end
				job.sub, job.cursor = 2, 1
				units = units + 100
				if useBudget and ocOverBudget(deadline, units) then return false end
			elseif job.sub == 2 then
				local crafts, items, byItem, byName = job.crafts, job.items, job.byItem, job.byName
				local n = #crafts
				while job.cursor <= n do
					local craft = crafts[job.cursor]
					local list = byItem[craft.itemID]
					if not list then
						list = {}
						byItem[craft.itemID] = list
					end
					list[#list + 1] = craft
					local name = items[craft.itemID]
					if name then
						local named = byName[name]
						if not named then
							named = {}
							byName[name] = named
						end
						named[#named + 1] = craft
					end
					job.cursor = job.cursor + 1
					units = units + 1
					if useBudget and units % 256 == 0 and ocOverBudget(deadline, units) then return false end
				end
				job.sub, job.cursor = 3, 1
			elseif job.sub == 3 then
				if job.needPosts then
					local posts, postsByName, postsByItem = job.posts, job.postsByName, job.postsByItem
					local n = #posts
					while job.cursor <= n do
						local post = posts[job.cursor]
						if post.name then
							local list = postsByName[post.name]
							if not list then
								list = {}
								postsByName[post.name] = list
							end
							list[#list + 1] = post
						end
						local list = postsByItem[post.itemID]
						if not list then
							list = { maxHours = MAX_POST_HOURS }
							postsByItem[post.itemID] = list
						end
						local h = post.hours or MAX_POST_HOURS
						if h > list.maxHours then list.maxHours = h end
						list[#list + 1] = post
						job.cursor = job.cursor + 1
						units = units + 1
						if useBudget and units % 256 == 0 and ocOverBudget(deadline, units) then return false end
					end
				end
				job.sub, job.cursor = 4, 1
			elseif job.sub == 4 then
				if job.hasWritten then
					local bought, boughtByName = job.bought, job.boughtByName
					local n = #bought
					while job.cursor <= n do
						local entry = bought[job.cursor]
						if entry.name then
							local list = boughtByName[entry.name]
							if not list then
								list = {}
								boughtByName[entry.name] = list
							end
							list[#list + 1] = entry
						end
						job.cursor = job.cursor + 1
						units = units + 1
						if useBudget and units % 256 == 0 and ocOverBudget(deadline, units) then return false end
					end
				end
				job.sub, job.cursor = 5, 1
			else
				local events = job.events
				for _, e in ipairs(job.sales) do events[#events + 1] = e end
				for _, e in ipairs(job.used) do events[#events + 1] = e end
				for _, e in ipairs(job.gone) do events[#events + 1] = e end
				if job.needPosts then
					for _, e in ipairs(job.pulled) do events[#events + 1] = e end
				end
				sortByTime(events)
				job.phase, job.cursor = "match", 1
				units = units + 100
				if useBudget and ocOverBudget(deadline, units) then return false end
			end

		elseif phase == "match" then
			local events, n = job.events, #job.events
			local byItem, byName = job.byItem, job.byName
			local postsByName, postsByItem = job.postsByName, job.postsByItem
			local boughtByName, craftCharAt = job.boughtByName, job.craftCharAt
			local writtenByItem, writtenByName = job.writtenByItem, job.writtenByName
			while job.cursor <= n do
				local event = events[job.cursor]
				if event.isUsed then
					local usedChar = event.character or (craftCharAt[event.t] or nil)
					fromOldest(byItem[event.itemID], event.t, nil, event.qty, nil, usedChar, false)
				elseif event.isPulled then
					local qty = event.qty
					local itemPosts = postsByItem[event.itemID]
					if itemPosts then
						local seen, pn = itemPosts.seen or 0, #itemPosts
						while seen < pn and itemPosts[seen + 1].t <= event.t do seen = seen + 1 end
						itemPosts.seen = seen
						local minPostT = event.t - ((itemPosts.maxHours or MAX_POST_HOURS) * 3600 + CRAFT_SLACK)
						for index = seen, 1, -1 do
							if qty <= 0 then break end
							local post = itemPosts[index]
							if post.t < minPostT then break end
							if event.t <= post.t + (post.hours or MAX_POST_HOURS) * 3600 + CRAFT_SLACK
								and post.character == event.character
								and math.abs(post.unit - event.unit) <= PRICE_SLACK and post.left > post.pulled then
								local amount = math.min(post.left - post.pulled, qty)
								post.pulled = post.pulled + amount
								qty = qty - amount
							end
						end
					end
				elseif event.isGone then
					local isWritten = event.reason == "written"
					local charOnly = isWritten and event.character ~= nil
					local takeFn = isWritten and function(craft, amount)
						craft.written = craft.written + amount
						craft.writtenAt = math.max(craft.writtenAt or 0, event.t)
						jobTrackWritten(job, craft)
					end or nil
					local unplaced = fromOldest(byItem[event.itemID], event.t + CRAFT_SLACK, event.rank, event.qty, takeFn, event.character, charOnly)
					local wlist = unplaced > 0 and event.reason == "vendor" and event.character and writtenByItem[event.itemID] or nil
					if wlist then
						for index = jobFirstWritten(wlist), #wlist do
							if unplaced <= 0 then break end
							local craft = wlist[index]
							if craft.written > 0 and craft.t <= event.t + CRAFT_SLACK and craft.character == event.character
								and (event.rank == 0 or craft.rank == event.rank)
								and (not craft.writtenAt or event.t >= craft.writtenAt) then
								local amount = math.min(craft.written, unplaced)
								craft.written = craft.written - amount
								unplaced = unplaced - amount
							end
						end
					end
				else
					local list, rank = byName[event.name], nil
					local post
					if job.needPosts then
						post = findPost(postsByName, event)
						if post then
							post.left = math.max(post.left - event.qty, post.pulled)
							list, rank = byItem[post.itemID] or list, post.rank
						end
					end
					local by = event.t + CRAFT_SLACK
					local unplaced = fromOldest(list, by, rank, event.qty, nil, event.character, false)
					if unplaced > 0 and job.hasWritten then
						unplaced = fromOldest(boughtByName[event.name], by, rank, unplaced, nil, event.character, false)
					end
					local wlist = unplaced > 0 and event.character
						and ((post and writtenByItem[post.itemID]) or writtenByName[event.name]) or nil
					if wlist then
						for index = jobFirstWritten(wlist), #wlist do
							if unplaced <= 0 then break end
							local craft = wlist[index]
							if craft.written > 0 and craft.t <= by and craft.character == event.character
								and (not rank or rank == 0 or craft.rank == rank)
								and (not craft.writtenAt or event.t >= craft.writtenAt) then
								local amount = math.min(craft.written, unplaced)
								craft.written = craft.written - amount
								unplaced = unplaced - amount
							end
						end
					end
				end
				job.cursor = job.cursor + 1
				units = units + 1
				if useBudget and units % 128 == 0 and ocOverBudget(deadline, units) then return false end
			end
			if next(writtenByItem) ~= nil then
				job.phase, job.sub, job.cursor = "reclaim", 1, 1
			else
				job.phase, job.cursor = "finalize", 1
				job.outState = ocNewEmptyState()
			end

		elseif phase == "reclaim" then
			local now = time()
			local byItem, writtenByItem = job.byItem, job.writtenByItem
			if not job.boughtFree then
				local boughtFree = {}
				for _, entry in ipairs(job.bought) do
					if entry.left > 0 and entry.character and entry.itemID and writtenByItem[entry.itemID] then
						local list = boughtFree[entry.itemID]
						if not list then
							list = {}
							boughtFree[entry.itemID] = list
						end
						list[#list + 1] = { character = entry.character, rank = entry.rank or 0, left = entry.left }
					end
				end
				job.boughtFree = boughtFree
			end
			local function reclaimAssign(character, itemID, rank, qty, postAt)
				if qty <= 0 or not writtenByItem[itemID] then return end
				local list = byItem[itemID]
				if not list then return end
				for index = firstLeft(list), #list do
					if qty <= 0 then break end
					local craft = list[index]
					local free = craft.left - craft.posted
					if free > 0 and craft.character == character and (rank == 0 or craft.rank == rank) then
						local amount = math.min(free, qty)
						craft.posted = craft.posted + amount
						qty = qty - amount
					end
				end
				if qty <= 0 then return end
				for _, entry in ipairs(job.boughtFree[itemID] or {}) do
					if qty <= 0 then break end
					if entry.left > 0 and entry.character == character and (rank == 0 or entry.rank == rank) then
						local take = math.min(entry.left, qty)
						entry.left = entry.left - take
						qty = qty - take
					end
				end
				if qty <= 0 then return end
				local wlist = writtenByItem[itemID]
				for index = jobFirstWritten(wlist), #wlist do
					if qty <= 0 then break end
					local craft = wlist[index]
					if craft.written > 0 and craft.character == character and (rank == 0 or craft.rank == rank)
						and (not postAt or not craft.writtenAt or postAt >= craft.writtenAt) then
						local amount = math.min(craft.written, qty)
						craft.written = craft.written - amount
						craft.left = craft.left + amount
						craft.posted = craft.posted + amount
						qty = qty - amount
					end
				end
			end
			if job.sub == 1 then
				local posts, liveSnaps = job.posts, job.records.live
				local n = #posts
				while job.cursor <= n do
					local post = posts[job.cursor]
					if now < post.t + (post.hours or MAX_POST_HOURS) * 3600 then
						local up = math.max(post.left - post.pulled, 0)
						if up > 0 and writtenByItem[post.itemID] then
							local snap = liveSnaps and liveSnaps[post.character]
							if not snap or post.t > snap.at then
								reclaimAssign(post.character, post.itemID, post.rank, up, post.t)
							end
						end
					end
					job.cursor = job.cursor + 1
					units = units + 1
					if useBudget and units % 256 == 0 and ocOverBudget(deadline, units) then return false end
				end
				job.sub = 2
			end
			local numSales = #job.sales
			for character, snap in pairs(job.records.live or {}) do
				local live, liveByName = {}, {}
				for _, entry in ipairs(snap.list or {}) do
					if (entry.qty or 0) > 0 and writtenByItem[entry.itemID]
						and (not entry.expiresAt or now < entry.expiresAt) then
						local copy = {
							itemID = entry.itemID, rank = entry.rank or 0,
							qty = entry.qty, unit = entry.unit or 0, sold = entry.sold,
						}
						live[#live + 1] = copy
						local itemName = job.items[entry.itemID]
						if itemName then
							local bucket = liveByName[itemName]
							if not bucket then
								bucket = {}
								liveByName[itemName] = bucket
							end
							bucket[#bucket + 1] = copy
						end
					end
				end
				if #live > 0 and numSales > 0 then
					local snapAt = snap.at or 0
					local minCutoff = snapAt - 300
					local startSale = numSales + 1
					for i = numSales, 1, -1 do
						if job.sales[i].t < minCutoff then break end
						startSale = i
					end
					for i = startSale, numSales do
						local sale = job.sales[i]
						if sale.character == character then
							local entries = sale.name and liveByName[sale.name]
							if entries then
								local rem = sale.qty
								for _, entry in ipairs(entries) do
									if rem <= 0 then break end
									local cutoff = entry.sold and minCutoff or (snapAt + 300)
									local priceMatch = entry.sold or math.abs(entry.unit - sale.unit) <= PRICE_SLACK
									if entry.qty > 0 and sale.t >= cutoff and priceMatch then
										local take = math.min(entry.qty, rem)
										entry.qty = entry.qty - take
										rem = rem - take
									end
								end
							end
						end
					end
				end
				for _, entry in ipairs(live) do
					if entry.qty > 0 then
						reclaimAssign(character, entry.itemID, entry.rank, entry.qty, snap.at)
					end
				end
			end
			job.phase, job.cursor = "finalize", 1
			job.outState = ocNewEmptyState()
			if useBudget and ocOverBudget(deadline, units) then return false end

		else -- "finalize"
			local state = job.outState or ocNewEmptyState()
			job.outState = state
			local crafts, n = job.crafts, #job.crafts
			while job.cursor <= n do
				local craft = crafts[job.cursor]
				local left = craft.left or 0
				local written = craft.written or 0
				if (craft.qty or 0) > 0 and (left > 0 or written > 0) then
					local rank = craft.rank or 0
					local unitCost = craft.noCost and 0 or (math.max(craft.cost or 0, 0) / craft.qty)
					local list = state.batches[craft.itemID]
					if not list then
						list = { first = 1 }
						state.batches[craft.itemID] = list
					end
					list[#list + 1] = {
						t = craft.t or 0, character = craft.character, itemID = craft.itemID, rank = rank,
						qty = craft.qty, left = left, written = written, writtenAt = craft.writtenAt,
						unitCost = unitCost, noCost = craft.noCost or nil,
					}
					if written > 0 then
						state.writtenItems[craft.itemID] = (state.writtenItems[craft.itemID] or 0) + 1
					end
					if left > 0 and not craft.noCost then
						ocAdjustTotals(state, craft.itemID, rank, unitCost * left, left)
					end
				end
				job.cursor = job.cursor + 1
				units = units + 1
				if useBudget and units % 256 == 0 and ocOverBudget(deadline, units) then return false end
			end
			ocCopyRecentPosts(state, job.posts, time())
			OC.state = state
			OC.dirty = false
			OC.wantRebuild = false
			OC.job = nil
			for _, fn in ipairs(job.deferredOps) do fn(state) end
			return true
		end
	end
end

local function ensureOwnedCostState()
	if not OC.dirty and OC.state then return OC.state end
	local records = demo or saved
	if not (records and records.days and next(records.days) ~= nil) then
		return buildOwnedCostState(nil, nil)
	end
	local job = newOwnedCostJob(records)
	stepOwnedCostJob(job, false)
	return OC.state
end

scheduleOwnedCostRebuild = function(delay)
	if not (C_Timer and C_Timer.After) then return end
	local records = demo or saved
	if not (records and records.days and next(records.days) ~= nil) then return end
	if not demo and ns.db and ns.db.tipOwnedCraftCost == false then return end
	if InCombatLockdown and InCombatLockdown() then
		OC.wantRebuild = true
		return
	end
	-- Never interrupt an in-progress time-sliced build.
	if OC.job then return end
	delay = delay or 0.5
	if OC.scheduledDelay ~= nil and OC.scheduledDelay <= delay then return end
	OC.scheduledDelay = delay
	OC.timerGen = OC.timerGen + 1
	local gen = OC.timerGen
	C_Timer.After(delay, function()
		if gen ~= OC.timerGen then return end
		OC.scheduledDelay = nil
		if not OC.dirty then return end
		if InCombatLockdown and InCombatLockdown() then
			OC.wantRebuild = true
			return
		end
		local active = demo or saved
		if not (active and active.days and next(active.days) ~= nil) then
			buildOwnedCostState(nil, nil)
			return
		end
		local job = newOwnedCostJob(active)
		OC.job = job
		local function step()
			if gen ~= OC.timerGen or not OC.dirty or OC.job ~= job then return end
			if InCombatLockdown and InCombatLockdown() then
				OC.job = nil
				OC.wantRebuild = true
				return
			end
			if not stepOwnedCostJob(job, true) then
				C_Timer.After(0, step)
			end
		end
		step()
	end)
end

-- Average materials cost per item across still-owned crafted batches of
-- `itemID` (and optional rank or itemLink), plus how many costed units remain.
-- Nil when none are left on record. Pass `deferBuild = true` from tooltip
-- callbacks so heavy Ledger analysis never runs synchronously inside combat or
-- secure tooltip handlers.
function Ledger.OwnedUnitCost(itemID, linkOrRank, deferBuild)
	if type(itemID) ~= "number" or itemID <= 0 then return nil end
	local records = demo or saved
	if not (records and records.items and records.items[itemID]) then return nil end
	local rank = type(linkOrRank) == "number" and linkOrRank
		or (type(linkOrRank) == "string" and rankOf(linkOrRank, 0) or 0)
	local state
	if not OC.dirty and OC.state then
		state = OC.state
	elseif InCombatLockdown and InCombatLockdown() then
		OC.wantRebuild = true
		state = OC.state
	elseif deferBuild and C_Timer and C_Timer.After then
		if not OC.job and OC.scheduledDelay == nil then
			scheduleOwnedCostRebuild(0)
		end
		state = OC.state
	else
		state = ensureOwnedCostState()
	end
	if not state then return nil end
	local entry = state.byKey[format("%d:%d", itemID, rank)]
	if not entry and rank == 0 then entry = state.byItem[itemID] end
	if not (entry and entry.qty > 0) then return nil end
	return entry.cost / entry.qty, entry.qty
end

-- Compares what's on record as left (and written off) of the current character's
-- crafts with what it actually has in bags, bank, and on the auction house.
-- Returns missingList, missingTotal, restoreList, restoreTotal.
function Ledger.Missing()
	if demo or not saved then return {}, 0, {}, 0 end
	local crafts, _, bought = Ledger.Analyze(saved)
	local mine = me()
	local items, left, posted, written, reclaimed = {}, {}, {}, {}, {}
	for _, craft in ipairs(crafts) do
		if craft.character == mine and craft.itemID
			and (craft.left > 0 or craft.written > 0 or (craft.reclaimedPosted or 0) > 0) then
			items[craft.itemID] = true
			left[craft.itemID] = (left[craft.itemID] or 0) + craft.left
			posted[craft.itemID] = (posted[craft.itemID] or 0) + (craft.posted or 0)
			written[craft.itemID] = (written[craft.itemID] or 0) + craft.written
			reclaimed[craft.itemID] = (reclaimed[craft.itemID] or 0) + (craft.reclaimedPosted or 0)
		end
	end
	local boughtLeft = {}
	for _, entry in ipairs(bought) do
		if entry.character == mine and entry.itemID and entry.left > 0 then
			boughtLeft[entry.itemID] = (boughtLeft[entry.itemID] or 0) + entry.left
		end
	end
	local list, total = {}, 0
	local restore, restoreTotal = {}, 0
	for itemID in pairs(items) do
		local qty = left[itemID] or 0
		local have = ns.Model.Owned(itemID) + (posted[itemID] or 0)
		if qty > have then
			list[#list + 1] = { itemID = itemID, qty = qty - have }
			total = total + qty - have
		end
		local w, rec = written[itemID] or 0, reclaimed[itemID] or 0
		if w > 0 or rec > 0 then
			local craftHave = math.max(have - (boughtLeft[itemID] or 0), 0)
			local restoreQty = math.min(math.max(craftHave - qty, 0), w) + rec
			if restoreQty > 0 then
				restore[#restore + 1] = { itemID = itemID, qty = restoreQty }
				restoreTotal = restoreTotal + restoreQty
			end
		end
	end
	return list, total, restore, restoreTotal
end

-- Trims up to `entry.qty` from a character's newest write-offs of each item in
-- `list` ({ { itemID, qty, rank, character } ... }), so items still on hand stop
-- counting as written off.
function Ledger.RestoreWritten(list, defaultCharacter)
	if demo or not saved or not list then return end
	local fallback = defaultCharacter or me()
	local days = {}
	for dayKey in pairs(saved.days) do days[#days + 1] = dayKey end
	table.sort(days, function(a, b) return a > b end)
	local changed = false
	for _, entry in ipairs(list) do
		local rem = entry.qty or 0
		local charName = entry.character or fallback
		local charIdx = charName and nameIndex[charName] and tostring(nameIndex[charName]) or nil
		local id = entry.itemID and tostring(entry.itemID) or nil
		local rank = entry.rank
		if rem > 0 and charIdx and id then
			for _, dayKey in ipairs(days) do
				if rem <= 0 then break end
				local day = saved.days[dayKey]
				if day and day.gone then
					local lines = {}
					for line in day.gone:gmatch("[^\n]+") do lines[#lines + 1] = line end
					local touched = false
					for i = #lines, 1, -1 do
						if rem <= 0 then break end
						local fields = split(lines[i])
						local lineRank = tonumber(fields[7]) or 0
						local sameRank = not rank or rank == 0 or lineRank == 0 or lineRank == rank
						if fields[2] == charIdx and fields[3] == id and fields[5] == "written" and sameRank then
							local lineQty = tonumber(fields[4]) or 0
							local take = math.min(lineQty, rem)
							if take > 0 then
								rem = rem - take
								touched = true
								if take < lineQty then
									fields[4] = tostring(lineQty - take)
									lines[i] = table.concat(fields, SEP)
								else
									table.remove(lines, i)
								end
							end
						end
					end
					if touched then
						changed = true
						day.gone = #lines > 0 and (table.concat(lines, "\n") .. "\n") or nil
					end
				end
			end
		end
	end
	if changed then
		invalidateCaches(false)
		onChange()
	end
end

-- Writes off what's left of your crafts: `list` is { { itemID, qty, rank, character } ... }
-- (see Ledger.Missing). They stop waiting to sell, with no profit or loss counted.
function Ledger.WriteOff(list, defaultCharacter)
	if demo or not saved then return end
	local t = time()
	local fallback = defaultCharacter or me()
	local writtenOps
	for _, entry in ipairs(list) do
		if entry.qty > 0 and saved.items[entry.itemID] then
			local who = entry.character or fallback
			local r = entry.rank or 0
			appendRaw("gone", t, indexOf(who), entry.itemID, entry.qty, "written", 0, r)
			writtenOps = writtenOps or {}
			writtenOps[#writtenOps + 1] = { itemID = entry.itemID, qty = entry.qty, rank = r, character = who }
		end
	end
	if writtenOps then
		costCache = nil
		OC.mutate(dayOf(t), function(state)
			for _, op in ipairs(writtenOps) do
				OC.consume(state, op.itemID, t + CRAFT_SLACK, op.rank, op.qty, op.character, true, true, false)
			end
		end)
	end
	onChange()
end

-- Takes an item's write-offs back (scoped to `rank` and `character` when given):
-- what was written off of it is left again.
function Ledger.TakeBack(itemID, rank, character)
	if demo or not saved then return end
	local id = tostring(itemID)
	local charIdx = character and nameIndex[character] and tostring(nameIndex[character]) or nil
	for _, day in pairs(saved.days) do
		if day.gone then
			local kept = {}
			for line in day.gone:gmatch("[^\n]+") do
				local fields = split(line)
				local lineRank = tonumber(fields[7]) or 0
				local sameRank = not rank or rank == 0 or lineRank == 0 or lineRank == rank
				local sameChar = not character or (charIdx and fields[2] == charIdx)
				if not (fields[3] == id and fields[5] == "written" and sameRank and sameChar) then kept[#kept + 1] = line .. "\n" end
			end
			day.gone = #kept > 0 and table.concat(kept) or nil
		end
	end
	invalidateCaches(false)
	onChange()
end

-- Pending posts captured at Post*/ConfirmPost* and committed once the server
-- confirms AUCTION_HOUSE_AUCTION_CREATED, plus real cancel tracking and
-- debounced owned-auction refresh.
local pendingPosts = {}
local pendingCancels = {} -- auctionID -> GetTime(), set only by CancelAuction
local ownedReadThisVisit = false
local ownedRefreshQueued = false

local function requestOwnedSoon(delay)
	if ownedRefreshQueued then return end
	ownedRefreshQueued = true
	C_Timer.After(delay or 1.0, function()
		ownedRefreshQueued = false
		if not (ns.AuctionSearch and ns.AuctionSearch.IsOpen and ns.AuctionSearch.IsOpen()) then return end
		if ns.PriceScan and ns.PriceScan.State and ns.PriceScan.State() then
			requestOwnedSoon(2.0)
			return
		end
		if ns.AuctionSearch.Owned and ns.AuctionSearch.Waiting
			and ns.AuctionSearch.Waiting("ledger") == 0 then
			ns.AuctionSearch.Owned("ledger", nop)
		end
	end)
end

function Ledger.RememberSaleItem(name, itemID)
	if not (saved and type(name) == "string" and name ~= "" and type(itemID) == "number" and itemID > 0) then return end
	saved.saleItems = saved.saleItems or {}
	if not saved.saleItems[name] then saved.saleItems[name] = itemID end
end

local function rememberSaleItem(itemID, link, fallbackName)
	if not (saved and itemID and itemID > 0) then return end
	local name = nameIn(link) or fallbackName or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID))
	if name and name ~= "" then Ledger.RememberSaleItem(name, itemID) end
end

-- Resolves an auction post from an ItemLocation (handling missing hyperlinks
-- on commodities and bag-slot fallback). Returns a skip placeholder for
-- non-crafted items so `pendingPosts` stays aligned with server post events.
local function buildPost(location, qty, unit, duration, isItem)
	if not (saved and location and unit and (qty or 0) > 0) then return end
	local ok, link = pcall(C_Item.GetItemLink, location)
	if not ok then link = nil end
	local itemID = link and C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(link) or nil
	if (not link or not itemID) and location.GetBagAndSlot and C_Container and C_Container.GetContainerItemInfo then
		local okSlot, bag, slot = pcall(location.GetBagAndSlot, location)
		local info = okSlot and bag and C_Container.GetContainerItemInfo(bag, slot)
		if info then
			link = link or info.hyperlink
			itemID = itemID or info.itemID
		end
	end
	if not itemID and C_Item.GetItemID then
		local okID, id = pcall(C_Item.GetItemID, location)
		if okID and id and id > 0 then itemID = id end
	end
	rememberSaleItem(itemID, link)
	local remaining = isItem and qty or 1
	local perEvent = isItem and 1 or qty
	if not (itemID and saved.items[itemID]) then
		return {
			skip = true,
			itemID = itemID,
			qty = qty,
			unit = whole(unit),
			remaining = remaining,
			perEvent = perEvent,
			at = GetTime(),
		}
	end
	return {
		itemID = itemID,
		rank = rankOf(link or itemID),
		qty = qty,
		unit = whole(unit),
		name = nameIn(link) or saved.items[itemID],
		hours = POST_HOURS[duration] or MAX_POST_HOURS,
		remaining = remaining,
		perEvent = perEvent,
		at = GetTime(),
	}
end

-- Your auctions as the game last listed them, the ones not sold yet: auctionID ->
-- { itemID, qty, unit }, of your own crafts. Also updates `saved.live` for the
-- current character and backfills unseen auctions into `posts` once for future
-- mailbox sale rank matching.
local ownAuctions = {}

local function readOwnAuctions()
	ownedReadThisVisit = true
	local now = time()
	saved.live = saved.live or {}
	saved.seenAuctions = saved.seenAuctions or {}
	for id, exp in pairs(saved.seenAuctions) do
		if type(exp) ~= "number" or exp < now then saved.seenAuctions[id] = nil end
	end

	local meKey = me()
	-- Preserve known gross unit prices before rebuilding, since Sold commodity
	-- entries report total incoming payout rather than per-unit price.
	local prevUnitByID, prevUnitByItem = {}, {}
	for id, entry in pairs(ownAuctions) do
		if (entry.unit or 0) > 0 then
			prevUnitByID[id] = entry.unit
			prevUnitByItem[entry.itemID] = entry.unit
		end
	end
	local oldSnap = saved.live[meKey]
	for _, entry in ipairs(oldSnap and oldSnap.list or {}) do
		if (entry.unit or 0) > 0 then
			if entry.id and not prevUnitByID[entry.id] then prevUnitByID[entry.id] = entry.unit end
			if entry.itemID and not prevUnitByItem[entry.itemID] then prevUnitByItem[entry.itemID] = entry.unit end
		end
	end
	wipe(ownAuctions)

	local liveList = {}
	for index = 1, C_AuctionHouse.GetNumOwnedAuctions() do
		local info = C_AuctionHouse.GetOwnedAuctionInfo(index)
		local itemID = info and info.itemKey and info.itemKey.itemID
		local sold = info and Enum.AuctionStatus and info.status == Enum.AuctionStatus.Sold
		if itemID then rememberSaleItem(itemID, info.itemLink) end
		if itemID and saved.items[itemID] and (info.quantity or 0) > 0 then
			local qty = info.quantity or 1
			local rawAmount = whole(info.buyoutAmount or info.bidAmount or 0)
			local unit
			if sold then
				unit = (info.auctionID and prevUnitByID[info.auctionID]) or prevUnitByItem[itemID]
					or (qty > 1 and whole(rawAmount / qty) or rawAmount)
			else
				unit = rawAmount
			end
			local rank = rankOf(info.itemLink or itemID)
			local secs = info.timeLeftSeconds or (sold and 3600 or MAX_POST_HOURS * 3600)
			local expiresAt = now + secs + (sold and 3600 or 0)
			if info.auctionID and not sold then
				ownAuctions[info.auctionID] = { itemID = itemID, qty = qty, unit = unit }
			end
			liveList[#liveList + 1] = {
				id = info.auctionID,
				itemID = itemID,
				rank = rank,
				qty = qty,
				unit = unit,
				expiresAt = expiresAt,
				sold = sold or nil,
			}
			if info.auctionID and not saved.seenAuctions[info.auctionID] then
				saved.seenAuctions[info.auctionID] = expiresAt
				local hours = math.max(math.ceil(secs / 3600), 1)
				local postT = math.max(now - 60, 0)
				local postName = nameIn(info.itemLink) or saved.items[itemID]
				appendRaw("posts", postT, indexOf(meKey), itemID, rank, qty, unit, postName, hours)
				OC.mutate(dayOf(postT), function(state)
					OC.trackPost(state, {
						t = postT, character = meKey, itemID = itemID, rank = rank,
						qty = qty, left = qty, pulled = 0, unit = unit, name = postName, hours = hours,
					})
				end)
			end
		end
	end
	saved.live[meKey] = { at = now, list = liveList }
	analyzedCache = nil
	if #liveList > 0 then
		OC.mutate(dayOf(now), function(state)
			if next(state.writtenItems) == nil then return end
			local byItemRank
			for _, entry in ipairs(liveList) do
				if not entry.sold and state.writtenItems[entry.itemID] and (entry.qty or 0) > 0 then
					byItemRank = byItemRank or {}
					local k = format("%d:%d", entry.itemID, entry.rank or 0)
					local acc = byItemRank[k]
					if not acc then
						acc = { itemID = entry.itemID, rank = entry.rank or 0, qty = 0 }
						byItemRank[k] = acc
					end
					acc.qty = acc.qty + entry.qty
				end
			end
			if byItemRank then
				for _, acc in pairs(byItemRank) do
					OC.reclaimPosted(state, meKey, acc.itemID, acc.rank, acc.qty, now)
				end
			end
		end)
	end
	onChange()
end

-- Commits a captured post once the auction house confirms creation, and schedules
-- a synced refresh so unhooked addon posts (e.g. Auctionator) also appear.
local function onAuctionCreated(auctionID)
	if not saved then return end
	local nowTick = GetTime()
	while #pendingPosts > 0 and ((nowTick - pendingPosts[1].at) > 10 or pendingPosts[1].awaitingConfirm) do
		table.remove(pendingPosts, 1)
	end
	local p = pendingPosts[1]
	if p then
		p.at = nowTick
		p.remaining = (p.remaining or 1) - 1
		if p.remaining <= 0 then table.remove(pendingPosts, 1) end
		if not p.skip then
			local qty = p.perEvent or p.qty
			local now = time()
			local meKey = me()
			appendRaw("posts", now, indexOf(meKey), p.itemID, p.rank, qty, p.unit, p.name, p.hours)
			local expiresAt = now + p.hours * 3600
			if auctionID then
				saved.seenAuctions = saved.seenAuctions or {}
				saved.seenAuctions[auctionID] = expiresAt
				ownAuctions[auctionID] = { itemID = p.itemID, qty = qty, unit = p.unit }
			end
			if saved.live and saved.live[meKey] then
				saved.live[meKey].at = now
				saved.live[meKey].list = saved.live[meKey].list or {}
				saved.live[meKey].list[#saved.live[meKey].list + 1] = {
					id = auctionID,
					itemID = p.itemID,
					rank = p.rank,
					qty = qty,
					unit = p.unit,
					expiresAt = expiresAt,
				}
			end
			local pItemID, pRank, pUnit, pName, pHours = p.itemID, p.rank, p.unit, p.name, p.hours
			OC.mutate(dayOf(now), function(state)
				OC.trackPost(state, {
					t = now, character = meKey, itemID = pItemID, rank = pRank,
					qty = qty, left = qty, pulled = 0, unit = pUnit, name = pName, hours = pHours,
				})
				if state.writtenItems[pItemID] then
					OC.reclaimPosted(state, meKey, pItemID, pRank, qty, now)
				end
			end)
			onChange()
		end
	end
	ownedReadThisVisit = false
	requestOwnedSoon()
end

-- AUCTION_CANCELED fires both when you cancel an auction and when another player
-- buys (part or all of) your auction. Only treat it as a cancellation when
-- C_AuctionHouse.CancelAuction was actually called for this auctionID; otherwise
-- refresh owned auctions so partial/full sales stay accurately tracked.
local function recordCancel(auctionID)
	local cancelledAt = auctionID and pendingCancels[auctionID]
	if auctionID then pendingCancels[auctionID] = nil end
	local isRealCancel = cancelledAt ~= nil and (GetTime() - cancelledAt) <= 15
	if not isRealCancel then
		requestOwnedSoon(0.5)
		return
	end
	local auction = auctionID and ownAuctions[auctionID]
	if saved then
		local snap = saved.live and saved.live[me()]
		if snap and snap.list and auctionID then
			for i = #snap.list, 1, -1 do
				if snap.list[i].id == auctionID then
					table.remove(snap.list, i)
					break
				end
			end
		end
	end
	if not (saved and auction) then return end
	ownAuctions[auctionID] = nil
	local now = time()
	local meKey = me()
	local unitWhole = whole(auction.unit)
	appendRaw("pulled", now, indexOf(meKey), auction.itemID, auction.qty, unitWhole)
	OC.mutate(dayOf(now), function(state)
		OC.pullPost(state, auction.itemID, now, meKey, auction.qty, unitWhole)
	end)
	onChange()
end

-- Something you bought. `spent` is the gold it took; nil leaves it out.
local function recordBought(itemID, link, qty, spent, source)
	if not (saved and itemID and spent and spent > 0 and (qty or 0) > 0) then return end
	appendRaw("bought", time(), indexOf(me()), itemID, rankOf(link or itemID), qty, whole(spent),
		whole(ns.Prices.Buy(itemID)), source, nameIn(link) or C_Item.GetItemNameByID(itemID) or "?")
	onChange()
end

-- The commodity purchase under way: { itemID, qty, total }. The game names the
-- price in between starting it and confirming it.
local commodity
-- Single items you bid on: auctionID -> { link, itemID, amount }, until they're won.
local bids = {}

local function watchPurchases(events)
	if not C_AuctionHouse then return end
	hooksecurefunc(C_AuctionHouse, "StartCommoditiesPurchase", function(itemID, qty)
		commodity = { itemID = itemID, qty = qty }
	end)
	hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, qty)
		if commodity and commodity.itemID == itemID then commodity.qty = qty end
	end)
	hooksecurefunc(C_AuctionHouse, "PlaceBid", function(auctionID, amount)
		local ok, info = pcall(C_AuctionHouse.GetAuctionInfoByID, auctionID)
		local link = ok and info and info.itemLink
		local itemID = link and C_Item.GetItemInfoInstant(link) or (ok and info and info.itemKey and info.itemKey.itemID)
		if itemID then bids[auctionID] = { link = link, itemID = itemID, amount = amount } end
	end)
	events:RegisterEvent("COMMODITY_PRICE_UPDATED")
	events:RegisterEvent("COMMODITY_PURCHASE_SUCCEEDED")
	events:RegisterEvent("COMMODITY_PURCHASE_FAILED")
	events:RegisterEvent("AUCTION_HOUSE_PURCHASE_COMPLETED")

	hooksecurefunc("BuyMerchantItem", function(index, qty)
		local info = C_MerchantFrame.GetItemInfo(index)
		local link = GetMerchantItemLink(index)
		if not (info and link) or info.hasExtendedCost or info.price <= 0 then return end
		-- Only materials: what a vendor sells otherwise has nothing to do with crafting.
		local itemID, _, _, _, _, classID = C_Item.GetItemInfoInstant(link)
		if classID ~= Enum.ItemClass.Tradegoods then return end
		local stack = math.max(info.stackCount, 1)
		qty = qty or stack
		recordBought(itemID, link, qty, info.price / stack * qty, "vendor")
	end)
end

local function onPurchaseEvent(event, ...)
	if event == "COMMODITY_PRICE_UPDATED" then
		local _, total = ...
		if commodity then commodity.total = total end
	elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
		if commodity then recordBought(commodity.itemID, nil, commodity.qty, commodity.total, "auction") end
		commodity = nil
	elseif event == "COMMODITY_PURCHASE_FAILED" then
		commodity = nil
	else
		local auctionID = ...
		local bid = bids[auctionID]
		if bid then recordBought(bid.itemID, bid.link, 1, bid.amount, "auction") end
		bids[auctionID] = nil
	end
end

local function queuePost(p)
	if not p then return end
	local nowTick = GetTime()
	while #pendingPosts > 0 and (nowTick - pendingPosts[1].at) > 10 do
		table.remove(pendingPosts, 1)
	end
	pendingPosts[#pendingPosts + 1] = p
end

local function confirmPendingPost(p)
	local last = pendingPosts[#pendingPosts]
	if p then
		p.awaitingConfirm = nil
		if last and last.itemID == p.itemID and last.qty == p.qty and last.unit == p.unit then
			pendingPosts[#pendingPosts] = p
		else
			queuePost(p)
		end
	elseif last then
		last.awaitingConfirm = nil
		last.at = GetTime()
	end
end

local function watchPosts()
	if not C_AuctionHouse then return end
	if C_AuctionHouse.PostItem then
		hooksecurefunc(C_AuctionHouse, "PostItem", function(location, duration, qty, bid, buyout)
			queuePost(buildPost(location, qty, buyout or bid, duration, true))
		end)
	end
	if C_AuctionHouse.PostCommodity then
		hooksecurefunc(C_AuctionHouse, "PostCommodity", function(location, duration, qty, unit)
			queuePost(buildPost(location, qty, unit, duration, false))
		end)
	end
	if C_AuctionHouse.ConfirmPostItem then
		hooksecurefunc(C_AuctionHouse, "ConfirmPostItem", function(location, duration, qty, bid, buyout)
			confirmPendingPost(buildPost(location, qty, buyout or bid, duration, true))
		end)
	end
	if C_AuctionHouse.ConfirmPostCommodity then
		hooksecurefunc(C_AuctionHouse, "ConfirmPostCommodity", function(location, duration, qty, unit)
			confirmPendingPost(buildPost(location, qty, unit, duration, false))
		end)
	end
	if C_AuctionHouse.CancelAuction then
		hooksecurefunc(C_AuctionHouse, "CancelAuction", function(auctionID)
			if auctionID then pendingCancels[auctionID] = GetTime() end
		end)
	end
end

---------------------------------------------------------------------------
-- Keeping it small
---------------------------------------------------------------------------

-- Days past KEEP_DAYS become their month's totals; `now` is today's time. Profit is
-- what each craft had made by then: its sales go with it, so it's worked out first.
function Ledger.RollUp(db, now)
	local oldest = dayOf(now) - KEEP_DAYS
	local due = false
	for day in pairs(db.days) do
		if day < oldest then
			due = true
			break
		end
	end
	if not due then return end

	local function totalsOf(t)
		local month = date("%Y-%m", t)
		local totals = db.months[month]
		if not totals then
			totals = { crafts = 0, items = 0, cost = 0, profit = 0, spent = 0, sales = 0, soldItems = 0, soldMoney = 0 }
			db.months[month] = totals
		end
		return totals
	end
	local crafts, _, bought, _, sales = Ledger.Analyze(db)
	for _, craft in ipairs(crafts) do
		if dayOf(craft.t) < oldest then
			local totals = totalsOf(craft.t)
			totals.crafts = totals.crafts + 1
			totals.items = totals.items + craft.qty
			totals.cost = totals.cost + craft.cost
			totals.profit = totals.profit + whole(craft.earned)
		end
	end
	for _, entry in ipairs(bought) do
		if dayOf(entry.t) < oldest then
			local totals = totalsOf(entry.t)
			totals.spent = totals.spent + entry.spent
		end
	end
	for _, sale in ipairs(sales) do
		if dayOf(sale.t) < oldest then
			local totals = totalsOf(sale.t)
			totals.sales = (totals.sales or 0) + 1
			totals.soldItems = (totals.soldItems or 0) + (sale.qty or 0)
			totals.soldMoney = (totals.soldMoney or 0) + (sale.money or 0)
		end
	end
	for day in pairs(db.days) do
		if day < oldest then db.days[day] = nil end
	end
	for auctionID, expiresAt in pairs(db.seenAuctions or {}) do
		if type(expiresAt) ~= "number" or expiresAt < now then db.seenAuctions[auctionID] = nil end
	end
	for character, snap in pairs(db.live or {}) do
		if type(snap) == "table" and type(snap.list) == "table" then
			local kept = {}
			for _, entry in ipairs(snap.list) do
				if (entry.qty or 0) > 0 and (not entry.expiresAt or now < entry.expiresAt) then
					kept[#kept + 1] = entry
				end
			end
			if #kept > 0 then snap.list = kept else db.live[character] = nil end
		else
			db.live[character] = nil
		end
	end
	if db == saved then invalidateCaches() end
end

-- The months past KEEP_DAYS, newest first: { month ("2026-08"), crafts, items, cost,
-- profit, spent }.
function Ledger.Months()
	local records = demo or saved
	local list = {}
	for month, totals in pairs(records and records.months or {}) do
		list[#list + 1] = { month = month, crafts = totals.crafts, items = totals.items, cost = totals.cost,
			profit = totals.profit, spent = totals.spent, sales = totals.sales or 0,
			soldItems = totals.soldItems or 0, soldMoney = totals.soldMoney or 0 }
	end
	table.sort(list, function(a, b) return a.month > b.month end)
	return list
end

-- Forgets every record, for all your characters. Sales from before stay out: seeded
-- stays set, so what the mailbox told us doesn't come back.
function Ledger.Clear()
	stopSaleResolver(false)
	wipe(attemptedSaleNames)
	saved.names, saved.items, saved.procItems, saved.saleItems, saved.days, saved.months, saved.live, saved.seenAuctions = {}, {}, {}, {}, {}, {}, {}, {}
	wipe(nameIndex)
	wipe(craftedNames)
	wipe(craftedNameToItems)
	wipe(ownAuctions)
	invalidateCaches(true)
	onChange()
end

-- An item's name, from the game or from when you crafted or processed it.
function Ledger.ItemName(itemID)
	local records = demo or saved
	return (records and (records.items[itemID] or (records.procItems and records.procItems[itemID])))
		or C_Item.GetItemNameByID(itemID) or "?"
end

-- Everything for the Ledger window, unpacked (see Ledger.Analyze). Reuses the
-- last analyzed snapshot while no records have changed and expiry is fresh.
function Ledger.Load()
	local records = demo or saved
	if not records then return {}, { qty = 0, money = 0 }, {}, {}, {}, {} end
	local now = time()
	local ahCut = (ns.db and ns.db.ahCut) and true or false
	if analyzedCache and analyzedCache.records == records and analyzedCache.ahCut == ahCut
		and math.abs(now - analyzedCache.at) < ANALYZED_CACHE_TTL then
		return analyzedCache.crafts, analyzedCache.other, analyzedCache.bought,
			analyzedCache.posts, analyzedCache.sales, analyzedCache.processes
	end
	local crafts, other, bought, posts, sales, processes = Ledger.Analyze(records)
	buildOwnedCostState(crafts, posts)
	analyzedCache = {
		records = records, ahCut = ahCut, at = now,
		crafts = crafts, other = other, bought = bought,
		posts = posts, sales = sales, processes = processes,
	}
	return crafts, other, bought, posts, sales, processes
end

-- Turns the made-up records on or off, and says which. Nothing of it is saved.
function Ledger.ToggleDemo()
	if demo then
		demo = nil
		rebuildCraftedNames(saved)
		invalidateCaches(true)
		return false
	end
	local names = { "Demo-Realm", "Demoalt-Realm", "Tailoring", "Alchemy" }
	local items = {
		{ 2996, "Bolt of Linen Cloth", 3, 500000, 2500000, 60 }, -- itemID, name, profession, worth, cost, how often it sells
		{ 2997, "Bolt of Woolen Cloth", 3, 1200000, 900000, 95 },
		{ 118, "Minor Healing Potion", 4, 300000, 1200000, 30 },
	}
	demo = { names = names, items = {}, saleItems = { ["Copper Ore"] = 2770 }, days = {}, months = {} }
	local now = time()
	local function add(t, list, ...)
		local day = demo.days[dayOf(t)] or {}
		demo.days[dayOf(t)] = day
		day[list] = (day[list] or "") .. table.concat({ t, ... }, SEP) .. "\n"
	end
	for back = 1, 40 do
		local t = now - back * DAY
		for index, item in ipairs(items) do
			demo.items[item[1]] = item[2]
			local qty = 10
			add(t, "crafts", index % 2 + 1, item[3], 0, item[1], 0, qty, "craft", item[4], item[5],
				item[4] * qty - item[5], item[4] * qty - item[5])
			-- Sells later, peaked around evening prime hours with some afternoon sales.
			if back > 2 and (back * 10 + index * 7) % 100 < item[6] then
				local dayDt = date("*t", t + 2 * DAY)
				dayDt.hour, dayDt.min, dayDt.sec = 20 + ((back + index) % 3), (back * 7) % 60, 0
				local sold = time(dayDt)
				local price = math.floor(item[4] * (0.75 + (back % 5) * 0.08))
				add(sold, "sales", 1, item[2], qty, price * qty, math.floor(price / 0.95))
			end
		end
		if back % 3 == 0 then add(t, "crafts", 1, 3, 0, 2996, 0, 1, "patron", 0, 800000, 5000000, 4200000) end
		if back % 7 == 0 then add(t, "crafts", 2, 4, 0, 118, 0, 1, "personal", 0, 300000, 1000000, 1000000) end
		if back % 4 == 0 then
			local oreDt = date("*t", t + DAY)
			oreDt.hour, oreDt.min, oreDt.sec = 14 + (back % 4), 15, 0
			add(time(oreDt), "sales", 2, "Copper Ore", 20, 38000, 2000)
		end
		add(t, "bought", 1, 2589, 0, 20, 400000 + back * 3000, 21000, "auction", "Linen Cloth")
		if back % 4 == 0 then add(t, "bought", 2, 2320, 0, 5, 50000, 12000, "vendor", "Coarse Thread") end
		-- Some potions get drunk, and now and then a few bolts go to a vendor.
		if back % 5 == 0 then add(t + DAY / 2, "gone", 1, 118, 3, "used", 0, 0) end
		if back % 9 == 0 then add(t + DAY / 2, "gone", 1, 2996, 2, "vendor", 2 * 40000, 0) end
	end
	rebuildCraftedNames(demo)
	invalidateCaches(true)
	return true
end

function Ledger.Init()
	CraftonomicsDB.ledger = CraftonomicsDB.ledger or { names = {}, items = {}, days = {}, months = {} }
	saved = CraftonomicsDB.ledger
	saved.saleItems = saved.saleItems or {}
	saved.procItems = saved.procItems or {}
	saved.live = saved.live or {}
	saved.seenAuctions = saved.seenAuctions or {}
	wipe(nameIndex)
	for index, name in ipairs(saved.names) do nameIndex[name] = index end
	rebuildCraftedNames(saved)
	analyzedCache = nil
	costCache = nil
	cancelOwnedCostTimer()
	OC.state = nil
	OC.dirty = true
	OC.wantRebuild = false
	watchPosts()
	eventFrame = CreateFrame("Frame")
	watchPurchases(eventFrame)
	eventFrame:RegisterEvent("PLAYER_LOGIN")
	eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	-- Guarded: not every version of the game has these.
	pcall(eventFrame.RegisterEvent, eventFrame, "OWNED_AUCTIONS_UPDATED")
	pcall(eventFrame.RegisterEvent, eventFrame, "AUCTION_CANCELED")
	pcall(eventFrame.RegisterEvent, eventFrame, "AUCTION_HOUSE_AUCTION_CREATED")
	pcall(eventFrame.RegisterEvent, eventFrame, "AUCTION_HOUSE_POST_WARNING")
	pcall(eventFrame.RegisterEvent, eventFrame, "AUCTION_HOUSE_POST_ERROR")
	pcall(eventFrame.RegisterEvent, eventFrame, "AUCTION_HOUSE_SHOW")
	pcall(eventFrame.RegisterEvent, eventFrame, "AUCTION_HOUSE_CLOSED")
	eventFrame:SetScript("OnEvent", function(_, event, ...)
		if event == "GET_ITEM_INFO_RECEIVED" then
			onSaleItemInfo(...)
			return
		elseif event == "OWNED_AUCTIONS_UPDATED" then
			pcall(readOwnAuctions)
			return
		elseif event == "AUCTION_CANCELED" then
			recordCancel((...))
			return
		elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
			onAuctionCreated((...))
			return
		elseif event == "AUCTION_HOUSE_POST_WARNING" then
			if pendingPosts[#pendingPosts] then pendingPosts[#pendingPosts].awaitingConfirm = true end
			return
		elseif event == "AUCTION_HOUSE_POST_ERROR" then
			table.remove(pendingPosts, 1)
			return
		elseif event == "AUCTION_HOUSE_SHOW" then
			ownedReadThisVisit = false
			C_Timer.After(1.5, function()
				if not ownedReadThisVisit then requestOwnedSoon() end
			end)
			return
		elseif event == "PLAYER_REGEN_ENABLED" then
			if OC.wantRebuild and OC.dirty then scheduleOwnedCostRebuild(0.5) end
			return
		elseif event == "AUCTION_HOUSE_CLOSED" then
			wipe(pendingPosts)
			wipe(pendingCancels)
			ownedReadThisVisit = false
			if ns.AuctionSearch and ns.AuctionSearch.Drop then ns.AuctionSearch.Drop("ledger") end
			return
		end
		if event ~= "PLAYER_LOGIN" then
			onPurchaseEvent(event, ...)
			return
		end
		Ledger.RollUp(saved, time())
		-- The sales the mailbox already told us about count from the start.
		if not saved.seeded then
			saved.seeded = true
			for _, sale in ipairs(CraftonomicsDB.sales and CraftonomicsDB.sales.list or {}) do Ledger.RecordSale(sale) end
		end
		scheduleOwnedCostRebuild(2)
	end)
end
