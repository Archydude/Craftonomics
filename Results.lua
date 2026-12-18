-- Craftonomics: what happens after each craft. Works out what the craft really
-- made (quality you got, multicraft extras, materials resourcefulness returned),
-- adds it to the session total, and celebrates procs.
local _, ns = ...

local Results = {}
ns.Results = Results

local Layout = ns.Layout
local format = string.format

-- The last craft that procced, while it's still the one on screen:
--   { kind, key, multicraft, multicraftValue, saved = { { itemID, qty, value } },
--     savedValue, bonus, actual }
local lastProc

-- The proc to show for this model: same recipe/order, and not while simulating
-- (then Profit/Loss is the what-if forecast).
function Results.ProcFor(model)
	if lastProc and lastProc.kind == model.kind and lastProc.key == model.key and not model.simulating then
		return lastProc
	end
end

function Results.ResetSession()
	if ns.SessionLog and ns.SessionLog.Reset then
		ns.SessionLog.Reset()
	else
		ns.db.session = { total = 0, crafts = 0 }
	end
	if ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
	if ns.Patron and ns.Patron.Redraw then ns.Patron.Redraw() end
end

-- Clicking the session row asks first, so a stray click can't wipe it.
StaticPopupDialogs.CRAFTONOMICS_RESET_SESSION = {
	text = "Reset this session's total?",
	button1 = "Reset",
	button2 = CANCEL,
	OnAccept = function() Results.ResetSession() end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
}

function Results.ConfirmResetSession()
	StaticPopup_Show("CRAFTONOMICS_RESET_SESSION")
end

---------------------------------------------------------------------------
-- Celebration: "+1,234g" floating up from Profit/Loss, a gold border flash, a coin
---------------------------------------------------------------------------

-- The panel's floaters, and the Patron tab's (those sit on UIParent, over the
-- profession window, so the list's rows can't clip them).
local floaters, listFloaters = {}, {}

local POP_SCALE, POP_SECONDS = 1.7, 0.3
local RISE_HEIGHT, RISE_DELAY, RISE_SECONDS = 55, 0.4, 2

-- Fast at first, slowing to a stop.
local function easeOut(progress)
	progress = math.min(math.max(progress, 0), 1)
	return 1 - (1 - progress) ^ 2
end

-- Puts the floater where it is `elapsed` seconds into its animation: scaled
-- about its bottom right corner, which sits at its anchor, raised as it rises.
-- Offsets are in the floater's own scale, hence the division.
local function moveFloater(floater)
	local anchor, elapsed = floater.anchor, floater.elapsed or 0
	local scale = POP_SCALE + (1 - POP_SCALE) * easeOut(elapsed / POP_SECONDS)
	local rise = RISE_HEIGHT * easeOut((elapsed - RISE_DELAY) / RISE_SECONDS)
	floater:SetScale(scale)
	floater:ClearAllPoints()
	floater:SetPoint("BOTTOMRIGHT", anchor[1], anchor[2], anchor[3] / scale, (anchor[4] + rise) / scale)
end

