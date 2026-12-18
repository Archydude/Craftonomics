-- Craftonomics: the compact, movable Craft Queue window (Retail and WoW Forever).
-- Shows queued recipes grouped by profession with live ready/missing status,
-- +/-/remove controls, and one-click shopping for the whole queue.
local _, ns = ...

local CraftQueueWindow = {}
ns.CraftQueueWindow = CraftQueueWindow

local Color, Money = ns.Color, ns.Format.Money
local format = string.format

local DEFAULT_WIDTH, DEFAULT_HEIGHT = 420, 400
local MIN_WIDTH, MIN_HEIGHT = 350, 220
local MAX_WIDTH, MAX_HEIGHT = 640, 760
local SIDE = 10
local SUMMARY_TOP = 28
local INSET_TOP = 50
local INSET_BOTTOM = 38
local INSET_PAD = 4
local SCROLLBAR_ROOM = 20
local ROW_HEIGHT = 28
local ICON_SIZE = 18
local STEP_BTN_SIZE = 20
local REMOVE_BTN_SIZE = 18
local SEARCH_BTN_SIZE = 16
local STATUS_WIDTH = 72
local REFRESH_DELAY = 0.15

local RESIZE_UP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up"
local RESIZE_HIGHLIGHT = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight"
local RESIZE_DOWN = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down"

local EMPTY_TEXT = "Your craft queue is empty.\n\nClick Queue on the panel, or right-click a recipe in Best crafts."

local frame, scrollBox, empty, summaryLeft, summaryRight, summaryRightBtn, shopButton, scanButton, clearButton, grip, render
local refreshQueued = false
local lastMissing, lastToAdd, lastMissingTotal, lastToAddTotal, lastTotalCrafts = {}, {}, 0, 0, 0
local lastSummary = nil
local drag = { active = false, profCount = 0, profOrder = {}, recipeOrder = {} }

local function ageText(ts)
	if not (ts and time) then return "just now" end
	local sec = math.max(time() - ts, 0)
	if sec < 60 then return "just now" end
	local mins = math.floor(sec / 60)
	if mins < 60 then return format("%d min ago", mins) end
	return format("%dh ago", math.floor(mins / 60))
end

local function itemLabel(itemID)
	local name = itemID and C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
	return name or ("Item " .. tostring(itemID))
end

local function clampSize(w, h)
	w = math.max(MIN_WIDTH, math.min(MAX_WIDTH, math.floor((tonumber(w) or DEFAULT_WIDTH) + 0.5)))
	h = math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, math.floor((tonumber(h) or DEFAULT_HEIGHT) + 0.5)))
	return w, h
end

local function saveLayout()
	if not (frame and ns.db) then return end
	local w, h = clampSize(frame:GetWidth(), frame:GetHeight())
	local point, _, relPoint, x, y = frame:GetPoint(1)
	ns.db.queueWindow = {
		w = w,
		h = h,
		point = type(point) == "string" and point or "CENTER",
		rel = type(relPoint) == "string" and relPoint or "CENTER",
		x = type(x) == "number" and x or 0,
		y = type(y) == "number" and y or 0,
	}
end

local function applyLayout()
	if not frame then return end
	local saved = ns.db and ns.db.queueWindow
	local w, h = clampSize(saved and saved.w, saved and saved.h)
	frame:SetSize(w, h)
	frame:ClearAllPoints()
	if saved and type(saved.point) == "string" and type(saved.x) == "number" and type(saved.y) == "number" then
		frame:SetPoint(saved.point, UIParent, saved.rel or saved.point, saved.x, saved.y)
	else
		frame:SetPoint("CENTER")
	end
end

local function openEntryRecipe(entry)
	if not entry then return end
	local opened = ns.Panel and ns.Panel.OpenRecipe
		and ns.Panel.OpenRecipe(entry.recipeID, entry.professionID, math.max(entry.qty or 0, 1))
		or ns.Blizzard.OpenRecipe(entry.recipeID, entry.professionID)
	if not opened then
		ns.Shopping.Say(format("Couldn't open %s right now.", entry.professionName or "that profession"))
	end
end

local function stepDelta(delta)
	return delta * (IsShiftKeyDown() and 10 or 1)
end

local function statusText(entry, eval)
	if not eval then return "" end
	if eval.status == "done" then
		return Color("good", "Done")
	elseif eval.status == "ready" then
		return Color("good", "Ready")
	elseif eval.status == "bank" then
		return Color("simulated", "In bank")
	elseif eval.status == "partial" then
		return Color("missing", format("%d/%d", eval.canMake, entry.qty))
	elseif eval.status == "bankPartial" then
		return Color("simulated", format("%d/%d bank", eval.canMakeWithBank, entry.qty))
	elseif eval.status == "unknown" then
		return Color("muted", "Open prof.")
	end
	return Color("muted", "Missing")
end

local function rowTooltip(row)
	if drag.active then return end
	local data = row.data
	if not data or data.header then return end
	local entry, eval = data.entry, data.eval
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetText(entry.name or "Craft")
	GameTooltip:AddLine(format("%s  ·  %d queued", entry.professionName or "Profession", entry.qty), 0.7, 0.7, 0.7)
	if eval then
		if eval.status == "done" then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("All queued crafts complete.", 0.2, 1, 0.2)
			GameTooltip:AddLine("Click + to queue more, or x to remove.", 0.7, 0.7, 0.7)
		else
			if eval.status ~= "unknown" then
				local craftsFromBank = ns.Model and ns.Model.CRAFTS_FROM_BANK
				GameTooltip:AddDoubleLine(craftsFromBank and "Can make" or "Can make from bags",
					tostring(eval.canMake), 1, 1, 1, 1, 1, 1)
				if not craftsFromBank and eval.canMakeWithBank > eval.canMake then
					GameTooltip:AddDoubleLine("With bank", tostring(eval.canMakeWithBank), 1, 1, 1, 0.4, 0.8, 1)
				end
			end
			if eval.missing and #eval.missing > 0 then
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine("Missing for queued crafts:", 1, 0.82, 0)
				for _, mat in ipairs(eval.missing) do
					ns.Shopping.AddMissingLine(GameTooltip, mat.itemID, mat.qty)
				end
			elseif eval.status ~= "unknown" then
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine("You have all materials for this craft.", 0.2, 1, 0.2)
			end
		end
		if eval.cost or eval.profit then
			GameTooltip:AddLine(" ")
			local live = eval.live
			if eval.cost then
				GameTooltip:AddDoubleLine(live and "Material cost (live qty)" or "Material cost",
					Money(eval.cost), 1, 1, 1, 1, 1, 1)
				if live and live.baseCost and math.abs(live.baseCost - eval.cost) >= 1 then
					GameTooltip:AddDoubleLine("  Baseline cost", Money(live.baseCost), 0.65, 0.65, 0.65, 0.65, 0.65, 0.65)
				end
			end
			if eval.profit then
				GameTooltip:AddDoubleLine(live and "Estimated profit (live)" or "Estimated profit",
					Color(ns.AmountColor(eval.profit), Money(eval.profit)), 1, 1, 1, 1, 1, 1)
				if live and live.baseProfit and math.abs(live.baseProfit - eval.profit) >= 1 then
					GameTooltip:AddDoubleLine("  Baseline profit",
						Color(ns.AmountColor(live.baseProfit), Money(live.baseProfit)), 0.65, 0.65, 0.65, 1, 1, 1)
				end
			end
			if live and live.details and #live.details > 0 then
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine("Live material impact:", 1, 0.82, 0)
				for _, d in ipairs(live.details) do
					local name = itemLabel(d.itemID)
					if d.short then
						local right = d.unit and format("%d/%d on AH · avg %s", d.available, d.queueNeed, Money(d.unit))
							or format("%d/%d on AH", d.available, d.queueNeed)
						GameTooltip:AddDoubleLine("  " .. name, Color("missing", right), 1, 1, 1, 1, 1, 1)
					elseif d.multiTier and d.unit and d.lowest then
						GameTooltip:AddDoubleLine(format("  %s (x%d)", name, d.queueNeed),
							format("%s avg (min %s)", Money(d.unit), Money(d.lowest)),
							1, 1, 1, 1, 0.82, 0.4)
					elseif d.unit and d.baseUnit then
						GameTooltip:AddDoubleLine(format("  %s (x%d)", name, d.queueNeed),
							format("%s live (was %s)", Money(d.unit), Money(d.baseUnit)),
							1, 1, 1, 0.85, 0.85, 0.85)
					end
				end
			end
		end
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(Color("simulated", "Click: open recipe  ·  Drag: reorder"))
	GameTooltip:AddLine(Color("simulated", "Right-click: more actions"))
	GameTooltip:Show()
