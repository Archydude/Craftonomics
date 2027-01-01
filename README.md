# Craftonomics

Craftonomics tells you, in gold, whether a craft or a crafting order makes or loses money, which recipes are worth making, and which of your characters should make them.

It was called **Craft Profit** up to version 4.8. On Retail your settings and history come along to the new name. On WoW Forever they start fresh.

- **Crafting page:** what the item sells for, minus the 5% auction house cut, minus your materials. With nothing to sell (no auction price, an enchant, a recraft), it's a loss of what the materials cost.
- **Crafting orders:** the commission you receive (after the consortium cut), minus the materials **you** supply, plus any sellable patron rewards. A reward that can be sold but has no price shows as **no price** and isn't counted. For **Artisan's Consortium Payout** bags and **Artisan's Moxie**, Craftonomics learns drop rates from the bags you open and can optionally count their live auction house value.

- **Procs:** when a craft procs multicraft or resourcefulness, a **Procs** section lists the extra items and returned materials with their value, and **This craft made** under them says what that craft really made; the bonus gold pops up from it with a coin sound. It goes away on your next craft without a proc, or when you pick another recipe. The profit lines below it stay the forecast.

- **Expected profit:** the panel's main line, at the top, is what a craft makes on average once multicraft and resourcefulness are counted, with **Without procs** under it: what it makes when neither procs. Your chances come from the game; how big your procs are, Craftonomics learns from your own crafts (until it has 10 procs of a kind, it uses typical values). Hover it for each proc's chance, size and what it adds.

- **Crafting strategy:** on Dragonflight, The War Within, and Midnight recipes, pick what to craft: the highest rank you can make (default), the highest rank using what you own, or the cheapest materials. On legacy Retail recipes (Classic through Shadowlands) and WoW Forever, pick **Buy missing**, **Craft myself**, or **Cheapest way** for intermediate material chains (with **Concentration strategy** hidden on legacy recipes). One click, or a checkbox on the crafting page and the order form, puts its materials in; missing materials and the shopping list follow it too. On an order, the cheapest materials that reach its minimum quality.

- **Best crafts:** a standalone, movable and resizable window with every recipe you know in a profession, **All my professions**, or across all your characters, enchants as scrolls included, ranked by profit, with adjustable text size, full item tooltips + materials breakdown, what each could make in a day, how many are listed and how many you've sold. A **Best crafts** button on Blizzard's crafting form searches **All my professions** for the selected item (right-click for the current profession only).

- **Craft Queue:** a movable, resizable queue (`/crafto queue`, panel **Queue** button, or right-clicking a **Best crafts** row) for planned crafts across professions on Retail and WoW Forever, with drag-and-drop reordering of recipes and profession groups, preserving picked reagent qualities, tracking bag/bank/warband readiness, counting down as you craft, and shopping for missing materials with **Shop for queue**.

- **Profit or crafting cost on the recipe list, Sale Rate, Return & vs Mkt filters:** every recipe you know shows what one craft makes, what its materials cost, or (on WoW Forever) its **Net skill-up cost** or **Raw skill-up cost** per skill point — left-click the **List: ...** button at the top left of the profession window to cycle (or right-click to pick directly) — at the right of its row in the profession window's own recipe list, following your crafting strategy. Includes per-profession **Sale Rate**, **Return (%)**, and **`vs Mkt (%)`** Min/Max filter submenus inside Blizzard's native **Filter** dropdown. Grey with a **?** means a material has no price. The numbers take a moment to fill in the first time you open a profession.

- **Ledger:** your crafting history in its own window: what you crafted, what sold, your orders and what you bought, and how each item did against its forecast.

- **All recipes:** a window with every profession's recipes, known or not, with what one craft makes and, with TSM, how well the item sells (see [All recipes](#all-recipes)).

- **Shopping list:** adds what you're short of, for one or more crafts or for every patron order at once, to Craftonomics' own shopping list, an Auctionator shopping list, or a TSM search to copy. Craftonomics' list and the Auctionator list check materials off as you get them.

- **Auction house side tab, Sniper & Offline Auction House:** a Craftonomics logo side tab on Blizzard's auction house window with **Shopping**, **Sell**, **My auctions**, **Sniper**, and **Prices** modes across the top — always available alongside Blizzard's and Auctionator's tabs — plus an **Offline Auction House** (`/crafto ah`) to browse and search cached realm prices from anywhere and add items straight to your shopping list.

- **Session total:** under Profit/Loss, what all your crafts made since you logged in on this character (a `/reload` keeps it), including orders crafted from the Patron tab, where it also shows under the order list. Crafts whose item has no sale price, like enchants and treatises, count as a loss of what their materials cost, less what resourcefulness gives back. Click it to reset it to zero. Once you've had a proc that counts toward your stats, it also shows your **luck**: how much more (or less) your procs made than expected, like **Luck +14%**.

- **TSM prices for alts:** keep TSM turned off on your crafting alts and they still get TSM prices, saved by a character with TSM each time it logs in.

- **Minimap button:** opens the standalone Best crafts window (without opening your profession window); hover for this session's total.

- **Best rank on tooltips:** an item you can craft shows the highest rank you can make it at with top-quality materials, anywhere you see its tooltip.

Nothing runs until you open your profession window, apart from Craftonomics' window at the auction house (and its price scan there, when neither TSM nor Auctionator gives you prices), noting your auction sales when you open your mailbox, noting what vendors sell when you visit one and, if you turn it on, saving TSM prices for your alts when you log in. Procs are counted as an average, always shown next to the profit without them.

