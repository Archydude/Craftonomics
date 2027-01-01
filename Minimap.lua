-- Craftonomics: minimap button (LibDBIcon, so minimap button collectors pick it
-- up) and addon compartment entry. Click to open your profession window on the
-- Best crafts list, right-click for a menu (with Craftonomics' shopping list
-- when you use it), hover for this session's total.
local _, ns = ...

local Button = {}
ns.Minimap = Button

local format = string.format

local NAME = "Craftonomics" -- the button's name with LibDBIcon
local ICON = "Interface\\AddOns\\Craftonomics\\Media\\logo"
-- The menu's own lines each start with an icon, like its profession lines: a bag
-- for the shopping list, the Ledger's book (as on the Best crafts list), and a
-- recipe scroll for All recipes.
local SHOPPING_ICON = "Interface\\Icons\\INV_Misc_Bag_10"
local QUEUE_ICON = "Interface\\Icons\\INV_Misc_Note_01"
local LEDGER_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local SESSION_ICON = "Interface\\Icons\\INV_Misc_Note_02"
local RECIPES_ICON = "Interface\\Icons\\INV_Scroll_06"
local AH_ICON = ns.ICONS.AH
-- Degrees around the minimap where the button starts, away from where the other
-- addons in this folder start theirs (160, 200, 220).
local START_POSITION = 250

local LDBIcon = LibStub("LibDBIcon-1.0")
local registered = false

---------------------------------------------------------------------------
-- Your professions
---------------------------------------------------------------------------

-- Your crafting professions, cooking and first aid: { { name, icon, skillLine } ... }.
local function professions()
	if ns.OwnProfessions then return ns.OwnProfessions() end
	return {}
end

-- The profession to open: the one whose window you opened last, or else your first.
local function lastProfession()
	local list = professions()
	local last = CraftonomicsCharDB and CraftonomicsCharDB.lastProfession
	for _, profession in ipairs(list) do
		if profession.skillLine == last then return profession end
	end
	return list[1]
end

-- Opens the standalone Best crafts window for `skillLine` without opening the
-- profession window.
local function openBestCrafts(skillLine)
	ns.BestCraftsList.Show(skillLine)
end

---------------------------------------------------------------------------
-- Clicks, menu and tooltip
---------------------------------------------------------------------------

-- Left-click: toggles the standalone Best crafts window for your last profession.
local function toggleBestCrafts()
	if ns.BestCraftsList.IsShown() then
		ns.BestCraftsList.Hide()
		return
	end
	local profession = lastProfession()
	if profession then
		openBestCrafts(profession.skillLine)
	elseif ns.Scans and ns.Scans.Entries and #ns.Scans.Entries() > 0 then
		ns.BestCraftsList.Show()
	else
		ns.Options.Open()
	end
end

-- A menu line's text with an icon before it.
local function withIcon(icon, text)
	return format("|T%s:16|t %s", icon, text)
end

local function openMenu()
	MenuUtil.CreateContextMenu(UIParent, function(_, root)
		root:CreateTitle("Craftonomics")
		local profs = professions()
		if #profs > 0 then
			local bestMenu = root:CreateButton(withIcon(ICON, "Best crafts"), function()
				local last = lastProfession()
				openBestCrafts(last and last.skillLine or profs[1].skillLine)
			end)
			for _, profession in ipairs(profs) do
				bestMenu:CreateButton(withIcon(profession.icon, profession.name),
					function() openBestCrafts(profession.skillLine) end)
			end
		elseif ns.Scans and ns.Scans.Entries and #ns.Scans.Entries() > 0 then
			root:CreateButton(withIcon(ICON, "Best crafts"), function() ns.BestCraftsList.Show() end)
		end
		-- Craftonomics' own shopping list, when that's what you shop with or it has something on it.
		if ns.Shopping.ListTarget() == "own" or ns.Shopping.OwnHasItems() then
			root:CreateButton(withIcon(SHOPPING_ICON, "Shopping list"), function() ns.ShoppingList.Show("shop") end)
		end
		if ns.CraftQueue and ns.CraftQueue.Enabled() and ns.CraftQueueWindow then
			local queued = ns.CraftQueue.TotalCrafts()
			local label = queued > 0 and format("Craft Queue (%d)", queued) or "Craft Queue"
			root:CreateButton(withIcon(QUEUE_ICON, label), ns.CraftQueueWindow.Show)
		end
		root:CreateButton(withIcon(LEDGER_ICON, "Ledger"), ns.LedgerWindow.Show)
		if ns.SessionLogWindow then
			root:CreateButton(withIcon(SESSION_ICON, "Craft Session Log"), ns.SessionLogWindow.Show)
		end
		-- Every profession's recipes and how they sell.
		root:CreateButton(withIcon(RECIPES_ICON, "All recipes"), ns.AllRecipesWindow.Show)
		if ns.PriceBrowser then
			root:CreateButton(withIcon(AH_ICON, "Offline Auction House"), function() ns.PriceBrowser.Show() end)
		end
		local strategies = root:CreateButton("Crafting strategy")
		if ns.QUALITY_CRAFTING and ns.LEGACY_STRATEGIES then
			strategies:CreateTitle("Dragonflight, TWW & Midnight")
		end
		for _, strategy in ipairs(ns.STRATEGIES) do
			local key = strategy[1]
			strategies:CreateRadio(strategy[2], function() return ns.db.craftStrategy == key end,
				function() ns.Options.Set("craftStrategy", key) end)
		end
		if ns.QUALITY_CRAFTING and ns.LEGACY_STRATEGIES then
			strategies:CreateDivider()
			strategies:CreateTitle("Legacy crafting")
			for _, strategy in ipairs(ns.LEGACY_STRATEGIES) do
				local key = strategy[1]
				strategies:CreateRadio(strategy[2], function() return ns.db.legacyCraftStrategy == key end,
					function() ns.Options.Set("legacyCraftStrategy", key) end)
			end
		end
		root:CreateDivider()
		root:CreateButton("Options", ns.Options.Open)
	end)
