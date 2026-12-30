-- This file is the same in all GoblinHub addons that have it.
--
-- What all prices from the addon TradeSkillMaster, TSM for short, have alike on the screen: the word "Auction" in front
-- of them, what pointing at it says, the credit, and the notes beside the switch "Auction prices" in the options.
-- TSM.lua asks for the prices. No text of ours says "TSM".

local _, ns = ...

ns.AUCTION = "Auction" -- the counterpart of "Vendor", in front of all that comes from the addon TradeSkillMaster
ns.NO_PRICE = "No price" -- ours, because ITEM_UNSELLABLE means "not for sale" in some languages
ns.SECOND_MISSED = "Auction prices were off for some loot."
-- Letter for letter as the terms of TradeSkillMaster ask for it. Every place that shows one of its prices has it.
ns.CREDIT = { "Pricing data from TradeSkillMaster", "tradeskillmaster.com" }
ns.AUCTION_OF_LOOT = { -- for ns.explainAuction
  "The market value of your loot, before the auction house takes its cut.",
  "Soulbound and gray items, and items without an auction price, count at their vendor price.",
}

local AUCTION_IN_SHORT = "Auction is the market value before the auction house cut. Loot without an auction price "
  .. "counts at its vendor price."

-- Without a line break, so that the player reads each of the two as it is.
local function addCredit()
  for _, text in ipairs(ns.CREDIT) do
    GameTooltip_AddHighlightLine(GameTooltip, text, false)
  end
end

-- Writes what a price from TradeSkillMaster is and where it comes from.
-- sentences: what holds in this place, such as ns.AUCTION_OF_LOOT. isBelow: whether the tooltip has other lines above
-- it, which the title would take away
function ns.addAuctionLines(sentences, isBelow)
  if isBelow then
    GameTooltip_AddBlankLineToTooltip(GameTooltip)
    GameTooltip_AddHighlightLine(GameTooltip, ns.AUCTION)
  else
    GameTooltip_SetTitle(GameTooltip, ns.AUCTION)
  end
  for _, text in ipairs(sentences) do
    GameTooltip_AddNormalLine(GameTooltip, text)
  end
  GameTooltip_AddBlankLineToTooltip(GameTooltip)
  addCredit()
end

-- The same in short, for a tooltip that shows such a value itself. The gap in front belongs to who calls it.
function ns.addAuctionNote()
  GameTooltip_AddNormalLine(GameTooltip, AUCTION_IN_SHORT)
  addCredit()
end

-- Lets a frame of ours answer to pointing at such a price: with a light strip behind it at once, and with a tooltip.
-- area: takes no clicks, so that a drag that begins on it still moves its window. The strip lies one level below it, so
-- the letters that belong to it need at least the level of the area.
-- hang: the anchor for ns.addTooltip, which also says what delay is. sentences: as for ns.addAuctionLines
-- Returns the strip, which is as large as the area, for whoever needs it smaller.
function ns.explainAuction(area, hang, sentences, delay)
  area:EnableMouseMotion(true)
  local strip = ns.createStripFrame(area)
  strip:SetAlpha(ns.sizes.STRIP_ALPHA)
  strip:Hide()
  local function hideStrip()
    strip:Hide()
  end
  area:SetScript("OnEnter", function() strip:Show() end)
  area:SetScript("OnLeave", hideStrip)
  area:SetScript("OnHide", hideStrip)
  ns.addTooltip(area, hang, function() ns.addAuctionLines(sentences) end, nil, delay)
  return strip
end

-- What every switch for these prices in the options has alike. Each has a choice of its own.

ns.TSM_SWITCH = "Auction prices"

-- Why there are no prices from it now, by what ns.getTSMState returns
local TSM_NOTES = {
  notInstalled = "Needs the addon TradeSkillMaster, which is not installed.",
  switchedOff = "TradeSkillMaster is turned off in the game's addon list.",
  notLoaded = "TradeSkillMaster didn't load. The game's addon list says why.",
  noPrices = "TradeSkillMaster has no prices. They come from its desktop app.",
  failed = "TradeSkillMaster keeps failing. Type /reload to try again.",
}
-- Where the prices come from: beside the switch while it can be used, and always at the end of its explanation
local CREDIT_NOTE = ("%s (%s)"):format(ns.CREDIT[1], ns.CREDIT[2])
ns.CREDIT_BELOW = "\n\n" .. table.concat(ns.CREDIT, "\n")

-- isOn: what the player has chosen. Returns all that ns.addSwitch wants from its read.
function ns.readTSMSwitch(isOn)
  local reason = TSM_NOTES[ns.getTSMState()] -- nil while it has prices
  return isOn, reason or CREDIT_NOTE, reason ~= nil
end
