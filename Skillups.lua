-- Craftonomics: what one skill point costs with a recipe, on WoW Forever. The
-- materials, minus what the item is worth back, divided by the skill points a
-- craft gives on average at your skill: an orange recipe always gives one, a
-- yellow or green one less often the closer it is to grey, and a grey one never.
-- Where each recipe turns yellow and grey comes from Data\Forever.lua.
local _, ns = ...

local Skillups = {}
ns.Skillups = Skillups

local format = string.format

local WORKING_OVERTIME_SYSTEM = 45
local WORKING_OVERTIME_TREE = 1187
local WORKING_OVERTIME_NODE = 110290
local WORKING_OVERTIME_SPELL = 1225451
local WORKING_OVERTIME_PER_RANK = 0.04
local WORKING_OVERTIME_MAX_RANK = 5

-- How each color reads, for the panel and tooltips.
local COLORS = {
	orange = "ffff8040",
	yellow = "ffffff00",
	green = "ff40c040",
	grey = "ff808080",
}

local cachedBonus, cachedRank, cachedAt

local function clampRank(rank)
	return math.max(0, math.min(WORKING_OVERTIME_MAX_RANK, math.floor((tonumber(rank) or 0) + 0.5)))
end

local function detectLegacyBonus()
	local traits = C_Traits
	if traits and traits.GetNodeInfo then
		local configs, seen = {}, {}
		local function addConfig(id)
			if type(id) == "number" and id > 0 and not seen[id] then
				seen[id] = true
				configs[#configs + 1] = id
			end
		end
		if traits.GetConfigIDByTreeID then
			local ok, id = pcall(traits.GetConfigIDByTreeID, WORKING_OVERTIME_TREE)
			if ok then addConfig(id) end
		end
		if traits.GetConfigIDBySystemID then
			local ok, id = pcall(traits.GetConfigIDBySystemID, WORKING_OVERTIME_SYSTEM)
			if ok then addConfig(id) end
		end
		if traits.GetConfigsByType and Enum and Enum.TraitConfigType then
			for _, configType in pairs(Enum.TraitConfigType) do
				local ok, list = pcall(traits.GetConfigsByType, configType)
				if ok and type(list) == "table" then
					for _, id in ipairs(list) do addConfig(id) end
				end
			end
		end
		for _, configID in ipairs(configs) do
			local ok, info = pcall(traits.GetNodeInfo, configID, WORKING_OVERTIME_NODE)
			if ok and type(info) == "table" and (info.ID == nil or info.ID == WORKING_OVERTIME_NODE) then
				local raw = info.activeRank or info.currentRank or info.ranksPurchased
				if info.ID == WORKING_OVERTIME_NODE or (tonumber(raw) or 0) > 0 then
					local rank = clampRank(raw)
					return rank * WORKING_OVERTIME_PER_RANK, rank
				end
			end
		end
	end

	local unitAuras = _G.C_UnitAuras
	if unitAuras and unitAuras.GetPlayerAuraBySpellID then
		local ok, aura = pcall(unitAuras.GetPlayerAuraBySpellID, WORKING_OVERTIME_SPELL)
		if ok and aura and type(aura.points) == "table" then
			local pct = tonumber(aura.points[1])
			if pct and pct > 0 then
				return pct / 100, clampRank(pct / 4)
			end
		end
	end

	local known = false
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, k = pcall(C_SpellBook.IsSpellKnown, WORKING_OVERTIME_SPELL)
		known = ok and k == true
	elseif _G.IsPlayerSpell then
		local ok, k = pcall(_G.IsPlayerSpell, WORKING_OVERTIME_SPELL)
		known = ok and k == true
	end
	if known and C_Spell and C_Spell.GetSpellDescription then
		local ok, desc = pcall(C_Spell.GetSpellDescription, WORKING_OVERTIME_SPELL)
		local pct = ok and type(desc) == "string" and tonumber(desc:match("(%d+)%%"))
		if pct and pct > 0 then
			return pct / 100, clampRank(pct / 4)
		end
	end

	return 0, 0
end

-- WoW Forever's Legacy Tree passive "Working Overtime" (+4% multiplicative
-- skill-up chance per rank, up to +20%). Returns multiplier bonus and rank.
function Skillups.LegacyBonus()
	if ns.QUALITY_CRAFTING then return 0, 0 end
	local now = GetTime and GetTime() or 0
	if cachedAt ~= now then
		cachedBonus, cachedRank = detectLegacyBonus()
		cachedAt = now
	end
	return cachedBonus, cachedRank
end

-- `text` in a recipe color: "orange", "yellow", "green" or "grey".
function Skillups.Colored(color, text)
	return format("|c%s%s|r", COLORS[color] or COLORS.grey, text)
end