end

local function canTrackApi()
	return C_TradeSkillUI ~= nil and C_TradeSkillUI.IsRecipeTracked ~= nil and C_TradeSkillUI.SetRecipeTracked ~= nil
end

local function isRecipeTracked(recipeID)
	if not (recipeID and canTrackApi()) then return false end
	local ok, tracked = pcall(C_TradeSkillUI.IsRecipeTracked, recipeID, false)
	return ok and tracked == true
end

local function toggleRecipeTracked(recipeID)
	if not (recipeID and canTrackApi()) then return end
	local want = not isRecipeTracked(recipeID)
	pcall(C_TradeSkillUI.SetRecipeTracked, recipeID, want, false)
	if PlaySound and SOUNDKIT and SOUNDKIT.UI_PROFESSION_TRACK_RECIPE_CHECKBOX then
		PlaySound(SOUNDKIT.UI_PROFESSION_TRACK_RECIPE_CHECKBOX)
	end
	if render then render() end
end

local function ahOpen()
	return ns.AuctionSearch ~= nil and ns.AuctionSearch.IsOpen ~= nil and ns.AuctionSearch.IsOpen() == true
end

local function openRowMenu(owner, data)
	local entry = data and data.entry
	if not entry then return end
	GameTooltip:Hide()
	MenuUtil.CreateContextMenu(owner, function(_, root)
		root:CreateTitle(format("%dx %s", entry.qty, entry.name or "Craft"))
		if ns.Shopping and ns.Shopping.SearchRecipe and ns.CraftQueue.SearchAHEntry then
			root:CreateButton("Search AH (item + materials)", function() ns.CraftQueue.SearchAHEntry(entry) end)
				:SetEnabled(ahOpen())
			root:CreateDivider()
		end
		root:CreateButton("Open recipe", function() openEntryRecipe(entry) end)
		root:CreateButton("Set amount...", function() ns.CraftQueue.PromptSetAmount(entry) end)
		if canTrackApi() then
			root:CreateCheckbox("Track recipe",
				function() return isRecipeTracked(entry.recipeID) end,
				function() toggleRecipeTracked(entry.recipeID) end)
		end
		if ns.Shopping.ListTarget() then
			local hasMissing = data.eval and data.eval.missing and #data.eval.missing > 0
			root:CreateButton("Shop for this craft", function() ns.CraftQueue.ShopForEntry(entry) end)
				:SetEnabled(hasMissing or false)
		end
		if ns.CraftQueue.CanMove and ns.CraftQueue.MoveStep then
			local canUp, canDown = ns.CraftQueue.CanMove(entry.recipeID)
			if canUp or canDown then
				local moveMenu = root:CreateButton("Move")
				moveMenu:CreateButton("Move to top", function() ns.CraftQueue.MoveStep(entry.recipeID, "top") end)
					:SetEnabled(canUp)
				moveMenu:CreateButton("Move up", function() ns.CraftQueue.MoveStep(entry.recipeID, -1) end)
					:SetEnabled(canUp)
				moveMenu:CreateButton("Move down", function() ns.CraftQueue.MoveStep(entry.recipeID, 1) end)
					:SetEnabled(canDown)
				moveMenu:CreateButton("Move to bottom", function() ns.CraftQueue.MoveStep(entry.recipeID, "bottom") end)
					:SetEnabled(canDown)
			end
		end
		root:CreateDivider()
		root:CreateButton("Remove", function() ns.CraftQueue.Remove(entry.recipeID) end)
	end)
end

local function entryIcon(entry)
	local raw = (entry and entry.icon and entry.icon ~= 0 and entry.icon ~= "") and entry.icon
		or (entry and entry.itemID and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(entry.itemID))
	return ns.RecipeIcon(raw)
end

local function setRowGripColor(row, hovered)
	if not row.gripBars then return end
	local r, g, b, a = hovered and 1 or 0.68, hovered and 0.85 or 0.68, hovered and 0.35 or 0.68, hovered and 0.9 or 0.42
	for i = 1, #row.gripBars do
		row.gripBars[i]:SetColorTexture(r, g, b, a)
	end
end

local function isRowDragged(data)
	if not (drag.active and data) then return false end
	if drag.kind == "recipe" then
		return not data.header and data.entry and data.entry.recipeID == drag.recipeID
	elseif drag.kind == "profession" then
		return (data.header and data.name == drag.prof)
			or (not data.header and data.entry and (data.entry.professionName or "Professions") == drag.prof)
	end
	return false
end

local function refreshDragAlphas()
	if not (scrollBox and scrollBox.ForEachFrame) then return end
	scrollBox:ForEachFrame(function(btn)
		btn:SetAlpha(isRowDragged(btn.data) and 0.35 or 1)
	end)
end

local function hideDragVisuals()
	if drag.ghost then drag.ghost:Hide() end
	if drag.line then drag.line:Hide() end
end

local function cancelDrag()
	if not drag.active then return end
	drag.active = false
	drag.kind = nil
	drag.recipeID = nil
	drag.prof = nil
	drag.targetRecipeID = nil
	drag.targetProf = nil
	drag.after = false
	drag.justFinishedAt = GetTime and GetTime() or 0
	hideDragVisuals()
	refreshDragAlphas()
end

