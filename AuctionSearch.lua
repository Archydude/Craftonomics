-- Craftonomics: asking the auction house what an item is listed for, and for
-- your own auctions, for the Sell and My auctions tabs (Sell.lua, Auctions.lua).
-- The auction house answers one question at a time, so the questions wait in a
-- line here. Nothing is posted, bought or cancelled from this file.
local _, ns = ...

local Search = {}
ns.AuctionSearch = Search

-- How long an answer may take before the question is given up, in seconds: for
-- one item, and for a page of the whole auction house's list.
local RESULT_WAIT, BROWSE_WAIT = 6, 20
-- How soon the line is tried again while the auction house is busy, in seconds.
local BUSY_WAIT = 0.15
-- Listings read from one answer: the cheapest ones are all that's needed.
-- Commodities merge by price tier so 200 tiers covers deep queues without slowness.
local MAX_ROWS, MAX_COMMODITY_ROWS = 40, 200
-- Zones hosting Goblin Neutral Auction Houses (Classic / WoW Forever, plus Cata+ map IDs):
-- 1434 Stranglethorn Vale (Booty Bay), 1446 Tanaris (Gadgetzan), 1452 Winterspring (Everlook),
-- 210 The Cape of Stranglethorn.
local NEUTRAL_AH_MAPS = { [1434] = true, [1446] = true, [1452] = true, [210] = true }
local NEUTRAL_AH_SUBZONES = { ["Booty Bay"] = true, ["Gadgetzan"] = true, ["Everlook"] = true }

local open, neutral = false, false
local queue, active = {}, nil
local retryDue = false
-- Live search results cached for this AH visit: key -> { time, commodity, rows }.
local cache = {}
-- Why the last question failed, for /craftonomics testauctions.
Search.lastProblem = nil

local function cacheKey(itemKey, commodity)
	if not (itemKey and itemKey.itemID) then return nil end
	if commodity then return "c:" .. itemKey.itemID end
	return "i:" .. itemKey.itemID .. ":" .. (itemKey.battlePetSpeciesID or 0)
end

local function storeCache(itemKey, commodity, rows)
	local key = cacheKey(itemKey, commodity)
	if not key then return end
	cache[key] = { time = GetTime(), commodity = commodity == true, rows = rows }
end

-- Returns { commodity, rows }, ageSeconds when live results from this AH visit
-- are still within `maxAge` seconds; nil otherwise.
function Search.Cached(itemKey, commodity, maxAge)
	if not open then return nil end
	local key = cacheKey(itemKey, commodity)
	local entry = key and cache[key]
	if not entry then return nil end
	local age = GetTime() - entry.time
	if maxAge and age > maxAge then return nil end
	return { commodity = entry.commodity, rows = entry.rows }, age
end

-- Drops one item's cached live search results (e.g. after posting it).
function Search.Invalidate(itemKey, commodity)
	local key = cacheKey(itemKey, commodity)
	if key then cache[key] = nil end
end

-- Whether no active or queued auction house search is currently pending.
function Search.IsIdle()
	return (not active or active.dropped == true) and queue[1] == nil
end

-- Reputation-safe Neutral AH detection (never uses UnitReaction, as players may be
-- Friendly/Honored/Exalted with Steamwheedle Cartel). Only applies outside Retail.
local function detectNeutralAH()
	if ns.QUALITY_CRAFTING then return false end
	local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	if mapID and NEUTRAL_AH_MAPS[mapID] then return true end
	local getSubZone = _G.GetSubZoneText
	if type(getSubZone) == "function" and NEUTRAL_AH_SUBZONES[getSubZone()] then return true end
	return false
end

local function priceSorts()
	return {
		{ sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false },
		{ sortOrder = Enum.AuctionHouseSortOrder.Bid, reverseSort = false },
	}
end

local function ownedSorts()
	return {
		{ sortOrder = Enum.AuctionHouseSortOrder.Name, reverseSort = false },
		{ sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false },
	}
end

-- Cheapest first, and at one price as the auction house lists them: that order
-- says whose auction comes before whose.
local function byPrice(a, b)
	if a.price ~= b.price then return a.price < b.price end
	return a.order < b.order
end

-- A stackable item's listings, cheapest first: { price (each), qty, mine, order }.
local function readCommodity(itemID)
	local rows = {}
	for index = 1, math.min(C_AuctionHouse.GetNumCommoditySearchResults(itemID), MAX_COMMODITY_ROWS) do
		local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, index)
		if info then
			rows[#rows + 1] = { price = info.unitPrice, qty = info.quantity, order = index,
				mine = info.containsOwnerItem or info.containsAccountItem or false }
		end
	end
	table.sort(rows, byPrice)
	return rows
