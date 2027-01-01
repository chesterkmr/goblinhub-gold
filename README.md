# GoldStacks

GoldStacks is a gold tracker for WoW Forever. It shows your gold per hour, from the coins you loot and the vendor price of the items.

- A loot list has every coin and item you got, with the time and what it's worth.
- A bar splits your gold by rarity. Point at a color to see its items.
- Finished sessions go into a history for all your characters, so you can see where you make the most gold.
- A button at the minimap opens the tracker and shows when your session is paused.
- If you have the addon TradeSkillMaster, you can turn on auction prices, which show what your loot is worth at the auction house.

Everything but the auction prices works without any other addon. GoldStacks is still in development, and its own texts are in English, whatever language your game is in. If you want to see your XP per hour too, there's [GoblinHub XP](https://github.com/chesterkmr/goblinhub-xp).

[Install](#install) · [Commands](#commands) · [Report a problem](#report-a-problem)

## The tracker

Click the round button with the gold coins, at the upper left of your minimap, and press Start. After one minute you see your gold per hour. Below it are the coins you looted, the items at their vendor price, and the total.

- Only what you loot while a session is running counts. If you close the window, the session keeps running.
- When you log out, the session is paused, and nothing counts until you press Resume after your next login. Until then the button at the minimap has a small pause sign.
- Reset ends the session and saves it to the history. It doesn't ask first, and a session under one minute or with nothing counted isn't saved.
- After Reset, the tracker shows the gold per hour of the session you've just saved, with its amounts grayed out.
- When you enter a dungeon or raid, a running session of at least one minute is saved the same way, and a new one starts. If it's the same dungeon as before, the session goes on instead, so press Reset and Start between two runs if you want them apart.
- If the game crashes, everything since your last login or `/reload` is lost, including the sessions you saved in that time.

The bar shows what your gold is made of: the coins first, then each rarity in its color. Point at a piece to see its share and its items, the most valuable first, and turn the mouse wheel to scroll. It goes by vendor price, even while auction prices are on, so an item without a vendor price adds nothing to it. Stripes mark loot that an older version counted without its rarity.

If the window takes up too much room, click the arrow in its title bar. The small window has your gold per hour, how long the session has run, a button to start and pause, and a round arrow on the right for Reset. Reset doesn't ask first here either, and it's just below the X. Point at the window to see the amounts.

## What counts

Only loot counts, and that includes herbs, ore and fish. Quest rewards, purchases, sales, crafted items, mail, trades and auctions don't.

- In a group, your own items count and your share of the coins, whoever loots them.
- The vendor prices come from the game, which may list one for an item that no vendor buys. The item still counts at that price, so try selling a single piece before you farm more of it.
- An item whose price is still loading is added as soon as the price is there. If you press Reset before then, that price is missing from the saved session, and the history marks it as incomplete.
- In Korean only coins count, because the game uses the same message for looted and bought items.

## The loot list

The small button in front of "Total" in the large window opens the loot list of your session, with the newest loot at the top. After Reset it opens the list of the session you've just saved, as long as the tracker shows its amounts. For any other saved session, click it in the history first.

While your mouse is on the list or you've scrolled down, new loot waits so that nothing moves. Click "3 new" above the list to jump back to the top.

Only your last 20 sessions keep their loot list, all characters together, and a list holds 1,000 lines at most. Older lists and lines are deleted for good, but the totals still count everything.

## The history

The History button in the large window shows the saved sessions of all your characters, each named after the place where you spent the most time. The red X that appears when you point at one deletes it and its loot list, but asks you first.

Click a session to see it in the tracker again, with its amounts and its bar. You can only look at it, and your current session goes on meanwhile. To pause or reset it, go back first with "Back" or a second click on the saved session.

Only your last 100 sessions keep the items behind their bar. Older ones keep the colors, but those saved before v0.3.0-alpha may show only their total.

"Clear History" below the list deletes all saved sessions of all your characters, together with their loot lists. It asks you first and says how many, but there's no way back. Your current session, your settings and the history of GoblinHub XP are kept.

At the top is your best session. It's picked by vendor price, even while auction prices are on. Short sessions count too, so a single lucky drop can put one there. Delete it if you don't want it.

## Auction prices

Auction prices are off at first. If you have TradeSkillMaster and its desktop app, type `/goldstacks options` and tick "Auction prices", once for each character. If the box is gray, the note beside it says why.

The tracker and the loot list then show a second value called "Auction", and so does the history when you point at a session. It's the market value of your loot on your realm, or the average of your region if your realm has none.

- It's what sellers ask, which for some items is far more than buyers pay, and the auction house cut isn't taken off.
- "Auction" includes everything you loot, coins too, both in total and per hour. Soulbound and gray items, and items without an auction price, count at their vendor price.
- Each item keeps the price it had when you looted it. New prices count after you log in or type `/reload`.
- What you loot while auction prices are off counts in "Auction" at its vendor price for good. A session in which they were never on doesn't get an auction value later either.

Auction prices: Pricing data from TradeSkillMaster (https://tradeskillmaster.com). GoldStacks is neither from TradeSkillMaster nor endorsed by it.

## The button at the minimap

Click it to show or hide the tracker, right-click it for the options, and drag it to move it along the edge of the minimap.

- At first it may lie on another addon's button. Drag it away once, and it stays where you put it.
- Addons that arrange or fade the buttons at the minimap, such as BasicMinimap and SexyMap, leave this one alone.
- To hide it, untick "Minimap button" in the options. You can still open the tracker with `/goldstacks` or from the game's addon list at the minimap.

The options also have the text size, the switch for auction prices, and Reset Position for windows you've moved.

## Install

1. Open the [Releases page](https://github.com/chesterkmr/goldstacks/releases). Under Assets of the newest version, download the zip whose name starts with `GoldStacks`, not "Source code".
2. Unzip it into `World of Warcraft/_forever_/Interface/AddOns`, so that `AddOns/GoldStacks/GoldStacks.toc` exists.
3. Start the game. If it's already running, restart it.

To update, replace the old `GoldStacks` folder with the new one and restart the game. Your settings, sessions, history and loot lists are kept. If your version is older than v0.2.0-alpha, you have to copy them by hand, and the [changelog](CHANGELOG.md) says how.

If the game lists GoldStacks as out of date, tick "Load out of date AddOns" in the AddOns list.

## Commands

| Command | What it does |
|---|---|
| `/goldstacks` | Shows or hides the tracker |
| `/goldstacks options` | Opens the options |

## Report a problem

Open an issue on the [Issues page](https://github.com/chesterkmr/goldstacks/issues). Say which version of GoldStacks you have, which language your game is in and what you did, and add a screenshot or the text of the Lua error.

If loot was counted wrongly, name the item and add a screenshot of its line in the chat. If it's about the button, say which other addons change your minimap.

## Development

There's no build step. `sh tools/check.sh` runs all checks and needs `luacheck` and `luajit`. On Windows, run it in Git Bash.

## License

MIT, see [LICENSE](LICENSE).