local function finishDrag()
	if not drag.active then return end
	local kind, recipeID, prof = drag.kind, drag.recipeID, drag.prof
	local targetRecipeID, targetProf, after = drag.targetRecipeID, drag.targetProf, drag.after
	drag.active = false
	drag.kind = nil
	drag.recipeID = nil
	drag.prof = nil
	drag.targetRecipeID = nil
	drag.targetProf = nil
	drag.after = false
	drag.justFinishedAt = GetTime and GetTime() or 0
	hideDragVisuals()
	refreshDragAlphas()
	if kind == "recipe" and recipeID and targetRecipeID and ns.CraftQueue.Move then
		ns.CraftQueue.Move(recipeID, targetRecipeID, after)
	elseif kind == "profession" and prof and targetProf and ns.CraftQueue.MoveProfession then
		ns.CraftQueue.MoveProfession(prof, targetProf, after)
	end
end

local function isNoOpRecipeSlot(prof, srcRecipeID, tgtRecipeID, after)
	local ids = drag.recipeOrder[prof]
	if not ids then return false end
	local srcIdx, tgtIdx
	for i, id in ipairs(ids) do
		if id == srcRecipeID then srcIdx = i end
		if id == tgtRecipeID then tgtIdx = i end
	end
	if not (srcIdx and tgtIdx) then return true end
	local dest = after and (tgtIdx + 1) or tgtIdx
	return dest == srcIdx or dest == srcIdx + 1
end

local function isNoOpProfSlot(srcProf, tgtProf, after)
	local srcIdx, tgtIdx
	for i, p in ipairs(drag.profOrder) do
		if p == srcProf then srcIdx = i end
		if p == tgtProf then tgtIdx = i end
	end
	if not (srcIdx and tgtIdx) then return true end
	local dest = after and (tgtIdx + 1) or tgtIdx
	return dest == srcIdx or dest == srcIdx + 1
end

local function positionDropLine(yInScrollSpace)
	if not (drag.line and scrollBox) then return end
	local top, bottom = scrollBox:GetTop(), scrollBox:GetBottom()
	if not (top and bottom) then drag.line:Hide(); return end
	local clamped = math.max(bottom + 1, math.min(top - 1, yInScrollSpace))
	local yOff = clamped - bottom
	drag.line:ClearAllPoints()
	drag.line:SetPoint("LEFT", scrollBox, "BOTTOMLEFT", 2, yOff)
	drag.line:SetPoint("RIGHT", scrollBox, "BOTTOMRIGHT", -2, yOff)
	drag.line:Show()
end