end

-- Any other item's listings with a buyout, cheapest first:
-- { price, bid, qty, mine, itemLevel, itemLink, auctionID, order }.
local function readItem(itemKey)
	local rows = {}
	for index = 1, math.min(C_AuctionHouse.GetNumItemSearchResults(itemKey), MAX_ROWS) do
		local info = C_AuctionHouse.GetItemSearchResultInfo(itemKey, index)
		if info and info.buyoutAmount then
			rows[#rows + 1] = { price = info.buyoutAmount, bid = info.bidAmount, qty = info.quantity,
				itemLevel = info.itemKey.itemLevel, itemLink = info.itemLink,
				auctionID = info.auctionID, order = index,
				mine = info.containsOwnerItem or info.containsAccountItem or false }
		end
	end
	table.sort(rows, byPrice)
	return rows
end

-- Your auctions, as the game lists them.
function Search.ReadOwned()
	local list = {}
	for index = 1, C_AuctionHouse.GetNumOwnedAuctions() do
		local info = C_AuctionHouse.GetOwnedAuctionInfo(index)
		if info then list[#list + 1] = info end
	end
	return list
end

local function sameSpecies(a, b)
	return (a.battlePetSpeciesID or 0) == (b.battlePetSpeciesID or 0)
end

local function readItemWithFallback(eventKey, requestKey)
	local rows = readItem(eventKey)
	if #rows == 0 and requestKey and requestKey ~= eventKey then
		rows = readItem(requestKey)
	end
	return rows
end

local function notifySellResults(itemKey, commodity, rows)
	if rows[1] and Search.onSellResults then
		xpcall(Search.onSellResults, geterrorhandler(), itemKey, commodity, rows)
	end
end

local pump

-- An item's listings came back, cheapest first: Search.onListings, when set, is
-- told what they are (see PriceScan.lua, which keeps the lowest as the item's
-- price). `allLevels`: they're gear of every item level, not one.
local function learned(itemKey, rows, allLevels)
	if Search.onListings and rows[1] then
		xpcall(Search.onListings, geterrorhandler(), itemKey, rows, allLevels == true)
	end
end

-- The question at the front of the line is answered (results) or given up (nil).
local function finish(job, results)
	if active ~= job then return end
	active = nil
	if job.callback and not job.dropped then xpcall(job.callback, geterrorhandler(), results) end
	pump()
end

-- The order to ask for an item's listings in: the one the game's own window asks
-- in. The two share what comes back, so another order would scramble its list.
-- A stackable item's listings come cheapest first without being asked.
local function sortsFor(job)
	local commodity = job.commodity
	if commodity == nil then
		local info = C_AuctionHouse.GetItemKeyInfo(job.itemKey)
		commodity = info and info.isCommodity
	end
	return commodity and {} or priceSorts()
end

local function send(job)
	if job.browse == "start" then
		-- Everything on the auction house (empty search), or a specific/filtered query.
		local term = job.searchString or ""
		C_AuctionHouse.SendBrowseQuery({
			searchString = term,
			sorts = job.sorts or (term ~= "" and priceSorts() or {}),
			filters = job.filters or {},
			itemClassFilters = job.itemClassFilters or {},
		})
	elseif job.browse then
		C_AuctionHouse.RequestMoreBrowseResults()
	elseif job.owned then
		C_AuctionHouse.QueryOwnedAuctions(ownedSorts())
	elseif job.sell then
		C_AuctionHouse.SendSellSearchQuery(job.itemKey, sortsFor(job), job.separate)
	else
		C_AuctionHouse.SendSearchQuery(job.itemKey, sortsFor(job), job.separate)
	end
end

-- Sends the next question, when the auction house is ready for one.
pump = function()
	if active and not active.dropped then return end
	if not open or not queue[1] then return end
	if not C_AuctionHouse.IsThrottledMessageSystemReady() then
		-- The game says when it's ready again; this is for the times it doesn't.
		if not retryDue then
			retryDue = true
			C_Timer.After(BUSY_WAIT, function()
				retryDue = false
				pump()
			end)
		end
		return
	end
	local job = table.remove(queue, 1)
	active = job
	local ok, problem = pcall(send, job)
	if not ok then
		Search.lastProblem = tostring(problem)
		return finish(job, nil)
	end
	C_Timer.After(job.browse and BROWSE_WAIT or RESULT_WAIT, function()
		if active == job then
			Search.lastProblem = "the auction house didn't answer"
			finish(job, nil)
		end
	end)
end

local function add(job)
	if not open then return end
	if job.lowPriority then
		queue[#queue + 1] = job
	else
		-- Normal-priority user requests run ahead of background prefetches.
		local pos = #queue + 1
		for index = 1, #queue do
			if queue[index].lowPriority then
				pos = index
				break
			end
		end
		table.insert(queue, pos, job)
	end
	pump()
end

-- Asks what an item is listed for. `sell` asks the way the game's own sell page
-- does (gear of every item level). `callback` gets { commodity, rows }, or nil
-- when the auction house didn't answer. `owner` names who asked, for Search.Drop.
-- `commodity` says whether it's stackable, when the asker knows (else the game is
-- asked), and `separate` asks for your own auctions apart from the rest, as the
-- game's Auctions tab does and its sell page doesn't. `lowPriority` queues behind
-- user clicks (used for background prefetching).
function Search.Request(owner, itemKey, sell, callback, commodity, separate, lowPriority)
	add({ owner = owner, itemKey = itemKey, sell = sell, callback = callback, commodity = commodity,
		separate = separate == true, lowPriority = lowPriority == true })
end

-- Asks for your auctions again. `callback` gets true once the game has them
-- (read them with Search.ReadOwned), or nil when the auction house didn't answer.
function Search.Owned(owner, callback)
	add({ owner = owner, owned = true, callback = callback })
end

-- Asks for the list of everything on the auction house (see PriceScan.lua): its
-- first page, or with `more` its next one. `callback` gets the first page's
-- lines, or true once a next page has arrived, or nil when none came. Every page
-- that arrives, whoever asked for it, goes to Search.onBrowseAdded while that's
-- set, and Search.onBrowseReplaced is told when another list takes its place.
function Search.Browse(owner, more, callback)
	add({ owner = owner, browse = more and "more" or "start", callback = callback })
end

-- Searches the auction house by item name (returns the first page of browse results
-- via `callback`, or nil on failure).
function Search.BrowseQuery(owner, searchString, callback)
	add({ owner = owner, browse = "start", searchString = tostring(searchString or ""), callback = callback })
end

-- Searches the auction house with custom browse query options (`searchString`,
-- `sorts`, `filters`, `itemClassFilters`). Returns the first page of browse results.
function Search.BrowseFiltered(owner, query, callback)
	query = query or {}
	add({
		owner = owner,
		browse = "start",
		filtered = true,
		searchString = tostring(query.searchString or ""),
		sorts = query.sorts,
		filters = query.filters,
		itemClassFilters = query.itemClassFilters,
		callback = callback,
	})
end

-- Requests the next page of browse results, passing the newly added rows array
-- (from AUCTION_HOUSE_BROWSE_RESULTS_ADDED) directly to `callback`.
function Search.BrowseMore(owner, callback)
	add({ owner = owner, browse = "more", wantAdded = true, callback = callback })
end

-- Forgets the questions `owner` still has waiting.
function Search.Drop(owner)
	for index = #queue, 1, -1 do
		if queue[index].owner == owner then table.remove(queue, index) end
	end
	if active and active.owner == owner then
		active.dropped = true
		if queue[1] then C_Timer.After(0, pump) end
	end
end

-- How many questions `owner` still has waiting.
function Search.Waiting(owner)
	local count = (active and active.owner == owner and not active.dropped) and 1 or 0
	for _, job in ipairs(queue) do
		if job.owner == owner then count = count + 1 end
	end
	return count
end

-- Whether the auction house is open.
function Search.IsOpen()
	return open
end

-- Whether the open auction house is a Goblin Neutral AH (Booty Bay, Gadgetzan, Everlook).
function Search.IsNeutral()
	return open and neutral
end

-- The auction house cut rate for the open auction house (15% at Neutral AH, 5% otherwise).
function Search.CutRate()
	return (open and neutral) and (ns.NEUTRAL_AH_CUT or 0.15) or (ns.AH_CUT or 0.05)
end

-- A window scaled below this isn't one you can see.
local SEEN_SCALE = 0.1

-- The game's own auction house window, while it's the one on screen. Another
-- addon's auction house window (TSM's) leaves the game's open, but shrunk to
-- nothing and moved off the screen, so "shown" alone doesn't say.
function Search.GameWindow()
	local window = AuctionHouseFrame
	if window and window:IsVisible() and window:GetScale() > SEEN_SCALE then return window end
