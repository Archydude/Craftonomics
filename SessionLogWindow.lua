-- Craftonomics: the Craft Session Log window. Shows everything you crafted,
-- processed, filled for orders, or disenchanted during this session across three
-- views: Summary (grouped & expandable), Activity log (chronological feed), and
-- Materials (total materials consumed and received).
local _, ns = ...

local SessionLogWindow = {}
ns.SessionLogWindow = SessionLogWindow

local Color, Money = ns.Color, ns.Format.Money
local format = string.format

local WIDTH, HEIGHT = 980, 580
local MIN_WIDTH, MIN_HEIGHT = 720, 360
local MAX_WIDTH, MAX_HEIGHT = 1600, 1100
local SIDE = 12
local RESIZE_UP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up"
local RESIZE_HIGHLIGHT = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight"
local RESIZE_DOWN = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down"
local FILTERS_TOP = 30
local TILES_TOP = 62
local TILE_HEIGHT = 60
local TILE_GAP = 6
local INSET_TOP = TILES_TOP + TILE_HEIGHT + 8
local INSET_PAD = 8
local SCROLLBAR_ROOM = 20
local HEADER_HEIGHT = 22
local ROW_HEIGHT = 24
local ICON_SIZE = 20
local TOGGLE_SIZE = 14
local CELL_GAP = 8
local TAB_PADDING = 16
local REFRESH_DELAY = 0.15
local PLUS, MINUS = "Interface\\Buttons\\UI-PlusButton-Up", "Interface\\Buttons\\UI-MinusButton-Up"

local TAB_KEYS = { "summary", "activity", "materials" }
local TAB_LABELS = { "Summary", "Activity log", "Materials" }

local KIND_OPTIONS = ns.QUALITY_CRAFTING and {
	{ nil, "All types" },
	{ "process", "Processing" },
	{ "craft", "Regular crafts" },
	{ "order", "Crafting orders" },
	{ "disenchant", "Disenchanting" },
} or {
	{ nil, "All types" },
	{ "craft", "Regular crafts" },
	{ "disenchant", "Disenchanting" },
}

local KIND_LABELS = {
	craft = "Craft",
	order = "Order",
	process = "Processing",
	disenchant = "Disenchant",
}

local KIND_COLORS = {
	order = "simulated",
	process = "heading",
	disenchant = "good",
}

local NO_SESSION = "Nothing crafted this session yet. Crafts, orders, processing, and disenchants appear here as you go."
local NO_MATCH = "Nothing in this session matches the active filters."

local frame, scrollBox, headerBar, footer, empty, searchBox, kindDropdown
local tiles, headers = {}, {}
local tab = "summary"
local kindFilter = nil -- nil = all
local expanded = {} -- summary group key -> true
local sorts = {
	summary = { key = "profit", ascending = false },
}
local refreshQueued = false

local signedMoney = ns.Format.SignedMoney

local function plainMoney(amount, color)
	if not amount or amount == 0 then return Color("muted", "-") end
	return color and Color(color, Money(amount)) or Money(amount)
end

local function pctText(ratio)
	if not ratio then return Color("muted", "-") end
	return Color(ns.AmountColor(ratio), format("%+.0f%%", ratio * 100))
end

local function countText(amount)
	if not amount or amount == 0 then return Color("muted", "0") end
	return BreakUpLargeNumbers(amount)
end

local function rankMarkup(entry)
	if not entry then return "" end
	local icon
	if entry.rank and entry.rank > 0 then
		if entry.recipeID and entry.recipeID > 0 and entry.recipeID ~= (ns.Ledger and ns.Ledger.DISENCHANT) then
			icon = ns.Blizzard and ns.Blizzard.ItemQualityMarkup and ns.Blizzard.ItemQualityMarkup(entry.recipeID, entry.rank)
		elseif entry.itemID then
			icon = ns.Blizzard and ns.Blizzard.ReagentQualityMarkup and ns.Blizzard.ReagentQualityMarkup(entry.itemID)
		end
		return " " .. (icon or ("R" .. entry.rank))
	elseif entry.itemID and ns.Blizzard and ns.Blizzard.ReagentQualityMarkup then
		icon = ns.Blizzard.ReagentQualityMarkup(entry.itemID)
		if icon then return " " .. icon end
	end
	return ""
end

local function itemDisplay(entry)
	local raw = entry.name or (ns.Ledger and ns.Ledger.ItemName and ns.Ledger.ItemName(entry.itemID)) or ("Item #" .. tostring(entry.itemID or 0))
	local hasAtlas = raw:find("|A:", 1, true) ~= nil
	local name = raw
	if entry.itemID and ns.Format and ns.Format.RarityColored then
		name = ns.Format.RarityColored(entry.itemID, raw)
	end
	return hasAtlas and name or (name .. rankMarkup(entry))