-- The game's own color for a recipe, from its difficulty, or nil.
local function gameColor(recipeID)
	local difficulty = Enum.TradeskillRelativeDifficulty
	local info = difficulty and C_TradeSkillUI.GetRecipeInfo(recipeID)
	local relative = info and info.relativeDifficulty
	if relative == nil then return end
	if relative == difficulty.Optimal then return "orange" end
	if relative == difficulty.Medium then return "yellow" end
	if relative == difficulty.Easy then return "green" end
	if relative == difficulty.Trivial then return "grey" end
end

-- This character's skill in the profession the recipe belongs to, racial bonus
-- included (it moves the colors too), or nil.
local function skillFor(recipeID)
	local info = C_TradeSkillUI.GetProfessionInfoByRecipeID(recipeID)
	if not (info and (info.skillLevel or 0) > 0) then info = C_TradeSkillUI.GetBaseProfessionInfo() end
	if info and (info.skillLevel or 0) > 0 then return info.skillLevel + (info.skillModifier or 0) end
end

-- The chance a craft of a recipe in the open profession window gives a skill-up,
-- its color ("orange", "yellow", "green", "grey"), the skill points a skill-up
-- gives, and the unboosted base chance. Nil off WoW Forever, or for recipes the
-- data or the game can't place.
function Skillups.Chance(recipeID)
	local data = ns.SKILLUPS and ns.SKILLUPS[recipeID]
	if not data then return end
	local yellow, grey, points = data[1], data[2], data[3]
	local color = gameColor(recipeID)
	if color == "orange" then return 1, color, points, 1 end
	if color == "grey" then return 0, color, points, 0 end
	local skill = skillFor(recipeID)
	if not skill then return end
	if not color then
		color = (skill < yellow and "orange") or (skill >= grey and "grey")
			or (skill < (yellow + grey) / 2 and "yellow") or "green"
		if color == "orange" then return 1, color, points, 1 end
		if color == "grey" then return 0, color, points, 0 end
	end
	if grey <= yellow then return end
	local base = math.min(math.max((grey - skill) / (grey - yellow), 0), 1)
	-- The game says it still gives skill-ups but the data's grey is behind it.
	if base <= 0 then return end
	local bonus = Skillups.LegacyBonus()
	local chance = bonus > 0 and math.min(base * (1 + bonus), 1) or base
	return chance, color, points, base
end

-- What one skill point costs with a recipe, in copper: `cost` is one craft's
-- materials, `sale` what one craft sells for after the auction house cut (nil
-- without a price), `itemID` and `made` the item and how many a craft makes on
-- average. Worth back is the sale or what a vendor pays, whichever is more.
-- 0 when crafting makes gold: a skill point is free then. (Dividing a gain by
-- the chance would make a recipe that rarely gives a skill-up look better.)
-- Returns the cost, chance, color, points, and base chance, or nil when the
-- recipe gives no skill-ups (grey) or can't be placed.
function Skillups.Cost(recipeID, cost, sale, itemID, made)
	local chance, color, points, base = Skillups.Chance(recipeID)
	if not (chance and chance > 0) then return nil, chance, color, points, base end
	local vendor = itemID and select(11, C_Item.GetItemInfo(itemID))
	local back = math.max(sale or 0, (vendor or 0) * (made or 1))
	return math.max(cost - back, 0) / (chance * points), chance, color, points, base
end

-- A skill point's cost as shown: "Free" in green, the gold it costs in red, or
-- "-" without one.
function Skillups.CostText(cost)
	if not cost then return ns.Color("muted", "-") end
	if cost <= 0 then return ns.Color("good", "Free") end
	return ns.Color(ns.AmountColor(-cost), ns.Format.Money(-cost))
end

-- The chance alone, "63%", in the recipe's color; "-" for grey.
function Skillups.ChancePercent(chance, color)
	if not chance or chance <= 0 then return ns.Color("muted", "-") end
	return format("|c%s%.0f%%|r", COLORS[color] or COLORS.grey, chance * 100)
end

-- "yellow, 65% chance" in its color, for the panel and tooltips.
function Skillups.ChanceText(chance, color)
	local hex = COLORS[color] or COLORS.grey
	if color == "grey" or not chance then return format("|c%sgrey|r, no skill-ups", hex) end
	return format("|c%s%s|r, %.0f%% chance", hex, color, chance * 100)
end

-- "Skill-ups: 50  /  62  /  75" in yellow / green / grey, or nil when the
-- recipe has no skill-up breakpoints in Data\Forever.lua.
function Skillups.BreakpointsText(recipeID)
	local data = ns.SKILLUPS and recipeID and ns.SKILLUPS[recipeID]
	local yellow, grey = data and data[1], data and data[2]
	if not (yellow and yellow > 0 and grey and grey > 0) then return nil end
	local green = math.floor((yellow + grey) / 2)
	return format("Skill-ups: %s  /  %s  /  %s",
		Skillups.Colored("yellow", tostring(yellow)),
		Skillups.Colored("green", tostring(green)),
		Skillups.Colored("grey", tostring(grey)))