end

-- Craftonomics never calls AuctionHouseFrame:SetDisplayMode() or writes
-- AuctionHouseFrame.displayMode / selectedTab (in WoW Lua 5.1, writing even nil
-- from insecure code leaves a tainted nil tombstone that taints the next
-- AuctionHouseFrame:OnShow -> OpenAllBags -> FRAME_THAT_OPENED_BAGS, breaking
-- BankFrame:OnShow -> PurchaseBankTab() and UseContainerItem()). Kept as a
-- harmless no-op for compatibility with callers.
function Search.ClearDisplayModeTaint() end

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
events:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
events:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
events:RegisterEvent("OWNED_AUCTIONS_UPDATED")
events:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
events:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
events:RegisterEvent("AUCTION_HOUSE_BROWSE_FAILURE")
events:SetScript("OnEvent", function(_, event, arg)
	if event == "AUCTION_HOUSE_SHOW" then
		open = true
		neutral = detectNeutralAH()
	elseif event == "AUCTION_HOUSE_CLOSED" then
		open, neutral, queue, active, cache = false, false, {}, nil, {}
		Search.onBrowseAdded, Search.onBrowseReplaced = nil, nil
	elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
		pump()
	elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
		if active and active.browse == "start" then
			if ((active.searchString and active.searchString ~= "") or active.filtered) and Search.onBrowseReplaced then
				Search.onBrowseReplaced()
			end
			finish(active, C_AuctionHouse.GetBrowseResults())
		elseif Search.onBrowseReplaced then
			Search.onBrowseReplaced()
		end
	elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
		if Search.onBrowseAdded and type(arg) == "table" then Search.onBrowseAdded(arg) end
		if active and active.browse == "more" then
			finish(active, active.wantAdded and arg or true)
		end
	elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
		if active and active.browse then
			Search.lastProblem = "the auction house couldn't list everything"
			finish(active, nil)
		end
	elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" and not (active and not active.browse and not active.owned
		and active.itemKey.itemID == arg) then
		-- Someone else asked about this stackable item (the game's own window does,
		-- for the item on its sell page): the questions about it that are still
		-- waiting their turn here are answered by the same listings.
		local rows = readCommodity(arg)
		local itemKey = { itemID = arg }
		storeCache(itemKey, true, rows)
		learned(itemKey, rows)
		for index = #queue, 1, -1 do
			local job = queue[index]
			if job.itemKey and not job.owned and not job.browse and job.itemKey.itemID == arg then
				table.remove(queue, index)
				if job.callback then
					xpcall(job.callback, geterrorhandler(), { commodity = true, rows = rows })
				end
			end
		end
		notifySellResults(itemKey, true, rows)
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" and type(arg) == "table" and not (active and not active.browse
		and not active.owned and active.itemKey.itemID == arg.itemID and sameSpecies(active.itemKey, arg)) then
		-- The game's own Sell page answered for a non-commodity item while our queue
		-- was waiting or idle: fulfill matching non-separate requests and refresh Sell.
		local rows = readItem(arg)
		if (arg.itemLevel or 0) == 0 then storeCache(arg, false, rows) end
		learned(arg, rows, (arg.itemLevel or 0) == 0)
		for index = #queue, 1, -1 do
			local job = queue[index]
			if job.itemKey and not job.owned and not job.browse and not job.separate
				and job.itemKey.itemID == arg.itemID and sameSpecies(job.itemKey, arg) then
				table.remove(queue, index)
				if job.callback then
					xpcall(job.callback, geterrorhandler(), { commodity = false, rows = rows })
				end
			end
		end
		notifySellResults(arg, false, rows)
	elseif not active or active.browse then
		return
	elseif event == "OWNED_AUCTIONS_UPDATED" then
		if active.owned then finish(active, true) end
	elseif active.owned then
		return
	elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
		if arg == active.itemKey.itemID then
			local rows = readCommodity(arg)
			storeCache(active.itemKey, true, rows)
			learned(active.itemKey, rows)
			notifySellResults(active.itemKey, true, rows)
			finish(active, { commodity = true, rows = rows })
		end
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" and type(arg) == "table" and arg.itemID == active.itemKey.itemID
		and sameSpecies(arg, active.itemKey) then
		local rows = readItemWithFallback(arg, active.itemKey)
		if not active.separate and (active.sell or (arg.itemLevel or 0) == 0) then
			storeCache(active.itemKey, false, rows)
		end
		learned(arg, rows, active.sell or (arg.itemLevel or 0) == 0)
		notifySellResults(arg, false, rows)
		finish(active, { commodity = false, rows = rows })
	end
end)
