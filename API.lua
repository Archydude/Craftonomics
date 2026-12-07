-- Craftonomics: prices other addons can ask for (Hoard Value uses them).
-- CraftonomicsAPI.GetAuctionPrice(link) gives what one of an item sells for on
-- the auction house, in copper, the way Craftonomics prices crafted items: by its
-- Price addon option, so from TSM, TSM prices saved for alts, Auctionator or its
-- own scan of the auction house.
local _, ns = ...

local API = { VERSION = 2 }
CraftonomicsAPI = API
ns.API = API

local priceCallbacks = {}

-- The price in copper and where it came from ("tsm", "saved", "auctionator" or
-- "own"), or nil when nobody knows it, and before Craftonomics' settings have loaded.
function API.GetAuctionPrice(link)
	if not ns.db or type(link) ~= "string" then return end
	local ok, value, from = pcall(ns.Prices.SaleFrom, link, (C_Item.GetItemInfoInstant(link)))
	if ok and type(value) == "number" and value > 0 then return value, from end
end

-- Active price source label for external addons (compact form when `compact` is true).
function API.GetSourceLabel(compact)
	if not ns.db then return end
	local fn = compact and ns.Prices.CompactSourceLabel or ns.Prices.SourceLabel
	if not fn then return end
	local ok, label = pcall(fn)
	if ok and type(label) == "string" and label ~= "" then return label end
end

-- Calls `fn()` whenever Craftonomics' prices or price settings change.
function API.RegisterPriceCallback(fn)
	if type(fn) ~= "function" then return end
	for _, existing in ipairs(priceCallbacks) do
		if existing == fn then return end
	end
	priceCallbacks[#priceCallbacks + 1] = fn
end

function API.NotifyPricesChanged()
	for _, fn in ipairs(priceCallbacks) do pcall(fn) end
end
