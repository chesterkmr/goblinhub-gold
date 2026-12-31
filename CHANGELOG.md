# Changelog

## v0.1.1-alpha

Auction prices are off now until you turn them on. If you have TradeSkillMaster and want to keep seeing "Auction", type `/goblingold options` and tick "Auction prices", once for each character.

- Tick it before you farm on. What you loot while auction prices are off counts in "Auction" at its vendor price for good.
- Sessions you saved with auction prices still have them. The history shows them again once the box is ticked.
- Defaults in the options now turns auction prices off instead of on, for the character you're playing.

Coming from v0.1.0-alpha, `/reload` is enough.

[How to install](https://github.com/chesterkmr/goblinhub-gold#install), and where to [report a problem](https://github.com/chesterkmr/goblinhub-gold#report-a-problem).

Auction prices: Pricing data from TradeSkillMaster (https://tradeskillmaster.com). GoblinHub Gold is neither from TradeSkillMaster nor endorsed by it.

## v0.1.0-alpha

The first version of GoblinHub Gold. It shows your gold per hour, from the coins you loot and the vendor price of the items, and lists each of them.

- To open the tracker, click the button with the gold coins at the upper left of your minimap, or type `/goblingold`. Then press Start.
- Right-click the button for the options. If it lies on another addon's button, drag it along the edge of the minimap.
- When you log out, your session is paused, and nothing counts until you press Resume after your next login. The button has a small pause sign until then.
- Reset ends a session and saves it to a history with the sessions of all your characters. If it's under one minute or nothing was counted, it isn't saved.
- When you enter a dungeon or raid, a running session of at least one minute is saved too, and a new one starts. If it's the dungeon you were in last, the session goes on.
- For the loot list, click the small button in front of "Total", or a session in the history. Only your last 20 sessions keep theirs, all characters together, and a list holds 1,000 lines at most. Older lists and lines are deleted for good, but the totals still count everything.
- If you have the addon TradeSkillMaster and its desktop app, "Auction" shows what your loot is worth at the auction house. Everything else works without it.
- If the game crashes, everything since your last login or `/reload` is lost, including the sessions you saved in that time.

If the game is running while you install the addon, restart it, because `/reload` isn't enough.

Auction prices: Pricing data from TradeSkillMaster (https://tradeskillmaster.com). GoblinHub Gold is neither from TradeSkillMaster nor endorsed by it.
