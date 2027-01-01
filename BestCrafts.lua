-- Craftonomics: the math behind the Best crafts list. No drawing here;
-- BestCraftsList.lua draws what this works out.
--
-- The game only says which rank a craft comes out at while the profession window
-- is open, so each time the list opens, every recipe of the profession shown is
-- scanned, a little each frame: which rank each mix of material qualities
-- reaches, and what concentration would add. Prices aren't part of the scan, so
-- the list can be priced again at any time (BestCrafts.Rows) without asking the
-- game again.
local _, ns = ...

local BestCrafts = {}
ns.BestCrafts = BestCrafts

-- Milliseconds the scan may spend each frame, so it never slows the game down.
local FRAME_BUDGET_MS = 4
-- Most quality mixes tried for one recipe. Past that, only the top qualities.
local MAX_MIXES = 81
-- Waits after a change that needs a new scan (skill, gear, specializations), so
-- a burst of changes scans once.
local RESCAN_DELAY = 1

-- The last scan: {
--   professionID, name = the profession shown ("Midnight Blacksmithing"),
--   total = recipes to scan, done = recipes scanned so far, finished = bool,
--   recipes = { entry ... } (see scanRecipe),
-- }
local scan
local active -- the scan in progress (the same as scan, unless the last one is still shown)
local view   -- the profession currently shown in BestCraftsList: { professionID, baseProfessionID, name }
local scanStale = false
local watchers = {} -- who shows the scan: { changed, wanted } each (see BestCrafts.Watch)

-- Called when the scan has something new to show.
local function onChange()
	for _, watcher in ipairs(watchers) do watcher.changed() end
end

-- Whether anything that shows the scan wants one now.
local function isWanted()
	for _, watcher in ipairs(watchers) do
		if watcher.wanted() then return true end
	end
	return false
end

---------------------------------------------------------------------------
-- Scanning
---------------------------------------------------------------------------

local deadline = 0 -- when this frame's share of the scan runs out
local forgetMarket -- see Pricing

local function pauseIfDue()
	if debugprofilestop() > deadline then coroutine.yield() end
end

-- How a craft with these reagents turns out, or nil.
local function operation(recipeID, reagents)
	local ok, info = pcall(C_TradeSkillUI.GetCraftingOperationInfo, recipeID, reagents, nil, false)
	pauseIfDue()
	return ok and info and info.craftingQuality and info or nil
end

local function reagentEntry(itemID, slot)
	return { reagent = { itemID = itemID }, dataSlotIndex = slot.dataSlotIndex, quantity = slot.quantityRequired }
end

-- A slot the planner picks qualities for (see Planner.QualitySlots).
local function isQualitySlot(slot)
	return ns.Blizzard.IsQualitySlot(slot) and slot.dataSlotType == Enum.TradeskillSlotDataType.ModifiedReagent
end

-- The item a craft makes at a quality: { link, itemID }, or nil.
local function outputAt(recipeID, reagents, qualityID)
	local ok, output = pcall(C_TradeSkillUI.GetRecipeOutputItemData, recipeID, reagents, nil, qualityID)
	-- An enchant can have a link without an item behind it: that's nothing to sell.
	if ok and output and (output.itemID or 0) > 0 then
		local link = output.hyperlink
		if not link then
			if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(output.itemID) end
			link = "item:" .. output.itemID
		end
		return { link = link, itemID = output.itemID }
	end
end

-- The scroll an enchant makes at a rank: { link, itemID }, or nil.
local function scrollAt(recipeID, name, rank)
	local link, itemID = ns.Blizzard.ScrollAt(recipeID, name, rank)
	if link then return { link = link, itemID = itemID } end
end

