-- Craftonomics: startup, saved settings and the slash command.
--
-- Next to the profession window, shows your profit or loss on:
--   * a normal craft:    what the item sells for (minus the AH cut) minus the materials
--   * a crafting order:  the commission you receive minus the materials *you* supply
local ADDON_NAME, ns = ...

-- Fills in defaults and moves settings from older versions forward.
local function loadSettings()
	ns.Rename.BeforeDefaults() -- settings saved under the old name, Craft Profit, are in by now (see Rename.lua)
	CraftonomicsDB = CraftonomicsDB or {}
	local db = CraftonomicsDB
	-- Pre-release builds: one TSM price for everything, and a show/hide toggle.
	if db.source then
		db.matSource, db.saleSource, db.source = db.source, db.source, nil
	end
	db.shown = nil
	-- Up to 1.10 the button had a choice of where to send materials, Blizzard's
	-- recipe tracker included. Now it's on or off, plus which auction addon.
	if db.missingTarget then
		if db.missingTarget == "off" then db.shoppingButton = false end
		if db.missingTarget == "auctionator" or db.missingTarget == "tsm" then db.listAddon = db.missingTarget end
		db.missingTarget = nil
	end
	-- Up to 2.6 there was a "Most profit" crafting strategy.
	if db.craftStrategy == "profit" then db.craftStrategy = "highest" end
	-- WoW Forever has its own strategies; one saved before they existed is replaced.
	local known = false
	for _, strategy in ipairs(ns.STRATEGIES) do known = known or strategy[1] == db.craftStrategy end
	if db.craftStrategy and not known then db.craftStrategy = nil end
	if db.legacyCraftStrategy and ns.LEGACY_STRATEGIES then
		local legacyKnown = false
		for _, strategy in ipairs(ns.LEGACY_STRATEGIES) do
			legacyKnown = legacyKnown or strategy[1] == db.legacyCraftStrategy
		end
		if not legacyKnown then db.legacyCraftStrategy = nil end
	end
	-- Up to 3.1 "Use vendor prices" (on by default) was the other way around;
	-- up to 5.21.0 "Buy vendor items on the auction house" was a boolean (`vendorOnAH`).
	if db.useVendor == false then db.vendorOnAH = true end
	db.useVendor = nil
	if db.vendorBuy == nil and db.vendorOnAH ~= nil then
		db.vendorBuy = db.vendorOnAH and "ah" or "vendor"
	end
	db.vendorOnAH = nil
	-- The Ledger's "All time" was gone before it was ever released.
	if db.ledgerRange == 0 then db.ledgerRange = 90 end
	-- Up to 4.1 only where missing materials go was a choice. With Craftonomics
	-- picked for that, price scans follow too (bag right-click selling stays opt-in).
	if db.ahPrice == nil and db.listAddon == "own" then
		db.ahPrice = "own"
	end
	db.ahScan = nil -- a choice of its own before release, now part of ahPrice
	db.ahCancel = nil -- My auctions is always available on Craftonomics' side tab
	-- Up to 4.4 "Optimize concentration" was a checkbox, for the least concentration.
	if db.concentrationStrategy == nil and db.leastConcentration then
		db.concentrationStrategy = db.concentrationGoal == "gold" and "gold" or "least"
	end
	-- The last two were never released.
	db.leastConcentration, db.concentrationGoal, db.concentrationLast = nil, nil, nil
	db.listRateMin, db.listRateMax = nil, nil -- replaced by per-profession db.listRateByProf
	-- Up to 6.5.6 `auctionWindow` was a boolean for jumping to Shopping when it had items;
	-- now `ahOpenTab` selects which tab opens automatically at the auction house.
	if db.ahOpenTab == nil and db.auctionWindow then
		db.ahOpenTab = "shopping_items"
	end
	for key, value in pairs(ns.DEFAULTS) do
		if db[key] == nil then db[key] = value end
	end
	db.session = db.session or { total = 0, crafts = 0 }
	db.tsmOrders = db.tsmOrders or {} -- the Patron tab's running TSM search (see Patron.lua)
	db.listItems = db.listItems or {} -- what Craftonomics put on each Auctionator shopping list (see Shopping.lua)
	db.ownLists = db.ownLists or {} -- Craftonomics' own shopping lists (see Shopping.lua)
	db.permanentLists = db.permanentLists or {} -- Account-wide permanent shopping lists (see Shopping.lua)
	CraftonomicsCharDB = CraftonomicsCharDB or {}
	CraftonomicsCharDB.permanentLists = CraftonomicsCharDB.permanentLists or {} -- Character-bound permanent shopping lists
	-- What each recipe and order put on those lists and on Auctionator's (see Shopping.lua).
	db.listSources = db.listSources or {}
	db.listSources.own = db.listSources.own or {}
	db.listSources.auctionator = db.listSources.auctionator or {}
	db.sellHidden = db.sellHidden or {} -- items you hid from the Sell tab's list: itemID -> true (see Sell.lua)
	db.sellFavorites = db.sellFavorites or {} -- your favorites on that list: itemID -> true
	db.bestHidden = db.bestHidden or {} -- kinds of item the Best crafts list hides: group key -> true
	-- Best crafts columns you turned on or off (key -> true/false); the rest show as they do by default.
	db.bestColumns = db.bestColumns or {}
	-- All recipes columns you turned on or off (key -> true/false); the rest show as they do by default.
	db.recipesColumns = db.recipesColumns or {}
	-- The columns the Best crafts list sorts by after bestSort, in order: { key, ascending } each.
	db.bestSortMore = db.bestSortMore or {}
	db.bestIgnored = db.bestIgnored or {} -- recipes the Best crafts list hides: recipeID -> true
	db.bestPinned = db.bestPinned or {} -- recipes at the top of the Best crafts list: recipeID -> true
	db.bagDrops = db.bagDrops or {} -- learned patron/Moxie bag opens: bagItemID -> { opens, items, drops }
	db.seenPatronBags = db.seenPatronBags or {} -- non-sellable item rewards seen on patron orders: itemID -> true
	db.listRateByProf = db.listRateByProf or {} -- native recipe list Sale Rate filter per profession: baseProfID -> { min, max }
	db.listReturnByProf = db.listReturnByProf or {} -- native recipe list Return (%) filter per profession: baseProfID -> { min, max }
	db.listVsMarketByProf = db.listVsMarketByProf or {} -- native recipe list vs Mkt (%) filter per profession: baseProfID -> { min, max }
	db.listVendorByProf = db.listVendorByProf or {} -- native recipe list Sell to (vendor/ah/disenchant) filter per profession: baseProfID -> "vendor" | "ah" | "disenchant"
	return db
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("BANKFRAME_OPENED")
events:RegisterEvent("BANKFRAME_CLOSED")
events:RegisterEvent("TRADE_SKILL_SHOW")

