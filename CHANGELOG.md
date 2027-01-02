# Changelog

## v0.3.1-alpha

The colors of the bar in the tracker no longer get darker toward the left, where gold looked olive and gray almost black.

- The list that opens when you point at a color has a solid background now. Before, the tracker behind it showed through, even its text.
- With five sessions or fewer, the history showed them left of the middle. They're centered now.

Coming from v0.3.0-alpha, `/reload` is enough. From anything older, restart the game. If your version is older than v0.2.0-alpha, do the steps under v0.2.0-alpha first, or you start without your sessions and settings.

[How to install](https://github.com/chesterkmr/goldstacks#install), and where to [report a problem](https://github.com/chesterkmr/goldstacks#report-a-problem).

## v0.3.0-alpha

The bar in the gold tracker now shows each rarity in its own color. Until now everything but your coins was one gray piece, so it looked as if only gray items counted. Your amounts were right all along.

- Point at a color for a list of its items, the most valuable first, with how many you got and what they're worth at a vendor. The mouse wheel scrolls it.
- The bar goes by vendor price, even while auction prices are on, so an item without a vendor price adds nothing to it.
- Click a session in the history to see it in the tracker again, with its amounts and its bar. You can only look at it, and your current session goes on meanwhile. "Back" or a second click on the saved session takes you back.
- A click in the history no longer opens the loot list. Click the session first, then the small button in front of "Total".
- Only your last 100 sessions keep the items behind their colors, all characters together. Older ones keep the colors. Loot lists are still kept for the last 20.
- Sessions from before this version have a bar only as long as they keep their complete loot list, which they lose one by one as you save new ones. All others show only their total.
- A striped piece is loot from before the update whose rarity isn't known.

**Restart the game after the update, because `/reload` isn't enough.** Until you do, the tracker can be missing, and then nothing you loot is counted.

Your sessions and settings from v0.2.0-alpha are kept. If your version is older, do the steps under v0.2.0-alpha first, or you start without them.

Auction prices: Pricing data from TradeSkillMaster (https://tradeskillmaster.com). GoldStacks is neither from TradeSkillMaster nor endorsed by it.

## v0.2.0-alpha

**This version starts without your sessions, history and settings.** The folder of the addon was called `GoblinHubGold` and is now called `GoldStacks`, and the game saves by the name of the folder. Nothing you've saved is deleted, and you can copy it over by hand.

If you've never had an older version of this addon, none of this is for you. Just install GoldStacks.

- Delete the folder `GoblinHubGold` from `World of Warcraft/_forever_/Interface/AddOns`. Otherwise two gold trackers run and both count your loot. Your sessions are saved elsewhere, so this doesn't delete them.
- `/goblingold` is gone. Use `/goldstacks`, also in your macros.

To take your sessions along, do this before GoldStacks runs for the first time:

1. Close the game.
2. Make sure that your computer shows file endings such as `.lua`, or the new name in step 4 won't be right. In the Windows Explorer, tick "File name extensions" under View, in Windows 11 under View > Show.
3. Open `World of Warcraft/_forever_/WTF/Account`. The folder `WTF` is right beside `Interface`. Inside `Account` is a folder for each of your WoW accounts, and in that one a folder `SavedVariables`. The file you need there is `GoblinHubGold.lua`. If there's also one that ends in `.bak`, leave it alone.
4. Copy the file, paste it into the same folder and rename the copy to `GoldStacks.lua`. Don't rename the original, so that you can start over if something goes wrong.
5. Right-click the copy and open it with a text editor such as Notepad. At the very top it says `GoblinHubGoldDB = {`. Change `GoblinHubGoldDB` to `GoldStacksDB`, leave everything else as it is, and save.
6. Skip this step unless a character has a session that you haven't ended with Reset. Each character has a file of its own, which is also called `GoblinHubGold.lua`. In the folder of your account, look for the folder with the name of the character, which may be inside one with the name of the realm. Open `SavedVariables` in it and do steps 4 and 5 with the file there, but change `GoblinHubGoldCharacterDB` to `GoldStacksCharacterDB`.
7. Install GoldStacks, if you haven't yet, and start the game.

The first file has the history of all your characters with the loot lists, the text size and the settings of the button at the minimap. The file of a character has its unfinished session and whether "Auction prices" is on, so if you skip it, tick that box again, and if you come from v0.1.0-alpha, tick it in any case. The places of your windows don't come along, so you have to drag them there once more.

The old files stay as they are, so the steps also work later, or a second time if your history is still empty. Then delete the `GoldStacks.lua` that's already in the folder before you do step 4. What GoldStacks has counted until then is lost with it.

Restart the game after installing GoldStacks, even if you don't copy anything. `/reload` isn't enough.

If something goes wrong, report a problem.

Auction prices: Pricing data from TradeSkillMaster (https://tradeskillmaster.com). GoldStacks is neither from TradeSkillMaster nor endorsed by it.
