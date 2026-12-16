-- Craftonomics: turning numbers and items into panel text.
local _, ns = ...

local Format = {}
ns.Format = Format

local format = string.format

local function icon(texture)
	return texture and format("|T%s:%d|t ", texture, ns.Layout.ICON_SIZE) or ""
end

-- Copper as gold/silver/copper text, rounded to the coin chosen in the options.
-- Amounts smaller than that coin keep the next one down, so they never show as zero.
function Format.Money(copper)
	copper = math.floor(copper + 0.5)
	local amount = math.abs(copper)
	local unit
	if ns.QUALITY_CRAFTING then
		local precision = ns.db.precision
		unit = (precision == "gold" and amount >= 10000 and 10000) or (precision ~= "copper" and amount >= 100 and 100)
	else
		-- WoW Forever's prices are small, so always the two biggest coins: 4g 12s, or 1s 4c.
		unit = amount >= 10000 and 100 or nil
	end
	if unit then amount = math.floor(amount / unit + 0.5) * unit end
	local text = GetMoneyString(amount, true)
	return copper < 0 and ("-" .. text) or text
end

-- Exact gold/silver/copper with no coin rounding (used by AH Buy/Sell/Auctions and tooltips).
function Format.ExactMoney(copper)
	copper = math.floor((copper or 0) + 0.5)
	local text = GetMoneyString(math.abs(copper), true)
	return copper < 0 and ("-" .. text) or text
end

-- Signed profit/loss formatted with Format.Money and colored green/red.
function Format.SignedMoney(amount)
	return ns.Color(ns.AmountColor(amount), (amount > 0 and "+" or "") .. Format.Money(amount))
end

-- Whole-gold daily figure ("+1,250g") from 1g up, falling back to SignedMoney under 1g.
function Format.DailyMoney(amount)
	local gold = math.floor(math.abs(amount) / 10000 + 0.5)
	if gold < 1 then return Format.SignedMoney(amount) end
	return ns.Color(ns.AmountColor(amount), (amount > 0 and "+" or "-") .. GetMoneyString(gold * 10000, true))
end

-- The colors a sale rate runs through: red at 0%, yellow at 50%, green at 100%.
local RATE_LOW, RATE_MID, RATE_HIGH = { 1, 0.27, 0.27 }, { 1, 0.82, 0 }, { 0.2, 1, 0.2 }

-- TSM's sale rate (0.42 for 42%) as "42%", colored from red for one that
-- hardly sells to green for one that always does.
function Format.SaleRate(rate)
	local share = math.min(math.max(rate, 0), 1)
	local from, to, part = RATE_LOW, RATE_MID, share * 2
	if share > 0.5 then from, to, part = RATE_MID, RATE_HIGH, share * 2 - 1 end
	local function mix(index) return math.floor((from[index] + (to[index] - from[index]) * part) * 255 + 0.5) end
	return format("|cff%02x%02x%02x%.0f%%|r", mix(1), mix(2), mix(3), rate * 100)
end

-- TSM's trend (-20 for 20% below the historical price, see Prices.Trend) as
-- "-20%" in red, or "+14%" in green from zero up: TSM's own colors, with a sign
-- where TSM draws an arrow.
function Format.Trend(trend)
	if trend < 0 then return ns.Color("loss", format("%.0f%%", trend)) end
	return ns.Color("profit", format("%s%.0f%%", trend > 0 and "+" or "", trend))
end

-- A craft's return: its profit as a share of what its materials cost (0.25 when
-- 100g of materials make 25g). Nil when the materials cost nothing, or there's no
-- profit to go on.
function Format.ReturnShare(profit, cost)
	if not (profit and cost and cost > 0) then return end
	return profit / cost
end

-- A return (see Format.ReturnShare) as "+25%" in the profit color, or "-5%" in the
-- loss color.
function Format.Return(share)
	local percent = math.floor(math.abs(share) * 100 + 0.5)
	local sign = percent == 0 and "" or (share > 0 and "+" or "-")
	return ns.Color(ns.AmountColor(share), sign .. BreakUpLargeNumbers(percent) .. "%")
