# Changelog

## v0.2.0-alpha

**This version starts without your sessions, history and settings.** The folder of the addon was called `GoblinHubGold` and is now called `GoldStacks`, and the game saves by the name of the folder. Nothing you've saved is deleted, and you can copy it over by hand.

If you've never had an older version of this addon, none of this is for you. Just [install GoldStacks](https://github.com/chesterkmr/goldstacks#install).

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

If something goes wrong, [report a problem](https://github.com/chesterkmr/goldstacks#report-a-problem).

Auction prices: Pricing data from TradeSkillMaster (https://tradeskillmaster.com). GoldStacks is neither from TradeSkillMaster nor endorsed by it.
