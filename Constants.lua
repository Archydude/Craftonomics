-- Craftonomics: values shared by every file. Change them here, not inline.
local _, ns = ...

-- The auction house keeps 5% of every sale.
ns.AH_CUT = 0.05
-- The Goblin Neutral AH (Booty Bay, Gadgetzan, Everlook) keeps 15% of every sale.
ns.NEUTRAL_AH_CUT = 0.15
-- The item every caged battle pet is, on the auction house and in your bags.
ns.PET_CAGE_ITEM = 82800

-- Whether this game has Dragonflight's crafting: material and item qualities
-- (ranks), multicraft, resourcefulness and concentration. Retail does; WoW
-- Forever (game version 1.x) doesn't, so the crafting strategy and procs stay
-- out of sight there.
ns.QUALITY_CRAFTING = select(4, GetBuildInfo()) >= 100000

-- This character's display name: "Name" on Retail/Classic, and "First Last" on
-- WoW Forever, where UnitName("player") returns the first and second name as
-- two values (elsewhere the second return is realm, always nil for "player").
function ns.PlayerName()
	local first, last = UnitName("player")
	if not first or first == "" then return nil end
	if last and last ~= "" then return first .. " " .. last end
	return first
end

-- The picture for a recipe that makes no item (an enchant on WoW Forever), or
-- that the game gives none or its question mark: a scroll.
ns.SCROLL_ICON = "Interface\\Icons\\INV_Scroll_03"
local QUESTION_MARK_ICON = 134400

-- Shared icon texture paths and markup helper.
ns.ICONS = {
	VENDOR = "Interface\\GossipFrame\\VendorGossipIcon",
	AH = "Interface\\Minimap\\Tracking\\Auctioneer",
	BANK = "Interface\\Minimap\\Tracking\\Banker",
	DISENCHANT = "Interface\\Icons\\INV_Enchant_Disenchant",
	SEARCH = "Interface\\Common\\UI-Searchbox-Icon",
	SORT_ARROW_ATLAS = "auctionhouse-ui-sortarrow",
	SORT_ARROW_FILE = "Interface\\Buttons\\UI-SortArrow",
}

function ns.IconMarkup(path, size)
	return string.format("|T%s:%d|t", path, size or 14)
end

-- Shared bag / bank container index helpers.
ns.Bags = {}

function ns.Bags.MaxBagSlot()
	return _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or _G.NUM_BAG_SLOTS or 4
end

