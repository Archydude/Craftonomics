-- Craftonomics: the shopping list button. Adds what you're short of, for one or
-- more crafts, to an Auctionator shopping list or to Craftonomics' own (its
-- window is ShoppingList.lua), or gives you a TSM search for it.
local ADDON_NAME, ns = ...

local Shopping = {}
ns.Shopping = Shopping

local format = string.format
local BANK_ICON = ns.IconMarkup(ns.ICONS.BANK, 14)
local VENDOR_ICON = ns.IconMarkup(ns.ICONS.VENDOR, 14)

-- Bind types that can be bought on the auction house.
local TRADEABLE = {
	[Enum.ItemBind.None] = true,
	[Enum.ItemBind.OnEquip] = true,
	[Enum.ItemBind.OnUse] = true,
}

local function say(text)
	print(ns.Color("heading", "Craftonomics:") .. " " .. text)
end

local function auctionatorAPI()
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if api and api.CreateShoppingList and api.ConvertToSearchString then return api end
end

-- Auctionator's API can change or throw, so every call into it is guarded.
local function call(fn, ...)
	if not fn then return end
	local ok, result = pcall(fn, ADDON_NAME, ...)
	if ok then return result end
end

local function tsmLoaded()
	return TSM_API and TSM_API.GetCustomPriceValue and true or false
end

-- Where lists of missing materials go: "auctionator" (its shopping list), "tsm"
-- (a search to copy into TSM's Shopping tab) or "own" (Craftonomics' own list),
-- or nil when shopping is turned off. The "Shop with" choice decides (one
-- of the parts of the auction house, see ns.AH_PARTS). The TSM
-- search is only ever used when it was chosen: a choice whose addon isn't loaded
-- goes to Auctionator's list when that's loaded, and to "own" when it isn't.
function Shopping.ListTarget()
	if not ns.db.shoppingButton then return end
	local choice = ns.db.listAddon
	if choice == "tsm" and tsmLoaded() then return "tsm" end
	if choice ~= "own" and auctionatorAPI() then return "auctionator" end
	return "own"
end

-- "Shop with" radios at the bottom of a menu: the addons that are loaded and
-- Craftonomics' own list. Left out with neither addon, when there's no choice.
-- The menu redraws for the new choice.
function Shopping.AddShopWithChoice(root)
	local offered = { auctionator = auctionatorAPI() ~= nil, tsm = tsmLoaded(), own = true }
	if not (offered.auctionator or offered.tsm) then return end
	root:CreateDivider()
	root:CreateTitle(ns.LIST_ADDON_LABEL)
	local function isChosen(key) return Shopping.ListTarget() == key end
	local function choose(key)
		ns.Options.Set("listAddon", key)
		return MenuResponse and MenuResponse.Refresh
	end
	for _, choice in ipairs(ns.LIST_ADDON_CHOICES) do
		if offered[choice[1]] then root:CreateRadio(choice[2], isChosen, choose, choice[1]) end
	end
end

---------------------------------------------------------------------------
-- Shopping lists
---------------------------------------------------------------------------

-- The profession whose window is open ("Blacksmithing"), or nil.
local function openProfession()
	if not (ProfessionsFrame and ProfessionsFrame:IsShown()) then return end
	local info = C_TradeSkillUI.GetBaseProfessionInfo()
	local name = info and info.professionName
	if name and name ~= "" then return name end
end

local function playerName()
	if ns.PlayerName then return ns.PlayerName() end
	local first, last = UnitName("player")
	if first and first ~= "" and last and last ~= "" then return first .. " " .. last end
	return first
end

