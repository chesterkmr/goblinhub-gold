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
-- [owner] = who waits for items: { callback, answers }. answers: [number of an item] = whether the game has it now, all
-- of this frame. Each owner has its own, so that none hears of an answer from before it began to wait.
local waiting = {}
local isQueued = false

local function tell()
  isQueued = false
  for _, one in pairs(waiting) do -- one that ends itself meanwhile does no harm
    local answers = one.answers
    one.answers = {}
    if next(answers) then
      one.callback(answers)
    end
  end
end

-- From now on calls back in the frame after items have come or were refused, once for all of them, with
-- [number of an item] = true or false. Call it before you ask, because an item may arrive inside the question.
-- owner: has one callback at a time. callback: nil ends it. Without any the addon does not hear of items here.
function ns.awaitItems(owner, callback)
  waiting[owner] = callback and { callback = callback, answers = {} }
  ns.listen(eventFrame, { GET_ITEM_INFO_RECEIVED = next(waiting) ~= nil })
end

eventFrame:SetScript("OnEvent", function(_, _, itemID, success)
  for _, one in pairs(waiting) do
    one.answers[itemID] = success
  end
  if not isQueued then
    isQueued = true
    C_Timer.After(0, tell)
  end
end)

-- Asks the game for the rarity of each item in these sums that has none, and notes it there, at once or when it comes.
-- Each is asked for once. One that the game refuses stays without, and so does one without a number, because no answer
-- could be told from others.
-- owner: as for ns.awaitItems, which also ends this
-- sums: a session, or what ns.readLoot has returned
-- onAnswer(hasNew, isDone): runs after each answer that comes later. hasNew: whether it has brought a rarity. isDone:
-- whether none is left to wait for
-- Returns the same two for what the game tells at once.
function ns.askRarities(owner, sums, onAnswer)
  local missing = {} -- [item] = its number
  for _, item in ipairs(ns.getUnknownItems(sums)) do
    missing[item] = tonumber(item:match("^item:(%d+)"))
  end
  if not next(missing) then return false, true end

  -- answers: left out for the first time, when all of them are asked for
  local function ask(answers)
    local hasNew = false
    for item, itemID in pairs(missing) do
      local isOver = answers and answers[itemID] ~= nil -- also one that the game refuses
      if not answers or answers[itemID] then
        local _, quality = ns.askItem(item)
        if quality then
          ns.setRarity(sums, item, quality)
          hasNew, isOver = true, true
        end
      end
      if isOver then
        missing[item] = nil
      end
    end
    local isDone = not next(missing)
    if isDone then
      ns.awaitItems(owner)
    end
    return hasNew, isDone
  end
  ns.awaitItems(owner, function(answers) onAnswer(ask(answers)) end)
  return ask()
end