function ns.Bags.PlayerBags()
	local BagIndex = Enum and Enum.BagIndex or {}
	local bags = { BagIndex.Backpack or 0 }
	for i = 1, ns.Bags.MaxBagSlot() do
		bags[#bags + 1] = BagIndex["Bag_" .. i] or i
	end
	if BagIndex.ReagentBag then bags[#bags + 1] = BagIndex.ReagentBag end
	return bags
end

function ns.Bags.BankBags()
	local BagIndex = Enum and Enum.BagIndex or {}
	local bags = {}
	for i = 1, 10 do
		local id = BagIndex["CharacterBankTab_" .. i]
		if id then bags[#bags + 1] = id end
	end
	if #bags == 0 then
		bags[1] = BagIndex.Bank or _G.BANK_CONTAINER or -1
		local numBags = ns.Bags.MaxBagSlot()
		for i = 1, _G.NUM_BANKBAGSLOTS or 6 do
			bags[#bags + 1] = BagIndex["BankBag_" .. i] or (numBags + i)
		end
		if BagIndex.Reagentbank then bags[#bags + 1] = BagIndex.Reagentbank end
	end
	return bags
end

-- A recipe's picture as the game gave it, or the scroll in place of none or the
-- question mark.
function ns.RecipeIcon(icon)
	if not icon or icon == 0 or icon == "" or icon == QUESTION_MARK_ICON then return ns.SCROLL_ICON end
	return icon
end

-- How long an auction can last, by the game's number for it: Retail's, or WoW Forever's.
ns.AUCTION_DURATIONS = ns.QUALITY_CRAFTING and { "12 hours", "24 hours", "48 hours" } or { "2 hours", "8 hours", "24 hours" }
-- Choices for how long the Sell tab starts a newly picked item on: the last one
-- you used, or always the same one (the game's number for it, as text).
ns.SELL_DEFAULT_CHOICES = { { "last", "The last one you used" } }
for index, text in ipairs(ns.AUCTION_DURATIONS) do
	ns.SELL_DEFAULT_CHOICES[#ns.SELL_DEFAULT_CHOICES + 1] = { tostring(index), text }
end
-- Choices for which auction duration estimates expected deposits when counting fees or showing Market details.
ns.DEPOSIT_DURATION_CHOICES = { { "sell", "Sell tab's duration" } }
for index, text in ipairs(ns.AUCTION_DURATIONS) do
	ns.DEPOSIT_DURATION_CHOICES[#ns.DEPOSIT_DURATION_CHOICES + 1] = { tostring(index), text }
end

-- Panel layout, in pixels before the panel's own scale.
ns.Layout = {
	WIDTH = 380,
	LINE_HEIGHT = 19,                  -- smallest row height
	PAD_TOP = 10,                      -- panel edge to the first row
	PAD_BOTTOM = 10,
	PAD_SIDE = 12,                     -- panel edge to the text
	GAP = 6,                           -- extra space that sets a row apart
	DIVIDER_GAP = 3,                   -- space above and below a divider line
	GEAR_SPACE = 40,                   -- room kept for the options and close buttons on the first row
	ICON_SIZE = 18,                    -- item, currency and quality icons in the text
	DEFAULT_POS = { x = 36, y = -60 }, -- from the profession window's top-right corner
	BORDER = { 0.66, 0.55, 0.32, 1 },  -- the panel's border: bronze
}

-- Text colors, as |c codes (alpha + RGB).
ns.Colors = {
	muted = "ff888888",     -- secondary text and notes
	profit = "ff33ff33",
	loss = "ffff4444",
	warning = "ffff6666",   -- "no price" and similar problems
	simulated = "ff66ccff", -- what-if qualities
	heading = "ffffd100",   -- the game's gold
	missing = "ffffaa33",
	good = "ff88ff88",
	secondSort = "ff66ccff", -- the header of the column a list sorts by second: light blue
	thirdSort = "ff88ff88",  -- and third: light green
	cheap = "ff33ff33",      -- tooltips' lowest auction well below market value
	expensive = "ff66ccff",  -- and well above it
}

function ns.Color(key, text)
	local code = ns.Colors[key]
	return code and ("|c" .. code .. text .. "|r") or tostring(text or "")
end

-- "profit" for zero or more, "loss" below zero.
function ns.AmountColor(amount)
	return amount >= 0 and "profit" or "loss"
end

-- Replaces Blizzard's mottled rock/marble window and inset backgrounds with the
-- smooth Auction House slate textures used by Auctionator's tabs.
local AH_INSET_ATLAS = "auctionhouse-background-index"
local AH_FRAME_ATLAS = "auctionhouse-background-sell-right"

local function applyBackgroundAtlas(texture, atlas)
	if not (texture and texture.SetAtlas) then return end
	if not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)) then return end
	texture:SetAtlas(atlas, false)
	if texture.SetHorizTile then texture:SetHorizTile(false) end
	if texture.SetVertTile then texture:SetVertTile(false) end
	if texture.SetVertexColor then texture:SetVertexColor(1, 1, 1, 1) end
end

function ns.StyleInset(inset)
	if not inset then return end
	applyBackgroundAtlas(inset.Bg or inset.InsetBg, AH_INSET_ATLAS)
end

function ns.StyleWindow(frame)
	if not frame then return end
	applyBackgroundAtlas(frame.Bg, AH_FRAME_ATLAS)
	if frame.Inset then ns.StyleInset(frame.Inset) end
	if frame.InsetBg then applyBackgroundAtlas(frame.InsetBg, AH_INSET_ATLAS) end
end

-- Saved settings and their defaults.
ns.DEFAULTS = {
	crafting = true,      -- show on the normal crafting page
	panelAuto = true,     -- the panel opens by itself with the profession window; off: only from its button there
	orders = true,        -- show on crafting orders
	listProfit = true,    -- each recipe's profit/cost on its row of the game's recipe list
	listMetric = "profit", -- what each recipe row of the game's recipe list shows: "profit" | "profitPerSec" | "cost" | "skillup" | "rawSkillup"
	disenchant = true,    -- the panel's disenchant value for weapons and armor
	panelExpectedDeposit = false, -- the panel's expected lost AH deposits based on sale rate
	marketOpen = true,    -- the panel's Market details are open (a click on their heading closes them)
	locked = false,
	scale = 1,
	precision = "silver", -- smallest coin shown: "copper" | "silver" | "gold"
	-- "auto" | "tsm" | "auctionator" | "own" (Craftonomics' scan) | "fresh" (TSM, Auctionator's scan or
	-- Craftonomics', whichever is newest; see Prices.lua)
	provider = "auto",
	-- Market metrics source: "tsm" (TradeSkillMaster, falls back to Craftonomics without TSM) |
	-- "own" (Craftonomics / Auctionator scan history + personal sale rate)
	metricsSource = "tsm",
	matSource = "dbmarket",
	saleSource = "dbmarket",
	scanSalePrice = "lowest", -- Auctionator / Craftonomics scan price for crafted items: "lowest" | "market" | "lower"
	vendorBuy = "vendor", -- how vendor-sold materials are priced and bought: "vendor" | "ah" | "cheapest" (see VENDOR_BUY_CHOICES)
	saveTSMPrices = false, -- characters with TSM save its prices for the ones without it (see SavedPrices.lua)
	saveItems = "recipes", -- which items' prices they save (see ns.SAVE_ITEMS_CHOICES)
	ahCut = true,
	vendorFloor = true,              -- use vendor sell price as floor when it beats net AH proceeds
	disenchantFloor = false,         -- use disenchant value as sale price (and recommend Disenchant) when it beats AH and vendor
	subtractExpectedDeposit = false, -- subtract expected lost AH deposits from sale proceeds
	depositDuration = "sell",        -- duration used for expected deposit: "sell" | "1" | "2" | "3"
	procFx = true,        -- animate multicraft / resourcefulness procs
	procSound = true,     -- coin sound on procs
	showSession = true,   -- show the total of this session's crafts
	shoppingButton = true, -- the Shopping list button, and the shopping buttons on the Patron tab
	listAddon = "auctionator", -- materials go to: "auctionator" (the own list without it) | "tsm" | "own" (see Shopping.ListTarget)
	listPerCharacter = true,   -- a separate shopping list for each character
	listPerProfession = true,  -- and/or for each profession
	checkOff = true,           -- take materials off the shopping list as you get them
	checkOffWhen = "buy",      -- when auction purchases come off the list: "buy" (immediately on AH purchase) | "mailbox" (when looted from mailbox)
	-- Which addon handles each auction house role: "auctionator" | "own" (and "blizzard" for ahSell; see ns.UsesOwn)
	ahSell = "blizzard",       -- bag right-click selling: "own" opens Craftonomics Sell; "blizzard"/"auctionator" leaves it to Blizzard/Auctionator
	ahPrice = "auctionator",   -- auto price scans: "own" lets Craftonomics' scan start by itself at the auction house
	auctionWindow = false,     -- legacy boolean (migrated to ahOpenTab = "shopping_items")
	ahOpenTab = "blizzard",    -- which tab opens automatically at the AH: "blizzard" | "last" | "shop" | "sell" | "auctions" | "sniper" | "prices" | "shopping_items"
	auctionTab = "sell",       -- the mode it was last on at the auction house: "shop" | "sell" | "auctions" | "sniper" | "prices"
	sniperCategory = "all",    -- Sniper scan category ("all" | "tradegoods" | "consumable" | "recipe" | ...)
	sniperCurrentExp = ns.QUALITY_CRAFTING == true, -- Retail Sniper: filter to Current Expansion only by default
	sniperMaxVsMarket = -30,   -- Sniper: maximum vs Mkt % to show (e.g. -30 = at least 30% below market)
	sniperMinProfit = ns.QUALITY_CRAFTING and 500000 or 1000, -- Sniper: minimum net flip profit per unit in copper (50g Retail / 10s Forever)
	sniperMinSaleRate = 0,     -- Sniper: minimum sale rate (0..1; 0 = any)
	sniperMinQuality = 1,      -- Sniper: minimum item quality (1 = Common+, skips grey vendor trash)
	sniperContinuous = false,  -- Sniper: automatically repeat scanning after a short pause
	sniperSound = true,        -- Sniper: play an alert sound when new deals appear
	sniperSkipGear = false,    -- Sniper: skip gear items with item levels
	sniperTransmog = "all",    -- Sniper: transmog filter ("all" | "uncollected" | "source" | "collected")
	sniperUsableOnly = false,  -- Sniper: usable by this character only
	sniperMaxBuyout = 0,       -- Sniper: maximum buyout price per unit in copper (0 = any)
	sniperCollectorMode = false, -- Sniper: collector mode ignores Market Value, vs Mkt and Min profit
	sellDuration = 0,          -- how long auctions posted from the Sell tab last, by the game's number for it (0: not chosen yet, so the game's own choice)
	sellDefault = "last",      -- what a newly picked item starts on: "last" | "1" | "2" | "3" (see ns.SELL_DEFAULT_CHOICES)
	sellSort = "name",         -- the column the Sell tab's list is sorted by: "name" | "price" | "rate" | "amount"
	sellSortAscending = true,  -- and whether that's A to Z or lowest first
	patronList = true,    -- Craftonomics' columns, buttons and footer on the Patron tab's order list
	recipesExpansion = false,  -- Retail: the expansion the All recipes window lists, by the game's number (false: the newest)
	recipesRank = "highest",   -- Retail: recipes with ranks are priced at their "highest" rank with the best materials, or their "lowest" with the cheapest
	recipesProfitable = false, -- the All recipes window lists only the recipes that make gold
	recipesMinNet = false,     -- only the ones whose net profit is at least this, in copper (false: any),
	recipesRateMin = false,    -- and only the ones whose TSM sale rate is at least this, in percent (false: any),
	recipesRateMax = false,    -- and at most this
	recipesSellTo = false,     -- recommended sale method filter: false (all) or { ah = true, ... }
	recipesView = "list",      -- what the All recipes window shows: the "list", or a heatmap of "crafted" items or of "materials"
	patronSort = false,   -- the Patron tab sorted by profit: "desc" | "asc", or false for Blizzard's sort
	concentrationFor = "profit", -- patron orders that need concentration get it by: "profit" | "knowledge", or "none" of it
	concentrationStrategy = "none", -- crafting page auto-concentrate & material picks: "none" | "cheapest" | "least" | "gold"
	patronMaterials = "cheapest", -- patron orders' material qualities: "cheapest" | "owned" (see ns.PATRON_MATERIALS_CHOICES)
	patronReach = "materials",    -- reaching an order's minimum quality: "materials" | "concentration" first
	nextLosing = true,    -- the Patron tab's Next order button goes on to orders that lose gold
	countPatronBags = false, -- include learned live-AH value of patron bags and Moxie in order profits
	bestMaterials = false, -- "Use Craftonomics Reagents" on the order form and crafting page: put them in every order or recipe you open
	craftStrategy = ns.QUALITY_CRAFTING and "highest" or "buy", -- what the crafting page and Best crafts list craft (see ns.STRATEGIES)
	legacyCraftStrategy = "buy", -- Retail: crafting strategy for legacy (Classic-Shadowlands) recipes (see ns.LEGACY_STRATEGIES)
	chainCooldowns = false, -- allow cooldown-locked recipes (transmutes, Mooncloth) when crafting or pricing materials under Craft myself / Cheapest way
	scanReminder = true,  -- remind you to scan the auction house when Auctionator's or Craftonomics' prices are old
	autoScan = true,      -- Craftonomics' own price scan starts by itself at the auction house (see PriceScan.lua)
	minimap = true,       -- the minimap button (its position is in minimapIcon, kept by LibDBIcon)
	countProcs = true,    -- multicraft and resourcefulness count in the Best crafts list
	rankTooltip = true,   -- best rank you can craft, on crafted items' tooltips
	priceTooltip = true,  -- saved TSM prices on item tooltips, on characters without TSM
	-- On item tooltips: what a vendor charges and pays, the auction price, the auction house deposit
	tipVendorBuy = true,
	tipVendorSell = true,
	tipDisenchant = true, -- item tooltips: disenchant value for uncommon-to-epic weapons and armor (TSM or Auctionator)
	tipAuction = true,
	tipMarketValue = true, -- item tooltips: 14-day Market Value when not already pricing from TSM
	tipCraftCost = true,
	tipOwnedCraftCost = true, -- item tooltips: average materials cost per item of still-owned crafted batches from your Ledger
	tipCraftVsAH = true,  -- item tooltips: Craft Cost against auction price, with Craft or Buy
	tipDeposit = true,
	tipExpectedDeposit = false, -- item tooltips: expected lost AH deposits based on sale rate
	tipSaleRate = true,   -- item tooltips: TSM's sale rate
	tipSoldPerDay = true, -- item tooltips: TSM's region-wide daily sales (inline with TSM Sale Rate)
	tipTrend = true,      -- item tooltips: market value against historical price (TSM or scan history)
	tipLowest = true,     -- item tooltips: lowest auction against market value, with Cheap or Expensive
	tipBestCraft = true,  -- item tooltips: for a material, your most profitable recipe that takes it
	tipBestDisenchant = false, -- picking that recipe, also consider crafting gear to disenchant it (100% sale rate)
	tipBestRate = "shift", -- that recipe's TSM sale rate under it: while holding "shift" | "always" | "never"
	tipBestWeigh = false, -- picking that recipe, a profit counts for less the worse what it makes sells (TSM sale rate under 70%)
	tipBestMinRate = 0,   -- picking that recipe, skip recipes whose sale rate is below this percent (0 = off)
	tipBestShowReturn = "shift", -- that recipe's return under it: while holding "shift" | "always" | "never"
	tipRecipe = true,     -- item tooltips: for a recipe item (pattern, plan...), what one craft of its recipe makes
	tipWaylaidCrate = false, -- WoW Forever: item tooltips: compare accepted Waylaid Crate material fills (cheapest first)
	tipBestReturn = false, -- picking that recipe, a profit counts for more or less with its return on the materials' cost
	rankConcentration = true, -- add the concentration that rank takes
	rankCharacters = "all", -- whose ranks: "all" your characters | "current" one
	bestSort = "profit",  -- the Best crafts list's sort: "profit" | "plain" | "procs" | "cost" | "gold" | "perPoint" | "listed" | "sold" | "crafter" | "name"
	bestSortAscending = false,
	bestFontSize = 12,    -- Best crafts window text size in pt (12..20)
	bestAllCharacters = false, -- the Best crafts list shows your other characters' and professions' recipes
	bestProfitableOnly = false, -- the Best crafts list hides recipes that don't make a profit
	bestMinNet = false,   -- only recipes whose shown profit is at least this, in copper (false: any)
	bestRateMin = false,  -- only recipes whose effective sale rate is at least this, in percent (false: any)
	bestRateMax = false,  -- and at most this
	bestCanCraft = false, -- the Best crafts list hides recipes you're short of materials for
	bestSellTo = false,   -- recommended sale method filter: false (all) or { ah = true, ... }
	bestShowIgnored = false, -- the Best crafts list shows the recipes you ignored, in grey
	showUnlearned = false, -- WoW Forever: show unlearned recipes in the profession list
	ledgerRange = 30,     -- the Ledger window's days
}

-- Patron order rewards that give profession knowledge: itemID -> points each.
ns.KNOWLEDGE_ITEMS = {
	[246320] = 1, [246321] = 2, -- Alchemy (Flicker, Glimmer)
	[246322] = 1, [246323] = 2, -- Blacksmithing
	[246324] = 1, [246325] = 2, -- Enchanting
	[246326] = 1, [246327] = 2, -- Engineering
	[246328] = 1, [246329] = 2, -- Inscription
	[246330] = 1, [246331] = 2, -- Jewelcrafting
	[246332] = 1, [246333] = 2, -- Leatherworking
	[246334] = 1, [246335] = 2, -- Tailoring
}

-- Openable patron reward bags and 600-Moxie vendor bags whose drops Craftonomics learns as you open them.
ns.PATRON_BAGS = {
	[246585] = "Artisan's Consortium Payout",
	[260534] = "Master Alchemist's Surplus Reagents",
	[260536] = "Master Smith's Surplus Reagents",
	[260537] = "Master Enchanter's Surplus Reagents",
	[260538] = "Master Engineer's Surplus Reagents",
	[260539] = "Master Herbalist's Surplus Reagents",
	[260540] = "Master Scribe's Surplus Reagents",
	[260541] = "Master Jewelcrafter's Surplus Reagents",
	[260542] = "Master Leatherworker's Surplus Reagents",
	[260543] = "Master Miner's Surplus Reagents",
	[260544] = "Master Skinner's Surplus Reagents",
	[260545] = "Master Tailor's Surplus Reagents",
}
-- Each Midnight Artisan's Moxie currency buys its profession's 600-Moxie Surplus Reagents bag.
ns.MOXIE_BAG_COST = 600
ns.MOXIE_BAGS = {
	[3256] = { bagID = 260534, cost = ns.MOXIE_BAG_COST }, -- Alchemy
	[3257] = { bagID = 260536, cost = ns.MOXIE_BAG_COST }, -- Blacksmithing
	[3258] = { bagID = 260537, cost = ns.MOXIE_BAG_COST }, -- Enchanting
	[3259] = { bagID = 260538, cost = ns.MOXIE_BAG_COST }, -- Engineering
	[3260] = { bagID = 260539, cost = ns.MOXIE_BAG_COST }, -- Herbalism
	[3261] = { bagID = 260540, cost = ns.MOXIE_BAG_COST }, -- Inscription
	[3262] = { bagID = 260541, cost = ns.MOXIE_BAG_COST }, -- Jewelcrafting
	[3263] = { bagID = 260542, cost = ns.MOXIE_BAG_COST }, -- Leatherworking
	[3264] = { bagID = 260543, cost = ns.MOXIE_BAG_COST }, -- Mining
	[3265] = { bagID = 260544, cost = ns.MOXIE_BAG_COST }, -- Skinning
	[3266] = { bagID = 260545, cost = ns.MOXIE_BAG_COST }, -- Tailoring
}
ns.COUNT_PATRON_BAGS = "Count estimated value of patron bags and Moxie"
ns.COUNT_PATRON_BAGS_TIP = "Include the learned live auction house value of Artisan's Consortium Payout bags and " ..
	"Artisan's Moxie (valued from your opened 600-Moxie Surplus Reagents bags divided by 600) in patron order " ..
	"profits, sorting, Add profitable, Next order and concentration picks.\n\n" ..
	"Off (default): patron order profits only count real gold and directly sellable rewards, while hovering a " ..
	"bag or Moxie still shows its learned drop breakdown."

-- The concentration strategy: whether the crafting page auto-enables
-- concentration (with Use Craftonomics Reagents) and which material qualities
-- are picked where concentration is spent. On the panel, in the options and in
-- the Patron tab's gear menu. { key, label, tooltip }.
ns.CONCENTRATION_STRATEGY_TITLE = "Concentration strategy"
ns.CONCENTRATION_STRATEGY_TIP = "On the crafting page, controls whether Craftonomics turns on concentration automatically " ..
	"(except with Cheapest materials) and which material qualities it picks for it. On crafting orders, Spend concentration " ..
	"on controls whether concentration is used and this picks the materials."
ns.CONCENTRATION_STRATEGIES = {
	{ "none", "Don't concentrate (default)", "Never turns concentration on automatically on the crafting page (you can still " ..
		"toggle Blizzard's Concentrate button yourself). Patron orders keep following Spend concentration on, using the cheapest materials." },
	{ "cheapest", "Lowest material cost", "Turns concentration on automatically on the crafting page when it's better, " ..
		"picking the cheapest material qualities for that rank." },
	{ "least", "Least concentration", "Turns concentration on automatically on the crafting page when it's better, " ..
		"picking the material qualities that take the least concentration, and the cheapest of those." },
	{ "gold", "Most gold per point", "Turns concentration on automatically on the crafting page when it's better, " ..
		"picking the material qualities that earn the most gold for each concentration point." },
}

-- One of those: the one for `key`, or the one in use.
function ns.ConcentrationStrategy(key)
	key = key or ns.db.concentrationStrategy
	for _, strategy in ipairs(ns.CONCENTRATION_STRATEGIES) do
		if strategy[1] == key then return strategy end
	end
	return ns.CONCENTRATION_STRATEGIES[1]
end

-- What the concentration strategy picks by, when not just the cheapest: "least", "gold", or nil.
function ns.OptimizesFor()
	local key = ns.ConcentrationStrategy()[1]
	return (key == "least" or key == "gold") and key or nil
end

-- Whether the concentration strategy auto-enables concentration on the crafting page.
function ns.AutoConcentrate()
	return ns.ConcentrationStrategy()[1] ~= "none" and ns.db.craftStrategy ~= "cheapest"
end

-- The "Next order: include orders that lose gold" option, in the Patron tab's gear menu and the options.
ns.NEXT_LOSING = "Next order: include orders that lose gold"
ns.NEXT_LOSING_TIP = "Once the orders that make a profit are done, the Next order button goes on to the ones you " ..
	"have everything for that lose gold, smallest loss first: for their knowledge or other rewards.\n\n" ..
	"Off: it stops after the profitable ones. Their own hammer still does any order."

-- Choices for which patron orders get your concentration first.
ns.CONCENTRATION_CHOICES = {
	{ "profit", "Most profit (default)" },
	{ "knowledge", "Knowledge first" },
	{ "none", "Don't use concentration" },
}

-- Crafting orders' own choices (every order, the Patron tab's included): which
-- material qualities they use, and how they reach their minimum quality.
-- { key, label, tooltip }.
ns.PATRON_MATERIALS_TITLE = "Order materials"
ns.PATRON_MATERIALS_CHOICES = {
	{ "cheapest", "Cheapest (default)", "The cheapest qualities that reach the order's minimum quality, whether you own " ..
		"them or buy them." },
	{ "owned", "Use what I own", "Qualities you own first. Only what you're short of is bought, at the cheapest " ..
		"quality that still reaches the minimum." },
}
ns.PATRON_REACH_TITLE = "Reach the minimum with"
ns.PATRON_REACH_CHOICES = {
	{ "materials", "Better materials (default)", "Higher-rank materials first; concentration only when no " ..
		"materials reach the minimum." },
	{ "concentration", "Concentration", "Concentration with lower-rank materials first; better materials only when " ..
		"you're out of concentration, or Spend concentration on is set to Don't use concentration." },
}

-- A choice's name without "(default)".
function ns.ChoiceName(choice)
	return (choice[2]:gsub(" %(default%)$", ""))
end

-- A dropdown menu for one of those settings: a radio for each choice, with its
-- explanation as its tooltip. Picking one changes it everywhere it shows.
function ns.ChoiceMenu(key, title, choices)
	return function(_, root)
		root:CreateTitle(title)
		for _, choice in ipairs(choices) do
			local radio = root:CreateRadio(choice[2], function(value) return ns.db[key] == value end,
				function(value) ns.Options.Set(key, value) end, choice[1])
			radio:SetTooltip(function(tooltip)
				GameTooltip_SetTitle(tooltip, choice[2])
				tooltip:AddLine(choice[3], 1, 1, 1, true)
			end)
		end
	end
end

-- What such a dropdown shows for its choice: the name, after `prefix` if given.
function ns.ChoiceText(choices, prefix)
	return function(selection)
		for _, choice in ipairs(choices) do
			if choice[1] == selection.data then return (prefix or "") .. ns.ChoiceName(choice) end
		end
	end
end

-- Retail expansion skill-line IDs: Classic through Shadowlands use 2437..2762;
-- Dragon Isles (2822+), Khaz Algar (2871+), Midnight (2906+) and future expansions
-- use Dragonflight-style quality crafting, procs and concentration.
local LEGACY_SKILL_LINE_MIN = 2400
local DRAGONFLIGHT_SKILL_LINE = 2822

-- Whether `skillLineID` is a legacy (pre-Dragonflight) profession skill line,
-- or we're on WoW Forever where all crafting is legacy-style (no ranks/concentration).
function ns.IsLegacySkillLine(skillLineID)
	if not ns.QUALITY_CRAFTING then return true end
	if type(skillLineID) ~= "number" or skillLineID <= 0 then return false end
	if skillLineID >= DRAGONFLIGHT_SKILL_LINE then return false end
	if skillLineID >= LEGACY_SKILL_LINE_MIN then return true end
	if C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID then
		local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoBySkillLineID, skillLineID)
		if ok and info and info.parentProfessionID and info.parentProfessionID > 0
			and (info.professionID or skillLineID) < DRAGONFLIGHT_SKILL_LINE then
			return true
		end
	end
	return false
end

-- Whether `recipeID` uses legacy crafting (Classic through Shadowlands on Retail,
-- or any recipe on WoW Forever) instead of Dragonflight/TWW/Midnight quality crafting.
function ns.IsLegacyRecipe(recipeID, schematic, recipeInfo)
	if not ns.QUALITY_CRAFTING then return true end
	if schematic and schematic.hasCraftingOperationInfo == true then return false end
	if recipeInfo and recipeInfo.supportsQualities == true then return false end
	if recipeID and C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoByRecipeID then
		local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoByRecipeID, recipeID)
		if ok and info and info.professionID and info.professionID > 0 then
			if info.professionID >= DRAGONFLIGHT_SKILL_LINE then return false end
			if ns.IsLegacySkillLine(info.professionID) then return true end
		end
	end
	if C_TradeSkillUI and C_TradeSkillUI.GetChildProfessionInfo then
		local ok, child = pcall(C_TradeSkillUI.GetChildProfessionInfo)
		if ok and child and child.professionID and child.professionID > 0 then
			return ns.IsLegacySkillLine(child.professionID)
		end
	end
	return false
end

-- Whether the profession currently open in ProfessionsFrame is a legacy expansion.
function ns.IsLegacyProfessionShown()
	if not ns.QUALITY_CRAFTING then return true end
	if C_TradeSkillUI and C_TradeSkillUI.GetChildProfessionInfo then
		local ok, child = pcall(C_TradeSkillUI.GetChildProfessionInfo)
		if ok and child and child.professionID and child.professionID > 0 then
			return ns.IsLegacySkillLine(child.professionID)
		end
	end
	return false
end

-- Crafting strategies: which rank and materials the crafting page and the Best
-- crafts list craft. key, name, short name, and what it does. Dragonflight, The
-- War Within and Midnight use quality-rank strategies; WoW Forever and Retail
-- legacy (Classic-Shadowlands) recipes have no ranks, so they say where missing
-- materials come from (see Chains.lua).
ns.QUALITY_STRATEGIES = {
	{ "highest", "Highest rank", "Highest rank",
		"The highest rank you can make, using the cheapest materials that reach it (or your concentration strategy while concentrating)." },
	{ "owned", "Use what I own", "What I own",
		"The highest rank you have every material for. Short for all of them: the highest rank you can make, spending the least gold on what you're missing. While concentrating, your concentration strategy only picks among mixes with the same out-of-pocket cost. The Best crafts list only shows what you can craft now." },
	{ "cheapest", "Cheapest materials", "Cheapest",
		"The cheapest materials overall, whatever rank they make (ignores the concentration strategy). For skill-ups, first crafts and knowledge." },
}

ns.LEGACY_STRATEGIES = {
	{ "buy", "Buy missing", "Buy missing",
		"Materials you're missing are bought at their auction house price." },
	{ "craft", "Craft myself", "Craft myself",
		"Materials you know the recipe for are crafted, down to what has to be bought: they cost what their own " ..
		"materials cost, and the shopping list buys those instead. Cooldown-locked crafts like transmutes are " ..
		"skipped unless Use cooldown crafts for materials is on. Recipes from all this character's professions " ..
		"count, once you've opened that profession's Best crafts list." },
	{ "mix", "Cheapest way", "Cheapest way",
		"Each material you know the recipe for is crafted or bought, whichever costs less, down to what has to be " ..
		"bought (skipping cooldown-locked crafts like transmutes unless Use cooldown crafts for materials is on). " ..
		"The shopping list buys what that takes. Recipes from all this character's professions count, once you've " ..
		"opened that profession's Best crafts list." },
}

ns.STRATEGIES = ns.QUALITY_CRAFTING and ns.QUALITY_STRATEGIES or ns.LEGACY_STRATEGIES

function ns.StrategyKey(legacy)
	return (legacy and ns.QUALITY_CRAFTING) and "legacyCraftStrategy" or "craftStrategy"
end

function ns.Strategies(legacy)
	return (legacy or not ns.QUALITY_CRAFTING) and ns.LEGACY_STRATEGIES or ns.QUALITY_STRATEGIES
end

-- The current crafting strategy's entry in ns.QUALITY_STRATEGIES or ns.LEGACY_STRATEGIES.
function ns.Strategy(legacy)
	local list = ns.Strategies(legacy)
	local current = ns.db and ns.db[ns.StrategyKey(legacy)]
	for _, strategy in ipairs(list) do
		if strategy[1] == current then return strategy end
	end
	return list[1]
end

-- Builds the crafting strategy dropdown menu for either modern quality crafting
-- (`legacy` false/nil) or legacy/Forever crafting (`legacy` true).
function ns.StrategyMenuFor(legacy)
	local list = ns.Strategies(legacy)
	local dbKey = ns.StrategyKey(legacy)
	return function(_, root)
		for _, strategy in ipairs(list) do
			local key = strategy[1]
			local radio = root:CreateRadio(strategy[2], function() return ns.db[dbKey] == key end,
				function() ns.Options.Set(dbKey, key) end, key)
			radio:SetTooltip(function(tip)
				GameTooltip_SetTitle(tip, strategy[2])
				GameTooltip_AddNormalLine(tip, strategy[4])
			end)
		end
	end
end

-- What a strategy dropdown shows for the picked strategy: its short name.
function ns.StrategyTextFor(legacy)
	local list = ns.Strategies(legacy)
	return function(selection)
		for _, strategy in ipairs(list) do
			if strategy[1] == selection.data then return strategy[3] end
		end
	end
end

ns.StrategyMenu = ns.StrategyMenuFor(false)
ns.StrategyText = ns.StrategyTextFor(false)

-- What you use at the auction house, Auctionator or Craftonomics, is one choice
-- for each role where they overlap: shopping lists, bag-click selling, and
-- automatic price scans. The first can also be a TSM search; without Auctionator,
-- bag-click selling can also be left to Blizzard's Sell tab. AH_LABEL is the
-- option that sets them all at once.
ns.AH_LABEL = "At the auction house, use"
ns.AH_PARTS = { "listAddon", "ahSell", "ahPrice" }
ns.AH_CHOICES = {
	{ "auctionator", "Auctionator" },
	{ "own", "Craftonomics" },
}
-- Choices for which tab opens automatically when opening the auction house.
ns.AH_OPEN_CHOICES = {
	{ "blizzard", "Blizzard (default)" },
	{ "last", "Craftonomics — Last used tab" },
	{ "shop", "Craftonomics — Shopping" },
	{ "sell", "Craftonomics — Sell" },
	{ "auctions", "Craftonomics — My auctions" },
	{ "sniper", "Craftonomics — Sniper" },
	{ "prices", "Craftonomics — Prices" },
	{ "shopping_items", "Craftonomics — Shopping (only when list has items)" },
}

-- Whether Craftonomics does that part of the auction house itself: it's the one
-- picked, or (for shopping lists and auto price scans) Auctionator isn't
-- installed to do it. Bag right-click selling (ahSell) is always opt-in so
-- Craftonomics never hijacks Blizzard's Sell tab by default.
function ns.UsesOwn(part)
	local value = ns.db[part]
	if part == "ahSell" then return value == "own" end
	if value == "blizzard" then return false end
	return value == "own" or not Auctionator
end

-- Choices for where missing materials go: Auctionator's list, a TSM search, or
-- Craftonomics' own list. The option's name is also the title over these choices
-- in the Shopping list menus.
ns.LIST_ADDON_LABEL = "Shop with"
ns.LIST_ADDON_CHOICES = {
	{ "auctionator", "Auctionator" },
	{ "tsm", "TSM search to copy" },
	{ "own", "Craftonomics" },
}

-- When auction house purchases are checked off the shopping list.
ns.CHECK_OFF_WHEN_CHOICES = {
	{ "buy", "When bought on the auction house" },
	{ "mailbox", "When taken from the mailbox" },
}

-- The shopping list the missing materials button adds to, when the list isn't
-- named after the character or profession.
ns.SHOPPING_LIST = "Crafting"

-- Where Market Value, Trend, Lowest vs Market, Sale Rate, Sold per Day, and Heatmap
-- come from: key, label, and tooltip.
ns.METRICS_SOURCE_CHOICES = {
	{ "tsm", "TradeSkillMaster", "Uses TSM for Market Value, Historical Price, Trend, Lowest vs Market, Sale Rate, " ..
		"Sold per Day, and the Heatmap (falls back to Craftonomics when TSM isn't loaded)." },
	{ "own", "Craftonomics", "Uses scan history (Auctionator / Craftonomics' scan) for Market Value, Historical " ..
		"Price, Trend, Lowest vs Market, and the Heatmap, and your personal mailbox Sale Rate — even when TSM is loaded." },
}

-- Where to price and buy materials a vendor sells: key, label, and tooltip.
ns.VENDOR_BUY_CHOICES = {
	{ "vendor", "Buy from Vendor", "Materials a vendor sells (thread, flux, vials...) are priced at the vendor, " ..
		"marked as vendor items on Craftonomics' shopping list (without searching the auction house), and noted in chat for external lists." },
	{ "ah", "Buy from AH", "Materials a vendor sells are priced at their auction house price and go on the " ..
		"shopping list (falling back to the vendor when none are listed). Warns when a vendor is cheaper." },
	{ "cheapest", "Cheapest", "Uses whichever is cheaper for each vendor material: buys on the auction house when " ..
		"it's cheaper than the vendor, otherwise buys from the vendor." },
}

-- Which items' TSM prices are saved for your alts: key, name, and what it saves.
ns.SAVE_ITEMS_CHOICES = {
	{ "recipes", "Your recipes", "The materials and crafts of your characters' recipes, once you've opened their " ..
		"Best crafts list. The smallest save." },
	{ "crafting", "All crafting items", "Your recipes, plus every material, reagent, consumable, gem, enchant, " ..
		"recipe and decor item TSM has auction prices for." },
	{ "all", "Everything TSM has", "Your recipes, plus every item TSM has auction prices for on your realm, gear " ..
		"at each item level included. The biggest save." },
}

-- Kinds of item "All crafting items" saves, by item class. Housing is decor,
-- on game versions that have it.
ns.CRAFTING_CLASSES = {}
for _, class in ipairs({ "Consumable", "Gem", "Reagent", "Tradegoods", "ItemEnhancement", "Recipe", "Housing" }) do
	local classID = Enum.ItemClass[class]
	if classID then ns.CRAFTING_CLASSES[classID] = true end
end

-- The lower of market value and the lowest auction, as a TSM price.
ns.TSM_LOWER = "min(dbmarket, dbminbuyout)"

-- The higher of market value and the lowest auction, as a TSM price.
ns.TSM_HIGHER = "max(dbmarket, dbminbuyout)"

-- TSM price types offered in the options.
ns.TSM_SOURCES = {
	{ "dbmarket", "Market value (recommended)" },
	{ "dbrecent", "Recent market value" },
	{ "dbminbuyout", "Lowest auction right now" },
	{ ns.TSM_LOWER, "Lower of market and lowest" }, -- short: the closed dropdown cuts long names
	{ ns.TSM_HIGHER, "Higher of market and lowest" },
	{ "dbhistorical", "Historical price" },
	{ "dbregionmarketavg", "Region market average" },
}

-- Price choices for crafted items when pricing from Auctionator or Craftonomics' own scan.
ns.SCAN_SALE_CHOICES = {
	{ "lowest", "Lowest buyout (default)",
		"Uses the current lowest auction price from Auctionator or Craftonomics' scan." },
	{ "market", "14-day market value",
		"Uses the 14-day outlier-trimmed market value from Auctionator's or Craftonomics' scan history to smooth out spikes (falls back to lowest buyout with fewer than 2 days of history)." },
	{ "lower", "Lower of market and lowest",
		"Uses whichever is lower between the 14-day market value and the current lowest buyout: caps temporary spikes while still reflecting price drops (falls back to lowest buyout with fewer than 2 days of history)." },
}

-- A TSM price as footers and tooltips name it: its own name, shorter for the
-- lower/higher of two.
function ns.TSMSourceText(source)
	if source == ns.TSM_LOWER then return "lower of dbmarket, dbminbuyout" end
	if source == ns.TSM_HIGHER then return "higher of dbmarket, dbminbuyout" end
	return source
end

-- Shared multi-select "Sell to" filter helper (profession recipe list, My crafts,
-- All recipes). Nil/false means inactive (all available methods checked). A table
-- maps allowed methods ({ ah = true, ... }); an empty table {} hides all methods.
-- Legacy string values ("ah" | "vendor" | "disenchant") normalize seamlessly.
do
	local ALL_METHODS = {
		{ key = "ah", label = "Auction House", short = "AH" },
		{ key = "vendor", label = "Vendor", short = "Vendor" },
		{ key = "disenchant", label = "Disenchant", short = "Disenchant", needsDE = true },
	}
	local SellFilter = {}
	ns.SellFilter = SellFilter

	local function deEnabled()
		return ns.db ~= nil and ns.db.disenchantFloor == true
	end

	function SellFilter.Available()
		local out = {}
		local de = deEnabled()
		for _, m in ipairs(ALL_METHODS) do
			if not m.needsDE or de then out[#out + 1] = m end
		end
		return out
	end

	function SellFilter.Normalize(value)
		if value == nil or value == false then return nil end
		local avail = SellFilter.Available()
		local de = deEnabled()
		if type(value) == "string" then
			if value == "ah" or value == "vendor" then return { [value] = true } end
			if value == "disenchant" then return de and { disenchant = true } or nil end
			return nil
		end
		if type(value) ~= "table" then return nil end
		local out, count = {}, 0
		for _, m in ipairs(avail) do
			if value[m.key] == true then
				out[m.key] = true
				count = count + 1
			end
		end
		if count == #avail then return nil end
		if count == 0 and value.disenchant == true and not de then return nil end
		return out
	end

	function SellFilter.IsActive(value)
		return SellFilter.Normalize(value) ~= nil
	end

	function SellFilter.IsChecked(value, key)
		local norm = SellFilter.Normalize(value)
		if not norm then return true end
		return norm[key] == true
	end

	function SellFilter.Toggle(value, key)
		local norm = SellFilter.Normalize(value)
		local nextSet = {}
		for _, m in ipairs(SellFilter.Available()) do
			local cur = (not norm) or (norm[m.key] == true)
			if m.key == key then cur = not cur end
			if cur then nextSet[m.key] = true end
		end
		return SellFilter.Normalize(nextSet)
	end

	function SellFilter.Matches(value, method)
		local norm = SellFilter.Normalize(value)
		if not norm then return true end
		if not method then return false end
		return norm[method] == true
	end

	function SellFilter.Label(value)
		local norm = SellFilter.Normalize(value)
		if not norm then return "Sell to" end
		local picked = {}
		for _, m in ipairs(SellFilter.Available()) do
			if norm[m.key] then picked[#picked + 1] = m end
		end
		if #picked == 0 then return "Sell to (None)" end
		if #picked == 1 then return "Sell to (" .. picked[1].label .. ")" end
		local names = {}
		for _, m in ipairs(picked) do names[#names + 1] = m.short end
		return "Sell to (" .. table.concat(names, ", ") .. ")"
	end
end

-- WoW Forever: what disenchanting gives. By what the item is (armor or weapon)
-- and its quality, rows of { lowest item level, highest, then one
-- { chance in percent, fewest, most, itemID } for each material it can give }.
-- Armor mostly gives dust and weapons mostly essences; rare items give a shard
-- and epic ones several, or a crystal.
if not ns.QUALITY_CRAFTING then
	local STRANGE, SOUL, VISION, DREAM, ILLUSION = 10940, 11083, 11137, 11176, 16204 -- dusts
	local LESSER_MAGIC, GREATER_MAGIC, LESSER_ASTRAL, GREATER_ASTRAL = 10938, 10939, 10998, 11082 -- essences
	local LESSER_MYSTIC, GREATER_MYSTIC, LESSER_NETHER, GREATER_NETHER = 11134, 11135, 11174, 11175
	local LESSER_ETERNAL, GREATER_ETERNAL = 16202, 16203
	local SMALL_GLIMMERING, LARGE_GLIMMERING, SMALL_GLOWING, LARGE_GLOWING = 10978, 11084, 11138, 11139 -- shards
	local SMALL_RADIANT, LARGE_RADIANT, SMALL_BRILLIANT, LARGE_BRILLIANT = 11177, 11178, 14343, 14344
	local NEXUS = 20725 -- crystal

	-- Uncommon items by item level: the dust and the essence with how many of each,
	-- and the shard (one, when there is one).
	local UNCOMMON = {
		{ 5, 15, { STRANGE, 1, 2 }, { LESSER_MAGIC, 1, 2 } },
		{ 16, 20, { STRANGE, 2, 3 }, { GREATER_MAGIC, 1, 2 }, SMALL_GLIMMERING },
		{ 21, 25, { STRANGE, 4, 6 }, { LESSER_ASTRAL, 1, 2 }, SMALL_GLIMMERING },
		{ 26, 30, { SOUL, 1, 2 }, { GREATER_ASTRAL, 1, 2 }, LARGE_GLIMMERING },
		{ 31, 35, { SOUL, 2, 5 }, { LESSER_MYSTIC, 1, 2 }, SMALL_GLOWING },
		{ 36, 40, { VISION, 1, 2 }, { GREATER_MYSTIC, 1, 2 }, LARGE_GLOWING },
		{ 41, 45, { VISION, 2, 5 }, { LESSER_NETHER, 1, 2 }, SMALL_RADIANT },
		{ 46, 50, { DREAM, 1, 2 }, { GREATER_NETHER, 1, 2 }, LARGE_RADIANT },
		{ 51, 55, { DREAM, 2, 5 }, { LESSER_ETERNAL, 1, 2 }, SMALL_BRILLIANT },
		{ 56, 60, { ILLUSION, 1, 2 }, { GREATER_ETERNAL, 1, 2 }, LARGE_BRILLIANT },
		{ 61, 65, { ILLUSION, 2, 5 }, { GREATER_ETERNAL, 2, 3 }, LARGE_BRILLIANT },
	}
	-- The shard's chance: 10% at item levels 21 to 25, 5% elsewhere. What's left goes
	-- to the dust and the essence: most of it to the dust for armor (to the essence
	-- for a weapon), the other getting 20%, or 15% next to that 10%.
	local function uncommon(mostlyDust)
		local rows = {}
		for index, tier in ipairs(UNCOMMON) do
			local low, high, dust, essence, shard = unpack(tier)
			local shardChance = shard and (low == 21 and 10 or 5) or 0
			local less = shardChance == 10 and 15 or 20
			local more = 100 - shardChance - less
			local row = { low, high,
				{ mostlyDust and more or less, dust[2], dust[3], dust[1] },
				{ mostlyDust and less or more, essence[2], essence[3], essence[1] } }
			if shard then row[5] = { shardChance, 1, 1, shard } end
			rows[index] = row
		end
		return rows
	end

	local RARE = {
		{ 5, 25, { 100, 1, 1, SMALL_GLIMMERING } },
		{ 26, 30, { 100, 1, 1, LARGE_GLIMMERING } },
		{ 31, 35, { 100, 1, 1, SMALL_GLOWING } },
		{ 36, 40, { 100, 1, 1, LARGE_GLOWING } },
		{ 41, 45, { 100, 1, 1, SMALL_RADIANT } },
		{ 46, 50, { 100, 1, 1, LARGE_RADIANT } },
		{ 51, 55, { 100, 1, 1, SMALL_BRILLIANT } },
		{ 56, 65, { 99.5, 1, 1, LARGE_BRILLIANT }, { 0.5, 1, 1, NEXUS } },
	}
	local EPIC = {
		{ 40, 45, { 100, 2, 4, SMALL_RADIANT } },
		{ 46, 50, { 100, 2, 4, LARGE_RADIANT } },
		{ 51, 55, { 100, 2, 4, SMALL_BRILLIANT } },
		{ 56, 60, { 100, 1, 1, NEXUS } },
		{ 61, 65, { 100, 1, 2, NEXUS } },
	}
	local quality = Enum.ItemQuality
	ns.DISENCHANTS = {
		[Enum.ItemClass.Armor] = { [quality.Uncommon] = uncommon(true), [quality.Rare] = RARE, [quality.Epic] = EPIC },
		[Enum.ItemClass.Weapon] = { [quality.Uncommon] = uncommon(false), [quality.Rare] = RARE, [quality.Epic] = EPIC },
	}

	-- WoW Forever Waylaid Crates: crate itemID -> accepted { materialItemID, quantity } fill options.
	ns.WAYLAID_CRATES = {
		[248682] = { { 2447, 20 }, { 765, 20 }, { 2449, 10 }, { 785, 10 }, { 2450, 10 } }, -- Apprentice Herbs
		[248683] = { { 2770, 20 }, { 2771, 20 } }, -- Apprentice Ore
		[248684] = { { 2589, 40 }, { 2318, 20 } }, -- Apprentice Textiles
		[248685] = { { 10940, 20 }, { 10939, 4 }, { 10978, 6 }, { 11084, 2 } }, -- Apprentice Curiosities
		[248686] = { { 3820, 10 }, { 2453, 10 }, { 3355, 10 }, { 3369, 10 }, { 3356, 10 } }, -- Journeyman Herbs
		[248687] = { { 2775, 10 }, { 2772, 20 } }, -- Journeyman Ore
		[248688] = { { 2592, 20 }, { 4306, 40 }, { 2319, 20 } }, -- Journeyman Textiles
		[248689] = { { 11083, 20 }, { 11082, 4 }, { 11138, 6 }, { 11139, 2 } }, -- Journeyman Curiosities
		[248690] = { { 3357, 20 }, { 3818, 10 }, { 3821, 10 }, { 3358, 10 } }, -- Earthly Expert Herbs
		[248691] = { { 3819, 10 }, { 4625, 10 }, { 8831, 20 }, { 8836, 10 } }, -- Flowering Expert Herbs
		[248692] = { { 2776, 10 }, { 3858, 20 } }, -- Expert Ore
		[248693] = { { 4338, 40 }, { 4234, 20 } }, -- Expert Textiles
		[248694] = { { 11137, 20 }, { 11135, 4 }, { 11177, 6 }, { 11178, 2 } }, -- Expert Curiosities
		[248695] = { { 13464, 10 }, { 8838, 20 }, { 8839, 10 }, { 8845, 10 }, { 8846, 10 } }, -- Earthly Artisan Herbs
		[248696] = { { 13463, 20 }, { 13465, 20 }, { 13466, 20 }, { 13467, 20 } }, -- Flowering Artisan Herbs
		[248697] = { { 7911, 10 }, { 10620, 20 }, { 11370, 20 } }, -- Artisan Ore
		[248698] = { { 14047, 40 }, { 4304, 20 }, { 8170, 20 } }, -- Artisan Textiles
		[248699] = { { 11176, 20 }, { 11175, 4 }, { 14343, 6 }, { 14344, 2 } }, -- Artisan Curiosities
		[248702] = { { 4231, 2 }, { 2996, 20 } }, -- Apprentice Fabrics
		[248703] = { { 2840, 20 }, { 3576, 20 }, { 2841, 10 } }, -- Apprentice Ingots
		[248704] = { { 4359, 16 }, { 4361, 16 }, { 4363, 4 } }, -- Apprentice Parts
		[248705] = { { 2997, 6 }, { 4305, 10 }, { 4233, 2 } }, -- Journeyman Fabrics
		[248706] = { { 2842, 10 }, { 3575, 20 } }, -- Journeyman Ingots
		[248707] = { { 4371, 8 }, { 4375, 7 }, { 4382, 4 }, { 10558, 45 } }, -- Journeyman Parts
		[248708] = { { 4339, 8 }, { 4236, 2 } }, -- Expert Fabrics
		[248709] = { { 3860, 20 }, { 3859, 15 }, { 3577, 10 } }, -- Expert Ingots
		[248710] = { { 4387, 8 }, { 10559, 5 }, { 10560, 12 }, { 10561, 5 } }, -- Expert Parts
		[248711] = { { 14048, 8 }, { 8172, 2 } }, -- Artisan Fabrics
		[248712] = { { 11371, 2 }, { 6037, 10 }, { 12359, 20 } }, -- Artisan Ingots
		[248713] = { { 15994, 5 }, { 18631, 5 }, { 16000, 2 } }, -- Artisan Parts
	}
end

-- Crafted weapons and armor flagged non-disenchantable by the game
-- (ItemSparse Flags_0 & 0x8000), which Auctionator's Classic/Forever tables
-- still price by item level and quality. Shirts, tabards, cosmetic armor, and
-- fishing poles are excluded by slot/subclass in Prices.lua.
ns.NON_DISENCHANTABLE = {
	-- Enchanting-crafted wands (Classic/Retail and WoW Forever)
	[11287] = true,  -- Lesser Magic Wand
	[11288] = true,  -- Greater Magic Wand
	[11289] = true,  -- Lesser Mystic Wand
	[11290] = true,  -- Greater Mystic Wand (Classic/Retail)
	[217287] = true, -- Greater Mystic Wand (WoW Forever)
	[247789] = true, -- Novice's Practice Wand
	[249144] = true, -- Twisted Nether Wand
	[249232] = true, -- Lesser Eternal Wand
	[249234] = true, -- Dreambough Wand
	[249237] = true, -- Greater Eternal Wand
	[249385] = true, -- Brilliant Wand
	-- Other non-disenchantable crafted weapons, armor, and Alchemist Stones
	[17704] = true,  -- Edge of Winter
	[17721] = true,  -- Gloves of the Greatfather
	[21766] = true,  -- Opal Necklace of Impact
	[58483] = true,  -- Lifebound Alchemist Stone
	[68775] = true,  -- Volatile Alchemist Stone
	[68776] = true,  -- Quicksilver Alchemist Stone
	[68777] = true,  -- Vibrant Alchemist Stone
	[75274] = true,  -- Zen Alchemist Stone
	[109262] = true, -- Draenic Philosopher's Stone
	[122601] = true, -- Stone of Wind
	[122602] = true, -- Stone of the Earth
	[122603] = true, -- Stone of the Waters
	[122604] = true, -- Stone of Fire
	[127842] = true, -- Infernal Alchemist Stone
	[151607] = true, -- Astral Alchemist Stone
	[152632] = true, -- Surging Alchemist Stone
	[152637] = true, -- Siren's Alchemist Stone
	[165926] = true, -- Tidal Alchemist Stone
	[165927] = true, -- Spirited Alchemist Stone
	[165928] = true, -- Eternal Alchemist Stone
	[166974] = true, -- Sanguinated Alchemist Stone
	[166975] = true, -- Imbued Alchemist Stone
	[166976] = true, -- Emblazoned Alchemist Stone
	[167555] = true, -- Pocket-Sized Computation Device
	[168674] = true, -- Abyssal Alchemist Stone
	[168675] = true, -- Crushing Alchemist Stone
	[168676] = true, -- Ascended Alchemist Stone
	[171085] = true, -- Peerless Alchemist Stone
	[171087] = true, -- Awakened Alchemist Stone
	[171088] = true, -- Unbound Alchemist Stone
	[171323] = true, -- Spiritual Alchemy Stone
	[225884] = true, -- Extra Large Leek
}

local NON_CRAFTING_PROFS = { [356] = true, [794] = true } -- Fishing, Archaeology
local FIRST_AID_SKILL_LINE = 129
local FIRST_AID_ICON = "Interface\\Icons\\Spell_Holy_SealOfSacrifice"
local FIRST_AID_SPELLS = { 3273, 3274, 7924, 10846 }

-- Returns the current character's crafting professions (including Cooking and
-- WoW Forever's First Aid) as { { skillLine, name, icon } ... }, plus skillLine -> entry.
function ns.OwnProfessions()
	local list, bySkill = {}, {}
	local function add(skillLine, name, icon)
		if not (skillLine and name) or NON_CRAFTING_PROFS[skillLine] or bySkill[skillLine] then return end
		local entry = { skillLine = skillLine, name = name, icon = icon }
		list[#list + 1] = entry
		bySkill[skillLine] = entry
	end
	if GetProfessions and GetProfessionInfo then
		local slots = { GetProfessions() }
		for i = 1, 6 do
			local index = slots[i]
			if index then
				local name, icon, _, _, _, _, skillLine = GetProfessionInfo(index)
				add(skillLine, name, icon)
			end
		end
	end
	-- WoW Forever can omit First Aid (129) from GetProfessions(); check
	-- C_TradeSkillUI, GetSkillLineInfo, and First Aid spell IDs as fallbacks.
	if not ns.QUALITY_CRAFTING and not bySkill[FIRST_AID_SKILL_LINE] then
		local faName = (ns.RECIPE_PROFESSION_NAMES and ns.RECIPE_PROFESSION_NAMES[FIRST_AID_SKILL_LINE]) or "First Aid"
		local learned = false
		if C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID then
			local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoBySkillLineID, FIRST_AID_SKILL_LINE)
			if ok and info then
				if info.professionName and info.professionName ~= "" then faName = info.professionName end
				if (info.skillLevel or 0) > 0 or (info.maxSkillLevel or 0) > 0 then learned = true end
			end
		end
		if not learned and _G.GetNumSkillLines and _G.GetSkillLineInfo then
			for i = 1, _G.GetNumSkillLines() do
				local name, isHeader = _G.GetSkillLineInfo(i)
				if name and not isHeader and name == faName then
					learned = true
					break
				end
			end
		end
		if not learned then
			local spellBook = _G.C_SpellBook
			local isKnown = (spellBook and spellBook.IsSpellKnown) or _G.IsPlayerSpell
			if isKnown then
				for _, spellID in ipairs(FIRST_AID_SPELLS) do
					local ok, known = pcall(isKnown, spellID)
					if ok and known then learned = true; break end
				end
			end
		end
		if learned then add(FIRST_AID_SKILL_LINE, faName, FIRST_AID_ICON) end
	end
	return list, bySkill
end
