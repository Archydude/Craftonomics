-- Craftonomics: everything that reads Blizzard's profession window internals
-- (frame fields, the crafting form's "transaction", mixin methods). Blizzard can
-- change these in any patch, so they live here and nowhere else.
--
-- The addon reads them and follows them with hooks. The exceptions are
-- Blizzard.UseMaterials, which fills the form the way Blizzard's own quality
-- picker does, and only when the player clicks or ticks a box for it, and
-- Blizzard.SetCraftAmount, which puts the panel's number of crafts in the amount
-- box next to Create.
local _, ns = ...

local Blizzard = {}
ns.Blizzard = Blizzard

local format = string.format

-- The order the order screen last showed (from its SetOrder).
local currentOrder

function Blizzard.IsLoaded()
	return ProfessionsFrame and ProfessionsFrame.CraftingPage and true or false
end

-- Whether the profession window has crafting orders. Forever's has none, and no
-- tab bar either: its professions are side tabs on the right.
function Blizzard.HasOrders()
	return ProfessionsFrame and ProfessionsFrame.OrdersPage ~= nil or false
end

function Blizzard.HasTabBar()
	return ProfessionsFrame and ProfessionsFrame.TabSystem ~= nil or false
end

-- Calls onChange() whenever what the panel shows may have changed.
function Blizzard.Watch(onChange, owner)
	if Blizzard.HasOrders() then
		local orderView = ProfessionsFrame.OrdersPage.OrderView
		hooksecurefunc(orderView, "SetOrder", function(_, order)
			currentOrder = order
			onChange()
		end)
		orderView:HookScript("OnShow", onChange)
		orderView:HookScript("OnHide", onChange)
	end

	local craftPage = ProfessionsFrame.CraftingPage
	hooksecurefunc(craftPage.SchematicForm, "Init", onChange)
	-- Fires when the expected quality changes (materials, concentration).
	hooksecurefunc(craftPage.SchematicForm, "UpdateDetailsStats", onChange)
	craftPage:HookScript("OnShow", onChange)
	craftPage:HookScript("OnHide", onChange)

	EventRegistry:RegisterCallback("Professions.AllocationUpdated", onChange, owner)
	EventRegistry:RegisterCallback("Professions.TransactionUpdated", onChange, owner)
end

-- Whether the profession window shows this character's own profession, not a
-- linked or guild member's one or an NPC's.
function Blizzard.IsOwnProfession()
	if not (ProfessionsFrame and ProfessionsFrame:IsShown()) then return false end
	if Professions and Professions.InLocalCraftingMode then return Professions.InLocalCraftingMode() end
	return not (C_TradeSkillUI.IsNPCCrafting() or C_TradeSkillUI.IsTradeSkillGuild()
		or C_TradeSkillUI.IsTradeSkillGuildMember() or C_TradeSkillUI.IsTradeSkillLinked())
end

-- Which page is showing: "order", "craft" or nil.
function Blizzard.ActivePage()
	if Blizzard.HasOrders() and ProfessionsFrame.OrdersPage.OrderView:IsVisible() and currentOrder then
		return "order"
	end
	local craftPage = ProfessionsFrame.CraftingPage
	if craftPage:IsVisible() and (craftPage.SchematicForm:IsVisible()
		or (ns.Unlearned and ns.Unlearned.IsSelected and ns.Unlearned.IsSelected())) then
		return "craft"
	end
end

local function hasReagentSlots(schematic)
	if not (schematic and schematic.reagentSlotSchematics) then return false end
	for _, slot in ipairs(schematic.reagentSlotSchematics) do
		if slot and slot.reagents and #slot.reagents > 0 then return true end
	end
	return false
end

-- Whether an entry shown on the crafting page is actually craftable (not a
-- Fishing/Herbalism/Mining/Skinning journal entry or informational dummy page).
function Blizzard.IsCraftableRecipe(recipeInfo, schematic, isRecraft)
	if not (recipeInfo and schematic) then return false end
	if recipeInfo.isDummyRecipe or recipeInfo.isGatheringRecipe or schematic.isGatheringRecipe then
		return false
	end
	local recipeTypes = Enum and Enum.TradeskillRecipeType
	if recipeTypes and recipeTypes.Gathering and schematic.recipeType == recipeTypes.Gathering then
		return false
	end
	if isRecraft or recipeInfo.isRecraft or schematic.isRecraft then return true end
	if recipeInfo.isSalvageRecipe
		or (recipeTypes and recipeTypes.Salvage and schematic.recipeType == recipeTypes.Salvage) then
		return true
	end
	if (recipeTypes and recipeTypes.Enchant and schematic.recipeType == recipeTypes.Enchant)
		or (ns.ENCHANT_SCROLLS and recipeInfo.recipeID and ns.ENCHANT_SCROLLS[recipeInfo.recipeID]) then
		return true
	end
	if schematic.outputItemID and schematic.outputItemID > 0 then return true end
	return hasReagentSlots(schematic)
end

-- The recipe on the crafting page: { recipeInfo, schematic, transaction, isRecraft }.
-- Nil when nothing craftable is selected (e.g. Fishing / Gathering journal entries).
function Blizzard.CraftContext()
	if ns.Unlearned and ns.Unlearned.CraftContext then
		local uctx = ns.Unlearned.CraftContext()
		if uctx then return uctx end
	end
	local form = ProfessionsFrame.CraftingPage.SchematicForm
	local recipeInfo, schematic, transaction = form:GetRecipeInfo(), form.recipeSchematic, form.transaction
	if not (recipeInfo and schematic and transaction) then return end
	local isRecraft = transaction.IsRecraft and transaction:IsRecraft() or false
	if not Blizzard.IsCraftableRecipe(recipeInfo, schematic, isRecraft) then return end
	return {
		recipeInfo = recipeInfo,
		schematic = schematic,
		transaction = transaction,
		isRecraft = isRecraft,
	}
end

-- The open crafting order: { order, schematic, transaction, recipeInfo, provided, live }.
-- `provided` marks the slots the customer filled; `live` is true when the order
-- screen's form belongs to this order.
function Blizzard.OrderContext()
	local order = currentOrder
	if not order then return end
	local view = ProfessionsFrame.OrdersPage.OrderView
	local form = view.OrderDetails and view.OrderDetails.SchematicForm
	local live = form ~= nil and view.order == order

	-- Use the order screen's own recipe data so slot numbers match its form.
	local schematic = (live and form.recipeSchematic)
		or C_TradeSkillUI.GetRecipeSchematic(order.spellID, order.isRecraft)
	if not schematic then return end

	-- The order's own list is always right. Blizzard's table adds recraft
	-- modifications, but it's left empty once the order has been crafted, so it
	-- can't be used on its own.
	local provided = {}
	for _, reagent in ipairs(order.reagents) do provided[reagent.slotIndex] = true end
	if live and view.reagentSlotProvidedByCustomer then
		for slotIndex in pairs(view.reagentSlotProvidedByCustomer) do provided[slotIndex] = true end
	end

	return {
		order = order,
		schematic = schematic,
		transaction = form and form.transaction,
		recipeInfo = form and form:GetRecipeInfo(),
		provided = provided,
		live = live,
	}
end

-- What the form has in a slot: { { itemID, qty } ... }.
function Blizzard.Allocated(transaction, slotIndex)
	local list = {}
	local allocations = transaction and transaction.GetAllocations and transaction:GetAllocations(slotIndex)
	if allocations and allocations.Enumerate then
		for _, allocation in allocations:Enumerate() do
			local reagent, qty = allocation:GetReagent(), allocation:GetQuantity()
			if reagent and reagent.itemID and qty and qty > 0 then
				list[#list + 1] = { itemID = reagent.itemID, qty = qty }
			end
		end
	end
	return list
end

-- The order screen's form, or nil without crafting orders.
local function orderForm()
	if not Blizzard.HasOrders() then return end
	local details = ProfessionsFrame.OrdersPage.OrderView.OrderDetails
	return details and details.SchematicForm
end

-- The form showing: the order screen's or the crafting page's, or nil.
local function activeForm()
	local page = Blizzard.ActivePage()
	if page == "order" then return orderForm() end
	if page == "craft" then return ProfessionsFrame.CraftingPage.SchematicForm end
end

-- Puts materials in the form showing, the way Blizzard's quality picker does:
-- `picks` is slotIndex -> itemID, the full amount each. With `concentrate`, also
-- turns on concentration. A slot you don't own enough for is left as it is;
-- returns those as { { itemID, qty short } ... }.
function Blizzard.UseMaterials(picks, concentrate)
	local form = activeForm()
	local transaction, schematic = form and form.transaction, form and form.recipeSchematic
	if not (transaction and schematic) then return {} end
	local charOnly = transaction.ShouldUseCharacterInventoryOnly and transaction:ShouldUseCharacterInventoryOnly()
	local short, changed = {}, false
	for slotIndex, itemID in pairs(picks) do
		local slot = schematic.reagentSlotSchematics[slotIndex]
		local reagent
		for _, candidate in ipairs(slot and slot.reagents or {}) do
			if candidate.itemID == itemID then reagent = candidate end
		end
		if reagent then
			local qty = slot.quantityRequired
			local have = ProfessionsUtil and ProfessionsUtil.GetReagentQuantityInPossession
				and ProfessionsUtil.GetReagentQuantityInPossession(reagent, charOnly) or ns.Model.Owned(itemID)
			if have >= qty then
				transaction:OverwriteAllocation(slotIndex, reagent, qty)
				changed = true
			else
				short[#short + 1] = { itemID = itemID, qty = qty - have }
			end
		end
	end
	if changed then
		-- Keeps the form from putting its own choice back on its next refresh.
		transaction:SetManuallyAllocated(true)
		form:UpdateAllSlots()
	end
	if concentrate and transaction.SetApplyConcentration then
		transaction:SetApplyConcentration(true)
		if form.UpdateDetailsStats then form:UpdateDetailsStats() end
	end
	return short
end

-- Turns concentration off on the open form, if it's currently on.
function Blizzard.StopConcentration()
	local form = activeForm()
	local transaction = form and form.transaction
	if transaction and transaction.SetApplyConcentration and Blizzard.IsConcentrating(transaction) then
		transaction:SetApplyConcentration(false)
		if form.UpdateDetailsStats then form:UpdateDetailsStats() end
	end
end

-- The "Use Best Quality Reagents" checkboxes: the order form's and the crafting
-- page's.
function Blizzard.BestQualityBoxes()
	local boxes = {}
	for _, form in pairs({ orderForm(), ProfessionsFrame.CraftingPage.SchematicForm }) do
		if form.AllocateBestQualityCheckbox then boxes[#boxes + 1] = form.AllocateBestQualityCheckbox end
	end
	return boxes
end

-- Where the form's reagent columns end, in screen units.
function Blizzard.ReagentsBottom(form)
	local bottom = math.huge
	for _, container in ipairs({ form.Reagents, form.OptionalReagents }) do
		if container:IsShown() then bottom = math.min(bottom, container:GetBottom() or bottom) end
	end
	return bottom
end

-- Calls onLaidOut(form) the frame after a form lays out a recipe, and next frame
-- for what the forms show now.
function Blizzard.WatchLayout(onLaidOut)
	for _, form in pairs({ orderForm(), ProfessionsFrame.CraftingPage.SchematicForm }) do
		local function laidOut() C_Timer.After(0, function() onLaidOut(form) end) end
		hooksecurefunc(form, "Init", laidOut)
		laidOut()
	end
end

-- Turns Blizzard's "Use Best Quality Reagents" off: its setting and its checkboxes.
function Blizzard.StopBestQuality()
	if Professions.ShouldAllocateBestQualityReagents() then
		Professions.SetShouldAllocateBestQualityReagents(false)
	end
	for _, box in ipairs(Blizzard.BestQualityBoxes()) do box:SetChecked(false) end
end

-- Calls onBestQuality(checked) after the player clicks "Use Best Quality
-- Reagents" on either form (Blizzard has re-filled the form by then), and
-- onNewForm() when the order screen shows an order or the crafting page a recipe.
function Blizzard.WatchForms(onBestQuality, onNewForm, owner)
	for _, form in pairs({ orderForm(), ProfessionsFrame.CraftingPage.SchematicForm }) do
		form:RegisterCallback(ProfessionsRecipeSchematicFormMixin.Event.UseBestQualityModified,
			function(_, checked) onBestQuality(checked) end, owner)
	end
	if Blizzard.HasOrders() then hooksecurefunc(ProfessionsFrame.OrdersPage.OrderView, "SetOrder", onNewForm) end
	hooksecurefunc(ProfessionsFrame.CraftingPage.SchematicForm, "Init", onNewForm)
end

-- Fills the form showing the way Blizzard does by itself (lowest or best
-- quality, following its checkbox), as unticking that checkbox does. With
-- `stopConcentration`, also turns concentration off.
function Blizzard.ResetMaterials(stopConcentration)
	local page, form = Blizzard.ActivePage(), activeForm()
	local transaction = form and form.transaction
	if not transaction then return end
	if page == "craft" and transaction.SetManuallyAllocated then transaction:SetManuallyAllocated(false) end
	Professions.AllocateAllBasicReagents(transaction, Professions.ShouldAllocateBestQualityReagents())
	-- Puts back what the customer provides, as Blizzard does after re-filling.
	local view = page == "order" and ProfessionsFrame.OrdersPage.OrderView
	if view and view.SchematicPostInit then view:SchematicPostInit() end
	form:UpdateAllSlots()
	if stopConcentration and transaction.SetApplyConcentration then transaction:SetApplyConcentration(false) end
end

-- Whether the order form is applying concentration.
function Blizzard.IsConcentrating(transaction)
	return transaction and transaction.IsApplyingConcentration and transaction:IsApplyingConcentration() or false
end

-- A material that comes in several qualities (Blizzard's own rule for showing
-- its quality picker).
function Blizzard.IsQualitySlot(slot)
	return slot.reagentType == Enum.CraftingReagentType.Basic and #slot.reagents > 1
end

-- The reagent list the game uses to predict quality: what's in the form, with
-- picked qualities (slotIndex -> itemID) swapped in. Same shape Blizzard's form builds.
local function reagentsForPrediction(schematic, transaction, overrides)
	if not next(overrides) then return transaction:CreateCraftingReagentInfoTbl() end
	local list = {}
	for slotIndex, slot in ipairs(schematic.reagentSlotSchematics) do
		if slot.dataSlotType == Enum.TradeskillSlotDataType.ModifiedReagent then
			local override = overrides[slotIndex]
			if override then
				list[#list + 1] = { reagent = { itemID = override }, dataSlotIndex = slot.dataSlotIndex, quantity = slot.quantityRequired }
			else
				local allocations = transaction:GetAllocations(slotIndex)
				if allocations then
					for _, allocation in allocations:Enumerate() do
						local qty = allocation:GetQuantity()
						if qty > 0 then
							list[#list + 1] = { reagent = allocation:GetReagent(), dataSlotIndex = slot.dataSlotIndex, quantity = qty }
						end
					end
				end
			end
		end
	end
	return list
end

local function skillOf(info)
	return (info.baseSkill or 0) + (info.bonusSkill or 0)
end

-- The game's answers this frame. One redraw asks some questions more than once
-- (the form's own quality, say), and each takes a while. GetTime() stays the same
-- all frame, so a new frame starts over.
local answers, answersAt = {}, nil

-- `fn(recipeID, reagents, guid, extra)`, guarded, asked once per frame for the
-- same arguments. False when the game rejected the question.
local function ask(fn, recipeID, reagents, guid, extra)
	local now = GetTime()
	if answersAt ~= now then
		wipe(answers)
		answersAt = now
	end
	local parts = { tostring(fn), recipeID, tostring(guid), tostring(extra) }
	for _, entry in ipairs(reagents) do
		local reagent = entry.reagent or {}
		parts[#parts + 1] = format("%s=%sx%s", tostring(entry.dataSlotIndex),
			tostring(reagent.itemID or reagent.currencyID), tostring(entry.quantity))
	end
	local key = table.concat(parts, ":")
	local answer = answers[key]
	if answer == nil then
		local ok, result = pcall(fn, recipeID, reagents, guid, extra)
		answer = ok and result or false
		answers[key] = answer
	end
	return answer
end

-- Leaves out the optional and finishing reagents you put in that raise your skill
-- (found by asking the game without each one). Advice on what to buy or use has
-- to reach the minimum quality without them: they're used up by the craft, and
-- you may not have one next time. Reagents that do something else (an embellishment
-- that makes the craft harder, say) stay, and so does whatever the customer provides
-- (`provided`, slotIndex -> true).
local function withoutBoosters(recipeID, schematic, transaction, reagents, provided)
	local slotOf = {}
	for slotIndex, slot in ipairs(schematic.reagentSlotSchematics) do
		if slot.dataSlotIndex then slotOf[slot.dataSlotIndex] = slotIndex end
	end
	local guid = transaction:GetAllocationItemGUID()
	local function skillWith(list)
		local info = ask(C_TradeSkillUI.GetCraftingOperationInfo, recipeID, list, guid, false)
		return info and skillOf(info) or nil
	end

	local full, kept = nil, {}
	for i, reagent in ipairs(reagents) do
		local slotIndex = slotOf[reagent.dataSlotIndex]
		local slot = slotIndex and schematic.reagentSlotSchematics[slotIndex]
		local boosts = false
		if slot and slot.reagentType ~= Enum.CraftingReagentType.Basic and not (provided and provided[slotIndex]) then
			full = full or skillWith(reagents)
			local without = {}
			for j, other in ipairs(reagents) do
				if j ~= i then without[#without + 1] = other end
			end
			local skill = full and skillWith(without)
			boosts = skill ~= nil and skill < full
		end
		if not boosts then kept[#kept + 1] = reagent end
	end
	return kept
end

-- Asks the game how a craft with these materials turns out. The game may reject a
-- made-up material list (that's what what-if builds), so these calls are guarded.
-- Also returns whether the answer includes concentration.
local function operationInfo(recipeID, reagents, transaction, forceConcentrate)
	local guid = transaction:GetAllocationItemGUID()
	local concentrating = forceConcentrate
	if concentrating == nil then
		concentrating = transaction.IsApplyingConcentration and transaction:IsApplyingConcentration() or false
	end
	local info = ask(C_TradeSkillUI.GetCraftingOperationInfo, recipeID, reagents, guid, concentrating)
	local fellBack = false
	if not info and concentrating then
		-- Changed materials can raise the concentration cost past what you have.
		concentrating = false
		fellBack = true
		info = ask(C_TradeSkillUI.GetCraftingOperationInfo, recipeID, reagents, guid, false)
	end
	if not info then return nil end
	return info, concentrating, fellBack
end

-- The reagents to predict with. `advice`: for advice on what to buy or use, so
-- leave out your skill boosters; it's the slots the customer provides
-- (slotIndex -> true, {} for none), which always stay.
local function predictionReagents(recipeID, schematic, transaction, overrides, advice)
	local reagents = reagentsForPrediction(schematic, transaction, overrides)
	if advice then reagents = withoutBoosters(recipeID, schematic, transaction, reagents, advice) end
	return reagents
end

-- The quality tier the game predicts for these materials, or nil. Also the
-- concentration that prediction spends (or nil), whether it fell back from
-- concentration, and the concentration currencyID. `forceConcentrate`: when
-- boolean, overrides the form's current Concentrate toggle.
function Blizzard.PredictQuality(recipeID, schematic, transaction, overrides, advice, forceConcentrate)
	local reagents = predictionReagents(recipeID, schematic, transaction, overrides, advice)
	local info, concentrating, fellBack = operationInfo(recipeID, reagents, transaction, forceConcentrate)
	if not info then return nil end
	local cost = concentrating and info.concentrationCost or 0
	return info.craftingQuality, cost > 0 and cost or nil, fellBack, info.concentrationCurrencyID
end

-- The game's answer about the recipe on the crafting page ("operation info"), with
-- `overrides` (slotIndex -> itemID) swapped into the form's materials, or nil.
function Blizzard.CraftInfo(ctx, overrides)
	if ctx and ctx.unlearned then return nil end
	local reagents = reagentsForPrediction(ctx.schematic, ctx.transaction, overrides or {})
	return (operationInfo(ctx.recipeInfo.recipeID, reagents, ctx.transaction, ctx.concentrate))
end

-- The concentration crafting with what's in the form would take, or nil.
-- `advice`: see predictionReagents.
function Blizzard.FormConcentrationCost(recipeID, schematic, transaction, advice)
	local info = operationInfo(recipeID, predictionReagents(recipeID, schematic, transaction, {}, advice), transaction)
	return info and info.concentrationCost
end

-- Enchants have no item for the game to name, but on a vellum they make a scroll
-- to sell (see EnchantScrolls.lua). WoW Forever has neither vellums nor scrolls:
-- an enchant makes nothing to sell there.

-- Whether a recipe makes a scroll. With `transaction` (the form's), not when the
-- form has something other than a vellum to enchant.
function Blizzard.MakesScroll(recipeID, transaction)
	if not ns.QUALITY_CRAFTING or not ns.ENCHANT_SCROLLS[recipeID] then return false end
	local target = transaction and transaction:GetEnchantAllocation()
	return not target or target:GetItemID() == ns.VELLUM_ITEM
end

-- The scroll a recipe makes at a rank (nil for no ranks): link and itemID, or nil.
-- Until the game has the item, the link takes the recipe's name, which is the
-- scroll's too. It has all a real link's colons: TSM can't read it without them.
function Blizzard.ScrollAt(recipeID, name, rank)
	local itemID = ns.ENCHANT_SCROLLS[recipeID][rank or 1]
	if not itemID then return end
	local link = select(2, C_Item.GetItemInfo(itemID))
	return link or format("|cffffffff|Hitem:%d::::::::::::::|h[%s]|h|r", itemID, name), itemID
end

-- A schematic as a scroll recipe sells and buys: one made per craft, and a vellum
-- as one more required slot. A copy for pricing and shopping: the game has no
-- such slot, so it can't go in a form.
function Blizzard.ScrollSchematic(schematic)
	local copy = {}
	for key, value in pairs(schematic) do copy[key] = value end
	copy.quantityMin, copy.quantityMax = 1, 1
	copy.reagentSlotSchematics = { unpack(schematic.reagentSlotSchematics) }
	table.insert(copy.reagentSlotSchematics, { required = true, quantityRequired = 1, reagents = { { itemID = ns.VELLUM_ITEM } } })
	return copy
end

-- The item a craft makes at its predicted quality: link, itemID, whether the
-- game could predict the quality for the picked qualities (if not, the form's own
-- materials are used), and that quality tier (nil for items without ranks).
function Blizzard.ExpectedOutput(ctx, overrides)
	if ctx and ctx.unlearned then
		local id = ctx.schematic and ctx.schematic.outputItemID
		if not id then return nil, nil, true, nil end
		local link = select(2, C_Item.GetItemInfo(id))
		if not link and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
		return link or ("item:" .. id), id, true, nil
	end
	local recipeInfo, schematic, transaction = ctx.recipeInfo, ctx.schematic, ctx.transaction
	local recipeID = recipeInfo.recipeID
	local reagents = reagentsForPrediction(schematic, transaction, overrides)
	local predicted = true

	local quality, qualityID
	if recipeInfo.qualityIDs and schematic.hasCraftingOperationInfo then
		local info = operationInfo(recipeID, reagents, transaction, ctx.concentrate)
		if not info and next(overrides) then
			predicted = false
			reagents = transaction:CreateCraftingReagentInfoTbl()
			info = operationInfo(recipeID, reagents, transaction, ctx.concentrate)
		end
		quality = info and info.craftingQuality
		qualityID = quality and recipeInfo.qualityIDs[quality]
	end

	if Blizzard.MakesScroll(recipeID, transaction) then
		local link, itemID = Blizzard.ScrollAt(recipeID, recipeInfo.name, qualityID and quality)
		return link, itemID, predicted, qualityID and quality
	end

	local output = ask(C_TradeSkillUI.GetRecipeOutputItemData, recipeID, reagents,
		transaction:GetAllocationItemGUID(), qualityID)
	if not output then return nil, nil, predicted end
	return output.hyperlink, output.itemID, predicted, qualityID and quality
end

-- The item a craft makes at a quality tier, with what's in the form: link and
-- itemID, or nil.
function Blizzard.OutputAtQuality(recipeInfo, transaction, quality)
	local qualityID = recipeInfo.qualityIDs and recipeInfo.qualityIDs[quality]
	if not qualityID then return end
	if Blizzard.MakesScroll(recipeInfo.recipeID, transaction) then
		return Blizzard.ScrollAt(recipeInfo.recipeID, recipeInfo.name, quality)
	end
	local output = ask(C_TradeSkillUI.GetRecipeOutputItemData, recipeInfo.recipeID,
		transaction:CreateCraftingReagentInfoTbl(), transaction:GetAllocationItemGUID(), qualityID)
	if output then return output.hyperlink, output.itemID end
end

-- Inline icon for a quality, from the game's quality info.
local function qualityIcon(info)
	if info.iconChat and Professions and Professions.GetChatIconMarkupForQuality then
		return Professions.GetChatIconMarkupForQuality(info, true)
	end
	if info.iconSmall then
		return CreateAtlasMarkup(info.iconSmall, ns.Layout.ICON_SIZE, ns.Layout.ICON_SIZE)
	end
end

-- Quality icon of a crafted item's tier, or nil if it has none.
function Blizzard.ItemQualityMarkup(recipeID, quality)
	-- Guarded: it can be a recipe another of your characters knows.
	local ok, info = pcall(C_TradeSkillUI.GetRecipeItemQualityInfo, recipeID, quality)
	return ok and info and qualityIcon(info) or nil
end

-- Quality icon of a material or quality-ranked crafted item, or nil if it has none.
function Blizzard.ReagentQualityMarkup(itemID)
	local info = C_TradeSkillUI.GetItemReagentQualityInfo and C_TradeSkillUI.GetItemReagentQualityInfo(itemID)
	if not info and C_TradeSkillUI.GetItemCraftedQualityInfo then
		info = C_TradeSkillUI.GetItemCraftedQualityInfo(itemID)
	end
	return info and qualityIcon(info)
end

---------------------------------------------------------------------------
-- The crafting page, for the Best crafts list
---------------------------------------------------------------------------

-- The recipe list on the crafting page.
function Blizzard.RecipeList()
	return ProfessionsFrame.CraftingPage.RecipeList
end

function Blizzard.FilterDropdown()
	local list = Blizzard.RecipeList()
	return list and list.FilterDropdown
end

-- Rebuilds Blizzard's CraftingPage recipe list cleanly when visible.
-- Never falls back to ProfessionsFrame:Refresh(), which calls UpdateTabs ->
-- SetTab -> UpdateUIPanelPositions and taints FramePositionDelegate.updatingPanels.
function Blizzard.RefreshRecipeList()
	local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
	if not (page and page:IsVisible()) then return end
	if page.Init and page.professionInfo then
		page:Init(page.professionInfo)
	elseif page.Refresh and page.professionInfo then
		page:Refresh(page.professionInfo)
	end
end

-- Hooks Blizzard's CraftingPage recipe list data provider, red X reset button,
-- and reset button visibility check so addon filters integrate seamlessly.
function Blizzard.WatchRecipeFilter(onDataProvider, onReset, isActive)
	local list = Blizzard.RecipeList()
	if not list then return nil end
	if list.ScrollBox and hooksecurefunc then
		hooksecurefunc(list.ScrollBox, "SetDataProvider", function(_, dataProvider, retainScrollPosition)
			onDataProvider(dataProvider, list, retainScrollPosition)
		end)
	end
	local dropdown = list.FilterDropdown
	if dropdown then
		if dropdown.ResetButton and dropdown.ResetButton.HookScript then
			dropdown.ResetButton:HookScript("OnClick", onReset)
		end
		if dropdown.ValidateResetState and hooksecurefunc then
			hooksecurefunc(dropdown, "ValidateResetState", function(self)
				if self.ResetButton and isActive() then self.ResetButton:Show() end
			end)
		end
	end
	return dropdown
end

local TITLE_BAND = 24            -- top strip of ProfessionsFrame that counts as the title bar
local TITLE_GAP = 6              -- horizontal gap between Craftonomics title buttons and neighbors
local TITLE_CLUSTER_GAP = 24     -- max gap between adjacent corner buttons before ignoring center tabs
local TITLE_MAX_LEFT = 180
local TITLE_MAX_RIGHT = 220
local TITLE_HELP_FALLBACK = 102  -- left inset on Retail when TutorialButton is shown before layout
local TITLE_MAXMIN_FALLBACK = 56 -- right inset on Retail when MaximizeMinimize is shown before layout

local titleButtons = {}          -- Craftonomics title-bar button -> { side, defaultOffset, y }
local titleHooksInstalled = false
local titleLayoutQueued = false

-- Keeps a button on the profession window's title bar above CloseButton,
-- TitleContainer (movable-window addons like OneForAll enable mouse input on
-- TitleContainer and may raise CloseButton after Craftonomics loads), and NineSlice.
function Blizzard.RaiseTitleButton(button)
	if not (button and button.SetFrameLevel and ProfessionsFrame) then return end
	local level = (ProfessionsFrame.GetFrameLevel and ProfessionsFrame:GetFrameLevel() or 0) + 10
	for _, key in ipairs({ "CloseButton", "TitleContainer", "NineSlice" }) do
		local part = ProfessionsFrame[key]
		if part and part.GetFrameLevel then
			level = math.max(level, part:GetFrameLevel() + 5)
		end
	end
	button:SetFrameLevel(level)
end

local function safeNum(v)
	return type(v) == "number" and not (issecretvalue and issecretvalue(v)) and v or nil
end

local function isTitleObstacleVisible(child, frame)
	if not child or type(child) ~= "table" then return false end
	if child.IsForbidden and child:IsForbidden() then return false end
	if child.GetAlpha then
		local alpha = safeNum(child:GetAlpha())
		if alpha and alpha <= 0 then return false end
	end
	if frame.IsVisible and frame:IsVisible() and child.IsVisible then
		return child:IsVisible() and true or false
	end
	if not (child.IsShown and child:IsShown()) then return false end
	local parent = child.GetParent and child:GetParent()
	local hops = 0
	while parent and parent ~= frame and hops < 8 do
		hops = hops + 1
		if parent.IsShown and not parent:IsShown() then return false end
		parent = parent.GetParent and parent:GetParent()
	end
	return true
end

local function titleObstacleRect(child, frame, fScale, fWidth, fTop)
	if not (child.GetLeft and child.GetRight and child.GetTop and child.GetBottom) then return nil end
	local l = safeNum(child:GetLeft())
	local r = safeNum(child:GetRight())
	local t = safeNum(child:GetTop())
	local b = safeNum(child:GetBottom())
	if not (l and r and t and b) then return nil end
	local cScale = child.GetEffectiveScale and safeNum(child:GetEffectiveScale()) or fScale
	if cScale <= 0 then cScale = fScale end
	local ratio = cScale / fScale
	l, r, t, b = l * ratio, r * ratio, t * ratio, b * ratio
	local rawW, rawH = r - l, t - b
	if rawW <= 0 or rawH <= 0 or rawW > fWidth * 0.4 or rawH > 72 then return nil end
	-- Must overlap the title bar vertically (excludes tabs below and content below the bar).
	if b >= fTop or t <= fTop - TITLE_BAND then return nil end
	-- MainHelpPlateButton (64x64) has generous HitRectInsets around its visible ring;
	-- trim half of positive insets (capped at 25% of width) so visual gaps stay crisp.
	if child.GetHitRectInsets then
		local insL, insR = child:GetHitRectInsets()
		local maxInset = rawW * 0.25
		insL, insR = safeNum(insL), safeNum(insR)
		if insL and insL > 0 then l = l + math.min(insL * 0.5 * ratio, maxInset) end
		if insR and insR > 0 then r = r - math.min(insR * 0.5 * ratio, maxInset) end
	end
	if r <= l then return nil end
	return l, r
end

local function knownLeftButtons(frame)
	local out = {}
	local function add(btn)
		if btn then out[#out + 1] = btn end
	end
	add(frame.TutorialButton)
	add(frame.HelpButton)
	add(frame.CraftingPage and frame.CraftingPage.TutorialButton)
	add(frame.SpecPage and frame.SpecPage.TutorialButton)
	add(frame.OrdersPage and frame.OrdersPage.TutorialButton)
	return out
end

local function activeMaxMinButton(frame)
	local mm = frame.MaximizeMinimize
	if not (mm and isTitleObstacleVisible(mm, frame)) then return nil end
	if mm.MinimizeButton and isTitleObstacleVisible(mm.MinimizeButton, frame) and mm.MinimizeButton.GetLeft then
		return mm.MinimizeButton, mm
	end
	if mm.MaximizeButton and isTitleObstacleVisible(mm.MaximizeButton, frame) and mm.MaximizeButton.GetLeft then
		return mm.MaximizeButton, mm
	end
	return mm, mm
end

local function positionTitleButton(button, spec)
	local frame = ProfessionsFrame
	if not (button and spec and frame and button.ClearAllPoints and button.SetPoint) then return end
	local side = spec.side
	local defaultOffset = spec.defaultOffset or 0
	local y = spec.y or -1

	local fLeft = frame.GetLeft and safeNum(frame:GetLeft())
	local fRight = frame.GetRight and safeNum(frame:GetRight())
	local fTop = frame.GetTop and safeNum(frame:GetTop())
	local fScale = frame.GetEffectiveScale and safeNum(frame:GetEffectiveScale()) or 1
	if fScale <= 0 then fScale = 1 end

	if not (fLeft and fRight and fTop and fRight > fLeft) then
		local offset = defaultOffset
		if side == "LEFT" then
			for _, help in ipairs(knownLeftButtons(frame)) do
				if isTitleObstacleVisible(help, frame) then
					offset = math.max(offset, TITLE_HELP_FALLBACK)
					break
				end
			end
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", frame, "TOPLEFT", offset, y)
		else
			if activeMaxMinButton(frame) then
				offset = math.max(offset, TITLE_MAXMIN_FALLBACK)
			end
			button:ClearAllPoints()
			button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -offset, y)
		end
		Blizzard.RaiseTitleButton(button)
		return
	end

	local fWidth = fRight - fLeft
	local mid = fLeft + fWidth * 0.5
	local skip = {
		[frame.NineSlice or false] = true,
		[frame.TitleContainer or false] = true,
		[frame.PortraitContainer or false] = true,
		[frame.Bg or false] = true,
		[frame.TopTileStreaks or false] = true,
		[frame.TabSystem or false] = true,
		[frame.CraftingPage or false] = true,
		[frame.SpecPage or false] = true,
		[frame.OrdersPage or false] = true,
		[frame.BookPage or false] = true,
	}
	local seen = {}
	local rects = {}

	local function consider(child)
		if not child or seen[child] or skip[child] or titleButtons[child] then return end
		seen[child] = true
		if not isTitleObstacleVisible(child, frame) then return end
		local l, r = titleObstacleRect(child, frame, fScale, fWidth, fTop)
		if not l then return end
		local center = (l + r) * 0.5
		if side == "LEFT" and center < mid then
			rects[#rects + 1] = { left = l, right = r }
		elseif side == "RIGHT" and center >= mid then
			rects[#rects + 1] = { left = l, right = r }
		end
	end

	if side == "LEFT" then
		for _, help in ipairs(knownLeftButtons(frame)) do
			consider(help)
		end
	else
		consider(frame.CloseButton)
		local mmBtn, mmWrap = activeMaxMinButton(frame)
		if mmBtn then
			if mmWrap and mmWrap ~= mmBtn then seen[mmWrap] = true end
			consider(mmBtn)
		end
	end

	if frame.GetChildren then
		local children = { frame:GetChildren() }
		for i = 1, #children do
			consider(children[i])
		end
	end

	if side == "LEFT" then
		table.sort(rects, function(a, b) return a.left < b.left end)
		local edge = fLeft + defaultOffset
		for i = 1, #rects do
			if rects[i].left <= edge + TITLE_CLUSTER_GAP then
				edge = math.max(edge, rects[i].right + TITLE_GAP)
			end
		end
		local offset = math.min(math.ceil(edge - fLeft), TITLE_MAX_LEFT)
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", frame, "TOPLEFT", offset, y)
	else
		table.sort(rects, function(a, b) return a.right > b.right end)
		local edge = fRight
		local hasObstacle = false
		for i = 1, #rects do
			if rects[i].right >= edge - TITLE_CLUSTER_GAP then
				edge = math.min(edge, rects[i].left)
				hasObstacle = true
			end
		end
		local offset = hasObstacle and math.ceil((fRight - edge) + TITLE_GAP) or defaultOffset
		offset = math.max(defaultOffset, math.min(offset, TITLE_MAX_RIGHT))
		button:ClearAllPoints()
		button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -offset, y)
	end
	Blizzard.RaiseTitleButton(button)
end

-- Repositions and raises every Craftonomics button on the profession window's title bar.
function Blizzard.LayoutTitleButtons()
	titleLayoutQueued = false
	for button, spec in pairs(titleButtons) do
		positionTitleButton(button, spec)
	end
end

local function scheduleTitleLayout()
	Blizzard.LayoutTitleButtons()
	if not titleLayoutQueued and C_Timer and C_Timer.After then
		titleLayoutQueued = true
		C_Timer.After(0, Blizzard.LayoutTitleButtons)
	end
end

local function installTitleHooks()
	if titleHooksInstalled or not ProfessionsFrame then return end
	titleHooksInstalled = true
	if ProfessionsFrame.HookScript then
		ProfessionsFrame:HookScript("OnShow", scheduleTitleLayout)
		ProfessionsFrame:HookScript("OnSizeChanged", scheduleTitleLayout)
	end
	for _, key in ipairs({ "CraftingPage", "SpecPage", "OrdersPage", "BookPage" }) do
		local page = ProfessionsFrame[key]
		if page and page.HookScript then
			page:HookScript("OnShow", scheduleTitleLayout)
			page:HookScript("OnHide", scheduleTitleLayout)
		end
	end
	for _, help in ipairs(knownLeftButtons(ProfessionsFrame)) do
		if help.HookScript then
			help:HookScript("OnShow", scheduleTitleLayout)
			help:HookScript("OnHide", scheduleTitleLayout)
		end
	end
end

-- Registers and anchors a Craftonomics button on ProfessionsFrame's title bar,
-- clearing Blizzard's help/minimize/close buttons and other addons' corner buttons.
function Blizzard.PlaceTitleButton(button, side, defaultOffset, y)
	if not (button and ProfessionsFrame) then return end
	titleButtons[button] = { side = side, defaultOffset = defaultOffset or 0, y = y or -1 }
	installTitleHooks()
	positionTitleButton(button, titleButtons[button])
end

-- Whether the crafting page shows its recipe list (it's hidden in the small view,
-- and false when the profession window isn't loaded yet).
function Blizzard.ShowsRecipeList()
	if not Blizzard.IsLoaded() then return false end
	local page = ProfessionsFrame.CraftingPage
	return page:IsVisible() and page.RecipeList:IsShown()
end

-- The base profession (Tailoring) the profession window shows, or nil.
function Blizzard.ShownBaseProfession()
	local base = C_TradeSkillUI.GetBaseProfessionInfo()
	return base and base.professionID and base.professionID > 0 and base.professionID or nil
end

-- Switches the profession window to its recipes, as clicking its Recipes tab does.
-- Skips when there is no tab bar or already on the Recipes tab to avoid
-- unnecessary UpdateUIPanelPositions calls from addon code.
function Blizzard.ShowRecipesTab()
	if not Blizzard.HasTabBar() then return end
	if ProfessionsFrame.GetTab and ProfessionsFrame:GetTab() == ProfessionsFrame.recipesTabID then return end
	if ProfessionsFrame.SetTab and ProfessionsFrame.recipesTabID then
		if ns.TaintTrace then ns.TaintTrace("blizzard:ShowRecipesTab") end
		ProfessionsFrame:SetTab(ProfessionsFrame.recipesTabID)
	end
end

-- Whether `region` is `target` or anchored/parented (directly or transitively)
-- to `target`, so anchoring `target` to `region` wouldn't create a cycle.
local function dependsOn(region, target, seen)
	if not (region and target) then return false end
	if region == target then return true end
	seen = seen or {}
	if seen[region] then return false end
	seen[region] = true
	local parent = region.GetParent and region:GetParent()
	if parent and parent ~= UIParent and parent ~= ProfessionsFrame and dependsOn(parent, target, seen) then
		return true
	end
	if region.GetNumPoints and region.GetPoint then
		for index = 1, region:GetNumPoints() do
			local _, relativeTo = region:GetPoint(index)
			if relativeTo and dependsOn(relativeTo, target, seen) then return true end
		end
	end
	return false
end

-- Calls onClick() after a click on a tab, and onRedraw() when the tabs were drawn
-- again. The tab system's callback holds the original SetTab, so that can't be hooked.
function Blizzard.WatchTabs(onClick, onRedraw)
	hooksecurefunc(ProfessionsFrame.TabSystem, "SetTab", onClick)
	hooksecurefunc(ProfessionsFrame.TabSystem, "SetTabVisuallySelected", onRedraw)
end

-- Forever's side tabs on the profession window's right edge: the overview tab,
-- then one per profession.
local function sideTabs()
	local tabs = { ProfessionsFrame.ProfessionsOverviewTab }
	for _, tab in ipairs(ProfessionsFrame.rightProfessionTabs or {}) do tabs[#tabs + 1] = tab end
	return tabs
end

-- The lowest side tab showing, for a new tab (`own`) to go under, or nil. Other
-- addons add tabs there (All The Things), and may move Blizzard's into a frame of
-- their own, so this goes by what sits in the overview tab's column, among the
-- frames next to it.
function Blizzard.LastSideTab(own)
	local first = ProfessionsFrame.ProfessionsOverviewTab
	local column = first and first:GetLeft()
	if not column then return first end
	local last, lowest = first, first:GetBottom()
	for _, child in ipairs({ first:GetParent():GetChildren() }) do
		local left, bottom = child:GetLeft(), child:GetBottom()
		if child ~= own and child:IsShown() and left and bottom and math.abs(left - column) < 1 and bottom < lowest
			and not dependsOn(child, own) then
			last, lowest = child, bottom
		end
	end
	return last
end

-- How far the side tabs reach past the profession window's right edge (0 without them).
function Blizzard.SideTabsWidth()
	local tab = ProfessionsFrame and ProfessionsFrame.ProfessionsOverviewTab
	return tab and tab:GetWidth() or 0
end

-- Calls onClick() after a click on one of the side tabs, and onRedraw() when the
-- game sets them up again (another profession, one learned or dropped).
function Blizzard.WatchSideTabs(onClick, onRedraw)
	for _, tab in ipairs(sideTabs()) do
		tab:HookScript("OnMouseUp", function(_, button)
			if button == "LeftButton" then onClick() end
		end)
	end
	if ProfessionsFrame.RefreshRightTabs then hooksecurefunc(ProfessionsFrame, "RefreshRightTabs", onRedraw) end
end

-- How long the profession window stays hidden before it counts as closed: a
-- profession switch can hide it for a moment.
---------------------------------------------------------------------------
-- The amount box next to Create
---------------------------------------------------------------------------

-- How many crafts the box should hold, and the recipe that's for.
local craftAmount, craftAmountRecipe = 1, nil
local fillingAmount = false

-- Puts the amount in the box, when it's there to fill: the recipe can be made
-- more than once and you can make it now. The box keeps it to what you can make.
-- While several crafts are under way it counts down what's left, so it's left alone.
local function fillCraftAmount()
	local page = ProfessionsFrame.CraftingPage
	local box = page.CreateMultipleInputBox
	if not (box and box.SetValue and box:IsShown() and box:IsEnabled()) then return end
	local recipeInfo = page.SchematicForm:GetRecipeInfo()
	if not (recipeInfo and recipeInfo.recipeID == craftAmountRecipe) then return end
	if C_TradeSkillUI.GetRemainingRecasts() > 0 then return end
	fillingAmount = true
	box:SetValue(craftAmount)
	fillingAmount = false
end

-- Sets how many crafts of `recipeID` the amount box next to Create holds.
function Blizzard.SetCraftAmount(amount, recipeID)
	craftAmount, craftAmountRecipe = amount, recipeID
	fillCraftAmount()
end

-- Keeps the amount box at what Blizzard.SetCraftAmount set (when the game resets
-- it to 1), and notifies `onChange(amount)` when the player changes the box or
-- clicks Create All so the Craftonomics panel follows it.
function Blizzard.WatchCraftAmount(onChange)
	local page = ProfessionsFrame.CraftingPage
	local function notifyAmount(amount)
		if type(amount) ~= "number" or amount < 1 or amount >= math.huge then return end
		amount = math.floor(amount)
		local info = page.SchematicForm and page.SchematicForm.GetRecipeInfo and page.SchematicForm:GetRecipeInfo()
		if info and info.recipeID then craftAmountRecipe = info.recipeID end
		craftAmount = amount
		if onChange then onChange(amount) end
	end
	if page.SetupMultipleInputBox then
		hooksecurefunc(page, "SetupMultipleInputBox", function(_, count)
			-- Not during a craft: the last of several shows 1, as the game has it.
			if craftAmount > 1 and count == 1 and not (UnitCastingInfo and UnitCastingInfo("player")) then
				fillCraftAmount()
			end
		end)
	end
	local box = page.CreateMultipleInputBox
	if box then
		local function readBox()
			if fillingAmount then return end
			local v = (box.GetValue and box:GetValue())
				or (box.InputBox and box.InputBox.GetText and tonumber(box.InputBox:GetText()))
				or (box.GetText and tonumber(box:GetText()))
			if v and v >= 1 then notifyAmount(v) end
		end
		if box.DecrementButton and box.DecrementButton.HookScript then
			box.DecrementButton:HookScript("OnClick", readBox)
		end
		if box.IncrementButton and box.IncrementButton.HookScript then
			box.IncrementButton:HookScript("OnClick", readBox)
		end
		if box.HookScript then
			box:HookScript("OnMouseWheel", readBox)
		end
		local editBox = box.InputBox or box
		if editBox.HookScript then
			editBox:HookScript("OnTextChanged", function(_, userInput)
				if userInput then readBox() end
			end)
		end
	end
	if page.GetCraftableCount then
		local function onCreateAll()
			local ok, count = pcall(page.GetCraftableCount, page)
			if ok and type(count) == "number" and count >= 1 and count < math.huge then
				notifyAmount(count)
			end
		end
		-- CreateAllButton holds the original page.CreateAll closure from OnLoad, so
		-- hook both the button click and the method.
		if page.CreateAllButton and page.CreateAllButton.HookScript then
			page.CreateAllButton:HookScript("OnClick", onCreateAll)
		end
		if page.CreateAll then hooksecurefunc(page, "CreateAll", onCreateAll) end
	end
end

-- Whether the crafting page has the game's Create button: your own recipe, one
-- you've learned.
function Blizzard.ShowsCreate()
	local page = ProfessionsFrame.CraftingPage
	return page:IsVisible() and page.CreateButton ~= nil and page.CreateButton:IsShown()
end

-- Whether that button can be clicked right now, and when it can't, the game's own
-- reason (in red), if it gives one.
function Blizzard.CanCreate()
	if ns.Unlearned and ns.Unlearned.IsSelected and ns.Unlearned.IsSelected() then
		return false, "You haven't learned this recipe yet."
	end
	local button = ProfessionsFrame.CraftingPage.CreateButton
	if not Blizzard.ShowsCreate() then return false end
	return button:IsEnabled(), button.tooltipText
end

-- How many crafts a click on it starts: what its amount box is on.
function Blizzard.CreateCount()
	local box = ProfessionsFrame.CraftingPage.CreateMultipleInputBox
	local value = box and box:IsShown() and box.GetValue and box:GetValue()
	return value and value > 0 and value or 1
end

-- Starts the crafts, as a click on the game's Create button does: the recipe on
-- the crafting page, with the materials picked there, as many as its amount box says.
function Blizzard.Create()
	if Blizzard.CanCreate() then ProfessionsFrame.CraftingPage:Create() end
end

-- How many crafts the game's Create All button would start: as many as your
-- materials make. Nil when it can't be clicked right now (a recipe made one at a
-- time, or nothing you can make), with the game's own reason, if it gives one.
function Blizzard.CreateAllCount()
	if ns.Unlearned and ns.Unlearned.IsSelected and ns.Unlearned.IsSelected() then return end
	local page = ProfessionsFrame.CraftingPage
	local button = page.CreateAllButton
	if not (Blizzard.ShowsCreate() and button and page.CreateAll and page.GetCraftableCount) then return end
	if not (button:IsShown() and button:IsEnabled()) then return nil, button.tooltipText end
	local ok, count = pcall(page.GetCraftableCount, page)
	if ok and type(count) == "number" and count >= 1 and count < math.huge then return count end
end

-- Starts that many crafts, as a click on the game's Create All button does.
function Blizzard.CreateAll()
	if Blizzard.CreateAllCount() then ProfessionsFrame.CraftingPage:CreateAll() end
end

-- Calls onChange() when the Create button, or its amount box, may have changed.
function Blizzard.WatchCreate(onChange)
	local page = ProfessionsFrame.CraftingPage
	if page.ValidateControls then hooksecurefunc(page, "ValidateControls", onChange) end
end

local CLOSED_DELAY = 0.5

-- Calls onClosed() when you close the profession window (not for a moment).
function Blizzard.WatchWindowClosed(onClosed)
	ProfessionsFrame:HookScript("OnHide", function()
		C_Timer.After(CLOSED_DELAY, function()
			if not ProfessionsFrame:IsShown() then onClosed() end
		end)
	end)
end

local function hasShownCheck(page)
	local form = page and page.SchematicForm
	return form ~= nil and form.GetRecipeInfo ~= nil
end

local function isShownRecipe(page, recipeID)
	local form = page and page.SchematicForm
	local current = form and form.GetRecipeInfo and form:GetRecipeInfo()
	return current ~= nil and current.recipeID == recipeID
end

-- When opening a recipe that is hidden by filters or a collapsed category, clear any
-- stale row highlight in the list so the previous recipe isn't left selected.
local function clearListSelection(list)
	if not list then return end
	if list.ClearSelectedRecipe then pcall(list.ClearSelectedRecipe, list) end
	if list.selectionBehavior and list.selectionBehavior.ClearSelections then
		pcall(list.selectionBehavior.ClearSelections, list.selectionBehavior)
	end
end

local function selectDirect(page, list, info, keepSelection)
	if not (page and info) then return false end
	if not keepSelection then clearListSelection(list) end
	if page.SelectRecipe then
		pcall(page.SelectRecipe, page, info, true)
		if isShownRecipe(page, info.recipeID) then return true end
	end
	if EventRegistry and EventRegistry.TriggerEvent then
		pcall(EventRegistry.TriggerEvent, EventRegistry, "ProfessionsRecipeListMixin.Event.OnRecipeSelected", info, list)
		if isShownRecipe(page, info.recipeID) then return true end
	end
	if page.SchematicForm and page.SchematicForm.Init then
		pcall(page.SchematicForm.Init, page.SchematicForm, info)
		if isShownRecipe(page, info.recipeID) then
			if page.ValidateControls then pcall(page.ValidateControls, page) end
			return true
		end
	end
	return false
end

local function sameExpansion(recipeID)
	local part = C_TradeSkillUI.GetProfessionInfoByRecipeID and C_TradeSkillUI.GetProfessionInfoByRecipeID(recipeID)
	local child = C_TradeSkillUI.GetChildProfessionInfo and C_TradeSkillUI.GetChildProfessionInfo()
	return part ~= nil and child ~= nil and part.professionID ~= nil and part.professionID > 0
		and part.professionID == child.professionID
end

-- Shows a recipe on the crafting page, as a recipe link does. Returns false if the
-- profession window isn't ready with that recipe yet (so OpenRecipe can retry).
function Blizzard.ShowRecipe(recipeID)
	local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
	local list = page and page.RecipeList
	local info = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(recipeID)
	-- WoW Forever's window takes a recipe of the profession it shows for one of
	-- another profession (its recipes belong to a part of it with an ID of its own)
	-- and waits for a switch that never comes. Pick it in the recipe list when
	-- visible, verify SchematicForm actually switched (RecipeList:SelectRecipe is a
	-- no-op when going Back to a still-selected row), and otherwise select it directly.
	if not Blizzard.HasTabBar() then
		if not info then return false end
		local listed = false
		if list and list:IsShown() and list.SelectRecipe then
			local ok, picked = pcall(list.SelectRecipe, list, info, true)
			listed = ok and picked and true or false
			if ok and (hasShownCheck(page) and isShownRecipe(page, info.recipeID)
				or (not hasShownCheck(page) and picked)) then
				return true
			end
		end
		if selectDirect(page, list, info, listed) then return true end
		C_TradeSkillUI.OpenRecipe(recipeID)
		return true
	end
	local activeExpansion = sameExpansion(recipeID)
	C_TradeSkillUI.OpenRecipe(recipeID)
	if activeExpansion and info and not isShownRecipe(page, info.recipeID) then
		selectDirect(page, list, info)
	end
	return true
end

-- How often, and how many times, a profession that was just opened is looked at
-- before its recipe is shown: its window takes a moment to be ready.
local RECIPE_RETRY, RECIPE_TRIES = 0.2, 10

-- Shows one of your recipes, opening its profession first when the window is
-- closed or shows another one (smelting, for an Engineering material).
-- `professionID` is the recipe's base or expansion profession, when known.
-- False when that profession couldn't be opened.
function Blizzard.OpenRecipe(recipeID, professionID)
	-- The game can know a profession by a second number, for a part of it (WoW
	-- Forever's Engineering is 202, its recipes' part 2941, or Retail expansions),
	-- and opens the window by its parent base profession.
	local part = C_TradeSkillUI.GetProfessionInfoByRecipeID and C_TradeSkillUI.GetProfessionInfoByRecipeID(recipeID)
	local parent = part and part.parentProfessionID
	if parent and parent > 0 then
		professionID = parent
	elseif not professionID and part and part.professionID and part.professionID > 0 then
		professionID = part.professionID
	end
	local windowShown = Blizzard.IsLoaded() and ProfessionsFrame:IsShown() and Blizzard.IsOwnProfession()
	if windowShown and (not professionID or Blizzard.ShownBaseProfession() == professionID) then
		if not Blizzard.ShowsRecipeList() then Blizzard.ShowRecipesTab() end
		return Blizzard.ShowRecipe(recipeID)
	end
	if professionID then
		if ns.TaintTrace then ns.TaintTrace("blizzard:OpenTradeSkill:" .. tostring(professionID)) end
		if not C_TradeSkillUI.OpenTradeSkill(professionID) then return false end
		local tries = 0
		local function try()
			tries = tries + 1
			local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
			local ready = Blizzard.IsLoaded() and ProfessionsFrame:IsShown()
				and Blizzard.ShownBaseProfession() == professionID
			if ready and not Blizzard.ShowsRecipeList() then Blizzard.ShowRecipesTab() end
			local pageReady = ready and (Blizzard.ShowsRecipeList()
				or (page and page:IsVisible() and (not Blizzard.HasTabBar()
					or (ProfessionsUtil and ProfessionsUtil.IsCraftingMinimized and ProfessionsUtil.IsCraftingMinimized()))))
			if pageReady and Blizzard.ShowRecipe(recipeID) then
				return
			elseif tries < RECIPE_TRIES then
				C_Timer.After(RECIPE_RETRY, try)
			end
		end
		C_Timer.After(0, try)
		return true
	end
	C_TradeSkillUI.OpenRecipe(recipeID)
	return true
end

-- Calls onSelect() when the crafting page shows another recipe, and onLayout()
-- when it switches between the full and the small view, shows or hides.
function Blizzard.WatchCraftingPage(onSelect, onLayout)
	local page = ProfessionsFrame.CraftingPage
	hooksecurefunc(page, "SelectRecipe", onSelect)
	hooksecurefunc(page, "SetMaximized", onLayout)
	hooksecurefunc(page, "SetMinimized", onLayout)
	page:HookScript("OnShow", onLayout)
	page:HookScript("OnHide", onLayout)
end

---------------------------------------------------------------------------
-- The order list (Public / Guild / Patron / Personal tabs)
---------------------------------------------------------------------------

-- Calls onChange() when the order list, or which tab it shows, may have changed.
function Blizzard.WatchOrderList(onChange)
	local page = ProfessionsFrame.OrdersPage
	hooksecurefunc(page, "SetCraftingOrderType", onChange)
	hooksecurefunc(page, "ShowGeneric", onChange)
	page.BrowseFrame:HookScript("OnShow", onChange)
	page.BrowseFrame:HookScript("OnHide", onChange)
end

-- Blizzard's order list can get stuck spinning: at a crafting table the window
-- may open on another expansion's profession first (Khaz Algar) and switch, or
-- cache a stale request from a closed session so the answer is dropped while its
-- loading spinner stays. Recover promptly on profession-switch / re-init events
-- (instead of waiting a full 5 seconds) and clear stale cached requests on close.
local STUCK_SETTLE = 0.15
local STUCK_SECONDS, STUCK_RETRIES = 1.5, 3
local watchingStuck = false

function Blizzard.WatchStuckOrderList()
	local page = ProfessionsFrame.OrdersPage
	local spinner = page and page.BrowseFrame and page.BrowseFrame.OrderList.LoadingSpinner
	if watchingStuck or not (spinner and page.ClearCachedRequests and page.StartDefaultSearch) then return end
	watchingStuck = true

	local waiting, retries, startedProf, initCount, crafterRetried = nil, 0, nil, 0, false
	local function currentProf()
		local info = C_TradeSkillUI and C_TradeSkillUI.GetChildProfessionInfo and C_TradeSkillUI.GetChildProfessionInfo()
		return info and info.professionID or nil
	end

	local schedule
	local function retry()
		if not spinner:IsVisible() or retries >= STUCK_RETRIES then return end
		retries = retries + 1
		startedProf = currentProf()
		page:ClearCachedRequests()
		page:StartDefaultSearch()
		-- Still turning (it doesn't show again), so wait again.
		if spinner:IsShown() then schedule(STUCK_SECONDS) end
	end
	schedule = function(delay)
		local token = {}
		waiting = token
		C_Timer.After(delay, function()
			if waiting ~= token then return end
			retry()
		end)
	end

	local function onSpinnerShow()
		retries, initCount, crafterRetried = 0, 0, false
		startedProf = currentProf()
		schedule(STUCK_SECONDS)
	end
	local function onSpinnerHide()
		waiting, retries, startedProf, initCount, crafterRetried = nil, 0, nil, 0, false
	end
	local function triggerFastRetry()
		if not spinner:IsVisible() or retries >= STUCK_RETRIES then return end
		schedule(STUCK_SETTLE)
	end

	spinner:HookScript("OnShow", onSpinnerShow)
	spinner:HookScript("OnHide", onSpinnerHide)
	page:HookScript("OnHide", function() page:ClearCachedRequests() end)
	if page.Init then
		hooksecurefunc(page, "Init", function()
			if not spinner:IsVisible() then return end
			initCount = initCount + 1
			local prof = currentProf()
			if initCount >= 2 or (prof ~= nil and prof ~= startedProf) then
				startedProf = prof
				triggerFastRetry()
			end
		end)
	end

	local eventFrame = CreateFrame("Frame")
	eventFrame:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED")
	eventFrame:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
	eventFrame:RegisterEvent("CRAFTINGORDERS_SHOW_CRAFTER")
	eventFrame:SetScript("OnEvent", function(_, event)
		if not spinner:IsVisible() then return end
		if event == "CRAFTINGORDERS_SHOW_CRAFTER" then
			if not crafterRetried then
				crafterRetried = true
				triggerFastRetry()
			end
			return
		end
		local prof = currentProf()
		if prof and prof ~= startedProf then
			startedProf = prof
			triggerFastRetry()
		end
	end)

	if spinner:IsVisible() then onSpinnerShow() end
end

-- The order list, for placing things next to it.
function Blizzard.OrderList()
	return ProfessionsFrame.OrdersPage.BrowseFrame.OrderList
end

-- The orders listed on the Patron tab, or nil when it isn't showing. Grouped
-- rows (one per recipe, before you pick one) aren't orders and are left out.
function Blizzard.PatronOrders()
	local page = ProfessionsFrame.OrdersPage
	if not (page.BrowseFrame:IsVisible() and page.orderType == Enum.CraftingOrderType.Npc) then return end
	local orders = {}
	local provider = page.BrowseFrame.OrderList.ScrollBox:GetDataProvider()
	if provider then
		for _, data in provider:Enumerate() do
			local order = data.option
			if order and order.orderID and order.spellID then orders[#orders + 1] = order end
		end
	end
	return orders
end

-- The flat order list's columns (one row per order), by position.
Blizzard.ORDER_COLUMNS = { name = 1, customer = 2, commission = 3, reagents = 4, expiration = 5 }

local function orderTable()
	return ProfessionsFrame.OrdersPage.tableBuilder
end

-- Whether the order list shows patron orders one per row, in the columns above
-- (not grouped by recipe).
function Blizzard.IsPatronTable()
	local page = ProfessionsFrame.OrdersPage
	if not (page.BrowseFrame:IsVisible() and page.orderType == Enum.CraftingOrderType.Npc) then return false end
	local builder = orderTable()
	local columns = builder and builder:GetColumns()
	return columns ~= nil and #columns == 5
end

-- Calls onRow(row) each time the order list fills in a row, and onTable() after
-- it lays out its columns again (another tab, or grouped rows).
function Blizzard.WatchOrderRows(onRow, onTable)
	local builder = orderTable()
	hooksecurefunc(builder, "AddRow", function(_, row) onRow(row) end)
	hooksecurefunc(builder, "Arrange", onTable)
end

-- The order list's rows, as a list the game sorts by itself (one per search), or nil.
function Blizzard.OrderListRows()
	return ProfessionsFrame.OrdersPage.BrowseFrame.OrderList.ScrollBox:GetDataProvider()
end

-- Puts the order list's rows in the order `before(a, b)` says (a and b are orders),
-- until the game fills it in again.
function Blizzard.SortOrderList(before)
	local rows = Blizzard.OrderListRows()
	if not (rows and rows.Sort) then return end
	rows:Sort(function(a, b)
		local aOrder, bOrder = a.option, b.option
		if not (aOrder and bOrder) then return false end
		return before(aOrder, bOrder)
	end)
end

-- Takes an order off the order list, until the game fills it in again (by then
-- the game has dropped it too).
function Blizzard.RemoveListedOrder(orderID)
	local rows = Blizzard.OrderListRows()
	if not (rows and rows.RemoveAllByPredicate) then return end
	rows:RemoveAllByPredicate(function(data)
		return data.option ~= nil and data.option.orderID == orderID
	end)
end

-- Calls onSort() after the player sorts the list by one of Blizzard's headers.
function Blizzard.WatchSortOrder(onSort)
	hooksecurefunc(ProfessionsFrame.OrdersPage, "SetSortOrder", onSort)
end

-- Shows the sort arrow on Blizzard's headers that sort the list now, or hides
-- them all.
function Blizzard.ShowSortArrows(shown)
	local builder = orderTable()
	if not builder then return end
	for header in builder:EnumerateHeaders() do
		if shown and header.UpdateArrow then
			header:UpdateArrow()
		elseif header.Arrow then
			header.Arrow:Hide()
		end
	end
end

-- Calls fn(row) for every row of the order list on screen.
function Blizzard.ForEachOrderRow(fn)
	ProfessionsFrame.OrdersPage.BrowseFrame.OrderList.ScrollBox:ForEachFrame(fn)
end

-- A row's order, or nil for a grouped row.
function Blizzard.RowOrder(row)
	local data = row.rowData
	local order = data and data.option
	if order and order.orderID and order.spellID then return order end
end

-- A row's cell in a column (see ORDER_COLUMNS), or nil.
function Blizzard.RowCell(row, column)
	return row.cells and row.cells[column]
end

-- How wide the cells of columns `first` to `last` are together, with the gaps
-- between them, as the list lays them out.
function Blizzard.ColumnSpan(first, last)
	local columns = orderTable():GetColumns()
	local width = 0
	for i = first, last do
		local column = columns[i]
		if not column then return end
		width = width + column:GetCellWidth()
		if i > first then
			local left = column:GetCellPadding()
			local _, previousRight = columns[i - 1]:GetCellPadding()
			width = width + column:GetPadding() + left + previousRight
		end
	end
	return width
end

-- Shows or hides a row's mouse-over highlight.
function Blizzard.SetRowHighlight(row, shown)
	if row.HighlightTexture then row.HighlightTexture:SetShown(shown) end
end

-- A column's header button (see ORDER_COLUMNS), or nil.
function Blizzard.ColumnHeader(column)
	local builder = orderTable()
	local entry = builder and builder:GetColumns()[column]
	return entry and entry:GetHeaderFrame()
end

-- Leaves `height` pixels free at the bottom of the order list, under its rows
-- (0 gives them back).
local listBottom
function Blizzard.SetOrderListFooter(height)
	local background = Blizzard.OrderList().Background
	if not background then return end
	if not listBottom then
		for i = 1, background:GetNumPoints() do
			local point, relativeTo, relativePoint, x, y = background:GetPoint(i)
			if point == "BOTTOMRIGHT" then listBottom = { relativeTo, relativePoint, x, y } end
		end
		if not listBottom then return end
	end
	local relativeTo, relativePoint, x, y = unpack(listBottom)
	background:SetPoint("BOTTOMRIGHT", relativeTo, relativePoint, x, y + height)
end

-- What crafting a listed order takes: { schematic, provided, name, icon }, or
-- nil when you don't know its recipe (then also its name and icon, for the list).
-- `provided` marks the slots the customer fills.
function Blizzard.OrderJob(order)
	local recipeInfo = C_TradeSkillUI.GetRecipeInfo(order.spellID)
	if not (recipeInfo and recipeInfo.learned) then
		return nil, recipeInfo and recipeInfo.name, recipeInfo and recipeInfo.icon
	end
	local schematic = C_TradeSkillUI.GetRecipeSchematic(order.spellID, order.isRecraft)
	if not schematic then return end
	local provided = {}
	for _, reagent in ipairs(order.reagents or {}) do provided[reagent.slotIndex] = true end
	return { schematic = schematic, provided = provided, name = recipeInfo.name, icon = recipeInfo.icon }
end
