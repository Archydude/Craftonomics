-- Craftonomics: what each character's Best crafts scan found, for the list's
-- All characters view. The game only says how a craft turns out for the character
-- whose profession window is open, so each finished scan is saved, and the other
-- characters' recipes are priced from that. Prices stay live; only the ranks and
-- proc chances are as old as the scan.
--
-- A recipe can have dozens of mixes of qualities, and a saved file only loads up
-- to a limit of unique values, so each recipe is saved as one string.
local _, ns = ...

local Scans = {}
ns.Scans = Scans

local format = string.format

-- Scans saved in another format are ignored until that character scans again.
local FORMAT = 1

-- CraftonomicsDB.characters["Name-Realm"].scans[professionID] = {
--   format, time = when it was scanned, name = the profession ("Midnight Blacksmithing"),
--   recipes = { packed recipe ... } (see packRecipe),
-- }
-- A saved scan's entries once unpacked, until it's replaced: saved scan -> { entry ... }.
local unpacked = setmetatable({}, { __mode = "k" })
local tidied = false -- whether the saved scans were looked through for doubles (see tidy)
local version = 0 -- goes up each time a scan is saved (see Scans.Version)

---------------------------------------------------------------------------
-- Packing
---------------------------------------------------------------------------

-- `text` cut at each `separator` (a pattern), empty parts included.
local function split(text, separator)
	local parts = {}
	for part in (text .. separator:gsub("%%", "")):gmatch("(.-)" .. separator) do parts[#parts + 1] = part end
	return parts
end

-- Which option of a slot the itemID is.
local function optionIndex(slot, itemID)
	for index, option in ipairs(slot.options) do
		if option.itemID == itemID then return index end
	end
	return 1
end

-- One recipe (see BestCrafts' scanRecipe) as five lines:
--   recipeID, name, icon, maxRank, qtyMin, qtyMax, multicraft, resourcefulness
--   for each rank that makes something: rank, itemID, link
--   for each slot in qualities: "slotIndex,qty,itemID,itemID..."
--   for each other slot: "slotIndex,qty,basic,itemID,itemID..."
--   for each mix: "quality,concentration,option.option...", an option for each slot in qualities
-- Fields are split by tabs.
local function packRecipe(entry)
	local chances = entry.chances or {}
	local schematic = entry.schematic
	local head = table.concat({ entry.recipeID, entry.name or "", tostring(entry.icon or ""), entry.maxRank,
		schematic.quantityMin or 1, schematic.quantityMax or 1,
		format("%.4f", chances.multicraft or 0), format("%.4f", chances.resourcefulness or 0) }, "\t")

	local outputs = {}
	for rank = 1, entry.maxRank do
		local output = entry.outputs[rank]
		if output then
			outputs[#outputs + 1] = table.concat({ rank, output.itemID, output.link }, "\t")
		end
	end

	local slots = {}
	for i, slot in ipairs(entry.slots) do
		local parts = { slot.slotIndex, slot.qty }
		for _, option in ipairs(slot.options) do parts[#parts + 1] = option.itemID end
		slots[i] = table.concat(parts, ",")
	end

	local others = {}
	for i, other in ipairs(entry.others) do
		local parts = { other.slotIndex, other.qty, other.basic and 1 or 0 }
		for _, itemID in ipairs(other.itemIDs) do parts[#parts + 1] = itemID end
		others[i] = table.concat(parts, ",")
	end

	local options = {}
	for i, option in ipairs(entry.options) do
		local mix = {}
		for j, slot in ipairs(entry.slots) do mix[j] = optionIndex(slot, option.picks[slot.slotIndex]) end
		options[i] = format("%s,%s,%s", tostring(option.quality or ""), tostring(option.concentration or ""),
			table.concat(mix, "."))
	end

	return table.concat({ head, table.concat(outputs, "\t"), table.concat(slots, "\t"),
		table.concat(others, "\t"), table.concat(options, "\t") }, "\n")
end

-- "1,2,3" as numbers.
local function numbers(text)
	local list = split(text, ",")
	for i, value in ipairs(list) do list[i] = tonumber(value) end
	return list
end

-- A recipe back as an entry, as BestCrafts' scanRecipe makes them, or nil. Its
-- schematic only has what pricing and shopping read: the slots you fill, with
-- empty ones between them, since slots are found by their number.
local function unpackRecipe(text, professionID, character, scanned)
	local lines = split(text, "\n")
	if #lines ~= 5 then return end
	local head = split(lines[1], "\t")
	local recipeID, maxRank = tonumber(head[1]), tonumber(head[4])
	if not (recipeID and maxRank) then return end
	local entry = {
		recipeID = recipeID, name = head[2], icon = tonumber(head[3]) or head[3], maxRank = maxRank,
		professionID = professionID, character = character, scanned = scanned,
		chances = { multicraft = tonumber(head[7]) or 0, resourcefulness = tonumber(head[8]) or 0 },
		outputs = {}, slots = {}, others = {}, options = {},
	}

	-- WoW Forever has no enchant scrolls or vellums, but older saved scans have
	-- each enchant's: they're read without them.
	local noScroll = not ns.QUALITY_CRAFTING and ns.ENCHANT_SCROLLS[recipeID] ~= nil

	local fields = split(lines[2], "\t")
	for i = 1, noScroll and 0 or #fields - 2, 3 do
		entry.outputs[tonumber(fields[i])] = { itemID = tonumber(fields[i + 1]), link = fields[i + 2] }
	end

	local slotSchematics, slotCount = {}, 0
	local function addSlot(slotIndex, qty, itemIDs)
		local reagents = {}
		for i, itemID in ipairs(itemIDs) do reagents[i] = { itemID = itemID } end
		slotSchematics[slotIndex] = { required = true, quantityRequired = qty, reagents = reagents }
		slotCount = math.max(slotCount, slotIndex)
	end

	for _, packed in ipairs(split(lines[3], "\t")) do
		if packed ~= "" then
			local parts = numbers(packed)
			local options, itemIDs = {}, {}
			for i = 3, #parts do
				options[#options + 1] = { itemID = parts[i] }
				itemIDs[#itemIDs + 1] = parts[i]
			end
			entry.slots[#entry.slots + 1] = { slotIndex = parts[1], qty = parts[2], options = options }
			addSlot(parts[1], parts[2], itemIDs)
		end
	end

	for _, packed in ipairs(split(lines[4], "\t")) do
		if packed ~= "" then
			local parts = numbers(packed)
			local itemIDs = {}
			for i = 4, #parts do itemIDs[#itemIDs + 1] = parts[i] end
			if not (noScroll and itemIDs[1] == ns.VELLUM_ITEM) then
				entry.others[#entry.others + 1] = { slotIndex = parts[1], qty = parts[2], itemIDs = itemIDs, basic = parts[3] == 1 }
				addSlot(parts[1], parts[2], itemIDs)
			end
		end
	end

	for slotIndex = 1, slotCount do
		slotSchematics[slotIndex] = slotSchematics[slotIndex] or { required = false, reagents = {} }
	end
	entry.schematic = { quantityMin = tonumber(head[5]) or 1, quantityMax = tonumber(head[6]) or 1,
		reagentSlotSchematics = slotSchematics }

	for _, packed in ipairs(split(lines[5], "\t")) do
		local quality, concentration, mix = packed:match("^([%d.]*),([%d.]*),(.*)$")
		if quality then
			local picks = {}
			local chosen = mix ~= "" and split(mix, "%.") or {}
			for i, slot in ipairs(entry.slots) do
				local option = slot.options[tonumber(chosen[i])]
				picks[slot.slotIndex] = option and option.itemID
			end
			entry.options[#entry.options + 1] = { picks = picks, quality = tonumber(quality),
				concentration = tonumber(concentration) }
		end
	end
	if #entry.options == 0 then return end
	return entry
end

---------------------------------------------------------------------------
-- Saving and reading
---------------------------------------------------------------------------

-- Saves a finished scan (see BestCrafts.Scan) as this character's.
function Scans.Save(run)
	local me = ns.Ranks.Me()
	if not me or #run.recipes == 0 then return end
	local recipes = {}
	for i, entry in ipairs(run.recipes) do recipes[i] = packRecipe(entry) end
	me.scans = me.scans or {}
	me.scans[run.professionID] = {
		format = FORMAT,
		time = time(),
		name = run.name,
		baseProfessionID = run.baseProfessionID,
		recipes = recipes,
	}
	tidied = false -- an older scan of the same profession under another number goes
	version = version + 1
	-- Craft myself can use the new recipes, and the list prices with them.
	ns.Chains.Reset()
	if ns.Chains.Active() then ns.BestCrafts.Reprice(true) end
	-- With TSM loaded, the new recipes' prices are saved for characters without it.
	ns.SavedPrices.ScanSaved()
end

local function entriesOf(saved, professionID, character)
	local entries = unpacked[saved]
	if not entries then
		entries = {}
		for _, text in ipairs(saved.recipes) do
			entries[#entries + 1] = unpackRecipe(text, professionID, character, saved.time)
		end
		unpacked[saved] = entries
	end
	return entries
end

-- WoW Forever: a profession's recipes could be saved twice, under two of the
-- game's numbers for it (Engineering as 202 and as 2941), and the game opens it
-- by only one of them. Of a character's scans with the same profession name, the
-- newest stays. Looked at once, and again after a scan is saved.
local function tidy()
	if tidied then return end
	tidied = true
	if ns.QUALITY_CRAFTING then return end
	for _, character in pairs(CraftonomicsDB.characters) do
		local newest = {} -- profession name -> the number its newest scan is saved under
		for professionID, saved in pairs(character.scans or {}) do
			local name = saved.name
			local other = name and newest[name]
			if not other then
				if name then newest[name] = professionID end
			elseif (saved.time or 0) > (character.scans[other].time or 0) then
				character.scans[other] = nil
				newest[name] = professionID
			else
				character.scans[professionID] = nil
			end
		end
	end
end

-- A number that changes when the saved recipes do, for what's worked out from them.
function Scans.Version()
	return version
end

-- This character's saved recipes, of every profession it has scanned, except
-- `excludeProfession` (which may be nil).
function Scans.Mine(excludeProfession)
	tidy()
	local _, myKey = ns.Ranks.Me()
	local character = myKey and CraftonomicsDB.characters[myKey]
	local list = {}
	for professionID, saved in pairs(character and character.scans or {}) do
		if saved.format == FORMAT and professionID ~= excludeProfession then
			for _, entry in ipairs(entriesOf(saved, professionID, myKey)) do list[#list + 1] = entry end
		end
	end
	return list
end

-- This character's saved scan metadata, newest first:
-- { professionID, baseProfessionID, name, time, count } ...
function Scans.MyScans()
	tidy()
	local _, myKey = ns.Ranks.Me()
	local character = myKey and CraftonomicsDB.characters[myKey]
	local list = {}
	for professionID, saved in pairs(character and character.scans or {}) do
		if saved.format == FORMAT then
			list[#list + 1] = {
				professionID = professionID,
				baseProfessionID = saved.baseProfessionID,
				name = saved.name,
				time = saved.time or 0,
				count = saved.recipes and #saved.recipes or 0,
			}
		end
	end
	table.sort(list, function(a, b)
		if a.time ~= b.time then return a.time > b.time end
		return a.professionID < b.professionID
	end)
	return list
end

-- Unpacked entries for one of this character's saved scans, plus its saved table;
-- nil when none is saved for `professionID`.
function Scans.ForMe(professionID)
	tidy()
	if not professionID then return end
	local _, myKey = ns.Ranks.Me()
	local character = myKey and CraftonomicsDB.characters[myKey]
	local saved = character and character.scans and character.scans[professionID]
	if not (saved and saved.format == FORMAT) then return end
	return entriesOf(saved, professionID, myKey), saved
end

-- Every saved recipe of every character, except this character's `shownProfession`
-- (which may be nil when no profession window is open).
function Scans.Entries(shownProfession)
	tidy()
	local list = {}
	local _, myKey = ns.Ranks.Me()
	for key, character in pairs(CraftonomicsDB.characters) do
		for professionID, saved in pairs(character.scans or {}) do
			if saved.format == FORMAT and not (key == myKey and professionID == shownProfession) then
				for _, entry in ipairs(entriesOf(saved, professionID, key)) do list[#list + 1] = entry end
			end
		end
	end
	return list
end