local function computeDropTarget()
	drag.targetRecipeID = nil
	drag.targetProf = nil
	drag.after = false
	local getCursorPos = _G.GetCursorPosition
	if not (scrollBox and scrollBox.ForEachFrame and getCursorPos) then
		if drag.line then drag.line:Hide() end
		return
	end
	local _, rawY = getCursorPos()
	local scale = scrollBox:GetEffectiveScale() or 1
	local cy = rawY / scale

	local vis = {}
	scrollBox:ForEachFrame(function(btn)
		if btn:IsShown() and btn.data and btn:GetTop() and btn:GetBottom() then
			vis[#vis + 1] = btn
		end
	end)
	table.sort(vis, function(a, b) return a:GetTop() > b:GetTop() end)

	if drag.kind == "recipe" then
		local groupVis = {}
		for _, btn in ipairs(vis) do
			if not btn.data.header and btn.data.entry
				and (btn.data.entry.professionName or "Professions") == drag.prof then
				groupVis[#groupVis + 1] = btn
			end
		end
		if #groupVis == 0 then
			if drag.line then drag.line:Hide() end
			return
		end
		local tgt, after, lineY
		for _, btn in ipairs(groupVis) do
			local mid = (btn:GetTop() + btn:GetBottom()) * 0.5
			if cy >= mid then
				tgt, after, lineY = btn.data.entry.recipeID, false, btn:GetTop()
				break
			end
		end
		if not tgt then
			local last = groupVis[#groupVis]
			tgt, after, lineY = last.data.entry.recipeID, true, last:GetBottom()
		end
		if isNoOpRecipeSlot(drag.prof, drag.recipeID, tgt, after) then
			if drag.line then drag.line:Hide() end
			return
		end
		drag.targetRecipeID, drag.after = tgt, after
		positionDropLine(lineY)
	elseif drag.kind == "profession" then
		local spans, byName = {}, {}
		for _, btn in ipairs(vis) do
			local p = btn.data.header and btn.data.name or (btn.data.entry and (btn.data.entry.professionName or "Professions"))
			if p then
				local s = byName[p]
				if not s then
					s = { prof = p, top = btn:GetTop(), bottom = btn:GetBottom() }
					byName[p] = s
					spans[#spans + 1] = s
				else
					if btn:GetTop() > s.top then s.top = btn:GetTop() end
					if btn:GetBottom() < s.bottom then s.bottom = btn:GetBottom() end
				end
			end
		end
		if #spans == 0 then
			if drag.line then drag.line:Hide() end
			return
		end
		local tgt, after, lineY
		for _, s in ipairs(spans) do
			local mid = (s.top + s.bottom) * 0.5
			if cy >= mid then
				tgt, after, lineY = s.prof, false, s.top
				break
			end
		end
		if not tgt then
			local last = spans[#spans]
			tgt, after, lineY = last.prof, true, last.bottom
		end
		if isNoOpProfSlot(drag.prof, tgt, after) then
			if drag.line then drag.line:Hide() end
			return
		end
		drag.targetProf, drag.after = tgt, after
		positionDropLine(lineY)
	end
end

local function onDragUpdate(self, elapsed)
	if not drag.active then
		self:Hide()
		return
	end
	if IsMouseButtonDown and IsMouseButtonDown("RightButton") then
		cancelDrag()
		return
	end
	if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
		finishDrag()
		return
	end
	local getCursorPos = _G.GetCursorPosition
	if getCursorPos and UIParent then
		local cx, cy = getCursorPos()
		local uiScale = UIParent:GetEffectiveScale() or 1
		self:ClearAllPoints()
		self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", cx / uiScale + 14, cy / uiScale - 8)
		if scrollBox and scrollBox.HasScrollableExtent and scrollBox.GetScrollPercentage and scrollBox.SetScrollPercentage then
			local okScroll, canScroll = pcall(scrollBox.HasScrollableExtent, scrollBox)
			if okScroll and canScroll then
				local sScale = scrollBox:GetEffectiveScale() or 1
				local sx, sy = cx / sScale, cy / sScale
				local left, right, top, bottom = scrollBox:GetLeft(), scrollBox:GetRight(), scrollBox:GetTop(), scrollBox:GetBottom()
				if left and right and top and bottom and sx >= left - 24 and sx <= right + 24 then
					local dir = 0
					if sy > top - 20 and sy < top + 40 then dir = -1
					elseif sy < bottom + 20 and sy > bottom - 40 then dir = 1 end
					if dir ~= 0 then
						local pct = scrollBox:GetScrollPercentage() or 0
						local nextPct = math.max(0, math.min(1, pct + dir * (elapsed or 0.016) * 1.4))
						if nextPct ~= pct then scrollBox:SetScrollPercentage(nextPct) end
					end
				end
			end
		end
	end
	computeDropTarget()
end

local function ensureDragVisuals()
	if not drag.ghost then
		local g = CreateFrame("Frame", nil, UIParent)
		g:SetSize(220, ROW_HEIGHT - 2)
		g:SetFrameStrata("TOOLTIP")
		g:EnableMouse(false)
		local border = g:CreateTexture(nil, "BACKGROUND", nil, 0)
		border:SetPoint("TOPLEFT", -1, 1)
		border:SetPoint("BOTTOMRIGHT", 1, -1)
		border:SetColorTexture(0.95, 0.78, 0.22, 0.85)
		local inner = g:CreateTexture(nil, "BACKGROUND", nil, 1)
		inner:SetAllPoints()
		inner:SetColorTexture(0.09, 0.09, 0.11, 0.95)
		g.icon = g:CreateTexture(nil, "ARTWORK")
		g.icon:SetSize(ICON_SIZE, ICON_SIZE)
		g.icon:SetPoint("LEFT", 6, 0)
		g.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		g.text = g:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		g.text:SetPoint("LEFT", g.icon, "RIGHT", 6, 0)
		g.text:SetPoint("RIGHT", -8, 0)
		g.text:SetJustifyH("LEFT")
		g.text:SetWordWrap(false)
		g:SetScript("OnUpdate", onDragUpdate)
		g:Hide()
		drag.ghost = g
	end
	if not drag.line and frame and scrollBox then
		local l = CreateFrame("Frame", nil, frame)
		l:SetHeight(2)
		l:SetFrameLevel((scrollBox:GetFrameLevel() or 1) + 20)
		local bar = l:CreateTexture(nil, "OVERLAY")
		bar:SetAllPoints()
		bar:SetColorTexture(1, 0.82, 0.15, 0.98)
		local leftCap = l:CreateTexture(nil, "OVERLAY")
		leftCap:SetSize(4, 6)
		leftCap:SetPoint("LEFT", l, "LEFT", 0, 0)
		leftCap:SetColorTexture(1, 0.86, 0.25, 1)
		local rightCap = l:CreateTexture(nil, "OVERLAY")
		rightCap:SetSize(4, 6)
		rightCap:SetPoint("RIGHT", l, "RIGHT", 0, 0)
		rightCap:SetColorTexture(1, 0.86, 0.25, 1)
		l:Hide()
		drag.line = l
	end
end

local function startDrag(data)
	if not data then return end
	if data.header then
		if (drag.profCount or 0) < 2 then return end
		ensureDragVisuals()
		drag.active = true
		drag.kind = "profession"
		drag.prof = data.name
		drag.recipeID = nil
		drag.ghost.icon:Hide()
		drag.ghost.text:ClearAllPoints()
		drag.ghost.text:SetPoint("LEFT", 10, 0)
		drag.ghost.text:SetPoint("RIGHT", -8, 0)
		drag.ghost.text:SetFontObject("GameFontNormal")
		drag.ghost.text:SetText(data.name)
	else
		local entry = data.entry
		if not entry then return end
		local prof = entry.professionName or "Professions"
		local list = drag.recipeOrder[prof]
		if not list or #list < 2 then return end
		ensureDragVisuals()
		drag.active = true
		drag.kind = "recipe"
		drag.recipeID = entry.recipeID
		drag.prof = prof
		drag.ghost.icon:SetTexture(entryIcon(entry))
		drag.ghost.icon:Show()
		drag.ghost.text:ClearAllPoints()
		drag.ghost.text:SetPoint("LEFT", drag.ghost.icon, "RIGHT", 6, 0)
		drag.ghost.text:SetPoint("RIGHT", -8, 0)
		drag.ghost.text:SetFontObject("GameFontHighlight")
		drag.ghost.text:SetText(format("%dx %s", entry.qty or 0, entry.name or "Craft"))
	end
	GameTooltip:Hide()
	drag.ghost:Show()
	onDragUpdate(drag.ghost, 0)
	refreshDragAlphas()
end

local function makeStepButton(parent, label, onClick, tip)
	local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	btn:SetSize(STEP_BTN_SIZE, STEP_BTN_SIZE)
	btn:SetText(label)
	btn:SetScript("OnClick", onClick)
	btn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(tip)
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", GameTooltip_Hide)
	return btn
end

local function createRow(row)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:RegisterForDrag("LeftButton")
	row.headerBg = row:CreateTexture(nil, "BACKGROUND")
	row.headerBg:SetAllPoints()
	row.headerBg:SetColorTexture(0.16, 0.13, 0.08, 0.72)
	row.headerRule = row:CreateTexture(nil, "ARTWORK")
	row.headerRule:SetPoint("BOTTOMLEFT", 4, 0)
	row.headerRule:SetPoint("BOTTOMRIGHT", -4, 0)
	row.headerRule:SetHeight(1)
	row.headerRule:SetColorTexture(0.66, 0.55, 0.32, 0.45)

	row.stripe = row:CreateTexture(nil, "BACKGROUND")
	row.stripe:SetAllPoints()
	row.stripe:SetColorTexture(1, 1, 1, 0.035)
	row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.highlight:SetAllPoints()
	row.highlight:SetColorTexture(1, 0.85, 0.35, 0.10)

	row.gripBars = {}
	for _, xOff in ipairs({ 4, 8 }) do
		for _, yOff in ipairs({ 4, 0, -4 }) do
			local dot = row:CreateTexture(nil, "ARTWORK")
			dot:SetSize(2, 2)
			if dot.SetSnapToPixelGrid then dot:SetSnapToPixelGrid(false) end
			if dot.SetTexelSnappingBias then dot:SetTexelSnappingBias(0) end
			dot:SetPoint("LEFT", row, "LEFT", xOff, yOff)
			row.gripBars[#row.gripBars + 1] = dot
		end
	end
	setRowGripColor(row, false)

	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(ICON_SIZE, ICON_SIZE)
	row.icon:SetPoint("LEFT", 14, 0)
	row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)

	row.clear = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	row.clear:SetText("Clear")
	row.clear:SetSize(row.clear:GetFontString():GetUnboundedStringWidth() + 24, ROW_HEIGHT - 8)
	row.clear:SetPoint("RIGHT", -4, 0)
	row.clear:SetScript("OnClick", function()
		if row.data and row.data.name then ns.CraftQueue.Clear(row.data.name) end
	end)

	row.remove = makeStepButton(row, "x", function()
		if row.data and row.data.entry then ns.CraftQueue.Remove(row.data.entry.recipeID) end
	end, "Remove from queue")
	row.remove:SetSize(REMOVE_BTN_SIZE, STEP_BTN_SIZE)
	row.remove:SetPoint("RIGHT", -4, 0)

	row.inc = makeStepButton(row, "+", function()
		if row.data and row.data.entry then
			ns.CraftQueue.Adjust(row.data.entry.recipeID, stepDelta(1))
		end
	end, "Increase (Shift-click: +10)")
	row.inc:SetPoint("RIGHT", row.remove, "LEFT", -2, 0)

	row.dec = makeStepButton(row, "-", function()
		if row.data and row.data.entry then
			ns.CraftQueue.Adjust(row.data.entry.recipeID, stepDelta(-1))
		end
	end, "Decrease (Shift-click: -10)")
	row.dec:SetPoint("RIGHT", row.inc, "LEFT", -2, 0)

	row.ahSearch = CreateFrame("Button", nil, row)
	row.ahSearch:SetSize(SEARCH_BTN_SIZE, SEARCH_BTN_SIZE)
	row.ahSearch:SetPoint("RIGHT", row.dec, "LEFT", -4, 0)
	local searchIcon = row.ahSearch:CreateTexture(nil, "ARTWORK")
	searchIcon:SetAllPoints()
	searchIcon:SetTexture(ns.ICONS.SEARCH)
	searchIcon:SetVertexColor(0.9, 0.82, 0.45)
	row.ahSearch:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	row.ahSearch:RegisterForClicks("LeftButtonUp")
	row.ahSearch:SetScript("OnClick", function()
		if row.data and row.data.entry and ns.CraftQueue.SearchAHEntry then
			ns.CraftQueue.SearchAHEntry(row.data.entry)
		end
	end)
	row.ahSearch:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Search AH (item + materials)")
		GameTooltip:AddLine("Creates a temporary shopping list with this item and its queued materials on the auction house, refreshing live prices for this craft.",
			1, 1, 1, true)
		GameTooltip:Show()
	end)
	row.ahSearch:SetScript("OnLeave", GameTooltip_Hide)
	row.ahSearch:Hide()

	row.status = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.status:SetPoint("RIGHT", row.dec, "LEFT", -6, 0)
	row.status:SetWidth(STATUS_WIDTH)
	row.status:SetJustifyH("RIGHT")
	row.status:SetWordWrap(false)

	row:SetScript("OnClick", function(self, mouseButton)
		if drag.active or (GetTime and (GetTime() - (drag.justFinishedAt or 0)) < 0.05) then return end
		local data = self.data
		if not data or data.header then return end
		if mouseButton == "RightButton" then
			openRowMenu(self, data)
		else
			openEntryRecipe(data.entry)
		end
	end)
	row:SetScript("OnDragStart", function(self)
		startDrag(self.data)
	end)
	row:SetScript("OnDragStop", function()
		finishDrag()
	end)
	row:SetScript("OnEnter", function(self)
		setRowGripColor(self, true)
		rowTooltip(self)
	end)
	row:SetScript("OnLeave", function(self)
		setRowGripColor(self, false)
		GameTooltip_Hide()
	end)
end

local function drawRow(row, data)
	if not row.text then createRow(row) end
	row.data = data
	local header = data.header == true
	local showGrip = header and (drag.profCount or 0) > 1
		or (not header and data.entry and #(drag.recipeOrder[data.entry.professionName or "Professions"] or {}) > 1)
	if row.gripBars then
		for i = 1, #row.gripBars do row.gripBars[i]:SetShown(showGrip) end
	end
	setRowGripColor(row, false)
	row:SetAlpha(isRowDragged(data) and 0.35 or 1)
	row.headerBg:SetShown(header)
	row.headerRule:SetShown(header)
	row.clear:SetShown(header)
	row.stripe:SetShown(not header and data.stripe == true)
	row.highlight:SetShown(not header or (drag.profCount or 0) > 1)
	row.icon:SetShown(not header)
	row.remove:SetShown(not header)
	row.inc:SetShown(not header)
	row.dec:SetShown(not header)
	local showSearch = not header and ahOpen() and ns.Shopping ~= nil and ns.Shopping.SearchRecipe ~= nil
		and ns.CraftQueue.SearchAHEntry ~= nil
	row.ahSearch:SetShown(showSearch)
	row.status:SetShown(not header)
	if not header then
		row.status:ClearAllPoints()
		row.status:SetPoint("RIGHT", showSearch and row.ahSearch or row.dec, "LEFT", -6, 0)
	end

	row.text:ClearAllPoints()
	if header then
		row.text:SetPoint("LEFT", showGrip and 15 or 8, 0)
		row.text:SetPoint("RIGHT", row.clear, "LEFT", -8, 0)
		row.text:SetFontObject("GameFontNormal")
		row.text:SetText(data.name .. "  " .. Color("muted", format("(%d)", data.count or 0)))
	else
		local entry = data.entry
		row.icon:ClearAllPoints()
		row.icon:SetPoint("LEFT", showGrip and 14 or 6, 0)
		row.icon:SetTexture(entryIcon(entry))
		row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
		row.text:SetPoint("RIGHT", row.status, "LEFT", -6, 0)
		row.text:SetFontObject("GameFontHighlight")
		local label = format("%dx %s", entry.qty or 0, entry.name or "Craft")
		row.text:SetText((entry.qty or 0) <= 0 and Color("muted", label) or label)
		if row.dec.SetEnabled then row.dec:SetEnabled((entry.qty or 0) > 0) end
		row.status:SetText(statusText(entry, data.eval))
	end
	if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(row) then
		if header or drag.active then GameTooltip:Hide() else rowTooltip(row) end
	end
end

local function buildRows()
	local entries = ns.CraftQueue.Entries()
	local demandInfo = ns.CraftQueue.BuildLiveDemand and ns.CraftQueue.BuildLiveDemand() or nil
	local byProf, order = {}, {}
	for _, entry in ipairs(entries) do
		local prof = entry.professionName or "Professions"
		local group = byProf[prof]
		if not group then
			group = {}
			byProf[prof] = group
			order[#order + 1] = prof
		end
		group[#group + 1] = entry
	end
	drag.profOrder = order
	drag.profCount = #order
	drag.recipeOrder = {}
	for _, prof in ipairs(order) do
		local ids = {}
		for _, entry in ipairs(byProf[prof]) do ids[#ids + 1] = entry.recipeID end
		drag.recipeOrder[prof] = ids
	end
	local rows, recipeCount, craftCount = {}, 0, 0
	local totalProfit, hasProfit, allPriced = 0, false, true
	local totalCost, baseCost, baseProfit, hasBaseCost, hasBaseProfit = 0, 0, 0, false, false
	local anyLive, anyShort, shortByID, detailByID = false, false, {}, {}
	for _, prof in ipairs(order) do
		local group = byProf[prof]
		rows[#rows + 1] = { header = true, name = prof, count = #group }
		for i, entry in ipairs(group) do
			local eval = ns.CraftQueue.EvaluateEntry(entry, demandInfo)
			recipeCount = recipeCount + 1
			craftCount = craftCount + entry.qty
			if eval.cost then totalCost = totalCost + eval.cost end
			if eval.profit then
				totalProfit = totalProfit + eval.profit
				hasProfit = true
			elseif (entry.qty or 0) > 0 then
				allPriced = false
			end
			if eval.live then
				anyLive = true
				if eval.live.short then anyShort = true end
				if eval.live.baseCost then
					baseCost = baseCost + eval.live.baseCost
					hasBaseCost = true
				end
				if eval.live.baseProfit then
					baseProfit = baseProfit + eval.live.baseProfit
					hasBaseProfit = true
				end
				for _, d in ipairs(eval.live.details or {}) do
					if d.short and not shortByID[d.itemID] then shortByID[d.itemID] = d end
					if not d.short and not detailByID[d.itemID] then detailByID[d.itemID] = d end
				end
			else
				if eval.cost then
					baseCost = baseCost + eval.cost
					hasBaseCost = true
				end
				if eval.profit then
					baseProfit = baseProfit + eval.profit
					hasBaseProfit = true
				end
			end
			rows[#rows + 1] = { entry = entry, eval = eval, stripe = i % 2 == 0 }
		end
	end
	local changedDetails = {}
	for _, d in pairs(detailByID) do changedDetails[#changedDetails + 1] = d end
	table.sort(changedDetails, function(a, b)
		local da = math.abs(((a.unit or 0) - (a.baseUnit or a.lowest or 0)) * (a.queueNeed or 1))
		local db = math.abs(((b.unit or 0) - (b.baseUnit or b.lowest or 0)) * (b.queueNeed or 1))
		if da ~= db then return da > db end
		return (a.itemID or 0) < (b.itemID or 0)
	end)
	local summary = {
		recipeCount = recipeCount,
		craftCount = craftCount,
		totalProfit = totalProfit,
		hasProfit = hasProfit,
		allPriced = allPriced,
		totalCost = totalCost,
		baseCost = hasBaseCost and baseCost or nil,
		baseProfit = hasBaseProfit and baseProfit or nil,
		anyLive = anyLive,
		anyShort = anyShort,
		shortByID = shortByID,
		changedDetails = changedDetails,
	}
	return rows, summary
end

local function updateFooter()
	local missingTotal, toAddTotal, toAddList, missingList, totalCrafts = ns.CraftQueue.ShopSummary()
	lastMissing, lastToAdd, lastMissingTotal, lastToAddTotal, lastTotalCrafts =
		missingList, toAddList, missingTotal, toAddTotal, totalCrafts
	local target = ns.Shopping.ListTarget()
	if target == "tsm" then
		shopButton:SetText(missingTotal > 0 and format("Copy TSM search (%d)", missingTotal) or "Copy TSM search")
		shopButton:SetWidth(math.max(122, shopButton:GetFontString():GetUnboundedStringWidth() + 24))
		shopButton:SetEnabled(target ~= nil and totalCrafts > 0 and missingTotal > 0)
	else
		local label
		if missingTotal == 0 then
			label = "Shop for queue"
		elseif toAddTotal == 0 then
			label = "On shopping list"
		elseif toAddTotal < missingTotal then
			label = format("Shop for queue (+%d)", toAddTotal)
		else
			label = format("Shop for queue (%d)", toAddTotal)
		end
		shopButton:SetText(label)
		shopButton:SetWidth(math.max(122, shopButton:GetFontString():GetUnboundedStringWidth() + 24))
		shopButton:SetEnabled(target ~= nil and totalCrafts > 0 and toAddTotal > 0)
	end
	if scanButton and ns.CraftQueue.LiveScanState then
		local st = ns.CraftQueue.LiveScanState()
		local ahOpen = ns.AuctionSearch and ns.AuctionSearch.IsOpen and ns.AuctionSearch.IsOpen()
		local neutral = ns.AuctionSearch and ns.AuctionSearch.IsNeutral and ns.AuctionSearch.IsNeutral()
		if st.scanning then
			scanButton:SetText(format("Stop (%d/%d)", st.done, st.total))
			scanButton:SetEnabled(true)
		else
			scanButton:SetText(st.hasData and "Rescan" or "Scan prices")
			scanButton:SetEnabled(ahOpen == true and not neutral and totalCrafts > 0)
		end
		scanButton:SetWidth(math.max(82, scanButton:GetFontString():GetUnboundedStringWidth() + 22))
	end
	clearButton:SetEnabled(ns.CraftQueue.Count() > 0)
end

local function showScanTip(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
	local st = ns.CraftQueue.LiveScanState and ns.CraftQueue.LiveScanState() or {}
	local ahOpen = ns.AuctionSearch and ns.AuctionSearch.IsOpen and ns.AuctionSearch.IsOpen()
	local neutral = ns.AuctionSearch and ns.AuctionSearch.IsNeutral and ns.AuctionSearch.IsNeutral()
	if st.scanning then
		GameTooltip:SetText(format("Scanning live AH prices (%d/%d)...", st.done, st.total))
		GameTooltip:AddLine("Click to stop scanning and keep prices already read.", 1, 1, 1, true)
	else
		GameTooltip:SetText("Scan live AH prices")
		GameTooltip:AddLine("Scans all queued materials and outputs on the auction house and recalculates costs and profit using actual available quantities across price tiers.",
			1, 1, 1, true)
		if neutral then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Unavailable at Neutral Auction Houses.", 1, 0.5, 0.5, true)
		elseif not ahOpen then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Open the auction house to scan.", 0.7, 0.7, 0.7, true)
		elseif lastTotalCrafts == 0 then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Queue at least one craft first.", 0.7, 0.7, 0.7, true)
		end
		if st.hasData then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(format("Live prices active (%d item%s · %s).",
				st.count, st.count == 1 and "" or "s", ageText(st.scannedAt)), 0.4, 0.85, 1, true)
			GameTooltip:AddLine("Right-click the summary (or this button at the AH) to clear live prices.", 0.7, 0.7, 0.7, true)
		end
	end
	GameTooltip:Show()
end

local function showSummaryTip(self)
	if not (lastSummary and lastSummary.hasProfit) then return end
	GameTooltip:SetOwner(self, "ANCHOR_TOPRIGHT")
	local st = ns.CraftQueue.LiveScanState and ns.CraftQueue.LiveScanState() or {}
	if lastSummary.anyLive then
		GameTooltip:SetText("Live quantity-aware queue profit")
		if st.scannedAt then
			GameTooltip:AddLine(format("Scanned %s (%d item%s in memory until logout)",
				ageText(st.scannedAt), st.count or 0, (st.count or 0) == 1 and "" or "s"), 0.7, 0.7, 0.7)
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine("Live material cost", Money(lastSummary.totalCost), 1, 1, 1, 1, 1, 1)
		if lastSummary.baseCost and math.abs(lastSummary.baseCost - lastSummary.totalCost) >= 1 then
			GameTooltip:AddDoubleLine("Baseline material cost", Money(lastSummary.baseCost), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
		end
		GameTooltip:AddDoubleLine("Live profit",
			Color(ns.AmountColor(lastSummary.totalProfit), Money(lastSummary.totalProfit)), 1, 1, 1, 1, 1, 1)
		if lastSummary.baseProfit and math.abs(lastSummary.baseProfit - lastSummary.totalProfit) >= 1 then
			GameTooltip:AddDoubleLine("Baseline profit",
				Color(ns.AmountColor(lastSummary.baseProfit), Money(lastSummary.baseProfit)), 0.7, 0.7, 0.7, 1, 1, 1)
		end
		if lastSummary.anyShort then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Insufficient AH supply:", 1, 0.4, 0.3)
			for _, d in pairs(lastSummary.shortByID) do
				GameTooltip:AddDoubleLine("  " .. itemLabel(d.itemID),
					Color("missing", format("%d / %d listed", d.available, d.queueNeed)), 1, 1, 1, 1, 1, 1)
			end
		end
		if lastSummary.changedDetails and #lastSummary.changedDetails > 0 then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Live material impact:", 1, 0.82, 0)
			for i = 1, math.min(#lastSummary.changedDetails, 6) do
				local d = lastSummary.changedDetails[i]
				local name = itemLabel(d.itemID)
				if d.multiTier and d.unit and d.lowest then
					GameTooltip:AddDoubleLine(format("  %s (x%d)", name, d.queueNeed),
						format("%s avg (min %s)", Money(d.unit), Money(d.lowest)),
						1, 1, 1, 1, 0.82, 0.4)
				elseif d.unit and d.baseUnit then
					GameTooltip:AddDoubleLine(format("  %s (x%d)", name, d.queueNeed),
						format("%s live (was %s)", Money(d.unit), Money(d.baseUnit)),
						1, 1, 1, 0.85, 0.85, 0.85)
				end
			end
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(Color("simulated", "Right-click: clear live prices"))
	else
		GameTooltip:SetText("Estimated queue profit")
		GameTooltip:AddDoubleLine("Material cost", Money(lastSummary.totalCost), 1, 1, 1, 1, 1, 1)
		GameTooltip:AddDoubleLine("Estimated profit",
			Color(ns.AmountColor(lastSummary.totalProfit), Money(lastSummary.totalProfit)), 1, 1, 1, 1, 1, 1)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Stand at the auction house and click Scan prices to recalculate using actual available quantities.",
			0.7, 0.7, 0.7, true)
	end
	GameTooltip:Show()
end

local function showShopTip(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
	local target = ns.Shopping.ListTarget()
	if not target then
		GameTooltip:SetText("Shopping list disabled")
		GameTooltip:AddLine("Turn on the shopping list button in options to shop for queued crafts.", 1, 1, 1, true)
		GameTooltip:Show()
		return
	end
	if lastTotalCrafts == 0 then
		GameTooltip:SetText("Shop for queue")
		GameTooltip:AddLine("Queue crafts first to buy missing materials for all of them at once.", 1, 1, 1, true)
		GameTooltip:Show()
		return
	end
	if #lastMissing == 0 then
		GameTooltip:SetText("Nothing missing for queue")
		GameTooltip:AddLine("You already have the materials for your queued crafts.", 0.2, 1, 0.2, true)
		GameTooltip:Show()
		return
	end
	local partial = target ~= "tsm" and lastToAddTotal > 0 and lastToAddTotal < lastMissingTotal
	local covered = target ~= "tsm" and lastToAddTotal == 0
	if covered then
		GameTooltip:SetText("Already on your shopping list")
	elseif partial then
		GameTooltip:SetText("Add remaining queue materials")
	else
		GameTooltip:SetText(target == "tsm" and "Copy TSM search for queue" or "Add missing queue materials")
	end
	local items = partial and lastToAdd or lastMissing
	for _, mat in ipairs(items) do
		ns.Shopping.AddMissingLine(GameTooltip, mat.itemID, mat.qty)
	end
	local buyTotal, baseBuyTotal, anyLive, shorts
	if ns.CraftQueue.LiveBuyCost then
		buyTotal, baseBuyTotal, anyLive, shorts = ns.CraftQueue.LiveBuyCost(items)
	else
		buyTotal = 0
		for _, mat in ipairs(items) do
			local price = ns.Prices.Buy(mat.itemID)
			if price then buyTotal = buyTotal + price * mat.qty end
		end
	end
	if buyTotal and buyTotal > 0 then
		GameTooltip:AddLine(" ")
		local label = partial and (anyLive and "Remaining missing cost (live qty)" or "Remaining missing cost")
			or (anyLive and "Total missing cost (live qty)" or "Total missing cost")
		GameTooltip:AddDoubleLine(label, Money(buyTotal), 1, 1, 1, 1, 1, 1)
		if anyLive and baseBuyTotal and math.abs(baseBuyTotal - buyTotal) >= 1 then
			GameTooltip:AddDoubleLine("  At baseline prices", Money(baseBuyTotal), 0.65, 0.65, 0.65, 0.65, 0.65, 0.65)
		end
	end
	if shorts and #shorts > 0 then
		GameTooltip:AddLine(" ")
		for _, s in ipairs(shorts) do
			GameTooltip:AddDoubleLine("  " .. itemLabel(s.itemID),
				Color("missing", format("Only %d/%d on AH", s.available, s.need)), 1, 1, 1, 1, 1, 1)
		end
	end
	if covered then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Increase a queued craft's quantity or add another recipe to add more.", 0.6, 0.6, 0.6, true)
	elseif partial then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(format("%d items are already on your shopping list.", lastMissingTotal - lastToAddTotal),
			0.6, 0.6, 0.6, true)
	end
	GameTooltip:Show()
end

render = function()
	refreshQueued = false
	if not (frame and frame:IsShown()) then return end
	local rows, s = buildRows()
	lastSummary = s
	scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	empty:SetShown(#rows == 0)
	if s.recipeCount > 0 then
		summaryLeft:SetText(format("%d recipe%s  ·  %d craft%s",
			s.recipeCount, s.recipeCount == 1 and "" or "s",
			s.craftCount, s.craftCount == 1 and "" or "s"))
	else
		summaryLeft:SetText("")
	end
	if s.hasProfit then
		local prefix
		if s.anyLive then
			prefix = s.anyShort and (Color("missing", "Live (!): ")) or (Color("simulated", "Live: "))
		else
			prefix = s.allPriced and "Est. profit: " or "Est. profit (priced): "
		end
		summaryRight:SetText(prefix .. Color(ns.AmountColor(s.totalProfit), Money(s.totalProfit)))
		if summaryRightBtn then
			local w = summaryRight.GetStringWidth and summaryRight:GetStringWidth() or 120
			summaryRightBtn:SetWidth(math.max(w + 6, 40))
			summaryRightBtn:Show()
		end
	else
		summaryRight:SetText("")
		if summaryRightBtn then summaryRightBtn:Hide() end
	end
	updateFooter()
	if GameTooltip and GameTooltip.IsOwned then
		if summaryRightBtn and GameTooltip:IsOwned(summaryRightBtn) then showSummaryTip(summaryRightBtn) end
		if scanButton and GameTooltip:IsOwned(scanButton) then showScanTip(scanButton) end
	end
end

local function queueRefresh()
	if refreshQueued or not (frame and frame:IsShown()) then return end
	refreshQueued = true
	C_Timer.After(REFRESH_DELAY, render)
end

local function create()
	frame = ns.UI.CreateWindow("CraftonomicsCraftQueue", "Craft Queue", DEFAULT_WIDTH, DEFAULT_HEIGHT, {
		minWidth = MIN_WIDTH, minHeight = MIN_HEIGHT, maxWidth = MAX_WIDTH, maxHeight = MAX_HEIGHT,
		onDragStop = function(self)
			self:StopMovingOrSizing()
			saveLayout()
		end,
	})

	summaryLeft = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	summaryLeft:SetPoint("TOPLEFT", SIDE + 2, -SUMMARY_TOP)
	summaryRightBtn = CreateFrame("Button", nil, frame)
	summaryRightBtn:SetHeight(16)
	summaryRightBtn:SetPoint("TOPRIGHT", -SIDE - 2, -SUMMARY_TOP)
	summaryRightBtn:RegisterForClicks("RightButtonUp")
	summaryRightBtn:SetScript("OnClick", function(_, mouseButton)
		if mouseButton == "RightButton" and lastSummary and lastSummary.anyLive and ns.CraftQueue.ClearLivePrices then
			ns.CraftQueue.ClearLivePrices()
			GameTooltip:Hide()
		end
	end)
	summaryRightBtn:SetScript("OnEnter", showSummaryTip)
	summaryRightBtn:SetScript("OnLeave", GameTooltip_Hide)
	summaryRight = summaryRightBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	summaryRight:SetPoint("RIGHT", 0, 0)
	summaryRight:SetJustifyH("RIGHT")

	frame.Inset:ClearAllPoints()
	frame.Inset:SetPoint("TOPLEFT", SIDE - 4, -INSET_TOP)
	frame.Inset:SetPoint("BOTTOMRIGHT", -(SIDE - 4), INSET_BOTTOM)

	scrollBox = ns.UI.CreateScrollList(
		frame, ROW_HEIGHT, drawRow, frame.Inset, INSET_PAD, INSET_PAD, INSET_PAD, SCROLLBAR_ROOM)

	empty = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	empty:SetPoint("CENTER", scrollBox, "CENTER")
	empty:SetWidth(DEFAULT_WIDTH - 80)
	empty:SetText(EMPTY_TEXT)

	local footerRule = frame:CreateTexture(nil, "ARTWORK")
	footerRule:SetPoint("BOTTOMLEFT", SIDE, INSET_BOTTOM - 2)
	footerRule:SetPoint("BOTTOMRIGHT", -SIDE, INSET_BOTTOM - 2)
	footerRule:SetHeight(1)
	footerRule:SetColorTexture(0.66, 0.55, 0.32, 0.35)

	shopButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	shopButton:SetHeight(22)
	shopButton:SetPoint("BOTTOMLEFT", SIDE, 8)
	shopButton:SetMotionScriptsWhileDisabled(true)
	shopButton:SetScript("OnClick", function() ns.CraftQueue.ShopForQueue() end)
	shopButton:SetScript("OnEnter", showShopTip)
	shopButton:SetScript("OnLeave", GameTooltip_Hide)

	scanButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	scanButton:SetHeight(22)
	scanButton:SetPoint("LEFT", shopButton, "RIGHT", 6, 0)
	scanButton:SetMotionScriptsWhileDisabled(true)
	scanButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	scanButton:SetScript("OnClick", function(_, mouseButton)
		local st = ns.CraftQueue.LiveScanState and ns.CraftQueue.LiveScanState()
		if mouseButton == "RightButton" then
			if st and st.hasData and ns.CraftQueue.ClearLivePrices then ns.CraftQueue.ClearLivePrices() end
			return
		end
		if st and st.scanning then
			ns.CraftQueue.StopLiveScan()
		elseif ns.CraftQueue.ScanLivePrices then
			ns.CraftQueue.ScanLivePrices()
		end
	end)
	scanButton:SetScript("OnEnter", showScanTip)
	scanButton:SetScript("OnLeave", GameTooltip_Hide)

	clearButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	clearButton:SetSize(56, 22)
	clearButton:SetPoint("BOTTOMRIGHT", -22, 8)
	clearButton:SetText("Clear")
	clearButton:SetScript("OnClick", function() ns.CraftQueue.Clear() end)

	grip = CreateFrame("Button", nil, frame)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -3, 3)
	grip:SetNormalTexture(RESIZE_UP)
	grip:SetHighlightTexture(RESIZE_HIGHLIGHT)
	grip:SetPushedTexture(RESIZE_DOWN)
	grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
	grip:SetScript("OnMouseUp", function()
		frame:StopMovingOrSizing()
		saveLayout()
	end)

	frame:SetScript("OnSizeChanged", function(self)
		if empty then empty:SetWidth(math.max(180, self:GetWidth() - 80)) end
	end)
	frame:SetScript("OnEvent", queueRefresh)
	frame:SetScript("OnShow", function(self)
		self:RegisterEvent("BAG_UPDATE_DELAYED")
		self:RegisterEvent("BANKFRAME_OPENED")
		self:RegisterEvent("BANKFRAME_CLOSED")
		pcall(self.RegisterEvent, self, "PLAYERBANKSLOTS_CHANGED")
		self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
		self:RegisterEvent("TRACKED_RECIPE_UPDATE")
		pcall(self.RegisterEvent, self, "AUCTION_HOUSE_SHOW")
		pcall(self.RegisterEvent, self, "AUCTION_HOUSE_CLOSED")
		render()
	end)
	frame:SetScript("OnHide", function(self)
		cancelDrag()
		self:UnregisterEvent("BAG_UPDATE_DELAYED")
		self:UnregisterEvent("BANKFRAME_OPENED")
		self:UnregisterEvent("BANKFRAME_CLOSED")
		pcall(self.UnregisterEvent, self, "PLAYERBANKSLOTS_CHANGED")
		self:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
		self:UnregisterEvent("TRACKED_RECIPE_UPDATE")
		pcall(self.UnregisterEvent, self, "AUCTION_HOUSE_SHOW")
		pcall(self.UnregisterEvent, self, "AUCTION_HOUSE_CLOSED")
	end)
end

function CraftQueueWindow.Show()
	if not (ns.CraftQueue and ns.CraftQueue.Enabled()) then return end
	if not frame then create() end
	applyLayout()
	frame:Show()
	render()
end

function CraftQueueWindow.Hide()
	if frame then frame:Hide() end
end

function CraftQueueWindow.Toggle()
	if CraftQueueWindow.IsShown() then
		CraftQueueWindow.Hide()
	else
		CraftQueueWindow.Show()
	end
end

function CraftQueueWindow.IsShown()
	return frame ~= nil and frame:IsShown()
end

function CraftQueueWindow.Refresh()
	if frame and frame:IsShown() then render() end
end

function CraftQueueWindow.ResetLayout()
	if ns.db then ns.db.queueWindow = nil end
	if frame then applyLayout() end
end