-- Lightweight taint tracer: keeps the last 60 Craftonomics UI/AH breadcrumbs in
-- memory and, on ADDON_ACTION_FORBIDDEN/BLOCKED (or /crafto taint), scans Blizzard
-- frames with read-only issecurevariable() and saves the snapshot to ns.db.taintLog.
local TAINT_MAX_TRACE, TAINT_MAX_LOGS, TAINT_MAX_KEYS = 60, 10, 120
local taintTrace = {}

function ns.TaintTrace(tag)
	if #taintTrace >= TAINT_MAX_TRACE then table.remove(taintTrace, 1) end
	taintTrace[#taintTrace + 1] = string.format("%.2f %s", GetTime and GetTime() or 0, tostring(tag))
end

local function fieldTaintTag(tbl, key)
	local isSecVar = _G.issecurevariable
	if type(tbl) ~= "table" or not isSecVar then return "none" end
	local ok, sec, by = pcall(isSecVar, tbl, key)
	if not ok then return "?" end
	return sec and "sec" or ("TAINT:" .. tostring(by))
end

local function taintStatusTag()
	local bp = _G.BankFrame and _G.BankFrame.BankPanel
	local mgr = _G.ContainerFrameSettingsManager
	return "bt=" .. fieldTaintTag(bp, "bankType") .. " bs=" .. fieldTaintTag(mgr, "bagsShown")
end

local function isNoisyTooltipGlobal(ks)
	return ks:find("TooltipTextLeft%d+$") ~= nil or ks:find("TooltipTextRight%d+$") ~= nil
end

local function scanTableTaint(out, label, tbl, onlyMine)
	local isSecVar = _G.issecurevariable
	if type(tbl) ~= "table" or not isSecVar then return end
	for k in pairs(tbl) do
		local ok, sec, by = pcall(isSecVar, tbl, k)
		if ok and not sec and by then
			if not onlyMine or by == ADDON_NAME then
				local ks = tostring(k)
				if not (onlyMine and label == "_G" and (ks:find("^Craftonomics")
					or ks:find("^SLASH_CRAFTONOMICS") or ks:find("^LibAHFrame") or isNoisyTooltipGlobal(ks))) then
					out[#out + 1] = string.format("%s.%s (%s)", label, ks, tostring(by))
					if #out >= TAINT_MAX_KEYS then return end
				end
			end
		end
	end
end

local function scanBagButtonsTaint(out)
	local isSecVar = _G.issecurevariable
	if not isSecVar then return end
	local frames = { _G.ContainerFrameCombinedBags }
	for i = 1, 6 do frames[#frames + 1] = _G["ContainerFrame" .. i] end
	local seen = {}
	for _, cf in ipairs(frames) do
		if type(cf) == "table" and type(cf.Items) == "table" then
			for _, btn in ipairs(cf.Items) do
				if type(btn) == "table" then
					for k in pairs(btn) do
						local ok, sec, by = pcall(isSecVar, btn, k)
						if ok and not sec and by == ADDON_NAME then
							local ks = tostring(k)
							if not seen[ks] then
								seen[ks] = true
								out[#out + 1] = string.format("BagBtn.%s (%s)", ks, tostring(by))
								if #out >= TAINT_MAX_KEYS then return end
							end
						end
					end
				end
			end
		end
	end
end

local function captureTaint(reason, blockedFunc)
	local tainted = {}
	local globals = {
		"FRAME_THAT_OPENED_BAGS", "ContainerFrameItemButton_OnClick", "OpenAllBags", "CloseAllBags",
		"ToggleAllBags", "StaticPopup_Visible", "StaticPopup_Show", "StaticPopup_Hide",
		"HandleModifiedItemClick", "AuctionHouseFrame", "BankFrame", "ProfessionsFrame",
		"UIPanelWindows", "UISpecialFrames", "C_Container", "C_AuctionHouse",
	}
	local isSecVar = _G.issecurevariable
	if isSecVar then
		for _, g in ipairs(globals) do
			local ok, sec, by = pcall(isSecVar, g)
			if ok and not sec and by then
				tainted[#tainted + 1] = string.format("_G.%s (%s)", g, tostring(by))
			end
		end
	end
	local targets = {
		{ "AH", _G.AuctionHouseFrame },
		{ "AH.CommSell", _G.AuctionHouseFrame and _G.AuctionHouseFrame.CommoditiesSellFrame },
		{ "AH.ItemSell", _G.AuctionHouseFrame and _G.AuctionHouseFrame.ItemSellFrame },
		{ "AH.CommBuy", _G.AuctionHouseFrame and _G.AuctionHouseFrame.CommoditiesBuyFrame },
		{ "AH.ItemBuy", _G.AuctionHouseFrame and _G.AuctionHouseFrame.ItemBuyFrame },
		{ "AH.Browse", _G.AuctionHouseFrame and _G.AuctionHouseFrame.BrowseResultsFrame },
		{ "Bank", _G.BankFrame },
		{ "Bank.Panel", _G.BankFrame and _G.BankFrame.BankPanel },
		{ "Bank.TabMap", _G.BankFrame and _G.BankFrame.TabIDToBankType },
		{ "Bags", _G.ContainerFrameCombinedBags },
		{ "BagMgr", _G.ContainerFrameSettingsManager },
		{ "ItemBtnUtil", _G.ItemButtonUtil },
		{ "StackSplit", _G.StackSplitFrame },
		{ "Bag1", _G.ContainerFrame1 },
		{ "Bag2", _G.ContainerFrame2 },
		{ "Popup1", _G.StaticPopup1 },
		{ "Popup2", _G.StaticPopup2 },
		{ "Prof", _G.ProfessionsFrame },
		{ "C_Container", _G.C_Container },
		{ "C_AuctionHouse", _G.C_AuctionHouse },
		{ "UIPanelWindows", _G.UIPanelWindows },
	}
	if _G.AuctionHouseFrame and _G.AuctionHouseFrame.Tabs then
		for i, tab in ipairs(_G.AuctionHouseFrame.Tabs) do
			targets[#targets + 1] = { "AH.Tab" .. i, tab }
		end
	end
	for _, pair in ipairs(targets) do
		if #tainted >= TAINT_MAX_KEYS then break end
		scanTableTaint(tainted, pair[1], pair[2], false)
	end
	if #tainted < TAINT_MAX_KEYS then scanBagButtonsTaint(tainted) end
	if #tainted < TAINT_MAX_KEYS then scanTableTaint(tainted, "_G", _G, true) end
	local traceCopy = {}
	for i = 1, #taintTrace do traceCopy[i] = taintTrace[i] end
	local snap = {
		at = time and time() or 0,
		reason = reason,
		func = blockedFunc,
		ahOpen = _G.AuctionHouseFrame and _G.AuctionHouseFrame.IsShown and _G.AuctionHouseFrame:IsShown() or false,
		bankOpen = _G.BankFrame and _G.BankFrame.IsShown and _G.BankFrame:IsShown() or false,
		merchantOpen = _G.MerchantFrame and _G.MerchantFrame.IsShown and _G.MerchantFrame:IsShown() or false,
		inCombat = InCombatLockdown and InCombatLockdown() or false,
		bankType = fieldTaintTag(_G.BankFrame and _G.BankFrame.BankPanel, "bankType"),
		tainted = tainted,
		trace = traceCopy,
	}
	if ns.db then
		ns.db.taintLog = ns.db.taintLog or {}
		ns.db.taintLog[#ns.db.taintLog + 1] = snap
		while #ns.db.taintLog > TAINT_MAX_LOGS do table.remove(ns.db.taintLog, 1) end
	end
	return snap
end

local function reportTaint(snap)
	local say = ns.Shopping and ns.Shopping.Say or print
	local count = #snap.tainted
	say(string.format("Taint scan (%s%s): %d tainted key(s) found. Saved to CraftonomicsDB.taintLog.",
		snap.reason, snap.func and (" -> " .. tostring(snap.func)) or "", count))
	for i = 1, math.min(count, 10) do
		say("  " .. snap.tainted[i])
	end
	if count > 10 then say(string.format("  ...and %d more (see SavedVariables).", count - 10)) end
end

local TRACE_EVENTS = {
	AUCTION_HOUSE_SHOW = "ah:open",
	AUCTION_HOUSE_CLOSED = "ah:close",
	BANKFRAME_OPENED = "bank:open",
	BANKFRAME_CLOSED = "bank:close",
	TRADE_SKILL_SHOW = "prof:open",
}

events:SetScript("OnEvent", function(self, event, ...)
	if event == "ADDON_ACTION_FORBIDDEN" or event == "ADDON_ACTION_BLOCKED" then
		local addon, func = ...
		if addon == ADDON_NAME then captureTaint(event, func) end
		return
	end
	local traceTag = TRACE_EVENTS[event]
	if traceTag then
		ns.TaintTrace(traceTag .. " " .. taintStatusTag())
		if event == "BANKFRAME_OPENED" and C_Timer and C_Timer.After then
			C_Timer.After(0, function() ns.TaintTrace("bank:open+0 " .. taintStatusTag()) end)
		end
		return
	end
	if event == "PLAYER_ENTERING_WORLD" then
		-- A fresh login (or another character) starts a new session; /reload keeps
		-- the running total.
		local isInitialLogin = ...
		if isInitialLogin then
			if ns.SessionLog and ns.SessionLog.Reset then
				ns.SessionLog.Reset()
			else
				ns.db.session = { total = 0, crafts = 0 }
			end
			ns.db.tsmOrders = {}
		elseif ns.SessionLog and ns.SessionLog.Ensure then
			ns.SessionLog.Ensure()
		end
		self:UnregisterEvent("PLAYER_ENTERING_WORLD")
		return
	end

	local name = ...
	if name == ADDON_NAME then
		ns.db = loadSettings()
		-- No multicraft or resourcefulness here: nothing for procs to add.
		if not ns.QUALITY_CRAFTING then ns.db.countProcs = false end
		ns.Ranks.Init()
		ns.SavedPrices.Init()
		ns.Sales.Init()
		if ns.SessionLog and ns.SessionLog.Ensure then ns.SessionLog.Ensure() end
		ns.Ledger.Init()
		if ns.Results and ns.Results.Init then ns.Results.Init() end
		if ns.Gone then ns.Gone.Init() end -- a file added while the game runs only loads after a restart
		if ns.CraftQueue then ns.CraftQueue.Init() end
		ns.Procs.Init()
		ns.Minimap.Init()
		ns.Options.Create()
	end
	-- The profession window loads on demand; attach to it when it appears.
	if name == "Blizzard_Professions" or (name == ADDON_NAME and C_AddOns.IsAddOnLoaded("Blizzard_Professions")) then
		ns.Panel.Init()
		ns.Patron.Init()
		ns.Best.Init()
		ns.Craft.Init()
		ns.BestCraftsList.Init()
		if ns.Unlearned then ns.Unlearned.Init() end -- a new file: only there after a restart
		if ns.RecipeProfit then ns.RecipeProfit.Init() end -- a new file: only there after a restart
		if ns.Skillups and ns.Skillups.Init then ns.Skillups.Init() end
	end
	if ns.Panel.Frame() then self:UnregisterEvent("ADDON_LOADED") end
end)

SLASH_CRAFTONOMICS1 = "/craftonomics"
SLASH_CRAFTONOMICS2 = "/cn"
SLASH_CRAFTONOMICS3 = "/crafto"
SlashCmdList.CRAFTONOMICS = function(msg)
	-- Testing: /craftonomics testquality <rank> (or "off") pretends every patron
	-- order needs at least that rank, to see orders you can't reach.
	local command, value = (msg or ""):lower():match("^%s*(%S+)%s*(%S*)")
	if command == "testquality" then
		local rank = tonumber(value)
		ns.Planner.SetTestMinQuality(rank)
		ns.Shopping.Say(rank and string.format("Testing: every patron order now needs at least rank %d. /reload or /craftonomics testquality off to stop.", rank)
			or "Testing off: patron orders use their real minimum quality.")
		return
	end
	if command == "testconcentration" then
		-- Testing: pretend you have this much concentration.
		local amount = tonumber(value)
		ns.Planner.testConcentration = amount
		ns.Shopping.Say(amount and string.format("Testing: pretending you have %d concentration. /reload or /craftonomics testconcentration off to stop.", amount)
			or "Testing off: your real concentration is used.")
		return
	end
	if command == "testproc" then
		-- Testing: shows the proc animation without crafting.
		local where = ns.Results.TestProc()
		ns.Shopping.Say(where and string.format("Testing: a made-up resourcefulness proc on the %s.",
			where == "list" and "Patron tab" or "panel")
			or "Testing: open your profession window (or its Patron tab) first.")
		return
	end
	if command == "testprocs" then
		-- Testing: the open recipe's multicraft and resourcefulness, as the game sends them.
		if not ns.Procs.Explain() then ns.Shopping.Say("Testing: pick a recipe on the crafting page first.") end
		return
	end
	if command == "testnotice" then
		-- Testing: the Best crafts list's old prices notice, now.
		if not ns.BestCraftsList.TestNotice() then ns.Shopping.Say("Testing: open the Best crafts list first.") end
		return
	end
	if command == "minimap" then
		ns.Options.Set("minimap", not ns.db.minimap)
		ns.Shopping.Say(ns.db.minimap and "Minimap button shown." or "Minimap button hidden. /crafto minimap shows it again.")
		return
	end
	if command == "ledger" then
		ns.LedgerWindow.Toggle()
		return
	end
	if command == "session" or command == "log" then
		if ns.SessionLogWindow then ns.SessionLogWindow.Toggle() end
		return
	end
	if command == "recipes" then
		-- Every profession's recipes and how they sell.
		ns.AllRecipesWindow.Toggle()
		return
	end
	if command == "ah" or command == "browse" then
		-- Offline Auction House: search cached prices from anywhere.
		if ns.PriceBrowser then
			local rest = (msg or ""):match("^%s*%S+%s*(.-)%s*$")
			ns.PriceBrowser.Toggle(rest)
		end
		return
	end
	if command == "shop" or command == "sell" or command == "auctions" or command == "prices" then
		-- The auction house window, on its Shopping list, Sell, My auctions or Prices tab.
		ns.ShoppingList.Toggle(command)
		return
	end
	if command == "sniper" then
		if ns.AHTabs and ns.AHTabs.IsActive and ns.AHTabs.IsActive() then
			ns.AHTabs.Select("sniper")
		elseif ns.AuctionSearch and ns.AuctionSearch.IsOpen and ns.AuctionSearch.IsOpen() then
			ns.Shopping.Say("Switch to Blizzard's auction house window to use Sniper.")
		else
			ns.Shopping.Say("Open the auction house to use Sniper.")
		end
		return
	end
	if command == "queue" then
		if ns.CraftQueue and ns.CraftQueue.Enabled() and ns.CraftQueueWindow then
			ns.CraftQueueWindow.Toggle()
		else
			ns.Shopping.Say("Craft Queue is unavailable right now.")
		end
		return
	end
	if command == "scan" then
		-- Craftonomics' own price scan, at the auction house.
		local started, problem = ns.PriceScan.Start()
		ns.Shopping.Say(started and "Scanning the auction house for prices..." or problem)
		return
	end
	if command == "testscan" then
		-- Testing: where Craftonomics' own price scan stands.
		ns.PriceScan.Explain()
		return
	end
	if command == "testsell" then
		-- Testing: why the Sell tab couldn't fill in the game's own sell page.
		ns.Sell.Explain()
		return
	end
	if command == "testauctions" then
		-- Testing: what the game says about your auctions, for the My auctions tab.
		ns.Auctions.Explain()
		return
	end
	if command == "testshop" then
		-- Testing: why the last shopping list click searched the auction house by name.
		ns.ShoppingList.Explain()
		return
	end
	if command == "testledger" then
		-- Testing: made-up records in the Ledger window. Nothing is saved.
		ns.Shopping.Say(ns.LedgerWindow.ToggleDemo() and "Testing: the Ledger shows made-up records. /craftonomics testledger again goes back to yours."
			or "Testing off: the Ledger shows your records.")
		return
	end
	if command == "best" then
		ns.BestCraftsList.Toggle()
		return
	end
	if command == "testrank" then
		-- Testing: the open order next to Craft Rank's numbers for its recipe.
		if not ns.Ranks.Explain() then ns.Shopping.Say("Testing: open a crafting order first.") end
		return
	end
	if command == "testbest" then
		-- Testing: each step the Best crafts scan takes with the crafting page's recipe.
		if not ns.BestCrafts.Explain() then ns.Shopping.Say("Testing: open a recipe on the crafting page first.") end
		return
	end
	if command == "testplan" then
		-- Testing: every material mix the crafting page's plan tries, and its rank.
		if not ns.Planner.Explain() then ns.Shopping.Say("Testing: open a recipe on the crafting page first.") end
		return
	end
	if command == "bags" or command == "rewards" then
		if ns.QUALITY_CRAFTING and ns.Options.OpenBagDrops then
			ns.Options.OpenBagDrops()
		else
			ns.Shopping.Say("Learned patron bag drops are only used on Retail.")
		end
		return
	end
	if command == "testbags" then
		if ns.Gone and ns.Gone.ExplainBags then ns.Gone.ExplainBags() end
		return
	end
	if command == "taint" or command == "testtaint" then
		if value == "clear" then
			if ns.db then ns.db.taintLog = nil end
			ns.Shopping.Say("Cleared saved taint debug log.")
		else
			reportTaint(captureTaint("manual"))
		end
		return
	end
	ns.Options.Open()
end