local function createFloater(parent, pool)
	local floater = CreateFrame("Frame", nil, parent)
	floater:SetSize(Layout.WIDTH - 2 * Layout.PAD_SIDE, 44)
	floater:SetFrameLevel(parent:GetFrameLevel() + 10)
	floater.amount = floater:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	floater.amount:SetPoint("BOTTOMRIGHT")
	floater.label = floater:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	floater.label:SetPoint("BOTTOMRIGHT", floater.amount, "TOPRIGHT", 0, 2)

	-- Pops in big, settles, floats up and fades. The pop and the rise move the frame
	-- itself each frame: the coin icons in the text stay behind with Scale and
	-- Translation animations.
	local anim = floater:CreateAnimationGroup()
	local fadeIn = anim:CreateAnimation("Alpha")
	fadeIn:SetFromAlpha(0)
	fadeIn:SetToAlpha(1)
	fadeIn:SetDuration(0.15)
	local fadeOut = anim:CreateAnimation("Alpha")
	fadeOut:SetFromAlpha(1)
	fadeOut:SetToAlpha(0)
	fadeOut:SetStartDelay(1.6)
	fadeOut:SetDuration(0.8)
	anim:SetScript("OnPlay", function() floater.elapsed = 0 end)
	anim:SetScript("OnUpdate", function(_, elapsed)
		floater.elapsed = floater.elapsed + elapsed
		moveFloater(floater)
	end)
	anim:SetScript("OnFinished", function() floater:Hide() end)
	floater.anim = anim

	pool[#pool + 1] = floater
	return floater
end

-- A floater that isn't playing, so quick procs in a row each get their own.
local function getFloater(parent, pool)
	for _, floater in ipairs(pool) do
		if not floater.anim:IsPlaying() then return floater end
	end
	return createFloater(parent, pool)
end

-- The panel border flashes gold, then fades back to grey.
local BORDER_FLASH_SECONDS = 1.5
local function flashBorder(panel)
	panel.flasher = panel.flasher or CreateFrame("Frame", nil, panel)
	local elapsedTotal = 0
	panel.flasher:SetScript("OnUpdate", function(self, elapsed)
		elapsedTotal = elapsedTotal + elapsed
		local p = math.min(elapsedTotal / BORDER_FLASH_SECONDS, 1)
		-- Gold (1, 0.82, 0) back to the border's own color.
		local r, g, b = unpack(Layout.BORDER)
		panel:SetBackdropBorderColor(1 + (r - 1) * p, 0.82 + (g - 0.82) * p, b * p, 1)
		if p >= 1 then self:SetScript("OnUpdate", nil) end
	end)
end

-- The Patron tab's gold and border flash sit in a layer above the profession
-- window: in its own layer, the window comes to the front each time it's
-- clicked and covers them.
local LIST_FX_STRATA = "DIALOG"

-- The Patron tab's order list has no border of its own to color, so a gold one is laid
-- over it and fades out.
local listGlow
local function flashList(list)
	if not listGlow then
		listGlow = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
		listGlow:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16 })
		listGlow:SetBackdropBorderColor(1, 0.82, 0, 1)
		listGlow:EnableMouse(false)
		local fade = listGlow:CreateAnimationGroup()
		local alpha = fade:CreateAnimation("Alpha")
		alpha:SetFromAlpha(1)
		alpha:SetToAlpha(0)
		alpha:SetDuration(BORDER_FLASH_SECONDS)
		alpha:SetSmoothing("IN")
		fade:SetScript("OnFinished", function() listGlow:Hide() end)
		listGlow.fade = fade
	end
	listGlow:SetFrameStrata(LIST_FX_STRATA)
	listGlow:SetFrameLevel(40)
	listGlow:ClearAllPoints()
	listGlow:SetAllPoints(list)
	listGlow:Show()
	listGlow.fade:Stop()
	listGlow.fade:Play()
end