end

local function onClick(mouseButton)
	if mouseButton == "RightButton" then openMenu() else toggleBestCrafts() end
end

local function fillTooltip(tooltip)
	tooltip:SetText("Craftonomics")
	local session = ns.db.session
	if session.crafts > 0 then
		local luck = ns.Procs.LuckText()
		tooltip:AddDoubleLine(format("This session (%d craft%s)", session.crafts, session.crafts == 1 and "" or "s"),
			ns.Color(ns.AmountColor(session.total), ns.Format.Money(session.total)), 1, 1, 1)
		if luck then tooltip:AddLine(luck) end
	else
		tooltip:AddLine("Nothing crafted this session yet.", 1, 1, 1)
	end
	tooltip:AddLine(" ")
	local profession = lastProfession()
	tooltip:AddLine(profession and format("Click: %s's Best crafts", profession.name) or "Click: options", 0.6, 0.6, 0.6)
	local queueHint = (ns.CraftQueue and ns.CraftQueue.Enabled()) and "craft queue, " or ""
	tooltip:AddLine("Right-click: professions, shopping list, " .. queueHint .. "Ledger, crafting strategy, options", 0.6, 0.6, 0.6)
end

---------------------------------------------------------------------------
-- The button
---------------------------------------------------------------------------

-- Shows or hides the button, following the "Show minimap button" option.
function Button.Update()
	if not registered then return end
	if ns.db.minimap then LDBIcon:Show(NAME) else LDBIcon:Hide(NAME) end
end

function Button.Init()
	if registered then return end
	registered = true
	ns.db.minimapIcon = ns.db.minimapIcon or { minimapPos = START_POSITION }
	ns.db.minimapIcon.hide = not ns.db.minimap
	local launcher = LibStub("LibDataBroker-1.1"):NewDataObject(NAME, {
		type = "launcher",
		label = "Craftonomics",
		icon = ICON,
		OnClick = function(_, mouseButton) onClick(mouseButton) end,
		OnTooltipShow = fillTooltip,
	})
	LDBIcon:Register(NAME, launcher, ns.db.minimapIcon)
end

-- Remembers the profession whose window you opened last, for the next click.
local events = CreateFrame("Frame")
events:RegisterEvent("TRADE_SKILL_SHOW")
events:SetScript("OnEvent", function()
	if not ns.Blizzard.IsOwnProfession() then return end
	local skillLine = ns.Blizzard.ShownBaseProfession()
	if not skillLine then return end
	CraftonomicsCharDB = CraftonomicsCharDB or {}
	CraftonomicsCharDB.lastProfession = skillLine
end)

-- Addon compartment (the addon menu on Retail's minimap), named in the .toc.
function Craftonomics_OnAddonCompartmentClick(_, mouseButton)
	onClick(mouseButton)
end

function Craftonomics_OnAddonCompartmentEnter(_, menuButton)
	GameTooltip:SetOwner(menuButton, "ANCHOR_LEFT")
	fillTooltip(GameTooltip)
	GameTooltip:Show()
end

function Craftonomics_OnAddonCompartmentLeave()
	GameTooltip:Hide()
end
