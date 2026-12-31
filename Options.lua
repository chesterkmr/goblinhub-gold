-- The page of the addon in the game's options: the Text Size with its preview, Window positions, the switch for the
-- button at the minimap, that for the auction prices with its notes, and what the questions of Reset Position and of
-- Defaults say. How a page is made, and what every row looks like, is in OptionsPage.lua. What the settings do is in
-- Core.lua, Windows.lua, MinimapButton.lua and Tracker.lua.

local _, ns = ...

local SAMPLE_PADDING = 14 -- in UI units
local SAMPLE_AMOUNT = 42000

-- The row "Items" of the tracker, made as in Tracker.lua. It has our fonts, so its letters follow the Text Size by
-- themselves.
local function addSample(page)
  local box = ns.addPreview(page)
  local row = ns.createRow({ content = box }, ITEMS, { "amount" })
  local inset = SAMPLE_PADDING - ns.sizes.ROW_OVERHANG
  row:SetPoint("TOPLEFT", box, "TOPLEFT", inset, 0)
  row:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -inset, 0)
  row.icon:SetTexture("Interface\\Icons\\Inv_misc_bag_08")
  row.border:SetVertexColor(ns.GRAY.r, ns.GRAY.g, ns.GRAY.b)
  table.insert(page.drawers, function()
    row.amount:SetText(GetMoneyString(SAMPLE_AMOUNT, true)) -- letters in colorblind mode
    ns.hangSum(row.amount, ns.scale(ns.sizes.ROW_TEXT), "RIGHT", row, "RIGHT", -ns.sizes.ROW_OVERHANG, 0)
  end)
end

local page = ns.createPage(ns.addon.title, "GOBLINHUBGOLD_DEFAULTS",
  "Auction prices are reset for this character only. Window positions, the place of the minimap button, sessions, the "
    .. "history and loot lists are kept.",
  function()
    GoblinHubGoldDB.textSize = nil
    ns.applyTextSize()
    ns.switchMinimapButton(true) -- its place stays
    ns.switchTrackerTSM(false)
  end)

ns.addTextSize(page, "the gold tracker, its history and the loot list", addSample)
ns.addPlaces(page, ns.hasMovedWindow, ns.resetPlaces,
  "Moves this character's windows back to their default positions.",
  "The gold tracker, its history and the loot list go back to their default positions.")
ns.addSwitch(page, "Minimap button",
  "Puts a button for the gold tracker on the edge of your minimap. You can drag it along the edge.\n\n"
    .. "If this is off, you still find the tracker in the game's addon list at the minimap.",
  ns.isMinimapButtonOn, ns.switchMinimapButton)
-- Only for this character
ns.addSwitch(page, ns.TSM_SWITCH,
  'Adds a second value, "Auction", to the gold tracker, its history and the loot list: the market value of your loot, '
    .. "before the auction house takes its cut.\n\n"
    .. "Soulbound and gray items, and items without an auction price, count at their vendor price. The best session in "
    .. "the history is still picked by vendor price."
    .. ns.CREDIT_BELOW,
  function() return ns.readTSMSwitch(ns.isTrackerTSMOn()) end,
  ns.switchTrackerTSM)

page:HookScript("OnShow", ns.drawOptions)

ns.registerPages()