Works by itself: with no price addon, Craftonomics scans the auction house for prices (see [Auction house window](#auction-house-window)). It uses **TradeSkillMaster** and **Auctionator** prices when they're installed, and TSM adds how fast items sell. Built for WoW Midnight 12.1, and works on **WoW Forever** too, with a few things of its own there (see [WoW Forever](#wow-forever)).

**Contents:** [Install](#install) · [Use](#use) · [Best crafts](#best-crafts) · [Patron orders](#patron-orders) · [WoW Forever](#wow-forever) · [All recipes](#all-recipes) · [Auction house window](#auction-house-window) · [Ledger](#ledger) · [Options](#options) · [Notes](#notes)

## Install
Copy the `Craftonomics` folder to `World of Warcraft\_retail_\Interface\AddOns\` and restart the game.

## Use
Open your profession and pick a recipe, or open a crafting order. The panel appears to the right of the window.

The panel reads top to bottom: the expected profit or loss, what comes in (the sale proceeds, or an order's commission and rewards) and what the materials cost, your materials, the market details, then one line with this session's total and luck. Hover the **i** at the end of that line for the notes on how the numbers were worked out. Notes you need to see, like materials without a price or old prices, stay in sight.

- Materials are priced at the quality you actually put in the form. If a slot is empty (you don't own the material), or the form holds another quality because you're short of the one your crafting strategy picks (see below), it's priced at the strategy's quality, so the profit is for what you'd craft once you've bought it. On an order, it's priced at the quality the Patron tab picks for the order. A material you're short of has a cart button: click it to shop for just that material.
- The sale price follows the quality you'll get, including concentration if you turn it on.
- **Return**, under the profit or loss: the profit as a share of what the materials cost, like **+25%** in green (every 100 gold of materials makes 25 gold) or **-5%** in red. A low return leaves little room: a small change in prices turns the craft into a loss. Not on crafting orders, or where the materials cost nothing.
- Concentration on the crafting page: with it off and able to raise the rank, a line under your materials shows what it takes, the rank it makes and the gold that rank adds, with the concentration icon, e.g. **38 [icon] makes [rank 3] +95g**. With it on, the line shows what the craft uses. Either way it says **not enough** when you're short.
- A lower rank is never worth more than a better one: when rank 3 is listed higher than rank 5 sells for, nobody buys it at that price, so it's priced as rank 5 sells and the panel's notes say so. The Best crafts list counts it the same way.
- With TSM, a line under **Market details** shows how well the item sells: the share of its auctions that sell colored from red to green, with TSM's region-wide daily sales inline (e.g. **48% · 2.1/day**). Hover it for a breakdown and a days-of-supply warning when crafting a large batch. Without TSM, once you've had sold or expired auctions of the item in your mailbox (last 60 days, excluding cancellations), **Your sale rate** shows your own share (`sold / (sold + expired)`). On an alt using saved TSM prices it shows how many sell a day in your region instead.
- With TSM, **Auctionator**, or **Craftonomics' scan** history (at least 3 days of scans), a **Trend** line under **Market details** shows how far the item's 14-day market value is from its 60-day historical price, like **-20%** in red or **+14%** in green. Not on an alt using saved TSM prices, which don't carry it.
- Vendor-sold materials (vials, thread...) default to **Buy from Vendor**. Use **Buy vendor items**, under the crafting strategy, to pick **Buy from Vendor**, **Buy from AH**, or **Cheapest**.
- For recipes that make a varying amount, the average is used.
- Materials without any price are shown in red. Profit is then too high, so take it with a grain of salt.
- Drag the panel to move it. It remembers where you put it.
- A **Craftonomics** button at the top of the profession window opens and closes the panel, and the **X** in the panel's corner closes it. The panel's last line, **Open with the profession window**, says whether it opens by itself: untick it and the panel stays closed until you click that button.

### More than one craft
On the crafting page, the **Crafts** box over the profit sets how many crafts the panel is for. Type a number up to 999, click the **<** / **>** arrows (Shift-click for 10), or scroll with the mouse wheel, and the panel follows it:

- **The profit** (expected and without procs), with **x10** after its name, the sale proceeds and the material cost.
- **Your materials:** how many of each and what each costs. In front of each is how many you have of how many the crafts take, like **2/5**: green when that's enough, and red on a row tinted red when you're short. On WoW Forever, where crafting only takes what's in your bags, the count is your bags', and a material your bags are short of shows what your bank holds after it, with a bank mark, like **0/1** and **14**: in orange when bags and bank together are enough. A line under the materials then says to take them out of the bank.
- **The Shopping list button**, the carts and what counts as missing: for that many crafts.
- **Concentration:** what that many crafts take, with **not enough** when you have less.
- **Use Craftonomics materials:** how much more they make over that many crafts.
- **The game's amount box** next to Create: it gets the same number, so Create makes that many. The game keeps it to what you can make with the materials you have, and recipes it only makes one at a time have no amount box.

**High AH deposit & Expected deposit:** when the auction house deposit for what the crafts make is 25% or more of their profit, and the item's sale rate (TSM's, or your own once you have at least 3 finished auctions) is under 60%, a **High AH deposit** line in orange shows it, under **Market details**, with the duration it's for (the one the Sell tab is on, or the longest). Hover it for its share of the profit. You get a deposit back when the auction sells and lose it when it runs out unsold, so on an item that sells poorly it can eat the profit. Turning on **Show expected AH deposit** in Panel options also adds an **Expected deposit** line under **Market details** estimating the total deposits lost across relistings based on the sale rate.

**Disenchant value:** for a recipe that makes a weapon or armor, a **Disenchant value** line under **Market details** shows what disenchanting what the crafts make gives on average, and **Profit if disenchanted** what that leaves after the materials. When that's more than selling makes, a **Disenchant advantage** line under the material cost says by how much. The value comes from TSM or Auctionator, whichever your prices come from; without either, or when they can't price what the item disenchants into, the lines don't show. It's an average: one item can give more or less. Procs aren't counted in the comparison. On WoW Forever, hovering the lines also lists each material the item can disenchant into, with its chance and how many.

**Craft button:** under your materials, at the right of the Shopping list button, a **Craft** button starts the crafts without going back to the crafting window. It does what the game's Create button does, with the materials picked there, and says how many, like **Craft 5**. It's greyed out when the game's button is, and its tooltip then says why. Left of it, **Max** starts as many crafts as your materials make, as the game's Create All button does, fills that number into the **Crafts** box, and says how many, like **Max 30**.

The cost of a skill-up, how well the item sells, the procs of your last craft and the session line stay as they are. Each craft you finish takes one off the box, down to 1, so it shows how many are left to make and the materials are for those. The box goes back to 1 when you pick another recipe. Crafting orders don't have it: an order is one craft.

It's each craft at today's prices, times the number. Buying or selling a lot at once can move prices, so many crafts can make less than the panel says. When your concentration doesn't cover every craft, the profit still counts all of them as concentrated.

### What if I used another quality?
**Click a material** that comes in several qualities (it has a quality icon) to try its next quality. Changed materials are marked **simulated**.

- **Crafting page:** the panel updates the material cost, the quality the item would come out at, and the sale price.
- **Crafting orders:** works on the materials you supply. The panel shows the quality you'd get and warns in red when it's below the order's minimum quality, so you can see whether a cheaper quality still does the job.

- **Right-click** a material to put it back, or click the blue note at the bottom to reset all of them.
- Only the panel changes. Your real craft still uses what's in Blizzard's form, and procs and the session total always count the real craft.
- Picked qualities reset when you choose another recipe.
- If the game can't predict the quality for a mix (for example with materials you don't own), the panel says so and keeps the form's quality for the sale price.

**Cheaper rank to buy:** on a crafting order, when the form uses a rank you own and buying another rank comes out cheaper, a blue line under that material says how much it saves, e.g. **[rank 1] saves 2g 40s**. What you own counts at what it would sell for after the 5% auction house cut, so the line only shows when buying really comes out ahead, and only for a rank that still meets the order's minimum quality on its own, without an optional or finishing reagent that raises your skill. It only suggests the rank the Patron tab picks for the order, so it never goes against the **concentration strategy**. Click it to use that rank: the panel and the shopping list switch to it. Hover it for the numbers.

### Crafting strategy
What the crafting page crafts. Set it with the **Crafting strategy** dropdown on the panel (under your materials, when a recipe is open), at the bottom of the Best crafts list, or in the options:

- **Highest rank, cheapest materials** (default): the highest rank you can make, with the cheapest materials that reach it. A lower rank is never picked when a better one is in reach, even if it's listed for more or the better rank's materials cost more: buyers want the best rank.
- **Use what I own:** the highest rank you have every material for, even if buying could reach a better one, and even when a quality you own would sell for more than one you could buy. If you're short for every rank, the highest rank you can make, spending the least gold on what you're missing. Good for clearing out stockpiles and keeping the shopping list short. The Best crafts list only shows recipes you can craft now, and says so when that's none of them. Materials split across qualities still put a recipe on the list, but its rank and profit are for one quality per slot. Only this character's bags and bank and your warband bank count.
- **Cheapest materials:** the cheapest materials, whatever rank they make. For skill-ups, first crafts and knowledge.

It picks the materials for the blue row and **Use Craftonomics Reagents** (below), prices the materials you're missing, decides which qualities the shopping list buys, and ranks the Best crafts list. Set **Concentration strategy** right under it to **Don't concentrate** (default, keeps concentration manual) or to **Lowest material cost**, **Least concentration**, or **Most gold per point** to have Craftonomics automatically enable concentration and pick the matching reagents when it beats crafting without it. What you own counts at what it would sell for. Patron orders keep their own **Spend concentration on** rule (below).

**The blue row:** when the form holds other materials than Craftonomics would use, a blue row under the materials puts them in Blizzard's form with a click. Hover it to see what it puts in.

- **On the crafting page:** **Use Craftonomics materials**, the crafting strategy's materials. It says how much more they make, or which rank they make instead (e.g. rank 5 instead of rank 4, even when that costs more).
- **On a crafting order:** **Use the most profitable materials**, the cheapest qualities that still reach the order's minimum quality, the same materials the Patron tab prices each order with. If reaching the minimum quality takes concentration, it turns that on too.
- A material you don't have enough of stays as it was, and chat says what to buy.

**Use Craftonomics Reagents:** a checkbox on the crafting order form and the crafting page, above Blizzard's **Use Best Quality Reagents**. While it's on, every order or recipe you open gets Craftonomics' materials put in by itself: the crafting strategy's on the crafting page, the most profitable ones on an order. A slot you change afterwards stays as you set it. Unticking it puts back the materials Blizzard picks by itself, and turns concentration back off if the checkbox turned it on. Only one of the two checkboxes can be on: checking one unchecks the other. It's the same setting on both pages. It shows wherever Blizzard's checkbox does, on orders and recipes whose materials come in qualities. On the crafting page, with concentration on, the **concentration strategy** (see Patron orders below) picks the qualities that make the crafting strategy's rank.

### Shopping list
Under your materials there's a **Shopping list** button. It shows a count when you're short of materials for the crafts in the **Crafts** box (one, until you change it); hover it to see what's missing.

**Click** it to add what you're missing for that many crafts. **Right-click** it to open a menu:

- **For 1 / 5 / 10 crafts:** adds what you're missing for that many crafts, with the amount and quality, to your shopping list (see Separate lists below). Each line shows how many items it would add, or that they're on the list already. With Auctionator, that's an Auctionator shopping list, in its Shopping tab at the auction house. Without it, it's Craftonomics' own list, in its window at the auction house.
- **Other amount...:** type any number of crafts. The last number you typed stays in the menu until you log out or `/reload`.
- **Clear shopping list.**

Adding for the same recipe again only adds what the list doesn't have for it yet: 10 crafts after 5 adds the difference, and the same amount again adds nothing. For more crafts, pick a bigger amount. Another recipe adds to the amounts already on the list. Vendor-sold and soulbound materials are listed in chat instead. Every quality you own counts toward a material, and the cheapest quality is the one added. On the crafting page, when the form can't make the crafting strategy's rank (or a slot is empty), the list adds the qualities the strategy picks instead, so what you buy makes that rank. On a crafting order whose minimum quality the form doesn't reach, the list adds the qualities that do reach it instead, the same ones the Patron tab picks. To buy a specific quality, click the material to pick it first (see above).

Shortcut: **Ctrl-click** clears the list, without the menu.

**Checked off as you get them:** materials come off the list as they arrive: bought at the auction house, looted, taken from the mailbox or crafted. (Auction house items that aren't commodities come by mail, so they're checked off once you take them out.) Chat says what came off, and when the list is done. Only what Craftonomics added is checked off: lines you add yourself in Auctionator stay. Moving things between your bags, bank and warband bank doesn't count. Turn off **Check off what you get** in the options to keep the list until you clear it.

**Just one material:** click the cart next to a material you're short of, or **Shift-click** the material, to add only what you're missing of it, for the crafts in the Crafts box. Pick a quality first by clicking it, and that quality is what gets added. With the TSM search, you get a search for just that material.

**Separate lists:** each character and profession gets its own list, like **Thrall - Blacksmithing**. Turn off **one shopping list per character** or **per profession** in the options to share lists instead; with both off, the list is called **Crafting**. Lists from before 1.19.0, named **Craft Profit - ...**, are moved to the new names the next time you log in, along with what's on them.

**Where the list goes:** with Auctionator installed, to an Auctionator shopping list. Without it, to Craftonomics' own shopping list, which shows in its window at the auction house (see [Auction house window](#auction-house-window)). Pick another with **Shop with** at the bottom of the menu, in the gear menu at the bottom of the Patron tab, or in the options: **Auctionator**, **TSM search to copy** or **Craftonomics**.

**TSM search to copy:** when you pick it, the button says **Copy TSM search** instead, with the same menu. Pick an amount and a box shows a search, already selected: press Ctrl+C and paste it into the search box on TSM's Shopping tab. It searches for exactly the ranks you're missing and stops at the amounts you need.

You can hide the Shopping list button and the Patron tab's shopping buttons in the options. The options also have a **Clear** button for the list.

### Patron orders
On the **Patron** orders tab, Blizzard's order list shows Craftonomics' columns where Patron Name, Commission and Reagents were: Materials, Rewards and Profit, then Blizzard's time left, then Actions at the end. Clicking anywhere else on a row still opens the order.

- **Materials:** **Ready** with a green check when you have everything, in the qualities that make the most profit, or how many you're missing, in orange. Hover it to see exactly what's missing. What you own counts once down the list: the order you started takes what it needs first, then the others, most profitable first, so two orders that need the same materials don't both say Ready on one stack; the one that comes up short shows what it's missing. Orders whose recipe you don't know say **Recipe not known** under Profit.
- **Rewards:** what the patron gives besides the commission, as icons: profession knowledge (its count in green), Artisan's Moxie, items. Hover one for its tooltip and what it sells for; hovering an **Artisan's Consortium Payout** bag or **Artisan's Moxie** shows the drops Craftonomics has learned from bags you've opened, and right-clicking opens the **Learned bag drops** window.
- **Profit:** the order's profit or loss, in green or red: the commission after the cut, plus the rewards that sell, minus the materials you supply. If reaching its minimum quality takes concentration, the amount follows, e.g. **38** with the concentration icon. Hover it for the commission, material cost, rewards and the patron's name, and the qualities picked. Click the **Profit** header to sort the orders by profit, most first; click it again for least first. Clicking Name or the clock sorts the Blizzard way again.
- **Actions:** a cart button when you're missing something: **click** it to add what's missing to the shopping list, or **Shift-click** it to take that back off. Adding an order that's already on the list adds nothing twice, also through Add profitable or Add all. Shift-click removes what the order put on the list, including through Add profitable or Add all, or what it's missing now if that's nothing. Next to it, the craft button (below). Click the **Actions** header to put the orders you can craft now first (the one you started, then the ones you have everything for); click it again for the ones to shop for first. While it sorts, the header shows the hammer or the cart. Each group goes by profit, and only one header sorts at a time.

**Craft from the list:** a ready order gets a craft button in its Actions. Each click does the next step of that order, and its icon shows which: a scroll to **start** it, a hammer to **craft** it with the qualities picked (and concentration, if its minimum quality needs it), a watch while it's crafting, then coins to **complete** it and collect the rewards. The game asks for a click for each step, and only one order can be started at a time, so while one is in progress only that order has the button, and its Materials say **Started**, **Crafting...** or **Crafted**. Chat confirms each step, and says so if the game turns one down (the recipe needs an anvil nearby, say). When a craft procs resourcefulness, the bonus gold pops up from that order's profit and the list's border flashes gold, as on the panel (the same options turn the animation and the coin sound off).

**Next order:** the button at the right end under the list does the same for you, one click per step, without looking for the order. It finishes the order you've started, then starts the most profitable order you have everything for. Its label says what the click does: **Start next order**, **Craft order** or **Complete order**. Once the profitable orders are done, it goes on to the ones that lose gold, smallest loss first, for their knowledge or other rewards; turn off **Next order: include orders that lose gold** in the gear menu or the options to stop after the profitable ones. Hover it to see which order the click is for, and its profit. It's greyed out while the game is still finishing a step, for a moment after each click and each new step, and when no order is ready (the tooltip says why).

Above the list, next to the order tabs:
- **Add profitable** adds what you're missing for every order that makes a profit and whose minimum quality you can reach.
- **Add all** adds what you're missing for every order at once, except the ones whose minimum quality you can't reach even with the best materials and concentration.

Either way, materials you own count once across all the orders, and what the patrons provide is never added. With the TSM search, they're **Copy profitable** and **Copy all**. Hover them to see how many orders and materials they cover.

**With the TSM search:** there's no shopping list, so the Patron tab builds one TSM search instead. Each cart click adds that order to it, and **Copy profitable** and **Copy all** add theirs; every time, a box shows the whole search, already selected: press Ctrl+C and paste it into the search box on TSM's Shopping tab. Amounts add up across the orders, and what you own counts once. **Shift-click** a cart to take its order back out. Carts of the orders in the search are lit. The search follows what you're still missing, so materials you've bought since drop out, and so do orders you complete. Under the list, **TSM search: 3 patron orders** shows the search again when you click it; **Clear TSM search** in the gear menu empties it, and it starts empty each time you log in.

Under the list: how much concentration the orders use, this session's total (click to reset it), the **Materials** and **Reach** dropdowns (below), the **Next order** button, and a gear with the list's choices: which orders get your concentration first, the concentration strategy, Next order: include orders that lose gold, Count estimated value of patron bags and Moxie, Learned bag drops..., Shop with, Clear shopping list and the options.

**Minimum quality:** for an order with a minimum quality, profit and the shopping list use the cheapest mix of material qualities that still reaches it, counting what the patron provides. Hover its profit to see the minimum and the qualities picked. If even the best materials can't reach it, its Materials say **Can't craft**, its profit turns grey, and Add profitable and Add all skip it. Orders without a minimum use the cheapest quality of each material. Optional and finishing reagents that raise your skill never count toward reaching the minimum here: they're used up by the craft, so the picks get there without them. Either way, what you own counts at what it would sell for after the 5% auction house cut, so a rank you have is only swapped for one to buy when that comes out cheaper.

**Crafting orders' own choices**, for every order (patron, public, guild, personal): on the panel of an open order, the **Materials** and **Reach** dropdowns under the Patron list, or the options, separate from the crafting strategy, which only the crafting page and Best crafts follow:
- **Order materials:** **Cheapest** (default) uses the cheapest qualities that reach the minimum, whether you own them or buy them. **Use what I own** uses the qualities you own first and only buys what you're short of, at the cheapest quality that still reaches the minimum; orders without a minimum use the quality that needs the least bought.
- **Reach the minimum with:** **Better materials** (default) uses higher-rank materials first and concentration only when no materials get there. **Concentration** uses concentration with lower-rank materials first, so an order you have rank 1 materials for shows **Ready** with its concentration instead of asking for rank 2. Orders left without concentration (it ran out, or Spend concentration on is set to Don't use concentration) go back to better materials.

**Concentration:** the orders that need concentration share what you have. By default the orders that make the most gold per concentration point get it first; the options, or the gear under the list, can put orders that reward profession knowledge first instead. Once it runs out, the rest show their concentration in red, their profit turns grey, their Materials say **No concentration** when nothing's missing, and Add profitable and Add all skip them.

**Don't use concentration:** the third choice for which orders get concentration. Patron orders then never spend it: an order that only reaches its minimum quality with concentration shows its profit in grey and **No concentration** under Materials, with no cart and no craft button, and Add profitable and Add all skip it. On its order form, Use Craftonomics Reagents and the blue row leave the materials alone. Orders that reach their minimum without concentration work as usual, and the crafting page isn't affected.

**Concentration strategy:** a dropdown on the panel (under Crafting strategy on the crafting page, and on an order with a minimum quality), in the gear menu under the list and in the options. It says which material qualities are picked within your crafting strategy's rank where concentration is spent: on an order that only reaches its minimum quality with concentration, and on the crafting page with Concentrate on (ignored with **Cheapest materials**, and picking only among mixes with the same out-of-pocket cost with **Use what I own**). **Lowest material cost** (default): the cheapest qualities for that rank, whatever concentration they take. **Least concentration**: the qualities that need the least of it, and the cheapest of those, so your concentration covers more crafts; the materials cost more. **Most gold per point**: the qualities that earn the most gold for each concentration point, so cheaper materials win when what they save is worth the extra concentration. Use Craftonomics Reagents and the blue row on the order form pick the same materials.

**Learned bag drops (patron bags and Moxie):** Craftonomics learns what drops from **Artisan's Consortium Payout** bags and 600-Moxie **Surplus Reagents** bags as you open them, and prices those drops live from the auction house (after the 5% auction house cut when enabled; soulbound drops count as zero, and each Artisan's Moxie is valued as 1/600 of its profession's opened Surplus Reagents bag). Turn on **Count estimated value of patron bags and Moxie** (off by default) in Patron orders options or the Patron tab's gear menu to include those estimates in order profits, sorting, Add profitable, Next order, and concentration picks. Hover any bag or Moxie reward for its drop rates, average quantities, and estimated value, or inspect and reset your learned history from Patron orders options, the Patron tab's gear menu, right-clicking a bag or Moxie icon, or `/crafto bags`.

Turn off **Show on the Patron tab** in the options to get Blizzard's own columns back.

### Best crafts
Click the **Best crafts** tab next to the profession window's own tabs, click the minimap button, or type `/crafto best`. It opens by itself in its own movable, resizable window (without opening the profession window, with a **Profession** dropdown to switch between your professions, a **Text size** selector from 12pt to 20pt at the top right, and a resize corner at the bottom right), listing every recipe you know in that profession (using saved scan data at today's prices when the profession window is closed), most profitable first. While your profession window is open, a newly opened profession works out each recipe for a few seconds and shows how far it's got at the bottom.

- **Expected** (or **Profit**): what one craft makes after the 5% auction house cut, at the rank your crafting strategy picks (without concentration), with the materials it picks: the same ones the crafting page would use. With **Count procs in profits** on (the default), it's what a craft makes on average with procs, and the list ranks by it; off, the column is **Profit**, without them. Its quality icon is after the name. Recipes whose item has no auction price at the rank you'd make say **No price**, in grey, at the bottom.
- **Gold/day:** roughly what the recipe could make in a day: the profit on each item times how many sell per day. So a recipe with a big profit that hardly sells stops looking better than one that sells all day. It's for comparing recipes, not a promise: with TSM it counts sales across your whole region, and you'd only get a share of them; without TSM, your own sales from the last 14 days. Recipes that lose gold or haven't sold show **-**. The list still opens sorted by profit; click the header to sort by it.
- **Per point** (off by default, pick it with the columns below): what each concentration point earns with the recipe: how much more a craft makes when you concentrate to reach the next rank, divided by the concentration that takes, with the materials the concentration strategy picks. Sort by it to see where your concentration is worth the most. Recipes where concentrating adds nothing show **-**.
- **Return** (off by default, pick it with the columns below): the profit as a share of what the materials cost: **+25%** means every 100 gold of materials makes 25 gold. Sort by it to see which recipes leave the most room if prices move. Recipes without a profit or a material cost show **-**. On WoW Forever it shows by default.
- **Listed:** how many were up for sale the last time Auctionator saw them, in grey when that was 3 days ago or more. Needs Auctionator; without it, **-**.
- **Sells/day** (with TSM): how many sell per day across your region, on average.
- **Sale rate** (with TSM, or once you have sold/expired auction mail): the share of an item's auctions that sell, colored from red for one that hardly sells to green for one that always does. With TSM, it counts across your region; without TSM, it counts your own sold vs expired auctions from the last 60 days (excluding cancellations). Click its header to sort by it.
- **Trend** (with TSM, or with Auctionator's or Craftonomics' scan history; off by default on Retail, pick it with the columns below): how far the item's market value is from its historical price: **-20%** in red means it's 20% below it, **+14%** in green that it's 14% above. Click its header to sort by it. On WoW Forever it shows by default.
- **You sold** (without TSM, in place of Sells/day): how many your characters sold on the auction house in the last 14 days, counted from the auction house's mail each time you open your mailbox. It starts counting with this version, so it fills in over the first two weeks. With TSM, it's in each row's tooltip instead.
- **Three dots:** the row's menu, also on a right-click anywhere on the row. **Shop for 1 craft** adds what's missing for one craft, **Shop for more crafts** picks how many, **Pin to top** keeps the recipe above the rest, and **Ignore** hides it (see below). Shopping buys the qualities the row is priced with.
- **Icons:** a pin at the start of a pinned recipe's row. After the name, the rank it's priced at, the first-craft icon when crafting it the first time gives profession knowledge, and a watch when it's on cooldown. A long name is cut short so they always show.

**Hover a row** for the sale price, each material and its price, the profit, and what concentration would add (e.g. **+95g for 38 concentration, 2g 50s per point**). For items with ranks, each rank's price and how many of it are listed, so a rank nobody buys stands out.

**Click a row** to open the profession window directly to that recipe while keeping Best crafts open beside it. With **Use Craftonomics Reagents** on, its materials go straight in. Click **Best crafts** again (or press Escape / X) to close the window.

The window stays open when you switch to another profession and automatically updates with that profession's recipes once they show. Drag it by its title area or resize it from the bottom-right corner; its position and size are remembered (reset them from Panel options).

Click a column header to sort by it; click again to reverse. Recipes without a value for that column stay at the bottom either way. Shift-click another header to sort by it second, for recipes that are equal on the first. The first column's header is gold; the second is light blue. Shift-click a different header to make that the second one instead, or one that's already sorting to reverse just that column. A plain click goes back to one column. Type in the search box to find a recipe by the item it makes, or by a material it uses: **Copper Bar** lists every recipe that takes Copper Bars.

**Pick the columns:** right-click any column header, or open **Filter → Columns**, for a checkbox per column; **Default columns** puts them back. Item, Expected (or Profit) and, in All characters, Crafter always show, and the list only offers columns that can show with your price addons. Hiding the column the list is sorted by sorts it by profit. Your pick is the same for all your characters.

**Filter:** the button next to the search box.
- **Profitable only** hides the recipes that lose gold or have no price.
- **Count procs in profits** switches the first column between Expected and Profit (also in the options).
- **Columns:** which columns show (see above).
- **Show:** a checkbox for each kind of item the profession makes, with how many: **Gear** (weapons, armor and profession tools), **Decor**, **Materials** (reagents, trade goods and gems), **Enchants and kits**, **Consumables**, **Bags** and **Other**. **Show all** and **Hide all** set them all at once.
- **Show ignored recipes** shows the recipes you ignored (below), in grey and marked **ignored**. **Stop ignoring all** brings back every ignored recipe of the profession shown.
- The list remembers the filter. The small red button on it puts everything back (ignored recipes stay ignored).

**Pin a recipe:** pick **Pin to top** in its menu to keep it above the rest, whatever the sort. Pinned recipes sort among themselves the same way, and still follow the filters and the search. Pick **Unpin** to put it back. Pins are the same for all your characters.

**Ignore a recipe:** pick **Ignore** in its menu to hide it from the list, for when an item is priced far too high for no reason. With Show ignored recipes on, the menu says **Stop ignoring** instead. Ignoring a pinned recipe unpins it. The ignore list is the same for all your characters.

- Concentration isn't used for the ranking; the row's tooltip shows what it would add.
- It starts on the profession shown, for this character. **All characters** (below) shows the rest.
- It works out the list again when you gain skill, spend specialization points or change profession gear while it's open.

**All characters:** the button at the bottom of the list puts every profession of all your characters in one list, so you can see which character to log in to for the most gold. Left of it, **All recipes** opens the All recipes window. Shopping from a row puts its materials on that character and profession's shopping list. Click the button again to go back to the profession shown.

- A **Crafter** column shows who makes each recipe, in class color. Click its header to sort by it, or type a character's name in the search box.
- A recipe two characters know shows once for each, at the rank that character can reach.
- A character shows up after opening Best crafts once, for each profession. Its ranks and proc chances are from that moment, because the game only says how a craft turns out for the character whose profession window is open. Open the list on that character again after it gains skill or spends specialization points. Prices are always today's.
- Hover a row to see when its skill data is from. It turns red after 7 days.
- **Click** a recipe of another profession on this character to open it. Another character's recipe can't be opened from here, so chat says who to log in to.
- Shopping works on every row, so you can buy materials for another character. They go on this character's shopping list, and what this character owns counts as yours.
- First-craft and cooldown icons only show on this character's recipes.
- Forgetting a character in the options (**Saved characters: Forget...**) takes it off this list too.

### Best rank on tooltips
Hover an item you can craft, in your bags, at the auction house or in a chat link, and its tooltip gets a **Craft Rank** line: the highest rank each of your characters can make it at with the top quality of every material.

- One line for each character that knows the recipe, in its class color, best rank first. Characters on another realm show their realm too. Switch to **this character only** in the options for a single line.
- Deleted, renamed or moved a character? Forget it in the options (**Saved characters: Forget...**).

- **Max rank** in green when you can make it at the top rank, or **Rank 3 of 5** in orange when you can't yet.
- If concentration reaches a higher rank, that rank is shown, with the concentration it takes, e.g. **Max rank (38 concentration)**. You can hide the concentration in the options.
- **with optional reagents:** a second line under it when optional reagents make the item harder to craft, like the ones that raise its item level. It shows the best rank with the one that makes it hardest in each optional slot, at its top rank. Only shown when it's lower than without them, or takes more concentration.
- Finishing materials aren't counted.
- Only for recipes that come in ranks.
- It updates each time you open your profession window, so after you gain skill or spend specialization points, open the window once on that character. A character shows up after you've opened its profession window once.

### Prices on item tooltips
Item tooltips get a few lines on what the item is worth, each with its own option (Tooltips page), all on by default:

- **Vendor Buy:** what a vendor charges for one, for items a vendor sells, once your price addon has seen one sell it. On WoW Forever, common crafting reagents are always known.
- **Vendor Sell:** what a vendor pays you for one.
- **The auction price,** named after where it comes from: **TSM Market Value** (or the other TSM price you picked for crafted items), **Auctionator**, or **Craftonomics scan**.
- **Market Value** (with Auctionator's or Craftonomics' scan history, when not already pricing from TSM): the item's 14-day average price, with extreme outliers filtered out.
- **Craft Cost:** what the materials to craft one of the item cost, even on a character without that profession, following your **Crafting strategy** and **Price addon**.
- **Craft vs AH:** crafting profit (after the 5% auction house cut when enabled) as a share of craft cost, with a hint: **Craft +27%** in green when crafting profits by 3% or more, **Buy -21%** in light blue when crafting loses 3% or more, or **Even** in between.
- **Lowest vs Market** (or **TSM Lowest vs Market** with TSM): how far the item's lowest auction is from its market value, with a hint: **Cheap -18%** in green when it's 3% or more below, **Expensive +12%** in light blue when it's 3% or more above, **Even** in between. Only while someone has an auction up. With **Freshest prices** as your Price addon and TSM, a newer scan's lowest auction shows as **Lowest vs TSM Market**.
- **Sale Rate** (**TSM Sale Rate** with TSM, or **Your Sale Rate** without TSM): the share of the item's auctions that sell. With TSM it counts across your region (on WoW Forever, every ruleset of your region together); without TSM it counts your own finished auctions over the last 60 days (`sold / (sold + expired)`, excluding cancellations, stored separately so clearing the Ledger doesn't reset it).
- **Trend** (or **TSM Trend** with TSM): how far the item's 14-day market value is from its 60-day historical price, like **-20%** in red or **+14%** in green (needs at least 3 days of scans when using Auctionator or Craftonomics' scan).
- **AH Deposit 12h / 24h / 48h** (on WoW Forever, **2h / 8h / 24h**): what posting one costs. You get the deposit back when the item sells and lose it when it doesn't, so a deposit close to the price shows it's hardly worth posting.
- **Expected Deposit 12h / 24h / 48h** (off by default): the average deposits lost before the item sells based on its sale rate (`deposit * (1/saleRate - 1)`), since the final sale refunds its deposit. At a 33% sale rate, that's twice a single deposit. Uses TSM's sale rate or your personal sale rate once you have at least 3 finished auctions.
- **Best Craft:** on a material, the most profitable recipe this character knows that takes it, with what one craft of it makes. The profit is on the **Best Craft** line, and under it, set in, the profession's icon and what the recipe makes. It follows chains, up to four crafts long: when what a recipe makes goes into another recipe that makes more (Heavy Stone into Heavy Blasting Powder, and that into a bomb), the line shows that last recipe's profit, and the crafts on the way are listed under it in order, each set in further than the one before. It's the Best crafts list's profit, so it follows your crafting strategy. A profession's recipes count once you've opened its profession window on this character. Recipes with no price for what they make, or for one of their materials, are left out, and the line only shows when the best recipe makes a profit. Hold **Shift** to also see the craft's **Return** (its profit as a share of what its materials cost, like **+25%**) and, with TSM, the TSM sale rate of what the recipe makes (outside your bags, hold Shift first, then hover the item). **Best craft's return** and **Best craft's sale rate** on the Tooltips page show each always, or never. With **Weigh best craft by sale rate** on (off by default), a recipe's profit counts in full when what it makes has a TSM sale rate of 70% or more, and for less below that, in proportion: at 35% it counts for half. So a craft that sells well can beat one that makes more but rarely sells. The line still shows the real profit; a recipe TSM has no sale rate for counts in full. With **Weigh best craft by return** on (off by default), a recipe's profit counts for more the higher its return (its profit as a share of what its materials cost) and for less the lower: as it is at 25%, double at 50%, half at 12.5%, and never more than four times, which a return of 100% reaches. So a craft that risks little gold for its profit can beat one that makes more from costly materials. With both options on, both count.
- **Recipe Profit:** on a recipe you can learn (a pattern, plan, schematic...), what one craft of the recipe it teaches makes, in green, or loses, in red, whether or not you know the recipe. Under it, set in, the profession's icon and what the recipe makes. It's priced as the All recipes window prices it: the materials bought and what the craft makes sold; on Retail at the rank picked in that window. The craft's **Return** and TSM sale rate show under it as **Best craft's return** and **Best craft's sale rate** say. Recipes with no price for what they make or for one of their materials have no line, nor do recipes that make an item bound when picked up, nor enchanting formulas on WoW Forever, where an enchant makes nothing to sell.

For a stack in your bags, hold **Shift**: **Vendor Sell** and the auction price get a **For (x20)** line with the whole stack's amount, and **AH Deposit** shows the deposit for the whole stack.

Items you can't post, like soulbound ones, show only their vendor prices. On characters using TSM prices saved for alts, the auction price is the saved price's own line instead.

## WoW Forever
Craftonomics works on WoW Forever: the panel, Best crafts, the shopping list and the Ledger. Forever's crafting has no ranks, procs, concentration or crafting orders, so everything about those stays out of sight there, options included. What's different:

- **Best crafts** opens from a tab with Craftonomics' logo, under your profession tabs on the right of the profession window. Click it again to go back to your recipes.
- **Craft Queue:** click **Queue** on the crafting panel (or right-click a row in **Best crafts**) to track recipes you plan to make in a movable, resizable **Craft Queue** window — opened from the minimap button's right-click menu, right-clicking the panel's **Queue** button, or `/crafto queue`. Shows ready/bank/missing status and estimated profit, clicks through to any recipe with its remaining count filled in, counts down automatically as you craft, and has a **Shop for queue** button to add missing materials across every craft at once.
- **Net profit** or **Net loss** appears above the sale proceeds and material cost. When disenchanting pays more, **Disenchant advantage** shows how much more you can expect compared with selling. **Market details** has the sale rate, price trend, deposit warning and disenchant value. Click its heading to close or open it; it stays as you left it.
- **Crafting strategy** says where the materials you're missing come from:
  - **Buy missing** (default): bought at their auction house price.
  - **Craft myself:** a material you know the recipe for costs what crafting it costs, down to what has to be bought (Copper Tube costs its Copper Bars and Weak Flux, and the bars their ore). The shopping list buys those instead, and the panel marks such materials with a hammer. Click one to open its recipe, in its own profession's window if it's another profession's. A **Back to** row then shows at the top of the panel: click it to return to the recipe you came from, so you can craft each material and jump back. The material's **Crafts** box starts on what you're short of for the crafts you were looking at (5 crafts that each take one, with 2 in your bags, opens it on 3), and going back puts the first recipe's number back. What you own counts once, at every step. Recipes from all this character's professions count, once you've opened that profession's Best crafts list, so Engineering can use your smelting.
  - **Cheapest way:** a mix of the two. Each material you know the recipe for is crafted or bought, whichever costs less, at every step down, so the craft makes the most profit (cooldown-locked crafts like transmutes and Mooncloth are skipped in both **Craft myself** and **Cheapest way** unless **Use cooldown crafts for materials** is turned on). A material with no auction house price is crafted, and one that costs the same either way is bought. The shopping list buys what that takes, and only the materials that come out as crafted get the hammer.
- **Per skill-up:** in Best crafts (in Gold/day's place, which stays in each row's tooltip) and on the panel, what one skill point costs with a recipe at your skill: the materials, minus what the item is worth back (its auction price after the cut, or what a vendor pays if that's more), divided by the chance a craft gives a skill-up. Orange recipes always give one; yellow and green ones less often the closer they get to grey; grey ones never, and show **-** in Best crafts (the panel leaves the line out for them). A recipe that makes gold shows **Free**: its skill points cost nothing. Click its header to sort cheapest first: the free ones first, surest skill-up first, then the rest from the cheapest. Hover a row, or look at the panel, for the recipe's color and chance.
- **Chance:** in Best crafts, next to Per skill-up, the chance a craft gives a skill-up at your skill, in the recipe's color (orange, yellow, green); grey recipes show **-**. Click its header to put the surest skill-ups first.
- **Enchants** make nothing to sell on Forever, which has no vellums or enchant scrolls. In Best crafts an enchant shows a scroll, what its materials cost and what a skill point costs with it, and a dash for its profit.
- **Sale rate** (with TSM, or from your own auction mail history): in Best crafts, in place of Sells/day and Listed with TSM (or beside Listed without TSM), the share of an item's auctions that sell: a high rate means it sells, a low one that most auctions expire. With TSM it counts every ruleset of your region together (Normal, PvP...), not just yours. Click its header to sort by it.
- **Trend** (with TSM, or with Auctionator's or Craftonomics' scan history): in Best crafts, next to Sale rate (or Listed), how far the item's market value on your realm is from its historical price, like **-20%** or **+14%**. Click its header to sort by it, or right-click a header to hide it.
- **Vendor reagents** (thread, flux, vials, dyes, salt, spices and more) cost their vendor price even before your price addon has seen a vendor sell them.
- Amounts show the two biggest coins, like **1s 4c** or **4g 12s**.

## All recipes
A window with every profession's recipes that make something you can trade, whether or not one of your characters knows them, so you can see what's worth making and what's selling. Open it from the **All recipes** button in the Best crafts window, from the minimap button's right-click menu, or with `/crafto recipes`. It prices every recipe when it opens, which takes a moment.

Every recipe is priced as if you bought all its materials (at a vendor when one sells them, otherwise on the auction house) and sold what one craft makes, at today's prices. A recipe that makes a varying number of items counts the average.

- **Columns:** the item, its profession, **Skill** (WoW Forever), **Materials** (what they cost, in red), **Gross Profit** (what one craft's items sell for after enabled fees, or vendor sell price if higher), **Net Profit** (Gross Profit minus Materials), **TSM Sale Rate** (or **Your Sale Rate** without TSM once you have auction mail history), and with TSM on Retail, **Sold per Day**. Click **Columns** next to Filters (or right-click any column header) to select up to 6 optional columns alongside **Item** and **Net Profit** — including **Sale Each**, **Return**, **Gold/day**, **Exp. Deposit**, **Trend**, and **Listed** — or reset to **Default columns**. Hover a row for its materials and what each costs.
- **Expansion** (Retail): the dropdown shows one expansion's recipes at a time, starting on the newest. Picking another prices its recipes, which takes a moment.
- **Rank** (Retail): nobody's skill is there to say which rank a craft would come out at, so you pick. **Highest rank, best materials** (default) prices each recipe at its highest rank with the best quality of every material; a skilled crafter often reaches that rank with cheaper materials. **Lowest rank, cheapest materials** prices it at its lowest rank. The rank shows after the item's name. Multicraft, resourcefulness and concentration aren't counted, and an enchant is priced as the scroll it makes, with its vellum.
- **Skill** (WoW Forever): the skill the recipe needs, in orange. The game only says that for recipes learned from a recipe item (a pattern, plans, a schematic). For a recipe a trainer teaches, it's the skill where the recipe turns yellow, in yellow: you can learn it by then, often a little sooner.
- **Enchants** (WoW Forever): an enchant makes nothing to sell there, so it's listed under its own name with a scroll, its skill and what its materials cost, and a dash for the rest. The profit and sale rate filters leave enchants out.
- **Sort:** click a column's name to sort by it, and again to reverse. Shift-click another to sort by that one second, and one more third. Their names turn gold, light blue and light green. It starts on what sells most a day, or the most Net Profit without TSM.
- **Search:** type part of an item's, a recipe's or a **material's** name, so **Copper Bar** lists everything made from Copper Bars. The dropdown on the right shows one profession.
- **Filters:** **Only profitable** (Net Profit above zero), **Min Net Profit** in gold, silver and copper, and a lowest and highest **Sale Rate** in percent (when TSM or personal sale rate data is available). The button says how many are on, **Clear** empties them, and they're remembered.
- **Heatmap** (with TSM, or with Auctionator's or Craftonomics' scan history): the dropdown at the bottom right switches the list to a heatmap of the same recipes, **Heatmap: crafted items** or **Heatmap: materials**. Every item is a tile. Its color is the price trend: red when its market value is below its historical price, green when it's above, strongest from 50%. With TSM, a tile's size is the gold of the item sold in a day (TSM's sold per day times its market value); without TSM, its size is the gold value currently listed on the auction house (how many are listed times its market value). Crafted items are grouped by profession, materials by what kind of item they are (Metal & Stone, Herb, Cloth). Click a group to see only its items, and right-click or **Back** to return. Hover a tile for its trend, market value, historical price, sales or listed count, and sale rate. Items too small for a tile of their own share a **more** tile; with a group shown alone, click it to see them. The search, the profession and the filters apply to the heatmap too, and items without enough trend or size data are left out.
- **Left out:** items that are bound when picked up, and items with no auction price. The line at the bottom says how many have no price. On Retail, also recipes that belong to no expansion, like weapon illusions.
- Without TSM, Sold per Day is unavailable (TSM's region data).

## Auction house window
Craftonomics adds a **Craftonomics logo side tab** to the right edge of Blizzard's auction house window (stacking cleanly alongside other side tabs like All The Things). Clicking it opens a full-width overlay with five modes across the top: **Shopping**, **Sell**, **My auctions**, **Sniper**, and **Prices**. The side tab is always available whether Auctionator is installed or not, without interfering with Blizzard's or Auctionator's bottom tabs.

**Auction house roles:** under **Options → Craftonomics → Auction house**, choose which addon handles overlapping automatic actions:

- **At the auction house, use** (when Auctionator is installed): sets all three roles below to **Auctionator** or **Craftonomics** at once, or shows **Custom** when they differ.
- **Shopping list:** where missing materials and **Search AH** go — **Auctionator**, **Craftonomics**, or **TSM search to copy**.
- **Sell tab:** which sell tab opens when you right-click an item in your bags at the auction house — **Auctionator** or **Craftonomics** (or **Craftonomics** / **Blizzard** when Auctionator isn't installed).
- **Price scans** (when Auctionator is installed): whether Craftonomics runs automatic price scans when you open the auction house (**Auctionator** or **Craftonomics**).

When **Open automatically at the auction house** is on and Craftonomics' shopping list has items to buy, opening the auction house jumps straight to Craftonomics' **Shopping** mode. Away from the auction house (and at vendors or banks), `/crafto shop` or the minimap menu opens the standalone resizable Shopping list window.

### Shopping mode
Two-pane shopping view with your lists on the left and a live search bar and sortable results table (**Item | Price | vs Mkt | Need | Avail.**) on the right.

- **Click** any material in your list or results to open Craftonomics' built-in inline **Buy** pane right inside **Shopping** — pre-filled with the quantity you need, showing price tiers or individual listings, and updating **Need → Done** as you buy.
- **Right-click** a material to take it off the list. **Clear** next to a list's name empties that list.
- Materials check off as you buy, loot, or craft them.

### Sell mode
Everything in your bags that can be auctioned, with what one sells for and how many you have. The price is your price addon's (or Craftonomics' own scan's), and shows **-** when there's none. With TSM or personal auction mail history, a column between them shows the sale rate: the share of the item's auctions that sell.

Picking an item asks the auction house what it's listed for right now. When your prices come from Craftonomics' own scan or from **Freshest prices**, that lowest price becomes the item's price everywhere: this list, the panel, Best crafts and tooltips. So does the price of any item My auctions checks, or the game's own window lists.

- **One list:** your favorites come first, marked with a star, then everything else.
- **Sort:** click a column's name (Item, Price, Sale rate, Amount) to sort by it, and click again to reverse. Items with no price or no sale rate go last.
- **Search:** type part of a name in the box above the list.
- **Right-click** an item to add it to your favorites or hide it from the list. A line at the bottom says how many are hidden; click it to list them, and right-click one to bring it back.
- **Click** an item to pick it, or right-click it in your bags (or drag it onto the game's sell page). With the window on another tab, that switches it to Sell. The list scrolls to it. The price starts at the lowest listing, and the amount at all you have. When a vendor pays more than the lowest listing, the price is left empty and the tab says so. Gear is priced from listings of its own item level.
- **Lasts:** how long the auction runs. **Default posting time** in the options sets what every newly picked item starts on.
- The line under them shows the deposit and what you get after the 5% cut.
- **Post** puts the auction up and moves on to the next item in the list. **Skip** moves on without posting.

The game's own sell page is filled in with the same item, price, amount and duration, so its Create Auction button posts the same auction, and its list shows what the item is listed for. A price, amount or duration you change there, like clicking a listing to match it, changes in the tab too.

### My auctions tab
Your auctions in the top pane (undercut ones first), each with your price, competition, time left, and status (**Undercut**, **Not first**, **Lowest**, **Sold**, or **Bid only**). Below it, the **Postings** pane shows every live posting for the selected auction in exact auction house order — **Unit Price**, **Qty**, **Owner** (**Yours** highlighted in gold vs. **Other**), and **Units ahead** — so you can inspect full price ladders and queue positions at a glance. Click any auction to inspect its postings; cancelling an auction refreshes that item's postings automatically.

**Not first** means nobody asks less than you, but others at your price are listed before yours (e.g. **5 ahead (tied)**). An undercut auction also shows how many units sit ahead of yours, with **+** when more may exist beyond the listings shown. **Cancel next undercut** leaves Not first auctions alone.

- **Cancel** takes that auction down. It comes back in the mail, without its deposit. Cancelling an auction someone has bid on costs gold, so that one asks first.
- **Cancel next undercut** cancels one undercut auction for each click, since the game takes one cancel per click. Auctions someone has bid on are left to their own Cancel button.
- **Check again** reads your auctions and everyone's prices again.

Opening the tab switches the game's window to its own Auctions tab.

### Sniper mode
Scans live auction house listings against 14-day Market Value (from TSM, Auctionator history, or Craftonomics' scan history) to surface underpriced deals in a sortable table (**Item | Buyout | Market | vs Mkt | Profit | Sale rate | Avail.**).

- **Filters:** pick a **Category**, set **`vs Mkt <=`** percentage and **`Min profit`** (gold and silver on Retail; gold, silver, and copper on WoW Forever), and open the **Filter** menu for **Repeat scan continuously** (off by default), **Alert sound on new deals**, **Current expansion only** (Retail), **Hide gear**, **Min quality**, **Min sale rate**, and **Clear ignored**.
- **Click** a deal to pause scanning and open Craftonomics' inline **Buy** pane right inside Sniper (with a market comparison badge and live listing refresh); **right-click** a deal to ignore that item for the session.

### Prices mode
Where your prices come from, when the auction house was last scanned and how many items the scan found.

- **Scan now** reads the lowest price of everything on the auction house and how many are up, and keeps 60 days of daily prices for **Market Value**, **Trend**, **Lowest vs Market**, and the **Heatmap**. It can take a few minutes on a busy auction house. Until it's done the auction house takes no new auctions or cancels, and the Sell and My auctions modes say **Scan is in progress**, with a **Stop scan** button beside it. **Stop** ends it early and keeps what it read.
- Craftonomics prices your materials and crafts with its scan when neither TSM nor Auctionator does, for items those two have no price for, or always when you pick **Craftonomics' scan only** under **Price addon** in the options.
- With neither TSM nor Auctionator, a scan starts by itself when you open the auction house, at most once an hour. Turn that off with **Scan when I open the auction house**, on the tab or in the options.
- What vendors sell is learned as you visit them.

At the auction house, `/crafto shop`, `/crafto sell`, `/crafto auctions`, `/crafto sniper`, and `/crafto prices` open Craftonomics directly on that mode, and `/crafto scan` starts a price scan. From anywhere in the world, `/crafto ah [search]` (or `/crafto browse`) opens the **Offline Auction House** to browse cached prices by category, quality, and market comparison.

## Minimap button
- **Click:** opens (or closes) the standalone Best crafts window for the profession you opened last, without opening the profession window.
- **Right-click:** a menu with a **Best crafts** submenu for your professions, Craftonomics' shopping list (when you use it), Craft Queue, the Ledger, Craft Session Log, All recipes, the **Offline Auction House**, Crafting strategy, and Options.
- **Hover:** this session's total and your luck.
- Drag it around the minimap. It's also in the minimap's addon menu, and works with minimap button collectors.
- Hide it with **Show minimap button** in the options, or type `/crafto minimap` (type it again to bring it back).

## Ledger

Your crafting history in its own window: whether it's making gold, where the gold went, and how each item is doing. Open it with the book button at the top of the panel, from the minimap button's right-click menu, or with `/crafto ledger`. It records from the moment you have this version, for all your characters.

- **Three totals** at the top: **Profit so far** (orders when they're done, regular crafts as they sell, minus their materials), **On the auction house** (what you crafted that's posted and hasn't sold, for what you posted it for after the cut, with what its materials cost), and **If it all sells** (the profit so far plus what the posted items would make). Each counts only the crafts with a materials cost on record, so the numbers on it belong together. Hover one for its sum line by line, what's left out and what it sold for, and how the forecast did. An auction counts as posted until it sells, you cancel it or its time is over; what you still have and haven't posted isn't counted in these totals.
- **Where the gold you put into materials went:** a bar beside the totals splits it into what's in items that **sold**, in items that are **posted** on the auction house, in items you still have that are **not posted**, in items you **used** in your own crafts, and in items that are **gone** without a sale. Hover a part for its share.
- **Three things that stand out:** your **best earner**, the item that's **not selling** (the most gold waiting with none sold), and the one **furthest under its forecast**. Click one to see only that item.
- **One row per item**, rank and type of craft: how many you **made** and **sold**, how many are **gone** without a sale, how many are **left** and how many of those are **posted** on the auction house, the **profit**, and **How it's going** in a few words, like **Selling well**, **On the auction house, worth 2g 33s**, **Not posted**, **Not selling for 5 days**, **28% under its forecast** or **Material: 5 used in your crafts**. Click a column's name to sort.
- **Click an item to open it** on its crafts: when each was made, by whom, how many, what sold and its profit. Hover an item for the game's own tooltip of it, followed by what its row doesn't show: its cost, sale price and profit each, the margin, days to sell and how the forecast did.
- Crafts from more than 90 days ago show at the bottom, one line per month, when no character, profession or type is picked and nothing is searched for.
- **Purchases** tab: one row per item and rank: how many you bought, what you spent, what you paid each against your price source at the time, and what you resold and made on it. Its totals are what you spent, how that compares with your price then, and your resale profit.
- **Filters:** time range, character, profession and type at the top, and a search box. The window opens on the character you're on; pick **All characters** for everyone. Purchases have no profession or type, so those filters don't apply to them. **Export** gives you what's in view to paste into a spreadsheet: the purchases on Purchases, every craft on Crafting. **Clear** forgets the whole Ledger, for all your characters, after asking.

How the numbers work:

- **Orders** count as sold as soon as you finish them, for what they paid. **Regular crafts** count as they sell, after the auction house cut, minus their share of the materials.
- **Sales** come from your "Auction successful" mail, so open your mailbox for them to count, within the 30 days the mail lasts. A sale counts toward your oldest unsold craft of that item and rank, so one craft's result is an estimate; totals are what really sold.
- **Ranks:** the mail only names the item, so Craftonomics also notes what you post, and uses the price to find the rank. If it can't tell, the sale goes to your oldest craft of any rank.
- **Your own crafts used as materials** count as used, at what they were worth when crafted, not as unsold. With **Craft myself** or **Cheapest way** on WoW Forever, the craft they went into already counted them at what they cost to make, so they make no profit of their own: it's all in that craft.
- **Materials cost** is what they were worth when you crafted, not what you paid for them, so profit says whether a craft is worth doing. The bar adds these up, whether you bought or gathered them; what you really paid is on the **Purchases** tab.
- **Purchases** cover the auction house, through any addon, and materials from vendors. A sale no craft explains counts toward what you bought of that item.
- **Where your crafts go:** the Ledger notices when something you crafted leaves you without an auction. **Sold to a vendor** counts as sold, for what the vendor paid. **Used** (thrown, drunk, eaten), **destroyed**, **mailed**, **traded** or put in the **guild bank** counts as **Gone**, with no profit or loss. What you post on the auction house or put in your own banks hasn't left. Made is always Sold plus Gone plus Left; Gone also has what went into your own crafts.
- **Disenchanting is a craft:** each material a disenchant gives you (dust, essences, shards) is on record as crafted, marked **from disenchanting**, and waits to sell like any other craft. When what you disenchanted was something you crafted, that item counts as used in your crafts, and what it cost to make becomes the cost of the materials, split between them by what each is worth. Anything else you disenchant, like a drop, cost nothing to make, so all its materials sell for is profit. If the Ledger couldn't see what a disenchant gave, the item just counts as used.
- **Crafts from before that was tracked** are still on record as left. **Check what I have** compares what's on record as left of the character you're on with what it really has, in bags and bank and on the auction house, and offers to write off the rest. Right-click an item to write off what's left of just that one, or to take its write-offs back. A write-off counts no profit or loss. The check only sees the character you're on, so run it on each crafter.
- **Not counted:** gold you get in a trade, and lost deposits on expired auctions. Something you crafted and equipped still counts as left.
- A craft made while the panel was hidden, or showed another recipe, has no forecast, and its materials cost isn't known. It shows **-** for profit and is left out of the totals' profit, but its sales still count.
- Time ranges go by calendar day: **Last 7 days** is today and the 6 days before.
- The window shows each craft for 90 days; after that only its month's totals stay.

## TSM prices for alts
Keep TSM turned off on your crafting alts and they still get TSM prices. Turn on **Save TSM prices for alts** in the options, and each time a character with TSM logs in, Craftonomics keeps its prices for your other characters on the same WoW account.

- **What's saved**, under **Save prices for**: **Your recipes** (the materials and crafts of every character's recipes, once you've opened their Best crafts list), **All crafting items**, or **Everything TSM has** (every item TSM has auction prices for on your realm, gear at each item level included). A save starts half a minute after you log in and waits while you're in combat. Chat says when it starts and ends, and the footers say **saving for alts...** while it runs.
- If TSM has far fewer prices than the last save, for example when its desktop app hasn't run, the last save stays and chat says so.
- **On an alt**, the panel, the Patron tab, Best crafts (Sells/day and Gold/day included) and the Ledger use those prices. The footer says whose they are and how old, like **Archarcher's TSM (dbmarket), saved today**. From a day old the age is in red, and the reminders tell you to log in on a character with TSM.
- **Item tooltips** show the saved price in one line, down to the copper: **TSM dbmarket (Archarcher, today)**. Turn it off with **Show saved TSM prices** on the Tooltips page.
- An item an alt has no price for gets one the next time a character with TSM logs in.
- Gear prices only count on the realm they were saved on and its connected realms; everything else counts on every realm. Prices over 2 weeks old aren't used.
- Turning the option off deletes the saved prices, for all your characters.

## Options
Click the gear on the panel (or Craftonomics options in the gear menu under the Patron tab's list), type `/crafto` (or `/craftonomics` / `/cn`), or go to **Esc → Options → AddOns → Craftonomics**. The main page has what to craft and where prices come from; click the **+** next to Craftonomics for the other pages.

**Craftonomics**

| Option | What it does |
|---|---|
| Crafting strategy | What the crafting page crafts: Highest rank, cheapest materials (default), Use what I own, or Cheapest materials. On WoW Forever: Buy missing (default), Craft myself or Cheapest way. Also at the bottom of the Best crafts list. |
| Use cooldown crafts for materials | WoW Forever only. Off by default: cooldown-locked recipes (like Alchemy transmutes and Mooncloth) are skipped when **Craft myself** or **Cheapest way** crafts or prices materials, so they don't skew profits. Turn on to include them. Also a checkbox on the panel under **Buy vendor items** when **Craft myself** or **Cheapest way** is active. |
| Count procs in profits | On by default. The Best crafts list ranks by what crafts make on average with procs. Also in the Best crafts list's Filter menu. Not on WoW Forever. |
| Show profit/cost on the recipe list | On by default. Every recipe you know shows its profit or crafting/skill-up cost on its row of the profession window's recipe list, with your crafting strategy. |
| Recipe list shows | Profit (default), Crafting cost, or (on WoW Forever) Net skill-up cost / Raw skill-up cost. Also toggled or picked from the top-left **List: ...** button in the profession window. |
| Show minimap button | On by default. Also `/crafto minimap`. |
| Price addon | Automatic (TSM first, then Auctionator for anything TSM has no price for, then Craftonomics' own scan), TSM only, Auctionator only, Craftonomics' scan only, or **Freshest prices**: whichever is newest of TSM (its desktop app's last download), Auctionator's last scan and Craftonomics' last full scan. An item the newest one didn't see takes the next newest's price. Picking **Freshest prices** automatically sets both TSM price types below to **Lowest auction right now** so scans and TSM can stand in for each other (you can still change either one afterwards; with any other TSM price type it prices as Automatic does). The footers say which one is in use and how old it is. Craftonomics' scan starts by itself at the auction house, at most once an hour, unless Auctionator does the pricing there. A scan made with TSM in the game doesn't count as a newer TSM price. |
| Market metrics | **TradeSkillMaster** (default) or **Craftonomics**: controls where Market Value, Historical Price, Trend, Lowest vs Market, Sale Rate, Sold per Day, and the Heatmap come from, independently of **Price addon**. With **TradeSkillMaster**, TSM metrics are used even when prices come from Auctionator or Craftonomics' scan (and fall back to Craftonomics when TSM isn't loaded, unless Price addon is TSM only). With **Craftonomics**, local scan history and your personal mailbox sale rate are used even when TSM is loaded. |
| Scan when I open the auction house | On by default. Craftonomics' own price scan starts by itself at the auction house, at most once an hour, and only while your prices come from that scan. Also on the Prices tab. |
| TSM price for materials / crafted items | Market value (default), lowest auction right now, the lower of those two, the higher of those two, historical price or region market average. The lower of the two is the careful choice for crafted items: you'd have to match a cheaper auction to sell now. For materials, the higher of the two is the careful choice so costs aren't underestimated, while the lower of the two can show them cheaper than you can buy them right now. |
| Remind me of old prices | On by default. With prices from Auctionator or Craftonomics' own scan: a chat reminder at the auction house after a day, and a notice over the Best crafts list after 3 days. With TSM prices saved for alts: the same, to log in on a character with TSM. |
| Buy vendor items | **Buy from Vendor** (default): materials a vendor sells (thread, flux, vials...) are priced at the vendor, and the shopping list says in chat to buy them there. **Buy from AH**: priced at their auction house price and added to the shopping list; when the auction house asks more than a vendor, tooltips of what's missing and chat say so. **Cheapest**: uses whichever is cheaper for each vendor material. Also on the panel under the crafting strategy. |
| Subtract auction house cut (5%) | On by default. |
| Use vendor price as minimum sale price | On by default. When an item's auction house proceeds after fees are less than what a vendor pays for it, uses the vendor sell price instead with no auction house fees. Items with no auction house price still show as unpriced. |
| Subtract expected AH deposit | Off by default. Subtracts expected lost auction house deposits across relistings from sale proceeds and profits, based on TSM's sale rate or your own personal sale rate (once you have at least 3 finished auctions). Skipped when no sale rate is available or when vendoring pays more. |
| Expected deposit duration | Which auction duration estimates expected deposits for fees and Market details: Sell tab's duration (default) or a fixed duration (12h / 24h / 48h on Retail, 2h / 8h / 24h on WoW Forever). |
| Save TSM prices for alts | Off by default. Characters with TSM keep its prices for your characters that don't load it (see [TSM prices for alts](#tsm-prices-for-alts)). Turning it off deletes the saved prices. |
| Save prices for | Your recipes (default), All crafting items, or Everything TSM has. |

**Panel**

| Option | What it does |
|---|---|
| Show on the crafting page / on crafting orders | Turn the panel on or off for each page. WoW Forever has no crafting orders. |
| Panel size | Size of the whole panel, 60% to 150%. |
| Show amounts down to | Gold, silver (default) or copper. Not on WoW Forever, which always shows the two biggest coins. |
| Open with the profession window | The panel opens by itself when you pick a recipe. Off: it stays closed until you click the **Craftonomics** button at the top of the profession window, which opens and closes the panel either way. Also at the bottom of the panel. On by default. |
| Show disenchant value | On by default. For a recipe that makes a weapon or armor, the panel shows what disenchanting it gives on average, what that leaves after the materials, and a **Disenchant advantage** line when that's more than selling it makes. Needs TSM or Auctionator. |
| Show expected AH deposit | Off by default. Under Market details, estimates total deposits lost across relistings before the item sells based on its sale rate, using Expected deposit duration. |
| Lock panel position | Stops the panel from being dragged. |
| Panel position: Reset | Puts the panel back next to the profession window. |
| Best crafts text size | Text size inside the Best crafts window, 12pt to 20pt. Also adjustable inside the window. |
| Best crafts window: Reset | Puts the Best crafts window back to its default size and centered position. |
| Animate procs | On by default. Not on WoW Forever. |
| Coin sound on procs | On by default. Not on WoW Forever. |
| Show this session's total | On by default. |
| Session total: Reset | Starts the session total from zero. |

**Shopping list**

| Option | What it does |
|---|---|
| Show Shopping list button | The Shopping list button under your materials, and on the Patron tab Add profitable, Add all and the cart buttons. On by default. |
| One list per character / per profession | On by default. Either or both split the shopping list, e.g. Thrall - Blacksmithing. With both off, it's called Crafting. |
| Check off what you get | On by default. Materials come off the shopping list as you get them: bought, looted, from the mailbox or crafted. |
| Shopping list: Clear | Empties the shopping list. With one list per profession and no profession window open, it empties all this character's profession lists. |

**Auction house**

| Option | What it does |
|---|---|
| At the auction house, use | When Auctionator is installed: sets Shopping list, Sell tab, and Price scans to **Auctionator** or **Craftonomics** at once, or reads **Custom** while they differ. Craftonomics' logo side tab stays on the auction house window either way. |
| Shopping list | **Auctionator**, **Craftonomics**, or **TSM search to copy**: where missing materials and **Search AH** go. Also under **Shop with** at the bottom of the Shopping list menus. |
| Sell tab | Which sell tab opens when you right-click a bag item at the auction house: **Auctionator** / **Craftonomics** (or **Craftonomics** / **Blizzard** without Auctionator). |
| Price scans | When Auctionator is installed: whether Craftonomics runs automatic price scans when opening the auction house (**Auctionator** or **Craftonomics**). |
| Open auction house on | **Blizzard (default)**, **Craftonomics — Last used tab**, a specific Craftonomics mode (**Shopping**, **Sell**, **My auctions**, **Sniper**, **Prices**), or **Shopping (only when list has items)**. |
| Default posting time | How long an auction lasts when you pick an item on the Sell tab: the last one you used (default), or always the same one. |

**Patron orders** (not on WoW Forever)

| Option | What it does |
|---|---|
| Show on the Patron tab | Materials, Rewards, Profit and Actions columns, the shopping buttons and the footer on the Patron tab. On by default; off gives back Blizzard's own columns. |
| Order materials | Cheapest (default): the cheapest qualities that reach the minimum. Use what I own: the qualities you own first, buying only what you're short of. Also the Materials dropdown under the Patron tab's list. |
| Reach the minimum with | Better materials (default): higher-rank materials first, concentration only when no materials get there. Concentration: concentration with lower-rank materials first, better materials when you're out of concentration. Also the Reach dropdown under the Patron tab's list. |
| Spend concentration on | Most profit (default): the most gold per concentration point first. Knowledge first: orders that reward profession knowledge first, then by profit. Don't use concentration: patron orders never spend it, and the ones that need it get no buttons. Also in the gear menu under the Patron tab's list. |
| Concentration strategy | Which material qualities are picked within your crafting strategy where concentration is spent (ignored with Cheapest materials). Lowest material cost (default): the cheapest for that rank, whatever concentration they take. Least concentration: the qualities that need the least of it, the cheapest of those. Most gold per point: the qualities that earn the most gold for each concentration point. Also on the panel and in the gear menu under the Patron tab's list. |
| Next order: include orders that lose gold | On by default: once the profitable orders are done, the Next order button goes on to the ones that lose gold, smallest loss first. Off: it stops after the profitable ones. Also in the gear menu under the Patron tab's list. |
| Count estimated value of patron bags and Moxie | Off by default. Includes the learned live auction house value of Artisan's Consortium Payout bags and Artisan's Moxie (your opened 600-Moxie Surplus Reagents bag divided by 600) in patron order profits, sorting, and shopping buttons. Hovering a bag or Moxie reward still shows its learned drops when off. Also in the Patron tab's gear menu. |
| Learned bag drops: View... | Opens the Learned bag drops window listing every patron and 600-Moxie bag Craftonomics has learned from your opens, with each item's drop rate, average quantity, and live auction house value, plus buttons to reset one bag or all of them. Also in the Patron tab's gear menu, by right-clicking a bag or Moxie icon there, or with `/crafto bags`. |

**Tooltips**

| Option | What it does |
|---|---|
| Show your best rank | The **Craft Rank** line on item tooltips. On by default. This and the next two aren't on WoW Forever, which has no ranks. |
| Show it for | All your characters (default) or this character only. |
| Show its concentration | Adds the concentration when the best rank needs it. On by default. |
| Saved characters: Forget... | Pick a character you deleted, renamed or moved to take it off Craft Rank tooltips and the Best crafts list. |
| Show vendor buy price / vendor sell price / auction price / market value / craft cost / craft vs AH / AH deposit / expected AH deposit / lowest vs market / sale rate / trend | Each turns one line on item tooltips on or off: Vendor Buy, Vendor Sell, the auction price (with the stack's), Market Value (14-day average with the stack's, when not already pricing from TSM), Craft Cost (with the stack's), Craft vs AH (Craft/Buy profit percentage over craft cost), the AH deposit, Expected Deposit (relisting deposits lost based on sale rate, off by default), Lowest vs Market, Sale Rate (TSM or your own 60-day auction mail), and Trend (see [Prices on item tooltips](#prices-on-item-tooltips)). All except Expected AH deposit are on by default. |
| Show best craft | The **Best Craft** line on a material's tooltip: your most profitable recipe that takes it, and what one craft makes. On by default. |
| Weigh best craft by sale rate | Off by default. When the best craft is picked, a recipe's profit counts in full at a sale rate of 70% or more and for less below that, in proportion (half at 35%), using TSM or your own sale rate once you have at least 3 finished auctions. The line still shows the real profit. |
| Weigh best craft by return | Off by default. When the best craft is picked, a recipe's profit counts for more the higher its return on what its materials cost and for less the lower: as it is at 25%, double at 50%, half at 12.5%, four times at most. The line still shows the real profit. |
| Best craft's return | The best craft's return (its profit as a share of what its materials cost), under the Best Craft lines: while holding Shift (default), always, or never. |
| Best craft's sale rate | The sale rate of what the best craft makes (from TSM or your own auction mail), under the Best Craft lines: while holding Shift (default), always, or never. |
| Show recipe profit | The **Recipe Profit** line on the tooltip of a recipe you can learn: what one craft of the recipe it teaches makes or loses, and what it makes. On by default. |
| Show saved TSM prices | On characters using TSM prices saved for alts: the saved price on item tooltips. On by default. |

## Notes
- With Auctionator, prices come from your own auction house scans. Once Auctionator's last scan is over a day old, the panel's and the Best crafts list's footers say so in red ("last scan 2 days ago"), and opening the auction house reminds you in chat to run a full scan. Over 3 days old, opening the Best crafts list shows a notice in the middle of the list, once a session. Turn the reminders off with **Remind me of old prices** in the options. With TSM, the TSM desktop app keeps them up to date for you. With Auctionator, the panel's notes say how old its oldest price is (**seen today**, or **oldest 4 days ago**, in red and in sight at the bottom of the panel once it's 3 days or more), and each material's tooltip says when Auctionator last saw it. Visit the auction house to refresh them.
- With Craftonomics' own price scan, the footers show the scan's age the same way. The chat reminder only comes when you've turned off **Scan when I open the auction house**, since otherwise a new scan is about to start.
- A big Blizzard update to the profession window or the auction house may need a Craftonomics update too.
- After an update, a What's New window shows what changed since the version you had. Tick **Don't show this after updates** to stop it opening, for all the addons that use it. Type `/whatsnew` to see the latest changes, or to turn it back on.

## Made with AI
This addon was made with AI.