end

-- How many of an item sell in a day: "1,240" from a hundred up, "3.4" below, and
-- "<0.1" for hardly any.
function Format.SoldPerDay(sold)
	if sold >= 100 then return BreakUpLargeNumbers(math.floor(sold + 0.5)) end
	return sold < 0.05 and "<0.1" or format("%.1f", sold)
end

-- How far the lowest auction can be from the market value and still count as
-- about the same, in percent.
local EVEN_PERCENT = 3

-- The lowest auction against the market value (-18 for 18% below it, see
-- Prices.LowestVsMarket) as "Cheap -18%" in green when it's well below,
-- "Expensive +12%" in light blue when it's well above, or "Even +2%" in white in
-- between.
function Format.LowestVsMarket(percent)
	local signed = format("%s%.0f%%", percent > 0 and "+" or "", percent)
	if percent <= -EVEN_PERCENT then return ns.Color("cheap", "Cheap " .. signed) end
	if percent >= EVEN_PERCENT then return ns.Color("expensive", "Expensive " .. signed) end
	return "Even " .. signed
end

-- Compact percentage for "vs Mkt" (table columns & Market details): light blue
-- when well above market (matching Format.LowestVsMarket's Expensive), green
-- when well below market (Cheap), and white in between.
function Format.VsMarket(percent)
	local signed = format("%s%.0f%%", percent > 0 and "+" or "", percent)
	if percent >= 10 then return ns.Color("expensive", signed) end
	if percent <= -10 then return ns.Color("cheap", signed) end
	return signed
end

-- Crafting profit against craft cost (+27 for 27% profit over crafting cost)
-- as "Craft +27%" in green when crafting profits, "Buy -21%" in light blue
-- when crafting loses gold, or "Even +1%" in white in between.
function Format.CraftVsAH(percent)
	local signed = format("%s%.0f%%", percent > 0 and "+" or "", percent)
	if percent >= EVEN_PERCENT then return ns.Color("cheap", "Craft " .. signed) end
	if percent <= -EVEN_PERCENT then return ns.Color("expensive", "Buy " .. signed) end
	return "Even " .. signed
end

-- `text` in the color of the item's rarity (green, blue, purple...), or as it is
-- while the game hasn't loaded the item.
function Format.RarityColored(itemID, text)
	local rarity = itemID and C_Item.GetItemQualityByID(itemID)
	local hex = rarity and select(4, C_Item.GetItemQualityColor(rarity))
	return hex and ("|c" .. hex .. text .. "|r") or text
end

-- An item's name, or nil while the game hasn't loaded it. Both of the game's ways
-- to read it are tried, as either can have it first.
function Format.ItemName(itemID)
	local name = C_Item.GetItemNameByID(itemID) or C_Item.GetItemInfo(itemID)
	return name
end

-- "3x [icon] Name [quality]", the name in its rarity's color. Asks the game to
-- load names it hasn't seen yet; the panel redraws when they arrive.
function Format.Item(itemID, qty)
	local name = Format.ItemName(itemID)
	if name then
		name = Format.RarityColored(itemID, name)
	else
		C_Item.RequestLoadItemDataByID(itemID)
		name = "Loading..."
	end
	local quality = ns.Blizzard.ReagentQualityMarkup(itemID)
	return format("%dx %s%s%s", qty, icon(C_Item.GetItemIconByID(itemID)), name, quality and (" " .. quality) or "")
end

-- As Format.Item, for anything that can be auctioned: a caged battle pet goes by
-- its link, since its item is only the cage.
function Format.Sellable(itemID, link, qty)
	if itemID == ns.PET_CAGE_ITEM and link then return format("%dx %s", qty, link) end
	return Format.Item(itemID, qty)
end

-- "30x [icon] Artisan's Moxie".
function Format.Currency(currencyInfo, qty)
	return format("%dx %s%s", qty, icon(currencyInfo.iconFileID), currencyInfo.name or "?")
end
