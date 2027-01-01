# Craftonomics: CurseForge upload sheet

What to type into each CurseForge field, ready to copy and paste. The steps for a first upload and for releasing an update are in [UPLOADING.md](../UPLOADING.md).

Update this sheet with every release: the zips, the display name and the changelog, and rewrite the description so it covers everything in the new version. The release script won't publish until the zips, display name and changelog name the new version.

The project was called Craft Profit up to 4.8. Its CurseForge address is `curseforge.com/wow/addons/craftonomics` since 2026-11-18; the old one, ending in `craft-profit`, redirects to it.

## A. Project form

**Project name**
```
Craftonomics
```

**Summary**
```
Profit or loss on every craft, which recipes are worth making, and an auction house side tab with Shopping, Sell, My auctions, and Sniper. Works alone or with TSM and Auctionator, on Retail and WoW Forever. Formerly Craft Profit.
```

**Main category:** `Professions`
**Additional categories:** `Auction & Economy`

**License:** `MIT License`

**Logo / avatar:** `Craftonomics\images\logo-v3.png`

**Description** (paste everything between the lines)

---
```markdown
## Is this craft worth it?

Craftonomics answers in gold: **profit or loss?** A panel next to your profession window prices every craft and crafting order on **Retail** and **WoW Forever**.

- **Expected profit** with procs, **return**, and **break-even price**
- **My crafts & All recipes**: resizable tabbed window (`12pt`–`20pt`) for **My crafts** (per-profession including **First Aid**, **All my professions**, or **All characters**) and **All recipes** (uncapped columns + **trend heatmap**), with **Min Net Profit**, **Sale Rate**, and **Sell to** filters, **Profit/s**, **Gold/day**, **Sells/day**, Shift-click search, and one-click **Search AH**
- **Recipe list metrics**: profit, **Profit/sec**, craft cost, or skill-up cost on every recipe with AH/Vendor/DE icons and **Sale Rate**, **Return**, **`vs Mkt`**, and **Sell to** filters
- **Ledger & Craft Session Log**: crafted profit, owned **Cost each**, posted auctions, Retail **Processing** (Shattering, Prospecting, Milling, Crushing, Unraveling, Thaumaturgy), **Sales** charts, and live **Craft Session Log** (Summary, Activity, Materials)
- **Auction house side tab, Sniper, Transmog & Offline AH**: logo side tab on Blizzard's AH with **Shopping** (permanent Account/Character lists, live search, **`vs Mkt`**, recipe profit bar, inline **Buy** with auto-advance), **Sell**, **My auctions** (undercuts + **Yours**/**Other** postings ladder), **Sniper** (deals & **Collector mode** uncollected transmog scanning with Ctrl-click 3D character preview), and **Prices**, plus an **Offline Auction House** (`/crafto ah`) to browse cached realm prices and transmog from anywhere
- **Works alone or with addons**: 60-day scan & mailbox sale rate, **TSM**, **Auctionator**, or **freshest** prices
- **Patron orders**: order profits, knowledge & learned bag values, and one-click shopping/crafting

### Crafts, orders, and Best crafts
Sale price minus AH cut, optional **expected deposit**, and materials — with **Recommended** AH/Vendor/DE disposal — plus **break-even**, **concentration strategy**, **disenchant value**, and **Craft**/**Max** buttons. **Craft Queue** tracks planned crafts, readiness, live AH scanning, row **Search AH**, and queue shopping.

### All recipes & Auction house
**All recipes** adds **Sale Each**, **Station**, **Profit/s**, **Return**, **Gold/day**, **Exp. Deposit**, **Trend**, **Listed**, and a **trend heatmap**. In options, pick defaults for **Open auction house on**, **Shopping list**, **Sell tab** bag right-clicks, and **Price scans** while keeping Craftonomics' side tab one click away.

### WoW Forever
**Unlearned** filter inside the profession window, **skill-up** cost (with **Working Overtime**), **bank** materials, **Craft myself** / **Cheapest way** chains, optional **Waylaid Crate** fill tooltips, and 15%-cut Neutral AH isolation.

### Item tooltips
Vendor, auction, **disenchant**, **market value**, **craft cost**, **your average craft cost**, **Craft vs AH**, **AH deposit**, **sale rate & sold/day**, **trend**, **cheap**/**expensive**, **best craft**, and **recipe profit**.

### Good to know
**TSM prices for alts** without loading TSM. **Hoard Value** reads Craftonomics' prices. Type **/crafto** for options.

This addon was made with AI.

**Feedback, suggestions, and bug reports are welcome** in the comments or by sending me a message on Discord.
```
---

**Source link:** `https://github.com/Archydude/Craftonomics`
**Issues link:** `https://github.com/Archydude/Craftonomics/issues`

## B. Upload File form

**File:** `dist\Craftonomics-6.7.0.zip` (Retail `12.1.7`, WoW Forever `1.60.1`)

**Display name**
```
Craftonomics 6.7.0
```

**Release type:** `Release`

**Changelog** (paste only the newest part; paste older parts too if they never went up)
```markdown
6.7.0
- **Separate Legacy Crafting Strategies on Retail (Classic through Shadowlands):**
  - Retail now distinguishes **Dragonflight, The War Within & Midnight** recipes from **legacy (Classic–Shadowlands)** recipes — including when clicking a modern recipe in **Favorites** while a legacy expansion is open.
  - Legacy recipes now use their own separate strategy setting (`Buy missing`, `Craft myself`, or `Cheapest way`) — matching WoW Forever — and hide the unused **Concentration strategy** dropdown, while keeping your Dragonflight / TWW / Midnight **Crafting strategy** (`Highest rank`, `Use what I own`, `Cheapest materials`) and **Concentration strategy** untouched.
  - Enables `Craft myself` / `Cheapest way` intermediate material crafting chains, hammer icons, click-to-open sub-recipes, shopping list expansion, and **Use cooldown crafts for materials** for scanned legacy recipes on Retail, without affecting Dragonflight, TWW, or Midnight quality crafting.
  - **Best crafts** automatically switches its **Strategy** dropdown when viewing a legacy profession (and no longer hides uncraftable legacy rows when your modern strategy is `Use what I own`); **Options → Craftonomics → Crafting** and the minimap **Crafting strategy** submenu expose both modern and legacy strategies.
- **Fixed profession window title-bar button positioning:** both **List: Profit** and **Craftonomics** now position themselves dynamically around Blizzard's title-bar buttons — clearing Blizzard's `(i)` tutorial button on Retail instead of overlapping it, snugging **Craftonomics** neatly next to the minimize/close buttons on Retail (staying clear of the title text when minimized), and still leaving room for TSM's button on WoW Forever.
- **Hide crafting panel on non-craftable journal entries:** the crafting panel now stays hidden when selecting non-craftable Fishing, Herbalism, Mining, or Skinning journal entries and informational pages (such as Fishing fish entries like *Blood Hunter*, instead of mislabeling them as Processing), and reappears automatically when you select an actual craftable recipe (such as Fishing lures, Salvage, Processing, or normal crafts).

6.6.0
- **Permanent Shopping Lists (Account-wide or Character-bound):** create reusable shopping lists that stay intact even after you buy their items so you can restock anytime.
  - Click **+ New list** in the AH **Shopping** tab or `/crafto shop` window (or right-click any regular list header and choose **Save as permanent list...**), pick **Account-wide** or **Character-bound**, and switch scope, rename, or delete anytime from the list's right-click menu.
  - Every added item defaults to quantity **`1`** (customizable via **Set quantity...**). The **Add Ingredient** dialog is resizable and scrollable with full realm search across cached prices, recipes, and Auctionator/Offline AH names, displays exact **quality rank** icons (Rank 1 / 2 / 3) and cached prices, and supports Shift-click links, item IDs, and double-click adding. You can also right-click any item in AH search results or the **Offline Auction House** → **Add to permanent list**.
  - Automatic check-off never removes or decrements permanent lists, while the AH **Shopping** tab still walks through and auto-advances across the list cleanly during a buying run.
- **Ctrl+click 3D character transmog preview & transmog collecting filters:**
  - **Taint-free 3D Item Preview:** Ctrl-clicking any dressable armor, weapon, cosmetic, or transmog ensemble anywhere in Craftonomics (**Sniper**, **Shopping**, **Buy** listings, **Offline AH**, **Sell**, **My auctions**, **Shopping list**, and **Unlearned recipes**) opens Craftonomics' built-in 3D `DressUpModel` preview beside the window — with drag-to-rotate, scroll-to-zoom, **Reset**, **Undress**, **Draw / Sheathe**, full ensemble preview, exact bonus-ID listing support, and live collection status — without calling `ShowUIPanel(DressUpFrame)` or causing Bank/bag taint.
  - **Transmog collecting in Sniper, Shopping, Buy pane & Offline AH:** added **Transmog** filters (**Uncollected appearances**, **Uncollected sources**, **Collected appearances**), **Usable by this character only**, uncollected purple transmog badges (including per-listing difficulty checks in the inline **Buy** pane), **Armor** and **Weapons** categories, **Max buyout** caps, and **Collector mode (ignore vs Mkt & profit)** in **Sniper** so you can hunt cheap uncollected transmog even without Market Value data. Lists update automatically when you collect an appearance.
- **Sniper performance overhaul:** time-sliced AH browse page processing and `Refilter()` into 4 ms frame budgets, added a per-session Market Value & Sale Rate cache (zero extra TSM calls when refiltering or looping passes), expanded the TSM lookup cache to 40,000 entries, throttled table redraws during scans, added O(1) item-class pre-filtering for transmog checks, and made item-load requests and transmog badges lazy to visible rows only — eliminating frame spikes and stalls during 30,000+ item scans.
- **Open auction house on option:** replaced the old auto-open checkbox under **Options → Craftonomics → Auction house → Auction house tab** with an **Open auction house on** dropdown — defaulting to **Blizzard (default)**, with options to jump straight into Craftonomics on your **Last used tab**, a specific mode (**Shopping**, **Sell**, **My auctions**, **Sniper**, or **Prices**), or **Shopping (only when list has items)** (automatically migrated for players who had the old checkbox enabled).

6.5.6
- **Shopping tab auto-advances to the next ingredient after buying:** when buying from a Craftonomics shopping list in the embedded **Shopping** tab, finishing an ingredient's needed quantity (commodities or non-commodity items) now automatically opens the next needed auction house ingredient with its quantity pre-filled and highlights it on the left list (showing a green **`Bought <qty>x <item>!`** confirmation). Partial purchases keep you on the current item with the remaining quantity pre-filled; vendor items, bank-covered items, and crafted output rows are skipped automatically; and once the last auction house ingredient is bought, the buy pane closes with a completion summary. Free-text browse searches and **Sniper** stay on the current item.

6.5.5
- **Stopped forcing Craftonomics' Auction House panels over Blizzard's UI by default:**
  - **Bag right-click selling is now opt-in:** right-clicking an item in your bags at the auction house now leaves Blizzard's Sell tab (or Auctionator's) in charge by default — even when Auctionator isn't installed, and even if you're currently viewing Craftonomics' Shopping, My auctions, Sniper, or Prices mode (which cleanly hides so Blizzard's Sell tab opens with the item). Right-clicking a bag item while already on Craftonomics' Sell tab still selects it there, and you can opt in to opening Craftonomics' Sell tab on bag right-click under **Options → Craftonomics → Auction house → Sell tab**.
  - **Auto-opening Craftonomics' Shopping tab at the auction house now defaults off:** opening the auction house stays on Blizzard's window unless you click Craftonomics' logo side tab or enable **Open automatically at the auction house** under **Options → Craftonomics → Auction house**.

6.5.4
- **Fresher Craftonomics prices now override stale Auctionator prices in Automatic mode:** when TSM doesn't price an item, a live faction auction house lookup or a newer Craftonomics full scan (or when Auctionator missed the item in its latest scan) now beats older Auctionator prices — preventing stale or Neutral-AH-skewed Auctionator data from inflating material costs. Live AH refresh overrides now persist for 15 minutes after closing the auction house, Auctionator price-write hooks retry on auction house open and ignore Goblin Neutral AH writes, and Auctionator fallback items now report their price age even when TSM is loaded.
- **Fixed uncached unlearned recipes and removed broken/NYI recipes (WoW Forever):** filtered out 5 broken or NYI WoW Forever recipes with missing reagents or placeholder outputs (`EZ-Thro Magnetic Displacer`, `SAF-T Nitro Boosts`, `SAF-T Teleport`, `Gnomish Weather Machine NYI`, and `Darkclaw Bisque`), and fixed unlearned recipe list rows staying unpriced when their output item isn't cached yet (automatically loading item data and refreshing).
- **Fixed Recommended line showing Auction House on Disenchant-priced items with no AH price:** when an item has no auction house price and is valued by Disenchanting, the crafting panel now recommends **Disenchant** (with **Vendor** fallback when applicable) instead of **Auction House**.

6.5.3
- **Fixed vendor purchases not checking off shopping lists:** buying materials from a vendor (either by clicking **Buy here** in Craftonomics' Shopping list or buying directly from Blizzard's merchant window) now reliably checks them off — including when buying for another character's list, within 5 seconds of a loading screen or `/reload`, or after recently using the mailbox. Failed vendor buys (such as full bags or not enough gold) are ignored, stale mailbox credits are drained when looting mail, and WoW Forever First Aid lists are now included in automatic check-off.

6.5.2
- **Fixed `ADDON_ACTION_FORBIDDEN` (`UseContainerItem`) after using the Auction House and Bank:** stopped calling `StackSplitFrame:Hide()` when Shift-clicking stackable bag items into Craftonomics search bars (which could taint bag buttons and carry over into Bank and bag opens), replaced direct `HandleModifiedItemClick` calls with a taint-safe helper that avoids calling `ShowUIPanel(DressUpFrame)`, and guarded `StaticPopup_Hide` on Auction House close.
- **Fixed `C_Item.GetItemID` Lua error in Blizzard's Sell frame after posting items:** paused Blizzard's underlying `CommoditiesSellFrame` and `ItemSellFrame` search/multisell events (without writing to Blizzard frames) while Craftonomics' Auction House overlay covers them or while their stored bag slot has been emptied by a Craftonomics post, restoring them cleanly when returning to Blizzard's Sell tab with a valid item.

6.5.1
- **Fixed inline Buy pane showing wrong bought quantity for non-commodity items:** buying a single non-commodity item (such as a bag, piece of gear, or recipe) from a price point with multiple identical listings now displays **`Bought 1x!`** (and checks off `1` on your shopping list) instead of reporting the total grouped available count, and renamed the column header from **Qty** to **Avail.** for clarity.
- **Fixed Buyout button getting stuck disabled after a failed purchase:** if someone buys a non-commodity auction right before you (`Item not found` or another AH error), Craftonomics now immediately unlocks **Buyout**, shows what happened, and refreshes the listings automatically (and clicking **Refresh** or a 6-second timeout also clears any stuck purchase state).

6.5.0
- **Drag-and-drop Craft Queue reordering:** drag any recipe row in the **Craft Queue** up or down within its profession group to set your preferred crafting order (with a 6-dot grip handle, floating preview card, gold drop-insertion line, and edge auto-scrolling; right-click or press Escape to cancel). When multiple professions are queued, you can also drag profession headers to reorder whole profession groups, or use the new **Move** submenu (**Move to top / up / down / bottom**) in each row's right-click menu. Your order persists across `/reload` and logins.
- **Full two-part character names on WoW Forever:** shopping list names now include both parts of WoW Forever character names (e.g. `Arch War - Engineering` instead of `Arch - Engineering`) so characters sharing a first name no longer collide on the same list. Existing first-name-only lists automatically rename to `First Last - Profession` the next time each crafter logs in (both Craftonomics own lists and Auctionator lists). Also updated **Best crafts → All characters** shopping ownership, Options tooltips, and saved TSM price attribution to show full two-part names on WoW Forever.
- **Fixed missing Craft Queue icons on WoW Forever:** stopped saving `icon = 0` on queued recipes so rows fall back cleanly to the crafted item's icon (or the scroll icon).

6.4.0
- **Offline Auction House (`/crafto ah` or `/crafto browse`):** browse and search cached auction house prices from anywhere in the world — combining Craftonomics' scans, Auctionator's database, and TSM's market data in an AH-style window.
  - **Categories, search & filters:** expandable Auction House category/subcategory sidebar, multi-word search, item ID and Shift-click item pasting (including ad-hoc lookups for uncached items), quality picker, market comparison filters (`<= -20%`, `<= -40%`, `>= +20%`), listed-only/priced-only toggles, and sortable **Item**, **Price**, **Market**, **vs Mkt**, **Listed**, **Sale rate**, and **Seen** columns.
  - **One-click shopping & details:** select any item for a full breakdown (**Price**, **Market**, **vs Mkt**, **Sold/day**, **Vendor**, **Craft** cost) and click **Add to Shopping** (left-click adds 1; right-click opens a quick amount box), or right-click any row to add a custom amount, link in chat, filter to its category, or jump straight to live listings while at the auction house. Open from the minimap right-click menu, the AH **Prices** tab (**Offline AH**), or `/crafto ah [search]`.
- **Minimap button icon & cleaner Best crafts submenu:** updated the minimap button and addon icon to Craftonomics' logo, and grouped per-profession **Best crafts** entries into a single **Best crafts** submenu on the minimap right-click menu (clicking **Best crafts** directly opens your last-used profession).
- **Non-disenchantable crafted gear excluded from Disenchant recommendations:** crafted items that cannot be disenchanted — including Enchanting wands (such as Lesser/Greater Magic and Mystic Wands), cosmetic gear, shirts, tabards, and fishing poles — no longer show Disenchant value or Disenchant recommendations on the crafting panel, recipe list, **Best crafts**, **All recipes**, or tooltips.
- **Fixed Craft Session Log `Recipe #0` entries & missing icons (WoW Forever):** fixed crafts losing their recipe ID, name, icon, or input/output pricing when crafted without the crafting panel matching that recipe, repaired legacy `Recipe #0` titles automatically, and fixed missing item icons when the game returns `0` for a recipe icon.