-- What one recipe can make: {
--   recipeID, name, icon, schematic,
--   maxRank = its number of ranks (1 for items without ranks),
--   outputs = rank -> { link, itemID },
--   slots = the slots that come in qualities (Planner.QualitySlots),
--   others = the other required slots: { slotIndex, qty, itemIDs, basic } ...,
--     basic for basic materials (the ones resourcefulness saves),
--   options = { { picks = slotIndex -> itemID, quality, concentration } ... },
--     one for each mix of qualities; concentration is what lifts it a rank, or nil,
--   professionID, chances = your multicraft and resourcefulness chances (Procs.Chances),
--   character, scanned = whose saved scan it's from, and when (Scans.lua), nil from the game,
-- }, or nil for recipes that don't make an item. Enchants count as the scroll
-- they make, with their vellum as one more slot (see Blizzard.ScrollSchematic).
-- WoW Forever has no scrolls: a recipe that makes nothing but takes materials
-- (an enchant) is kept there, with no outputs, for what its materials cost.
local function scanRecipe(recipeID, info, professionID)
	local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
	if not schematic then return end
	local scroll = ns.Blizzard.MakesScroll(recipeID)
	local makesItem = true
	if scroll then
		schematic = ns.Blizzard.ScrollSchematic(schematic)
	elseif schematic.recipeType ~= Enum.TradeskillRecipeType.Item then
		if ns.QUALITY_CRAFTING then return end
		makesItem = false
	end
	local qualityIDs = info.supportsQualities and info.qualityIDs or nil
	if qualityIDs and #qualityIDs == 0 then qualityIDs = nil end
	local entry = {
		recipeID = recipeID, name = info.name, icon = info.icon, schematic = schematic,
		maxRank = qualityIDs and #qualityIDs or 1, professionID = professionID,
		outputs = {}, slots = ns.Planner.QualitySlots(schematic, {}), others = {}, options = {},
	}

	-- Required slots that don't come in qualities count too, at their cheapest
	-- (sparks and the like), and the game needs the ones that change the craft.
	local base = {}
	for slotIndex, slot in ipairs(schematic.reagentSlotSchematics) do
		if slot.required and not isQualitySlot(slot) then
			local itemIDs = {}
			for _, reagent in ipairs(slot.reagents) do
				if reagent.itemID then itemIDs[#itemIDs + 1] = reagent.itemID end
			end
			if #itemIDs > 0 then
				entry.others[#entry.others + 1] = { slotIndex = slotIndex, qty = slot.quantityRequired, itemIDs = itemIDs,
					basic = slot.reagentType == Enum.CraftingReagentType.Basic }
				if slot.dataSlotType == Enum.TradeskillSlotDataType.ModifiedReagent then
					base[#base + 1] = reagentEntry(itemIDs[1], slot)
				end
			end
		end
	end

	local function reagentsFor(picks)
		local list = {}
		for i, reagent in ipairs(base) do list[i] = reagent end
		for _, slot in ipairs(entry.slots) do
			list[#list + 1] = reagentEntry(picks[slot.slotIndex], schematic.reagentSlotSchematics[slot.slotIndex])
		end
		return list
	end

	local mixes = ns.Planner.Mixes(entry.slots, MAX_MIXES)
	local function picksOf(mix)
		local picks = {}
		for i, slot in ipairs(entry.slots) do picks[slot.slotIndex] = slot.options[mix[i]].itemID end
		return picks
	end

	-- What it makes at each rank, priced or not. A recipe with no price at any
	-- rank isn't worth asking the game about every mix.
	local firstReagents = reagentsFor(picksOf(mixes[1]))
	local anyPrice = false
	for rank = 1, entry.maxRank do
		local output
		if scroll then
			output = scrollAt(recipeID, info.name, rank)
		elseif makesItem then
			output = outputAt(recipeID, firstReagents, qualityIDs and qualityIDs[rank])
			if not output and not qualityIDs and (schematic.outputItemID or 0) > 0 then
				if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(schematic.outputItemID) end
				output = { link = "item:" .. schematic.outputItemID, itemID = schematic.outputItemID }
			end
		end
		entry.outputs[rank] = output
		if output and ns.Prices.Sale(output.link, output.itemID) then anyPrice = true end
	end
	pauseIfDue()
	-- Nothing to sell: only WoW Forever keeps it, when it takes materials.
	if not next(entry.outputs) and (ns.QUALITY_CRAFTING or (#entry.slots == 0 and #entry.others == 0)) then return end

	local answer -- one of the game's answers, for your proc chances
	for _, mix in ipairs(mixes) do
		local picks = picksOf(mix)
		if not qualityIDs then
			entry.options[#entry.options + 1] = { picks = picks, quality = 1 }
		elseif anyPrice and schematic.hasCraftingOperationInfo then
			local result = operation(recipeID, reagentsFor(picks))
			answer = answer or result
			if result then
				local quality = result.craftingQuality
				local lifts = quality < entry.maxRank and (result.concentrationCost or 0) > 0
				entry.options[#entry.options + 1] = { picks = picks, quality = quality,
					concentration = lifts and result.concentrationCost or nil }
			end
		end
	end
	-- Unpriced items with ranks: the cheapest mix, at a rank no one asked about.
	if #entry.options == 0 then entry.options[1] = { picks = picksOf(mixes[1]) } end
	if not answer and schematic.hasCraftingOperationInfo then answer = operation(recipeID, firstReagents) end
	entry.chances = ns.Procs.Chances(answer)
	return entry
end

-- The profession the window shows right now: its ID and name.
local function shownProfession()
	-- Retail: the expansion's part of the profession (Midnight Blacksmithing).
	local child = ns.QUALITY_CRAFTING and C_TradeSkillUI.GetChildProfessionInfo()
	if child and child.professionID and child.professionID > 0 then return child.professionID, child.professionName end
	-- WoW Forever's professions have no expansions: always the profession itself.
	-- The game sometimes names a part of it there too (2941 for Engineering, 202),
	-- which would save its recipes a second time under that number.
	local base = C_TradeSkillUI.GetBaseProfessionInfo()
	if base and base.professionID and base.professionID > 0 then return base.professionID, base.professionName end
end

-- Whether a learned recipe belongs on the list of the profession shown. On
-- Forever the window shows the profession (Engineering, 202) while its recipes
-- belong to a part of it with an ID of its own (2941), whose parent it is.
local function listable(recipeID, info, professionID)
	if not (info and info.learned) or info.isRecraft or info.isSalvageRecipe or info.isDummyRecipe
		or info.isGatheringRecipe then
		return false
	end
	local profession = C_TradeSkillUI.GetProfessionInfoByRecipeID(recipeID)
	return profession ~= nil
		and (profession.professionID == professionID or profession.parentProfessionID == professionID)
end

local function scanAll(run, recipeIDs)
	run.seen = run.seen or {}
	local wanted = {}
	for _, recipeID in ipairs(recipeIDs) do
		local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
		if listable(recipeID, info, run.professionID) then wanted[#wanted + 1] = info end
		pauseIfDue()
	end
	run.total = #wanted
	for _, info in ipairs(wanted) do
		run.seen[info.recipeID] = true
		local entry = scanRecipe(info.recipeID, info, run.professionID)
		if entry then run.recipes[#run.recipes + 1] = entry end
		run.done = run.done + 1
		pauseIfDue()
	end
	run.finished = true
end

-- Starts a new scan of the profession shown. The last scan's rows stay on the
-- list until this one has something to show.
function BestCrafts.Scan()
	if not ns.Blizzard.IsOwnProfession() then return end
	local professionID, name = shownProfession()
	if not professionID then return end
	local baseProfessionID = (ns.Blizzard.ShownBaseProfession and ns.Blizzard.ShownBaseProfession()) or professionID
	local recipeIDs = (C_TradeSkillUI.GetAllRecipeIDs or C_TradeSkillUI.GetFilteredRecipeIDs)()
	if not recipeIDs or #recipeIDs == 0 then return end

	-- Each opening of the list asks the price addons again.
	forgetMarket()
	scanStale = false
	local run = {
		professionID = professionID,
		baseProfessionID = baseProfessionID,
		name = name,
		total = 0,
		done = 0,
		recipes = {},
		seen = {},
		finished = false,
	}
	local previous = scan
	-- Keep showing the last scan of the same profession while this one runs.
	if not (previous and previous.professionID == professionID and previous.finished) then scan = run end
	if not view or view.professionID == professionID or view.baseProfessionID == baseProfessionID then
		view = { professionID = professionID, baseProfessionID = baseProfessionID, name = name }
	end
	local thread = coroutine.create(scanAll)
	active = run
	local function step()
		if active ~= run then return end
		-- Stop if the window closed or switched profession: the game's answers
		-- would be wrong from here on.
		if not ns.Blizzard.IsOwnProfession() or shownProfession() ~= professionID then
			active = nil
			onChange()
			return
		end
		deadline = debugprofilestop() + FRAME_BUDGET_MS
		local ok, err = coroutine.resume(thread, run, recipeIDs)
		if not ok then
			active = nil
			geterrorhandler()(err)
			return
		end
		if coroutine.status(thread) == "dead" then
			active = nil
			scan = run
			if not view or view.professionID == professionID or view.baseProfessionID == baseProfessionID then
				view = { professionID = professionID, baseProfessionID = baseProfessionID, name = name }
			end
			ns.Scans.Save(run)
		end
		onChange()
		if active == run then C_Timer.After(0, step) end
	end
	step()
end

-- Testing: says in chat what each step of the scan makes of the crafting page's
-- recipe, and where it drops out. False without a recipe there.
function BestCrafts.Explain()
	local ctx = ns.Blizzard.ActivePage() == "craft" and ns.Blizzard.CraftContext()
	if not ctx then return false end
	local function say(...) print("|cffffd100Craftonomics:|r " .. string.format(...)) end
	local recipeID = ctx.recipeInfo.recipeID
	local professionID, name = shownProfession()
	local recipeIDs = (C_TradeSkillUI.GetAllRecipeIDs or C_TradeSkillUI.GetFilteredRecipeIDs)() or {}
	say("Shown profession %s (%s), %d recipe IDs from the game", tostring(professionID), tostring(name), #recipeIDs)
	local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
	local profession = C_TradeSkillUI.GetProfessionInfoByRecipeID(recipeID)
	say("Recipe %d: learned %s, its profession %s (part of %s), recraft %s, salvage %s, dummy %s", recipeID,
		tostring(info and info.learned), tostring(profession and profession.professionID),
		tostring(profession and profession.parentProfessionID),
		tostring(info and info.isRecraft), tostring(info and info.isSalvageRecipe), tostring(info and info.isDummyRecipe))
	say("Listed: %s", tostring(listable(recipeID, info, professionID)))
	local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
	say("Recipe type %s (items are %s), scroll %s, qualities %s", tostring(schematic and schematic.recipeType),
		tostring(Enum.TradeskillRecipeType.Item), tostring(ns.Blizzard.MakesScroll(recipeID)),
		tostring(info and info.supportsQualities))
	local ok, output = pcall(C_TradeSkillUI.GetRecipeOutputItemData, recipeID, {}, nil, nil)
	say("Makes %s", ok and output and tostring(output.hyperlink) or ("nothing: " .. tostring(output)))
	-- The scan pauses between steps; here it runs in one go.
	local before = deadline
	deadline = math.huge
	local scanned, entry = pcall(scanRecipe, recipeID, info, professionID)
	deadline = before
	if not scanned then
		say("Scan error: %s", tostring(entry))
	else
		say("Scan: %s", entry and string.format("%d options, %d outputs", #entry.options, #entry.outputs) or "dropped")
	end
	return true
end

-- The scan to show: { name, total, done, finished, recipes }, or nil.
function BestCrafts.Current()
	return scan
end

local function ownProfessions()
	if ns.OwnProfessions then return ns.OwnProfessions() end
	return {}, {}
end

local function baseOf(professionID, savedBase, savedName, myProfs, bySkill)
	if savedBase and savedBase > 0 then return savedBase end
	if bySkill[professionID] then return professionID end
	if C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID then
		local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoBySkillLineID, professionID)
		if ok and info then
			if info.parentProfessionID and info.parentProfessionID > 0 then return info.parentProfessionID end
			if info.professionID and bySkill[info.professionID] then return info.professionID end
		end
	end
	if type(savedName) == "string" and savedName ~= "" then
		local lower = savedName:lower()
		for _, prof in ipairs(myProfs) do
			local pLower = prof.name:lower()
			if lower == pLower or lower:sub(-#pLower) == pLower then return prof.skillLine end
		end
	end
	return professionID
end

-- This character's selectable professions for the Best crafts dropdown:
-- { skillLine, professionID, name, baseName, icon, hasScan, live, scanned } ...
function BestCrafts.Professions()
	local myProfs, bySkill = ownProfessions()
	local savedScans = ns.Scans and ns.Scans.MyScans and ns.Scans.MyScans() or {}
	local byBase = {}
	for _, prof in ipairs(myProfs) do byBase[prof.skillLine] = {} end

	local function addCandidate(skillLine, candidate)
		local bucket = byBase[skillLine]
		if not bucket then return end
		for _, existing in ipairs(bucket) do
			if existing.professionID == candidate.professionID then return end
		end
		bucket[#bucket + 1] = candidate
	end

	if scan and scan.professionID and ns.Blizzard and ns.Blizzard.IsOwnProfession and ns.Blizzard.IsOwnProfession() then
		local liveBase = scan.baseProfessionID or baseOf(scan.professionID, nil, scan.name, myProfs, bySkill)
		addCandidate(liveBase, {
			professionID = scan.professionID,
			name = scan.name,
			live = true,
			time = time and time() or 0,
		})
	end
	for _, s in ipairs(savedScans) do
		local base = baseOf(s.professionID, s.baseProfessionID, s.name, myProfs, bySkill)
		-- Secondary crafting professions (Cooking 185, First Aid 129) cannot be unlearned;
		-- if this character already has a saved scan for one, always expose it in My crafts.
		if not byBase[base] and (base == 129 or base == 185) then
			local entry = {
				skillLine = base,
				name = s.name or (ns.RECIPE_PROFESSION_NAMES and ns.RECIPE_PROFESSION_NAMES[base]) or "First Aid",
				icon = base == 129 and "Interface\\Icons\\Spell_Holy_SealOfSacrifice" or "Interface\\Icons\\INV_Misc_Food_15",
			}
			myProfs[#myProfs + 1] = entry
			bySkill[base] = entry
			byBase[base] = {}
		end
		addCandidate(base, {
			professionID = s.professionID,
			name = s.name,
			live = false,
			time = s.time,
		})
	end

	local result = {}
	for _, prof in ipairs(myProfs) do
		local bucket = byBase[prof.skillLine]
		if #bucket > 0 then
			for _, item in ipairs(bucket) do
				result[#result + 1] = {
					skillLine = prof.skillLine,
					professionID = item.professionID,
					name = item.name or prof.name,
					baseName = prof.name,
					icon = prof.icon,
					hasScan = true,
					live = item.live,
					scanned = item.time,
				}
			end
		else
			result[#result + 1] = {
				skillLine = prof.skillLine,
				professionID = prof.skillLine,
				name = prof.name,
				baseName = prof.name,
				icon = prof.icon,
				hasScan = false,
				live = false,
			}
		end
	end
	return result
end

BestCrafts.ALL_MINE = "all_mine"

-- Selects a profession (by `skillLine` or `professionID`) for the Best crafts view.
function BestCrafts.Select(professionID, baseProfessionID, name)
	if not professionID then return end
	if professionID == BestCrafts.ALL_MINE then
		view = {
			professionID = BestCrafts.ALL_MINE,
			allMine = true,
			name = "All my professions",
			hasScan = true,
		}
		forgetMarket()
		onChange()
		return view
	end
	local matched
	for _, prof in ipairs(BestCrafts.Professions()) do
		if prof.professionID == professionID or prof.skillLine == professionID then
			matched = prof
			break
		end
	end
	if matched then
		view = {
			professionID = matched.professionID,
			baseProfessionID = matched.skillLine,
			name = matched.name,
			hasScan = matched.hasScan,
		}
	else
		view = {
			professionID = professionID,
			baseProfessionID = baseProfessionID or professionID,
			name = name,
		}
	end
	if view.baseProfessionID then
		CraftonomicsCharDB = CraftonomicsCharDB or {}
		CraftonomicsCharDB.lastProfession = view.baseProfessionID
	end
	forgetMarket()
	onChange()
	return view
end

-- The currently selected Best crafts view, or nil when nothing is selected or scanned.
function BestCrafts.View()
	if not view then
		if scan then
			return {
				professionID = scan.professionID,
				baseProfessionID = scan.baseProfessionID,
				name = scan.name,
				hasScan = true,
				live = true,
			}
		end
		return nil
	end
	if view.allMine then
		return {
			professionID = BestCrafts.ALL_MINE,
			allMine = true,
			name = "All my professions",
			hasScan = true,
			live = scan ~= nil,
		}
	end
	if scan and (scan.professionID == view.professionID
		or (view.professionID == view.baseProfessionID and scan.baseProfessionID == view.baseProfessionID)) then
		return {
			professionID = scan.professionID,
			baseProfessionID = scan.baseProfessionID or view.baseProfessionID,
			name = scan.name,
			hasScan = true,
			live = true,
		}
	end
	if ns.Scans and ns.Scans.ForMe then
		local entries, saved = ns.Scans.ForMe(view.professionID)
		if entries and saved then
			return {
				professionID = view.professionID,
				baseProfessionID = saved.baseProfessionID or view.baseProfessionID,
				name = saved.name or view.name,
				hasScan = true,
				live = false,
				scanned = saved.time,
			}
		end
	end
	return {
		professionID = view.professionID,
		baseProfessionID = view.baseProfessionID,
		name = view.name,
		hasScan = false,
		live = false,
	}
end

-- Display name for a profession ID from the live scan or known professions.
function BestCrafts.ProfessionName(professionID)
	if not professionID then return nil end
	if scan and (scan.professionID == professionID or scan.baseProfessionID == professionID) and scan.name then
		return scan.name
	end
	for _, prof in ipairs(BestCrafts.Professions()) do
		if prof.professionID == professionID or prof.skillLine == professionID then return prof.name end
	end
end

-- Whether the entry is this character's, not another's saved one.
function BestCrafts.IsMine(entry)
	local _, myKey = ns.Ranks.Me()
	return entry.character == nil or entry.character == myKey
end

-- How far the scan in progress is: done, total. Nil when none is running.
function BestCrafts.Progress()
	if active then return active.done, active.total end
end

-- `changed()` runs whenever the scan has something new to show; `wanted()`
-- says whether what shows it is open, so changes to your skill scan again.
function BestCrafts.Watch(changed, wanted)
	watchers[#watchers + 1] = { changed = changed, wanted = wanted }
end

-- Whether the current scan is missing changes learned while no scan was visible.
function BestCrafts.IsStale()
	return scanStale
end

-- Scans the profession shown, unless its scan is there already or under way.
function BestCrafts.Ensure(missingRecipeID)
	local professionID = shownProfession()
	if not professionID then return end
	if active and active.professionID == professionID then return end
	local ready = scan and scan.professionID == professionID and scan.finished and not scanStale
	if ready and missingRecipeID and not (scan.seen and scan.seen[missingRecipeID]) then
		local info = C_TradeSkillUI.GetRecipeInfo(missingRecipeID)
		if listable(missingRecipeID, info, professionID) then ready = false end
	end
	if ready then return end
	BestCrafts.Scan()
end

---------------------------------------------------------------------------
-- Pricing
---------------------------------------------------------------------------

-- What kind of item a recipe makes, for the list's filter, by the item's class
-- (Enum.ItemClass). Anything else is "other".
BestCrafts.GROUPS = {
	{ key = "gear", label = "Gear", classes = { 2, 4, 19 } },      -- weapons, armor, profession tools
	{ key = "decor", label = "Decor", classes = { 20 } },          -- housing
	{ key = "materials", label = "Materials", classes = { 3, 5, 7 } }, -- gems, reagents, trade goods
	{ key = "enhancements", label = "Enchants and kits", classes = { 8 } },
	{ key = "consumables", label = "Consumables", classes = { 0 } },
	{ key = "bags", label = "Bags", classes = { 1 } },
	{ key = "other", label = "Other" },
}
local groupOfClass = {}
for _, group in ipairs(BestCrafts.GROUPS) do
	for _, classID in ipairs(group.classes or {}) do groupOfClass[classID] = group.key end
end

local function groupOf(itemID)
	local classID = itemID and select(6, C_Item.GetItemInfoInstant(itemID))
	return classID and groupOfClass[classID] or "other"
end

local function memo(fn)
	local cache = {}
	return function(itemID, qty)
		local byQty = cache[itemID]
		if not byQty then
			byQty = {}
			cache[itemID] = byQty
		end
		local value = byQty[qty or 0]
		if value == nil then
			value = fn(itemID, qty) or false
			byQty[qty or 0] = value
		end
		return value or nil
	end
end

-- Asking the price addons for hundreds of rows takes a while, so answers are
-- kept: market ones (prices, Listed, Sells/day) until a new scan or an option
-- changes, and ones that follow what you own until your bags change. See
-- BestCrafts.Reprice.
local materialPrice, salePrice, market -- market: link -> { listed, listedAge, soldPerDay, saleRate, trend }
local effectiveCost, buyCost
-- Rows priced so far: entry -> row (see priceEntry).
local priced = setmetatable({}, { __mode = "k" })
-- The best craft found for a material so far: itemID -> what BestCrafts.BestWith
-- returns, or false for none. Kept until prices change.
local bestWith = {}

function forgetMarket()
	bestWith = {}
	materialPrice = memo(ns.Prices.Material)
	local sales = {}
	salePrice = function(link, itemID)
		local price = sales[link]
		if price == nil then
			price = ns.Prices.Sale(link, itemID) or false
			sales[link] = price
		end
		return price or nil
	end
	market = {}
end

local function forgetOwned()
	effectiveCost = memo(ns.Model.EffectiveCost)
	buyCost = memo(ns.Model.BuyCost)
	wipe(priced)
end

-- Prices the list again on its next redraw: after your bags change, or with
-- `all`, after an option changes (prices too).
function BestCrafts.Reprice(all)
	if all or not market then forgetMarket() end
	forgetOwned()
end

-- What the auction house says about a crafted item (see market).
local function marketOf(link, itemID)
	local found = market[link]
	if not found then
		found = {}
		found.listed, found.listedAge = ns.Prices.Listed(link)
		found.soldPerDay = ns.Prices.SoldPerDay(link)
		if ns.Prices.HasSaleRate() then
			found.saleRate, found.saleRateFrom, found.saleRateSold, found.saleRateTotal = ns.Prices.SaleRate(link)
		end
		found.trend = ns.Prices.Trend(link)
		if ns.Prices.MarketValue then
			found.market = ns.Prices.MarketValue(link, itemID)
		end
		if ns.Prices.LowestVsMarket then
			found.vsMarket = ns.Prices.LowestVsMarket(link, itemID)
		end
		market[link] = found
	end
	return found
end

-- The cheapest priced itemID of a slot that doesn't come in qualities, and its price.
local function cheapestOther(other)
	local bestID, bestPrice
	for _, itemID in ipairs(other.itemIDs) do
		local price = materialPrice(itemID)
		if price and (not bestPrice or price < bestPrice) then bestID, bestPrice = itemID, price end
	end
	return bestID, bestPrice
end

-- Whether you own enough of any item a slot that doesn't come in qualities takes.
local function ownsOther(other)
	for _, itemID in ipairs(other.itemIDs) do
		if buyCost(itemID, other.qty) == 0 then return true end
	end
	return false
end

local function otherIsBound(other)
	local ids = other and other.itemIDs
	if not (ids and #ids > 0 and ns.Prices and ns.Prices.IsBoundMaterial) then return false end
	for _, itemID in ipairs(ids) do
		if not ns.Prices.IsBoundMaterial(itemID) then return false end
	end
	return true
end

-- What an option's materials cost: at full price, and what they really cost you
-- (what you own counts at what it would sell for, as the planner counts it).
-- Also how many materials have no price, what the basic ones cost (the ones
-- resourcefulness saves; the slots in qualities are all basic), the gold you'd
-- spend on what you don't own, and whether you're short of anything.
local function costOf(entry, option)
	local full, effective, unpriced, basic, buy = 0, 0, 0, 0, 0
	local short = false
	for _, slot in ipairs(entry.slots) do
		local itemID = option.picks[slot.slotIndex]
		local price = materialPrice(itemID)
		short = short or buyCost(itemID, slot.qty) ~= 0
		if price then
			full = full + price * slot.qty
			basic = basic + price * slot.qty
			effective = effective + (effectiveCost(itemID, slot.qty) or price * slot.qty)
			buy = buy + (buyCost(itemID, slot.qty) or price * slot.qty)
		elseif not (ns.Prices and ns.Prices.IsBoundMaterial and ns.Prices.IsBoundMaterial(itemID)) then
			unpriced = unpriced + 1
		end
	end
	for _, other in ipairs(entry.others) do
		local itemID, price = cheapestOther(other)
		short = short or not ownsOther(other)
		if price then
			full = full + price * other.qty
			if other.basic then basic = basic + price * other.qty end
			effective = effective + (effectiveCost(itemID, other.qty) or price * other.qty)
			buy = buy + (buyCost(itemID, other.qty) or price * other.qty)
		elseif not otherIsBound(other) then
			unpriced = unpriced + 1
		end
	end
	return full, effective, unpriced, basic, buy, short
end

-- The one of `options` (see priceEntry) to concentrate with to lift `quality` a
-- rank, which then sells for `liftedPrice`: the one the concentration strategy
-- picks, as on the crafting page (the cheapest, the one that takes the least
-- concentration, or the one that earns the most gold per point). Nil when none lifts it.
local function liftedOption(entry, options, quality, liftedPrice)
	local goal = ns.OptimizesFor()
	local ownedFirst = ns.db.craftStrategy == "owned"
	-- What a craft with it makes, as the list counts profit.
	local function made(candidate)
		local profit = liftedPrice - candidate.full
		if not ns.db.countProcs then return profit end
		return profit + ns.Procs.Expected(entry.professionID, entry.chances, liftedPrice, candidate.basic, entry.character).total
	end
	local function beats(candidate, found)
		if ownedFirst and candidate.buy ~= found.buy then return candidate.buy < found.buy end
		local points, foundPoints = candidate.option.concentration, found.option.concentration
		if goal == "gold" then
			local profit, foundProfit = made(candidate), made(found)
			if ns.Planner.EarnsMore(profit, points, foundProfit, foundPoints) then return true end
			if ns.Planner.EarnsMore(foundProfit, foundPoints, profit, points) then return false end
		elseif goal == "least" and points ~= foundPoints then
			return points < foundPoints
		end
		return candidate.cost < found.cost
	end
	local lifted
	for _, candidate in ipairs(options) do
		if candidate.quality == quality and candidate.option.concentration and (not lifted or beats(candidate, lifted)) then
			lifted = candidate
		end
	end
	return lifted
end

-- Seconds until the recipe can be crafted again, or nil when it can now.
local function cooldownOf(recipeID)
	if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown) then return end
	local ok, cooldown, _, charges, maxCharges = pcall(C_TradeSkillUI.GetRecipeCooldown, recipeID)
	if not (ok and cooldown and cooldown > 0) then return end
	if maxCharges and maxCharges > 0 and charges and charges > 0 then return end
	return cooldown
end

-- One list row: the recipe at the rank the crafting strategy picks, the cheapest
-- way (see Planner.Choose). {
--   entry, quality = the rank it makes (nil when unknown), picks = slotIndex -> itemID,
--   output = { link, itemID } at that rank, itemName,
--   sale = what a craft sells for after the AH cut (capped), cost = materials at full price,
--   profit, or nil with noPrice (no auction price at that rank),
--   cappedBy, listedPrice = the rank that capped the price and the price before,
--   unpriced = materials without a price, short = you don't own them all,
--   concentration = { extra, points, quality } when concentrating makes more,
--   procs = what multicraft and resourcefulness add on average (Procs.Expected),
--   expected = profit with that counted,
--   listed, listedAge = Auctionator's count, sold = your sales, soldPerDay = TSM's,
--   cooldown = seconds, or nil, firstCraft = crafting it the first time gives knowledge,
--   group = what kind of item it is (see BestCrafts.GROUPS),
-- }
local function priceEntry(entry)
	local sales = {}
	for rank, output in pairs(entry.outputs) do
		if not (ns.Prices.IsBindOnPickup and ns.Prices.IsBindOnPickup(output.link, output.itemID)) then
			sales[rank] = salePrice(output.link, output.itemID)
		end
	end
	local prices, cappedBy, saleDetails = ns.Planner.RankPrices(sales, entry.maxRank, entry.schematic, entry.outputs)

	local options = {}
	for _, option in ipairs(entry.options) do
		if option.quality then
			local full, effective, unpriced, basic, buy, short = costOf(entry, option)
			options[#options + 1] = { cost = effective, full = full, unpriced = unpriced, basic = basic, buy = buy,
				short = short, quality = option.quality, option = option }
		end
	end
	local best = ns.Planner.Choose(options)
	if not best then
		-- Items with ranks but no price at any rank aren't worked out: the cheapest
		-- mix, at a rank no one asked about.
		local option = entry.options[1]
		local full, effective, unpriced, basic, _, short = costOf(entry, option)
		best = { cost = effective, full = full, unpriced = unpriced, basic = basic, short = short, option = option }
	end

	local row = { entry = entry, firstCraft = false }
	-- What the game says is about this character, so only for its own recipes.
	if BestCrafts.IsMine(entry) and C_TradeSkillUI and C_TradeSkillUI.IsRecipeFirstCraft then
		local ok, first = pcall(C_TradeSkillUI.IsRecipeFirstCraft, entry.recipeID)
		row.firstCraft = (ok and first) or false
	end
	row.quality = best.quality
	row.picks, row.cost, row.unpriced, row.short = best.option.picks, best.full, best.unpriced, best.short
	-- The game also counts what you can make with a slot split across qualities.
	if row.short and BestCrafts.IsMine(entry) and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
		local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, entry.recipeID)
		row.short = not (ok and info and (info.numAvailable or 0) > 0)
	end
	local sale = row.quality and prices[row.quality]
	if sale then
		row.sale, row.profit = sale, sale - best.full
		row.saleInfo = saleDetails and saleDetails[row.quality]
		row.cappedBy = cappedBy[row.quality]
		row.listedPrice = row.cappedBy and sales[row.quality]
	else
		row.noPrice = true
	end
	row.procs = ns.Procs.Expected(entry.professionID, entry.chances, sale, best.basic, entry.character)
	row.expected = row.profit and row.profit + row.procs.total

	-- What concentrating adds: one rank above the row's, made the concentration
	-- strategy's way, minus what the row makes without it. When the row is
	-- already at max rank (e.g. a 2-rank recipe reachable without concentration
	-- only with dearer materials), also check lifting from the rank below with
	-- cheaper materials and concentration.
	local base = row.profit and (ns.db.countProcs and row.expected or row.profit)
	local liftedQuality = row.quality and row.quality + 1
	local liftedPrice = base and liftedQuality and prices[liftedQuality]
	local liftedFrom = row.quality
	if not liftedPrice and base and row.quality and row.quality > 1 and prices[row.quality] then
		liftedQuality = row.quality
		liftedPrice = prices[row.quality]
		liftedFrom = row.quality - 1
	end
	if liftedPrice then
		local lifted = liftedOption(entry, options, liftedFrom, liftedPrice)
		if lifted then
			local liftedProfit = liftedPrice - lifted.full
			if ns.db.countProcs then
				liftedProfit = liftedProfit + ns.Procs.Expected(entry.professionID, entry.chances, liftedPrice, lifted.basic, entry.character).total
			end
			local baseline = liftedQuality == row.quality and math.max(base, 0) or base
			local extra = liftedProfit - baseline
			if extra > 0 then
				row.concentration = { extra = extra, points = lifted.option.concentration, quality = liftedQuality }
			end
		end
	end

	row.output = row.quality and entry.outputs[row.quality] or entry.outputs[entry.maxRank] or entry.outputs[1]
	row.saleEach = row.quality and sales[row.quality] or (row.output and salePrice(row.output.link, row.output.itemID))
	if row.saleInfo and row.saleInfo.soldToDisenchant and row.saleInfo.disenchantProceeds then
		local schem = entry.schematic
		local qtyMade = schem and (((schem.quantityMin or 1) + (schem.quantityMax or 1)) / 2) or 1
		row.saleEach = row.saleInfo.disenchantProceeds / (qtyMade > 0 and qtyMade or 1)
	elseif row.saleInfo and row.saleInfo.bop and row.output and ns.Prices.VendorSell then
		row.saleEach = ns.Prices.VendorSell(row.output.link, row.output.itemID)
	end
	row.group = groupOf(row.output and row.output.itemID)
	if row.output then
		local found = marketOf(row.output.link, row.output.itemID)
		row.listed, row.listedAge, row.soldPerDay = found.listed, found.listedAge, found.soldPerDay
		row.saleRate, row.saleRateFrom, row.saleRateSold, row.saleRateTotal =
			found.saleRate, found.saleRateFrom, found.saleRateSold, found.saleRateTotal
		row.trend = found.trend
		row.market = found.market
		row.vsMarket = found.vsMarket
	end

	local schematic = entry.schematic
	local made = schematic and (((schematic.quantityMin or 1) + (schematic.quantityMax or 1)) / 2) or 1
	if made <= 0 then made = 1 end

	if ns.CraftMetrics then
		row.disposal = row.output and ns.CraftMetrics.Disposal({
			link = row.output.link,
			itemID = row.output.itemID,
			made = made,
			sale = row.sale,
			saleInfo = row.saleInfo,
		}) or nil
		local mats
		if ns.Chains and ns.Chains.Active and ns.Chains.Active() then
			mats = {}
			for _, slot in ipairs(entry.slots) do
				local id = row.picks and row.picks[slot.slotIndex]
				if id then mats[#mats + 1] = { itemID = id, qty = slot.qty } end
			end
			for _, other in ipairs(entry.others) do
				local id = cheapestOther(other) or other.itemIDs[1]
				if id then mats[#mats + 1] = { itemID = id, qty = other.qty } end
			end
		end
		local isDE = row.disposal and row.disposal.method == "disenchant" or false
		row.craftTime = ns.CraftMetrics.TotalTime(entry.recipeID, mats, made, true, isDE)
		row.profitPerSec, row.effectiveProfit, row.effectiveTime = ns.CraftMetrics.ProfitPerSec(
			ns.db.countProcs and row.expected or row.profit, row.cost, row.procs, row.disposal, row.craftTime)
	end

	-- WoW Forever: what a skill point costs with it. The game only knows your skill
	-- for the profession window that's open, so only its fresh scan has one.
	-- An enchant, which makes nothing to sell, costs its materials.
	if ns.SKILLUPS and entry.character == nil then
		local cost, chance, color, points = ns.Skillups.Cost(entry.recipeID, row.cost or 0, row.sale,
			row.output and row.output.itemID, made)
		local rawCost = (chance and chance > 0) and ((row.cost or 0) / (chance * (points or 1))) or nil
		if color then row.skillup = { cost = cost, rawCost = rawCost, chance = chance, color = color, points = points } end
	end
	return row
end

-- What can change between redraws without a new price: the item's name once it
-- arrives, your sales, and the cooldown.
local function refreshRow(row)
	local entry = row.entry
	if row.output and not row.itemName then
		row.itemName = C_Item.GetItemNameByID(row.output.itemID)
		if not row.itemName then C_Item.RequestLoadItemDataByID(row.output.itemID) end
	end
	row.sortName = (row.itemName or entry.name or ""):lower()
	row.sold = ns.Sales.Sold(row.itemName or entry.name)
	row.cooldown = BestCrafts.IsMine(entry) and cooldownOf(entry.recipeID) or nil
end

-- Every recipe of the selected profession (live scan or saved scan priced live),
-- or with All characters on, every saved recipe across all characters.
-- Rows are priced once and kept until BestCrafts.Reprice.
function BestCrafts.Rows()
	local rows = {}
	if not effectiveCost then BestCrafts.Reprice() end
	local function add(entry)
		local row = priced[entry]
		if not row then
			row = priceEntry(entry)
			priced[entry] = row
		end
		refreshRow(row)
		rows[#rows + 1] = row
	end
	if ns.db and ns.db.bestAllCharacters then
		if scan then
			for _, entry in ipairs(scan.recipes) do add(entry) end
		end
		if ns.Scans and ns.Scans.Entries then
			for _, entry in ipairs(ns.Scans.Entries(scan and scan.professionID or nil)) do add(entry) end
		end
		return rows
	end
	local activeView = BestCrafts.View()
	if not activeView then return rows end
	if activeView.allMine then
		if scan then
			for _, entry in ipairs(scan.recipes) do add(entry) end
		end
		if ns.Scans and ns.Scans.Mine then
			for _, entry in ipairs(ns.Scans.Mine(scan and scan.professionID or nil)) do add(entry) end
		end
		return rows
	end
	if activeView.live and scan then
		for _, entry in ipairs(scan.recipes) do add(entry) end
		return rows
	end
	local entries = ns.Scans and ns.Scans.ForMe and ns.Scans.ForMe(activeView.professionID)
	for _, entry in ipairs(entries or {}) do add(entry) end
	return rows
end

-- The scan's entries by recipe, for BestCrafts.RowOf. Built again when the scan
-- changes or has more recipes.
local indexed, indexedCount, byRecipe

-- One of this character's recipes as a list row (see priceEntry), while the
-- profession window shows the profession that was scanned. Nil for a recipe the
-- scan doesn't have (yet).
function BestCrafts.RowOf(recipeID)
	if not (scan and ns.Blizzard.IsOwnProfession() and shownProfession() == scan.professionID) then return end
	if indexed ~= scan or indexedCount ~= #scan.recipes then
		indexed, indexedCount, byRecipe = scan, #scan.recipes, {}
		for _, entry in ipairs(scan.recipes) do byRecipe[entry.recipeID] = entry end
	end
	local entry = byRecipe[recipeID]
	if not entry then return end
	if not effectiveCost then BestCrafts.Reprice() end
	local row = priced[entry]
	if not row then
		row = priceEntry(entry)
		priced[entry] = row
	end
	return row
end

-- Which of this character's saved recipes take an item as a material:
-- itemID -> { entry ... }. Built again when a scan is saved.
local usedIn, usedInVersion

local function recipesUsing(itemID)
	-- Not before the game says who you are: your recipes are saved under your name.
	local _, myKey = ns.Ranks.Me()
	if not myKey then return end
	local version = ns.Scans.Version()
	if usedInVersion ~= version then
		usedIn, usedInVersion, bestWith = {}, version, {}
		local function add(id, entry)
			local list = usedIn[id]
			if not list then
				list = {}
				usedIn[id] = list
			end
			if list[#list] ~= entry then list[#list + 1] = entry end
		end
		for _, entry in ipairs(ns.Scans.Mine()) do
			for _, slot in ipairs(entry.slots) do
				for _, option in ipairs(slot.options) do add(option.itemID, entry) end
			end
			for _, other in ipairs(entry.others) do
				for _, id in ipairs(other.itemIDs) do add(id, entry) end
			end
		end
	end
	return usedIn[itemID]
end

-- How many crafts a chain can be: a material into a craft, that into another...
local MAX_CHAIN = 4

-- One craft of a chain: { name = the recipe's, itemID = what it makes,
-- professionID = the recipe's }.
local function chainStep(entry, row)
	return { name = entry.name, itemID = row.output and row.output.itemID, professionID = entry.professionID }
end

-- How many units of `itemID` a priced `row` uses, and what `row.cost` paid for
-- them (plus the basic-reagent portion that resourcefulness applies to).
local function inputUsage(entry, row, itemID)
	local qty, pricedCost, basicQty, basicPriced = 0, 0, 0, 0
	for _, slot in ipairs(entry.slots) do
		if row.picks and row.picks[slot.slotIndex] == itemID then
			local cost = (materialPrice(itemID) or 0) * slot.qty
			qty = qty + slot.qty
			pricedCost = pricedCost + cost
			basicQty = basicQty + slot.qty
			basicPriced = basicPriced + cost
		end
	end
	for _, other in ipairs(entry.others) do
		for _, id in ipairs(other.itemIDs) do
			if id == itemID then
				local _, price = cheapestOther(other)
				local cost = (price or 0) * other.qty
				qty = qty + other.qty
				pricedCost = pricedCost + cost
				if other.basic then
					basicQty = basicQty + other.qty
					basicPriced = basicPriced + cost
				end
				break
			end
		end
	end
	return qty, pricedCost, basicQty, basicPriced
end

-- Average items one craft of `entry` produces, including expected multicraft
-- extras when "Count procs" is on.
local function madePerCraft(entry, row)
	local schematic = entry.schematic
	local made = schematic and (((schematic.quantityMin or 1) + (schematic.quantityMax or 1)) / 2) or 1
	if made <= 0 then made = 1 end
	if ns.db.countProcs and row.procs and row.procs.chances then
		local mc = row.procs.chances.multicraft or 0
		local extra = row.procs.extraPerItem or 0
		if mc > 0 and extra > 0 then made = made * (1 + mc * extra) end
	end
	return made
end

-- With "Weigh best craft by sale rate" on: from this TSM sale rate up, a craft's
-- profit counts in full when the best craft is picked. Below it, in proportion:
-- at half of it, for half.
local FULL_SALE_RATE = 0.70

-- With "Weigh best craft by return" on: at this return (the profit as a share
-- of what the materials cost) a craft's profit counts as it is when the best
-- craft is picked. Above and below it, in proportion: at twice it, double, at
-- half of it, half. Never for more than MAX_RETURN_WEIGHT times the profit, which
-- is also what a craft whose materials cost nothing counts for.
local EVEN_RETURN = 0.25
local MAX_RETURN_WEIGHT = 4

-- What a craft's profit counts for when the best craft is picked: the profit,
-- or with those options on, less of it the worse what it makes sells, and more
-- or less of it with its return on `cost`, its materials'. Crafts whose
-- recommended disposal is Vendor or Disenchant always clear immediately (100%
-- sale rate). A loss counts as it is, and the sale rate leaves a profit as it
-- is when TSM has no rate for it.
local function scoreOf(profit, saleRate, cost, rateFrom, rateTotal, disposal)
	if profit <= 0 then return profit end
	local score = profit
	local method = disposal and disposal.method
	local instantSale = method == "vendor" or method == "disenchant"
	local effRate = instantSale and 1 or saleRate
	local minSamples = ns.Sales and ns.Sales.MIN_DECISION_SAMPLES or 3
	local minRate = ns.db and tonumber(ns.db.tipBestMinRate) or 0
	if minRate > 0 and (not (ns.Prices and ns.Prices.HasSaleRate) or ns.Prices.HasSaleRate()) then
		if not effRate or (not instantSale and rateFrom ~= "tsm" and (rateTotal or 0) < minSamples) then return nil end
		if math.floor(effRate * 100 + 0.5) < minRate then return nil end
	end
	if ns.db.tipBestWeigh and effRate and (instantSale or rateFrom == "tsm" or (rateTotal or 0) >= minSamples) then
		score = score * math.min(effRate / FULL_SALE_RATE, 1)
	end
	if ns.db.tipBestReturn then
		local weight = (cost or 0) > 0 and profit / cost / EVEN_RETURN or MAX_RETURN_WEIGHT
		score = score * math.min(weight, MAX_RETURN_WEIGHT)
	end
	return score
end

-- Whether a chain of `count` crafts that counts for `score` beats the best so
-- far: a higher score, or the same in fewer crafts.
local function beats(score, count, found)
	if not found or score > found.score then return true end
	return score == found.score and count < #found.steps
end

-- Walks crafting chains starting from `itemID` up to MAX_CHAIN crafts, carrying
-- the effective unit craft cost (`unitCost`, nil at depth 1) of the intermediate
-- produced by `pathSteps` so every intermediate step's real cost is folded into
-- the downstream craft's cost and profit instead of assuming it was bought.
-- `onPath` prevents cycles back to an item already on the chain.
local function bestFrom(itemID, unitCost, onPath, pathSteps, found)
	local entries = recipesUsing(itemID)
	if not entries then return found end
	local depth = #pathSteps + 1
	onPath[itemID] = true
	for _, entry in ipairs(entries) do
		local row = priced[entry]
		if not row then
			row = priceEntry(entry)
			priced[entry] = row
		end
		local made = row.output and row.output.itemID
		if row.unpriced == 0 and not (made and onPath[made]) then
			local stepCost, stepProfit, resAdjust, usable = row.cost or 0, nil, 0, true
			local tipDisposal = row.disposal
			local useDE = false
			local tipDEValue = nil
			if row.disposal and row.disposal.method == "disenchant" and row.disposal.deValue ~= nil then
				useDE = true
				tipDEValue = row.disposal.deValue
			elseif ns.db.tipBestDisenchant == true and row.output and row.output.link and ns.Prices and ns.Prices.Disenchant then
				local isBoP = ns.CraftMetrics and ns.CraftMetrics.IsBindOnPickup and ns.CraftMetrics.IsBindOnPickup(row.output.link, row.output.itemID)
				if not isBoP or (ns.CraftMetrics and ns.CraftMetrics.KnowsDisenchant and ns.CraftMetrics.KnowsDisenchant()) then
					local eachDE = ns.Prices.Disenchant(row.output.link)
					local schem = entry.schematic
					local qtyMade = schem and (((schem.quantityMin or 1) + (schem.quantityMax or 1)) / 2) or 1
					if eachDE and eachDE > 0 then
						local totalDE = eachDE * (qtyMade > 0 and qtyMade or 1)
						if totalDE > (row.sale or 0) then
							useDE = true
							tipDEValue = totalDE
							tipDisposal = { method = "disenchant", proceeds = totalDE, deValue = totalDE }
						end
					end
				end
			end
			local baseProfit
			if useDE and tipDEValue ~= nil then
				baseProfit = (row.saleInfo and row.saleInfo.soldToDisenchant)
					and (ns.db.countProcs and row.expected or row.profit)
					or (tipDEValue - (row.cost or 0)
						+ (ns.db.countProcs and row.procs and row.procs.resourcefulness or 0))
			else
				baseProfit = ns.db.countProcs and row.expected or row.profit
			end
			if unitCost == nil then
				stepProfit = baseProfit
			else
				local qty, pricedCost, basicQty, basicPriced = inputUsage(entry, row, itemID)
				if qty > 0 then
					local delta = qty * unitCost - pricedCost
					if math.abs(delta) < 1e-9 then delta = 0 end
					local basicDelta = basicQty * unitCost - basicPriced
					if math.abs(basicDelta) < 1e-9 then basicDelta = 0 end
					stepCost = math.max(0, stepCost + delta)
					if ns.db.countProcs and row.procs and row.procs.chances and (row.procs.chances.resourcefulness or 0) > 0 then
						resAdjust = row.procs.chances.resourcefulness * (row.procs.savedShare or 0) * basicDelta
					end
					stepProfit = baseProfit and (baseProfit - delta + resAdjust) or nil
				else
					usable = false
				end
			end
			if usable then
				-- Crafted and sold (or disenchanted when tipBestDisenchant is enabled).
				local score = stepProfit and scoreOf(stepProfit, row.saleRate, stepCost, row.saleRateFrom, row.saleRateTotal, tipDisposal)
				if score and beats(score, depth, found) then
					local steps = {}
					for i = 1, depth - 1 do steps[i] = pathSteps[i] end
					steps[depth] = chainStep(entry, row)
					found = { profit = stepProfit, cost = stepCost, score = score,
						saleRate = row.saleRate, saleRateFrom = row.saleRateFrom,
						saleRateSold = row.saleRateSold, saleRateTotal = row.saleRateTotal,
						disposal = tipDisposal,
						steps = steps }
				end
				-- Or crafted and put into another craft.
				if depth < MAX_CHAIN and made and recipesUsing(made) then
					local netCost = stepCost
					if ns.db.countProcs and row.procs then
						netCost = math.max(0, netCost - ((row.procs.resourcefulness or 0) + resAdjust))
					end
					local nextUnitCost = netCost / madePerCraft(entry, row)
					pathSteps[depth] = chainStep(entry, row)
					found = bestFrom(made, nextUnitCost, onPath, pathSteps, found)
					pathSteps[depth] = nil
				end
			end
		end
	end
	onPath[itemID] = nil
	return found
end

-- The most profitable craft a material leads to, for this character, going by
-- its saved recipes (every profession it has opened). That's a recipe that takes
-- `itemID`, or one further down a chain: a recipe that takes what such a recipe
-- makes, and so on, counting the real craft cost of every intermediate step
-- along the chain. { profit = of one craft of the last recipe through the chain,
-- cost = what that chain's materials cost,
-- score = what the profit counted for when it was picked (see scoreOf),
-- saleRate = TSM's for what that makes (nil without TSM), steps = the
-- crafts in order, each { name, itemID, professionID } }. Nil when no recipe
-- takes it, or none on the way has a profit to show (no price for what it makes,
-- or for one of its materials).
function BestCrafts.BestWith(itemID)
	if not recipesUsing(itemID) then return end
	local found = bestWith[itemID]
	if found == nil then
		if not effectiveCost then BestCrafts.Reprice() end
		found = bestFrom(itemID, nil, {}, {}, false)
		bestWith[itemID] = found
	end
	return found or nil
end

-- The rank-by-rank details for a row's tooltip: { rank, link, sale, listed } for
-- each rank the recipe makes, best first.
function BestCrafts.Ranks(row)
	local list = {}
	for rank = row.entry.maxRank, 1, -1 do
		local output = row.entry.outputs[rank]
		if output then
			list[#list + 1] = { rank = rank, link = output.link,
				sale = ns.Prices.Sale(output.link, output.itemID), listed = ns.Prices.Listed(output.link) }
		end
	end
	return list
end

-- The materials a row is priced with: { itemID, qty, price } ..., price nil
-- when it has none.
function BestCrafts.Materials(row)
	local list = {}
	for _, slot in ipairs(row.entry.slots) do
		local itemID = row.picks[slot.slotIndex]
		list[#list + 1] = { itemID = itemID, qty = slot.qty, price = ns.Prices.Material(itemID) }
	end
	for _, other in ipairs(row.entry.others) do
		local bestID, bestPrice = other.itemIDs[1], nil
		for _, itemID in ipairs(other.itemIDs) do
			local price = ns.Prices.Material(itemID)
			if price and (not bestPrice or price < bestPrice) then bestID, bestPrice = itemID, price end
		end
		list[#list + 1] = { itemID = bestID, qty = other.qty, price = bestPrice }
	end
	return list
end

-- The shopping list of an entry: a saved one's goes on its own character and
-- profession's, whichever window is open.
local function listNameOf(entry)
	if not entry.character then return ns.Shopping.ListName() end
	local name, profession = ns.Ranks.ListOwner(entry.character, entry.professionID)
	return ns.Shopping.ListName(profession, name)
end

-- What the shopping list needs for a row: the panel's model fields for what's
-- missing, buying the qualities the row is priced with, and the list it goes on.
function BestCrafts.ShoppingModel(row)
	local schematic, picks = row.entry.schematic, row.picks
	return {
		missing = ns.Model.Missing(schematic, {}, picks),
		missingFor = function(crafts) return ns.Model.Missing(schematic, {}, picks, crafts) end,
		shoppable = true,
		listName = listNameOf(row.entry),
		listSource = ns.Shopping.RecipeSource(row.entry.recipeID),
	}
end

---------------------------------------------------------------------------
-- Scanning again when what you can craft changes
---------------------------------------------------------------------------

local rescanQueued
local function queueRescan()
	if scan or active then scanStale = true end
	if rescanQueued or not scan then return end
	rescanQueued = true
	C_Timer.After(RESCAN_DELAY, function()
		rescanQueued = false
		if isWanted() then BestCrafts.Scan() end
	end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "SKILL_LINES_CHANGED", "TRAIT_CONFIG_UPDATED", "PROFESSION_EQUIPMENT_CHANGED", "NEW_RECIPE_LEARNED" }) do
	events:RegisterEvent(event)
end
events:SetScript("OnEvent", queueRescan)
