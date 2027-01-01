-- What the files that every addon of ours has want to know of this one: its name for the player, and its command.

local _, ns = ...

ns.addon = { title = "GoldStacks", command = "/goldstacks" }

-- The command until v0.1.2-alpha, when the addon was still called GoblinHub Gold, for everybody who is used to it. It
-- does the same as the one above, which Shared/Core.lua makes the first.
SLASH_GOBLINHUBGOLD2 = "/goblingold"