local function setFloaterText(floater, proc)
	local parts = {}
	if proc.multicraft > 0 then parts[#parts + 1] = format("Multicraft x%d", proc.multicraft) end
	if #proc.saved > 0 then parts[#parts + 1] = "Resourcefulness" end
	floater.label:SetText(ns.Color("heading", table.concat(parts, " + ") .. "!"))
	floater.amount:SetText(proc.bonus > 0 and ns.Color("profit", "+" .. ns.Format.Money(proc.bonus)) or "")
end

-- Starts the animation with the floater's bottom right corner at `relativeTo`'s
-- `relativePoint`, offset by x, y.
local function playFloater(floater, relativeTo, relativePoint, x, y)
	floater.anchor = { relativeTo, relativePoint, x, y }
	floater.elapsed = 0
	moveFloater(floater)
	floater:Show()
	floater.anim:Stop()
	floater.anim:Play()
end

local function playCoin()
	if ns.db.procSound and SOUNDKIT and SOUNDKIT.LOOT_WINDOW_COIN_SOUND then
		PlaySound(SOUNDKIT.LOOT_WINDOW_COIN_SOUND)
	end
end

-- On the panel: the gold floats up from Profit/Loss.
local function celebrate(proc)
	playCoin()
	if not ns.db.procFx then return end

	local panel = ns.Panel.Frame()
	flashBorder(panel)

	local floater = getFloater(panel, floaters)
	setFloaterText(floater, proc)
	local anchor = ns.Panel.ProfitAnchor()
	if anchor then
		playFloater(floater, anchor, "TOPRIGHT", 0, 4)
	else
		playFloater(floater, panel, "TOPRIGHT", -Layout.PAD_SIDE, 4)
	end
end

-- On the Patron tab, for an order crafted with its hammer: the gold floats up
-- from `anchor` (the order's Profit), or else from the list's top edge.
local function celebrateOnList(proc, list, anchor)
	playCoin()
	if not ns.db.procFx then return end

	flashList(list)
	local floater = getFloater(UIParent, listFloaters)
	floater:SetFrameStrata(LIST_FX_STRATA)
	floater:SetFrameLevel(50)
	setFloaterText(floater, proc)
	if anchor then
		playFloater(floater, anchor, "TOPRIGHT", 0, 4)
	else
		playFloater(floater, list, "TOPRIGHT", -Layout.PAD_SIDE, 4)
	end
end

---------------------------------------------------------------------------
-- Craft results
---------------------------------------------------------------------------

-- Net value of one crafted item (matching the crafting panel's AH/Vendor/DE
-- recommendation and fee settings), plus its disposal method ("ah", "vendor",
-- or "disenchant").
local function outputUnit(link, itemID, qty, isBoP)
	if not (ns.Prices and (link or itemID)) then return nil, nil end
	local resolved = link or ("item:" .. itemID)
	local price = ns.Prices.Sale and ns.Prices.Sale(resolved, itemID) or nil
	if ns.Prices.NetProceeds then
		local count = math.max(qty or 1, 1)
		local net, info = ns.Prices.NetProceeds(resolved, itemID, price, count, isBoP)
		if net and net > 0 then
			local sellTo = info and (info.soldToDisenchant and "disenchant" or (info.soldToVendor and "vendor" or "ah")) or "ah"
			return net / count, sellTo
		end
		return nil, nil
	end
	if price then
		return ns.db.ahCut and price * (1 - ns.AH_CUT) or price, "ah"
	end
	return nil, nil
end

-- What one craft really made, from the game's craft result and the model that
-- was on screen when it happened.
local function evaluate(data, model)
	local proc = { kind = model.kind, key = model.key, multicraft = 0, saved = {}, savedValue = 0 }

	-- Net value of one crafted item, at the quality you actually got (using the
	-- same AH / vendor / disenchant proceeds rules as the crafting panel).
	local unit, sellTo
	if model.kind == "craft" then
		local isBoP = model.output and model.output.bop or false
		if data.isEnchant then
			if model.output and model.output.link then
				unit, sellTo = outputUnit(model.output.link, model.output.itemID, data.quantity, isBoP)
			end
		elseif (data.hyperlink and data.hyperlink ~= "") or (data.itemID and data.itemID > 0) then
			unit, sellTo = outputUnit(data.hyperlink ~= "" and data.hyperlink or nil, data.itemID, data.quantity, isBoP)
		end
	end

	-- On orders the customer gets the item, so only crafting-page multicraft counts.
	if model.kind == "craft" and (data.multicraft or 0) > 0 then
		proc.multicraft = data.multicraft
		proc.multicraftValue = unit and unit * data.multicraft
	end

	for _, returned in ipairs(data.resourcesReturned or {}) do
		local itemID = returned.reagent and returned.reagent.itemID
		if itemID and (returned.quantity or 0) > 0 then
			local price = ns.Prices.Material(itemID)
			local value = price and price * returned.quantity
			proc.saved[#proc.saved + 1] = { itemID = itemID, qty = returned.quantity, value = value }
			proc.savedValue = proc.savedValue + (value or 0)
		end
	end

	proc.bonus = (proc.multicraftValue or 0) + proc.savedValue
	proc.unit = unit
	proc.sellTo = sellTo
	if unit and (data.quantity or 0) > 0 then
		-- quantity includes the multicraft extras.
		proc.actual = data.quantity * unit - model.realCost + proc.savedValue
	elseif model.realProfit then
		-- Nothing to sell (no price, an enchant, a recraft) is a loss of what the
		-- materials cost, less what resourcefulness gave back. An enchant on a
		-- vellum counts as the forecast for its scroll.
		proc.actual = model.realProfit + proc.bonus
	elseif model.kind == "craft" then
		-- The same while what-if qualities are on screen: the real craft used the
		-- form's materials.
		proc.actual = proc.bonus - model.realCost
	end
	return proc
end

-- Teaches Procs how big this craft's procs were, and adds it to the luck meter:
-- the gold procs were expected to add (the panel's numbers, or for an order from
-- the Patron tab, resourcefulness alone) against what they did.
local function learnProcs(data, model, result)
	local professionID = ns.Procs.ProfessionOf(model.recipeID)
	local providedCost, priced = 0, true
	for _, material in ipairs(model.materials or {}) do
		if material.slot and material.slot.reagentType == Enum.CraftingReagentType.Basic and not material.price then
			priced = false
		end
	end
	for _, material in ipairs(model.provided or {}) do
		if material.price then
			providedCost = providedCost + material.price * material.qty
		else
			priced = false
		end
	end
	local basicCost = ns.Model.BasicCost(model.materials or {}) + providedCost
	local returnedPriced = priced and #result.saved > 0
	for _, item in ipairs(result.saved) do
		if not item.value then returnedPriced = false end
	end
	ns.Procs.Record(professionID, data, returnedPriced and result.savedValue or nil, priced and basicCost or nil)

	local expected = model.procs
	if not expected and model.recipeID then
		expected = ns.Procs.Expected(professionID, ns.Procs.RecipeChances(model.recipeID), nil, basicCost)
	end
	ns.Procs.AddToSession(expected and expected.total, result.bonus)
end

-- The craft that was started last, by the profession window or anything else:
-- { recipeID, orderID, model, remaining, updatedAt, inputs }, or nil when it isn't
-- known (a recraft names no recipe).
local started
local initialized = false
-- Buffers a single craft's split-stack TRADE_SKILL_ITEM_CRAFTED_RESULT burst
-- (e.g. when crafting 2-4x Big Bronze Bomb tops off a bag stack and starts a new
-- stack, causing WoW to emit two back-to-back result events for one cast).
local SPLIT_FLUSH_DELAY = 0.05
local SPLIT_MERGE_WINDOW = 0.10
local SUCCEEDED_FRESH = 0.25
local pendingSplit
local lastSucceeded
local flushPendingSplit

local function noteStart(recipeID, repeatCount, orderID, kind, itemTarget, craftingReagents)
	if pendingSplit and pendingSplit.recipeID and pendingSplit.recipeID ~= recipeID then
		flushPendingSplit()
	end
	local current = ns.Panel and ns.Panel.current
	local snap = current and current.recipeID == recipeID and (not orderID or current.key == orderID) and current or nil
	local total = math.max(math.floor(tonumber(repeatCount) or 1), 1)
	local procCast
	if ns.Processing and ns.Processing.NoteStart then
		procCast = ns.Processing.NoteStart(kind or "recipe", recipeID, repeatCount, itemTarget, craftingReagents, orderID, snap)
	end
	started = {
		recipeID = recipeID, orderID = orderID, model = snap, remaining = total,
		updatedAt = GetTime(), inputs = procCast and procCast.inputs or nil,
	}
	if ns.Panel and ns.Panel.CraftStarted then ns.Panel.CraftStarted(recipeID, total) end
end

local function watchStarts()
	local function watch(name, note)
		if C_TradeSkillUI[name] then hooksecurefunc(C_TradeSkillUI, name, note) end
	end
	watch("CraftRecipe", function(recipeID, repeatCount, craftingReagents, _, orderID)
		noteStart(recipeID, repeatCount, orderID, "recipe", nil, craftingReagents)
	end)
	watch("CraftEnchant", function(recipeID)
		noteStart(recipeID, 1, nil, "enchant")
	end)
	watch("CraftSalvage", function(recipeID, numCasts, itemTarget, craftingReagents)
		noteStart(recipeID, numCasts, nil, "salvage", itemTarget, craftingReagents)
	end)
	watch("RecraftRecipe", function()
		flushPendingSplit()
		started = nil
		if ns.Processing and ns.Processing.ClearActive then ns.Processing.ClearActive() end
		if ns.Panel and ns.Panel.CraftStopped then ns.Panel.CraftStopped() end
	end)
	watch("RecraftRecipeForOrder", function()
		flushPendingSplit()
		started = nil
		if ns.Processing and ns.Processing.ClearActive then ns.Processing.ClearActive() end
		if ns.Panel and ns.Panel.CraftStopped then ns.Panel.CraftStopped() end
	end)
end

local function isKnownCraftSpell(spellID)
	if not (spellID and spellID > 0) then return false end
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
		local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, spellID)
		if ok and info and info.recipeID then return true end
	end
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then
		local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, spellID, false)
		if ok and schem and schem.recipeID then return true end
	end
	if ns.SKILLUPS and ns.SKILLUPS[spellID] then return true end
	return not (C_TradeSkillUI and (C_TradeSkillUI.GetRecipeInfo or C_TradeSkillUI.GetRecipeSchematic))
end

local function resolveCraftRecipeID(data, model, cast)
	local id = (model and model.recipeID)
		or (cast and cast.recipeID)
		or (started and started.recipeID)
		or (data and data.recipeID)
	if id and id > 0 then return id end
	local now = GetTime and GetTime() or 0
	if lastSucceeded and lastSucceeded.spellID and lastSucceeded.spellID > 0
		and (now - (lastSucceeded.at or 0)) <= 2.0
		and isKnownCraftSpell(lastSucceeded.spellID) then
		return lastSucceeded.spellID
	end
	return 0
end

local function fallbackReagents(recipeID)
	if not (recipeID and recipeID > 0 and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic) then return {} end
	local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
	if not (ok and schem and schem.reagentSlotSchematics) then return {} end
	local mats = {}
	for _, slot in ipairs(schem.reagentSlotSchematics) do
		local qty = slot.quantityRequired or 0
		local first = slot.reagents and slot.reagents[1]
		if slot.required ~= false and qty > 0 and first and first.itemID and first.itemID > 0 then
			mats[#mats + 1] = { itemID = first.itemID, qty = qty }
		end
	end
	return mats
end

local function resolveRecipeTitle(recipeID, model, cast)
	local title = (model and model.title) or (cast and cast.name)
	if title and title ~= "" and title ~= "Recipe #0" then return title end
	if recipeID and recipeID > 0 then
		if C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
			local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeID)
			if ok and info and info.name and info.name ~= "" then return info.name end
		end
		if C_Spell and C_Spell.GetSpellName then
			local n = C_Spell.GetSpellName(recipeID)
			if n and n ~= "" then return n end
		end
		return "Recipe #" .. tostring(recipeID)
	end
	-- Return nil when recipeID == 0 so SessionLog falls back to the crafted item's real name.
	return nil
end

local function recordSessionCraft(data, model, result, cast)
	if not (ns.SessionLog and ns.SessionLog.Record) then return end
	local link = data.hyperlink and data.hyperlink ~= "" and data.hyperlink or nil
	local itemID = data.itemID and data.itemID > 0 and data.itemID or nil
	if not itemID and link and C_Item and C_Item.GetItemInfoInstant then
		itemID = C_Item.GetItemInfoInstant(link)
	end
	if data.isEnchant then
		link = model and model.output and model.output.link or link
		itemID = link and C_Item and C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(link) or itemID
	end
	local recipeID = resolveCraftRecipeID(data, model, cast)
	local returnedByID, returnedList = {}, {}
	for _, r in ipairs((result and result.saved) or {}) do
		returnedByID[r.itemID] = (returnedByID[r.itemID] or 0) + (r.qty or 0)
		returnedList[#returnedList + 1] = { itemID = r.itemID, qty = r.qty, value = r.value or 0 }
	end
	local inputs = {}
	local srcMats = (model and model.materials) or (cast and cast.inputs) or (started and started.inputs) or {}
	if #srcMats == 0 and recipeID > 0 then
		srcMats = fallbackReagents(recipeID)
	end
	local inputCostTotal = 0
	for _, mat in ipairs(srcMats) do
		local ret = math.min(returnedByID[mat.itemID] or 0, mat.qty or 0)
		local spent = (mat.qty or 0) - ret
		if spent > 0 then
			local unitPrice = mat.price or (ns.Prices and ns.Prices.Material and ns.Prices.Material(mat.itemID)) or 0
			local lineCost = unitPrice * spent
			inputCostTotal = inputCostTotal + lineCost
			inputs[#inputs + 1] = {
				itemID = mat.itemID,
				qty = spent,
				unit = unitPrice,
				cost = lineCost,
			}
		end
	end
	local outputs = {}
	local qty = math.max(data.quantity or 1, 1)
	local unit = result and result.unit or 0
	local sellTo = result and result.sellTo or nil
	if not result and (not model or model.kind ~= "order") and (link or itemID) then
		local fallbackUnit, fallbackSellTo = outputUnit(link, itemID, qty, nil)
		if fallbackUnit and fallbackUnit > 0 then
			unit, sellTo = fallbackUnit, fallbackSellTo
		end
	end
	if itemID and (not model or model.kind ~= "order") then
		outputs[1] = {
			itemID = itemID,
			link = link or ("item:" .. itemID),
			rank = data.craftingQuality or 0,
			qty = qty,
			unit = unit,
			value = unit * qty,
			sellTo = sellTo,
			multicraft = result and result.multicraft or 0,
		}
	end
	local cost
	if model then
		cost = math.max((model.realCost or 0) - (result and result.savedValue or 0), 0)
	else
		cost = inputCostTotal
	end
	local value = model and model.kind == "order" and (cost + (result and result.actual or 0)) or (unit * qty)
	local actual = result and result.actual or (value - cost)
	local function validIcon(tex)
		return (tex and tex ~= 0 and tex ~= "") and tex or nil
	end
	local icon = validIcon(model and model.icon) or validIcon(cast and cast.icon)
		or validIcon(itemID and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID))
		or validIcon(recipeID > 0 and C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(recipeID))
	ns.SessionLog.Record({
		t = time(),
		kind = (model and model.kind == "order") and "order" or "craft",
		recipeID = recipeID,
		name = resolveRecipeTitle(recipeID, model, cast),
		icon = icon,
		inputs = inputs,
		outputs = outputs,
		returned = returnedList,
		multicraft = result and result.multicraft or 0,
		cost = cost,
		value = value,
		profit = actual,
	})
end

local function handleRegularCraft(data, cast)
	if not data then return end
	-- What this craft took from your bags is its materials, not something used up.
	if ns.Gone then ns.Gone.Crafted() end
	-- One fewer to go in the panel's Crafts box, when it's for this recipe.
	local craftedID = (cast and cast.recipeID) or (started and started.recipeID) or data.recipeID
	local remaining
	if started and started.recipeID == craftedID and started.remaining then
		started.remaining = math.max(started.remaining - 1, 0)
		started.updatedAt = GetTime()
		remaining = started.remaining
	end
	if ns.Panel and ns.Panel.Crafted then ns.Panel.Crafted(craftedID, remaining) end
	if ns.CraftQueue and ns.CraftQueue.Crafted and not (started and started.orderID) then
		ns.CraftQueue.Crafted(craftedID)
	end
	local panel = ns.Panel and ns.Panel.Frame and ns.Panel.Frame()
	-- On screen: the panel still counts as shown while the profession window is closed.
	local shown = panel and panel:IsVisible()
	-- A craft from the Patron tab's hammer: the panel isn't showing that
	-- order, so the list's numbers for it are used, and procs show on the list.
	local listModel = ns.Craft and ns.Craft.TakeCraftModel and ns.Craft.TakeCraftModel()
	local panelModel = shown and ns.Panel and ns.Panel.current
	-- The panel can be on another recipe than the one crafting: fall back to the
	-- model snapshotted when the batch started so session & Ledger still count it.
	if panelModel and started and panelModel.recipeID and panelModel.recipeID ~= started.recipeID then panelModel = nil end
	local model = listModel or panelModel or (cast and cast.model) or (started and started.model)
	if not model then
		ns.Ledger.RecordCraft(data, nil, nil, started)
		recordSessionCraft(data, nil, nil, cast)
		return
	end

	local result = evaluate(data, model)
	ns.Ledger.RecordCraft(data, model, result)
	recordSessionCraft(data, model, result, cast)

	-- Every craft counts, those with nothing to sell as a loss of what their materials cost.
	if result.actual then
		local session = ns.db.session
		session.total = session.total + result.actual
		session.crafts = session.crafts + 1
		learnProcs(data, model, result)
	end

	-- The Patron tab's session total has a new amount.
	if ns.Patron and ns.Patron.QueueRedraw then ns.Patron.QueueRedraw(true) end
	if result.multicraft == 0 and #result.saved == 0 then
		-- A craft without procs: Profit/Loss goes back to the normal forecast when on this recipe.
		if panelModel then lastProc = nil end
		if ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
		return
	end

	lastProc = result
	if listModel then
		local list, anchor = ns.Patron.ProcTarget(listModel.key)
		if list then
			celebrateOnList(result, list, anchor)
			return
		end
	end
	if not (shown and panelModel) then
		-- Not showing this recipe on screen; the coin sound still says it procced.
		playCoin()
		if shown and ns.Panel and ns.Panel.Refresh then ns.Panel.Refresh() end
		return
	end
	ns.Panel.Render() -- now, so the animation starts from the updated Profit line
	celebrate(result)
end

local function copyCraftData(data)
	local copy = {}
	for k, v in pairs(data) do copy[k] = v end
	if data.resourcesReturned then
		local list = {}
		for i, r in ipairs(data.resourcesReturned) do list[i] = r end
		copy.resourcesReturned = list
	end
	return copy
end

local function recipeYieldsMultiple(recipeID)
	if not (recipeID and recipeID > 0 and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic) then
		return false
	end
	local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
	return ok and schem ~= nil and (schem.quantityMax or schem.quantityMin or 1) > 1
end

local function packetItemID(data)
	if data.itemID and data.itemID > 0 then return data.itemID end
	if data.hyperlink and data.hyperlink ~= "" and C_Item and C_Item.GetItemInfoInstant then
		return C_Item.GetItemInfoInstant(data.hyperlink)
	end
end

local function shouldCoalesce(data, recipeID, now)
	if data.isEnchant or data.firstCraftReward then return false end
	if started and started.orderID then return false end
	if not packetItemID(data) then return false end
	if type(data.operationID) == "number" and data.operationID > 0 then return true end
	if (data.multicraft or 0) > 0 or data.bonusCraft then return true end
	if recipeYieldsMultiple(recipeID) then return true end
	if lastSucceeded and (now - lastSucceeded.at) <= SUCCEEDED_FRESH
		and (not recipeID or not lastSucceeded.spellID or lastSucceeded.spellID == recipeID) then
		return true
	end
	return false
end

local function canMergeSplit(bucket, data, itemID, recipeID, now)
	if data.isEnchant or data.firstCraftReward then return false end
	if not (itemID and itemID == bucket.itemID) then return false end
	if (data.craftingQuality or 0) ~= bucket.rank then return false end
	if recipeID and bucket.recipeID and recipeID ~= bucket.recipeID then return false end
	local opID = type(data.operationID) == "number" and data.operationID > 0 and data.operationID or nil
	if opID and bucket.opID and opID == bucket.opID then return true end
	if (now - bucket.lastAt) > SPLIT_MERGE_WINDOW then return false end
	if bucket.hadCast and lastSucceeded and lastSucceeded.guid ~= bucket.castGUID then return false end
	return true
end

flushPendingSplit = function()
	local bucket = pendingSplit
	if not bucket then return end
	pendingSplit = nil
	handleRegularCraft(bucket.data, bucket.cast)
end

local function onCraftResult(data)
	if not data then return end
	if ns.Processing and ns.Processing.OnCraftResult and ns.Processing.OnCraftResult(data) then
		return
	end
	local now = GetTime and GetTime() or 0
	local itemID = packetItemID(data)
	local recipeID = resolveCraftRecipeID(data, nil, nil)
	if recipeID == 0 then recipeID = nil end

	if pendingSplit then
		if canMergeSplit(pendingSplit, data, itemID, recipeID, now) then
			local dst = pendingSplit.data
			dst.quantity = (dst.quantity or 0) + (data.quantity or 0)
			dst.multicraft = (dst.multicraft or 0) + (data.multicraft or 0)
			if data.resourcesReturned and #data.resourcesReturned > 0 then
				dst.resourcesReturned = dst.resourcesReturned or {}
				for _, r in ipairs(data.resourcesReturned) do
					dst.resourcesReturned[#dst.resourcesReturned + 1] = r
				end
			end
			pendingSplit.lastAt = now
			local token = pendingSplit.token + 1
			pendingSplit.token = token
			local bucket = pendingSplit
			C_Timer.After(SPLIT_FLUSH_DELAY, function()
				if pendingSplit == bucket and bucket.token == token then
					flushPendingSplit()
				end
			end)
			return
		end
		flushPendingSplit()
	end

	if shouldCoalesce(data, recipeID, now) then
		local freshCast = lastSucceeded and (now - lastSucceeded.at) <= SUCCEEDED_FRESH
			and (not recipeID or not lastSucceeded.spellID or lastSucceeded.spellID == recipeID)
		local panel = ns.Panel and ns.Panel.Frame and ns.Panel.Frame()
		local panelModel = (panel and panel:IsVisible()) and ns.Panel and ns.Panel.current or nil
		if panelModel and recipeID and panelModel.recipeID and panelModel.recipeID ~= recipeID then panelModel = nil end
		local snapModel = panelModel or (started and started.model)
		local bucket = {
			data = copyCraftData(data),
			itemID = itemID,
			rank = data.craftingQuality or 0,
			recipeID = recipeID,
			cast = (recipeID or snapModel) and { recipeID = recipeID, model = snapModel } or nil,
			opID = type(data.operationID) == "number" and data.operationID > 0 and data.operationID or nil,
			castGUID = freshCast and lastSucceeded.guid or nil,
			hadCast = freshCast and true or false,
			lastAt = now,
			token = 1,
		}
		pendingSplit = bucket
		C_Timer.After(SPLIT_FLUSH_DELAY, function()
			if pendingSplit == bucket and bucket.token == 1 then
				flushPendingSplit()
			end
		end)
		return
	end

	handleRegularCraft(data, nil)
end

-- Testing (/craftonomics testproc): a made-up resourcefulness proc, on the Patron
-- orders list when it's open, otherwise on the panel. Nothing is counted.
-- Returns where it showed: "list", "panel" or nil.
function Results.TestProc()
	local proc = { multicraft = 0, saved = { { qty = 1 } }, bonus = 12345678 }
	local list = ns.Patron.ProcTarget()
	if list then
		celebrateOnList(proc, list)
		return "list"
	end
	local panel = ns.Panel.Frame()
	if panel and panel:IsShown() then
		celebrate(proc)
		return "panel"
	end
end

function Results.Init()
	if initialized then return end
	initialized = true
	if ns.Processing then
		if ns.Processing.SetRegularHandler then ns.Processing.SetRegularHandler(handleRegularCraft) end
		if ns.Processing.Init then ns.Processing.Init() end
	end
	watchStarts()
	local events = CreateFrame("Frame")
	events:RegisterEvent("TRADE_SKILL_ITEM_CRAFTED_RESULT")
	events:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	events:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	events:RegisterEvent("UNIT_SPELLCAST_FAILED")
	events:RegisterEvent("PLAYER_LOGOUT")
	events:SetScript("OnEvent", function(_, event, ...)
		if event == "TRADE_SKILL_ITEM_CRAFTED_RESULT" then
			onCraftResult(...)
			return
		end
		if event == "PLAYER_LOGOUT" then
			flushPendingSplit()
			if ns.Processing and ns.Processing.FlushAll then ns.Processing.FlushAll() end
			return
		end
		local unit, castGUID, spellID = ...
		if issecretvalue and (issecretvalue(unit) or issecretvalue(castGUID) or issecretvalue(spellID)) then
			return
		end
		if unit ~= "player" then return end
		if event == "UNIT_SPELLCAST_SUCCEEDED" then
			local now = GetTime and GetTime() or 0
			lastSucceeded = { spellID = spellID, guid = castGUID, at = now }
			if pendingSplit and (not pendingSplit.recipeID or not spellID or pendingSplit.recipeID == spellID) then
				if pendingSplit.hadCast and castGUID ~= pendingSplit.castGUID then
					flushPendingSplit()
				elseif not pendingSplit.hadCast then
					pendingSplit.castGUID = castGUID
					pendingSplit.hadCast = true
				end
			end
			return
		end
		if started and started.remaining and started.remaining > 0
			and (not spellID or spellID == started.recipeID) then
			started.remaining = 0
			flushPendingSplit()
			if ns.Processing and ns.Processing.FlushAll then ns.Processing.FlushAll() end
			if ns.Panel and ns.Panel.CraftStopped then ns.Panel.CraftStopped(started.recipeID) end
		end
	end)
end