6.3.0
- **Live Postings ladder in My auctions (Yours vs. Other):** added a full-width **Postings** pane beneath your auctions list in **My auctions**. Clicking any of your auctions (auto-selecting your top undercut or active listing on open) displays every live posting for that item at each price point in exact auction house order — showing **Unit Price**, **Qty**, **Owner** (**Yours** highlighted in gold vs. **Other**), and **Units ahead** — so you can inspect full price ladders and exact queue positions at a glance. Cancelling an auction automatically refreshes that item's postings.
- **Fixed Sell tab & auction lookups failing on certain non-equipment items:** fixed an issue where non-stackable, non-equipment items (such as Gnomeregan access cards, keys, tools, crates, and recipes) could stall on *"Checking current auctions..."* or fail to return live listings even when auctions were up, and improved handling of uncached items and incomplete search responses.

6.2.0
- **Auto-concentration driven by Concentration strategy (Retail):**
  - Added **`Don't concentrate (default)`** to **Concentration strategy** and kept the dropdown always active on quality recipes so you can switch concentration behavior straight from the crafting panel.
  - When set to **Lowest material cost**, **Least concentration**, or **Most gold per point** (and Crafting strategy isn't **Cheapest materials**), **Use Craftonomics Reagents** now automatically selects the cheaper reagents and turns **Concentrate** on whenever concentrating beats crafting without it — fixing the deadlock where picking high-rank materials to reach max quality left Blizzard's **Concentrate** button disabled.
  - Respects available concentration (falling back cleanly when you're short), respects manually turning **Concentrate** off on a recipe, turns concentration back off when switching to **Don't concentrate**, and leaves Patron orders controlled by their own **Spend concentration on** setting.
- **Region-wide daily sales inline on the crafting panel & item tooltips (TSM):**
  - **Sale rate (TSM)** under **Market details** on the crafting panel now displays TSM's region-wide daily sales inline (e.g. `48% · 2.1/day`), with a hover breakdown and a gold days-of-supply callout when crafting multiple items exceeds a day's region-wide sales.
  - Added **Show sold per day** under **Options → Craftonomics → Tooltips** (on by default), showing daily sales inline alongside **TSM Sale Rate** (or on its own **TSM Sold/Day** line when **Show sale rate** is off or personal sale rate is shown).
- **Clearer Competition column in My auctions:** shortened the embedded **Competition** text (e.g. `83s 7c · 1 ahead` and `1 ahead (same price)`), widened the column so it no longer truncates, and added a full **Competition** breakdown (`Lowest other` and `Ahead of yours`) when hovering any checked auction row.

6.1.0
- **`vs Mkt` in Market details on the crafting panel:** added a **`vs Mkt`** line right under **Trend** in **Market details** showing how far the current lowest auction sits above or below the 14-day market value, with a hover breakdown of the exact lowest auction price, market value, and difference. Above-market `vs Mkt` values (`+10%` and up) are now colored light blue (matching `Expensive` in item tooltips) across Market details, **My crafts**, and **All recipes** instead of red/amber.
- **Resizable Craft Session Log window:** the **Craft Session Log** can now be resized from its bottom-right grip (from `720×360` up to `1600×1100`), automatically refits its summary tiles, columns, and footer as you drag, remembers its size and position across sessions, and includes a **Reset** button under **Options → Craftonomics**.

6.0.7
- **Fixed multi-item crafts double-counting when crossing a bag stack cap:** when a single craft produces multiple items (such as 2–4x bombs, bars, or Retail Multicraft procs) and splits across two bag slots, Craftonomics now merges the split results into one craft instead of counting two separate casts, charging material costs twice, or decrementing the Craft Queue twice.

6.0.6
- **Fixed Craft Queue live price scans with `Cheapest way` / `Craft myself` chains (WoW Forever):** **Scan prices** now scans and prices the underlying raw materials you actually buy for crafted intermediates instead of comparing the auction buyout price of finished intermediates against your crafted baseline cost, keeping live queue profit and **Shop for queue** buy costs accurate.
- **Clearer live price tooltips in Craft Queue:** both the top `Live:` summary tooltip and per-recipe row tooltips now list a **Live material impact** breakdown whenever scanned material prices differ from baseline, showing exactly which materials moved or crossed price tiers.

6.0.5
- **Fixed Craft Session Log and session totals pricing Vendor and Disenchant crafts as auctions:** completed crafts (and disenchant loot) now use the same auction house, vendor sell, disenchant (when opted in), Bind on Pickup, and fee rules as the crafting panel instead of always taking auction price minus 5%. Received items valued at vendor or disenchant show `(Vendor)` / `(DE)` tags and tooltip details, and the Session Log's **Output value** summary reflects the valuation methods in view.

6.0.4
- **Fixed Concentrate material selection under `Most gold per point`:** when **Concentrate** is checked on the crafting page, Craftonomics now picks the higher-profit concentration material mix over a barely-profitable 0-concentration mix (such as high-rank materials that only turn positive with procs). It also recovers automatically if the game briefly returns no concentration prediction while switching recipes or materials instead of getting stuck on the fallback result.
- **More accurate material suggestions and strategy matching:**
  - Crafting page material swap gains now match your **Count procs in profits** setting consistently.
  - Under **Least concentration**, when every mix loses gold, Craftonomics now picks the smaller loss instead of a bigger 0-concentration loss.
  - Unpriced materials no longer distort profit comparisons between material mixes, and **Best crafts**' **Per point** column now respects **Use what I own** the same way as the crafting page.

6.0.3
- **Fixed freezes while listing, selling, or crafting with `Your Craft Cost` tooltips enabled:** your owned average craft cost now updates live as you craft, process, disenchant, post, cancel, or sell items without rebuilding your Ledger history — even if you have written off old stock — and initial loading at login is spread across tiny frame slices so gameplay stays smooth. Opening the Ledger window is also faster for large histories with many cancellations or write-offs.
- **Sell tab refreshes automatically after a Craftonomics AH scan:** completing a Craftonomics scan (faction or Neutral AH) now immediately updates every item's price in the **Sell** tab list and Price sort instead of waiting until you click each item individually.

6.0.2
- **Much faster Ledger opening & zero-lag `Your Craft Cost` tooltips:**
  - **Your Craft Cost tooltip:** buying materials, posting or cancelling auctions, and selling non-crafted items no longer trigger background refreshes; crafting updates your owned average cost immediately without rebuilding history; and when a full refresh is needed, it skips unrelated history and spreads large Ledgers cleanly across frames so tooltips stay smooth even for heavy crafters.
  - **Ledger window:** dramatically faster loading for large multi-character and multi-rank Ledgers, instant reopening when nothing has changed, and snappier filtering, searching, and sorting.

6.0.1
- **Fixed `script ran too long` Lua error when hovering crafted items in combat:** item tooltip **Your Craft Cost** lookups now pre-warm and refresh in the background out of combat instead of analyzing your full Ledger history while hovering an action button or item in combat, and Ledger loading is faster for large histories.

6.0.0
- **Unified Auction House logo side tab (always available):** replaced the old docked auction house window and separate bottom tabs with a single **Craftonomics logo side tab** on the right edge of Blizzard's auction house window (stacking cleanly alongside other side tabs like All The Things). Clicking it toggles a full-width overlay with **Shopping**, **Sell**, **My auctions**, **Sniper**, and **Prices** modes across the top — always available whether Auctionator is installed or not, without interfering with Blizzard's or Auctionator's tabs. Away from the auction house (and at vendors or banks), `/crafto shop` continues to open the standalone resizable Shopping list window.
- **New Auction House Sniper mode (`/crafto sniper`):** scans live auction house listings against 14-day Market Value (from TSM, Auctionator history, or Craftonomics' scan history) to find underpriced deals, sorted by **`Item | Buyout | Market | vs Mkt | Profit | Sale rate | Avail.`**.
  - Filter by **Category** (**All items**, **Trade goods**, **Consumables**, **Recipes**, **Enhancements**, **Gems**, **Weapons & Armor**, **Containers**), **`vs Mkt <=`** percentage, and **`Min profit`** (gold and silver on Retail; gold, silver, and copper on WoW Forever), plus a **Filter** menu for **Repeat scan continuously** (off by default), **Alert sound on new deals**, **Current expansion only** (Retail), **Hide gear**, **Min quality**, **Min sale rate**, and **Clear ignored**.
  - Changing thresholds refilters scanned results immediately; left-clicking any deal pauses scanning and opens Craftonomics' built-in inline **Buy** pane right inside Sniper with live listing updates and a market comparison badge; right-clicking ignores an item for the session.
- **Streamlined Auction House role options:** under **Options → Craftonomics → Auction house**, replaced the old docked/embedded toggle and unused cancel option with **At the auction house, use** (**Auctionator** / **Craftonomics** / **Custom**) plus individual choices for **Shopping list** (**Auctionator**, **Craftonomics**, or **TSM search to copy**), **Sell tab** for bag right-clicks (**Auctionator** / **Craftonomics**, or **Craftonomics** / **Blizzard** without Auctionator), and **Price scans** (**Auctionator** / **Craftonomics**).
- **`vs Mkt (%)` filter in Blizzard's profession Filter menu:** added a per-profession **`vs Mkt (%)`** Min/Max filter submenu inside Blizzard's profession **Filter** dropdown to find recipes whose current auction price is well above or below market value.
- **Filter reset keeps Unlearned checked (WoW Forever):** clicking the **X** reset button on Blizzard's profession **Filter** dropdown no longer turns off your **Unlearned** checkbox.
- **Fixed Craft Session Log error:** fixed a Lua error that occurred when opening the **Craft Session Log** with regular crafts recorded.

5.47.0
- **Shift-click item pasting in all search bars:** click any Craftonomics search bar (**My crafts**, **All recipes**, **Ledger**, **Craft Session Log**, **Sell**, or the embedded **Shopping** tab) and Shift-click an item to paste its name straight into the search box.
- **Min profit & sale rate filters in My crafts + matching modern Filter & Columns buttons:** added **Min Net Profit** (gold/silver/copper) and **Sale Rate** (min–max %, counting Vendor and Disenchant recommendations as 100%) filters to **My crafts → Filter** for full parity with **All recipes**. Updated both **Filter** and **Columns** on **My crafts** and **All recipes** to the same modern grey dropdown style, and removed the duplicate **Columns** submenu from inside **My crafts → Filter**.
- **First Aid in My crafts & minimap (WoW Forever):** **First Aid** now appears in the **My crafts** profession picker and minimap menu alongside your other crafting professions.
- **One-click Search AH in Craft Queue:** added a magnifying-glass **Search AH** button to each Craft Queue row while at the auction house (also available in the row's right-click menu as **Search AH (item + materials)**) to search the crafted output and its queued materials in one click.
- **Average materials cost per still-owned item in Ledger & item tooltips:**
  - **Ledger (Crafting tab):** added a sortable **Cost each** column showing the average materials cost per item across the batches you still own (and per-batch cost on expanded rows), plus still-owned and overall **Cost each** lines in tooltips.
  - **Item tooltips (`Your Craft Cost`):** hovering any crafted item you still have left in your Ledger shows your average materials cost per item alongside how many are left (hold **Shift** on a bag stack for stack cost); toggleable under **Options → Craftonomics → Tooltips → Show your average craft cost**.

5.46.0
- **Quantity-aware live AH pricing in Craft Queue (`Scan prices`):** added a **Scan prices** button in the Craft Queue footer while at the auction house. It scans live auction house listings for every material and crafted output in your queue (reusing recent lookups, skipping vendor/bound materials and your own non-commodity auctions), pools shared material demand across all queued recipes so cheap listings are never double-counted, and recalculates costs and estimated profit using actual available quantities across price tiers.
  - **Bait-listing & supply-shortage visibility:** the top-right summary switches to **Live:** (or **Live (!):** when the auction house doesn't have enough units listed) with a hover tooltip comparing live vs. baseline cost and profit; per-recipe tooltips and the **Shop for queue** tooltip highlight affected materials and actual missing buy cost.
  - **Persists until logout:** scanned queue prices stay active after you leave the auction house so you can check them at the crafting table, and can be refreshed anytime at the AH (**Rescan**) or cleared by right-clicking the **Live** summary.
- **Cleaner Craft Queue rows:** removed the inline **Track** button from each row to give recipe names more room (**Track recipe** remains available in the row's right-click menu).

5.45.3
- **Fixed embedded Auction House tab polish:** kept the Auction House NPC portrait and frame border cleanly above Craftonomics' embedded tabs, and made Blizzard's underlying selected tab fade cleanly behind a height-matched unselected tab so only the active Craftonomics tab appears highlighted.
- **Behind-the-scenes cleanup:** consolidated shared window, scroll list, sort arrow, money formatting, icon, and bag helpers and removed unused code with no changes to your settings or behavior.

5.45.2
- **100% Sale rate display & sorting for Vendor and Disenchant crafts:** recipes recommended for **Vendor** or **Disenchant** now display and sort as **100%** in the **Sale rate** column of **My crafts** and **All recipes** (plus `100% (Vendor)` / `100% (Disenchant)` in **All recipes** tooltips and consistent `100%` matching in the profession recipe list's Sale Rate filter), instead of showing their low auction house sale rate.

5.45.1
- **Fixed remaining `ADDON_ACTION_FORBIDDEN` (`UseContainerItem`) taint from embedded Auction House tabs:** removed the last remaining mutations on Blizzard's `AuctionHouseFrame` (`AuctionHouseFrame:SetTitle()`, `UpdateTitle()`, and `PanelTemplates_SelectTab`/`DeselectTab` on `AuctionHouseFrame.Tabs`). Embedded Craftonomics tabs now render their own title strip overlay over `TitleContainer` and a matching deselected tab overlay over Blizzard's active tab so only the active Craftonomics tab appears selected while leaving `AuctionHouseFrame` completely untouched and taint-free.
- **Fixed Blizzard Sell bleed-through and bag right-click handling on embedded tabs:** `overlayFrameLevel` now recursively scans all nested children of Blizzard's AH subframes (including `CommoditiesSellFrame.ItemDisplay` and `PostButton`) so Blizzard's Sell widgets never poke through **Craftonomics - Sell**, and right-clicking an item in your bags from any AH tab (including Blizzard's **Buy** / **Sell** / **Auctions** tabs) now opens **Craftonomics - Sell** directly with that item selected.

5.45.0
- **Opt-in Disenchant profit & recommendations (`Use disenchant value as sale price`, off by default):** disenchanting is now opt-in under **Options → Craftonomics → Prices** and directly inside the profession window's **Filter** menu and **My crafts → Filter** menu (so players without an enchanter aren't shown Disenchant recommendations by default). When opted in and disenchanting pays more on average than the auction house (after fees) or a vendor, Craftonomics now uses the real **Disenchant profit** (with no AH fees or deposits) everywhere it shows the purple Disenchant icon — on the crafting panel (`Sale proceeds (disenchant)`), profession recipe list, **My crafts**, **All recipes**, and tooltips. When off, Disenchant value stays informational under **Market details** only.
- **Multi-select `Sell to` checkboxes:** converted the **Sell to** filter to checkboxes (**Auction House**, **Vendor**, and **Disenchant** when opted in) across Blizzard's profession window **Filter** menu, **My crafts → Filter**, and **All recipes → Filters** (inline checkboxes) so you can combine any disposal methods at once; **Disenchant** stays hidden while opted out and auto-clears if disabled.

5.44.1
- **Fixed `Format.lua:16` nil arithmetic Lua error in Best crafts, All recipes, and crafting panel tooltips:** hovering a vendor-priced craft with no auction house price (or a Bind on Pickup item) no longer passes a `nil` `ahNet` value into `Format.Money` — tooltips now omit `AH after fees` when unpriced and note `Bind on Pickup (not auctionable)` for BoP crafts.

5.44.0
- **Inline Buy pane in the embedded Shopping tab:** clicking any item in your left shopping list or right search results now opens a built-in Buy view directly inside the right pane of **Craftonomics - Shopping** while keeping your shopping lists visible on the left — no more switching out to Blizzard's Buy tab. Supports **commodities** (pre-filled needed quantity + **Need** button, clickable price-tier table highlighted up to your quantity, weighted unit/total price, and inline **Buy → Confirm / Cancel** with price-increase and wide-range warnings) and **non-commodity items** (Buyout / Bid / Qty / ilvl listings with full item tooltips and two-step **Buyout → Confirm buyout**), with live **Need → Done** updates after each purchase.
- **Fixed stuck `Loading...` item names in the embedded Shopping tab:** the left shopping lists and inline Buy header now proactively request item data, listen to `GET_ITEM_INFO_RECEIVED`, and retry briefly when WoW delays item-name resolution so uncached items resolve automatically.

5.43.1
- **Fixed immediate Auction House purchase check-off for Auctionator shopping lists:** buying items on the Auction House now updates Auctionator shopping lists in-place via `AlterShoppingListItem` / `DeleteShoppingListItem` (without deleting/recreating the list or closing Auctionator's Buy screen), checks off the currently expanded Auctionator list first (including Auctionator's temporary Reagent Search lists while leaving quantity-less watchlists untouched), tracks temporary Auctionator lists created by `Search AH` (with Retail reagent quality tiers), supports cross-character / bank-alt shopping with shared mail credits, and catches non-commodity `PlaceBid` buyouts reliably via cached `ITEM_SEARCH_RESULTS_UPDATED` results and `AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION`.

5.43.0
- **Anti-spike pricing for Auctionator & Craftonomics scan users (`Scan price for crafted items`):** added a new dropdown under **Options → Craftonomics → Prices** to price crafted items by **Lowest buyout (default)**, **14-day market value** (median-outlier-trimmed scan history), or **Lower of market and lowest** (caps temporary market spikes while still respecting price drops; falls back to lowest buyout when fewer than 2 days of scan history exist).
- **TSM Recent market value (`dbrecent`):** added **Recent market value** (`dbrecent`) to TSM's material and crafted-item price choices under **Options → Craftonomics → Prices**.
- **Optional `Market Value` & `vs Mkt` columns in My crafts and All recipes:** turn them on via the **Columns** picker to compare current prices against 14-day Market Value (from TSM, Auctionator history, or Craftonomics' scan history) and spot temporary market spikes at a glance (`+10%+` amber, `+30%+` red, `-10%-` green).

5.42.0
- **Retail Material Processing tracking (Shattering, Radiant Shatter, Prospecting, Milling, Crushing, Unraveling, Thaumaturgy, Pilfering):** Craftonomics now tracks every completed Retail processing operation by `operationID` — recording the exact materials consumed (automatically subtracting Resourcefulness refunds), every received output stack and quality rank, and actual profit/loss using your active Material and net Sale prices (including zero-output "dud" casts and macro casts even before opening the profession window). On the profession panel, processing recipes show the selected salvage target's input cost and a live session profit/loss summary box.
- **Ledger — Processing tab (Retail):** added a dedicated **Processing** tab in the **Ledger** (`Crafting | Processing | Sales | Purchases`) with **Input cost**, **Output value**, and **Net profit / loss** tiles, profession/character/range/search filters, expandable `+` consumed & received item breakdowns, tooltips, and CSV export. Processing outputs also carry proportionally allocated input costs onto the **Crafting** tab so downstream auction house sales reconcile cleanly without double-counting.
- **Craft Session Log (Retail & WoW Forever):** added a movable **Craft Session Log** window showing everything you crafted, processed, filled for orders, or disenchanted during your current session (survives `/reload`, resets on fresh login or via **Reset session**; random looted disenchants count as `0` cost, self-crafted gear uses its craft cost). Includes **Summary** (grouped & expandable with **Consumed**, **Received**, and Resourcefulness **Saved** gold), **Activity log** (chronological feed with timestamps & proc tags), and **Materials** (total materials in vs. out) tabs, plus Type & Search filters. Open it via the new **Session log** button on the crafting & Patron panels, the minimap right-click menu, the embedded **Craftonomics** AH tab, or `/crafto session`.

5.41.0
- **Recommended sell icons & 100% Vendor/Disenchant sale rate on Best Craft tooltips:** **Best Craft** and **Recipe Profit** item tooltips now show the recommended disposal icon (**Auction House**, **Vendor**, or **Disenchant**) beside the profit (matching the profession recipe list). Crafts recommended to **Vendor** or **Disenchant** now count as a **100% sale rate** in Best Craft scoring (**Weigh best craft by sale rate** / **Minimum sale rate**), tooltip display (`100% (Vendor)` / `100% (Disenchant)`), and recipe sale-rate filters, so profitable vendor crafts like bombs beat lower-profit AH crafts even when their AH sale rate is low.
- **Optional Disenchant recommendations in Best Craft (`Include disenchanting in best craft`, off by default):** added under **Options → Craftonomics → Tooltips** so **Best Craft** only recommends crafting gear to disenchant (with real DE profit and 100% sale rate) when opted in.
- **Fixed Shopping list commodity quantity pre-fill:** clicking a commodity in the **Shopping** tab or **Shopping list** now updates `CommoditiesBuyFrame.ItemList` alongside `BuyDisplay` so the needed quantity stays pre-filled and highlighted after live listings load.

5.40.3
- **Fixed `ADDON_ACTION_FORBIDDEN` on Bank open (`PurchaseBankTab`) after using Craftonomics' Auction House tabs or Shopping list:** embedded Auction House tabs now render as a taint-free overlay above Blizzard's content subframes (and below the portrait, title bar, border, and dialogs) without ever calling `AuctionHouseFrame:SetDisplayMode()` or writing `AuctionHouseFrame.displayMode` / `selectedTab`, and clicking a Shopping list item opens Blizzard's `CommoditiesBuyFrame` / `ItemBuyFrame` directly over a backing cover (dismissed cleanly on **Back**, tab switch, or AH close) so `AuctionHouseFrame:OnShow()` → `OpenAllBags()` stays 100% secure.

5.40.2
- **Fixed frequent `"The auction house is busy. Try again in a moment."` errors when posting from the Sell tab:** removed background lookahead prefetch queries that consumed Blizzard's shared Auction House throttle right before clicking **Post** (keeping the live session search cache and faster queue preemption), auto-cleared the busy notice on `AUCTION_HOUSE_THROTTLED_SYSTEM_READY`, and fixed a duplicate item icon in the embedded Sell tab's selected-item header.

5.40.1
- **Bind on Pickup crafted outputs now use vendor sell price:** BoP items (such as enchanting rods and soulbound crafts) no longer show `no price` / `-100%` in **Sale proceeds**, **Net profit/loss**, **My crafts**, or the recipe list — they now price directly from their vendor sell value with `0` AH fees, hide irrelevant AH **Break-even price** and AH **Market details** (`Sale rate`, `Trend`, `Deposit`) on the crafting panel, and show clear BoP explanations in the **Sale proceeds** and **Recommended** tooltips.

5.40.0
- **Check off shopping list items on auction purchase (new default, optional mailbox mode):** items bought on the auction house (both commodities and single-item buyouts) now come off your Craftonomics and Auctionator shopping lists (plus active temporary recipe lists) the moment the purchase succeeds, updating the embedded **Shopping** tab's **Need** column live (showing green **`Done`** once fulfilled). Per-character mail credits ensure looting those same items from the mailbox later never checks them off a second time, while farming, crafting, and vendor buys still check off normally. Prefer the old behavior? Switch **Check off auction buys** to **When taken from the mailbox** under **Options → Craftonomics → Shopping list**.
- **Updated WoW Forever recipe & skill-up data:** refreshed `ForeverRecipes.lua` and `Forever.lua` from Blizzard's latest `wowf` tables — updated materials for Tailoring bags (**Green/Red Woolen Bag**, **Green/Black Silk Pack**, **Red Mageweave Bag**), Cooking (**Skywall Souffle**, **Pincer Bites**), and Engineering (**SAF-T Tabs**, **SAF-T Copper Bomb**); added **Centaur Hoofwarmers** and newly tradeable **Swiftfeather Arrow** / **Swiftstrike Shot**; and updated skill requirements (**Orcish War Leggings**, **Tanning Rack**) and portable crafting station skill-up brackets.

5.39.0
- **Optional embedded Auction House tabs (off by default):** added **Embed tabs in the auction house window** under **Options → Craftonomics → Auction house** (switches live without a `/reload`) and renamed the **Prices** tab to **Craftonomics**. When enabled, **Shopping**, **Sell**, **My auctions**, and **Craftonomics** embed directly along the bottom of Blizzard's auction house window (via shared `LibAHTab-1-0`) with full-width layouts: **Shopping** gets a two-pane layout with a live search bar, your shopping lists on the left, a sortable **`Item | Price | vs Mkt | Need | Avail.`** results table on the right (with color-coded **`vs Mkt`** percentages, crafted **`Output`** highlighting, live **`Mats / Sells / Net`** profit bar on recipe searches, and Blizzard's **Back** button returning straight to the **Shopping** tab); **Sell** adds a live **Current auctions** competition table (click to match, Shift-click to undercut); **My auctions** widens to a clean single-line table; and **Craftonomics** adds quick-launch buttons for **Best crafts**, **All recipes**, **Ledger**, **Craft Queue**, and **Options**.
- **One-click `Search AH` (item + materials) in My crafts, All recipes, and the crafting page:** while at the auction house, each row in **My crafts** and **All recipes** shows a magnifying glass button (also in the right-click/`...` menu, and on the crafting page beside **Best crafts** when embedded tabs are on without Auctionator's search button) that creates a temporary **`<Item Name> (temporary)`** shopping list (cleared on logout) with the crafted item and its auctionable reagents in Auctionator or Craftonomics' Shopping tab, refreshing live prices and profits in place across all price-addon modes.
- **Faster Sell tab & smoother window backgrounds:** added a live session AH search cache with instant hits, polite idle lookahead prefetching of the next 3 visible items, and faster queue preemption on the **Sell** tab; and replaced Blizzard's mottled black rock/marble textures with smooth Auction House slate backgrounds across all Craftonomics windows and tabs.

5.38.0
- **Waylaid Crate fill cost tooltips (WoW Forever, optional — off by default):** added **Show Waylaid Crate fill cost** under **Options → Craftonomics → Tooltips** (WoW Forever only). Hovering any of the 30 WoW Forever Waylaid Crates (`Apprentice` through `Artisan` — Herbs, Ore, Textiles, Curiosities, Fabrics, Ingots, Parts) highlights the cheapest accepted fill material and cost in green (following your crafting strategy with `(craft)` when crafting bolts, bars, or parts beats buying, plus `Crate + Cheapest Fill` when the crate has an AH price), and holding **Shift** expands all accepted fill options sorted cheapest first.

5.37.1
- **Fixed WoW Forever auction house scanning ("The game hasn't said which realm this is yet") and saved-TSM realm keys:** WoW Forever returns empty `GetNormalizedRealmName()`/`GetRealmName()` because characters use regional surnames; `PriceScan` and `SavedPrices` now resolve the active Forever ruleset via `C_GameRules.IsGameRuleActive` (`Normal`, `PvP`, `Roleplay`, `RoleplayPvP`, `Hardcore` + faction / `Neutral`), keeping each ruleset's auction house isolated and automatically migrating existing legacy `-Alliance`/`-Horde` scans and 60-day history on first load.

5.37.0
- **Crafting Station column & tooltips in My crafts and All recipes:** added a sortable **`Station`** column (optional via **Columns**) and **Station** row tooltip line showing required crafting stations and locations (such as `Cooking Fire`, `Anvil`, `Master Forge`, `Fermenter`, `Sewing Machine`, `Spinning Wheel`, `Loom`, `Moonwell`, or Retail crafting tables) while excluding tools carried in your bags. Station icons pull directly from each craftable campfire/portable station item's real in-game icon when one exists, with curated fallbacks for world-only stations, and tightened `Station`, `Profession`, and WoW Forever `Profit/s` column widths so long names and two-coin `/s` amounts don't clip.

5.36.1
- **Fixed Retail top bar overlap and column spacing in the unified crafting window:** Retail's **All recipes** tab now automatically splits its top bar onto two rows when narrower than `1140px` (collapsing back to one row when widened); tightened **All recipes** column headers and whole-gold/Forever widths (`Sale rate`, `Sells/day`, `Profession`, and gold columns) to match **My crafts**; added proportional column squeezing on narrow windows in both tabs so columns never overlap the item icon or spill past the left edge; and clamped the **All recipes** footer cleanly to the left of the `(i)` button and `List` dropdown.

5.36.0
- **Profit per second crafting (`List: Profit/sec` & `Profit/s` column):** added a new **Profit per second** mode to the profession window's `List:` button (and Options dropdown) plus a sortable **`Profit/s`** column in both **My crafts** and **All recipes** (with total craft time and gold/hour on hover). Under **Craft myself** and **Cheapest way**, total craft time automatically includes all intermediate crafts along the chain, and when **Disenchant** is recommended, uses Disenchant profit and cast time.
- **Unified tabbed crafting window (`My crafts` | `All recipes`) with full parity:** merged **Best crafts** and **All recipes** into one movable, resizable window (`12pt`–`20pt` text size, including live Heatmap resizing) with bottom tabs. **All recipes** now shows full Blizzard item tooltips (`SetHyperlink`) with the Craftonomics breakdown and removes the old column cap; **My crafts** adds a **`Columns`** picker button and unlocks **`Gold/day`**, **`Sells/day`**, **`Listed`**, **`Sale Each`**, and **`Exp. Deposit`** on WoW Forever.
- **Recommended Sell-method column & filter:** added a sortable **`Sell`** icon column (Auction House / Vendor / Disenchant) and **`Sell to`** filter to both **My crafts** and **All recipes**, matching the profession window's recipe list.

5.35.4
- **Fixed Best Craft tooltip pricing on multi-step crafting chains:** item tooltips now count the real craft cost of every intermediate step along a chain (e.g. `Copper Ore → Copper Bar → Bronze Bar`) instead of copying the final step's AH-priced profit verbatim, scaling properly across multi-output recipes and Retail procs and avoiding false recommendations when smelting or crafting an intermediate makes the full chain a net loss.

5.35.3
- **Fixed `ADDON_ACTION_FORBIDDEN` on bag item clicks (`UseContainerItem`) and Bank/Vendor frames after using the Auction House:** removed all writes into Blizzard's native sell/auctions frames (`AuctionHouseFrame:SetPostItem`, `ClearPostItem`, `SetDisplayMode`, and sell-form setters in `Sell.lua` and `Auctions.lua`) that left `CommoditiesSellFrame`/`ItemSellFrame` tainted when `AuctionHouseFrame:OnHide()` ran `ClearPostItem()` before `CloseAllBags()`, and cleared both `displayMode` and `selectedTab` immediately after Shopping List searches on the Buy tab. Craftonomics' **Sell** tab now follows items you right-click onto Blizzard's sell page read-only and displays `Lowest: <price>` directly in its status line.

5.35.2
- **Fixed Freshest prices on WoW Forever and with Hoard Value:** items priced for **Hoard Value** (including bank items) now reliably pick up Auctionator's newest scan; **Freshest prices** keeps comparing Auctionator and Craftonomics' scan even when **Save TSM prices for alts** is enabled or TSM has no desktop app download time; TSM desktop app download times are now recognized on WoW Forever; and Craftonomics now shares its active price source and live scan updates with **Hoard Value**.

5.35.1
- **Fixed Ledger auction posting & buyout tracking:** buyout-triggered `AUCTION_CANCELED` events no longer wipe live **Posted** counts or log false cancellations (only manual cancels do); sold auctions stay tracked in **Posted** during Blizzard's 1-hour mail delay with accurate unit prices until mailbox gold arrives; rapid posts, non-crafted items, confirmation popups, and multi-item stacks stay aligned in the post queue; and owned-auction refreshes retry after a price scan finishes.
- **Fixed cross-character Ledger matching & two-way `Check what I have`:** sales, intermediate material usage, and `Gone` events now match the acting character's own crafts first (still falling back across alts for bank-alt selling), while write-offs and **Take its write-offs back** stay character-scoped; live posted auctions and later sales automatically reclaim stale write-offs; and **Check what I have** now uses live auction counts and also detects and offers to restore written-off crafts you still own in bags, bank, or on the AH.
- **Fixed `Gone` bank/window-close tracking, closed-panel crafting mats, and multi-alt mailbox sales:** bank transfers and delayed bag updates right after closing the AH, bank, guild bank, vendor, or mailbox are no longer misclassified as `used`; crafting with Craftonomics' panel closed still marks crafted intermediates as `used`; and identical auction sales on different alts within 5 minutes are no longer deduplicated away.

5.35.0
- **Craftonomics tooltip header, indentation, and scan time:** item tooltips now open with a **`Craftonomics`** title row showing the active price source's scan age on the right (turning red when stale) and indent all Craftonomics lines underneath. Works with **Craftonomics' own scan**, **Auctionator** (including live single-item updates), **TSM** (Desktop App download time), **Saved TSM**, and **Freshest prices** (matching whichever source won for that item).
- **Skill-up breakpoints on learned recipes (WoW Forever):** Blizzard's profession window now shows the `Skill-ups: yellow / green / grey` line (with a hover breakdown tooltip and live skill-up chance) for learned recipes too, matching the **Unlearned** view.
- **Fixed WoW Forever smelting & trainer required skills:** corrected 10 recipes whose required skill came from Retail/Cataclysm instead of WoW Forever (Smelt Tin `65`, Smelt Bronze `65`, Smelt Iron `125`, Smelt Gold `155`, Smelt Steel `165`, Smelt Mithril `175`, Smelt Truesilver `230`, Smelt Thorium `250`, Inlaid Mithril Cylinder Plans `205`, Gnomish Rocket Boots `225`) and added **Smelt Azerothium** (`275`).

5.34.3
- **Fixed WoW Forever starter recipe required skill levels:** auto-learned starter recipes (like Linen Bandage, Rough Dynamite, Bolt of Linen Cloth, Rough Sharpening Stone, and Novice's Practice Wand) now correctly show skill **1** instead of their yellow threshold in **All recipes** and **Unlearned**.

5.34.2
- **Built-in trainer recipe required skills (WoW Forever):** baked 504 trainer recipe required skills directly into Craftonomics' built-in WoW Forever data so **All recipes** and **Unlearned** show orange required skill levels without needing **All The Things** installed, and removed the runtime All The Things skill lookup.
- **Fixed `ADDON_ACTION_FORBIDDEN` on Bank open (`PurchaseBankTab`) after using the AH:** cleared insecure `AuctionHouseFrame.displayMode` (and `selectedTab` on AH close) taint after Craftonomics drives Blizzard's Auction House tabs, and removed unnecessary `ProfessionsFrame:Refresh()` / `SetTab()` calls that could trigger protected UIPanel positioning from addon code.

5.34.1
- **Trainer recipe required skills in All recipes (WoW Forever, with All The Things):** the **All recipes** window's **Skill** column now shows trainer recipes' orange required skill level (and sorts by it) when **All The Things** is installed, falling back to yellow otherwise.

5.34.0
- **Unlearned recipes browser (WoW Forever):** added an **Unlearned** checkbox to Blizzard's profession **Filter** menu (WoW Forever only) that injects unlearned tradeable and Bind-on-Pickup recipes into Blizzard's recipe list with inline profits, costs, skill-ups, and full Search, filter, and red `X` reset support. Clicking an unlearned recipe opens a detail view showing required skill and character level, skill-up breakpoints, faction reputation, **Where to get** (teaching recipe link with live AH/vendor price, BoP/tradeable status, and All The Things source paths when loaded), interactive reagents, and the full Craftonomics profit panel.
- **Bind-on-Pickup (BoP) material handling:** BoP reagents (such as Demonic Rune) now display muted **`BoP`** instead of `no price`, hide the auction shopping cart button on unbuyable BoP rows, and no longer count as unpriced — keeping recipe list profits colored without `?` and removing false `"material(s) have no price"` warnings across the panel, **Best crafts**, and **All recipes**.

5.33.0
- **Best crafts side button on Retail:** replaced the bottom **Best crafts** tab on Retail's profession window with a right-side Craftonomics icon button matching WoW Forever and All The Things (stacking under All The Things' `ProfessionsFrameTabSideBar` when present), avoiding bottom-tab collisions with TSM and staying accessible on **Recipes**, **Specializations**, and **Crafting Orders**.
- **Fixed recipe & Back navigation when filtered:** clicking a crafted material in the Craftonomics panel (or clicking **Back**) now opens the target recipe even when it is hidden by active list filters, inside a collapsed category, in minimized view, or still loading after switching professions — without clearing your filters.
- **Fixed `ADDON_ACTION_FORBIDDEN` when clicking Treatises in bags (Retail):** removed the `C_Container.UseContainerItem` hook in `Gone.lua` that tainted protected bag clicks; patron and Moxie bag opens continue to be tracked taint-free via `ITEM_LOCK_CHANGED`, loot events, `CHAT_MSG_LOOT`, and inventory deltas.
- **Interface update:** added Retail `12.1.7` (`120107`) alongside `12.1.5` and WoW Forever `1.60.1`.

5.32.0
- **Neutral AH protection & separate price storage (WoW Forever / Classic):** visiting, browsing, or scanning Goblin Neutral Auction Houses (Booty Bay, Gadgetzan, Everlook — detected reputation-safely by zone/subzone) now saves into a separate `<Realm>-Neutral` bucket instead of overwriting your faction AH prices and 60-day history, and skips auto-scan on open.
- **Neutral AH 15% cut & UI indicators:** the **Sell** tab now calculates net proceeds using the **15% Neutral AH cut** (`5%` at faction AH), the Craftonomics AH window title shows `Neutral AH (15% cut)`, and the **Prices** tab displays Neutral AH scan status (accepting small Neutral AH scan counts without rejecting them as incomplete).

5.31.0
- **Recommended disposal on crafting panel:** added a **Recommended** row comparing **Auction House**, **Vendor**, and **Disenchant** (`Disenchant (or AH)` / `Disenchant (or Vendor)` when disenchanting wins so players without Enchanting immediately see the best selling fallback, with a ranked hover breakdown), and shortened `Sale proceeds (after fees)` so the label no longer truncates when both AH cut and expected deposit are enabled.
- **Recipe list disposal icons:** Blizzard's profession recipe list now shows a small icon beside each recipe's profit/cost/skill-up amount indicating whether to **Auction**, **Vendor**, or **Disenchant** (always shown on BoE gear when *Show disenchant value* is enabled; gated by knowing Disenchant on BoP items), with an icon legend on the title-bar toggle tooltip and live updates on `SPELLS_CHANGED`.
- **Disenchant option in `Filter → Sell to`:** added **Disenchant** alongside **Any**, **Vendor**, and **Auction House** inside Blizzard's native profession **Filter → Sell to** submenu to filter directly to recipes with a Disenchant advantage.

5.30.0
- **Sell to filter in Blizzard's Filter menu:** added a per-profession **Sell to** (`Any`, `Vendor`, `Auction House`) submenu inside Blizzard's native profession **Filter** dropdown using Craftonomics' sale recommendation (vendor sell price vs. net auction house proceeds), combining with **TSM Sale Rate** and **Return** filters, auto-scanning when needed, and clearing with Blizzard's red `X` reset button.
- **WoW Forever Legacy Tree — Working Overtime:** skill-up chance and **Per skill-up** cost calculations now apply the Professions Legacy Tree **Working Overtime** passive (+4% multiplicative skill-up chance per rank, up to +20% at Rank 5/5), updating live on trait changes with a breakdown tooltip on the crafting panel and **Best crafts**.
- **Best crafts — All characters fixes:** fixed the blank **Profession** dropdown in **All characters** mode by adding **All characters** directly to the dropdown, widened the **Crafter** column so Forever two-part names don't truncate, hid empty **Chance** and **Per skill-up** columns while viewing **All characters**, highlighted the active **All characters** button in green, and matched displayed character names with spaces in Search.

5.29.1
- **`/crafto` shorthand command:** added `/crafto` as a unique shorthand slash command alongside `/craftonomics` and `/cn` (supporting all subcommands such as `/crafto queue`, `/crafto best`, `/crafto ledger`, `/crafto shop`, and `/crafto recipes`) and surfaced it across tooltips, chat hints, addon notes, and docs.

5.29.0
- **Craft Queue on Retail:** the movable, resizable **Craft Queue** window (`/craftonomics queue`, minimap right-click menu, the crafting panel's **Queue** button, or right-clicking a row in **Best crafts**) is now available on **Retail** as well as WoW Forever — preserving picked reagent qualities and output ranks, counting bags, reagent bank, and warband bank directly toward **Ready** status, shopping for the exact queued reagent qualities with **Shop for queue**, grouping expansion recipes under their base profession, and keeping personal queue counts untouched when fulfilling Patron or customer crafting orders.

5.28.1
- **Fixed missing Per skill-up (% chance) on WoW Forever enchanting recipes:** enchanting recipes (which produce no item/scroll on WoW Forever) now show the **Per skill-up** row with their skill-up color, percentage chance, and average cost per skill point on the crafting panel.

5.28.0
- **Return (%) filter in Blizzard's Filter menu:** added a per-profession **Return** Min/Max % filter submenu alongside **TSM Sale Rate** inside Blizzard's native profession **Filter** dropdown (available even without sale rate data), supporting negative and `>100%` bounds, quick presets (`0%+ (Profitable)`, `25%+`, `50%+`, `100%+`), **Clear**, combined filtering with **TSM Sale Rate**, automatic re-filtering when scanning finishes, and Blizzard's red `X` reset integration.
- **Craft Queue — Shop for queue deduplication & live delta:** **Shop for queue** now reconciles missing materials against items already on your shopping list (sharing bag/bank stock across queued recipes and using stable per-profession lists) instead of adding duplicates on repeat clicks; the button shows **Shop for queue (N)**, **Shop for queue (+N)** when craft quantities increase, or disabled **On shopping list** when all needed materials are already listed.

5.27.0
- **Ledger — Sales tab (all auction sales):** added a **Sales** tab between **Crafting** and **Purchases** tracking all of your auction house sales — crafted, resold purchases, and non-crafted items (loot, drops, gathered materials, etc.) — with **Sold for**, **From crafts**, and **Other auctions** summary tiles, click-to-expand individual auction history, automatic item icon and tooltip resolution for historical sales, bank-alt character filtering, and CSV export.
- **Ledger Sales — Strongest & weakest hours to post:** added a 24-hour **Sales by hour** bar chart (toggleable between **Gold** and **Sales** with per-hour tooltips) and three standout cards (**Strongest hours to post**, **Weakest hours to post**, and **Best day of the week**) estimated from your local buyout times.
- **Per-profession TSM Sale Rate filter:** the **TSM Sale Rate** (or **Your Sale Rate**) Min/Max % filter in Blizzard's native profession **Filter** dropdown is now saved per profession instead of globally, immediately updating both the recipe list and Blizzard's red `X` reset button when switching professions.

5.26.0
- **Best crafts button & All my professions:** added a **Best crafts** button next to *Track Recipe* on Blizzard's crafting form — left-click opens **Best crafts** on the new **All my professions** view (also available in the **Profession** dropdown) pre-filled with that item in the search bar, and right-click searches the current profession only.
- **Full item tooltips in Best crafts:** hovering a row in **Best crafts** now shows Blizzard's full item tooltip (stats, TSM, Auctionator, and Craftonomics item tooltip lines) with Craftonomics' recipe breakdown and **Materials** list underneath.
- **TSM Sale Rate filter in Blizzard's Filter menu:** added a **TSM Sale Rate** (or **Your Sale Rate**) Min/Max % filter submenu inside Blizzard's native profession **Filter** dropdown with live Min/Max boxes, quick presets (`10%+`, `25%+`, `50%+`), **Clear**, and full integration with Blizzard's red `X` reset button.
- **Craft Queue — Track button & keep finished rows at 0:** added a **Track** button on each Craft Queue row (plus a right-click **Track recipe** checkbox) synced with Blizzard's native recipe tracker (`TRACKED_RECIPE_UPDATE`). Completed recipes now count down to **`0x`** (**Done**) instead of being auto-deleted, so you can bump them back up with `+` or remove them manually with `x` / **Clear**.
- **TSM Disenchant Value on item tooltips:** added **TSM Disenchant Value** (or Auctionator's **Disenchant Value**) on uncommon-to-epic weapons and armor — including soulbound gear — with material breakdowns while holding **Shift** (toggleable under **Options > Tooltips > Show disenchant value**).
- **Minimum sale rate for Best Craft tooltip:** added a **Minimum sale rate for best craft** (`Off` / `1%–100%`) slider under **Options > Tooltips** so **Best Craft** skips unrated or slow-selling recipes below your threshold.
- **Fixed Market Value tooltip with non-market TSM prices:** **Show market value** now displays **TSM Market Value** alongside **TSM Lowest Auction** (or any non-market TSM auction price) instead of hiding it whenever TSM is active.
- **Fixed OneForAll title-bar button conflict:** raised the **Craftonomics** and **List: Profit** title-bar buttons above `ProfessionsFrame.TitleContainer` so movable-window addons like **OneForAll** no longer swallow clicks and hovers on them.

5.25.1
- **Fixed session craft counting and panel craft count while switching recipes:** starting a multi-craft batch (such as **Create All**) and clicking another recipe while crafting now continues counting every completed craft and its profit in your **Session** total and **Ledger**, updates the panel's **Crafts** box to the running batch count, and restores the remaining count as it counts down if you switch back to the recipe while it is still crafting.

5.25.0
- **Craft Queue (WoW Forever):** keep track of crafts you plan to make in a movable, resizable **Craft Queue** window — open it from the minimap button's right-click menu, by right-clicking the new **Queue** button on the crafting panel, or with `/craftonomics queue`. Add recipes from the panel or by right-clicking a row in **Best crafts** (separate from your shopping list), track live ready/bank/missing status and estimated profit, click any recipe in the list to jump to it with its remaining count pre-filled, let completed crafts count down and clear automatically, and click **Shop for queue** to add all missing materials across every planned craft to your shopping list at once.
- **Higher of market and lowest (TSM price):** added **Higher of market and lowest** (`max(dbmarket, dbminbuyout)`) as a TSM price choice for materials and crafted items alongside **Lower of market and lowest**.
- **Fixed profession side-tab anchor error:** fixed a Lua error (`Cannot anchor to a region dependent on it`) when opening the profession window alongside another addon that anchors its own side tab below Craftonomics' Best crafts side tab.

5.24.2
- **Performance improvements:** reduced frame spikes and CPU usage while playing — cached repeated TSM price lookups for 5 seconds (cleared at the auction house and on updates), indexed scanned recipes for instant tooltip craft-cost lookups, skipped redundant login TSM saves when TSM's data hasn't changed, coalesced Patron Orders redraws while keeping cached plans when bag counts don't affect them, and deferred Best crafts repricing while the Best crafts window is closed.

5.24.1
- **Auto-open & take from bank (WoW Forever):** opening the bank while a shopping list item is stored there now automatically opens Craftonomics' shopping list, highlights banked rows in light blue (`Take from bank`), and lets you left-click them to move the needed amount straight from your bank into your bags (and closes the list again when you leave if the bank opened it).
- **Single combined download:** Retail and WoW Forever now share one combined release zip again (legacy `CraftProfit` settings migration still works if the old folder is installed).

5.24.0
- **Vendor & bank items on Craftonomics' shopping list:** vendor-priced items and (on WoW Forever) materials sitting in your bank are now added to Craftonomics' shopping list with clear icons and tags (`Vendor`, `In bank`, or `(N in bank)`). Clicking a bank-only item or a vendor item (when **Buy vendor items** prices it at a vendor) won't search the auction house, and moving a banked item into your bags checks it off automatically on WoW Forever.
- **Auto-open & buy at vendors:** talking to a vendor that sells a vendor item on your shopping list automatically opens the list, highlights the items that vendor sells in green (`Buy here`), and lets you left-click them to buy the needed amount directly (and closes the list again when you leave if the vendor opened it).
- **Refreshed Blizzard-style, resizable shopping list:** added dark bronze section headers with item counts, alternating row shading, and a footer summary. Away from the auction house, the shopping list window is resizable and remembers its size and position; at the auction house it stays locked to its docked size.

5.23.1
- **Dismissible recipe list warning:** left-clicking the non-profit recipe list warning banner in the crafting panel now dismisses it for the current mode (until you switch modes or reload), while right-clicking switches the recipe list back to **Profit**.

5.23.0
- **Market metrics source (`TSM` / `Craftonomics`):** added a **Market metrics** dropdown on the **Prices** options page (defaults to **TSM**) to choose whether sale rate, sold per day, market value, historical price, and trend come from **TSM** (falling back to Craftonomics when TSM has no data) or always from **Craftonomics'** own scans and sales history — independent of **Price addon**.
- **Clearer non-profit recipe list modes & panel warning:** **Crafting cost**, **Net skill-up cost**, and **Raw skill-up cost** in the profession recipe list now display in light blue (with a minus sign on costs) so they stand apart from green/red profit and loss. While the list isn't in **Profit** mode, the crafting panel shows a warning banner with an icon — click it to switch the list back to **Profit**.

5.22.1
- **Two-way craft amount sync:** changing the craft amount (via the `<` / `>` arrows, mouse wheel, or typing) or clicking **Create All** in Blizzard's profession window now updates Craftonomics' **Crafts** box and panel totals to match.

5.22.0
- **Buy vendor items dropdown & Vendor/AH icons:** replaced the auction house checkbox with a **Buy vendor items** dropdown (**Buy from Vendor**, **Buy from AH**, or **Cheapest**) in **Options** and on the crafting/order panel. Vendor-purchasable materials now show a Vendor or Auction House icon next to their name on the panel and in their tooltip so you can see at a glance where each one is priced and bought.
- **Price addon is now the master priority setting & live Auctionator refresh:** **Price addon = Automatic** now always uses **TSM → Auctionator → Craftonomics' scan** (regardless of **Auction house → Price with**). Material tooltips now show which price source priced each item, and Craftonomics refreshes automatically (and updates **Freshest prices**) as Auctionator scans or looks up items.
- **Fixed WoW Forever character names in Ledger & Best crafts:** fixed a bug where new Ledger entries fell back to `"Name-"` on WoW Forever, retried character identification if the surname wasn't ready at login, and formatted WoW Forever's two-part names with a space (e.g. `Arch Fighter`) instead of a hyphen.

5.21.0
- **Use cooldown crafts for materials (WoW Forever):** added a **Use cooldown crafts for materials** checkbox (off by default) in **Options** and on the crafting panel right under **Buy vendor items on the auction house** when **Craft myself** or **Cheapest way** is active. Both strategies skip cooldown-locked recipes (such as Alchemy transmutes and Mooncloth) while this is off, and turning it on lets either strategy craft and price those materials while still preferring non-cooldown recipes (like *Smelt Gold* over *Transmute: Iron to Gold*) when your character knows both.

5.20.2
- **Cheapest way skips cooldown crafts (WoW Forever):** cooldown-locked recipes (such as Alchemy transmutes and Mooncloth) are no longer used by the **Cheapest way** crafting strategy so they don't unrealistically skew material costs. When a character knows both a cooldown recipe and a non-cooldown recipe for the same material (like *Smelt Gold* and *Transmute: Iron to Gold*), the non-cooldown recipe is always preferred.

5.20.1
- **Crafts box arrows & Max fill:** added `<` / `>` stepper arrows (Shift-click for 10) and mouse-wheel scrolling to the panel's **Crafts** box, and clicking **Max** now fills that craftable amount into the **Crafts** box so the panel updates and counts down as crafts finish.
- Fixed: on the **Sell** tab, advancing to a non-commodity item (such as a recipe, pattern, or gear) right after posting an item no longer falsely shows **"None for sale right now."** or leaves **Post** disabled when active listings exist.

5.20.0
- **Recipe list Profit / Cost / Skill-up toggle:** switch what shows on the right of each row in Blizzard's profession recipe list using the new **List: Profit** button at the top left of the profession window (or **Recipe list shows** in Options). Left-click cycles between **Profit** and **Crafting cost** on Retail — and **Profit**, **Crafting cost**, **Net skill-up cost**, and **Raw skill-up cost** on WoW Forever (right-click to pick directly). Helpful while leveling a profession, including enchants and recipes with no auction price.

5.19.0
- **Vendor price floor for sale proceeds:** when an item's vendor sell value pays more than its net auction house proceeds (after enabled fees), Craftonomics now uses the vendor sell price with no auction house fees instead. Items with no auction house price continue to show as unpriced rather than falling back to vendor price. On by default; toggle with **Use vendor price as minimum sale price** on the Prices options page.
- **Subtract expected AH deposit as a fee (optional):** turn on **Subtract expected AH deposit** on the Prices options page (off by default) to deduct expected lost auction house deposits across relistings right alongside the 5% auction house cut across the panel, break-even price, Best crafts, All recipes, Recipe Profit tooltips, and Craft vs AH tooltips. Pick which duration to estimate with **Expected deposit duration** (**Sell tab's duration**, or `12h` / `24h` / `48h` on Retail and `2h` / `8h` / `24h` on WoW Forever).
- **Standalone Best crafts opening, Profession dropdown, and All recipes button:** opening Best crafts from the minimap button, minimap menu, or `/craftonomics best` now opens the Best crafts window by itself without opening Blizzard's profession window — clicking a recipe row opens the profession window straight to that recipe. Switch between your character's professions with the new **Profession** dropdown, or jump straight to **All recipes** with the new button in the bottom bar.
- **All recipes Columns picker (up to 6 optional columns):** click **Columns** next to Filters (or right-click any column header) to choose up to 6 optional columns alongside **Item** and **Net Profit** — including **Sale Each**, **Return**, **Gold/day**, **Exp. Deposit**, **Trend**, and **Listed** — with a live `N/6` counter that greys out unselected columns at `6/6`, plus **Default columns** to reset.

5.18.0
- **Standalone, resizable Best crafts window and text size:** Best crafts now opens in its own movable, resizable window alongside your crafting window so you can browse recipes side by side. Drag its bottom-right corner to resize it, pick your **Text size** (`12pt`–`20pt`) inside the window or in Panel options so item names aren't clipped, and use **Reset** in Panel options to restore the default size and position.
- **Market Value, Trend, Lowest vs Market and Heatmap without TSM:** Craftonomics' scan now keeps 60 days of daily prices and reads **Auctionator** scan history too, bringing 14-day **Market Value** (with extreme outliers filtered out), **Trend**, **Lowest vs Market**, and a listed-value **Heatmap** even when you don't use TSM.
- **Your Sale Rate (without TSM):** Craftonomics now tracks your 60-day personal sale rate (`sold / (sold + expired)`) automatically from sold and expired auction house mail (excluding cancellations, and stored separately so clearing the Ledger keeps it). **Your Sale Rate** appears on item tooltips, the crafting panel, Best crafts, All recipes, the Sell tab, and the Heatmap, and works with **Weigh best craft by sale rate** once you have at least 3 finished auctions.
- **Price addon controls metrics & Freshest prices:** **Price addon** now controls which addon supplies **Market Value**, **Trend**, **Lowest vs Market**, **Sale Rate**, **Sold per Day**, and the **Heatmap**, even when TSM is loaded. Picking **Freshest prices** automatically sets both TSM price types to **Lowest auction right now** so live scans and TSM match cleanly.
- **Craft vs AH on item tooltips:** shows your crafting profit (after the 5% auction house cut when enabled) as a share of craft cost — **Craft +27%** in green when crafting profits, **Buy -21%** in light blue when crafting loses gold, or **Even** within 3%. Turn it off with **Show craft vs AH** on the Tooltips options page.
- **Expected AH deposit (optional):** new **Show expected AH deposit** options on the Tooltips and Panel pages (off by default) estimate the auction house deposits lost across relistings based on TSM's or your personal sale rate (once you have 3+ finished auctions), since the final sale refunds its deposit.

5.17.0
- **Craft cost on item tooltips:** hovering any craftable item now shows **Craft Cost**, what the materials to craft one of it cost, right under the auction house price so you can compare crafting against buying at a glance — even on characters without that profession (such as gatherers). It follows your **Crafting strategy** (**Buy missing**, **Craft myself** or **Cheapest way** on WoW Forever; **Highest rank**, **Use what I own** or **Cheapest materials** on Retail) and your **Price addon** (TSM, Auctionator or Craftonomics' scan). Hold **Shift** over a stack in your bags to see the craft cost for the whole stack. Turn it off with **Show craft cost** on the Tooltips options page.

5.16.0
- **Learned patron bag and Moxie values:** Craftonomics now learns what drops from **Artisan's Consortium Payout** bags and 600-Moxie **Surplus Reagents** bags as you open them, priced live from the auction house. Hover a bag or Artisan's Moxie reward on the Patron tab or order panel to see its drop rates, average quantities, and estimated value; right-click one (or type `/craftonomics bags`) to view or reset your learned history. Turn on **Count estimated value of patron bags and Moxie** in Patron orders options or the Patron tab's gear menu to include those estimates in order profits, sorting, and shopping buttons (off by default, so profits keep counting real gold alone). Patron orders now also recognize knowledge rewards across all eight Midnight crafting professions.
- **Crafting and concentration strategy hierarchy:** your **Crafting strategy** now always takes priority over your **Concentration strategy** (with **Cheapest materials** ignoring concentration choices and **Use what I own** only picking among mixes with the same out-of-pocket cost). When using concentration on the crafting page, profitable mixes are now preferred over losing zero-concentration mixes, and switching strategy or toggling **Concentrate** updates the form right away.
- Fixed: in the **Ledger**, items you posted on the auction house now sync directly when you visit the auction house and when you confirm a post, keeping the **Posted** column, **On the auction house** total, and **Check what I have** accurate.
- Fixed: on the **Patron** tab, **Next order** no longer stays stuck busy after claiming an order, and the Patron order list recovers cleanly if the game's orders tab stalls while loading.
- Fixed: recipes you learn while the profession window is closed now show their profit on the recipe list without reloading, and Bind-on-Equip raid and world gear drops now reliably show their auction house price and accurate **Vendor Sell** value on tooltips.

5.15.1
- Fixed: mass disenchanting your own crafts runs much faster without freezing on large ledgers.
- Fixed: taking back a Ledger write-off only restores that item's rank instead of undoing other ranks as well, and Enchanting Vellums reliably use their vendor price.
- Fixed: forgetting a character removes its saved proc data too, Best Crafts' concentration **Per point** value accounts for your expected procs, and background layout work is skipped while the crafting window is closed.

5.15.0
- **Break-even price on the panel:** each craft now shows the lowest auction house price per item that doesn't lose gold (after the 5% cut when enabled). Hover it to compare the plain break-even price with the lower break-even price counting your average procs.
- **Can craft now filter:** Best crafts now has an independent **Can craft now** filter option, so you can list only the recipes you have the materials for right now.
- Fixed: Resourcefulness expected savings now learn from the actual gold saved per craft instead of treating every proc as a fixed share of materials.
- Fixed: Ledger sales matching ignores cancelled auctions, expired auctions, and posts from other characters, and auction house deposits for non-stackable gear use the vendor-sell deposit rate.
- Fixed: **Freshest prices** now recognizes Auctionator scans taken across midnight, the minimap button still opens Cooking when your primary profession slots are empty, and **Forget** works on WoW Forever.

5.14.0
- **Prices for Hoard Value:** Hoard Value 1.6.0 and later can value your bags, bank and warband bank with Craftonomics' prices, from wherever Craftonomics' Price addon option says, its own auction house scans included.
- Fixed: the **Recipe Profit** line on a recipe's tooltip showed a loss as the wrong amount, for example 83s for a loss of 16s 66c. A loss now shows with a minus: -16s 66c.

5.13.0
- **Recipe profit on recipe tooltips:** the tooltip of a recipe you can learn (a pattern, plan, schematic...) gets a **Recipe Profit** line: what one craft of the recipe it teaches makes, in green, or loses, in red, whether or not you know the recipe. Under it is what the recipe makes. It's priced as the All recipes window prices it: the materials bought and what the craft makes sold; on Retail at the rank picked in that window. Its return and TSM sale rate show under it as **Best craft's return** and **Best craft's sale rate** say. Recipes with no price for what they make or for one of their materials have no line, nor do ones that make an item bound when picked up, nor enchanting formulas on WoW Forever. Turn it off with **Show recipe profit** on the Tooltips options page.

5.12.2
- **Lowest vs market follows Freshest prices:** with **Freshest prices** as your Price addon, the tooltip's lowest vs market line now compares the newest lowest price known with TSM's market value: TSM's, a scan's, or one you just looked up at the auction house. When that price comes from a scan and not from TSM, the line is called **Lowest vs TSM Market**.
- **My auctions: rows you can read.** The grey line under each auction was cut off. Each row now has your price on one line, and under it what others ask and how many come before yours.

5.12.1
- **Ledger: On the auction house.** The second total, Waiting to sell, is now **On the auction house**: only what you posted and hasn't sold, for what you posted it for after the cut. What you still have and haven't posted is **Not posted**. The bar splits into Sold, Posted, Not posted, Used and Gone, each row has a **Posted** column, and an item's status says **On the auction house** or **Not posted**. An auction counts until it sells, you cancel it or its time is over. Auctions from before this version count as up for the longest posting time, so the first day can be off.
- **Ledger: totals that add up.** Profit so far, On the auction house and If it all sells now count the same crafts: the ones with a materials cost on record. **If it all sells** is the profit so far plus what the posted items would make. Hover a total for its sum line by line. Crafts with no cost on record are left out of the totals; the footer says how many, and the tooltips what they sold for and what's left of them.

5.12.0
- **Max button on the panel:** left of the Craft button, **Max** starts as many crafts as your materials make, as the game's Create All button does. It says how many, like **Max 30**, and is greyed out when the game's button is.
- Fixed: on the panel, a material you had enough of showed no tooltip. Every material row now shows its item on hover.

5.11.0
- **Materials in your bank (WoW Forever):** crafting there only takes what's in your bags, so the panel's material rows now count your bags, like the game's own window. A material your bags are short of shows what your bank holds after its count, with a bank mark: in orange when bags and bank together are enough, and a line under the materials says to take them out of the bank. Hover a row for how many are in each. The shopping list still counts your bank, so nothing in it is bought again.
- **A looked-up price counts everywhere:** picking an item on the Sell tab asks the auction house what it's listed for right now. When your prices come from Craftonomics' own scan or from **Freshest prices**, that lowest price is now the item's price everywhere: the Sell list's Price column, the panel, Best crafts and tooltips. The same goes for items My auctions checks, and stackable items the game's own window lists.
- **Scan is in progress:** while Craftonomics' price scan runs, the auction house takes no new auctions or cancels. The Sell and My auctions tabs now say so, with a **Stop scan** button beside the notice that ends the scan and keeps the prices it read.

5.10.0
- **Return:** on the panel, under a craft's profit or loss: the profit as a share of what the materials cost, like **+25%** in green (every 100 gold of materials makes 25 gold) or **-5%** in red. A low return leaves little room: a small change in prices turns the craft into a loss. Not on crafting orders.
- **Return column in Best crafts:** the same number for every recipe. Click its header to sort by it; it's in each row's tooltip too. It shows by default on WoW Forever; on Retail, right-click a header to pick it.
- **Best craft's return:** on a material's tooltip, hold **Shift** to see the best craft's return under the Best Craft lines. **Best craft's return** on the Tooltips options page shows it always, or never.
- **Weigh best craft by return:** a new option on the Tooltips options page, off by default. With it on, when the best craft is picked, a recipe's profit counts for more the higher its return and for less the lower: as it is at a return of 25%, double at 50%, half at 12.5%, and never more than four times. So a craft that risks little gold for its profit can beat one that makes more from costly materials. The line still shows the craft's real profit. With **Weigh best craft by sale rate** on as well, both count.

5.9.1
- **Close button on the panel:** an **X** in the panel's top right corner closes it. The Craftonomics button at the top of the profession window opens it again.
- The **Open with the profession window** tick box is back at the bottom of the panel.

5.9.0
- **Freshest prices:** a new choice under **Price addon** in the options. It prices with whichever is newest: TSM (its desktop app's last download), Auctionator's last scan, or Craftonomics' last full scan. An item the newest one didn't see takes the next newest's price. With TSM loaded it only applies where the TSM price type is **Lowest auction right now**, for materials, crafted items or both, since that's the price a scan gives too; with any other TSM price type, prices come as with Automatic. The footers of the panel and the Best crafts list say which one is in use and how old it is.
- With Freshest prices, Craftonomics' scan starts by itself when you open the auction house, at most once an hour, unless Auctionator does the pricing there. A scan made with TSM in the game doesn't count as a newer TSM price.
- Fixed: after Craftonomics' price scan finished, the Best crafts list kept its old prices until you opened it again. It now uses the new prices right away, and so do the profits on the recipe list and the Best Craft line on tooltips.

5.8.0
- **Best Craft follows chains:** on a material's tooltip, the Best Craft line now also looks at what its crafts go into. When what a recipe makes goes into another recipe that makes more, like Heavy Stone into Heavy Blasting Powder and that into a bomb, the line shows that last recipe's profit, and the crafts on the way are listed under it in order, each set in further than the one before. Chains go up to four crafts.
- **Weigh best craft by sale rate (with TSM):** a new option on the Tooltips options page, off by default. With it on, when the best craft is picked, a recipe's profit counts in full when what it makes has a TSM sale rate of 70% or more, and for less below that, in proportion: at 35% it counts for half. So a craft that sells well can beat one that makes more but rarely sells. The line still shows the craft's real profit.

5.7.0
- **Best Craft on material tooltips:** a material's tooltip now shows the most profitable recipe this character knows that takes it: the profit of one craft on a **Best Craft** line, and under it the profession's icon and what the recipe makes. It's the Best crafts list's profit, so it follows your crafting strategy, and it only shows when that recipe makes a profit. A profession's recipes count once you've opened its profession window on this character. Turn it off with **Show best craft** on the Tooltips options page.
- **The best craft's sale rate (with TSM):** hold **Shift** to also see the TSM sale rate of what that recipe makes. Outside your bags, hold Shift first, then hover the item. **Best craft's sale rate** on the Tooltips options page shows it always, or never.

5.6.0
- **Profit on the recipe list:** every recipe you know now shows what one craft makes at the right of its row in the profession window's own recipe list, green for a profit and red for a loss. It's the Best crafts list's profit, so it follows your crafting strategy. Grey with a **?** means a material has no price, so the profit is too high. The numbers take a moment to fill in the first time you open a profession. Turn it off with **Show profit on the recipe list** in the options.
- **Disenchant value:** for a recipe that makes a weapon or armor, the panel shows what disenchanting it gives on average (**Disenchant value**) and what that leaves after the materials (**Profit if disenchanted**). When disenchanting makes more than selling, a **Disenchant advantage** line says how much more. The value comes from TSM or Auctionator. On WoW Forever, hover the lines for each material the item can disenchant into, with its chance and how many. Turn it off with **Show disenchant value** on the Panel options page.
- **Disenchanting in the Ledger:** each material a disenchant gives you is on record as a craft, marked **from disenchanting**, and waits to sell like any other. When what you disenchanted was something you crafted, that item counts as used, and what it cost to make becomes the cost of the materials. Anything else you disenchant cost nothing to make, so all its materials sell for is profit.
- **Market details:** the sale rate, the trend, the High AH deposit warning and the disenchant lines now sit together under a **Market details** heading at the bottom of the panel. Click the heading to close or open it; it stays as you left it.
- **Sale proceeds and Material cost:** the panel's **Sells for** line (**Gross profit** on WoW Forever) is now **Sale proceeds**, with a **Material cost** line under it. On the crafting page, the materials' total moved there from the **Your materials** heading. The concentration and Per skill-up lines now come after your materials.
- **Panel look:** a warmer, solid background and a softer profit box.
- Changed: the **Open with the profession window** tick box is no longer at the bottom of the panel. The option is still in the options, on the Panel page.

5.5.0
- **A new Ledger:** the Ledger window is rebuilt to show at a glance whether your crafting pays. Three totals at the top: **Profit so far**, **Waiting to sell** and **If it all sells**. A bar shows where the gold you put into materials went: sold, waiting to sell, used in your own crafts, or gone. Three highlights name your **best earner**, what's **not selling**, and what sold **furthest under its forecast**; click one to see only that item.
- **One row per item:** how many you made and sold, how many are gone and how many are left, the profit, and **How it's going** in a few words, like **Selling well**, **Not selling for 5 days** or **28% under its forecast**. Click an item to open it on its crafts. The tabs are now **Crafting** and **Purchases**. Hovering an item shows the game's own tooltip of it, followed by the numbers the old Performance tab had.
- **The Ledger knows where your crafts go:** something you crafted and then sold to a vendor counts as sold, for what the vendor paid. What you used, destroyed, mailed, traded or put in the guild bank counts as **Gone**, with no profit or loss, and no longer waits to sell forever.
- **Check what I have:** a new button in the Ledger compares what's on record as left of your character's crafts with what it really has, and offers to write off the rest. Right-click an item to write off what's left of just that one, or to take its write-offs back. Run the check on each of your crafters.
- The Ledger opens on the character you're on. **All characters** is in the dropdown.
- **High AH deposit warning:** when the auction house deposit for what you're crafting is 25% or more of the profit, and with TSM the item's sale rate is under 60%, an orange **High AH deposit** line on the panel shows it. You only get a deposit back when the auction sells.
- Removed from the Ledger: the daily chart and the totals by type, profession and character. The dropdowns at the top still filter by those.

5.4.0
- **Craft button on the panel:** under your materials, at the right of the Shopping list button, a **Craft** button starts the crafts for the number in the **Crafts** box, as the game's Create button does. It says how many, like **Craft 5**, and when you can't craft it's greyed out and its tooltip says why.
- **Have and need on materials:** each material now starts with how many you have of how many the crafts take, like **2/5**, in green when that's enough. A material you're short of is red, on a row tinted red.
- **The Crafts box counts down:** each craft you finish takes one off, down to 1, so the panel shows how many are left to make and the materials for those.
- **Back to the recipe you came from (WoW Forever):** after you click a material you craft yourself to open its recipe, a **Back to** row at the top of the panel returns to the recipe you came from. The material's Crafts box starts on what you're short of for the crafts you were looking at, and going back puts the first recipe's number back.
- Fixed on WoW Forever: clicking a material you craft yourself could fail with "Couldn't open the profession that makes ... right now."

5.3.0
- **Heatmap in All recipes (with TSM):** a new dropdown at the bottom right of the All recipes window shows the recipes as a heatmap instead of a list: **Heatmap: crafted items** or **Heatmap: materials**. Every item is a tile. Its color is TSM's trend: red when the item's market value is below its historical price, green when it's above. Its size is the gold of the item sold in a day. Crafted items are grouped by profession, materials by what kind of item they are.
- Click a group to see only its items, and right-click or **Back** to return. Hover a tile for its trend, market value, historical price, sales and TSM sale rate. Items too small for a tile of their own share a **more** tile. The search, the profession and the filters apply to the heatmap too.

5.2.2
- Fixed: after you pressed Shift over an item's tooltip, right-clicking an item in your bags to use it, like a recipe, could fail with the error "AddOn 'Craftonomics' tried to call the protected function 'UNKNOWN()'".
- Changed: in the bank, a stack's tooltip no longer changes while you hover it. Hold **Shift** first, then hover the stack, to see the whole stack's amounts. In your bags it still changes as you press Shift.

5.2.1
- Changed: the **TSM Lowest vs Market** line on item tooltips now says **Cheap** or **Expensive** instead of Buy or Sell, like **Cheap -18%** or **Expensive +12%**.

5.2.0
- **Lowest vs market on item tooltips:** with TSM, a **TSM Lowest vs Market** line shows how far the item's lowest auction is from its market value, with a hint: **Buy -18%** in green when it's 3% or more below, **Sell +12%** in light blue when it's 3% or more above, and **Even** in between. It shows while someone has an auction up. Turn it off with **Show lowest vs market** on the Tooltips options page.
- **Whole stack on Shift:** for a stack in your bags, item tooltips now show the amounts for one. Hold **Shift** to see what the whole stack sells for at a vendor and on the auction house, and its AH deposit.
- Fixed: on WoW Forever, the sale rate's description said it's your own server's market. TSM's sale rate counts every ruleset of your region together (Normal, PvP...), and the Tooltips options and the Best crafts column now say so.

5.1.0
- **Buy vendor items on the auction house, on the panel:** the option is now also a checkbox on the panel, under the crafting strategy, so you can switch it without opening the options. Ticked, materials a vendor sells (thread, flux, vials...) are priced at the auction house and go on the shopping list. Unticked, they're priced at the vendor. It shows on the crafting page and on crafting orders you bring materials to.

5.0.1
- **New logo:** Craftonomics has a new logo. It shows on the button on the side of the auction house window and, on WoW Forever, on the Best crafts tab.

5.0.0
- **Craft Profit is now Craftonomics.** Several addons on CurseForge have almost the same name, and on WoW Forever Craft Profit couldn't be installed together with two of them. The new name ends the mix-ups. Everything works as before; only the name changed, also where it shows in buttons and options, like **Use Craftonomics Reagents**.
- **Commands:** `/craftprofit` is now `/craftonomics`, or `/cn` for short.
- **On Retail, your settings and history come along.** For that, the update adds a second line to your addon list, **Craftonomics: old Craft Profit settings**. Leave it on; it goes away in a later update.
- **On WoW Forever, your settings and history start fresh:** your options, the Ledger and the recipes Best crafts had saved. Open Best crafts once for each profession to bring its recipes back.

4.8.0
- **All recipes on Retail:** the All recipes window now works on Retail too. It lists every profession's recipes that make something you can trade, whether or not one of your characters knows them, with what the materials cost, the **Gross Profit** and **Net Profit** of one craft, and with TSM the **TSM Sale Rate** and **Sold per Day**. Open it from the minimap button's right-click menu or with `/craftprofit recipes`.
- **One expansion at a time:** on Retail, a dropdown picks the expansion, starting on the newest.
- **Pick the rank:** on Retail, recipes with ranks are priced at their **highest rank with the best materials**, or at their **lowest rank with the cheapest**. Nobody's skill is there to say which rank a craft would come out at, so you choose. The rank shows after each item's name. Multicraft, resourcefulness and concentration aren't counted, and an enchant is priced as the scroll it makes.
- **Enchants in All recipes (WoW Forever):** the window lists every enchant too, with the skill it needs and what its materials cost. An enchant makes nothing to sell there, so it has no profit or sale rate, and the profit and sale rate filters leave it out.
- Fixed: on WoW Forever, enchants showed a question mark in Best crafts and counted an Enchanting Vellum they don't use, so the panel and Best crafts had their cost 10 silver too high and the shopping list asked for a vellum. They now show a scroll and cost what their materials cost. Their profit shows a dash, and **Per skill-up** is their materials alone.
- Fixed: clicking **Next order** on the Patron tab as fast as you can could leave a step hanging. The button now greys out for a moment after each click and each time its step changes.

4.7.0
- **All recipes (WoW Forever):** a new window with every profession's recipes that make something you can trade, whether or not one of your characters knows them. Each one shows what its materials cost, in red, the **Gross Profit** and **Net Profit** of one craft at today's prices, and with TSM the **TSM Sale Rate** and **Sold per Day**, so you can see what's selling. Open it from the minimap button's right-click menu or with `/craftprofit recipes`.
- **Search and filter it:** search by item, recipe or **material**, so **Copper Bar** lists everything made from Copper Bars. Pick a profession, and click **Filters** for **Only profitable**, a **Min Net Profit** in gold, silver and copper, and a lowest and highest **TSM Sale Rate**. The filters are remembered.
- **Sort it by up to three columns:** click a header to sort by it, then Shift-click a second and a third. Their names turn gold, light blue and light green.
- **Skill:** a column with the skill each recipe needs, in orange. The game doesn't say it for recipes a trainer teaches; those show the skill where the recipe turns yellow, in yellow.
- **Trend (with TSM):** how far an item's market value is from its historical price, like **-20%** in red or **+14%** in green: the number TSM's own tooltip shows beside its market value. It's a **TSM Trend** line on item tooltips (turn it off with **Show trend** on the Tooltips options page), a **Trend** line on the panel, and a **Trend** column in Best crafts. That column shows by default on WoW Forever; on Retail, pick it under Columns.
- **Sort the Sell list:** click **Item**, **Price**, **Sale rate** or **Amount** above the Sell tab's list to sort by it, and click again to reverse. Items with no price or no sale rate go last.
- Changed: the Sell list is one list. Its sections (Your crafts, and one for each kind of item) are gone, with their folding and dragging. Your favorites still come first, marked with a star.
- **Open the panel yourself:** a **Craft Profit** button at the top of the profession window opens and closes the panel. Untick **Open with the profession window**, at the bottom of the panel or in the options, and the panel stays closed until you click that button.
- The minimap button's menu has an icon on its Shopping list, Ledger and All recipes lines.

4.6.0
- **Crafts box:** on the crafting page, a **Crafts** box over the profit sets how many crafts the panel is for. Type a number and the profit, the sale price, your materials and what they cost, the **Shopping list** button and the concentration line all follow it. The profit shows **x10** after its name. The box goes back to 1 when you pick another recipe. It's each craft at today's prices, times the number, so buying or selling a lot at once can make it less.
- **The game's amount box follows it:** the amount box next to Create gets the same number, up to what you can make with the materials you have, so Create makes that many.
- **Cheapest way (WoW Forever):** a new crafting strategy, a mix of Buy missing and Craft myself. Each material you know the recipe for is crafted or bought, whichever costs less, at every step down. The shopping list buys what that takes, and only the materials that come out as crafted get the hammer.
- **Net profit and Gross profit (WoW Forever):** the panel's main line is now called **Net profit** (or Net loss), and **Sells for** is now **Gross profit**. The numbers are the same.

4.5.1
- Fixed: adding a recipe's materials to the shopping list twice doubled them. Adding for the same recipe again now only adds what the list doesn't have for it yet: 10 crafts after 5 adds the difference, and the same amount again adds nothing. For more crafts, pick a bigger amount. Other recipes still add to the amounts on the list.
- The **Shopping list** button's menu says when a line's materials are on the list already, or how many more it would add.
- Fixed: on the Patron tab, adding an order that's already on the shopping list doubled its materials, also through Add profitable or Add all.
- On the Patron tab, **Shift-click** on an order's cart takes off what the order put on the list after you log out and back in too.

4.5.0
- **Concentration strategy:** Optimize concentration is now a **Concentration strategy** with three choices, for crafts and orders that spend concentration. **Cheapest materials** (default): the cheapest ones, whatever concentration they take. **Least concentration**: what Optimize concentration did. **Most gold per point** (new): the materials that earn the most gold for each concentration point, so cheaper materials win when what they save is worth the extra concentration. If you had Optimize concentration on, you start on Least concentration.
- **Where to set it:** a dropdown on the panel, under Crafting strategy on the crafting page and on orders with a minimum quality. Also in the options and in the gear under the Patron tab's list. The Optimize Concentration checkbox on the crafting page and the order form is gone. On the crafting page the dropdown is faded while it can't change anything (Concentrate is off, or only one combination of materials makes the rank), and its tooltip says why.
- **Per point in Best crafts** follows the concentration strategy: it counts the materials the strategy picks.
- **Rewards with no price:** on a crafting order, a reward that can be sold but has no price gets its own line saying **no price**, instead of sitting with the rewards that don't sell.
- **Empty Best crafts list:** it now says why it's empty: with **Use what I own**, you have every material for none of the recipes, or nothing matches the search and the filter.
- Fixed: a white line from the crafting window's quality bar showed through the Best crafts list.

4.4.0
- **A new look for the panel:** the crafted item's icon and the recipe's name lead the panel, with what it makes under them. The profit or loss stands in a box of its own, green for a profit and red for a loss. Section headings have a gold line under them, every other material is on a faint stripe, and the session line sits in a strip at the bottom.
- **Sale rate in color:** TSM's sale rate is colored by how well the item sells, from red for one that hardly sells, through yellow, to green for one that always does. That goes for the panel, Best crafts, the Sell list and item tooltips.
- **Sale rate on Retail:** with TSM, Best crafts has a **Sale rate** column beside Sells/day, and the panel shows the sale rate in place of sells per day. On Retail it counts your whole region. Alts on saved TSM prices keep sells per day, which is what those carry.
- **Open a material's recipe (WoW Forever):** with **Craft myself**, a material you craft yourself has a hammer after its name on the panel, in place of the word "crafted". Click it to open its recipe, in its own profession's window when it belongs to another profession.

4.3.1
- Fixed: after you opened Craft Profit's options, the game's own options could show the error "AddOn 'CraftProfit' tried to call the protected function 'IsUserOAuthed()'".

4.3.0
- **Sale rate in the Sell list:** with TSM, every item in the Sell tab's list shows TSM's sale rate, the share of its auctions that sell, between its price and its amount.
- **Column names in the Sell list:** **Item**, **Price**, **Sale rate** and **Amount** above the list. Craft Profit's auction house window is a little wider and taller to fit them.
- **Not first in My auctions:** an auction says **Not first** when nobody asks less than you, but others at your price are listed before yours, and its line says how many, like **5 before yours at this price**. Undercut auctions also say how many come before them. A **+** after the number means there are more than that. **Cancel next undercut** leaves Not first auctions alone.
- Removed: the Sell tab's own list of what the picked item is listed for, with the picked item's line above it. It showed up when the game's sell page wasn't showing the item. The game's sell page still lists them, and the price is still filled in from the lowest one.

4.2.0
- **Auctionator or Craft Profit at the auction house:** with Auctionator installed, you choose which of the two you use there, on the new **Auction house** options page. **At the auction house, use** sets it for everything at once. Under it, **Shop with**, **Sell with**, **Cancel with** and **Price with** set each part on its own, and the first one reads **Custom** while they differ. Craft Profit's window only has the tabs for the parts set to Craft Profit.
- Changed: with Auctionator installed, everything starts on Auctionator, so Craft Profit's window and its button on the auction house are gone until you pick Craft Profit under **At the auction house, use**. If you already had Craft Profit under **Shop with**, everything starts on Craft Profit. Without Auctionator nothing changes: Craft Profit does all of it.
- Changed: **Shop with**, **Open at the auction house** and **Default posting time** moved from the Shopping list options page to the Auction house page.
- Fixed: typing in the search box of the game's options could show the error "AddOn 'CraftProfit' tried to call the protected function 'IsUserOAuthed()'". Craft Profit's option buttons, like **Clear**, are no longer found by that search; its checkboxes and dropdowns still are.

4.1.0
- **Sort Best crafts by two columns:** click a header to sort by it, then Shift-click another to sort by that one second, for recipes that are equal on the first. The first header turns gold and the second light blue. Shift-click a header that's already sorting to reverse just that column. A plain click goes back to one column.
- **Prices in the Sell list:** every item in the Sell tab's list shows what one sells for, from your price addon or Craft Profit's own scan.
- **Selling from your bags opens the Sell tab:** right-click an item in your bags at the auction house, or drag it onto the game's sell page, and Craft Profit's window switches to the Sell tab with that item picked. Before, this only worked while the Sell tab was showing.

4.0.1
- **Sell from your bags:** right-click an item in your bags at the auction house, or drag it onto the game's sell page, and the Sell tab picks it too, with its price and amount filled in. It works while the Sell tab is showing.
- The Sell list scrolls to the item that's picked.
- Fixed: ammunition on the Sell tab got no price, with the message "None of your item level for sale right now."

4.0.0
- **No price addon needed:** Craft Profit can now scan the auction house for prices itself. With neither TSM nor Auctionator installed, the scan starts by itself when you open the auction house, at most once an hour, and chat says when it starts and when it's done. With TSM or Auctionator, their prices still come first, and a scan you start yourself fills in items they have no price for. Start one with **Scan now** on the new Prices tab or `/craftprofit scan`. New options: **Scan when I open the auction house**, and **Craft Profit's scan only** under **Price addon**.
- **Auction house window:** Craft Profit's own window opens beside the game's auction house window, with four tabs: **Shopping list**, **Sell**, **My auctions** and **Prices**. A button with Craft Profit's logo on the side of the auction house window opens and closes it. It opens by itself when your Craft Profit shopping list has something on it, or when Auctionator isn't installed; turn that off with **Open at the auction house** in the options.
- **Craft Profit's own shopping list:** a third choice under **Shop with**, and where the Shopping list button adds materials when Auctionator isn't installed. The Shopping list tab shows what you still have to buy and what it costs. Click a material to show it at the auction house with the amount to buy, right-click to take it off. Materials come off the list as you get them. Away from the auction house, open it from the minimap button's menu or with `/craftprofit shop`.
- **Sell tab:** everything in your bags that can be auctioned: your favorites, your own crafts, then the rest by kind of item. Pick an item and the price starts at the lowest listing (it's left empty when a vendor pays more than that) and the amount at all you have. **Post** puts the auction up and moves on to the next item. The game's own sell page is filled in with the same auction, and a price, amount or duration you change there changes in the tab too. Search the list by name, right-click an item to make it a favorite or hide it, click a section's name to fold it away, and drag it to change the order. **Default posting time** in the options sets how long auctions last.
- **My auctions tab:** your auctions with the lowest price anyone else asks, and which of them are undercut. **Cancel** takes one down, and **Cancel next undercut** works through the undercut ones, one for each click.
- Changed: the Shopping list button's menu now opens with a **right-click**. It was Shift-click.
- Changed: with TSM and no Auctionator, the Shopping list button now adds to Craft Profit's own shopping list. To get the TSM search back, pick **TSM search to copy** under **Shop with**. The button also shows now when neither addon is installed.

3.11.3
- **Vendor Sell** on item tooltips also shows what a vendor pays for the whole stack in your bags.

3.11.2
- Fixed: hovering a recipe at a vendor showed the TSM price and sale rate of the item it makes, not of the recipe.

3.11.1
- Fixed an error when opening the options during combat ("tried to call the protected function 'OpenSettingsPanel()'"). The options now open as soon as the fight ends.

3.11.0
- **Sale rate on item tooltips:** with TSM, a **TSM Sale Rate** line shows the share of the item's auctions that sell. On WoW Forever your region is one server, so it's your own market. Turn it off with **Show sale rate** on the Tooltips options page.

3.10.0
- **Lower of market and lowest:** a new choice for the TSM prices of materials and crafted items. It takes TSM's market value or the lowest auction, whichever is lower. For crafted items it's the careful choice: to sell now you'd have to match a cheaper auction, and high listings that aren't selling don't count. For materials it can show them cheaper than you can buy them right now.

3.9.1
- Fixed: hovering some items could show the error "bad argument #1 to 'DoesItemExist'".

3.9.0
- **Sale rate on the panel:** with TSM, a line under **Sells for** shows how much of the item's auctions sell on WoW Forever, or how many sell a day on Retail. These are the same numbers as in Best crafts.
- **Used column in the Ledger:** the Performance tab shows how many of each item went into your own crafts. That's why an item can show a profit with none sold.
- **Older months in the Ledger:** crafts from more than 90 days ago show on the Overview as one line per month, with their crafts and profit.
- **Per skill-up** on the panel only shows when the recipe can still give a skill-up.
- Fixed: a craft made while the panel showed another recipe, like a queue still crafting while you looked at something else, got that recipe's cost and forecast in the Ledger. So did crafts made from another addon's crafting window. These crafts now say their materials cost isn't known, and are left out of profit.
- Fixed: a crafting order made without the panel showing counted in the Ledger as a regular craft that never sold.
- Fixed: with **Craft myself** on WoW Forever, a material you crafted and then used in another craft counted its profit twice in the Ledger. From now on it counts once, in the craft it went into.
- Fixed: sales were missed when their "Auction successful" mail was over 14 days old by the time you opened your mailbox. Sale mail now counts for all its 30 days.
- Fixed: a search typed on another Ledger tab kept filtering the Overview.
- The Ledger's chart and time ranges go by calendar day, so a bar's date is the day you crafted.
- The Ledger says **Nothing matches the filters** when they leave nothing. **Export** on the Purchased tab exports your purchases, and the character filter lists characters that only bought.
- The Ledger stays smooth while it's open during a long queue of crafts or while you empty a full mailbox.

3.8.0
- **Search Best crafts by material:** the search box also finds recipes by a material they use, so **Copper Bar** lists every recipe that takes Copper Bars. It works in All characters too.

3.7.0
- **Order materials and Reach the minimum with:** crafting orders' own choices, on the panel of an open order, under the Patron list and in the options. **Order materials:** Cheapest (default) or **Use what I own**, which uses the qualities you have first and only buys what you're short of. **Reach the minimum with:** Better materials (default) or **Concentration**, which reaches an order's minimum quality with concentration and lower-rank materials instead of buying better ones, and falls back to better materials when you're out of concentration.
- The Patron list's footer has two rows: what the orders use and made on top, the choices and **Next order** below, so nothing overlaps.
- Fixed: **Next order** could stay greyed out after clicking it quickly, while the order's own button still worked. A craft the game doesn't start no longer blocks it either.
- Clicking through orders with **Next order** no longer slows the game down.
- When Blizzard's order list keeps loading, Craft Profit asks for it again after a few seconds.
- **Known issue:** since TSM 4.15, opening the profession window at a crafting table makes TSM switch it to Khaz Algar and back to look up patron orders, which can leave Blizzard's order list loading. Craft Profit asks for the list again after a few seconds; clicking another order tab and back does the same.

3.6.0
- **Prices on item tooltips:** what a vendor charges for an item (**Vendor Buy**) and pays for it (**Vendor Sell**), what it sells for on the auction house with the price you picked (TSM's price type or Auctionator, with the whole stack's for a stack in your bags), and the **AH deposit** for each auction length. You get the deposit back when the item sells, so a deposit close to the price shows it's hardly worth posting.
- Each line has its own option on the Tooltips page, all on by default. Items you can't post, like soulbound ones, show only their vendor prices.

3.5.0
- **Chance column on WoW Forever:** Best crafts shows the chance a craft gives a skill-up at your skill, in the recipe's color. Click its header to put the surest skill-ups first.
- **Per skill-up says Free** for recipes that make gold, instead of a gain that grew the less often a recipe gave a skill-up. That made a profitable green recipe look like the best way to level. Free recipes sort first, surest skill-up first, then the rest from the cheapest.

3.4.0
- **Next order on the Patron tab:** a button under the list does the next step of the most profitable order you have everything for: start it, craft it, complete it, one click per step. Once the profitable orders are done, it goes on to the ones that lose gold, smallest loss first, for their rewards; turn off **Next order: include orders that lose gold** (gear menu or options) to stop after the profitable ones.
- **Patron orders share your materials:** what you own counts once down the list, most profitable order first, so two orders that need the same materials no longer both say Ready on one stack. The one that comes up short shows what it's missing.
- **Pick Best crafts' columns:** right-click any column header, or open **Filter → Columns**, and choose which columns show.
- **Per point column in Best crafts** (off by default, Retail): what each concentration point earns with a recipe, to see where your concentration is worth the most.

3.3.2
- Fixed: on WoW Forever, **Save TSM prices for alts** saved only your recipes' items and said TSM's item list wasn't there. It now finds TSM's list, so **All crafting items** and **Everything TSM has** save what they say.

3.3.1
- On WoW Forever, the Ledger no longer shows craft types or procs, which Forever doesn't have: no type filter, By type section, Type or Procs columns. Forecast and Off by stay, so you still see whether you got the price the panel predicted.

3.3.0
- **Sale rate on WoW Forever:** with TSM, Best crafts shows how much of each item's auctions sell, in place of Sells/day and Listed (both still in each row's tooltip). Forever's region is one server, so it's your own market. Click the header to sort by it.
- Fixed: on WoW Forever, clicking a recipe in Best crafts didn't open it.

3.2.0
- **WoW Forever:** Craft Profit now works on WoW Forever: the profit panel, Best crafts and the shopping list. Forever has no ranks, procs, concentration or crafting orders, so everything about those stays out of sight there, options included.
- **Best crafts on Forever** opens from a tab with Craft Profit's logo, under your profession tabs.
- **Buy missing or Craft myself:** Forever's crafting strategies. **Buy missing** prices what you're short of at the auction house. **Craft myself** prices a material you know the recipe for at what crafting it costs, down to what has to be bought, and the shopping list buys those instead. All this character's professions count once you've opened their Best crafts list, so Engineering can use your smelting.
- **Cost per skill-up on Forever:** a **Per skill-up** column in Best crafts, in Gold/day's place, and a line on the panel: what one skill point costs with a recipe at your skill, after what the item is worth back, with the recipe's color and chance. Sort it to find the cheapest way to level.
- **Vendor prices built in on Forever:** thread, flux, vials, dyes and other vendor reagents cost their vendor price even before your price addon has seen a vendor sell them. Amounts there show the two biggest coins, like 1s 4c, and Best crafts leaves room for full item names.
- **Buy vendor items on the auction house:** a new option, off by default, in place of **Use vendor prices**. With it on, materials a vendor sells are priced at the auction house and go on the shopping list, and the tooltips of what's missing say when a vendor sells one for less. If you had turned Use vendor prices off, the new option is on.
- **Best crafts stays open** when you switch to another profession, and comes back with its recipes, until you close it.

3.1.1
- **TSM prices for alts:** **Everything but gear** is now **Everything TSM has**, and saves gear too, at each item level, so alts get prices for gear from your realm. **All crafting items** now includes decor.
- Saving every item takes seconds instead of about a minute, and is much lighter on TSM.
- A save now starts half a minute after you log in, after TSM's own work, and waits while you're in combat.
- If TSM has far fewer prices than the last save, for example when its desktop app hasn't run, your alts keep the last save and chat says so.

3.1.0
- **TSM prices for alts:** keep TSM turned off on your crafting alts and they still get TSM prices. Turn on **Save TSM prices for alts** in the options, and each time a character with TSM logs in, its prices are kept for your other characters. Pick what's saved under **Save prices for**: your recipes, all crafting items, or everything but gear. On an alt, the panel, the Patron tab, Best crafts and the Ledger use them, and the footer says whose prices they are and how old. Off by default.
- **Saved TSM prices on tooltips:** on those alts, item tooltips show the saved TSM price down to the copper, with which TSM price it is, whose and how old.
- **Shorter option names**, so they're no longer cut off. For example, **Count multicraft and resourcefulness** is now **Count procs in profits**, and **Remind me to scan the auction house** is now **Remind me of old prices**.

3.0.2
- Fixed: since 3.0.1, opening a recipe on the crafting page could show the error "bad argument #1 to 'tostring' (value expected)".

3.0.1
- Fixed: recrafts didn't get the crafting strategy's materials, so **Use Craft Profit Reagents** left the lowest qualities in and the recraft could come out a rank lower than you can make. Recrafts now get them like any other craft.

3.0.0
- **Ledger:** a new window with your crafting history. It tracks what you crafted, what sold, your patron, personal, guild and public orders and what you bought, and shows how each item did against its forecast. Open it with the book button on the panel, the minimap button's right-click menu or `/craftprofit ledger`. It records from now on, for all your characters.
- **What each item really made:** the Performance tab shows, per item, rank and type, the forecast, the cost, what each sold for, what procs added, the profit, the margin and how far it landed from the forecast. Forecasts leave procs out, because procs are luck. Filter by time, character, profession and type, and sort by any column.
- **Best crafts is now a tab:** it sits next to the profession window's own tabs and fills the whole recipe area, so names get more room. It replaces the button on the panel.
- **New Best crafts columns:** **Cost** shows what the materials for a craft cost. **No procs** and **Procs** split Expected into the part you can count on and the part that's luck.
- Sales count when you open your "Auction successful" mail. Crafts you vendor or give away stay under **Not sold yet**, since only auction sales are seen.

2.7.0
- **Most profit is gone:** it picked ranks by their listed price, but a listed price doesn't mean an item sells, so it could steer you to a lower rank nobody buys. If you had it on, you're now on **Highest rank**.
- **Use what I own:** a new crafting strategy. It picks the highest rank you have every material for, even if buying could reach a better one, and Best crafts then only shows what you can craft now. If you're short for every rank, it picks the highest rank and spends as little as it can on what's missing.
- **One menu on Best crafts rows:** three dots at the end of each row replace the cart and the eye, for shopping, pinning and ignoring. A right-click on a row opens the same menu, so it no longer ignores the recipe straight away.
- **Pin recipes:** **Pin to top** in that menu keeps a recipe above the rest, whatever the sort, with a pin at the start of its row. Pins are the same for all your characters.
- **Concentration on the panel:** when concentration can raise a craft's rank, a line under the sale price shows what it takes, the rank it makes and the gold that adds. With concentration on, it shows what the craft uses. Either way it says **not enough** when you're short.
- Gold/day in Best crafts shows the gold icon instead of a "g".
- Fixed: clicks on Best crafts rows could get lost, and menus could close by themselves, while the list updated.

2.6.0
- **Enchants in Best crafts:** enchanting recipes now show as the scrolls they make, ranked with everything else. The panel prices them too, and an **Enchanting Vellum** counts as a material and goes on the shopping list.
- **Gold/day has no limit anymore:** it now counts every sale instead of stopping at 20 a day, so items that sell in bulk rank higher. With TSM that's sales across your whole region, so it's for comparing recipes, not a promise.
- Fixed: with **All characters** on, the cart added materials to the list of the character and profession you had open. They now go on the recipe's own list, and the cart's tooltip says which.
- Fixed: on recipes with many reagents, **Use Craft Profit Reagents** and **Optimize Concentration** overlapped them. They now move next to **Use Best Quality Reagents**.

2.5.0
- **All characters in Best crafts:** the **All characters** button at the bottom of the list puts every profession of all your characters in one list, at today's prices, so you can see which character to log in to for the most gold. A **Crafter** column shows who makes each recipe; sort by it, or type a character's name in the search box. The cart works on every row, so you can buy materials for another character. A character shows up after opening Best crafts once for each profession, and its ranks and proc chances are from that moment, so open it again after gaining skill.
- **Gold/day in Best crafts:** a new column shows roughly what a recipe could make in a day: the profit on each item times how many sell per day, counting 20 a day at most. A big profit that hardly sells stops looking better than one that sells all day. With TSM it counts sales across your whole region, so it's for comparing recipes, not a promise. Without TSM, it counts your own recent sales.
- Removed the **Have** column from Best crafts, to leave more room for item names.
- With amounts shown in whole gold, the Best crafts list's profit column is narrower, so item names get more room.
- **Turn off What's New:** a **Don't show this after updates** checkbox in this window stops it opening after updates, for all the addons that use it. Type **/whatsnew** to see the latest changes, or to turn it back on.

2.4.0
- **Crafting strategy on the panel:** with a recipe open, a **Crafting strategy** dropdown under your materials switches between Highest rank, Most profit and Cheapest. It's the same setting as under the Best crafts list and in the options.
- **Cart buttons:** a material you're short of has a cart next to its price. Click it to add just what's missing of it to the shopping list (or copy a TSM search for it). Clicking the material itself still tries its other qualities.
- Fixed: when you own some of a material but not enough of the quality your crafting strategy (or, on an order, the Patron tab) picks, the form fills the slot with another quality you have, and the panel priced that one, so it could show a different profit than the Patron tab and the shopping list bought nothing. The panel now prices, and the shopping list buys, the picked quality. What you actually craft still counts at what's in the form.
- Fixed: dragged over the profession window, the panel went behind parts of it. It now stays on top.

2.3.0
- **A tidier panel, with the answer first:** **Expected profit** (or Profit/Loss) sits right under the title, with **Without procs** under it. On orders, **Income** sums up the commission and the rewards that sell; rewards that don't sell share one line of icons. **Your materials** shows what they cost in all on its heading, and a material you're short of shows a cart. One line at the bottom has this session's total, crafts and luck; hover its **i** for the notes on how the numbers were worked out. Missing prices, old prices and what-if qualities stay in sight.
- The **Shopping list** under your materials is now a real button.
- The **Best crafts** button also shows on crafting orders: it goes back to your recipes and opens the list.
- Fixed: on a crafting order, a material you're short of was priced at its cheapest quality, so the panel could show a much smaller loss than the Patron tab. It's now priced, and bought, at the quality the Patron tab picks.
- Fixed: on a crafting order, the **saves** hint under a material could suggest a cheaper rank than the one **Optimize Concentration** picked. It now only suggests the rank the Patron tab picks.

2.2.0
- **Expected profit on patron orders:** the Patron tab's profit column is now **Expected**: what each order makes on average with resourcefulness, on the materials you supply and the ones the customer sent (what it saves comes back to you). Multicraft doesn't count, since the customer gets the item. Sorting, **Add profitable** and sharing out concentration go by it, and hovering an order shows the breakdown. With an order open, the panel shows **Expected profit** with **Without procs** under it, like on the crafting page. Turn off **Count multicraft and resourcefulness** to go back to plain profit.
- **Item names in their rarity's color** (green, blue, purple...) in the Best crafts list, the panel's materials and every tooltip.
- **Luck** now shows from your first craft that can proc, instead of after 5.
- Fixed: on patron orders, Luck read far too high, because what resourcefulness gave back of the customer's materials counted but wasn't expected. The luck tooltip now says **Procs make on average** instead of Expected.

2.1.0
- **Ignore recipes in Best crafts:** click the eye at the end of a row (or right-click the row) to hide a recipe whose price makes no sense. **Show ignored recipes** in the Filter menu shows them again, in grey, with an undo button on each; **Stop ignoring all** brings them all back. The ignore list is the same for all your characters.
- **Reminders to scan the auction house**, with Auctionator prices: once its last scan is over a day old, opening the auction house reminds you in chat to run a full scan, and the footers of the panel and the Best crafts list say **last scan 2 days ago** in red. Over 3 days old, opening Best crafts shows an **Old prices** notice, once a session. Turn the reminders off with **Remind me to scan the auction house** in the options, under Prices.

2.0.0
- **Best crafts:** a list of every recipe you know in the profession shown, most profitable first. Open it with **Best crafts** at the top of the panel, the new minimap button or `/craftprofit best`. Each row shows the profit at the rank you'd make, how many you can craft with what you own (**Have**), how many are listed (from Auctionator), and with TSM how many sell per day in your region (without TSM, how many you sold in the last 14 days). Hover a row for its materials, what concentration would add, and each rank's price and listings. Click a row to open its recipe; the cart shops for it. Search, sort by any column, and filter by kind of item (gear, decor, materials...) or to profitable recipes only.
- **Crafting strategy:** a new option for what the crafting page crafts: **Highest rank, cheapest materials** (the new default), **Most profit**, or **Cheapest materials**. It picks the materials the checkbox and the panel's blue row put in, prices the materials you're missing, decides which qualities the shopping list buys, and ranks the Best crafts list. Switch it in the options, at the bottom of the Best crafts list or from the minimap button. Patron orders keep their own rule: the cheapest materials that reach the order's minimum quality.
- **Expected profit:** the panel's main line is now what a craft makes on average with multicraft and resourcefulness, with **Without procs** under it. Hover it for each proc's chance, size and what it adds. Your chances come from the game; Craft Profit learns how big your procs are from your own crafts. The Best crafts list ranks by expected profit too (**Count multicraft and resourcefulness**, on by default).
- **Luck:** after 5 crafts, the session total shows how much more (or less) your procs made than expected, like **Luck +14%**, on the panel and the Patron tab.
- After a proc, **This craft made** under the Procs section says what that craft really made, and the bonus gold pops up from it. The profit lines stay the forecast.
- **Minimap button:** click for your last profession's Best crafts, right-click for your professions, the crafting strategy and the options, hover for this session's total. It's also in the minimap's addon menu; hide it in the options or with `/craftprofit minimap`.
- Missing materials are priced at the quality your crafting strategy picks, and the shopping list buys that quality, so what you buy makes the rank the panel shows.
- A rank is never priced above a better one: when a lower rank is listed for more than a better rank sells for, it's priced as the better rank sells, and the panel says so.
- **Use Most Profitable Reagents** is now **Use Craft Profit Reagents**, and on the crafting page the blue row is **Use Craft Profit materials**. It also shows when the form makes a lower rank than you can, even if the better rank costs more.
- The options are split into pages: Craft Profit (crafting strategy, minimap button and prices), then Panel, Shopping list, Patron orders and Tooltips under its **+**.
- Fewer stutters in the profession window, especially on recipes with many material qualities.
- Craft Profit's icon is now a blacksmith's hammer.

1.22.0
- New choice for **Spend concentration on**: **Don't use concentration**, in the options and the gear under the Patron tab. Patron orders then never spend concentration: an order that needs it to reach its minimum quality shows its profit in grey and **No concentration**, gets no cart or craft button, and Add profitable and Add all skip it. On its order form, Use Most Profitable Reagents leaves the materials alone. Orders that reach their minimum without concentration work as usual, and the crafting page isn't affected.
- Click the **Actions** header to put the orders you can craft now first; click it again for the ones to shop for first. Each group goes by profit, and the header shows the hammer or the cart while it sorts.

1.21.1
- Fixed: when an order crafted from the Patron tab procced resourcefulness, the bonus gold and the gold border flash didn't show.

1.21.0
- Patron orders right in Blizzard's Patron tab: instead of a separate list behind a Shopping list button, Blizzard's own order list now shows Craft Profit's columns where Patron Name, Commission and Reagents were. **Materials** says **Ready** or how many you're missing, **Rewards** shows profession knowledge, Artisan's Moxie and items as icons, and **Profit** shows the order's profit or loss in green or red, with the concentration it takes. Hover any of them for the details.
- Each order has its own buttons at the end of its row: a cart adds what you're missing for it to the shopping list (Shift-click takes it back off), and the craft button starts, crafts and completes it, one click per step.
- Click the **Profit** header to sort the orders by profit, most first; click it again for least first.
- **Add profitable** and **Add all** sit above the list, next to the order tabs. Under the list: the concentration the orders use, this session's total, and a gear with the list's choices (which orders get concentration first, Optimize concentration, Shop with, Clear shopping list, options).
- With only TSM, the Patron tab builds one TSM search as you click carts, Copy profitable or Copy all, with every order's materials added up. Click **TSM search** under the list to copy it again; it follows what you're still missing.
- A resourcefulness proc on an order crafted from the tab pops up from that order's profit.
- Orders you complete leave the list right away.
- New option, **Show Craft Profit on the Patron tab**: turn it off to get Blizzard's own columns back.
- After an update, a What's New window shows what changed since the version you had.

1.20.1
- Fixed: crafts with nothing to sell (no auction price, like treatises, or an enchant or a recraft) didn't count what their materials cost. The panel now shows them as a Loss of that cost, and they count that way in the session total, less what resourcefulness gives back.

1.20.0
- The session total now also shows at the bottom of the Patron orders list, so you can follow it while you craft from the list. Click it to reset it, as on the panel.

1.19.0
- The most profitable materials on the crafting page: **Use Most Profitable Reagents** and **Optimize Concentration** now also sit above Blizzard's Use Best Quality Reagents on the crafting page, and the panel's "Use the most profitable materials" row shows there too. They pick the rank that makes the most gold after what its materials cost, and the cheapest materials that make it. Concentration stays as you set it: with it on, Optimize Concentration picks the qualities that reach the rank with the least of it. Items with no sale price get the cheapest materials that keep the rank they come out at now.
- Shopping lists no longer have "Craft Profit" in their names: they're named after the character and profession, like "Thrall - Blacksmithing" (or "Crafting" with both of those options off). Your old lists move to the new names at your next login, along with what's on them.

1.18.2
- Fixed: the Patron orders list stayed tall, with empty space at the bottom, after an order left it. It now fits its orders, and scrolls only when they don't fit.

1.18.1
- Fixed: when a proc's bonus gold popped up and floated away, the gold, silver and copper coin icons stayed behind. They now move with the amount.

1.18.0
- Resourcefulness on the Patron orders list: when an order you craft from the list procs, the bonus gold pops up over the list and its border flashes gold, like on the panel. The same options turn the animation and the coin sound off.

1.17.0
- The shopping list checks itself off: materials Craft Profit added to your Auctionator shopping list come off as you get them, whether bought, looted, taken from the mailbox or crafted. Chat says what came off, and when the list is done. Moving things between your bags, bank and warband bank doesn't count, and lines you add yourself in Auctionator stay. Turn it off with "Check off what you get" in the options.
- Fixed: on a crafting order with a minimum quality, the Shopping list could add a rank that doesn't reach it (usually the cheapest). It now adds the ranks that do, the same ones the Patron orders list picks.
- Fixed: optional and finishing reagents that raise your skill no longer count toward an order's minimum quality in Craft Profit's suggestions. With one in the form, a cheaper rank could be suggested that only reached the minimum thanks to it.
- Optimize Concentration on the crafting order form fades while Use Most Profitable Reagents is off, since it doesn't change the form then. It still sets the Patron orders list's picks.

1.16.1
- Fixed: the game could stutter for a few seconds after you opened your profession window, while Craft Rank updated. It now updates in the background without slowing the game down.

1.16.0
- Craft Rank: a new "with optional reagents" line under a character's rank, when optional reagents make the item harder to craft, like the ones that raise its item level. It shows the best rank with the hardest one in each optional slot, at its top rank, and the concentration it takes. Open your profession window once to update it.

1.15.0
- Optimize concentration: a new checkbox in the Patron orders list, on the crafting order form and in the options. Orders that need concentration to reach their minimum quality use the material qualities that need the least of it, and the cheapest of those, so your concentration covers more orders. The materials cost more.
- The crafting order form stacks its checkboxes: Optimize Concentration, Use Most Profitable Reagents, then Blizzard's Use Best Quality Reagents.
- Shopping list: a click adds what you're missing for one craft right away. Shift-click opens the menu for 1, 5, 10 or any number of crafts.
- Simulated quality says how much concentration it uses, like "(38 concentration)", when concentration is on.
- The Patron orders list updates right away when you switch "Spend concentration on". "Knowledge first, then profit" is now just "Knowledge first".

1.14.0
- Craft patron orders right from the list: an order you have everything for gets a small button at the end of its row. Each click does the next step, and its icon shows which: a scroll to start the order, a hammer to craft it with the qualities the list picked (and concentration if its minimum quality needs it), a watch while it crafts, then coins to complete it and collect the rewards. Chat confirms each step.
- Only one order can be started at a time, so while one is in progress only that order shows the button. It stays in the list until it's complete.
- Orders crafted from the list count toward the session total, resourcefulness included.
- The Patron orders list now opens under its button and stays put while you work through it, with taller rows and bigger icons.
- An order's tooltip shows its profit or loss at the bottom, under the rewards and what's missing, with the click hints after it.

1.13.0
- Use Most Profitable Reagents: a new checkbox on the crafting order form, next to Blizzard's Use Best Quality Reagents. While it's on, every order you open gets the most profitable materials put in by itself: the cheapest qualities that still reach the order's minimum quality, the same ones the Patron orders list prices it with. Concentration is turned on when the minimum quality needs it.
- A slot you change afterwards stays as you set it. Unticking the checkbox puts back Blizzard's own pick. Only one of the two checkboxes can be on at a time.
- Without the checkbox, a blue "Use the most profitable materials" row under the materials puts them in once, and says how much more gold they make. With it on, the row shows when a material couldn't go in because you're short of it.

1.12.0
- Shift-click a material in the panel to add just what you're missing of it, for one craft, to the shopping list (or a TSM search). Pick a quality first by clicking it, and that quality is added.
- Works on every material you're short of, including ones without qualities. Its tooltip shows how many are missing.

1.11.0
- TSM shopping: without Auctionator, the Shopping list row becomes "Copy TSM search", with the same menu for 1, 5, 10 or any number of crafts. It gives you a search to paste into TSM's Shopping tab, for exactly the ranks and amounts you're missing.
- The Patron orders list now works with TSM too: click an order, or Copy profitable / Copy all, for a search to paste.
- Both installed? Pick "Shop with": Auctionator shopping list or TSM search, at the bottom of the Shopping list menus or in the options.
- Price age: with Auctionator prices, the bottom of the panel says how old the oldest price is ("seen today", or "oldest 4 days ago" in red from 3 days on), and each material's tooltip says when Auctionator last saw it.
- Removed: tracking the recipe in Blizzard's objective tracker (Shift-click and the menu entry). Blizzard's own Track Recipe checkbox in the profession window does the same. The Shopping list button option is now just on or off.
- Without Auctionator or TSM, the Shopping list row is hidden.

1.10.0
- Separate shopping lists: each character and profession now gets its own Auctionator list, like "Craft Profit - Thrall - Blacksmithing". Turn either off in the options to share lists as before.
- What's already on the old "Craft Profit" list stays there; new materials go to the new lists.
- Clear in the options, with no profession window open, empties the lists of all this character's professions.
- Forget a character: Saved characters: Forget... in the Tooltips options takes a deleted, renamed or moved character off Craft Rank tooltips.

1.9.0
- Craft Rank for all your characters: the tooltip lists every character that knows the recipe, in its class color, best rank first. Characters on another realm show their realm too.
- New Tooltips option, Show it for: all your characters (default) or this character only.
- A character shows up once you log in on it, if it already had Craft Rank from 1.7 or 1.8. Otherwise open its profession window once.

1.8.0
- Patron orders, optimized: each order in the Patron list now uses the cheapest mix of material ranks that still meets its minimum quality, counting what the patron provides. Its profit, missing count and shopping list all follow those ranks. Hover an order to see its minimum quality and the ranks picked.
- What you already own counts at what it would sell for after the 5% auction house cut, so a rank you have is only swapped for one to buy when that really comes out cheaper.
- Orders you can't reach even with the best materials and concentration say "can't craft", move to the bottom of the list and are never added to the shopping list.
- Concentration: orders that need it share what you have, most gold per concentration point first, or orders that reward knowledge (Flicker, Glimmer) first. The rest say "not enough concentration". Pick which at the bottom of the list, or in the new Patron orders section of the options.
- Add profitable: adds what you're missing for every order that makes a profit and that you can craft. Add all now skips orders you can't craft.
- A green check marks the orders you already have everything for, in the most profitable ranks.
- Each order shows its minimum quality icon after its name, like Blizzard's order list.
- Shift-click an order to take its materials back off the shopping list.
- Add, Clear and the concentration choice keep the list open, and a gear next to its title opens the options.
- On an open crafting order: when buying a different rank beats using the one you own, a blue line under that material says how much it saves. Click it to switch, and the shopping list buys it.

1.7.0
- Craft Rank on tooltips: hover an item you can craft, in your bags, at the auction house or in a chat link, to see the highest rank this character can make it at with top-quality materials. Max rank shows in green, a lower rank (like Rank 3 of 5) in orange.
- When concentration reaches a higher rank, that rank is shown with the concentration it takes, e.g. "Max rank (38 concentration)".
- New Tooltips options: turn the Craft Rank line off, or just the concentration.
- It updates each time you open your profession window, so open it once on each character to start, and again after you gain skill or spend specialization points.

1.6.0
- Patron orders, ranked: the Shopping list button on the Patron orders tab now opens a list of every patron order with its profit or loss in green or red gold, most profitable first, and how many materials you're missing for each.
- Hover an order to see its commission, the materials you supply, its rewards (sellable ones with their value, currencies like Moxie listed too) and exactly what's missing.
- Click an order to add what you're missing for it to the shopping list. The list stays open, so you can add several. Add all is still at the bottom, and orders you don't know the recipe for are listed greyed out.

1.5.0
- Every patron order at once: a Shopping list button on the Patron orders tab adds what you're missing for all the orders in the list to Auctionator's "Craft Profit" shopping list. What the patrons provide isn't added, and materials you own count once across all the orders. Orders whose recipe you don't know are skipped. Ctrl-click the button to clear the list.
- It adds the cheapest quality of each material, so check orders with a minimum quality.

1.4.1
- Reset the session total right from the panel: click the "This session" row, then confirm. (The Reset button in the options still works too.)

1.4.0
- Buy for several crafts: clicking the button (now called "Shopping list") opens a menu to add what's missing for 1, 5 or 10 crafts, or any number you type. Each line shows how many items it would add. The last number you typed stays in the menu until you log out.
- The menu can also track the recipe and clear the shopping list. Shift-click and Ctrl-click still do that directly.
- With Auctionator, the Shopping list row now always shows (grey when nothing's missing for one craft), since you may still be short for more crafts.

1.3.1
- Missing materials button: by default, a click adds to the Auctionator shopping list and a Shift-click tracks the recipe in Blizzard's objective tracker. Without Auctionator, a click tracks the recipe.
- Ctrl-click the missing materials button to clear the "Craft Profit" shopping list. There's also a Clear button in the options.
- A divider line between the materials and their total cost.
- Shorter panel: the commission and the consortium cut are now one line, "Commission (after 10% cut)", and the sale price and the AH cut are one line, "Sells for (after 5% AH cut)".
- Shorter missing materials tooltip.
- Fixed: a panel tooltip didn't update after clicking until you moved the mouse away and back.

1.3.0
- Missing materials button: when you're short of materials, click the orange button under Materials cost to add just what's missing to an Auctionator shopping list ("Craft Profit"), or to track the recipe in Blizzard's objective tracker.
  - New option to choose which.
  - Auctionator: adds the exact amount and quality you're short. Clicking again adds to the list. Vendor-sold and soulbound materials are listed in chat instead.
  - Pick a quality by clicking a material first, and that's the quality added.

1.2.1
- Behind-the-scenes cleanup, no visible changes. Future Blizzard patches will be quicker to support.

1.2.0
- What-if qualities: click a material in the panel to try its next quality. Right-click a material, or click the note at the bottom, to go back to what's in the form.
  - Crafting page: the material cost, the expected item quality and the sale price update.
  - Crafting orders: works on the materials you supply. The panel shows the quality you'd get and warns when it's below the order's minimum.
- Only the panel changes; your real craft still uses what's in the form.

1.1.2
- Patron order rewards now also list currencies like Artisan's Moxie (shown, but not counted as gold).
- Bigger, easier to read text on the panel.

1.1.1
- Fixed: on a crafting order that was already crafted (waiting to be fulfilled), materials the customer provided were counted as yours, showing a loss that wasn't real.

1.1.0
- Multicraft and resourcefulness procs: the bonus gold pops up over the Profit line with a coin sound, and the panel flashes gold.
- After a proc, a "Procs" section lists the extra items and returned materials with their value, and Profit/Loss shows what that craft really made.
- Session total: what all your crafts made since you logged in, under Profit/Loss. Can be hidden or reset in the options.
- Options to turn the proc animation and sound off.

1.0.0 - First release.
- Profit panel on the crafting page: sale price at your expected quality, minus the AH cut, minus materials.
- Profit panel on crafting orders: commission after the consortium cut, minus the materials you supply, plus sellable patron rewards.
- Prices from TradeSkillMaster or Auctionator, with vendor prices for vendor items.
- Options (/craftprofit): show per page, lock, size, reset position, gold/silver/copper rounding, price addon, TSM price types, vendor prices, AH cut.
```

**Related projects:** add both as **Optional Dependency**:
- `TradeSkillMaster`
- `Auctionator`