-- The list materials go to: one per character and/or per profession, as the
-- options say ("Snir - Blacksmithing", or "Arch War - Blacksmithing" on WoW
-- Forever), or "Crafting" with neither.
-- `profession` defaults to the open one; with none, the profession is left out.
-- `character` defaults to this one.
function Shopping.ListName(profession, character)
	local parts = {}
	if ns.db.listPerCharacter then parts[#parts + 1] = character or playerName() end
	if ns.db.listPerProfession then parts[#parts + 1] = profession or openProfession() end
	if #parts == 0 then return ns.SHOPPING_LIST end
	return table.concat(parts, " - ")
end

-- How chat and tooltips name a list: Auctionator's "Snir - Blacksmithing"
-- shopping list, or the "Snir - Blacksmithing" shopping list for Craftonomics'
-- own. `listName` defaults to the current list.
function Shopping.ListPhrase(listName)
	return format(Shopping.ListTarget() == "auctionator" and "Auctionator's \"%s\" shopping list"
		or "the \"%s\" shopping list", listName or Shopping.ListName())
end

-- The professions this character knows (using ns.OwnProfessions so WoW Forever's
-- First Aid fallback is included, plus GetProfessions directly).
local function characterProfessions()
	local names, seen = {}, {}
	local function add(name)
		if name and name ~= "" and not seen[name] then
			seen[name] = true
			names[#names + 1] = name
		end
	end
	if ns.OwnProfessions then
		for _, prof in ipairs(ns.OwnProfessions()) do
			add(prof and prof.name)
		end
	end
	if GetProfessions and GetProfessionInfo then
		for _, index in pairs({ GetProfessions() }) do
			add(GetProfessionInfo(index))
		end
	end
	return names
end

-- The lists Clear empties: `listName` when given; else the current one, or with
-- one list per profession and no profession window open, the lists of all this
-- character's professions.
local function listsToClear(listName)
	if listName then return { listName } end
	local names = {}
	if ns.db.listPerProfession and not openProfession() then
		for _, name in ipairs(characterProfessions()) do
			names[#names + 1] = Shopping.ListName(name)
		end
	end
	if #names == 0 then names[1] = Shopping.ListName() end
	return names
end

---------------------------------------------------------------------------
-- Auctionator shopping list
---------------------------------------------------------------------------

-- One list line per material and quality, so adding the same one again adds up
-- the amount.
local function termKey(term)
	return format("%s|%s|%s", term.searchString:lower(), tostring(term.tier), tostring(term.isExact))
end

-- The lines of a shopping list, the ones Auctionator could read by termKey,
-- and whether Auctionator reported that the list exists.
local function readList(api, listName)
	local raw = call(api.GetShoppingListItems, listName)
	local lines, byKey = {}, {}
	for _, searchString in ipairs(raw or {}) do
		local line = { text = searchString }
		local term = call(api.ConvertFromSearchString, searchString)
		if type(term) == "table" and type(term.searchString) == "string" then
			line.term = term
			byKey[termKey(term)] = line
		end
		lines[#lines + 1] = line
	end
	return lines, byKey, raw ~= nil
end

-- Writes the lines back, leaving out the ones marked gone. A line whose amount
-- changed has its text cleared, so it's rebuilt from its term. Returns whether
-- it worked.
local function writeList(api, listName, lines)
	local searchStrings = {}
	for _, line in ipairs(lines) do
		if not line.gone then
			local text = line.text or call(api.ConvertToSearchString, line.term)
			if not text then return false end
			searchStrings[#searchStrings + 1] = text
		end
	end
	return (pcall(api.CreateShoppingList, ADDON_NAME, listName, searchStrings))
end

-- Adds { { name, tier, qty } ... } to the shopping list, keeping what's on it.
-- Returns whether it worked.
local function addToList(api, items, listName)
	local lines, byKey = readList(api, listName)
	for _, item in ipairs(items) do
		local term = { searchString = item.name, isExact = true, tier = item.tier, quantity = item.qty }
		local line = byKey[termKey(term)]
		if line then
			line.term.quantity = (line.term.quantity or 0) + item.qty
			line.text = nil -- rebuilt below with the new amount
		else
			line = { term = term }
			byKey[termKey(term)] = line
			lines[#lines + 1] = line
		end
	end
	return writeList(api, listName, lines)
end

-- The list line for an item ({ name, tier, isExact? }), or nil.
local function lineFor(byKey, item)
	if item.isExact ~= nil then
		local line = byKey[termKey({ searchString = item.name, isExact = item.isExact, tier = item.tier })]
		if line and not line.gone then return line end
		return nil
	end
	local line = byKey[termKey({ searchString = item.name, isExact = true, tier = item.tier })]
	if line and not line.gone then return line end
	line = byKey[termKey({ searchString = item.name, isExact = false, tier = item.tier })]
	if line and not line.gone then return line end
end

-- Mutates an Auctionator shopping list in-place using AlterShoppingListItem /
-- DeleteShoppingListItem so Auctionator's buy frame stays open and temporary
-- lists remain temporary. Returns whether every op succeeded.
local function applyInPlaceOps(api, listName, ops)
	if not (api.DeleteShoppingListItem and api.AlterShoppingListItem) then return false end
	for _, op in ipairs(ops) do
		if op.delete then
			local ok = pcall(api.DeleteShoppingListItem, ADDON_NAME, listName, op.oldText)
			if not ok then return false end
		else
			local newText = call(api.ConvertToSearchString, op.term)
			if not newText then return false end
			local ok = pcall(api.AlterShoppingListItem, ADDON_NAME, listName, op.oldText, newText)
			if not ok then return false end
		end
	end
	return true
end

-- Takes { { name, tier, qty, link, itemID } ... } off the shopping list, lowering
-- amounts and dropping lines that reach zero. Returns what came off ({ { link,
-- qty, itemID, gone } }, gone when its whole line went) and how many lines are
-- left, or nil when Auctionator couldn't update the list.
local function removeFromList(api, items, listName)
	local lines, byKey = readList(api, listName)
	local removed, ops, left = {}, {}, #lines
	for _, item in ipairs(items) do
		local line = lineFor(byKey, item)
		if line then
			local oldText = line.text
			local have = line.term.quantity
			if not have or have <= item.qty then
				line.gone = true
				left = left - 1
				ops[#ops + 1] = { delete = true, oldText = oldText }
				removed[#removed + 1] = { link = item.link, qty = have or item.qty, itemID = item.itemID, gone = true }
			else
				line.term.quantity = have - item.qty
				line.text = nil -- rebuilt with the new amount
				ops[#ops + 1] = { delete = false, oldText = oldText, term = line.term }
				removed[#removed + 1] = { link = item.link, qty = item.qty, itemID = item.itemID }
			end
		end
	end
	if #removed == 0 then return removed, left end
	if not applyInPlaceOps(api, listName, ops) and not writeList(api, listName, lines) then return end
	return removed, left
end

-- "5x [Item], 2x [Item]" for the chat messages.
local function itemList(items)
	local parts = {}
	for _, item in ipairs(items) do parts[#parts + 1] = format("%dx %s", item.qty, item.link) end
	return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Checking off what you get
---------------------------------------------------------------------------
-- With the "Check off what you get" option on, materials come off the list as
-- your count of them goes up: bought, looted, from the mailbox, crafted. The count
-- is the one "missing" uses (bags, bank, warband bank), so moving things between
-- them changes nothing.
--
-- ns.db.listItems[listName][itemID] = { name, tier }: the lines Craftonomics put on
-- each Auctionator list, saved, since a list outlives the session. Lines you add
-- yourself in Auctionator are left alone, and an entry goes once its line is gone.
-- Craftonomics' own lists (below) are checked off the same way.

-- How many of each listed item you had when last counted (itemID -> count), this
-- session. Only a rise since then is checked off: what you use up just lowers it.
local lastCount = {}

-- After a loading screen, counts are only taken, not checked off, for this long:
-- the bags and banks may still be filling in.
local SETTLE_SECONDS = 5
local settledAt = math.huge

-- How many of an item are already ready to craft with: bags + bank on Retail,
-- bags only on WoW Forever (so moving an item from bank into bags checks it off).
local function countForCheckOff(itemID)
	if ns.Model.CRAFTS_FROM_BANK then return ns.Model.Owned(itemID) end
	return (ns.Model.InBags(itemID))
end

-- Remembers what was just added to a list ({ { itemID, name, tier } ... }).
local function track(listName, items)
	local tracked = ns.db.listItems[listName] or {}
	ns.db.listItems[listName] = tracked
	for _, item in ipairs(items) do
		tracked[item.itemID] = { name = item.name, tier = item.tier }
		-- Counted fresh: an item that came off a list earlier isn't counted anymore.
		lastCount[item.itemID] = countForCheckOff(item.itemID)
	end
end

local function forgetList(listName)
	ns.db.listItems[listName] = nil
end

---------------------------------------------------------------------------
-- Who put what on a list
---------------------------------------------------------------------------
-- ns.db.listSources[target][listName][source][itemID] = how many of an item on a
-- list one recipe or one order put there, saved. Adding for the same recipe or
-- order again only tops the list up to what it's missing now; different ones add
-- up. `target` is "own" or "auctionator": two lists under the same name.
--
-- These amounts follow the list down only when they're looked at (settle): what
-- you got, took off or cleared since comes off them first.

function Shopping.RecipeSource(recipeID)
	return "recipe:" .. tostring(recipeID)
end

function Shopping.OrderSource(orderID)
	return "order:" .. tostring(orderID)
end

local function forgetSources(target, listName)
	ns.db.listSources[target][listName] = nil
end

-- How many of an item are on a list now, as a function of its itemID.
local function amountsOn(target, listName)
	if target == "own" then
		local list = ns.db.ownLists[listName] or {}
		return function(itemID) return list[itemID] or 0 end
	end
	local api, tracked = auctionatorAPI(), ns.db.listItems[listName] or {}
	local byKey = api and select(2, readList(api, listName)) or {}
	return function(itemID)
		local line = tracked[itemID] and lineFor(byKey, tracked[itemID])
		return line and line.term.quantity or 0
	end
end

-- Lowers what a list's sources hold of an item to how many are still on it.
local function settle(sources, itemID, onList)
	local excess = -onList
	for _, held in pairs(sources) do excess = excess + (held[itemID] or 0) end
	for _, held in pairs(sources) do
		if excess <= 0 then return end
		local have = held[itemID]
		if have then
			local take = math.min(have, excess)
			held[itemID] = have > take and have - take or nil
			excess = excess - take
		end
	end
end

-- Whether shopping goes to a list that keeps amounts, and so sources: its target.
local function keptTarget()
	local target = Shopping.ListTarget()
	if target == "own" or target == "auctionator" then return target end
end

-- What `source` has on a list now ({ { itemID, qty } ... } by itemID), or nil.
local function heldBy(target, listName, source)
	local sources = ns.db.listSources[target][listName]
	local held = sources and sources[source]
	if not held then return end
	local onList, items = amountsOn(target, listName), {}
	for itemID in pairs(held) do settle(sources, itemID, onList(itemID)) end
	for itemID, qty in pairs(held) do items[#items + 1] = { itemID = itemID, qty = qty } end
	if #items == 0 then
		sources[source] = nil
		return
	end
	table.sort(items, function(a, b) return a.itemID < b.itemID end)
	return items
end

-- Whether a recipe or an order has something on the current list.
function Shopping.Holds(source)
	local target = keptTarget()
	return target ~= nil and heldBy(target, Shopping.ListName(), source) ~= nil
end

-- What `source` would still add to a list out of what it's missing ({ { itemID,
-- qty } ... }): that, less what it already put there. Everything without a source,
-- or for a TSM search. `listName` defaults to the current list.
function Shopping.ToAdd(missing, listName, source)
	local target = keptTarget()
	if not (source and target) then return missing end
	listName = listName or Shopping.ListName()
	local sources = ns.db.listSources[target][listName]
	local held = sources and sources[source]
	if not held then return missing end
	local onList, rest = amountsOn(target, listName), {}
	for _, material in ipairs(missing) do
		settle(sources, material.itemID, onList(material.itemID))
		local qty = material.qty - (held[material.itemID] or 0)
		if qty > 0 then rest[#rest + 1] = { itemID = material.itemID, qty = qty } end
	end
	return rest
end

-- Like Shopping.ToAdd, but subtracts everything held by any source in
-- `coveredSources` (e.g. the queue source plus each queued recipe's source),
-- capped at what is actually on `listName` right now.
function Shopping.ToAddCovered(missing, listName, coveredSources)
	local target = keptTarget()
	if not (coveredSources and #coveredSources > 0 and target) then return missing end
	listName = listName or Shopping.ListName()
	local sources = ns.db.listSources[target][listName]
	if not sources then return missing end
	local onList, rest = amountsOn(target, listName), {}
	for _, material in ipairs(missing) do
		local on = onList(material.itemID)
		settle(sources, material.itemID, on)
		local covered, seen = 0, {}
		for _, src in ipairs(coveredSources) do
			if src and not seen[src] then
				seen[src] = true
				local held = sources[src]
				if held and held[material.itemID] then covered = covered + held[material.itemID] end
			end
		end
		covered = math.min(covered, on)
		local qty = material.qty - covered
		if qty > 0 then rest[#rest + 1] = { itemID = material.itemID, qty = qty } end
	end
	return rest
end

-- Records what was just added: `adds` is a list of { source, rest }, what each
-- source asked for, and `added` the items that went on the list (the ones the
-- auction house sells).
local function hold(target, listName, adds, added)
	local onList = {}
	for _, item in ipairs(added) do onList[item.itemID] = true end
	for _, add in ipairs(adds) do
		for _, material in ipairs(add.source and add.rest or {}) do
			if onList[material.itemID] then
				local lists = ns.db.listSources[target]
				lists[listName] = lists[listName] or {}
				local held = lists[listName][add.source] or {}
				lists[listName][add.source] = held
				held[material.itemID] = (held[material.itemID] or 0) + material.qty
			end
		end
	end
end

-- Lowers what `source` holds by what came off the list ({ { itemID, qty } ... }).
local function release(target, listName, source, removed)
	local sources = ns.db.listSources[target][listName]
	local held = sources and sources[source]
	if not held then return end
	for _, item in ipairs(removed) do
		local have = item.itemID and held[item.itemID]
		if have then held[item.itemID] = have > item.qty and have - item.qty or nil end
	end
	if not next(held) then sources[source] = nil end
end

-- At login: forgets what's recorded for lists and items that are gone.
local function pruneSources()
	for target, lists in pairs(ns.db.listSources) do
		local known = target == "own" and ns.db.ownLists or ns.db.listItems
		for listName, sources in pairs(lists) do
			local items = known[listName]
			for source, held in pairs(sources) do
				for itemID in pairs(held) do
					if not (items and items[itemID]) then held[itemID] = nil end
				end
				if not next(held) then sources[source] = nil end
			end
			if not next(sources) then lists[listName] = nil end
		end
	end
end

---------------------------------------------------------------------------
-- Craftonomics' own shopping list
---------------------------------------------------------------------------
-- ns.db.ownLists[listName][itemID] = how many are still to buy. Saved for all your
-- characters, under the same names as the Auctionator lists. A list that empties
-- is dropped. ShoppingList.lua is its window.

local function notifyQueue()
	if ns.CraftQueueWindow and ns.CraftQueueWindow.Refresh then ns.CraftQueueWindow.Refresh() end
end

local function ownChanged()
	ns.ShoppingList.Refresh()
	notifyQueue()
end

-- An item's link for the chat messages, or its name while the link hasn't loaded.
local function itemLink(itemID)
	local name, link = C_Item.GetItemInfo(itemID)
	return link or name or format("item %d", itemID)
end

-- Adds { { itemID, qty } ... } to one of Craftonomics' own lists.
local function addToOwn(listName, items)
	local list = ns.db.ownLists[listName] or {}
	ns.db.ownLists[listName] = list
	for _, item in ipairs(items) do
		list[item.itemID] = (list[item.itemID] or 0) + item.qty
		-- Counted fresh, so only what you get from now on is checked off.
		lastCount[item.itemID] = countForCheckOff(item.itemID)
	end
	ownChanged()
end

-- Takes { { itemID, qty } ... } off one of Craftonomics' own lists, lowering
-- amounts and dropping lines that reach zero. Returns what came off ({ { itemID,
-- qty, link, gone } }, gone when its whole line went) and how many lines are left.
local function removeFromOwn(listName, items)
	local list = ns.db.ownLists[listName]
	local removed, left = {}, 0
	if not list then return removed, left end
	local byID = {} -- an item named twice in `items` comes off as one
	for _, item in ipairs(items) do
		local have = list[item.itemID]
		if have then
			local take = math.min(have, item.qty)
			list[item.itemID] = have > take and have - take or nil
			local entry = byID[item.itemID]
			if not entry then
				entry = { itemID = item.itemID, qty = 0, link = itemLink(item.itemID) }
				byID[item.itemID] = entry
				removed[#removed + 1] = entry
			end
			entry.qty, entry.gone = entry.qty + take, have <= take
		end
	end
	for _ in pairs(list) do left = left + 1 end
	if left == 0 then ns.db.ownLists[listName] = nil end
	if #removed > 0 then ownChanged() end
	return removed, left
end

-- Empties these own lists, and says so in chat.
local function clearOwn(names)
	local cleared = {}
	for _, name in ipairs(names) do
		forgetSources("own", name)
		if ns.db.ownLists[name] then
			ns.db.ownLists[name] = nil
			cleared[#cleared + 1] = format("\"%s\"", name)
		end
	end
	if #cleared > 0 then
		ownChanged()
		say(format("Cleared the %s shopping list%s.", table.concat(cleared, ", "), #cleared > 1 and "s" or ""))
	else
		say(#names > 1 and "Your Craftonomics shopping lists are already empty."
			or format("The \"%s\" shopping list is already empty.", names[1]))
	end
end

local listOutputs = {} -- listName -> { [itemID] = true } for recipe output items
local activeTempList
local activeAuctionatorTempList
local activeAuctionatorTempItems
local MAIL_CREDIT_TTL = 7 * 86400 -- prune uncollected mail credits after 7 days
local MAIL_GRACE_SECONDS = 2
local MERCHANT_PENDING_TTL = 8
local atMailbox, mailboxUntil = false, 0
local pendingCommodity
local pendingBids = {}
local pendingBuyouts = {}
local itemSearchAuctions = {}
local pendingMerchant = {}
local pendingMerchantList, pendingMerchantItemID
local merchantHooked = false

local function inMailboxWindow()
	if _G.MerchantFrame and _G.MerchantFrame.IsShown and _G.MerchantFrame:IsShown() then return false end
	if atMailbox then
		if _G.MailFrame and _G.MailFrame.IsShown and not _G.MailFrame:IsShown() then
			atMailbox = false
		else
			return true
		end
	end
	return GetTime() <= mailboxUntil
end

local function mailCreditStore()
	CraftonomicsCharDB = CraftonomicsCharDB or {}
	local store = CraftonomicsCharDB.shoppingMailCredit
	if type(store) ~= "table" then
		store = {}
		CraftonomicsCharDB.shoppingMailCredit = store
	end
	return store
end

local function sharedMailCreditStore()
	if not ns.db then return nil end
	local store = ns.db.shoppingMailCredit
	if type(store) ~= "table" then
		store = {}
		ns.db.shoppingMailCredit = store
	end
	return store
end

local function pruneMailCreditMap(store, cutoff)
	if type(store) ~= "table" then return end
	for itemID, entry in pairs(store) do
		if type(entry) ~= "table" or (entry.qty or 0) <= 0 or (entry.at or 0) < cutoff then
			store[itemID] = nil
		end
	end
end

local function pruneMailCredits()
	local cutoff = time() - MAIL_CREDIT_TTL
	pruneMailCreditMap(CraftonomicsCharDB and CraftonomicsCharDB.shoppingMailCredit, cutoff)
	local shared = ns.db and ns.db.shoppingMailCredit
	if type(shared) == "table" then
		for listName, listStore in pairs(shared) do
			pruneMailCreditMap(listStore, cutoff)
			if type(listStore) ~= "table" or not next(listStore) then
				shared[listName] = nil
			end
		end
	end
end

local function addCreditToMap(store, itemID, qty)
	if not (store and itemID and qty and qty > 0) then return end
	local entry = store[itemID]
	if type(entry) ~= "table" then
		store[itemID] = { qty = qty, at = time() }
	else
		entry.qty = (entry.qty or 0) + qty
		entry.at = time()
	end
end

local function addSharedMailCredit(itemID, qty, listName)
	if not (itemID and qty and qty > 0 and listName) then return end
	local shared = sharedMailCreditStore()
	if shared then
		shared[listName] = shared[listName] or {}
		addCreditToMap(shared[listName], itemID, qty)
	end
end

local function addMailCredit(itemID, qty, listName, isMine)
	if not (itemID and qty and qty > 0) then return end
	addCreditToMap(mailCreditStore(), itemID, qty)
	if listName and not isMine then
		addSharedMailCredit(itemID, qty, listName)
	end
end

local function consumeCreditFromMap(store, itemID, delta)
	if not (type(store) == "table" and itemID and delta and delta > 0) then return delta end
	local entry = store[itemID]
	if type(entry) ~= "table" or (entry.qty or 0) <= 0 then return delta end
	local used = math.min(delta, entry.qty)
	entry.qty = entry.qty - used
	if entry.qty <= 0 then store[itemID] = nil end
	return delta - used
end

local function consumeMailCredit(itemID, delta, lists)
	if not (itemID and delta and delta > 0) then return delta end
	delta = consumeCreditFromMap(CraftonomicsCharDB and CraftonomicsCharDB.shoppingMailCredit, itemID, delta)
	if delta > 0 and lists and ns.db and type(ns.db.shoppingMailCredit) == "table" then
		for _, listName in ipairs(lists) do
			local listStore = ns.db.shoppingMailCredit[listName]
			if listStore then
				delta = consumeCreditFromMap(listStore, itemID, delta)
				if not next(listStore) then ns.db.shoppingMailCredit[listName] = nil end
				if delta <= 0 then break end
			end
		end
	end
	return delta
end

-- Empties one of Craftonomics' own lists: the Clear button beside its name.
function Shopping.ClearOwn(listName)
	if listName then listOutputs[listName] = nil end
	clearOwn({ listName })
end

-- Takes a whole line off one of Craftonomics' own lists: a right-click on it.
function Shopping.RemoveOwn(listName, itemID)
	local list = ns.db.ownLists[listName]
	if list and list[itemID] then removeFromOwn(listName, { { itemID = itemID, qty = list[itemID] } }) end
end

-- Whether any of Craftonomics' own lists has something on it.
function Shopping.OwnHasItems()
	return next(ns.db.ownLists) ~= nil
end

-- Every list this character's materials can go to: one per profession and/or the
-- one without a profession, as the options say.
local function myLists()
	local names, seen = {}, {}
	local function add(name)
		if name and not seen[name] then
			seen[name] = true
			names[#names + 1] = name
		end
	end
	if ns.db.listPerProfession then
		for _, profession in ipairs(characterProfessions()) do
			add(Shopping.ListName(profession))
		end
		add(Shopping.ListName("Craft queue"))
	end
	add(Shopping.ListName())
	-- Also include any saved list already prefixed with this character's name
	-- (e.g. if GetProfessions() hadn't loaded yet or a profession name differed).
	if ns.db and ns.db.listPerCharacter then
		local me = playerName()
		if me and me ~= "" then
			local prefix = me .. " - "
			local function addMatching(tbl)
				if type(tbl) ~= "table" then return end
				for name in pairs(tbl) do
					if type(name) == "string" and (name == me or name:sub(1, #prefix) == prefix) then
						add(name)
					end
				end
			end
			addMatching(ns.db.ownLists)
			addMatching(ns.db.listItems)
		end
	end
	return names
end

-- The Auctionator shopping list currently expanded in Auctionator's Shopping tab, or nil.
local function expandedAuctionatorList()
	local frame = _G.AuctionatorShoppingFrame
	local container = frame and frame.ListsContainer
	if not (frame and frame:IsVisible() and container and container.GetExpandedList) then return nil end
	local ok, list = pcall(container.GetExpandedList, container)
	if ok and list and list.GetName then
		local nameOK, name = pcall(list.GetName, list)
		if nameOK and type(name) == "string" and name ~= "" then return name end
	end
end

-- Whether Auctionator's ListManager is initialized and confirms `listName` is gone.
local function auctionatorConfirmsMissing(listName)
	local manager = Auctionator and Auctionator.Shopping and Auctionator.Shopping.ListManager
	if not (manager and manager.GetIndexForName) then return false end
	local ok, idx = pcall(manager.GetIndexForName, manager, listName)
	return ok and idx == nil
end

-- Takes what you got (itemID -> amount) off one Auctionator list. Uses up
-- `gained`, so an item on two lists isn't checked off twice. Entries whose line
-- is gone are forgotten once Auctionator confirms the list is readable.
local function checkOffList(api, listName, tracked, gained, isTemp)
	local _, byKey, exists = readList(api, listName)
	if not exists then
		if not isTemp and auctionatorConfirmsMissing(listName) then forgetList(listName) end
		return
	end
	local items = {}
	for itemID, info in pairs(tracked) do
		if not lineFor(byKey, info) then
			tracked[itemID] = nil
		elseif (gained[itemID] or 0) > 0 then
			local _, link = C_Item.GetItemInfo(itemID)
			items[#items + 1] = { itemID = itemID, name = info.name, tier = info.tier, qty = gained[itemID], link = link or info.name }
		end
	end
	if not isTemp and not next(tracked) then forgetList(listName) end
	if #items == 0 then return end
	local removed, left = removeFromList(api, items, listName)
	if not removed or #removed == 0 then return end
	for _, item in ipairs(removed) do
		gained[item.itemID] = gained[item.itemID] - item.qty
		if item.gone then tracked[item.itemID] = nil end
	end
	if not isTemp and not next(tracked) then forgetList(listName) end
	notifyQueue()
	say(format("Checked off Auctionator's \"%s\" shopping list: %s.%s", listName, itemList(removed),
		left == 0 and " That's everything on it." or ""))
end

-- Checks off a matching line with an explicit purchase quantity on the
-- currently expanded Auctionator shopping list (e.g. Auctionator's own Reagent
-- Search list or an older list whose tracked metadata was cleared). Watchlist
-- lines with no quantity are never modified.
local function checkOffExpandedAuctionator(api, listName, itemID, gained)
	if not (api and listName and itemID and (gained[itemID] or 0) > 0) then return end
	if Shopping.IsOutput(listName, itemID) then return end
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
	local infoName, link = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(itemID)
	name = name or infoName
	if not name or name == "" then return end
	local tier = C_TradeSkillUI and C_TradeSkillUI.GetItemReagentQualityByItemInfo
		and C_TradeSkillUI.GetItemReagentQualityByItemInfo(itemID)
	local tierVal = tier and tier > 0 and tier or nil
	local _, byKey, exists = readList(api, listName)
	if not exists then return end
	local line = lineFor(byKey, { name = name, tier = tierVal })
	if not line and tierVal ~= nil then
		line = lineFor(byKey, { name = name, tier = nil })
	end
	if not (line and line.term and line.term.quantity and line.term.quantity > 0) then return end
	local removed, left = removeFromList(api, {
		{
			itemID = itemID,
			name = line.term.searchString,
			tier = line.term.tier,
			isExact = line.term.isExact,
			qty = gained[itemID],
			link = link or name,
		},
	}, listName)
	if not removed or #removed == 0 then return end
	for _, item in ipairs(removed) do
		gained[item.itemID] = gained[item.itemID] - item.qty
	end
	notifyQueue()
	say(format("Checked off Auctionator's \"%s\" shopping list: %s.%s", listName, itemList(removed),
		left == 0 and " That's everything on it." or ""))
end

-- The same for one of Craftonomics' own lists.
local function checkOffOwn(listName, gained)
	local items = {}
	for itemID in pairs(ns.db.ownLists[listName] or {}) do
		local outputs = listOutputs[listName]
		if not (outputs and outputs[itemID]) and (gained[itemID] or 0) > 0 then
			items[#items + 1] = { itemID = itemID, qty = gained[itemID] }
		end
	end
	if #items == 0 then return end
	local removed, left = removeFromOwn(listName, items)
	for _, item in ipairs(removed) do gained[item.itemID] = gained[item.itemID] - item.qty end
	say(format("Checked off the \"%s\" shopping list: %s.%s", listName, itemList(removed),
		left == 0 and " That's everything on it." or ""))
end

local function appendUnique(lists, seen, name)
	if name and not seen[name] then
		seen[name] = true
		lists[#lists + 1] = name
	end
end

local function checkOffLists(lists)
	local seen = {}
	for _, name in ipairs(lists) do seen[name] = true end
	if activeTempList and ns.db and ns.db.ownLists and ns.db.ownLists[activeTempList] then
		appendUnique(lists, seen, activeTempList)
	end
	if activeAuctionatorTempList and activeAuctionatorTempItems and next(activeAuctionatorTempItems) then
		appendUnique(lists, seen, activeAuctionatorTempList)
	end
	return lists
end

local function applyGained(api, lists, gained)
	for _, listName in ipairs(lists) do
		checkOffOwn(listName, gained)
		if api then
			local tracked = ns.db.listItems[listName]
			if tracked then checkOffList(api, listName, tracked, gained) end
			if listName == activeAuctionatorTempList and activeAuctionatorTempItems and next(activeAuctionatorTempItems) then
				checkOffList(api, listName, activeAuctionatorTempItems, gained, true)
			end
		end
	end
end

-- Checks off what you just bought on the auction house (when checkOffWhen == "buy").
-- Checks the currently expanded Auctionator list first, then this character's
-- lists, then any other character's tracked lists (for bank-alt shopping).
-- Credits the checked-off quantity against future mailbox looting so taking the
-- same items from the mailbox later never checks them off twice.
local function checkOffPurchased(itemID, qty)
	if not (itemID and qty and qty > 0) then return end
	if not (ns.db and ns.db.checkOff) then return end
	if (ns.db.checkOffWhen or "buy") ~= "buy" then return end
	local api = auctionatorAPI()
	local expandedName = api and expandedAuctionatorList()
	local mine = checkOffLists(myLists())
	local isMine = {}
	for _, name in ipairs(mine) do isMine[name] = true end

	local lists, seen = {}, {}
	if expandedName then appendUnique(lists, seen, expandedName) end
	for _, name in ipairs(mine) do appendUnique(lists, seen, name) end

	local extras = {}
	for name in pairs(ns.db.ownLists or {}) do
		if not seen[name] then extras[#extras + 1] = name end
	end
	for name in pairs(ns.db.listItems or {}) do
		if not seen[name] then extras[#extras + 1] = name end
	end
	table.sort(extras)
	for _, name in ipairs(extras) do appendUnique(lists, seen, name) end

	local preferAuctionator = expandedName ~= nil or Shopping.ListTarget() == "auctionator"
	local gained = { [itemID] = qty }
	local function checkAuctionatorFor(listName)
		if not (api and (gained[itemID] or 0) > 0) then return end
		local tracked = ns.db.listItems[listName]
		if tracked then checkOffList(api, listName, tracked, gained) end
		if listName == activeAuctionatorTempList and activeAuctionatorTempItems and next(activeAuctionatorTempItems) and (gained[itemID] or 0) > 0 then
			checkOffList(api, listName, activeAuctionatorTempItems, gained, true)
		end
		if listName == expandedName and (gained[itemID] or 0) > 0 then
			checkOffExpandedAuctionator(api, listName, itemID, gained)
		end
	end
	for _, listName in ipairs(lists) do
		if (gained[itemID] or 0) <= 0 then break end
		local before = gained[itemID]
		if preferAuctionator then
			checkAuctionatorFor(listName)
			if (gained[itemID] or 0) > 0 then checkOffOwn(listName, gained) end
		else
			checkOffOwn(listName, gained)
			checkAuctionatorFor(listName)
		end
		local checkedHere = before - (gained[itemID] or 0)
		if checkedHere > 0 then
			addMailCredit(itemID, checkedHere, listName, isMine[listName])
		end
	end
end

-- Checks off verified vendor purchases tracked via BuyMerchantItem: bypasses
-- post-login settling and mailbox credits, checks the clicked ShoppingList row
-- first, then this character's lists, then other characters' lists (for alt/bank
-- vendor runs).
local function processPendingMerchant(api)
	if not next(pendingMerchant) then return end
	local nowTime = GetTime()
	local mine = checkOffLists(myLists())
	local isMine = {}
	for _, name in ipairs(mine) do isMine[name] = true end
	local extras
	local function getExtras()
		if extras then return extras end
		extras = {}
		local seenExtra = {}
		for name in pairs(ns.db.ownLists or {}) do
			if not isMine[name] and not seenExtra[name] then
				seenExtra[name] = true
				extras[#extras + 1] = name
			end
		end
		for name in pairs(api and ns.db.listItems or {}) do
			if not isMine[name] and not seenExtra[name] then
				seenExtra[name] = true
				extras[#extras + 1] = name
			end
		end
		table.sort(extras)
		return extras
	end
	for itemID, entry in pairs(pendingMerchant) do
		if (nowTime - (entry.at or 0)) > MERCHANT_PENDING_TTL then
			pendingMerchant[itemID] = nil
		else
			local now = countForCheckOff(itemID)
			local delta = now - (entry.before or now)
			if delta > 0 then
				entry.before = now
				lastCount[itemID] = now
				entry.expected = (entry.expected or 0) - delta
				if entry.expected <= 0 then pendingMerchant[itemID] = nil end
				local lists, seen = {}, {}
				if entry.listName then appendUnique(lists, seen, entry.listName) end
				for _, name in ipairs(mine) do appendUnique(lists, seen, name) end
				for _, name in ipairs(getExtras()) do appendUnique(lists, seen, name) end
				local gained = { [itemID] = delta }
				for _, listName in ipairs(lists) do
					if (gained[itemID] or 0) <= 0 then break end
					local before = gained[itemID]
					checkOffOwn(listName, gained)
					if api and (gained[itemID] or 0) > 0 then
						local tracked = ns.db.listItems[listName]
						if tracked then checkOffList(api, listName, tracked, gained) end
						if listName == activeAuctionatorTempList and activeAuctionatorTempItems
							and next(activeAuctionatorTempItems) and (gained[itemID] or 0) > 0 then
							checkOffList(api, listName, activeAuctionatorTempItems, gained, true)
						end
					end
					local checkedHere = before - (gained[itemID] or 0)
					if checkedHere > 0 and not isMine[listName] then
						addSharedMailCredit(itemID, checkedHere, listName)
					end
				end
			elseif now < (entry.before or 0) then
				entry.before = now
			end
		end
	end
end

-- Seeds lastCount for items with pending mail credits when opening the mailbox,
-- so looting already-checked-off AH buys still drains their credits.
local function seedMailCreditCounts()
	if not ns.db then return end
	local lists = checkOffLists(myLists())
	local function seedMap(store)
		if type(store) ~= "table" then return end
		for itemID, entry in pairs(store) do
			if type(entry) == "table" and (entry.qty or 0) > 0 and lastCount[itemID] == nil then
				lastCount[itemID] = countForCheckOff(itemID)
			end
		end
	end
	seedMap(CraftonomicsCharDB and CraftonomicsCharDB.shoppingMailCredit)
	local shared = ns.db.shoppingMailCredit
	if type(shared) == "table" then
		for _, listName in ipairs(lists) do seedMap(shared[listName]) end
	end
end

-- Checks off what you got since the last count, on this character's lists:
-- Craftonomics' own, and Auctionator's when it's loaded. `settling`: only take
-- the counts.
local function checkOff(settling)
	if not (ns.db and ns.db.checkOff) then
		lastCount = {} -- start over when it's turned back on
		wipe(pendingMerchant)
		return
	end
	local api = auctionatorAPI()
	processPendingMerchant(api)
	settling = settling or GetTime() < settledAt
	local lists = checkOffLists(myLists())
	local gained, anyGained = {}, false
	local absorbMail = (not settling) and (ns.db.checkOffWhen or "buy") == "buy" and inMailboxWindow()
	local function count(itemID)
		if gained[itemID] ~= nil then return end
		local now, before = countForCheckOff(itemID), lastCount[itemID]
		lastCount[itemID] = now
		local delta = (not settling and before and now > before) and (now - before) or 0
		if delta > 0 and absorbMail then
			delta = consumeMailCredit(itemID, delta, lists)
		end
		gained[itemID] = delta
		anyGained = anyGained or delta > 0
	end
	for _, listName in ipairs(lists) do
		for itemID in pairs(ns.db.ownLists[listName] or {}) do count(itemID) end
		for itemID in pairs(api and ns.db.listItems[listName] or {}) do count(itemID) end
		if api and listName == activeAuctionatorTempList and activeAuctionatorTempItems then
			for itemID in pairs(activeAuctionatorTempItems) do count(itemID) end
		end
	end
	if absorbMail then
		local function drainMap(store)
			if type(store) ~= "table" then return end
			for itemID, entry in pairs(store) do
				if type(entry) == "table" and (entry.qty or 0) > 0 and gained[itemID] == nil then
					local now, before = countForCheckOff(itemID), lastCount[itemID]
					lastCount[itemID] = now
					if before and now > before then
						consumeMailCredit(itemID, now - before, lists)
					end
				end
			end
		end
		drainMap(CraftonomicsCharDB and CraftonomicsCharDB.shoppingMailCredit)
		local shared = ns.db.shoppingMailCredit
		if type(shared) == "table" then
			for _, listName in ipairs(lists) do drainMap(shared[listName]) end
		end
	end
	if not anyGained then return end
	applyGained(api, lists, gained)
end

-- Craftonomics' own lists that have something on them, this character's first:
-- { { name, mine, items = { { itemID, qty } ... } } ... }, the items by name.
function Shopping.OwnLists()
	local mine = {}
	for _, name in ipairs(myLists()) do mine[name] = true end
	local function byName(a, b)
		local nameA, nameB = C_Item.GetItemNameByID(a.itemID) or "", C_Item.GetItemNameByID(b.itemID) or ""
		if nameA ~= nameB then return nameA < nameB end
		return a.itemID < b.itemID
	end
	local lists = {}
	for name, amounts in pairs(ns.db.ownLists) do
		local list = { name = name, mine = mine[name] or false, items = {} }
		for itemID, qty in pairs(amounts) do list.items[#list.items + 1] = { itemID = itemID, qty = qty } end
		if #list.items > 0 then
			table.sort(list.items, byName)
			lists[#lists + 1] = list
		end
	end
	table.sort(lists, function(a, b)
		if a.mine ~= b.mine then return a.mine end
		return a.name < b.name
	end)
	return lists
end

---------------------------------------------------------------------------
-- Permanent shopping lists (account-wide or character-bound)
---------------------------------------------------------------------------
-- Permanent lists stay even after items are bought (check-off never touches
-- them), default each added ingredient to quantity 1, and live either in
-- CraftonomicsDB.permanentLists (account-wide) or CraftonomicsCharDB.permanentLists
-- (character-bound).
do
	local function trim(s)
		if type(s) ~= "string" then return "" end
		return strtrim and strtrim(s) or s:match("^%s*(.-)%s*$") or ""
	end

	local function permStore(scope, create)
		if scope == "char" then
			if create then
				CraftonomicsCharDB = CraftonomicsCharDB or {}
				CraftonomicsCharDB.permanentLists = CraftonomicsCharDB.permanentLists or {}
			end
			return CraftonomicsCharDB and CraftonomicsCharDB.permanentLists or nil
		end
		if create and ns.db then
			ns.db.permanentLists = ns.db.permanentLists or {}
		end
		return ns.db and ns.db.permanentLists or nil
	end

	local function byItemName(a, b)
		local nameA, nameB = C_Item.GetItemNameByID(a.itemID) or "", C_Item.GetItemNameByID(b.itemID) or ""
		if nameA ~= nameB then return nameA < nameB end
		return a.itemID < b.itemID
	end

	-- Returns scope ("char" | "account"), itemsTable for a permanent list, or nil.
	function Shopping.PermanentInfo(listName)
		if type(listName) ~= "string" or listName == "" then return nil end
		local cStore = permStore("char", false)
		if cStore and type(cStore[listName]) == "table" then return "char", cStore[listName] end
		local aStore = permStore("account", false)
		if aStore and type(aStore[listName]) == "table" then return "account", aStore[listName] end
		return nil
	end

	function Shopping.IsPermanent(listName)
		return Shopping.PermanentInfo(listName) ~= nil
	end

	-- Permanent lists visible on this character (character-bound first, then
	-- account-wide), including empty lists so newly created ones stay visible.
	function Shopping.PermanentLists()
		local lists, seen = {}, {}
		local function collect(scope)
			local store = permStore(scope, false)
			if type(store) ~= "table" then return end
			for name, amounts in pairs(store) do
				if type(name) == "string" and type(amounts) == "table" and not seen[name] then
					seen[name] = true
					local items = {}
					for itemID, qty in pairs(amounts) do
						local id = tonumber(itemID)
						local q = tonumber(qty) or 1
						if id and id > 0 and q > 0 then
							items[#items + 1] = { itemID = id, qty = math.floor(q + 0.5) }
						end
					end
					table.sort(items, byItemName)
					lists[#lists + 1] = {
						name = name,
						scope = scope,
						permanent = true,
						mine = scope == "char",
						items = items,
					}
				end
			end
		end
		collect("char")
		collect("account")
		table.sort(lists, function(a, b)
			if a.scope ~= b.scope then return a.scope == "char" end
			return a.name:lower() < b.name:lower()
		end)
		return lists
	end

	-- Regular crafting shopping lists followed by permanent lists.
	function Shopping.AllLists()
		local all = Shopping.OwnLists()
		for _, plist in ipairs(Shopping.PermanentLists()) do
			all[#all + 1] = plist
		end
		return all
	end

	function Shopping.CreatePermanent(name, scope)
		name = trim(name)
		if name == "" then return false, "Enter a name for the list." end
		if Shopping.PermanentInfo(name) then return false, "A permanent list with that name already exists." end
		scope = scope == "char" and "char" or "account"
		local store = permStore(scope, true)
		if not store then return false, "Settings are not ready yet." end
		store[name] = {}
		ownChanged()
		return true
	end

	function Shopping.DeletePermanent(name)
		local scope = Shopping.PermanentInfo(name)
		if not scope then return false end
		local store = permStore(scope, false)
		if store then store[name] = nil end
		ownChanged()
		say(format("Deleted permanent shopping list \"%s\".", name))
		return true
	end

	function Shopping.RenamePermanent(oldName, newName)
		newName = trim(newName)
		if newName == "" then return false, "Enter a name for the list." end
		local scope, tbl = Shopping.PermanentInfo(oldName)
		if not scope then return false, "List not found." end
		if newName == oldName then return true end
		if Shopping.PermanentInfo(newName) then return false, "A permanent list with that name already exists." end
		local store = permStore(scope, true)
		store[newName] = tbl
		store[oldName] = nil
		ownChanged()
		return true
	end

	function Shopping.SetPermanentScope(name, newScope)
		newScope = newScope == "char" and "char" or "account"
		local curScope, tbl = Shopping.PermanentInfo(name)
		if not curScope then return false, "List not found." end
		if curScope == newScope then return true end
		local fromStore = permStore(curScope, false)
		local toStore = permStore(newScope, true)
		if not (fromStore and toStore) then return false, "Settings are not ready yet." end
		toStore[name] = tbl
		fromStore[name] = nil
		ownChanged()
		return true
	end

	-- Adds an item to a permanent list with default quantity 1 (or updates qty if explicitly given).
	function Shopping.AddToPermanent(listName, itemID, qty)
		local id = tonumber(itemID)
		if not (id and id > 0) then return false, "Pick a valid item." end
		local _, tbl = Shopping.PermanentInfo(listName)
		if not tbl then return false, "List not found." end
		local n = tonumber(qty)
		if n and n > 0 then
			tbl[id] = math.floor(n + 0.5)
		else
			tbl[id] = tbl[id] or 1
		end
		ownChanged()
		return true
	end

	function Shopping.SetPermanentQty(listName, itemID, qty)
		local id = tonumber(itemID)
		if not (id and id > 0) then return false end
		local _, tbl = Shopping.PermanentInfo(listName)
		if not tbl then return false end
		local n = math.floor((tonumber(qty) or 1) + 0.5)
		if n < 1 then
			tbl[id] = nil
		else
			tbl[id] = n
		end
		ownChanged()
		return true
	end

	function Shopping.RemoveFromPermanent(listName, itemID)
		local id = tonumber(itemID)
		local _, tbl = Shopping.PermanentInfo(listName)
		if not (id and tbl and tbl[id]) then return false end
		tbl[id] = nil
		ownChanged()
		return true
	end

	function Shopping.SaveOwnAsPermanent(ownListName, permName, scope, defaultQtyOne)
		local src = ns.db and ns.db.ownLists and ns.db.ownLists[ownListName]
		if type(src) ~= "table" then return false, "Source list is empty." end
		local ok, err = Shopping.CreatePermanent(permName, scope)
		if not ok then return false, err end
		permName = trim(permName)
		local _, dst = Shopping.PermanentInfo(permName)
		if not dst then return false, "Could not create list." end
		local outputs = listOutputs[ownListName]
		for itemID, qty in pairs(src) do
			local id = tonumber(itemID)
			if id and id > 0 and not (outputs and outputs[id]) then
				dst[id] = (defaultQtyOne == false) and math.max(1, math.floor((tonumber(qty) or 1) + 0.5)) or 1
			end
		end
		ownChanged()
		return true
	end

	-- Deterministic, cached item index built across ALL known local sources
	-- (Offline AH saved names, PriceScan entries, Auctionator DB, scanned
	-- profession recipes, static recipes, and vendors) — never randomly
	-- truncated by pairs() order.
	local searchIndex, searchIndexAt = nil, 0
	local SEARCH_INDEX_TTL = 10

	local function itemRankTier(id)
		if not (id and C_TradeSkillUI) then return 0 end
		local tier
		if C_TradeSkillUI.GetItemReagentQualityByItemInfo then
			tier = C_TradeSkillUI.GetItemReagentQualityByItemInfo(id)
		end
		if (not tier or tier == 0) and C_TradeSkillUI.GetItemCraftedQualityByItemInfo then
			tier = C_TradeSkillUI.GetItemCraftedQualityByItemInfo(id)
		end
		return (type(tier) == "number" and tier > 0) and tier or 0
	end

	local function buildSearchIndex()
		local index, seen = {}, {}
		local getName = C_Item and C_Item.GetItemNameByID

		local function addEntry(id, name)
			if not (type(id) == "number" and id > 0) or seen[id] then return end
			if not (type(name) == "string" and name ~= "" and name ~= "?") then
				name = getName and getName(id) or nil
			end
			if not (type(name) == "string" and name ~= "" and name ~= "?") then return end
			seen[id] = true
			index[#index + 1] = {
				itemID = id,
				name = name,
				nameLower = name:lower(),
				tier = itemRankTier(id),
			}
		end

		local function addKey(key)
			if type(key) == "number" then
				addEntry(key)
			elseif type(key) == "string" then
				local id = tonumber(key:match("^(%d+)"))
				if id then addEntry(id) end
			end
		end

		-- 1) Live session name cache from Offline AH (PriceBrowser)
		if ns.PriceBrowser and ns.PriceBrowser.CachedNames then
			local cached = ns.PriceBrowser.CachedNames()
			if type(cached) == "table" then
				for id, name in pairs(cached) do addEntry(id, name) end
			end
		end

		-- 2) Persisted browserNames (both packed locale string "id=q:name;..." and legacy/test [id]=name map)
		local bNames = ns.db and ns.db.browserNames
		if type(bNames) == "table" then
			local locale = (GetLocale and GetLocale()) or "enUS"
			local packed = bNames[locale]
			if type(packed) == "string" and packed ~= "" then
				for idText, _, name in packed:gmatch("(%d+)=(%-?%d+):([^;]+)") do
					addEntry(tonumber(idText), name)
				end
			end
			for k, v in pairs(bNames) do
				if type(k) == "number" and type(v) == "string" then
					addEntry(k, v)
				end
			end
		end

		-- 3) Craftonomics PriceScan realm entries (full scan — no truncation!)
		if ns.PriceScan and ns.PriceScan.Entries then
			local prices = ns.PriceScan.Entries(false)
			if type(prices) == "table" then
				for key in pairs(prices) do addKey(key) end
			end
		end

		-- 4) Auctionator scanned realm DB
		if Auctionator and Auctionator.Database and type(Auctionator.Database.db) == "table" then
			for key in pairs(Auctionator.Database.db) do addKey(key) end
		end

		-- 5) Scanned profession recipes (outputs + all reagent ranks)
		if ns.Scans and ns.Scans.Mine then
			for _, rec in ipairs(ns.Scans.Mine() or {}) do
				if type(rec) == "table" then
					for _, out in ipairs(rec.outputs or {}) do
						if out and out.itemID then addEntry(out.itemID) end
					end
					for _, slot in ipairs(rec.others or {}) do
						for _, id in ipairs(slot.itemIDs or {}) do addEntry(id) end
					end
					for _, slot in ipairs(rec.qualities or {}) do
						for _, id in ipairs(slot.itemIDs or {}) do addEntry(id) end
					end
				end
			end
		end

		-- 6) Static recipe catalogs & vendor items
		if type(ns.VENDOR_PRICES) == "table" then
			for id in pairs(ns.VENDOR_PRICES) do addEntry(id) end
		end
		if type(ns.RECIPE_META) == "table" then
			for _, meta in pairs(ns.RECIPE_META) do
				if type(meta) == "table" and type(meta.itemID) == "number" then addEntry(meta.itemID) end
			end
		end
		if type(ns.RETAIL_RECIPES) == "table" then
			for _, rec in pairs(ns.RETAIL_RECIPES) do
				if type(rec) == "table" then
					if rec.o then addEntry(rec.o) end
					for _, r in ipairs(rec.r or {}) do
						if type(r) == "table" and r[1] then addEntry(r[1]) end
					end
				end
			end
		end
		if type(ns.ALL_RECIPES) == "table" then
			for _, rec in pairs(ns.ALL_RECIPES) do
				if type(rec) == "table" then
					if rec.o then addEntry(rec.o) end
					for _, r in ipairs(rec.r or {}) do
						if type(r) == "table" and r[1] then addEntry(r[1]) end
					end
				end
			end
		end

		-- 7) Items already on any regular or permanent shopping list
		for _, items in pairs(ns.db and ns.db.ownLists or {}) do
			for id in pairs(items) do addEntry(id) end
		end
		for _, plist in ipairs(Shopping.PermanentLists()) do
			for _, item in ipairs(plist.items) do addEntry(item.itemID) end
		end

		return index
	end

	function Shopping.InvalidateItemSearchIndex()
		searchIndex = nil
		searchIndexAt = 0
	end

	-- Searches known cached items for autocomplete matches when adding to a
	-- permanent list. Supports item links, numeric itemIDs, and multi-word
	-- token matching, returning all quality ranks sorted cleanly.
	function Shopping.SearchItemMatches(query, limit)
		query = trim(query)
		limit = limit or 100
		if query == "" then return {} end
		local linkID = tonumber(query:match("|Hitem:(%d+)")) or tonumber(query:match("^item:(%d+)$")) or tonumber(query:match("^(%d+)$"))
		if linkID and linkID > 0 then
			local name = (ns.Format and ns.Format.ItemName and ns.Format.ItemName(linkID))
				or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(linkID))
				or format("Item #%d", linkID)
			return { { itemID = linkID, name = name, tier = itemRankTier(linkID), exact = true, prefix = true } }
		end

		local now = GetTime and GetTime() or 0
		if not searchIndex or (now - searchIndexAt) > SEARCH_INDEX_TTL then
			searchIndex = buildSearchIndex()
			searchIndexAt = now
		end

		local lower = query:lower()
		local tokens = {}
		for tok in lower:gmatch("%S+") do tokens[#tokens + 1] = tok end
		if #tokens == 0 then return {} end

		local results, seen = {}, {}
		local function addMatch(id, name, nl, tier)
			if not (id and id > 0) or seen[id] then return end
			seen[id] = true
			results[#results + 1] = {
				itemID = id,
				name = name,
				nameLower = nl,
				tier = tier or 0,
				exact = nl == lower,
				prefix = nl:sub(1, #lower) == lower,
			}
		end

		-- Exact lookup via GetItemInfo in case the client knows an item not yet in our index.
		if C_Item and C_Item.GetItemInfo then
			local ok, infoName, infoLink = pcall(C_Item.GetItemInfo, query)
			if ok and infoLink and type(infoName) == "string" and infoName ~= "" then
				local id = tonumber(infoLink:match("item:(%d+)"))
				if id then addMatch(id, infoName, infoName:lower(), itemRankTier(id)) end
			end
		end

		local nTokens = #tokens
		for i = 1, #searchIndex do
			local e = searchIndex[i]
			local nl = e.nameLower
			local ok = true
			for t = 1, nTokens do
				if not nl:find(tokens[t], 1, true) then
					ok = false
					break
				end
			end
			if ok then
				-- Refresh tier lazily if 0 (in case C_TradeSkillUI loaded after index build)
				local tier = e.tier
				if tier == 0 and ns.QUALITY_CRAFTING then
					tier = itemRankTier(e.itemID)
					e.tier = tier
				end
				addMatch(e.itemID, e.name, nl, tier)
			end
		end

		table.sort(results, function(a, b)
			if a.exact ~= b.exact then return a.exact end
			if a.prefix ~= b.prefix then return a.prefix end
			if #a.name ~= #b.name then return #a.name < #b.name end
			if a.nameLower ~= b.nameLower then return a.nameLower < b.nameLower end
			if a.tier ~= b.tier then return a.tier < b.tier end
			return a.itemID < b.itemID
		end)
		if #results > limit then
			local trimmed = {}
			for i = 1, limit do trimmed[i] = results[i] end
			return trimmed
		end
		return results
	end

	-- Resolves a Shift-clicked item link, numeric itemID, or item name into an itemID.
	function Shopping.ResolveItemInput(text)
		text = trim(text)
		if text == "" then return nil end
		local id = tonumber(text:match("|Hitem:(%d+)")) or tonumber(text:match("^item:(%d+)$")) or tonumber(text:match("^(%d+)$"))
		if id and id > 0 then return id end
		local matches = Shopping.SearchItemMatches(text, 2)
		if matches[1] and (matches[1].exact or #matches == 1) then
			return matches[1].itemID
		end
		return matches[1] and matches[1].itemID or nil
	end
end

---------------------------------------------------------------------------
-- Lists from before the rename
---------------------------------------------------------------------------
-- Up to 1.18 the lists were named "Craft Profit - Snir - Blacksmithing", or just
-- "Craft Profit" (the addon's name until 4.8). Each login moves every old list,
-- any character's, onto today's name, adding up amounts the new list already
-- has, and takes its check-off tracking along.

local OLD_LIST = "Craft Profit"

local function newListName(oldName)
	if oldName == OLD_LIST then return ns.SHOPPING_LIST end
	local prefix = OLD_LIST .. " - "
	if oldName:sub(1, #prefix) == prefix then return oldName:sub(#prefix + 1) end
end

-- Auctionator's API can neither list nor delete lists, so this uses its list
-- manager. Nil when that's changed.
local function listManager()
	local manager = Auctionator.Shopping and Auctionator.Shopping.ListManager
	if manager and manager.GetCount and manager.GetByIndex and manager.Delete then return manager end
end

-- The names of all of Auctionator's shopping lists.
local function allListNames()
	local names, manager = {}, listManager()
	if not manager then return names end
	local ok, count = pcall(manager.GetCount, manager)
	for index = 1, ok and count or 0 do
		local listOK, list = pcall(manager.GetByIndex, manager, index)
		local name = listOK and list and list.GetName and list:GetName()
		if type(name) == "string" then names[#names + 1] = name end
	end
	return names
end

-- Deletes the list, or empties it when Auctionator's list manager has changed.
-- Returns whether it's gone.
local function deleteList(api, listName)
	local manager = listManager()
	if manager and pcall(manager.Delete, manager, listName) then return true end
	pcall(api.CreateShoppingList, ADDON_NAME, listName, {})
	return false
end

-- Returns whether the old list is gone.
local function moveList(api, oldName, newName)
	local searchStrings = call(api.GetShoppingListItems, oldName)
	if searchStrings then
		if #searchStrings > 0 then
			local lines, byKey = readList(api, newName)
			for _, searchString in ipairs(searchStrings) do
				local term = call(api.ConvertFromSearchString, searchString)
				local line = type(term) == "table" and type(term.searchString) == "string" and byKey[termKey(term)]
				if not line then
					lines[#lines + 1] = { text = searchString }
				elseif line.term.quantity and term.quantity then
					line.term.quantity = line.term.quantity + term.quantity
					line.text = nil -- rebuilt with the new amount
				end
			end
			if not writeList(api, newName, lines) then return false end
		end
	end
	local tracked = ns.db.listItems[oldName]
	if tracked then
		local into = ns.db.listItems[newName] or {}
		for itemID, item in pairs(tracked) do into[itemID] = into[itemID] or item end
		ns.db.listItems[newName] = into
		ns.db.listItems[oldName] = nil
	end
	return searchStrings ~= nil and deleteList(api, oldName)
end

local function moveOldLists()
	local api = auctionatorAPI()
	if not (api and ns.db) then return end
	local oldNames, seen = {}, {}
	local function add(name)
		if not seen[name] and newListName(name) then
			seen[name] = true
			oldNames[#oldNames + 1] = name
		end
	end
	for _, name in ipairs(allListNames()) do add(name) end
	for name in pairs(ns.db.listItems) do add(name) end
	local moved = 0
	for _, oldName in ipairs(oldNames) do
		if moveList(api, oldName, newListName(oldName)) then moved = moved + 1 end
	end
	if moved > 0 then
		say(format("Renamed %d Auctionator shopping %s: \"%s\" is no longer part of the name.",
			moved, moved == 1 and "list" or "lists", OLD_LIST))
	end
end

local function mergeListSources(target, oldName, newName)
	local lists = ns.db and ns.db.listSources and ns.db.listSources[target]
	local old = lists and lists[oldName]
	if not old then return end
	local into = lists[newName]
	if not into then
		lists[newName] = old
	else
		for source, items in pairs(old) do
			if not into[source] then
				into[source] = items
			else
				for itemID, qty in pairs(items) do
					into[source][itemID] = (into[source][itemID] or 0) + qty
				end
			end
		end
	end
	lists[oldName] = nil
end

local function moveOwnList(oldName, newName)
	local old = ns.db.ownLists and ns.db.ownLists[oldName]
	if not old then return false end
	local into = ns.db.ownLists[newName]
	if not into then
		ns.db.ownLists[newName] = old
	else
		for itemID, qty in pairs(old) do
			into[itemID] = (into[itemID] or 0) + qty
		end
	end
	ns.db.ownLists[oldName] = nil
	mergeListSources("own", oldName, newName)
	local credits = ns.db.shoppingMailCredit and ns.db.shoppingMailCredit[oldName]
	if credits then
		local dst = ns.db.shoppingMailCredit[newName] or {}
		for itemID, entry in pairs(credits) do
			if not dst[itemID] then
				dst[itemID] = entry
			else
				dst[itemID].qty = (dst[itemID].qty or 0) + (entry.qty or 0)
			end
		end
		ns.db.shoppingMailCredit[newName] = dst
		ns.db.shoppingMailCredit[oldName] = nil
	end
	return true
end

-- Older versions named WoW Forever shopping lists with the first name only
-- ("Arch - Engineering"), colliding characters that share a first name. On
-- login, move any first-name-only list for this character's own professions
-- onto the full "First Last - Profession" name.
local function moveForeverLists()
	if ns.QUALITY_CRAFTING or not (ns.db and ns.db.listPerCharacter and ns.db.listPerProfession) then return end
	local first = UnitName and UnitName("player")
	local full = playerName()
	if not (first and first ~= "" and full and full ~= first) then return end
	if not (GetProfessions and GetProfessionInfo) then return end

	local api = auctionatorAPI()
	local auctExisting
	if api then
		auctExisting = {}
		for _, name in ipairs(allListNames()) do auctExisting[name] = true end
	end

	local ownMoved = false
	for _, prof in ipairs(characterProfessions()) do
		local oldName = first .. " - " .. prof
		local newName = full .. " - " .. prof
		if moveOwnList(oldName, newName) then ownMoved = true end
		if api and (auctExisting[oldName] or (ns.db.listItems and ns.db.listItems[oldName])) then
			moveList(api, oldName, newName)
			mergeListSources("auctionator", oldName, newName)
		end
	end
	if ownMoved then ownChanged() end
end

local function cacheItemSearchResults(itemKey)
	if not (itemKey and C_AuctionHouse and C_AuctionHouse.GetNumItemSearchResults and C_AuctionHouse.GetItemSearchResultInfo) then return end
	local okCount, count = pcall(C_AuctionHouse.GetNumItemSearchResults, itemKey)
	if not (okCount and count and count > 0) then return end
	for i = 1, count do
		local okInfo, info = pcall(C_AuctionHouse.GetItemSearchResultInfo, itemKey, i)
		if okInfo and info and info.auctionID then
			local link = info.itemLink
			local itemID = (link and C_Item and C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(link))
				or (info.itemKey and info.itemKey.itemID)
				or itemKey.itemID
			if itemID then
				-- Non-commodity PlaceBid always buys one auction; info.quantity on
				-- ItemSearchResultInfo is how many identical listings are grouped at
				-- this buyout price.
				itemSearchAuctions[info.auctionID] = {
					itemID = itemID,
					qty = 1,
					buyout = info.buyoutAmount,
				}
			end
		end
	end
end

local function dropPendingBuyout(auctionID)
	if not auctionID then return end
	for i = #pendingBuyouts, 1, -1 do
		if pendingBuyouts[i].auctionID == auctionID then
			table.remove(pendingBuyouts, i)
		end
	end
end

local function popPendingBuyout(itemName)
	local now = GetTime()
	for i = #pendingBuyouts, 1, -1 do
		if (now - (pendingBuyouts[i].at or 0)) > 10 then
			table.remove(pendingBuyouts, i)
		end
	end
	if #pendingBuyouts == 0 then return nil end
	if type(itemName) == "string" and itemName ~= "" then
		local needle = itemName:lower()
		for i, entry in ipairs(pendingBuyouts) do
			local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(entry.itemID)
			if name and name:lower() == needle then
				return table.remove(pendingBuyouts, i)
			end
		end
	end
	return table.remove(pendingBuyouts, 1)
end

if C_AuctionHouse and hooksecurefunc then
	if C_AuctionHouse.StartCommoditiesPurchase then
		hooksecurefunc(C_AuctionHouse, "StartCommoditiesPurchase", function(itemID, qty)
			pendingCommodity = { itemID = itemID, qty = math.max(tonumber(qty) or 1, 1) }
		end)
	end
	if C_AuctionHouse.ConfirmCommoditiesPurchase then
		hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, qty)
			pendingCommodity = { itemID = itemID, qty = math.max(tonumber(qty) or 1, 1) }
		end)
	end
	if C_AuctionHouse.PlaceBid then
		hooksecurefunc(C_AuctionHouse, "PlaceBid", function(auctionID, amount)
			if not auctionID then return end
			local ok, info = pcall(C_AuctionHouse.GetAuctionInfoByID, auctionID)
			local link = ok and info and info.itemLink
			local itemID = (link and C_Item and C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(link))
				or (ok and info and info.itemKey and info.itemKey.itemID)
			local buyout = ok and info and info.buyoutAmount
			local cached = itemSearchAuctions[auctionID]
			if cached then
				itemID = itemID or cached.itemID
				buyout = buyout or cached.buyout
			end
			-- PlaceBid buys one single non-commodity auction; stackable items
			-- are commodities bought via StartCommoditiesPurchase.
			if itemID then
				local entry = { auctionID = auctionID, itemID = itemID, qty = 1, at = GetTime() }
				pendingBids[auctionID] = entry
				if not buyout or not amount or amount >= buyout then
					dropPendingBuyout(auctionID)
					pendingBuyouts[#pendingBuyouts + 1] = entry
				end
			end
		end)
	end
end

local function recordMerchantPurchase(index, qty)
	if not (ns.db and ns.db.checkOff and index) then return end
	local link = GetMerchantItemLink and GetMerchantItemLink(index)
	local itemID = (link and C_Item and C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(link))
		or (_G.GetMerchantItemID and _G.GetMerchantItemID(index))
		or pendingMerchantItemID
	if not itemID then return end
	local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(index)
	local stack = math.max((info and info.stackCount) or 1, 1)
	local bought = (type(qty) == "number" and qty > 0) and math.floor(qty) or stack
	local now = GetTime()
	local cur = countForCheckOff(itemID)
	local listName = (pendingMerchantItemID == itemID) and pendingMerchantList or nil
	local entry = pendingMerchant[itemID]
	if not entry or (now - (entry.at or 0)) > MERCHANT_PENDING_TTL then
		pendingMerchant[itemID] = {
			before = cur,
			expected = bought,
			at = now,
			listName = listName,
		}
	else
		entry.before = math.min(entry.before or cur, cur)
		entry.expected = (entry.expected or 0) + bought
		entry.at = now
		if listName then entry.listName = listName end
	end
end

local function ensureMerchantHook()
	if merchantHooked or not (hooksecurefunc and _G.BuyMerchantItem) then return end
	merchantHooked = true
	hooksecurefunc("BuyMerchantItem", recordMerchantPurchase)
end
ensureMerchantHook()

-- Called by ShoppingList.lua right before clicking a row's BuyMerchantItem so
-- the clicked list is checked off first when multiple lists want the same item.
function Shopping.NoteMerchantBuy(listName, itemID)
	ensureMerchantHook()
	pendingMerchantList = listName
	pendingMerchantItemID = itemID
end

local counter = CreateFrame("Frame")
counter:RegisterEvent("PLAYER_ENTERING_WORLD")
counter:RegisterEvent("BAG_UPDATE_DELAYED")
counter:RegisterEvent("MERCHANT_SHOW")
counter:RegisterEvent("MAIL_SHOW")
counter:RegisterEvent("MAIL_CLOSED")
counter:RegisterEvent("COMMODITY_PURCHASE_SUCCEEDED")
counter:RegisterEvent("COMMODITY_PURCHASE_FAILED")
counter:RegisterEvent("AUCTION_HOUSE_PURCHASE_COMPLETED")
counter:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
counter:RegisterEvent("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION")
counter:SetScript("OnEvent", function(_, event, arg1, arg2)
	if event == "MERCHANT_SHOW" then
		ensureMerchantHook()
		return
	elseif event == "MAIL_SHOW" then
		atMailbox = true
		wipe(pendingMerchant)
		seedMailCreditCounts()
		return
	elseif event == "MAIL_CLOSED" then
		atMailbox = false
		mailboxUntil = GetTime() + MAIL_GRACE_SECONDS
		return
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
		cacheItemSearchResults(arg1)
		return
	elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
		local bought = pendingCommodity
		pendingCommodity = nil
		if bought then checkOffPurchased(bought.itemID, bought.qty) end
		return
	elseif event == "COMMODITY_PURCHASE_FAILED" then
		pendingCommodity = nil
		return
	elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
		local bid = arg1 and pendingBids[arg1]
		if arg1 then pendingBids[arg1] = nil end
		dropPendingBuyout(arg1)
		if bid then checkOffPurchased(bid.itemID, bid.qty) end
		return
	elseif event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
		local wonEnum = Enum and Enum.AuctionHouseNotification and Enum.AuctionHouseNotification.AuctionWon
		if wonEnum and arg1 == wonEnum then
			local bought = popPendingBuyout(arg2)
			if bought then
				if bought.auctionID then pendingBids[bought.auctionID] = nil end
				checkOffPurchased(bought.itemID, bought.qty)
			end
		end
		return
	elseif event == "PLAYER_ENTERING_WORLD" then
		if arg1 or arg2 then
			moveOldLists()
			moveForeverLists()
			if ns.db then pruneSources() end
			pruneMailCredits()
		end
		settledAt = GetTime() + SETTLE_SECONDS
		C_Timer.After(SETTLE_SECONDS, function() checkOff(true) end)
	end
	checkOff()
	if event == "BAG_UPDATE_DELAYED" and not ns.Model.CRAFTS_FROM_BANK and ns.ShoppingList and ns.ShoppingList.IsShown and ns.ShoppingList.IsShown() then
		ns.ShoppingList.Refresh()
	end
end)

-- Sorts the missing materials into auction house, vendor, can't-buy and bank
-- once their item info has loaded, then calls andThen(auction, vendor, bound,
-- bank), each a list of { itemID, name, link, tier, qty }.
local function sortMissing(missing, andThen)
	local container = ContinuableContainer:Create()
	for _, material in ipairs(missing) do
		container:AddContinuable(Item:CreateFromItemID(material.itemID))
	end
	container:ContinueOnLoad(function()
		local auction, vendor, bound, bank = {}, {}, {}, {}
		for _, material in ipairs(missing) do
			local name, link, _, _, _, _, _, _, _, _, _, _, _, bindType = C_Item.GetItemInfo(material.itemID)
			local tier = C_TradeSkillUI.GetItemReagentQualityByItemInfo(material.itemID)
			if name then
				local inBank = (not ns.Model.CRAFTS_FROM_BANK) and select(2, ns.Model.InBags(material.itemID)) or 0
				local bankQty = math.min(inBank, material.qty)
				local buyQty = material.qty - bankQty
				local tierVal = tier and tier > 0 and tier or nil
				if bankQty > 0 then
					bank[#bank + 1] = {
						itemID = material.itemID, name = name, link = link or name, qty = bankQty, tier = tierVal,
					}
				end
				if buyQty > 0 then
					local item = {
						itemID = material.itemID, name = name, link = link or name, qty = buyQty, tier = tierVal,
					}
					if ns.Prices.BuysAtVendor(material.itemID) then
						vendor[#vendor + 1] = item
					elseif bindType and not TRADEABLE[bindType] then
						bound[#bound + 1] = item
					else
						auction[#auction + 1] = item
					end
				end
			end
		end
		andThen(auction, vendor, bound, bank)
	end)
end

-- One missing material in a tooltip, with bank / vendor tags and a warning
-- under it when it's bought on the auction house but a vendor sells it for less.
function Shopping.AddMissingLine(tip, itemID, qty)
	local line = ns.Format.Item(itemID, qty)
	local inBank = (not ns.Model.CRAFTS_FROM_BANK) and select(2, ns.Model.InBags(itemID)) or 0
	local bankQty = math.min(inBank, qty)
	local buyQty = qty - bankQty
	local vendor = buyQty > 0 and ns.Prices.BuysAtVendor(itemID)
	local tags = {}
	if bankQty > 0 then
		tags[#tags + 1] = buyQty > 0 and (BANK_ICON .. " " .. ns.Color("muted", format("(%d in bank)", bankQty))) or BANK_ICON
	end
	if vendor then tags[#tags + 1] = VENDOR_ICON end
	if #tags > 0 then line = line .. "  " .. table.concat(tags, " ") end
	tip:AddLine(line, 1, 1, 1)
	if buyQty > 0 then
		local atVendor, onAH = ns.Prices.VendorCheaper(itemID)
		if atVendor then
			tip:AddLine(ns.Color("warning", format("   Cheaper at a vendor: %s (auction house %s)",
				ns.Format.Money(atVendor), ns.Format.Money(onAH))))
		end
	end
end

-- The materials no auction house search covers, listed in chat. With "Buy vendor
-- items on the auction house" on, also the ones on the list that a vendor sells
-- for less.
local function sayUnbuyable(vendor, bound, auction, bank)
	if bank and #bank > 0 then say("Take from your bank: " .. itemList(bank) .. ".") end
	if #vendor > 0 then say("Buy from a vendor: " .. itemList(vendor) .. ".") end
	if #bound > 0 then say("Not on the auction house (soulbound): " .. itemList(bound) .. ".") end
	local cheaper = {}
	for _, item in ipairs(auction or {}) do
		local atVendor, onAH = ns.Prices.VendorCheaper(item.itemID)
		if atVendor then
			cheaper[#cheaper + 1] = format("%s (%s at a vendor, %s on the auction house)", item.link,
				ns.Format.Money(atVendor), ns.Format.Money(onAH))
		end
	end
	if #cheaper > 0 then say(ns.Color("warning", "Cheaper at a vendor: ") .. table.concat(cheaper, ", ") .. ".") end
end

-- Adds the auction house materials to the list.
-- `forText` says what they're for in chat: "5 crafts", "3 patron orders".
-- `adds` says who asked for them (see hold).
local function sendToAuctionator(api, missing, forText, listName, adds)
	sortMissing(missing, function(auction, vendor, bound, bank)
		if #auction > 0 then
			if addToList(api, auction, listName) then
				track(listName, auction)
				hold("auctionator", listName, adds, auction)
				notifyQueue()
				say(format("Added to Auctionator's \"%s\" shopping list, for %s: %s.",
					listName, forText, itemList(auction)))
			else
				say(ns.Color("warning", "Auctionator couldn't update the shopping list."))
			end
		end
		sayUnbuyable(vendor, bound, auction, bank)
	end)
end

-- Combines items from auction, vendor and bank buckets by itemID in order.
local function mergeListItems(...)
	local merged, byID = {}, {}
	for i = 1, select("#", ...) do
		for _, item in ipairs(select(i, ...) or {}) do
			local entry = byID[item.itemID]
			if not entry then
				entry = { itemID = item.itemID, link = item.link, qty = 0 }
				byID[item.itemID] = entry
				merged[#merged + 1] = entry
			end
			entry.qty = entry.qty + item.qty
		end
	end
	return merged
end

-- Adds AH, vendor and bank materials to Craftonomics' own list, leaving only
-- unowned soulbound items and cheaper-at-vendor notes for chat.
local function sendToOwn(missing, forText, listName, adds)
	sortMissing(missing, function(auction, vendor, bound, bank)
		local toList = mergeListItems(auction, vendor, bank)
		if #toList > 0 then
			addToOwn(listName, toList)
			hold("own", listName, adds, toList)
			say(format("Added to the \"%s\" shopping list, for %s: %s.", listName, forText, itemList(toList)))
			ns.ShoppingList.Added()
		end
		sayUnbuyable({}, bound, auction, {})
	end)
end

-- The popup with a TSM search to copy. It can't be edited, so a stray key
-- doesn't break it.
StaticPopupDialogs.CRAFTONOMICS_TSM_SEARCH = {
	text = "TSM search for %s\n\nPress Ctrl+C to copy it, then paste it into the search box on TSM's Shopping tab.",
	button1 = CLOSE,
	hasEditBox = true,
	editBoxWidth = 320,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	OnShow = function(self, data)
		local editBox = self.GetEditBox and self:GetEditBox() or self.editBox
		editBox:SetMaxLetters(0)
		editBox:SetText(data or self.data or "")
		editBox:HighlightText()
		editBox:SetFocus()
	end,
	EditBoxOnTextChanged = function(editBox, data)
		local search = data or editBox:GetParent().data
		if search and editBox:GetText() ~= search then
			editBox:SetText(search)
			editBox:HighlightText()
		end
	end,
	EditBoxOnEnterPressed = function(editBox) editBox:GetParent():Hide() end,
	EditBoxOnEscapePressed = function(editBox) editBox:GetParent():Hide() end,
}

-- Shows a TSM Shopping search for the auction house materials. Each rank of a
-- material is its own item, so "i:<itemID>" buys exactly that rank, and "/x<qty>"
-- stops at the amount needed; ";" puts several in one search.
local function copyTSMSearch(missing, forText)
	sortMissing(missing, function(auction, vendor, bound, bank)
		if #auction > 0 then
			local parts = {}
			for _, item in ipairs(auction) do parts[#parts + 1] = format("i:%d/x%d", item.itemID, item.qty) end
			say(format("TSM search for %s: %s.", forText, itemList(auction)))
			StaticPopup_Show("CRAFTONOMICS_TSM_SEARCH", forText, nil, table.concat(parts, ";"))
		end
		sayUnbuyable(vendor, bound, auction, bank)
	end)
end

-- Empties the shopping list (see listsToClear): Craftonomics' own when that's
-- where materials go, else Auctionator's. Auctionator's API can't delete a list,
-- so an empty one is left behind; the next add fills it again.
function Shopping.Clear(listName)
	if Shopping.ListTarget() == "own" then return clearOwn(listsToClear(listName)) end
	local api = auctionatorAPI()
	if not api then
		say(ns.Color("warning", "Auctionator is not loaded."))
		return
	end
	local names, cleared, failed = listsToClear(listName), {}, false
	for _, name in ipairs(names) do
		local items = call(api.GetShoppingListItems, name)
		if items and #items > 0 then
			if pcall(api.CreateShoppingList, ADDON_NAME, name, {}) then
				cleared[#cleared + 1] = format("\"%s\"", name)
				forgetList(name)
				forgetSources("auctionator", name)
			else
				failed = true
			end
		else
			forgetList(name)
			forgetSources("auctionator", name)
		end
	end
	if failed then say(ns.Color("warning", "Auctionator couldn't clear the shopping list.")) end
	if #cleared > 0 then
		notifyQueue()
		say(format("Cleared Auctionator's %s shopping list%s.", table.concat(cleared, ", "), #cleared > 1 and "s" or ""))
	elseif not failed then
		say(#names > 1 and "Your Craftonomics shopping lists are already empty."
			or format("Auctionator's \"%s\" shopping list is already empty.", names[1]))
	end
end

---------------------------------------------------------------------------
-- The button
---------------------------------------------------------------------------

-- Craft counts the menu always offers.
local PRESET_CRAFTS = { 1, 5, 10 }
local MAX_CRAFTS = 999
Shopping.MAX_CRAFTS = MAX_CRAFTS

-- The last count typed into "Other amount...", offered in the menu until you
-- log out or /reload.
local customCrafts

-- "1 craft", "5 crafts".
function Shopping.CraftsText(crafts)
	return format("%d craft%s", crafts, crafts == 1 and "" or "s")
end

-- How many items a missing list adds up to.
function Shopping.Total(missing)
	local total = 0
	for _, material in ipairs(missing) do total = total + material.qty end
	return total
end

-- Whether materials go to a list that keeps them, Auctionator's or Craft
-- Profit's own, and not to a TSM search: a list can be cleared (Ctrl-click on the
-- button), and what was added can be taken back off.
function Shopping.CanClear()
	local target = Shopping.ListTarget()
	return target == "auctionator" or target == "own"
end

Shopping.Say = say

-- Adds missing materials to the shopping list. `parts` is a list of { source,
-- missing }: what one recipe or order is missing ({ { itemID, qty } ... }). Each
-- adds only what it hasn't put on the list yet (see Shopping.ToAdd); without a
-- source, everything.
-- `forText` says what they're for in chat: "5 crafts", "3 patron orders".
-- `listName` defaults to the current list.
function Shopping.AddParts(parts, forText, listName)
	local missing = 0
	for _, part in ipairs(parts) do missing = missing + #part.missing end
	if missing == 0 then
		say(format("Nothing missing for %s.", forText))
		return
	end
	local target = Shopping.ListTarget()
	if not target then
		say(ns.Color("warning", "The shopping list is turned off in the options."))
		return
	end
	-- Picked now: the window may close before the items load.
	listName = listName or Shopping.ListName()
	local adds, toAdd, byItem = {}, {}, {}
	for i, part in ipairs(parts) do
		local rest = part.covered and Shopping.ToAddCovered(part.missing, listName, part.covered)
			or Shopping.ToAdd(part.missing, listName, part.source)
		adds[i] = { source = part.source, rest = rest }
		for _, material in ipairs(adds[i].rest) do
			local entry = byItem[material.itemID]
			if not entry then
				entry = { itemID = material.itemID, qty = 0 }
				byItem[material.itemID] = entry
				toAdd[#toAdd + 1] = entry
			end
			entry.qty = entry.qty + material.qty
		end
	end
	if #toAdd == 0 then
		local phrase = Shopping.ListPhrase(listName):gsub("^%l", string.upper)
		say(format("%s already has what's missing for %s.", phrase, forText))
	elseif target == "tsm" then
		copyTSMSearch(toAdd, forText)
	elseif target == "auctionator" then
		sendToAuctionator(auctionatorAPI(), toAdd, forText, listName, adds)
	else
		sendToOwn(toAdd, forText, listName, adds)
	end
end

-- The same for one list of missing materials. `source` is the recipe or order
-- they're for (Shopping.RecipeSource, Shopping.OrderSource).
function Shopping.AddMissing(missing, forText, listName, source)
	Shopping.AddParts({ { source = source, missing = missing } }, forText, listName)
end

-- Takes materials ({ { itemID, qty } ... }) back off the shopping list: what
-- `source` has on it, or `missing` when that's nothing.
-- `forText` says what they were for in chat.
function Shopping.RemoveMissing(missing, forText, source)
	local target, listName = keptTarget(), Shopping.ListName()
	missing = source and target and heldBy(target, listName, source) or missing
	if target == "own" then
		local removed = removeFromOwn(listName, missing)
		if source then release(target, listName, source, removed) end
		if #removed == 0 then
			say(format("Nothing on the shopping list for %s.", forText))
		else
			say(format("Removed from the \"%s\" shopping list, for %s: %s.", listName, forText, itemList(removed)))
		end
		return
	end
	local api = auctionatorAPI()
	if not api then
		say(ns.Color("warning", "Auctionator is not loaded."))
		return
	end
	local container = ContinuableContainer:Create()
	for _, material in ipairs(missing) do
		container:AddContinuable(Item:CreateFromItemID(material.itemID))
	end
	container:ContinueOnLoad(function()
		local items = {}
		for _, material in ipairs(missing) do
			local name, link = C_Item.GetItemInfo(material.itemID)
			if name then
				local tier = C_TradeSkillUI.GetItemReagentQualityByItemInfo(material.itemID)
				items[#items + 1] = { itemID = material.itemID, name = name, link = link or name, qty = material.qty,
					tier = tier and tier > 0 and tier or nil }
			end
		end
		local removed = removeFromList(api, items, listName)
		if removed and source then release("auctionator", listName, source, removed) end
		if removed and #removed > 0 then notifyQueue() end
		if not removed then
			say(ns.Color("warning", "Auctionator couldn't update the shopping list."))
		elseif #removed == 0 then
			say(format("Nothing on the shopping list for %s.", forText))
		else
			say(format("Removed from Auctionator's \"%s\" shopping list, for %s: %s.",
				listName, forText, itemList(removed)))
		end
	end)
end

local function addForCrafts(model, crafts)
	Shopping.AddMissing(model.missingFor(crafts), Shopping.CraftsText(crafts), model.listName, model.listSource)
end

-- The typed count from "Other amount...", remembered for the menu.
local function acceptCustom(text, model)
	local crafts = tonumber(text)
	if not crafts or crafts < 1 then return end
	crafts = math.min(math.floor(crafts), MAX_CRAFTS)
	customCrafts = crafts
	addForCrafts(model, crafts)
end

-- The popup's edit box (its name changed between game versions).
local function popupEditBox(popup)
	return popup.GetEditBox and popup:GetEditBox() or popup.editBox
end

-- "Other amount...": asks for a number of crafts.
StaticPopupDialogs.CRAFTONOMICS_CRAFTS = {
	text = "Buy materials for how many crafts?",
	button1 = OKAY,
	button2 = CANCEL,
	hasEditBox = true,
	maxLetters = #tostring(MAX_CRAFTS),
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	OnShow = function(self)
		local editBox = popupEditBox(self)
		editBox:SetNumeric(true)
		editBox:SetText(tostring(customCrafts or ""))
		editBox:HighlightText()
	end,
	OnAccept = function(self, model)
		acceptCustom(popupEditBox(self):GetText(), model)
	end,
	EditBoxOnEnterPressed = function(editBox, model)
		acceptCustom(editBox:GetText(), model)
		editBox:GetParent():Hide()
	end,
	EditBoxOnEscapePressed = function(editBox)
		editBox:GetParent():Hide()
	end,
}

-- The menu a click on the button opens.
-- The menu of craft counts for `model`, added to `root`: a menu or a submenu.
function Shopping.AddCraftCounts(root, model)
	local tsm = Shopping.ListTarget() == "tsm"
	root:CreateTitle(tsm and "Copy a TSM search" or format("Add to \"%s\" list", model.listName or Shopping.ListName()))

	local counts = { unpack(PRESET_CRAFTS) }
	if customCrafts and not tContains(counts, customCrafts) then
		counts[#counts + 1] = customCrafts
		table.sort(counts)
	end
	for _, crafts in ipairs(counts) do
		-- What a click would add: less than what's missing once this recipe has
		-- materials on the list.
		local missing = model.missingFor(crafts)
		local total = Shopping.Total(missing)
		local more = Shopping.Total(Shopping.ToAdd(missing, model.listName, model.listSource))
		local note = total == 0 and "(nothing missing)" or more == 0 and "(on the list)"
			or more < total and format("(%d more)", more) or format("(%d missing)", total)
		local button = root:CreateButton(format("For %s %s", Shopping.CraftsText(crafts), ns.Color("muted", note)),
			function() addForCrafts(model, crafts) end)
		button:SetEnabled(more > 0)
	end
	root:CreateButton("Other amount...", function() StaticPopup_Show("CRAFTONOMICS_CRAFTS", nil, nil, model) end)

	if not tsm then
		root:CreateDivider()
		if Shopping.ListTarget() == "own" then root:CreateButton("Show shopping list", ns.ShoppingList.Show) end
		root:CreateButton("Clear shopping list", function() Shopping.Clear(model.listName) end)
	end
	Shopping.AddShopWithChoice(root)
end

local function openMenu(owner, model)
	GameTooltip:Hide()
	MenuUtil.CreateContextMenu(owner, function(_, root) Shopping.AddCraftCounts(root, model) end)
end

-- What a click on the panel's button does: adds what's missing for `crafts`
-- crafts (one, when left out). Right-click (`menu`) opens the menu of craft
-- counts, Ctrl-click (`ctrl`) clears the shopping list. `owner` is the button, for
-- the menu to open from. `model.listName` is the list, when it isn't the current one.
function Shopping.Click(model, owner, menu, ctrl, crafts)
	if ctrl and Shopping.CanClear() then
		Shopping.Clear(model.listName)
	elseif not Shopping.ListTarget() then
		return
	elseif menu then
		openMenu(owner, model)
	else
		addForCrafts(model, crafts or 1)
	end
end

local TEMP_SUFFIX = " (temporary)"

function Shopping.IsOutput(listName, itemID)
	local outputs = listName and listOutputs[listName]
	return outputs ~= nil and outputs[itemID] == true
end

local function cleanLabelText(text)
	if type(text) ~= "string" then return nil end
	local clean = strtrim((text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|A.-|a", ""):gsub("|T.-|t", "")))
	return clean ~= "" and clean or nil
end

local function cleanSearchName(itemID)
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
	if not name and C_Item and C_Item.GetItemInfo then name = C_Item.GetItemInfo(itemID) end
	if not name or name == "" then
		if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
		return nil
	end
	return strtrim((name:gsub('["%^;]', "")))
end

-- Searches the live auction house for a recipe's crafted item(s) + materials in
-- a temporary shopping list named after the item (Auctionator's MultiSearch when
-- using Auctionator, or Craftonomics' own "<Item> (temporary)" list + live
-- PriceScan refresh otherwise). Kept for the session and cleared on logout.
-- `entries`: { { itemID, qty, isOutput } ... }.
function Shopping.SearchRecipe(entries, label, onUpdate)
	if not (ns.AuctionSearch and ns.AuctionSearch.IsOpen and ns.AuctionSearch.IsOpen()) then
		return false, "Open the auction house to search."
	end
	local filtered, seenID = {}, {}
	for _, entry in ipairs(entries or {}) do
		local id = entry and entry.itemID
		if type(id) == "number" and id > 0 and not seenID[id] then
			seenID[id] = true
			local skipBound = ns.Prices and ns.Prices.IsBoundMaterial and ns.Prices.IsBoundMaterial(id)
			local skipVendor = not entry.isOutput and ns.Prices and ns.Prices.BuysAtVendor and ns.Prices.BuysAtVendor(id)
			if not skipBound and not skipVendor then
				filtered[#filtered + 1] = {
					itemID = id,
					qty = math.max(tonumber(entry.qty) or 1, 1),
					isOutput = entry.isOutput == true,
					order = #filtered + 1,
				}
			end
		end
	end
	if #filtered == 0 then return false, "Nothing on the auction house to search for this recipe." end

	-- Put crafted output item(s) first, then reagents in original order (matches Auctionator's Search button).
	table.sort(filtered, function(a, b)
		if a.isOutput ~= b.isOutput then return a.isOutput end
		return a.order < b.order
	end)

	local searchTitle = cleanLabelText(label) or cleanSearchName(filtered[1].itemID) or ADDON_NAME
	local choice = ns.db and ns.db.listAddon
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if choice ~= "own" and choice ~= "tsm" and api and (api.MultiSearchAdvanced or api.MultiSearchExact) then
		local terms, names, seenKey, trackedTemp, outputs = {}, {}, {}, {}, {}
		for _, item in ipairs(filtered) do
			local clean = cleanSearchName(item.itemID)
			if clean and clean ~= "" then
				local tier = C_TradeSkillUI and C_TradeSkillUI.GetItemReagentQualityByItemInfo
					and C_TradeSkillUI.GetItemReagentQualityByItemInfo(item.itemID)
				local tierVal = tier and tier > 0 and tier or nil
				local key = clean:lower() .. "|" .. tostring(tierVal)
				if not seenKey[key] then
					seenKey[key] = true
					terms[#terms + 1] = {
						searchString = clean,
						isExact = true,
						tier = tierVal,
						quantity = item.isOutput and 0 or item.qty,
					}
					names[#names + 1] = clean
					if item.isOutput then
						outputs[item.itemID] = true
					else
						trackedTemp[item.itemID] = { name = clean, tier = tierVal }
					end
				end
			end
		end
		if #terms > 0 then
			local ok
			if api.MultiSearchAdvanced then
				ok = pcall(api.MultiSearchAdvanced, searchTitle, terms)
			else
				ok = pcall(api.MultiSearchExact, searchTitle, names)
			end
			if ok then
				local tempSuffix = " (" .. (_G.AUCTIONATOR_L_TEMPORARY_LOWER_CASE or "temporary") .. ")"
				local tempName = searchTitle .. tempSuffix
				if activeAuctionatorTempList and activeAuctionatorTempList ~= tempName then
					listOutputs[activeAuctionatorTempList] = nil
				end
				activeAuctionatorTempList = tempName
				activeAuctionatorTempItems = trackedTemp
				listOutputs[tempName] = next(outputs) and outputs or nil
				for itemID in pairs(trackedTemp) do
					lastCount[itemID] = countForCheckOff(itemID)
				end
				return true, "auctionator"
			end
		end
	end

	-- Craftonomics' own temporary shopping list named "<Item> (temporary)" + live AH price refresh.
	local ids = {}
	if ns.db and choice ~= "tsm" then
		ns.db.ownLists = ns.db.ownLists or {}
		local listName = searchTitle .. TEMP_SUFFIX
		if activeTempList and activeTempList ~= listName then
			ns.db.ownLists[activeTempList] = nil
			listOutputs[activeTempList] = nil
		end
		activeTempList = listName
		local list, outputs = {}, {}
		for _, item in ipairs(filtered) do
			list[item.itemID] = item.qty
			if item.isOutput then outputs[item.itemID] = true end
			lastCount[item.itemID] = countForCheckOff(item.itemID)
			ids[#ids + 1] = item.itemID
		end
		ns.db.ownLists[listName] = list
		listOutputs[listName] = next(outputs) and outputs or nil
		ownChanged()
		if ns.AHTabs and ns.AHTabs.IsActive and ns.AHTabs.IsActive() and ns.UsesOwn and ns.UsesOwn("listAddon") then
			if ns.AHTabs.SearchShoppingList(listName) then return true, "own" end
		end
		if ns.ShoppingList and ns.ShoppingList.Show and ns.UsesOwn and ns.UsesOwn("listAddon") then
			ns.ShoppingList.Show("shop")
		end
	else
		for _, item in ipairs(filtered) do ids[#ids + 1] = item.itemID end
	end
	if ns.PriceScan and ns.PriceScan.RefreshItems then
		local ok, problem = ns.PriceScan.RefreshItems(ids, searchTitle, onUpdate)
		if ok then return true, "own" end
		return false, problem
	end
	return true, "own"
end

local tempCleanup = CreateFrame("Frame")
tempCleanup:RegisterEvent("PLAYER_LOGOUT")
tempCleanup:RegisterEvent("PLAYER_ENTERING_WORLD")
tempCleanup:SetScript("OnEvent", function(_, event, isInitialLogin)
	if event == "PLAYER_ENTERING_WORLD" and not isInitialLogin then return end
	if not (ns.db and ns.db.ownLists) then return end
	local removed = false
	if activeTempList and ns.db.ownLists[activeTempList] then
		ns.db.ownLists[activeTempList] = nil
		removed = true
	end
	activeTempList = nil
	activeAuctionatorTempList = nil
	activeAuctionatorTempItems = nil
	wipe(listOutputs)
	for name in pairs(ns.db.ownLists) do
		if type(name) == "string" and name:sub(-#TEMP_SUFFIX) == TEMP_SUFFIX then
			ns.db.ownLists[name] = nil
			removed = true
		end
	end
	if removed and event ~= "PLAYER_LOGOUT" then ownChanged() end
end)