end

-- Learned recipe detail pane (WoW Forever): shows the same yellow / green / grey
-- skill-up breakpoints line on Blizzard's SchematicForm that Unlearned shows.
local schematicInit, schematicRow, schematicText, schematicRecipeID

local function updateSchematicSkillups(form)
	if ns.QUALITY_CRAFTING or not (form and schematicRow and schematicText) then return end
	local info = form.GetRecipeInfo and form:GetRecipeInfo()
	local recipeID = info and not info.isRecraft and info.recipeID or nil
	local text = recipeID and Skillups.BreakpointsText(recipeID) or nil
	schematicRecipeID = text and recipeID or nil
	if not text then
		schematicRow:Hide()
		return
	end

	schematicText:SetText(text)
	local desc = form.Description
	local hasDesc = desc and desc:IsShown() and (desc:GetText() or "") ~= ""
	schematicRow:ClearAllPoints()
	if desc then
		if hasDesc then
			schematicRow:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -6)
		else
			schematicRow:SetPoint("TOPLEFT", desc, "TOPLEFT", 0, 0)
		end
	elseif form.OutputIcon then
		schematicRow:SetPoint("TOPLEFT", form.OutputIcon, "BOTTOMLEFT", -1, -12)
	else
		schematicRow:SetPoint("TOPLEFT", form, "TOPLEFT", 28, -98)
	end
	local w = schematicText.GetStringWidth and schematicText:GetStringWidth() or 0
	schematicRow:SetSize(math.max(w + 4, 140), 16)
	schematicRow:Show()

	-- Give Reagents clean breathing room below the Skill-ups line without
	-- double-shifting if UpdateRecipeDescription fires after Init.
	local reagents = form.Reagents
	if reagents and desc and reagents.GetPoint and reagents.ClearAllPoints and reagents.SetPoint then
		local point, rel, relPoint, x, y = reagents:GetPoint(1)
		local targetY = hasDesc and -34 or -28
		if point == "TOPLEFT" and rel == desc and relPoint == "BOTTOMLEFT" and (tonumber(y) or 0) > targetY then
			reagents:ClearAllPoints()
			reagents:SetPoint(point, rel, relPoint, x or 0, targetY)
		end
	end
end

function Skillups.Init()
	if schematicInit or ns.QUALITY_CRAFTING then return end
	local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
	local form = page and page.SchematicForm
	if not form then return end
	schematicInit = true

	local row = CreateFrame("Frame", nil, form)
	row:SetSize(180, 16)
	row:EnableMouse(true)
	local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	label:SetPoint("LEFT", row, "LEFT", 0, 0)
	label:SetJustifyH("LEFT")
	row:SetScript("OnEnter", function(self)
		local data = schematicRecipeID and ns.SKILLUPS and ns.SKILLUPS[schematicRecipeID]
		if not (data and GameTooltip) then return end
		local yellow, grey = data[1], data[2]
		local green = math.floor((yellow + grey) / 2)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Skill-up breakpoints", 1, 0.82, 0)
		GameTooltip:AddLine(format("%s at %d  |  %s at %d  |  %s at %d",
			Skillups.Colored("yellow", "Yellow"), yellow,
			Skillups.Colored("green", "Green"), green,
			Skillups.Colored("grey", "Grey"), grey), 1, 1, 1)
		local chance, color = Skillups.Chance(schematicRecipeID)
		if color then
			GameTooltip:AddLine("Now: " .. Skillups.ChanceText(chance, color), 0.9, 0.9, 0.9)
		end
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
	row:Hide()

	schematicRow = row
	schematicText = label

	if hooksecurefunc then
		if form.Init then
			hooksecurefunc(form, "Init", updateSchematicSkillups)
		end
		if form.UpdateRecipeDescription then
			hooksecurefunc(form, "UpdateRecipeDescription", updateSchematicSkillups)
		end
	end
	updateSchematicSkillups(form)
end

if not ns.QUALITY_CRAFTING and CreateFrame then
	local events = CreateFrame("Frame")
	events:RegisterEvent("TRAIT_CONFIG_UPDATED")
	events:RegisterEvent("SPELLS_CHANGED")
	events:SetScript("OnEvent", function()
		cachedAt = nil
		if ns.BestCrafts and ns.BestCrafts.Reprice then ns.BestCrafts.Reprice(true) end
		if ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
		if ns.BestCraftsList and ns.BestCraftsList.Refresh then ns.BestCraftsList.Refresh() end
		if ns.RecipeProfit and ns.RecipeProfit.Refresh then ns.RecipeProfit.Refresh() end
	end)
end
