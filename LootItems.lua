-- Asks the game for name, rarity and picture of a looted item. It may know them at once or only some moments later, and
-- of some items it never tells anything. New loot needs none of this: its rarity comes together with its price.

local _, ns = ...

-- item: a link, or the part of one from which the game makes a tooltip
-- Returns name, quality and picture, nil for each that the game does not know yet. Asking makes the game load the item.
function ns.askItem(item)
  local _, _, _, _, icon = C_Item.GetItemInfoInstant(item)
  local name, _, quality = C_Item.GetItemInfo(item)
  if not name then
    name, _, quality = C_Item.GetItemInfo(item) -- once more, because it may have arrived inside the first call
  end
  return name, quality, icon
end

local eventFrame = CreateFrame("Frame")
local callbacks = {} -- [owner] = who waits for items
local answers -- [number of an item] = whether the game has it now, all of this frame, nil without any

local function tell()
  local told = answers
  answers = nil
  for _, callback in pairs(callbacks) do -- one that ends itself meanwhile does no harm
    callback(told)
  end
end

-- From now on calls back in the frame after items have come or were refused, once for all of them, with
-- [number of an item] = true or false. Call it before you ask, because an item may arrive inside the question.
-- owner: has one callback at a time. callback: nil ends it. Without any the addon does not hear of items here.
function ns.awaitItems(owner, callback)
  callbacks[owner] = callback
  ns.listen(eventFrame, { GET_ITEM_INFO_RECEIVED = next(callbacks) ~= nil })
end

eventFrame:SetScript("OnEvent", function(_, _, itemID, success)
  if not answers then
    answers = {}
    C_Timer.After(0, tell)
  end
  answers[itemID] = success
end)