end

local function kindBadge(kind)
	local label = KIND_LABELS[kind] or tostring(kind or "")
	local color = KIND_COLORS[kind]
	return color and Color(color, label) or label
end

local function sellToBadge(sellTo)
	if sellTo == "vendor" then return Color("muted", " (Vendor)") end
	if sellTo == "disenchant" then return Color("muted", " (DE)") end
	return ""
end

local function sellToLabel(sellTo)
	if sellTo == "vendor" then return "Vendor sell" end
	if sellTo == "disenchant" then return "Disenchant value" end
	if sellTo == "mixed" then return "Mixed (AH / Vendor / DE)" end
	if ns.db and ns.db.ahCut then
		return ns.db.subtractExpectedDeposit and "Auction House (after fees)" or "Auction House (after 5% cut)"
	end
	return "Auction House"
end

local function outputValueSubtitle(sellTo)
	local s = sellTo or {}
	local hasVendor, hasDE, hasAH = s.vendor == true, s.disenchant == true, s.ah == true
	if s.mixed then return "AH net, vendor & DE" end
	if hasVendor and not hasAH and not hasDE then return "vendor sell price" end
	if hasDE and not hasAH and not hasVendor then return "disenchant value" end
	if hasVendor or hasDE then
		local parts = {}
		if hasAH then parts[#parts + 1] = (ns.db and ns.db.ahCut) and "AH net" or "AH" end
		if hasVendor then parts[#parts + 1] = "vendor" end
		if hasDE then parts[#parts + 1] = "DE" end
		if #parts == 2 then return parts[1] .. " & " .. parts[2] end
		return parts[1] .. ", " .. parts[2] .. " & " .. parts[3]
	end
	if ns.db and ns.db.ahCut then
		return ns.db.subtractExpectedDeposit and "net after AH fees" or "net after 5% AH cut"
	end
	return "at market price"
end

local function summarizeItems(list, maxShown)
	if not list or #list == 0 then return Color("muted", "-") end
	local parts = {}
	local limit = math.min(#list, maxShown or 2)
	for i = 1, limit do
		local entry = list[i]
		parts[#parts + 1] = format("%sx %s%s", BreakUpLargeNumbers(entry.qty), itemDisplay(entry), sellToBadge(entry.sellTo))
	end
	if #list > limit then
		parts[#parts + 1] = Color("muted", format("+%d more", #list - limit))
	end
	return table.concat(parts, ", ")
end

local function activityFlowText(row)
	local outText = summarizeItems(row.outputs, 2)
	local tags = {}
	if (row.multicraft or 0) > 0 then
		tags[#tags + 1] = Color("good", format("+%s MC", BreakUpLargeNumbers(row.multicraft)))
	end
	if #(row.returned or {}) > 0 then
		local savedQty = 0
		for _, r in ipairs(row.returned) do savedQty = savedQty + (r.qty or 0) end
		if savedQty > 0 then
			tags[#tags + 1] = Color("simulated", format("Saved %s", BreakUpLargeNumbers(savedQty)))
		end
	end
	if #tags > 0 then
		return outText .. "  " .. table.concat(tags, " ")
	end
	return outText
end

---------------------------------------------------------------------------
-- Columns
---------------------------------------------------------------------------

local COLUMNS = {
	summary = {
		{ key = "name", header = "Operation", sort = function(row) return (row.name or ""):lower() end },
		{ key = "kind", header = "Type", width = 92, left = true, sort = "kind",
			text = function(row)
				if row.detail then return "" end
				return kindBadge(row.kind)
			end },
		{ key = "casts", header = "Casts", width = 66, sort = "casts",
			text = function(row)
				if row.detail then return Color("muted", BreakUpLargeNumbers(row.qty) .. "x") end
				return countText(row.casts)
			end },
		{ key = "cost", header = "Input cost", width = 112, sort = "cost",
			text = function(row)
				if row.detail then
					return row.side == "in" and Color("loss", Money(row.cost or 0)) or Color("muted", "-")
				end
				return (row.cost or 0) > 0 and Color("loss", Money(row.cost)) or Color("muted", "-")
			end },
		{ key = "value", header = "Output value", width = 112, sort = "value",
			text = function(row)
				if row.detail then
					if row.side == "out" then return Color("profit", Money(row.value or 0)) end
					if row.side == "ret" then return Color("simulated", Money(row.value or 0)) end
					return Color("muted", "-")
				end
				return (row.value or 0) > 0 and Color("profit", Money(row.value)) or Color("muted", "-")
			end },
		{ key = "profit", header = "Profit / loss", width = 118, sort = "profit",
			text = function(row)
				if row.detail then
					return (row.unit or 0) > 0 and (Money(row.unit) .. Color("muted", " ea")) or Color("muted", "-")
				end
				return signedMoney(row.profit or 0)
			end },
		{ key = "roi", header = "Return", width = 76, sort = "roi",
			text = function(row)
				if row.detail then
					return row.side == "out" and Color("muted", format("%.0f%%", (row.share or 0) * 100)) or ""
				end
				return pctText(row.roi)
			end },
	},
	activity = {
		{ key = "name", header = "Operation" },
		{ key = "time", header = "Time", width = 68, left = true,
			text = function(row) return Color("muted", date("%H:%M:%S", row.t or 0)) end },
		{ key = "outputs", header = "Received", width = 270, left = true,
			text = activityFlowText },
		{ key = "cost", header = "Input cost", width = 104,
			text = function(row) return (row.cost or 0) > 0 and Color("loss", Money(row.cost)) or Color("muted", "-") end },
		{ key = "value", header = "Output value", width = 104,
			text = function(row) return (row.value or 0) > 0 and Color("profit", Money(row.value)) or Color("muted", "-") end },
		{ key = "profit", header = "Profit / loss", width = 114,
			text = function(row) return signedMoney(row.profit or 0) end },
	},
	materials = {
		{ key = "name", header = "Material" },
		{ key = "qty", header = "Quantity", width = 88,
			text = function(row) return countText(row.qty) end },
		{ key = "unit", header = "Avg each", width = 114,
			text = function(row) return plainMoney(row.unit) end },
		{ key = "total", header = "Total", width = 128,
			text = function(row)
				if row.side == "in" then return Color("loss", Money(row.cost or 0)) end
				return Color("profit", Money(row.value or 0))
			end },
		{ key = "share", header = "Share", width = 80,
			text = function(row)
				if row.side == "out" and (row.share or 0) > 0 then
					return Color("muted", format("%.0f%%", row.share * 100))
				end
				return ""
			end },
	},
}

local function columnPlaces(columns, width)
	width = math.max(width or 0, 200)
	local nameX = 4 + (tab == "summary" and (TOGGLE_SIZE + 4) or 0) + ICON_SIZE + 6
	local minFirst = 140
	local fixed = 0
	for i = 2, #columns do fixed = fixed + columns[i].width + CELL_GAP end
	local availForFixed = math.max(width - 4 - nameX - minFirst, 120)
	local scale = fixed > availForFixed and (availForFixed / fixed) or 1
	local places, right = {}, width - 4
	for i = #columns, 2, -1 do
		local w = math.max(36, math.floor(columns[i].width * scale + 0.5))
		places[i] = { x = right - w, width = w }
		right = right - w - CELL_GAP
	end
	places[1] = { x = nameX, width = math.max(40, right - nameX) }
	return places
end

local function sortSummary(rows)
	local sort = sorts.summary
	local valueOf
	for _, col in ipairs(COLUMNS.summary) do
		if col.key == sort.key then valueOf = col.sort end
	end
	local function read(row)
		if type(valueOf) == "function" then return valueOf(row) end
		return row[valueOf]
	end
	table.sort(rows, function(a, b)
		local av, bv = read(a), read(b)
		if (av == nil) ~= (bv == nil) then return av ~= nil end
		if av == bv or av == nil then
			if (a.lastAt or 0) ~= (b.lastAt or 0) then return (a.lastAt or 0) > (b.lastAt or 0) end
			return (a.name or "") < (b.name or "")
		end
		if sort.ascending then
			return av < bv
		else
			return av > bv
		end
	end)
end

---------------------------------------------------------------------------
-- Rows & tooltips
---------------------------------------------------------------------------

local function addPair(left, right)
	GameTooltip:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
end

local function addOpTooltip(row, isActivity)
	GameTooltip:SetText(row.name or "Operation")
	local sub = KIND_LABELS[row.kind] or ""
	if row.profession then sub = sub ~= "" and (sub .. " · " .. row.profession) or row.profession end
	if sub ~= "" then GameTooltip:AddLine(sub, 0.7, 0.7, 0.7) end
	GameTooltip:AddLine(" ")
	if isActivity then
		addPair("Time", date("%H:%M:%S", row.t or 0))
	else
		addPair("Casts", BreakUpLargeNumbers(row.casts or 0))
	end
	addPair("Input cost", (row.cost or 0) > 0 and Color("loss", Money(row.cost)) or Color("muted", "0"))
	addPair("Output value", (row.value or 0) > 0 and Color("profit", Money(row.value)) or Color("muted", "0"))
	addPair("Net profit / loss", signedMoney(row.profit or 0))
	local roi = (row.cost or 0) > 0 and ((row.profit or 0) / row.cost) or nil
	if roi then addPair("Return", pctText(roi)) end

	if #(row.inputs or {}) > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Consumed", 1, 0.82, 0)
		for _, inp in ipairs(row.inputs) do
			addPair(format("%sx %s", BreakUpLargeNumbers(inp.qty), itemDisplay(inp)), Money(inp.cost or 0))
		end
	end
	if #(row.outputs or {}) > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Received", 1, 0.82, 0)
		for _, out in ipairs(row.outputs) do
			addPair(format("%sx %s%s", BreakUpLargeNumbers(out.qty), itemDisplay(out), sellToBadge(out.sellTo)),
				Money(out.value or 0))
		end
	end
	if #(row.returned or {}) > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Saved by Resourcefulness", 0.4, 0.8, 1)
		for _, ret in ipairs(row.returned) do
			addPair(format("%sx %s", BreakUpLargeNumbers(ret.qty), itemDisplay(ret)),
				(ret.value or 0) > 0 and Money(ret.value) or "")
		end
	end
	if not isActivity and row.key then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(expanded[row.key] and "Click: hide breakdown" or "Click: show consumed & received items", 0.6, 0.6, 0.6)
	end
end

local function showRowTooltip(button)
	local row = button.row
	if not row or row.heading then return end
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	if row.detail or tab == "materials" then
		if row.itemID then
			GameTooltip:SetItemByID(row.itemID)
		else
			GameTooltip:SetText(row.name or "Item")
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("This session", 1, 0.82, 0)
		local label = row.side == "in" and "Consumed" or (row.side == "ret" and "Saved by Resourcefulness" or "Received")
		addPair(label, BreakUpLargeNumbers(row.qty or 0))
		if (row.unit or 0) > 0 then addPair("Avg unit price", Money(row.unit)) end
		if row.side == "in" then
			addPair("Total input cost", Color("loss", Money(row.cost or 0)))
		elseif row.side == "ret" then
			addPair("Value saved", Color("simulated", Money(row.value or 0)))
		else
			addPair("Total output value", Color("profit", Money(row.value or 0)))
			if row.sellTo then addPair("Valued at", sellToLabel(row.sellTo)) end
			if (row.share or 0) > 0 then addPair("Share of value", format("%.0f%%", row.share * 100)) end
		end
	elseif tab == "activity" then
		addOpTooltip(row, true)
	else
		addOpTooltip(row, false)
	end
	GameTooltip:Show()
end

local function onRowClick(button)
	local row = button.row
	if tab ~= "summary" or not (row and row.key) then return end
	expanded[row.key] = not expanded[row.key] or nil
	GameTooltip:Hide()
	SessionLogWindow.Render()
end

local function createRow(button)
	button.cells = {}
	local highlight = button:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	highlight:SetColorTexture(1, 1, 1, 0.08)
	button.toggle = button:CreateTexture(nil, "ARTWORK")
	button.toggle:SetSize(TOGGLE_SIZE, TOGGLE_SIZE)
	button.toggle:SetPoint("LEFT", 4, 0)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetSize(ICON_SIZE, ICON_SIZE)
	button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.stripe = button:CreateTexture(nil, "BACKGROUND")
	button.stripe:SetAllPoints()
	button.stripe:SetColorTexture(1, 1, 1, 0.035)
	button.shade = button:CreateTexture(nil, "BACKGROUND")
	button.shade:SetAllPoints()
	button.shade:SetColorTexture(0, 0, 0, 0.32)
	button.rule = button:CreateTexture(nil, "ARTWORK")
	button.rule:SetHeight(1)
	button.rule:SetPoint("BOTTOMLEFT", 4, 1)
	button.rule:SetPoint("BOTTOMRIGHT", -4, 1)
	button.rule:SetColorTexture(1, 0.82, 0, 0.3)
	button:SetScript("OnEnter", showRowTooltip)
	button:SetScript("OnLeave", GameTooltip_Hide)
	button:RegisterForClicks("LeftButtonUp")
	button:SetScript("OnClick", onRowClick)
end

local function cellOf(button, index)
	local cell = button.cells[index]
	if not cell then
		cell = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		cell:SetWordWrap(false)
		button.cells[index] = cell
	end
	return cell
end

local function validIcon(tex)
	return (tex and tex ~= 0 and tex ~= "") and tex or nil
end

local function iconOfRow(row)
	if row.heading then return nil end
	if row.itemID then return validIcon(C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(row.itemID)) end
	local direct = validIcon(row.icon)
	if direct then return direct end
	if row.primaryInputID then
		local tex = validIcon(C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(row.primaryInputID))
		if tex then return tex end
	end
	if row.outputs then
		local firstOut = row.outputs[1]
		if not firstOut then
			for _, out in pairs(row.outputs) do firstOut = out; break end
		end
		if firstOut and firstOut.itemID then
			local tex = validIcon(C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(firstOut.itemID))
			if tex then return tex end
		end
	end
	if row.recipeID and row.recipeID > 0 and C_Spell and C_Spell.GetSpellTexture then
		return validIcon(C_Spell.GetSpellTexture(row.recipeID))
	end
	return nil
end

local function drawRow(button, row)
	if not button.cells then createRow(button) end
	button.row = row
	local columns = COLUMNS[tab]
	local places = columnPlaces(columns, scrollBox:GetWidth())
	for i, cell in ipairs(button.cells) do cell:SetShown(i <= #columns) end
	for i, column in ipairs(columns) do
		local cell = cellOf(button, i)
		cell:Show()
		cell:ClearAllPoints()
		cell:SetPoint("LEFT", button, "LEFT", places[i].x, 0)
		cell:SetWidth(places[i].width)
		cell:SetJustifyH((i == 1 or column.left) and "LEFT" or "RIGHT")
		if row.heading then
			cell:SetText("")
		elseif i > 1 then
			cell:SetText(column.text(row))
		end
	end

	local opens = tab == "summary" and row.key ~= nil
	button.stripe:SetShown(row.stripe == true)
	button.shade:SetShown(row.detail == true)
	button.rule:SetShown(row.heading ~= nil)
	button.toggle:SetShown(opens)
	if opens then button.toggle:SetTexture(expanded[row.key] and MINUS or PLUS) end

	local iconTex = iconOfRow(row)
	button.icon:SetShown(iconTex ~= nil)
	if iconTex then
		button.icon:ClearAllPoints()
		button.icon:SetPoint("LEFT", button, "LEFT", places[1].x - ICON_SIZE - 6, 0)
		button.icon:SetTexture(iconTex)
	end

	local first = button.cells[1]
	if row.heading then
		first:ClearAllPoints()
		first:SetPoint("LEFT", button, "LEFT", 4, 0)
		first:SetWidth(places[1].x + places[1].width - 4)
		first:SetText(Color("heading", row.heading))
	elseif row.detail then
		local tag = row.side == "in" and Color("loss", "Consumed")
			or (row.side == "ret" and Color("simulated", "Saved") or Color("profit", "Received"))
		local badge = row.side == "out" and sellToBadge(row.sellTo) or ""
		first:SetText(tag .. "   " .. itemDisplay(row) .. badge)
	elseif tab == "materials" then
		local badge = row.side == "out" and sellToBadge(row.sellTo) or ""
		first:SetText(itemDisplay(row) .. badge)
	else
		first:SetText(row.name or "Operation")
	end
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function createHeader()
	local header = CreateFrame("Button", nil, frame)
	header.text = header:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	header.text:SetAllPoints()
	header.arrow = ns.UI.CreateSortArrow(header)
	header:SetScript("OnClick", function(self)
		local current = sorts[tab]
		if not (current and self.sortKey) then return end
		if current.key == self.sortKey then
			current.ascending = not current.ascending
		else
			current.key, current.ascending = self.sortKey, false
		end
		SessionLogWindow.Render()
	end)
	return header
end

local function drawHeaders()
	local columns = COLUMNS[tab]
	local places = columnPlaces(columns, scrollBox:GetWidth())
	for _, header in ipairs(headers) do header:Hide() end
	local sort = sorts[tab]
	for i, column in ipairs(columns) do
		local header = headers[i]
		if not header then
			header = createHeader()
			headers[i] = header
		end
		local left = i == 1 or column.left
		header:ClearAllPoints()
		header:SetPoint("BOTTOMLEFT", scrollBox, "TOPLEFT", places[i].x, 0)
		header:SetSize(places[i].width, HEADER_HEIGHT)
		header.sortKey = (sort and column.sort) and column.key or nil
		header.text:SetJustifyH(left and "LEFT" or "RIGHT")
		local sorted = sort and sort.key == column.key
		header.text:SetText(sorted and Color("heading", column.header) or column.header)
		header.arrow:SetShown(sorted == true)
		if sorted then
			ns.UI.PositionSortArrow(header.arrow, sort.ascending, header, header.text:GetStringWidth(), left)
		end
		header:Show()
	end
end

local function setTile(index, title, value, sub)
	local tile = tiles[index]
	tile.name:SetText(title)
	tile.value:SetText(value)
	tile.sub:SetText(Color("muted", sub))
end

local function withExpandedSummary(groups)
	local rows = {}
	for _, group in ipairs(groups) do
		rows[#rows + 1] = group
		if expanded[group.key] then
			for _, inp in ipairs(group.inputs or {}) do
				rows[#rows + 1] = {
					detail = true,
					side = "in",
					itemID = inp.itemID,
					name = inp.name,
					qty = inp.qty,
					unit = inp.unit,
					cost = inp.cost,
				}
			end
			for _, out in ipairs(group.outputs or {}) do
				rows[#rows + 1] = {
					detail = true,
					side = "out",
					itemID = out.itemID,
					rank = out.rank,
					name = out.name,
					qty = out.qty,
					unit = out.unit,
					value = out.value,
					sellTo = out.sellTo,
					share = out.share,
				}
			end
			for _, ret in ipairs(group.returned or {}) do
				rows[#rows + 1] = {
					detail = true,
					side = "ret",
					itemID = ret.itemID,
					name = ret.name,
					qty = ret.qty,
					unit = ret.unit or (ret.qty > 0 and ((ret.value or 0) / ret.qty) or 0),
					value = ret.value or 0,
				}
			end
		end
	end
	return rows
end

function SessionLogWindow.Render()
	refreshQueued = false
	if not (frame and frame:IsShown() and ns.SessionLog) then return end

	PanelTemplates_SetTab(frame, tIndexOf(TAB_KEYS, tab))
	for _, button in ipairs(frame.Tabs) do PanelTemplates_TabResize(button, TAB_PADDING) end

	local search = searchBox and searchBox:GetText() or ""
	local groups, totals = ns.SessionLog.Summary(kindFilter, search)

	setTile(1, "Operations", countText(totals.casts),
		format("%s unique %s", BreakUpLargeNumbers(totals.ops), totals.ops == 1 and "recipe" or "recipes"))
	setTile(2, "Input cost", totals.cost > 0 and Color("loss", Money(totals.cost)) or Color("muted", "-"),
		"consumed materials")
	setTile(3, "Output value", totals.value > 0 and Color("profit", Money(totals.value)) or Color("muted", "-"),
		outputValueSubtitle(totals.sellTo))
	setTile(4, "Net profit / loss", totals.casts > 0 and signedMoney(totals.profit) or Color("muted", "-"),
		totals.roi and format("Return: %+.0f%%", totals.roi * 100) or "output value minus cost")

	local rows = {}
	if tab == "summary" then
		sortSummary(groups)
		rows = withExpandedSummary(groups)
	elseif tab == "activity" then
		rows = ns.SessionLog.Activity(kindFilter, search)
	else
		local inList, outList = ns.SessionLog.MaterialTotals(kindFilter, search)
		if #inList > 0 then
			rows[#rows + 1] = { heading = format("Consumed materials (%s)", Money(totals.cost)) }
			for _, inp in ipairs(inList) do
				rows[#rows + 1] = {
					side = "in",
					itemID = inp.itemID,
					name = inp.name,
					qty = inp.qty,
					unit = inp.unit,
					cost = inp.cost,
				}
			end
		end
		if #outList > 0 then
			rows[#rows + 1] = { heading = format("Received outputs (%s)", Money(totals.value)) }
			for _, out in ipairs(outList) do
				rows[#rows + 1] = {
					side = "out",
					itemID = out.itemID,
					rank = out.rank,
					name = out.name,
					qty = out.qty,
					unit = out.unit,
					value = out.value,
					sellTo = out.sellTo,
					share = out.share,
				}
			end
		end
	end

	local hasAny = ns.SessionLog.TotalCasts() > 0
	empty:SetText(hasAny and NO_MATCH or NO_SESSION)
	empty:SetShown(#rows == 0)

	local striped = 0
	for _, row in ipairs(rows) do
		if row.heading or row.detail then
			row.stripe = false
		else
			striped = striped + 1
			row.stripe = striped % 2 == 0
		end
	end
	scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	drawHeaders()
	footer:SetText(Color("muted", format("Prices: %s · Survives /reload, resets on new login", ns.Prices.SourceLabel())))
	if kindDropdown then kindDropdown:GenerateMenu() end
end

local function renderWhenIdle()
	if IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") or (Menu and Menu.GetManager and Menu.GetManager():GetOpenMenu()) then
		C_Timer.After(REFRESH_DELAY, renderWhenIdle)
		return
	end
	SessionLogWindow.Render()
end

local function refresh()
	if refreshQueued or not (frame and frame:IsShown()) then return end
	refreshQueued = true
	C_Timer.After(REFRESH_DELAY, renderWhenIdle)
end

---------------------------------------------------------------------------
-- Window construction
---------------------------------------------------------------------------

local function addBox(region)
	local back = region:CreateTexture(nil, "BACKGROUND")
	back:SetAllPoints()
	back:SetColorTexture(0, 0, 0, 0.45)
	local edge = region:CreateTexture(nil, "ARTWORK")
	edge:SetHeight(2)
	edge:SetPoint("TOPLEFT")
	edge:SetPoint("TOPRIGHT")
	edge:SetColorTexture(1, 0.82, 0, 0.5)
end

local function kindMenu(_, root)
	for _, opt in ipairs(KIND_OPTIONS) do
		root:CreateRadio(opt[2], function() return kindFilter == opt[1] end, function()
			kindFilter = opt[1]
			SessionLogWindow.Render()
		end)
	end
end

local function clampSize(w, h)
	w = math.max(MIN_WIDTH, math.min(MAX_WIDTH, math.floor((tonumber(w) or WIDTH) + 0.5)))
	h = math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, math.floor((tonumber(h) or HEIGHT) + 0.5)))
	return w, h
end

local function saveLayout()
	if not (frame and ns.db) then return end
	local w, h = clampSize(frame:GetWidth(), frame:GetHeight())
	local point, _, relPoint, x, y = frame:GetPoint(1)
	ns.db.sessionLogWindow = {
		w = w,
		h = h,
		point = type(point) == "string" and point or "CENTER",
		rel = type(relPoint) == "string" and relPoint or "CENTER",
		x = type(x) == "number" and x or 0,
		y = type(y) == "number" and y or 0,
	}
end

local function layoutTiles()
	if not frame then return end
	local w = frame:GetWidth() or WIDTH
	local tileWidth = math.max(60, (w - 2 * SIDE - 3 * TILE_GAP) / 4)
	for index = 1, 4 do
		local tile = tiles[index]
		if tile then
			tile:ClearAllPoints()
			tile:SetSize(tileWidth, TILE_HEIGHT)
			tile:SetPoint("TOPLEFT", SIDE + (index - 1) * (tileWidth + TILE_GAP), -TILES_TOP)
		end
	end
end

local function applyLayout()
	if not frame then return end
	local saved = ns.db and ns.db.sessionLogWindow
	local w, h = clampSize(saved and saved.w, saved and saved.h)
	frame:SetSize(w, h)
	frame:ClearAllPoints()
	if saved and type(saved.point) == "string" and type(saved.x) == "number" and type(saved.y) == "number" then
		frame:SetPoint(saved.point, UIParent, saved.rel or saved.point, saved.x, saved.y)
	else
		frame:SetPoint("CENTER")
	end
	layoutTiles()
	if empty then empty:SetWidth(math.max(200, w - 160)) end
end

local function create()
	frame = ns.UI.CreateWindow("CraftonomicsSessionLog", "Craft Session Log", WIDTH, HEIGHT, {
		minWidth = MIN_WIDTH, minHeight = MIN_HEIGHT, maxWidth = MAX_WIDTH, maxHeight = MAX_HEIGHT,
		onDragStop = function(self)
			self:StopMovingOrSizing()
			saveLayout()
		end,
	})
	frame.Inset:ClearAllPoints()
	frame.Inset:SetPoint("TOPLEFT", SIDE - 4, -INSET_TOP)
	frame.Inset:SetPoint("BOTTOMRIGHT", -(SIDE - 4), 32)

	searchBox = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
	if ns.UI and ns.UI.RegisterSearchBox then ns.UI.RegisterSearchBox(searchBox) end
	searchBox:SetSize(220, 20)
	searchBox:SetPoint("TOPLEFT", SIDE + 6, -(FILTERS_TOP + 2))
	searchBox:SetAutoFocus(false)
	searchBox:SetFontObject("GameFontHighlight")
	if searchBox.Instructions then searchBox.Instructions:SetFontObject("GameFontDisable") end
	searchBox:HookScript("OnTextChanged", refresh)

	kindDropdown = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
	kindDropdown:SetWidth(160)
	kindDropdown:SetPoint("TOPRIGHT", -SIDE, -FILTERS_TOP)
	kindDropdown:SetupMenu(kindMenu)

	-- Summary tiles (4 across the full width).
	for index = 1, 4 do
		local tile = CreateFrame("Frame", nil, frame)
		addBox(tile)
		tile.name = tile:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		tile.name:SetPoint("TOPLEFT", 10, -6)
		tile.value = tile:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		tile.value:SetPoint("TOPLEFT", 10, -22)
		tile.value:SetPoint("RIGHT", -6, 0)
		tile.value:SetJustifyH("LEFT")
		tile.value:SetWordWrap(false)
		tile.value:SetTextColor(1, 1, 1)
		tile.sub = tile:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		tile.sub:SetPoint("BOTTOMLEFT", 10, 5)
		tile.sub:SetPoint("RIGHT", -6, 0)
		tile.sub:SetJustifyH("LEFT")
		tile.sub:SetWordWrap(false)
		tiles[index] = tile
	end
	layoutTiles()

	-- Bottom view tabs.
	for index, label in ipairs(TAB_LABELS) do
		local button = CreateFrame("Button", nil, frame, "PanelTabButtonTemplate")
		button:SetID(index)
		button:SetText(label)
		button:SetNormalFontObject("GameFontNormal")
		button:SetHighlightFontObject("GameFontHighlight")
		button:SetDisabledFontObject("GameFontHighlight")
		button:SetScript("OnClick", function()
			tab = TAB_KEYS[index]
			SessionLogWindow.Render()
		end)
		PanelTemplates_TabResize(button, TAB_PADDING)
	end
	frame.Tabs[1]:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 12, 2)
	PanelTemplates_SetNumTabs(frame, #TAB_LABELS)

	scrollBox = ns.UI.CreateScrollList(
		frame, ROW_HEIGHT, drawRow, frame.Inset, INSET_PAD + HEADER_HEIGHT, INSET_PAD, INSET_PAD, SCROLLBAR_ROOM)

	headerBar = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
	headerBar:SetPoint("BOTTOMLEFT", scrollBox, "TOPLEFT", 0, 0)
	headerBar:SetPoint("BOTTOMRIGHT", scrollBox, "TOPRIGHT", 0, 0)
	headerBar:SetHeight(HEADER_HEIGHT)
	headerBar:SetColorTexture(0, 0, 0, 0.5)

	empty = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	empty:SetPoint("CENTER", scrollBox, "CENTER")
	empty:SetWidth(WIDTH - 160)
	empty:SetText(NO_SESSION)

	local resetBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	resetBtn:SetText("Reset session")
	resetBtn:SetSize(resetBtn:GetFontString():GetUnboundedStringWidth() + 24, 22)
	resetBtn:SetPoint("BOTTOMRIGHT", -22, 6)
	resetBtn:SetScript("OnClick", function()
		if ns.Results and ns.Results.ConfirmResetSession then
			ns.Results.ConfirmResetSession()
		elseif ns.SessionLog then
			ns.SessionLog.Reset()
		end
	end)

	local ledgerBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	ledgerBtn:SetText("Open Ledger")
	ledgerBtn:SetSize(ledgerBtn:GetFontString():GetUnboundedStringWidth() + 24, 22)
	ledgerBtn:SetPoint("RIGHT", resetBtn, "LEFT", -6, 0)
	ledgerBtn:SetScript("OnClick", function()
		if ns.LedgerWindow then ns.LedgerWindow.Show() end
	end)

	footer = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	footer:SetPoint("BOTTOMLEFT", SIDE + 4, 10)
	footer:SetPoint("RIGHT", ledgerBtn, "LEFT", -8, 0)
	footer:SetJustifyH("LEFT")
	footer:SetWordWrap(false)

	local grip = CreateFrame("Button", nil, frame)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -3, 3)
	grip:SetNormalTexture(RESIZE_UP)
	grip:SetHighlightTexture(RESIZE_HIGHLIGHT)
	grip:SetPushedTexture(RESIZE_DOWN)
	grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
	grip:SetScript("OnMouseUp", function()
		frame:StopMovingOrSizing()
		saveLayout()
		SessionLogWindow.Render()
	end)

	frame:SetScript("OnSizeChanged", function(self)
		layoutTiles()
		if empty then empty:SetWidth(math.max(200, (self:GetWidth() or WIDTH) - 160)) end
		if frame:IsShown() then
			drawHeaders()
			if scrollBox and scrollBox.ForEachFrame then
				scrollBox:ForEachFrame(function(btn)
					if btn.row then drawRow(btn, btn.row) end
				end)
			end
		end
	end)
	frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	frame:SetScript("OnEvent", refresh)
	frame:SetScript("OnHide", function() GameTooltip:Hide() end)

	if ns.SessionLog and ns.SessionLog.Watch then
		ns.SessionLog.Watch(refresh)
	end
end

function SessionLogWindow.Show(filter)
	if not frame then create() end
	applyLayout()
	if filter ~= nil then
		kindFilter = filter ~= "all" and filter or nil
	end
	frame:Show()
	SessionLogWindow.Render()
end

function SessionLogWindow.ResetLayout()
	if ns.db then ns.db.sessionLogWindow = nil end
	if frame then
		applyLayout()
		if frame:IsShown() then SessionLogWindow.Render() end
	end
end

function SessionLogWindow.Toggle()
	if frame and frame:IsShown() then
		frame:Hide()
	else
		SessionLogWindow.Show()
	end
end

function SessionLogWindow.Refresh()
	refresh()
end
