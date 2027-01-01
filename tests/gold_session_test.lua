-- Run from the repo root: luajit tests/gold_session_test.lua
-- Loads GoldSession.lua with Sessions.lua, the way the game does, and checks gold per hour, the waiting list, the lines
-- and the second value of a session, what the history keeps of it, the shares in the bar, and the reading of loot
-- messages. For the second value it also loads TSM.lua, with a stand-in for the addon TradeSkillMaster. Which looted
-- items get such a price is decided in Tracker.lua and checked in tests/tracker_test.lua. What each item and each
-- rarity has brought comes from GoldShares.lua and is checked in tests/gold_shares_test.lua, here only in the random
-- sessions.

local standIns = dofile("tests/own_frames.lua")
standIns.add("session_frames", "tsm_frames", "gold_frames")

local ns = {}
for _, file in ipairs({ "Shared/Sessions.lua", "GoldSession.lua", "GoldShares.lua" }) do
  assert(loadfile(file))("GoldStacks", ns)
end

local MINUTE, HOUR = 60, 3600
local SILVER, GOLD = 100, 10000
local START = 1000000 -- any time
local LOOTED_AT = 1700000300 -- the same, in seconds since 1970

local function expectEqual(name, actual, expected)
  assert(actual == expected, ("%s: expected %s, got %s"):format(name, tostring(expected), tostring(actual)))
end

-- A new session

do
  local session = ns.startSession(START)
  expectEqual("a new session, seconds", ns.getSeconds(session, START), 0)
  expectEqual("a new session, coins", session.coins, 0)
  expectEqual("a new session, items", session.items, 0)
  expectEqual("a new session, waiting list", next(session.waiting), nil)
  expectEqual("a new session, incomplete", session.isIncomplete, false)
  expectEqual("the clock runs", ns.getSeconds(session, START + 10), 10)
end

-- Gold per hour

local function expectPerHour(name, seconds, coins, items, expected)
  local session = ns.startSession(START)
  session.coins, session.items = coins, items
  expectEqual(name, ns.getPerHour(session, START + seconds), expected)
end

expectPerHour("half an hour with 1 gold 50 silver", 30 * MINUTE, 50 * SILVER, 1 * GOLD, 3 * GOLD)
expectPerHour("rounded down to silver", 42 * MINUTE + 17,
  1 * GOLD + 22 * SILVER + 35, 2 * GOLD + 17 * SILVER + 80, 4 * GOLD + 82 * SILVER)
expectPerHour("below 1 gold with copper", 30 * MINUTE, 40 * SILVER + 5, 0, 80 * SILVER + 10)
expectPerHour("below 1 gold, rounded down to copper", 70, 1 * SILVER, 0, 51 * SILVER + 42)
expectPerHour("nothing at 59 seconds", 59, 1 * SILVER, 0, nil)
expectPerHour("nothing at 59.9 seconds", 59.9, 1 * SILVER, 0, nil)
expectPerHour("a number at 60 seconds", 60, 1 * SILVER, 0, 60 * SILVER)

-- Waiting list

-- Stands in for the price lookup. prices: [link] = copper, nothing while it is still loading. calls: gets how often
-- each link was asked for, may be left out
local function lookup(prices, calls)
  return function(link)
    if calls then calls[link] = (calls[link] or 0) + 1 end
    return prices[link]
  end
end

local function expectPass(name, session, getPrice, hasGrown, items)
  expectEqual(name .. ", whether items grew", ns.countWaiting(session, getPrice), hasGrown)
  expectEqual(name .. ", items", session.items, items)
end

do
  local session = ns.startSession(START)
  local calls = {}
  local getPrice = lookup({ cloth = 13 }, calls)
  ns.addItem(session, "cloth", 2, LOOTED_AT)
  ns.addItem(session, "cloth", 3, LOOTED_AT)
  expectEqual("nothing is counted before the pass", session.items, 0)
  expectPass("several of one item, price there at once", session, getPrice, true, 65)
  expectEqual("several of one item, price calls", calls.cloth, 1)
  expectEqual("a counted item waits no longer", next(session.waiting), nil)
  expectPass("a second pass counts nothing twice", session, getPrice, false, 65)
  ns.addItem(session, "cloth", 1, LOOTED_AT)
  expectPass("the same item looted again", session, getPrice, true, 78)
end

do
  local session, prices = ns.startSession(START), {}
  local getPrice = lookup(prices)
  ns.addItem(session, "sword", 1, LOOTED_AT)
  expectPass("price still missing", session, getPrice, false, 0)
  expectEqual("an item without a known price keeps waiting", session.waiting.sword, 1)
  prices.sword = 4 * SILVER
  expectPass("price arrives later", session, getPrice, true, 4 * SILVER)
  expectPass("price arrived later, next pass", session, getPrice, false, 4 * SILVER)
end

do
  local session = ns.startSession(START)
  ns.addItem(session, "letter", 1, LOOTED_AT)
  expectPass("price 0", session, lookup({ letter = 0 }), false, 0)
  expectEqual("an item with price 0 waits no longer", next(session.waiting), nil)
end

do
  local session, prices = ns.startSession(START), { cloth = 13, herb = 25 }
  local getPrice = lookup(prices)
  ns.addItem(session, "sword", 1, LOOTED_AT)
  ns.addItem(session, "cloth", 2, LOOTED_AT)
  ns.addItem(session, "herb", 3, LOOTED_AT)
  expectPass("two items arrive while another keeps waiting", session, getPrice, true, 101)
  expectEqual("the other item still waits", session.waiting.sword, 1)
  expectEqual("only the other item still waits", next(session.waiting, next(session.waiting)), nil)
  prices.sword = 200
  expectPass("the other item arrives", session, getPrice, true, 301)
end

-- The price arrives inside the call that asks for it. The call itself may still return nothing.
do
  local session, prices = ns.startSession(START), {}
  local function getPrice(link)
    local price = prices[link]
    prices[link] = 13
    return price
  end
  ns.addItem(session, "cloth", 2, LOOTED_AT)
  ns.addItem(session, "wool", 1, LOOTED_AT)
  expectPass("prices arrive inside their calls", session, getPrice, false, 0)
  expectPass("prices arrived inside their calls, next pass", session, getPrice, true, 39)
end

-- Whatever listens to the item event inside a price call starts a pass of its own and adds loot.
do
  local session, hasLooted = ns.startSession(START), false
  local getPrice = lookup({ cloth = 13, wool = 20, herb = 25, ore = 30 })
  local function getPriceAndLoot(link)
    if not hasLooted then
      hasLooted = true
      ns.countWaiting(session, getPrice)
      ns.addItem(session, "herb", 1, LOOTED_AT)
      ns.addItem(session, "ore", 1, LOOTED_AT)
    end
    return getPrice(link)
  end
  ns.addItem(session, "cloth", 1, LOOTED_AT)
  ns.addItem(session, "wool", 1, LOOTED_AT)
  expectPass("a pass and new loot inside a price call", session, getPriceAndLoot, true, 33)
  expectPass("the new loot is counted by the next pass", session, getPrice, true, 88)
end

-- History

local STARTED_AT, FINISHED_AT = 1700000000, 1700090000 -- any two times, in seconds since 1970

local function startInWestfall(coins)
  local session = ns.startSession(START, STARTED_AT, "Westfall")
  session.coins = coins
  return session
end

-- Asks why the session cannot be saved. It has to give the same reason as Reset, and change nothing.
local function expectReason(session, seconds, reason)
  local before = standIns.describe(session)
  expectEqual("the reason without Reset", ns.whyNotSaved(session, START + seconds), reason)
  expectEqual("the session after the question", standIns.describe(session), before)
end

local function toEntry(session, seconds, onlyCoins)
  local reason = ns.whyNotSaved(session, START + seconds)
  expectReason(session, seconds, reason)
  local function check(...)
    expectEqual("the reason of Reset", select(2, ...), reason)
    expectEqual("whether there is an entry", ... ~= nil, reason == nil)
    return ...
  end
  return check(ns.toEntry(session, START + seconds, FINISHED_AT, "Anna", onlyCoins or false))
end

-- A login asks for the reason before reopenLines has seen to the lines, which a damaged file may have lost. What counts
-- without a line gives the same answer.
for _, lines in ipairs({ false, 5, "text", {} }) do -- false: none
  for _, case in ipairs({ -- { what else the session has, the reason, nil for none }
    { {}, "nothing" }, { { activeSeconds = 59 }, "tooShort" }, { { coins = 1 } },
    { { waiting = { ["|Hitem:1|h"] = 1 } } },
  }) do
    local session = { activeSeconds = 60, coins = 0, items = 0, waiting = {}, lines = lines or nil }
    for key, value in pairs(case[1]) do session[key] = value end
    expectReason(session, 0, case[2])
  end
end

do
  local session = startInWestfall(50 * SILVER)
  session.items = 1 * GOLD
  local entry = toEntry(session, 30 * MINUTE)
  expectEqual("saving a running session, start", entry.startedAt, STARTED_AT)
  expectEqual("saving a running session, zone", entry.zone, "Westfall")
  expectEqual("saving a running session, character", entry.character, "Anna")
  expectEqual("saving a running session, length", entry.seconds, 30 * MINUTE)
  expectEqual("saving a running session, amount", entry.copper, 1 * GOLD + 50 * SILVER)
  expectEqual("saving a running session, incomplete", entry.isIncomplete, false)
  expectEqual("saving a running session, gold per hour", ns.getRate(entry.copper, entry.seconds), 3 * GOLD)
end

do
  local session = startInWestfall(5 * SILVER)
  ns.pauseSession(session, START + 30 * MINUTE + 0.5)
  expectEqual("paused time is left out, fractions are kept",
    toEntry(session, 30 * MINUTE + 2 * HOUR).seconds, 30 * MINUTE + 0.5)
end

local function expectNoEntry(name, session, seconds, expectedReason)
  local entry, reason = toEntry(session, seconds)
  expectEqual(name, entry, nil)
  expectEqual(name .. ", reason", reason, expectedReason)
end

expectNoEntry("too short", startInWestfall(5 * SILVER), 59.9, "tooShort")
expectNoEntry("too short and nothing counted", startInWestfall(0), 10, "tooShort")
expectEqual("just long enough", toEntry(startInWestfall(5 * SILVER), 60).seconds, 60)
expectEqual("a saved session has no reason", select("#", toEntry(startInWestfall(5 * SILVER), 60)), 1)
expectNoEntry("no loot", startInWestfall(0), 20 * MINUTE, "nothing")

-- "Sessions that are not saved": whatever was looted saves a session, also if it makes 0 copper per hour.
local function expectEntry(name, session, seconds, copper, isIncomplete)
  local entry, reason = toEntry(session, seconds)
  expectEqual(name .. ", reason", reason, nil)
  expectEqual(name, ("%s copper, %s seconds, incomplete %s"):format(entry.copper, entry.seconds,
    tostring(entry.isIncomplete)), ("%s copper, %s seconds, incomplete %s"):format(copper, seconds,
    tostring(isIncomplete)))
  expectEqual(name .. ", gold per hour", ns.getRate(entry.copper, entry.seconds), 0)
  return entry
end

expectEntry("1 copper in two hours", startInWestfall(1), 2 * HOUR, 1, false)
expectEntry("less than 1 copper per hour", startInWestfall(4), 8 * HOUR, 4, false)
do
  local session = startInWestfall(0)
  session.items = 4
  expectEntry("less than 1 copper per hour, only items", session, 8 * HOUR, 4, false)
end

-- Three items that no vendor buys. price, isOff: what the second prices say, as countWaiting gets it
for name, case in pairs({
  ["with a second price"] = { 5 * GOLD, nil, 15 * GOLD }, ["with second prices, but none for it"] = { nil, nil, 0 },
  ["without second prices"] = { nil, true },
}) do
  local price, isOff, more = unpack(case, 1, 3)
  name = "only loot that no vendor buys, " .. name
  local session = startInWestfall(0)
  for index = 1, 3 do ns.addItem(session, "letter", 1, LOOTED_AT + index) end
  ns.countWaiting(session, lookup({ letter = 0 }), function() return price, isOff end)
  expectEqual(name .. ", what waits", next(session.waiting), nil)
  expectNoEntry(name .. ", too short", session, 59, "tooShort")
  local entry = expectEntry(name, session, 20 * MINUTE, 0, false)
  expectEqual(name .. ", more by the second price", entry.secondMore, more)
  ns.moveLines(entry, session)
  expectEqual(name .. ", its lines", #entry.lines, 3)
end

do -- an item that waits, and whose line a damaged file has lost
  local session = startInWestfall(0)
  session.waiting.sword = 1
  expectNoEntry("only an item that waits without a line, too short", session, 59, "tooShort")
  expectEntry("only an item that waits without a line", session, 5 * MINUTE, 0, true)
end
do
  local session = startInWestfall(0)
  session.isIncomplete = true
  expectNoEntry("only hidden loot", session, 5 * MINUTE, "nothing")
  expectNoEntry("only hidden loot, too short", session, 59, "tooShort")
end
expectNoEntry("1 copper, too short", startInWestfall(1), 59, "tooShort")

-- Until then only a session with at least 1 copper per hour was saved. That condition is written out here: whatever it
-- has let through still gets the same fields with the same values.
do
  local count = 0
  local function compare(coins, items, seconds, more, hasMissed)
    if seconds < 60 or math.floor((coins + items) * 3600 / seconds) == 0 then return end
    for number = 0, 15 do
      local isHidden, waits = number % 2 > 0, number % 4 > 1
      local onlyCoins, isOn = number % 8 > 3, number > 7
      local session = startInWestfall(coins)
      session.items, session.secondMore, session.secondMissed = items, more, hasMissed
      session.isIncomplete = isHidden
      if waits then session.waiting.sword = 2 end
      local expectedMore = more or isOn and 0 or nil
      local expected = {
        startedAt = STARTED_AT, zone = "Westfall", zones = "Westfall " .. seconds, character = "Anna",
        seconds = seconds, copper = coins + items, isIncomplete = isHidden or waits or onlyCoins,
        secondMore = expectedMore, secondMissed = expectedMore and hasMissed,
      }
      local name = ("as before, %s and %s in %s seconds, case %d"):format(coins, items, seconds, number)
      local entry, reason = ns.toEntry(session, START + seconds, FINISHED_AT, "Anna", onlyCoins, isOn)
      expectEqual(name .. ", reason", reason, nil)
      expectEqual(name .. ", coins", entry.coins, coins)
      expectEqual(name .. ", the sums of the rarities", entry.raritySums, session.raritySums)
      entry.coins, entry.raritySums = nil, nil -- new since then
      entry.zones = standIns.listZones(entry.zones)
      expectEqual(name, standIns.listFields(entry), standIns.listFields(expected))
      count = count + 1
    end
  end
  for _, coins in ipairs({ 0, 1, 2, 7, 59, 60, 99, 100, 3599, 9999, 10000, 10099, 1234567, 123456789012 }) do
    for _, items in ipairs({ 0, 1, 99, 10000, 88888888 }) do
      for _, seconds in ipairs({ 0, 59.9, 60, 60.5, 3599, 3600, 3601, 7200, 8 * HOUR, 100 * HOUR, 5000 * HOUR }) do
        compare(coins, items, seconds)
        compare(coins, items, seconds, nil, true)
        compare(coins, items, seconds, 500, true)
        compare(coins, items, seconds, -1)
      end
    end
  end
  assert(count > 20000, "too few were compared: " .. count)
end

do
  local session = startInWestfall(10 * SILVER)
  session.isIncomplete = true
  expectEqual("hidden loot", toEntry(session, 5 * MINUTE).isIncomplete, true)
end

do
  local session = startInWestfall(10 * SILVER)
  ns.addItem(session, "sword", 1, LOOTED_AT)
  local entry = toEntry(session, 5 * MINUTE)
  expectEqual("price still missing at the end, incomplete", entry.isIncomplete, true)
  expectEqual("price still missing at the end, amount", entry.copper, 10 * SILVER)
  session.coins = 0
  expectEntry("only loot without its price", session, 5 * MINUTE, 0, true)
end

expectEqual("only coins counted", toEntry(startInWestfall(10 * SILVER), 5 * MINUTE, true).isIncomplete, true)

do
  local session = ns.startSession(START) -- as if a damaged file had lost both
  session.coins = 10 * SILVER
  local entry = toEntry(session, 5 * MINUTE)
  expectEqual("a session without a start, start", entry.startedAt, FINISHED_AT)
  expectEqual("a session without a zone, zone", entry.zone, nil)
end

local function expectHistory(name, history, expected)
  expectEqual(name .. ", number of entries", #history, #expected)
  for place, entry in ipairs(expected) do
    expectEqual(name .. ", place " .. place, history[place], entry)
  end
end

local function expectBest(name, history, entry, perHour)
  local best, bestRate = ns.getBest(history)
  expectEqual(name .. ", entry", best, entry)
  expectEqual(name .. ", gold per hour", bestRate, perHour)
end

do
  local steady = { seconds = HOUR, copper = 10 * GOLD }
  local lucky = { seconds = 2 * MINUTE + 10, copper = 50 * SILVER }
  local slow = { seconds = HOUR, copper = 5 * GOLD }
  expectBest("short and lucky", { steady, lucky, slow }, lucky, 13 * GOLD + 84 * SILVER)
  expectBest("best of one entry", { slow }, slow, 5 * GOLD)
  expectBest("best of an empty list", {}, nil, nil)
  -- Equal as shown, although the second one earned a little more.
  local newer, older = { seconds = HOUR, copper = 5 * GOLD + 1 }, { seconds = HOUR, copper = 5 * GOLD + 2 }
  expectBest("a tie", { newer, older }, newer, 5 * GOLD)
end

do -- The zones of an entry, and its fields
  local session = ns.startSession(START, STARTED_AT, "The Barrens")
  session.coins = 50 * GOLD
  ns.enterZone(session, START + 8 * MINUTE, "Wailing Caverns", "party")
  local entry = toEntry(session, 30 * MINUTE)
  expectEqual("the zone of an entry", entry.zone, "Wailing Caverns")
  expectEqual("the zones of an entry", standIns.listZones(entry.zones), "Wailing Caverns party 1320, The Barrens 480")

  local FIELDS = "character Anna, coins 500000, copper 500000, isIncomplete false, raritySums {}, seconds 600, "
    .. "startedAt 1700000000"
  for zone, fields in pairs({ ["The Barrens"] = FIELDS .. ", zone The Barrens, zones {}", [false] = FIELDS }) do
    session = ns.startSession(START, STARTED_AT, zone or nil)
    session.coins = 50 * GOLD
    expectEqual("fields of an entry", (standIns.listFields(toEntry(session, 600)):gsub("table: [^,]+", "{}")), fields)
  end

  session = ns.startSession(START, STARTED_AT, "Stratholme", "party")
  session.coins = 50 * GOLD
  expectEqual("the last dungeon of a session", standIns.listFields(session.dungeon), "kind party, name Stratholme")
  expectEqual("the last dungeon in an entry", toEntry(session, 600).dungeon, nil)
end

-- The lines, one for each income

local CLOTH_PART, SWORD_PART = "item:4306::::::::14:1491:::::::::", "item:2488::::::::14:1491:::::::::"
local CLOTH = "|cnIQ1:|H" .. CLOTH_PART .. "|h[Silk Cloth]|h|r"
local SWORD = "|cnIQ2:|H" .. SWORD_PART .. "|h[Gladius]|h|r"

local function expectLines(name, session, ...)
  expectEqual(name .. ", lines", table.concat(session.lines, "\n"), table.concat({ ... }, "\n"))
end

do -- "One body"
  local session = ns.startSession(START, STARTED_AT)
  expectLines("a new session", session)
  expectEqual("a line of coins", ns.addCoins(session, 214, false, 1700000600), "1700000600 214")
  expectEqual("a line of an item", ns.addItem(session, CLOTH, 2, 1700000600), "1700000600 ? - 2 " .. CLOTH_PART)
  local hasGrown, changed = ns.countWaiting(session, lookup({ [CLOTH] = 63 }))
  expectEqual("one body, whether items grew", hasGrown, true)
  expectEqual("one body, the line with its value", standIns.listFields(changed),
    ("1700000600 ? - 2 %s 1700000600 126 - 2 %s"):format(CLOTH_PART, CLOTH_PART))
  ns.addItem(session, SWORD, 1, 1700000600)
  hasGrown, changed = ns.countWaiting(session, lookup({}))
  expectEqual("one body, without the price of the sword", hasGrown, false)
  expectEqual("one body, no line has changed", changed, nil)
  expectLines("one body", session,
    "1700000600 214", "1700000600 126 - 2 " .. CLOTH_PART, "1700000600 ? - 1 " .. SWORD_PART)
  expectEqual("one body, coins", session.coins, 214)
  expectEqual("one body, items", session.items, 126)
  expectEqual("one body, a share", session.hasShare, nil)
end

do -- "The same item twice", and the clock of the game goes back in between
  local session, getPrice = ns.startSession(START, STARTED_AT), lookup({ [CLOTH] = 63 })
  ns.addItem(session, CLOTH, 2, 1700000601)
  ns.countWaiting(session, getPrice)
  ns.addCoins(session, 200, true, 1700000599)
  ns.addItem(session, CLOTH, 3, 1700000600)
  ns.countWaiting(session, getPrice)
  expectLines("the same item twice", session,
    "1700000601 126 - 2 " .. CLOTH_PART, "1700000599 200 s", "1700000600 189 - 3 " .. CLOTH_PART)
  expectEqual("the same item twice, items", session.items, 315)
  expectEqual("the same item twice, a share", session.hasShare, true)
end

do -- "Three lines wait for one item"
  local session = ns.startSession(START, STARTED_AT)
  ns.addItem(session, SWORD, 1, 1700000600)
  ns.addItem(session, CLOTH, 5, 1700000601)
  ns.addItem(session, SWORD, 2, 1700000602)
  ns.addItem(session, SWORD, 1, 1700000603)
  local hasGrown, changed = ns.countWaiting(session, lookup({ [SWORD] = 4 * SILVER }))
  expectEqual("three lines wait, whether items grew", hasGrown, true)
  expectEqual("three lines wait, items", session.items, 16 * SILVER)
  expectLines("three lines wait", session, "1700000600 400 - 1 " .. SWORD_PART, "1700000601 ? - 5 " .. CLOTH_PART,
    "1700000602 800 - 2 " .. SWORD_PART, "1700000603 400 - 1 " .. SWORD_PART)
  local count = 0
  for old, new in pairs(changed) do
    count = count + 1
    expectEqual("three lines wait, old and new", new, (old:gsub("%?", old:find("- 2", 1, true) and "800" or "400")))
  end
  expectEqual("three lines wait, how many have changed", count, 3)
end

do -- "A new level in between": the same item has another link then
  local session = ns.startSession(START, STARTED_AT)
  local later = SWORD:gsub(":14:", ":15:")
  ns.addItem(session, SWORD, 1, 1700000600)
  ns.addItem(session, later, 2, 1700000700)
  ns.countWaiting(session, lookup({ [later] = 400 }))
  expectLines("a new level, one price", session,
    "1700000600 ? - 1 " .. SWORD_PART, "1700000700 800 - 2 " .. SWORD_PART:gsub(":14:", ":15:"))
  ns.countWaiting(session, lookup({ [SWORD] = 400, [later] = 400 }))
  expectLines("a new level, both prices", session,
    "1700000600 400 - 1 " .. SWORD_PART, "1700000700 800 - 2 " .. SWORD_PART:gsub(":14:", ":15:"))
  expectEqual("a new level, items", session.items, 1200)
end

do -- a link without the part for the tooltip, no vendor price, and amounts above 2^31
  local session = ns.startSession(START, STARTED_AT)
  ns.addItem(session, "an old map", 1, 1700000600)
  ns.addItem(session, CLOTH, 3, 1700000601)
  ns.addItem(session, SWORD, 1, 1700000602)
  ns.countWaiting(session, lookup({ ["an old map"] = 25, [CLOTH] = 1500000000, [SWORD] = 0 }))
  ns.addCoins(session, 3000000000, false, 1700000603)
  expectLines("odd items and large amounts", session, "1700000600 25 - 1 an old map",
    "1700000601 4500000000 - 3 " .. CLOTH_PART, "1700000602 0 - 1 " .. SWORD_PART, "1700000603 3000000000")
  expectEqual("a link without that part is read whole", ns.readLine(session.lines[1]).item, "an old map")
  expectEqual("a large line of an item", ns.readLine(session.lines[2]).copper, 4500000000)
  expectEqual("a large line of coins", ns.readLine(session.lines[4]).copper, 3000000000)
  expectEqual("large amounts", session.coins + session.items, 7500000025)
end

do -- "Exactly 1,000", "One more", "A price that comes late"
  local session = ns.startSession(START, STARTED_AT)
  ns.addItem(session, SWORD, 2, 1700000001)
  for index = 2, 1000 do ns.addCoins(session, 1, false, 1700000000 + index) end
  expectEqual("exactly 1,000, lines", #session.lines, 1000)
  expectEqual("exactly 1,000, the oldest", session.lines[1], "1700000001 ? - 2 " .. SWORD_PART)
  expectEqual("exactly 1,000, cut", session.isCut, nil)
  ns.addCoins(session, 1, false, 1700001001)
  expectEqual("one more, lines", #session.lines, 1000)
  expectEqual("one more, the oldest", session.lines[1], "1700000002 1")
  expectEqual("one more, the newest", session.lines[1000], "1700001001 1")
  expectEqual("one more, cut", session.isCut, true)
  expectEqual("one more, coins", session.coins, 1000)

  local lines = table.concat(session.lines, "\n")
  local hasGrown, changed = ns.countWaiting(session, lookup({ [SWORD] = 400 }))
  expectEqual("a price that comes late, whether items grew", hasGrown, true)
  expectEqual("a price that comes late, no line has changed", changed, nil)
  expectLines("a price that comes late", session, lines)
  expectPass("a price that comes late, once", session, lookup({ [SWORD] = 400 }), false, 800)

  -- One of its two lines was cut. The other one gets its own count, and the amount is that of both.
  ns.addItem(session, SWORD, 2, 1700001002)
  for index = 1003, 2001 do ns.addCoins(session, 1, false, 1700000000 + index) end
  expectEqual("an item just before the end", session.lines[1], "1700001002 ? - 2 " .. SWORD_PART)
  ns.addItem(session, SWORD, 3, 1700002002)
  ns.countWaiting(session, lookup({ [SWORD] = 400 }))
  expectEqual("one of two lines was cut, the other one", session.lines[1000], "1700002002 1200 - 3 " .. SWORD_PART)
  expectEqual("one of two lines was cut, items", session.items, 2800)
end

-- What a line says

local function expectRead(line, expected)
  expectEqual("reading " .. line, standIns.listFields(ns.readLine(line)), expected)
end

expectRead("1700000600 214", "copper 214, isShare false, time 1700000600")
expectRead("1700000600 200 s", "copper 200, isShare true, time 1700000600")
expectRead("1700000600 126 - 2 item:4306::: of the Owl",
  "copper 126, count 2, isWaiting false, item item:4306::: of the Owl, time 1700000600")
expectRead("1700000600 126 480 2 item:4306",
  "copper 126, count 2, isWaiting false, item item:4306, second 480, time 1700000600")
expectRead("1700000600 ? - 2 item:4306", "count 2, isWaiting true, item item:4306, time 1700000600")

expectRead("9999999999 214", "copper 214, isShare false, time 9999999999") -- in the year 2286

expectEqual("reading nothing", ns.readLine(), nil)
for _, damaged in ipairs({
  5, true, {}, print, "", " ", "text", "a text of five words",
  "1700000600", "1700000600 ", " 214", "x 214", "1700000600 x", "1700000600 ?", "1700000600 -", -- coins
  "1700000600 214 ", " 1700000600 214", "1700000600  214", "1700000600 214 t", "1700000600 214 s s", "1700000600 s",
  "1700000600 -214", "1700000600 2.5", "1700000600 1e+15", "0x10 214", "1700000600 123456789012345",
  "1700000600 126 480 2", "1700000600 126 480 2 ", "1700000600 126 2 item:4306", "126 - 2 item:4306", -- items
  "x 126 480 2 item:4306", "1700000600 x - 2 item:4306", "1700000600 - 480 2 item:4306",
  "1700000600 126 x 2 item:4306", "1700000600 126 ? 2 item:4306", "1700000600 126 480 x item:4306",
  "1700000600 126 480 - item:4306", "1700000600 126  2 item:4306",
  "10000000000 214", "999999999999 214", "99999999999999 214 s", -- a time for which there may be no date
  "10000000000 126 480 2 item:4306", "99999999999999 ? - 2 item:4306",
}) do
  expectEqual("reading what is no line: " .. tostring(damaged), ns.readLine(damaged), nil)
end

-- The lines after a login

-- What the game writes to the disk and reads again: other tables with the same values.
local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, member in pairs(value) do result[key] = copy(member) end
  return result
end

local function listAmounts(session)
  return ("%s seconds, %s coins, %s items, waiting %s"):format(
    session.activeSeconds, session.coins, session.items, standIns.listFields(session.waiting))
end

-- change(saved): what a damaged file has made of the saved session. May be left out.
local function login(name, session, change)
  local saved = copy(session)
  if change then change(saved) end
  local amounts = listAmounts(saved)
  ns.reopenSession(saved, 5, false)
  ns.reopenLines(saved)
  expectEqual(name .. ", amounts", listAmounts(saved), amounts)
  return saved
end

local function expectMarks(name, session, isCut, secondMissed)
  expectEqual(name .. ", cut", session.isCut, isCut)
  expectEqual(name .. ", without a second price", session.secondMissed, secondMissed)
end

-- For countWaiting while the second prices are on: none for any item
local function getNoSecond() end

-- 2 silver, a counted cloth and a sword without its price, after half an hour
local LINES = { "1700000600 200", "1700000601 63 - 1 " .. CLOTH_PART, "1700000602 ? - 2 " .. SWORD_PART }
local function newListed()
  local session = ns.startSession(START, STARTED_AT, "Westfall")
  ns.addCoins(session, 200, false, 1700000600)
  ns.addItem(session, CLOTH, 1, 1700000601)
  ns.countWaiting(session, lookup({ [CLOTH] = 63 }), getNoSecond)
  ns.addItem(session, SWORD, 2, 1700000602)
  ns.closeSession(session, START + 1800)
  return session
end

do
  local session = login("a login", newListed())
  expectLines("a login", session, unpack(LINES))
  expectMarks("a login", session, nil, nil)
  ns.countWaiting(session, lookup({ [SWORD] = 400 }), getNoSecond)
  expectLines("a price after a login", session, LINES[1], LINES[2], "1700000602 800 - 2 " .. SWORD_PART)
  expectEqual("a price after a login, items", session.items, 863)
  expectMarks("the next login", login("the next login", session), nil, nil)
end

-- A damaged file has lost the sword that waits. Its line would never get a price, so it goes too. price: 0 for one that
-- no vendor buys
for _, price in ipairs({ 400, 0 }) do
  local name = "a line that waits for nothing, for " .. price
  local waiting = newListed()
  ns.addItem(waiting, "letter", 1, 1700000603)
  local session = login(name, waiting, function(saved) saved.waiting[SWORD] = nil end)
  expectLines(name, session, LINES[1], LINES[2], "1700000603 ? - 1 letter")
  expectMarks(name, session, nil, nil)
  ns.addItem(session, SWORD, 1, 1700000700)
  ns.countWaiting(session, lookup({ [SWORD] = price }))
  expectLines(name .. ", looted again", session, LINES[1], LINES[2], "1700000603 ? - 1 letter",
    ("1700000700 %d - 1 %s"):format(price, SWORD_PART))
end

-- How many of the 5 pieces that wait have a line after a damaged file has lost some
for _, pieces in ipairs({ 0, 2, 4, 5 }) do
  for _, isCut in ipairs({ false, true }) do
    local name = ("%d of 5 pieces have a line%s"):format(pieces, isCut and ", with a cut list" or "")
    local waiting, lines = ns.startSession(START, STARTED_AT), {}
    ns.addCoins(waiting, 200, false, 1700000600)
    lines[1] = "1700000600 200"
    for index = 1, pieces / 2 do -- in lines of two pieces each
      ns.addItem(waiting, SWORD, 2, 1700000600 + index)
      table.insert(lines, ("%d ? - 2 %s"):format(1700000600 + index, SWORD_PART))
    end
    if pieces % 2 > 0 then
      ns.addItem(waiting, SWORD, 1, 1700000610)
      table.insert(lines, "1700000610 ? - 1 " .. SWORD_PART)
    end
    waiting.isCut = isCut or nil
    local session = login(name, waiting, function(saved) saved.waiting[SWORD] = 5 end)
    expectLines(name, session, unpack(lines))
    expectMarks(name, session, isCut or nil, nil)

    -- All five are counted once, and with them the lines that are there.
    expectPass(name .. ", the price", session, lookup({ [SWORD] = 400 }), true, 2000)
    for index, line in ipairs(lines) do
      lines[index] = line:gsub("%? %- (%d)", function(count) return count * 400 .. " - " .. count end)
    end
    expectLines(name .. ", the price", session, unpack(lines))
  end
end

do -- Two links of one item with the same part for the tooltip, because the player has changed the language of the game
  local other = CLOTH:gsub("Silk Cloth", "Seidenstoff")
  local session = ns.startSession(START, STARTED_AT)
  ns.addItem(session, CLOTH, 2, 1700000600)
  ns.addItem(session, other, 1, 1700000601)
  ns.addItem(session, SWORD, 1, 1700000602)
  expectLines("two links with one part", login("two links with one part", session), "1700000600 ? - 2 " .. CLOTH_PART,
    "1700000601 ? - 1 " .. CLOTH_PART, "1700000602 ? - 1 " .. SWORD_PART)
end

-- Damaged fields. Each case: the field, its value, the lines that are left, and whether some were cut. Afterwards the
-- session goes on and is saved as if nothing had happened.
local manyLines, last1000 = {}, {}
for index = 1, 5000 do
  manyLines[index] = 1700000000 + index .. " 7"
  last1000[index - 4000] = manyLines[index]
end
for index, case in ipairs({
  { "lines", nil, {} }, { "lines", 5, {} }, { "lines", "1700000600 200", {} }, { "lines", true, {} },
  { "lines", {}, {} },
  { "lines", { [1] = LINES[1], [3] = LINES[2], [7] = LINES[3] }, LINES },
  { "lines", { [2] = LINES[1], [0.5] = "1 2", [-3] = "1 1" }, { "1 1", "1 2", LINES[1] } },
  { "lines", { 5, LINES[1], 1700000600, {}, "text", "", LINES[2], false, LINES[3] }, LINES },
  { "lines", { LINES[1], size = LINES[2] }, { LINES[1] } },
  { "lines", { "1700000600 ? - 2 item:1", "1700000600 200 x" }, {} },
  { "lines", manyLines, last1000, true },
  { "lines", { "999999999999 200", LINES[1], LINES[2], "99999999999999 63 - 1 " .. CLOTH_PART, LINES[3] }, LINES },
  { "isCut", 5, LINES }, { "isCut", "true", LINES }, { "isCut", {}, LINES }, { "isCut", false, LINES },
  { "isCut", true, LINES, true },
  { "secondMissed", 5, LINES }, { "secondMissed", "true", LINES }, { "secondMissed", {}, LINES },
  { "secondMissed", false, LINES }, { "secondMissed", true, LINES },
}) do
  local field, value, lines, isCut = unpack(case, 1, 4)
  local name = ("damaged %s, case %d"):format(field, index)
  local session = login(name, newListed(), function(saved) saved[field] = copy(value) end)
  expectLines(name, session, unpack(lines))
  expectEqual(name .. ", cut", session.isCut, isCut)
  expectEqual(name .. ", without a second price", session.secondMissed,
    field == "secondMissed" and value == true or nil)

  ns.resumeSession(session, 10)
  ns.addCoins(session, 100, false, 1700000700)
  ns.countWaiting(session, lookup({ [SWORD] = 400 }))
  local entry = ns.toEntry(session, 10 + 1800, FINISHED_AT, "Anna", false)
  expectEqual(name .. ", saved", ("%s %s %s"):format(entry.copper, entry.seconds, tostring(entry.isIncomplete)),
    "1163 3600 false")
  ns.moveLines(entry, session)
  expectEqual(name .. ", the last line", entry.lines[#entry.lines], "1700000700 100")
end

-- "Damaged list and only loot that no vendor buys": without a line nothing tells of it. One that can be read is enough.
for index, case in ipairs({
  { nil }, { 5 }, { "text" }, { {} }, { { 5, "text", {}, "1700000600 y - 1 letter" } },
  { { 5, "1700000600 0 - 1 letter", {} }, true },
}) do
  local name = "a damaged list and only loot that no vendor buys, case " .. index
  local session = startInWestfall(0)
  ns.addItem(session, "letter", 1, 1700000600)
  ns.countWaiting(session, lookup({ letter = 0 }), getNoSecond)
  ns.closeSession(session, START + 20 * MINUTE)
  session = login(name, session, function(saved) saved.lines = copy(case[1]) end)
  if case[2] then
    expectEntry(name, session, 20 * MINUTE, 0, false)
  else
    expectNoEntry(name, session, 0, "nothing")
  end
end

-- Nothing damaged makes loot out of nothing. Each case: the fields that differ
for index, fields in ipairs({
  {}, { lines = {} }, { lines = 5 }, { lines = { 5, "text" } }, { isCut = {} }, { secondMore = "text" },
  { secondMore = -5 }, { secondMissed = true }, { isIncomplete = true },
}) do
  local name = "no loot and a damaged file, case " .. index
  local session = { activeSeconds = 1800, coins = 0, items = 0, waiting = {}, isIncomplete = false }
  for field, value in pairs(fields) do session[field] = value end
  for _ = 1, 2 do
    session = login(name, session)
    ns.countWaiting(session, lookup({}), getNoSecond)
    expectNoEntry(name, session, 0, "nothing")
  end
end

-- Should reading the saved lines raise an error, a session with a damaged list goes on with an empty one.
do
  local readLine, saved = ns.readLine, newListed()
  saved.lines = { 5, LINES[3], {} }
  ns.readLine = function() error("broken by the test") end
  expectEqual("an error while reading the lines", pcall(ns.reopenLines, saved), false)
  ns.addCoins(saved, 100, false, 1700000700)
  expectPass("counting after an error while reading the lines", saved, lookup({ [SWORD] = 400 }), true, 863)
  expectEqual("coins after an error while reading the lines", saved.coins, 300)
  expectLines("after an error while reading the lines", saved, "1700000700 100")
  ns.readLine = readLine
end

-- The lines in the history

do
  local session = newListed()
  local entry = toEntry(session, 30 * MINUTE)
  local fields = standIns.listFields(entry)
  ns.moveLines(entry, session)
  expectEqual("lines of an entry", table.concat(entry.lines, "\n"), table.concat(LINES, "\n"))
  expectEqual("the sums of the items of an entry", entry.itemSums, session.itemSums)
  entry.lines, entry.itemSums = nil, nil
  expectEqual("everything else of an entry with lines", standIns.listFields(entry), fields)

  session.isCut = true
  ns.moveLines(entry, session)
  expectEqual("an entry of a cut session", entry.isCut, true)

  session = login("a lost list", { activeSeconds = 1800, coins = 500, items = 0, waiting = {} })
  entry = toEntry(session, 0)
  ns.moveLines(entry, session)
  expectEqual("an entry without lines", entry.lines, nil)
end

-- hasLines: false for one that a damaged file has cost its list
local function newEntry(startedAt, hasLines)
  local lines = hasLines and { startedAt .. " 200" } or nil
  return {
    startedAt = startedAt, copper = startedAt * 7, seconds = startedAt * 60, lines = lines,
    isCut = hasLines or nil,
  }
end

-- Entries that were started at from, from - 1 and so on down to 1. isListed(startedAt): which have lines
local function newHistory(from, isListed)
  local history = {}
  for startedAt = from, 1, -1 do table.insert(history, newEntry(startedAt, isListed(startedAt))) end
  return history
end

-- Saves an entry as Reset does and checks that nothing but lines and marks has changed. Returns the starts of those
-- that have lines and of those that have lost them.
local function save(name, history, entry)
  local before = {}
  for place, saved in ipairs(history) do before[place] = saved end
  ns.addEntry(before, entry)
  ns.addEntry(history, entry)
  ns.limitLists(history, entry)
  expectHistory(name, history, before)

  local listed, dropped = {}, {}
  for _, saved in ipairs(history) do
    local at = name .. ", started at " .. saved.startedAt
    expectEqual(at .. ", copper", saved.copper, saved.startedAt * 7)
    expectEqual(at .. ", seconds", saved.seconds, saved.startedAt * 60)
    expectEqual(at .. ", cut", saved.isCut, saved.lines and true or nil)
    if saved.lines then table.insert(listed, saved.startedAt) end
    if saved.isDropped then table.insert(dropped, saved.startedAt) end
  end
  return table.concat(listed, " "), table.concat(dropped, " ")
end

local function expectSaved(name, history, entry, expectedListed, expectedDropped)
  local listed, dropped = save(name, history, entry)
  expectEqual(name .. ", with lines", listed, expectedListed)
  expectEqual(name .. ", without lines any more", dropped, expectedDropped)
end

local function hasAlways() return true end
local TO_2 = "20 19 18 17 16 15 14 13 12 11 10 9 8 7 6 5 4 3 2"

expectSaved("the 20th session", newHistory(19, hasAlways), newEntry(20, true), TO_2 .. " 1", "")
do
  local history = newHistory(20, hasAlways)
  expectSaved("the 21st session", history, newEntry(21, true), "21 " .. TO_2, "1")
  expectSaved("the 22nd session", history, newEntry(22, true), "22 21 " .. TO_2:gsub(" 2$", ""), "2 1")
  expectSaved("one without loot of its own", history, newEntry(23, false), "22 21 " .. TO_2:gsub(" 2$", ""), "2 1")
end
do -- "Started long ago"
  local history = newHistory(20, hasAlways)
  expectSaved("started long ago", history, newEntry(0, true), TO_2 .. " 0", "1")
end
do -- "One in between is deleted"
  local history = newHistory(25, function(startedAt) return startedAt > 5 end)
  ns.removeEntry(history, history[3])
  expectSaved("one in between is deleted", history, newEntry(26, true),
    "26 25 24 22 21 20 19 18 17 16 15 14 13 12 11 10 9 8 7 6", "")
end
do -- every third one has none
  local history = newHistory(30, function(startedAt) return startedAt % 3 > 0 end)
  expectSaved("entries without lines in between", history, newEntry(31, true),
    "31 29 28 26 25 23 22 20 19 17 16 14 13 11 10 8 7 5 4 2", "1")
end
do -- a file changed by hand. ns.addEntry would stop at a number, so the newest is there already.
  local history = newHistory(21, hasAlways)
  local newest, last = history[1], history[21]
  table.insert(history, 3, 5)
  table.insert(history, 5, "text")
  table.insert(history, 7, false)
  ns.limitLists(history, newest)
  expectEqual("entries that are no table, how many are left", #history, 24)
  expectEqual("entries that are no table, one of them", history[5], "text")
  expectEqual("entries that are no table, the last list", last.lines, nil)
  expectEqual("entries that are no table, the list before", history[23].lines ~= nil, true)
end

-- The second value

-- TSM.lua right after a login, with a stand-in for the addon TradeSkillMaster, which runs and has prices.
-- answer(part): what it answers for the price of the item with this part of the link, nil for none
-- Returns what stands in for the function that Tracker.lua gives to countWaiting while the switch is on: gray items and
-- those that nobody can sell get no price. Also returns the stand-in for the addon.
local function newTSM(answer)
  local game = standIns.newTSMGame({ "Shared/TSM.lua" })
  game.tsm.run()
  setmetatable(game.tsm.prices, { __index = function(_, name)
    local part = name:match("|H(.-)|h")
    return part and answer(part)
  end })
  return function(link, quality, bindType)
    if game.ns.getTSMState() ~= "works" then return nil, true end
    local canBeSold = bindType == 0 or bindType == 2 or bindType == 3 -- never bound, or when equipped or used
    if canBeSold and quality and quality > 0 then return game.ns.getTSMPrice(link) end
  end, game.tsm
end
local function getOff() return nil, true end -- the same while the switch is off

local function expectSecond(name, session, vendor, second, secondMissed)
  expectEqual(name .. ", by the vendor price", session.coins + session.items, vendor)
  expectEqual(name .. ", by the second price", ns.getSecondSum(session), second)
  expectEqual(name .. ", without a second price", session.secondMissed, secondMissed)
end

-- "What counts for the second value". Each case: the prices of the vendor and of TSM, the quality, how it binds, how
-- many, both sums, and both values in the line. Before that 10 silver in coins were looted.
for name, case in pairs({
  ["gray"] = { 7 * SILVER, 20 * SILVER, 0, 0, 1, 1700, 1700, "700 -" },
  ["binds when picked up"] = { 63 * SILVER, 90 * SILVER, 2, 1, 1, 7300, 7300, "6300 -" },
  ["binds when equipped"] = { 1 * GOLD, 24 * GOLD, 2, 2, 1, 11000, 241000, "10000 240000" },
  ["binds when used"] = { 1 * GOLD, 24 * GOLD, 2, 3, 1, 11000, 241000, "10000 240000" },
  ["a quest item"] = { 1 * SILVER, 24 * GOLD, 1, 4, 1, 1100, 1100, "100 -" },
  ["the game does not tell how it binds"] = { 1 * SILVER, 24 * GOLD, 1, nil, 1, 1100, 1100, "100 -" },
  ["the game does not tell the quality"] = { 1 * SILVER, 24 * GOLD, nil, 0, 1, 1100, 1100, "100 -" },
  ["no price at all"] = { 0, nil, 1, 0, 1, 1000, 1000, "0 -" },
  ["no vendor price, but a TSM price"] = { 0, 30 * SILVER, 1, 0, 2, 1000, 7000, "0 6000" },
  ["below the vendor price"] = { 8 * SILVER, 5 * SILVER, 1, 0, 3, 3400, 2500, "2400 1500" },
  ["as much as the vendor price"] = { 8 * SILVER, 8 * SILVER, 1, 0, 1, 1800, 1800, "800 800" },
}) do
  local vendor, market, quality, bindType, count = unpack(case, 1, 5)
  local session = ns.startSession(START, STARTED_AT)
  local getSecondPrice, tsm = newTSM(function() return market end)
  ns.addCoins(session, 10 * SILVER, false, 1700000600)
  expectSecond(name .. ", only coins", session, 1000, 1000, nil)
  ns.addItem(session, SWORD, count, 1700000601)
  expectSecond(name .. ", while it waits", session, 1000, 1000, nil)
  ns.countWaiting(session, function() return vendor, quality, bindType end, getSecondPrice)
  expectSecond(name, session, case[6], case[7], nil)
  expectLines(name, session, "1700000600 1000", ("1700000601 %s %d %s"):format(case[8], count, SWORD_PART))
  expectEqual(name .. ", errors", tsm.errors, 0)
end

do -- "Half an hour"
  local session = ns.startSession(START, STARTED_AT)
  ns.addCoins(session, 50 * SILVER, false, 1700000600)
  ns.addItem(session, CLOTH, 1, 1700000601)
  ns.countWaiting(session, function() return 1 * SILVER, 1, 0 end, newTSM(function() return 10 * SILVER end))
  expectSecond("half an hour", session, 51 * SILVER, 60 * SILVER, nil)
  expectEqual("half an hour, gold per hour", ns.getPerHour(session, START + 30 * MINUTE), 1 * GOLD + 2 * SILVER)
  expectEqual("half an hour, TSM per hour", ns.getRate(ns.getSecondSum(session), 30 * MINUTE), 1 * GOLD + 20 * SILVER)

  local entry = ns.toEntry(session, START + 30 * MINUTE, FINISHED_AT, "Anna", false, true)
  expectEqual("half an hour, saved", entry.copper .. " " .. entry.secondMore, "5100 900")
  expectEqual("half an hour, saved, by the second price", ns.getSecondSum(entry), 60 * SILVER)
end

do -- Three lines of one item, and "Switched on in the middle" and off again
  local session = ns.startSession(START, STARTED_AT)
  local function getPrice() return 1 * SILVER, 1, 0 end
  local getSecondPrice, tsm = newTSM(function() return 1 * GOLD end)
  ns.addItem(session, CLOTH, 100, 1700000600)
  ns.countWaiting(session, getPrice, getOff)
  expectSecond("off", session, 1 * GOLD, 1 * GOLD, true)
  ns.addItem(session, CLOTH, 1, 1700000601)
  ns.addItem(session, CLOTH, 2, 1700000602)
  ns.countWaiting(session, getPrice, getSecondPrice)
  expectSecond("switched on in the middle", session, 10300, 4 * GOLD, true)
  tsm.takeCounts()
  ns.addItem(session, CLOTH, 5, 1700000603)
  ns.countWaiting(session, getPrice) -- without the function they are off as well
  expectSecond("off again", session, 10800, 4 * GOLD + 5 * SILVER, true)
  expectEqual("off again, what is asked", tsm.takeCounts(), "")
  expectLines("on and off", session, "1700000600 10000 - 100 " .. CLOTH_PART, "1700000601 100 10000 1 " .. CLOTH_PART,
    "1700000602 200 20000 2 " .. CLOTH_PART, "1700000603 500 - 5 " .. CLOTH_PART)
end

do -- TSM is asked only once all vendor amounts are counted. So an error there costs none of them.
  for _, hasError in ipairs({ false, true }) do
    local session, questions = ns.startSession(START, STARTED_AT), 0
    ns.addItem(session, CLOTH, 2, 1700000600)
    ns.addItem(session, SWORD, 1, 1700000601)
    ns.addItem(session, "letter", 1, 1700000602)
    local function getSecondPrice()
      questions = questions + 1
      expectEqual("what is counted when TSM is asked", session.items, 526)
      expectEqual("what waits when TSM is asked", standIns.listFields(session.waiting), "letter 1")
      if hasError then error("broken by the test") end
    end
    local getPrice = lookup({ [CLOTH] = 63, [SWORD] = 400 })
    expectEqual("whether counting works", pcall(ns.countWaiting, session, getPrice, getSecondPrice), not hasError)
    expectEqual("how often TSM is asked", questions, hasError and 1 or 2)
    expectPass("counted once", session, getPrice, false, 526)
  end
end

-- "A price beyond all bounds": the sum by the second price may be 100,000,000 gold, but no copper more.
local MOST = 1000000000000
for name, case in pairs({ -- the coins before, the vendor price, that of TSM, how many, and both sums
  ["just below"] = { 0, 100, MOST - 1, 1, 100, MOST - 1 },
  ["exactly as much"] = { 0, 100, MOST, 1, 100, MOST },
  ["just above"] = { 0, 100, MOST + 1, 1, 100, 100 },
  ["just below with coins and two of it"] = { 1000, 100, (MOST - 1000) / 2, 2, 1200, MOST },
  ["just above with coins and two of it"] = { 1000, 100, (MOST - 1000) / 2 + 1, 2, 1200, 1200 },
  ["far above"] = { 1000, 100, 1e300, 20, 3000, 3000 },
  ["the largest number of all"] = { 1000, 100, 1.7976931348623157e308, 20, 3000, 3000 },
}) do
  local coins, vendor, market, count, vendorSum, secondSum = unpack(case)
  local session = ns.startSession(START, STARTED_AT)
  ns.addCoins(session, coins, false, 1700000600)
  ns.addItem(session, CLOTH, count, 1700000601)
  ns.countWaiting(session, function() return vendor, 1, 0 end, newTSM(function() return market end))
  expectSecond(name, session, vendorSum, secondSum, nil)
  local hasSecond = secondSum > vendorSum
  expectEqual(name .. ", more", session.secondMore, secondSum - vendorSum) -- 0 without a second price
  local line = ns.readLine(session.lines[2])
  expectEqual(name .. ", in the line", line.copper .. " " .. tostring(line.second),
    vendor * count .. " " .. (hasSecond and ("%.0f"):format(market * count) or "nil"))

  -- What is counted before stays, and a usual price counts afterwards.
  ns.addItem(session, SWORD, 1, 1700000602)
  local price = hasSecond and MOST or 500
  ns.countWaiting(session, function() return 0, 1, 0 end, newTSM(function() return price end))
  expectSecond(name .. ", the next one", session, vendorSum, hasSecond and secondSum or secondSum + 500, nil)
end

do -- "Usual loot at the limit": it lifts the sum above the limit, and nothing goes, also not with a reload in between
  local session = ns.startSession(START, STARTED_AT)
  ns.addItem(session, CLOTH, 10, 1700000600)
  ns.countWaiting(session, function() return 100, 1, 0 end, newTSM(function() return 9999999 * GOLD + 9999 end))
  expectSecond("ten of the odd price", session, 1000, MOST - 10, nil)

  local vendor, second = 1000, MOST - 10
  for index, copper in ipairs({ 9, 1, 1, 5 * SILVER, 1000 * GOLD }) do -- one below the limit, at it, and above it
    ns.addCoins(session, copper, false, 1700000600 + index)
    vendor, second = vendor + copper, second + copper
    expectSecond("usual loot at the limit, " .. index, session, vendor, second, nil)
    session = login("usual loot at the limit, reload " .. index, session)
    expectSecond("usual loot at the limit, after reload " .. index, session, vendor, second, nil)
  end

  -- Above the limit no price of TSM counts any more, however small, and the vendor price does.
  for index, market in ipairs({ 1, 50, 100, 1 * GOLD }) do
    ns.addItem(session, SWORD, 1, 1700000700 + index)
    ns.countWaiting(session, function() return 100, 1, 0 end, newTSM(function() return market end))
    vendor, second = vendor + 100, second + 100
    expectSecond("an item above the limit, " .. index, session, vendor, second, nil)
    expectEqual("the line of an item above the limit, " .. index, session.lines[#session.lines],
      1700000700 + index .. " 100 - 1 " .. SWORD_PART)
  end
  ns.resumeSession(session, 10)
  local entry = ns.toEntry(session, 10 + HOUR, FINISHED_AT, "Anna", false, true)
  expectEqual("an entry above the limit", ("%.0f"):format(ns.getSecondSum(entry)), ("%.0f"):format(second))
end

-- The other limit is twice as high. Only above it a saved sum is damaged, and up to it a rate per hour is exact.
for name, case in pairs({
  ["just below"] = { 2 * MOST - 1, true }, ["exactly as much"] = { 2 * MOST, true }, ["just above"] = { 2 * MOST + 1 },
}) do
  local sum, isRight = unpack(case)
  local at = "the limit of what is saved, " .. name
  local session = login(at, newListed(), function(saved) saved.secondMore = sum - 263 end)
  expectSecond(at, session, 263, isRight and sum or 263, not isRight or nil)
  expectEqual(at .. ", in an entry", ns.getSecondSum({ copper = 263, secondMore = sum - 263 }), isRight and sum or nil)
end
for copper = 2 * MOST - 1000, 2 * MOST do
  for _, seconds in ipairs({ 60, 61, 371, HOUR, 7 * HOUR + 1 }) do
    local exact = tonumber((0ULL + copper) * 3600ULL / (0ULL + seconds)) -- in whole numbers, rounded down
    if ns.getRate(copper, seconds) ~= exact - exact % SILVER then
      error(("%.0f in %d seconds: %.0f"):format(copper, seconds, ns.getRate(copper, seconds)))
    end
  end
end

-- An entry with and without the second value. Each case: secondMore and secondMissed of the session, whether the second
-- value is on, and both in the entry
for index, case in ipairs({
  { nil, nil, false, nil, nil }, { nil, true, false, nil, nil }, { nil, nil, true, 0, nil },
  { nil, true, true, 0, true }, { 400, nil, true, 400, nil }, { 400, true, true, 400, true },
  { 400, nil, false, 400, nil },
  { 400, true, false, 400, true }, { -30, nil, true, -30, nil }, { 0, nil, false, 0, nil },
}) do
  local more, missed, isOn, expectedMore, expectedMissed = unpack(case, 1, 5)
  local name = "an entry with the second value, case " .. index
  local session = startInWestfall(10 * SILVER)
  local before = standIns.listFields(toEntry(session, 30 * MINUTE)):gsub("table: [^,]+", "")
  session.items, session.secondMore, session.secondMissed = 0, more, missed
  local entry = ns.toEntry(session, START + 30 * MINUTE, FINISHED_AT, "Anna", false, isOn)
  expectEqual(name .. ", more", entry.secondMore, expectedMore)
  expectEqual(name .. ", missed", entry.secondMissed, expectedMissed)
  expectEqual(name .. ", sum", ns.getSecondSum(entry), expectedMore and 1000 + expectedMore)
  entry.secondMore, entry.secondMissed = nil, nil
  expectEqual(name .. ", everything else", (standIns.listFields(entry):gsub("table: [^,]+", "")), before)
  session.activeSeconds, session.runningSince = 0, START -- begins anew, because the clock never goes back
  expectNoEntry(name .. ", too short", session, 59, "tooShort")
end
do -- What TSM says saves no session that would not be saved without it.
  local session = startInWestfall(0)
  session.secondMore = 5 * GOLD
  expectNoEntry("no loot by the vendor price", session, 20 * MINUTE, "nothing")
  local entry = { copper = 100, seconds = HOUR }
  local lucky = { copper = 50, seconds = HOUR, secondMore = 900 * GOLD }
  expectBest("not the best", { lucky, entry }, entry, 100)
end

-- A session that ran with the second prices on has a second value for good, also if no item had such a price and they
-- are off at the end. Each case: what is looted in turn, and both fields. "coins": 1 silver. "on" and "off": a sword
-- for 4 silver without a second price, counted while these prices are on or off. "letter": one that no vendor buys,
-- while they are on. "priced": a cloth for 63 copper, and by the second price for 80, while they are on
for name, case in pairs({
  ["no second price"] = { "on", 0 }, ["two without a second price"] = { "on on", 0 },
  ["first on, then off"] = { "on off", 0, true }, ["first off, then on"] = { "off on", 0, true },
  ["off in between"] = { "on off on", 0, true }, ["no vendor buys it"] = { "letter", 0 },
  ["no vendor buys it, then off"] = { "letter off", 0, true }, ["coins first"] = { "coins on coins", 0 },
  ["only coins"] = { "coins coins" }, ["only off"] = { "off off", nil, true },
  ["coins and off"] = { "coins off", nil, true }, ["one with a second price"] = { "on priced off", 17, true },
}) do
  local steps, more, hasMissed = unpack(case, 1, 3)
  for _, isReopened in ipairs({ false, true }) do -- whether there is a login before each step and before the end
    local at = ("off at the end, %s%s"):format(name, isReopened and ", with logins" or "")
    local session = startInWestfall(0)
    local function reopen()
      if isReopened then session = login(at, session) end
    end
    local copper = 0
    for step in steps:gmatch("%a+") do
      reopen()
      local link = step == "priced" and CLOTH or step == "letter" and "letter" or SWORD
      if step == "coins" then
        ns.addCoins(session, 100, false, LOOTED_AT)
        copper = copper + 100
      else
        local price = ({ [CLOTH] = 63, letter = 0, [SWORD] = 400 })[link]
        ns.addItem(session, link, 1, LOOTED_AT)
        ns.countWaiting(session, lookup({ [link] = price }),
          step == "off" and getOff or function(looted) return looted == CLOTH and 80 or nil end)
        copper = copper + price
      end
    end
    reopen()
    expectSecond(at, session, copper, copper + (more or 0), hasMissed)
    expectEqual(at .. ", more", session.secondMore, more)

    session.activeSeconds, session.runningSince = 30 * MINUTE, nil
    local entry = ns.toEntry(session, START, FINISHED_AT, "Anna", false, false)
    expectEqual(at .. ", saved", entry.copper, copper)
    expectEqual(at .. ", more in the entry", entry.secondMore, more)
    expectEqual(at .. ", missed in the entry", entry.secondMissed, more and hasMissed)
    expectEqual(at .. ", the sum in the entry", ns.getSecondSum(entry), more and copper + more)
  end
end

-- A session as v0.1.0-alpha leaves it. There secondMore was missing until an item had a second price. So with a counted
-- item and without secondMissed these prices were on. Each case: the fields that differ from those of newListed, and
-- both afterwards. Another login changes nothing more, and neither does one after the next item, which is counted while
-- the prices are off.
for name, case in pairs({
  ["on for every item"] = { {}, 0 },
  ["off for some items"] = { { secondMissed = true }, nil, true },
  ["a damaged second value"] = { { secondMore = "text" }, nil, true },
  ["a second value below all"] = { { secondMore = -264 }, nil, true },
  ["only loot that no vendor buys"] = { { items = 0 } },
  ["only loot that no vendor buys, off"] = { { items = 0, secondMissed = true }, nil, true },
  ["only loot that no vendor buys, a damaged second value"] = { { items = 0, secondMore = "text" } },
  ["only an item that waits"] = { { items = 0, coins = 0, lines = { LINES[3] } } },
  ["a damaged mark"] = { { secondMissed = 5 }, 0 }, ["a mark that says no"] = { { secondMissed = false }, 0 },
  ["a second value"] = { { secondMore = 17 }, 17 },
  ["a second value, off for some items"] = { { secondMore = -17, secondMissed = true }, -17, true },
}) do
  local fields, more, hasMissed = unpack(case, 1, 3)
  local at = "from v0.1.0-alpha, " .. name
  local first = newListed()
  first.secondMore = nil
  for field, value in pairs(fields) do first[field] = value end
  local vendor, lines = first.coins + first.items, copy(first.lines)
  local before = ns.getSecondSum(first) or vendor -- a damaged one goes on from the vendor price

  local session = first
  for index = 1, 3 do
    session = login(at, session)
    expectSecond(("%s, login %d"):format(at, index), session, vendor, before, hasMissed)
    expectEqual(("%s, login %d, more"):format(at, index), session.secondMore, more)
    expectLines(("%s, login %d"):format(at, index), session, unpack(lines))
  end
  ns.countWaiting(session, lookup({ [SWORD] = 400 }), getOff)
  for index = 1, 3 do
    expectSecond(("%s, one more item, %d"):format(at, index), session, vendor + 800, before + 800, true)
    expectEqual(("%s, one more item, %d, more"):format(at, index), session.secondMore, more)
    session = login(at .. ", one more item", session)
  end
  local entry = ns.toEntry(session, START, FINISHED_AT, "Anna", false, false)
  expectEqual(at .. ", saved", entry.copper, vendor + 800)
  expectEqual(at .. ", more in the entry", entry.secondMore, more)
  expectEqual(at .. ", missed in the entry", entry.secondMissed, more and true)
end

-- "Damaged second value"
for index, damaged in ipairs({
  "text", "400", {}, true, false, 1.5, math.huge, -math.huge, 0 / 0, 1e300, 2 * MOST, -264, -MOST,
}) do
  local name = "a damaged second value, case " .. index
  local session = newListed()
  session.secondMore = 417
  session = login(name .. ", before", session)
  expectSecond(name .. ", before", session, 263, 680, nil)

  session = login(name, session, function(saved) saved.secondMore = copy(damaged) end)
  expectEqual(name .. ", more", session.secondMore, nil)
  expectSecond(name, session, 263, 263, true)
  expectLines(name, session, unpack(LINES))
  expectMarks(name, session, nil, true)
  ns.countWaiting(session, function() return 400, 1, 0 end, newTSM(function() return 1 * GOLD end))
  expectSecond(name .. ", goes on", session, 1063, 263 + 2 * GOLD, true)

  local coins = ns.startSession(START, STARTED_AT)
  ns.addCoins(coins, 200, false, 1700000600)
  coins = login(name .. ", only coins", coins, function(saved) saved.secondMore = copy(damaged) end)
  expectSecond(name .. ", only coins", coins, 200, 200, nil)
  expectEqual(name .. ", in an entry", ns.getSecondSum({ copper = 263, secondMore = damaged }), nil)
end
expectEqual("an entry without a second value", ns.getSecondSum({ copper = 263 }), nil)
do -- the least that can be: everything is worth nothing
  local session = login("nothing left", newListed(), function(saved) saved.secondMore = -263 end)
  expectSecond("nothing left", session, 263, 0, nil)
end

-- A long random session. What is counted has to be what this test has sent, whatever is in the lines, and whatever
-- TradeSkillMaster answers.

local seed = 20261227
local function random(limit) -- from 1 to limit, and the same on every computer
  seed = seed * 16807 % 2147483647
  return seed % limit + 1
end

-- Everything that happens, worked out once and then played several times: 3,000 messages, and between them prices that
-- come late, pauses, logins, reloads and new levels, after which every item has another link.
local actions = {}
do
  local level, clock = 10, STARTED_AT
  local function act(kind, fields)
    fields = fields or {}
    fields.kind, fields.seconds = kind, random(80) / 4
    clock = clock + 5
    fields.time = clock
    table.insert(actions, fields)
  end
  for _ = 1, 3000 do
    if random(2) == 1 then
      act("coins", { copper = random(3) == 1 and random(50000) or random(500), isShare = random(4) == 1 })
    else
      local number = random(15)
      act("item", { item = number, part = ("item:%d::::::::%d:1491:::::::::"):format(number, level),
        count = random(3) == 1 and random(20) or 1, isKnown = random(4) > 1 })
    end
    if random(20) == 1 then act("prices") end
    if random(60) == 1 then act("pause") end
    if random(100) == 1 then act(random(2) == 1 and "login" or "reload") end
    if random(300) == 1 then level = level + 1 end
    if random(500) == 1 then clock = clock - 3600 end -- the clock of the game goes back
  end
  act("prices")
end

-- How many copper a vendor pays for the item with this number. Every fifth has no price.
local function getValue(number) return number % 5 == 0 and 0 or number * 37 end
-- Its quality and how it binds: 6 and 12 are gray, and 1, 5, 9 and 13 bind when they are picked up.
local function getKind(number) return number % 6, number % 4 end
local function getNumber(part) return tonumber(part:match("item:(%d+)")) end

-- What TradeSkillMaster does in a random session. answer(number): the price of the item with this number, nil for none.
-- getExpected(number): the price that has to count, the same if left out. isOff(reopened): whether the second value is
-- off since the login or reload with this number, never if left out. isBroken: whether every question fails
local function fail() error("an error of TradeSkillMaster") end
local function getMarket(number) if number ~= 7 then return number * number * 10 end end -- 1, 2 and 3 below the vendor
local ODD = {
  [2] = 0, [3] = -5, [4] = 22.5, [8] = math.huge, [10] = 0 / 0, [11] = "22", [14] = {}, [15] = 1e300,
}
local MARKETS = {
  ["a usual one"] = { answer = getMarket },
  -- One link at each level, so never five errors in one login. The stand-in below counts them.
  ["one that fails for one item"] = {
    answer = function(number) return number == 4 and fail or getMarket(number) end,
    getExpected = function(number) if number ~= 4 then return getMarket(number) end end,
  },
  ["one that always fails"] = { answer = getMarket, isBroken = true, isOff = function() return true end },
  ["one with odd answers"] = {
    answer = function(number) return ODD[number] or getMarket(number) end,
    getExpected = function(number) if not ODD[number] then return getMarket(number) end end,
  },
  ["one that comes and goes"] = { answer = getMarket, isOff = function(reopened) return reopened % 2 == 0 end },
  ["one without a price, that goes"] = { answer = function() end, isOff = function(reopened) return reopened > 1 end },
}

-- damage(saved, count): changes the lines of the saved session at its login or reload with this number, may be left
-- out. Returns whether the second value is damaged too.
-- market: one of MARKETS, nil without TradeSkillMaster
local function play(name, damage, market)
  local now, seconds, reopened = START, 0, 0
  local coins, items, secondItems = 0, 0, 0 -- added up here from what is sent
  local owed, prices, sent = {}, {}, {}
  local itemSums, raritySums = {}, {} -- [number of the item] and [quality], added up in the same way
  local hasSecond, hasMissed = false, false -- whether an item was counted while the second value was on, and while off
  local session = ns.startSession(now, STARTED_AT, "Westfall")

  local isOn, getSecondPrice, tsm
  local function loadTSM()
    isOn = market ~= nil and not (market.isOff and market.isOff(reopened))
    if not market then return end
    getSecondPrice, tsm = newTSM(function(part) return market.answer(getNumber(part)) end)
    tsm.isBroken, tsm.isLoaded = market.isBroken, isOn or market.isBroken or false
  end
  loadTSM()

  -- What one of the item is worth by the second price, nil if its vendor price counts
  local function getSecond(number)
    local quality, bindType = getKind(number)
    if isOn and quality > 0 and bindType ~= 1 then return (market.getExpected or market.answer)(number) end
  end
  local function getPrice(link)
    if prices[link] then return prices[link], getKind(getNumber(link)) end
  end
  local function count()
    ns.countWaiting(session, getPrice, getSecondPrice)
    for link, waiting in pairs(owed) do
      if prices[link] then
        local number = getNumber(link)
        local second, quality = getSecond(number), getKind(number)
        local sum = itemSums[number] or { vendor = 0, more = 0, count = 0 }
        itemSums[number] = sum
        for _, item in ipairs(waiting) do
          local copper = getValue(number) * item.count
          items = items + copper
          secondItems = secondItems + (second and second * item.count or copper)
          raritySums[quality] = (raritySums[quality] or 0) + copper
          sum.vendor, sum.count = sum.vendor + copper, sum.count + item.count
          sum.more = sum.more + (second and second * item.count - copper or 0)
          sent[item.place] = ("%d %d %s %d %s"):format(item.time, copper, second and second * item.count or "-",
            item.count, item.part)
        end
        owed[link], hasSecond, hasMissed = nil, hasSecond or isOn, hasMissed or not isOn
      end
    end
  end

  -- Whether rarities and items have all that was counted, and the lines too as long as none is missing
  local function checkSums(at)
    local known = 0
    for quality, copper in pairs(raritySums) do
      expectEqual(at .. ", quality " .. quality, session.raritySums[quality], copper)
      known = known + copper
    end
    expectEqual(at .. ", all qualities", known, session.items)

    local read
    if not damage and not session.isCut then
      read = ns.readLoot({ copper = coins + items, lines = session.lines })
      assert(read, at .. ": the lines are not complete")
      expectEqual(at .. ", coins and items by the lines", read.coins .. " " .. read.items, coins .. " " .. items)
    end
    local kinds = 0
    for number, sum in pairs(itemSums) do
      kinds = kinds + 1
      local item, text = "item:" .. number, (" %.0f %.0f %d"):format(sum.vendor, sum.more, sum.count)
      expectEqual(at .. ", item " .. number, session.itemSums[item], getKind(number) .. text)
      if read then expectEqual(at .. ", by the lines, item " .. number, read.itemSums[item], "?" .. text) end
    end
    for _ in pairs(session.itemSums) do kinds = kinds - 1 end
    expectEqual(at .. ", how many more kinds of items there are", kinds, 0)
  end

  for index, action in ipairs(actions) do
    local at = ("%s, action %d, %s"):format(name, index, action.kind)
    now, seconds = now + action.seconds, seconds + action.seconds
    if action.kind == "coins" then
      ns.addCoins(session, action.copper, action.isShare, action.time)
      coins = coins + action.copper
      table.insert(sent, ("%d %d%s"):format(action.time, action.copper, action.isShare and " s" or ""))
    elseif action.kind == "item" then
      local link = "|cnIQ1:|H" .. action.part .. "|h[Item]|h|r"
      if action.isKnown then prices[link] = getValue(action.item) end
      owed[link] = owed[link] or {}
      table.insert(sent, "a line that waits")
      table.insert(owed[link], { place = #sent, count = action.count, time = action.time, part = action.part })
      ns.addItem(session, link, action.count, action.time)
      count()
    elseif action.kind == "prices" then
      for link in pairs(owed) do prices[link] = getValue(getNumber(link)) end
      count()
    elseif action.kind == "pause" then
      ns.pauseSession(session, now)
      now = now + 300
      ns.resumeSession(session, now)
    else
      ns.closeSession(session, now)
      session, reopened = copy(session), reopened + 1
      if damage and damage(session, reopened) then -- the second value goes on from the vendor price
        secondItems, hasSecond, hasMissed = items, false, true
      end
      if market and not market.isBroken then assert(tsm.errors < 5, at .. ": too many errors") end
      loadTSM()
      now = now % 1000 + 5
      ns.reopenSession(session, now, action.kind == "reload")
      ns.reopenLines(session)
      ns.reopenSums(session)
      count()
      ns.resumeSession(session, now)
    end
    expectEqual(at .. ", coins", session.coins, coins)
    expectEqual(at .. ", items", session.items, items)
    expectEqual(at .. ", by the second price", ns.getSecondSum(session), coins + secondItems)
    expectEqual(at .. ", more by the second price", session.secondMore, hasSecond and secondItems - items or nil)
    expectEqual(at .. ", seconds", ns.getSeconds(session, now), seconds)
    assert(#session.lines <= 1000, at .. ": more than 1,000 lines")
    checkSums(at)
  end

  expectEqual(name .. ", whether some had no second price", session.secondMissed or false, hasMissed)
  local entry = ns.toEntry(session, now, FINISHED_AT, "Anna", false, isOn)
  ns.moveLines(entry, session)
  expectEqual(name .. ", the entry by the second price", ns.getSecondSum(entry),
    (hasSecond or isOn) and coins + secondItems or nil)
  expectEqual(name .. ", whether the entry says that some had none", entry.secondMissed,
    (hasSecond or isOn) and hasMissed or nil)
  local perHour = math.floor((coins + items) * 3600 / seconds)
  expectEqual(name .. ", copper of the entry", entry.copper, coins + items)
  expectEqual(name .. ", seconds of the entry", entry.seconds, seconds)
  expectEqual(name .. ", gold per hour of the entry", ns.getRate(entry.copper, entry.seconds), perHour - perHour % 100)
  expectEqual(name .. ", whether the entry is incomplete", entry.isIncomplete, false)
  assert(reopened > 20 and perHour > GOLD, name .. ": the random session is too short")
  if damage then
    for _, line in ipairs(entry.lines) do
      assert(ns.readLine(line), name .. ": a line that cannot be read: " .. line)
    end
  else
    expectEqual(name .. ", how many were sent", #sent, 3000)
    expectEqual(name .. ", the lines", table.concat(entry.lines, "\n"), table.concat(sent, "\n", 2001))
    expectEqual(name .. ", cut", entry.isCut, true)
  end
end

play("a random session")
for name, market in pairs(MARKETS) do play("a random session with " .. name, nil, market) end

local DAMAGES = {
  function(saved) saved.lines = nil end,
  function(saved) saved.lines = 5 end,
  function(saved) saved.lines = "text" end,
  function(saved) saved.lines[#saved.lines / 2 - #saved.lines / 2 % 1] = nil end,
  function(saved) for place = 1, #saved.lines, 3 do saved.lines[place] = place end end,
  function(saved) for place = 1, #saved.lines, 2 do saved.lines[place] = saved.lines[place]:gsub("%d", "x") end end,
  function(saved) for place = 1, #saved.lines do saved.lines[place] = "1 ? - 1 item:1" end end,
  function(saved) for _ = 1, 2000 do table.insert(saved.lines, "1700000600 999999") end end,
  function(saved) saved.isCut = 5 end,
  function(saved) saved.secondMore, saved.secondMissed = "text", 5 return true end,
}
local function damageInTurn(saved, count) return DAMAGES[count % #DAMAGES + 1](saved) end
play("a random session with a damaged list", damageInTurn)
for name, market in pairs(MARKETS) do play("a damaged list and " .. name, damageInTurn, market) end
for index, damage in ipairs(DAMAGES) do play("a random session, always damage " .. index, damage) end

do -- how long 20,000 messages take, with a full list and with items that wait
  local session = ns.startSession(START, STARTED_AT)
  for _ = 1, 1000 do ns.addCoins(session, 1, false, 1700000600) end
  for _, link in ipairs({ "letter", "map", "key" }) do ns.addItem(session, link, 1, 1700000600) end
  local getPrice = lookup({ [CLOTH] = 63 })
  local milliseconds = standIns.measureTime(function()
    ns.addCoins(session, 1, false, 1700000600)
    ns.addItem(session, CLOTH, 2, 1700000600)
    ns.countWaiting(session, getPrice)
  end, 1000)
  assert(milliseconds < 0.2, ("two messages take %.2f ms"):format(milliseconds))
  expectEqual("20,000 messages, coins", session.coins, 11000)
  expectEqual("20,000 messages, items", session.items, 1260000)
end

-- The shares in the bar

local function expectNear(name, actual, expected)
  assert(math.abs(actual - expected) < 1e-9, ("%s: expected %.12f, got %.12f"):format(name, expected, actual))
end

local inProportion = ns.getShares({ 100, 300 })
expectNear("shares in proportion, first value", inProportion[1], 0.25)
expectNear("shares in proportion, second value", inProportion[2], 0.75)

-- 1 of 100,000 copper is raised to 0.03, then both are divided by 0.03 + 0.99999.
local withTiny = ns.getShares({ 1, 99999 })
expectNear("a tiny share raised to the minimum", withTiny[1], 0.03 / 1.02999)
expectNear("the large share beside a tiny one", withTiny[2], 0.99999 / 1.02999)

local shareSum = 0
for _, share in ipairs(ns.getShares({ 1, 7, 333, 5000, 100000 })) do shareSum = shareSum + share end
expectNear("all shares add up to 1", shareSum, 1)

local withZero = ns.getShares({ 0, 100, 300 })
expectEqual("a list with one 0, number of shares", #withZero, 3)
expectEqual("a list with one 0, the 0", withZero[1], 0)
expectNear("a list with one 0, second value", withZero[2], 0.25)
expectNear("a list with one 0, third value", withZero[3], 0.75)

local onlyZeros = ns.getShares({ 0, 0 })
expectEqual("a list of only 0, number of shares", #onlyZeros, 2)
expectEqual("a list of only 0, first value", onlyZeros[1], 0)
expectEqual("a list of only 0, second value", onlyZeros[2], 0)

-- Loot messages

-- Of the other languages only what the tests need. A text that one of them does not name here is the English one.
local client = standIns.texts
local ENGLISH, RUSSIAN, KOREAN = client.English, client.Russian, client.Korean
local FRENCH = { -- "\194\160" is a space that does not break the line
  LOOT_ITEM_SELF = "Vous recevez le butin\194\160: %s",
  LOOT_ITEM_SELF_MULTIPLE = "Vous recevez le butin\194\160: %s x%d",
}
local SPANISH = {
  YOU_LOOT_MONEY = "Despojas %s",
  ERR_AUTOLOOT_MONEY_S = "Obtienes %s",
  SILVER_AMOUNT = "%d Plata",
  COPPER_AMOUNT = "%d Cobre",
}

local english = ns.createReader(ENGLISH)
local russian, korean, french, spanish
do
  local function createReader(texts)
    return ns.createReader(setmetatable(texts, { __index = ENGLISH }))
  end
  russian, korean = createReader(RUSSIAN), createReader(KOREAN)
  french, spanish = createReader(FRENCH), createReader(SPANISH)
end

local function getLink(name)
  return "|cnIQ0:|Hitem:7073::::::::1:1491:::::::::|h[" .. name .. "]|h|r"
end
local FANG = getLink("Broken Fang")

local function expectItem(reader, message, link, count)
  local actualLink, actualCount = reader.readItem(message)
  expectEqual(message .. ", link", actualLink, link)
  expectEqual(message .. ", count", actualCount, count)
end

-- isShare: whether counted coins are the player's share of group coins. For all other messages there is no answer.
local function expectCoins(reader, message, copper, isUnclear, isShare)
  local actualCopper, actualIsUnclear, actualIsShare = reader.readCoins(message)
  expectEqual(message .. ", copper", actualCopper, copper)
  expectEqual(message .. ", not understood", actualIsUnclear, isUnclear)
  expectEqual(message .. ", group share", actualIsShare, isShare or copper and false)
end
local function expectShare(reader, message, copper) expectCoins(reader, message, copper, nil, true) end

-- As recorded in the client
expectItem(english, "You receive loot: " .. FANG, FANG, 1)
expectItem(english, "You receive loot: " .. FANG .. "x2", FANG, 2)
expectCoins(english, "You loot 3 Silver, 8 Copper", 308)
expectShare(english, "Your share of the loot is 42 Copper.", 42)

-- Not recorded: an amount with all three kinds of coins
expectCoins(english, "You loot 1 Gold, 22 Silver, 35 Copper", 1 * GOLD + 22 * SILVER + 35)

-- The count stands after the link, whatever the name looks like.
for _, name in ipairs({ "Elixir x2", "x5", "Rune [x3]: 100% (+7)", "Part 1 of 2." }) do
  local link = getLink(name)
  expectItem(english, "You receive loot: " .. link, link, 1)
  expectItem(english, "You receive loot: " .. link .. "x20", link, 20)
  expectItem(russian, "Ваша добыча: " .. link .. ".", link, 1)
end

expectItem(russian, "Ваша добыча: " .. FANG .. ".", FANG, 1)
expectItem(russian, "Ваша добыча: " .. FANG .. "x5.", FANG, 5)
expectItem(french, "Vous recevez le butin\194\160: " .. FANG, FANG, 1)
expectItem(french, "Vous recevez le butin\194\160: " .. FANG .. " x5", FANG, 5)
expectCoins(spanish, "Obtienes 3 Plata, 8 Cobre", 308)
expectCoins(spanish, "Despojas 3 Plata, 8 Cobre", 308)

-- Not looted, or not by the player.
for _, message in ipairs({
  "You receive item: " .. FANG, -- bought, or from a quest
  "You receive item: " .. FANG .. "x5",
  "You create: " .. FANG .. ".",
  "You create: " .. FANG .. "x2.",
  "|HlootHistory:12|h[Loot]|h: You won: " .. FANG,
  "Berta receives loot: " .. FANG .. ".",
  "Berta receives loot: " .. FANG .. "x2.",
  "Berta loots 5 Silver.",
  "You are refunded 5 Silver.",
  "Received 50 Silver.", -- from a quest
}) do
  expectItem(english, message, nil, nil)
  expectCoins(english, message, nil, nil)
end
-- This one ends like the player's own.
expectItem(korean, "Berta님이 아이템을 획득했습니다: " .. FANG, nil, nil)

for _, name in ipairs({
  "YOU_LOOT_MONEY_GUILD", "YOU_LOOT_MONEY_MOD", "LOOT_MONEY_SPLIT_GUILD", "LOOT_MONEY_SPLIT_MOD",
}) do
  expectCoins(english, ENGLISH[name]:format("5 Silver", "1 Silver"), nil, true)
  expectCoins(russian, RUSSIAN[name]:format("5 серебряных", "1 серебряная"), nil, true)
end

expectCoins(english, "You loot 1,234 Gold", nil, true)
expectCoins(english, "You loot 3 Silver, 8 Shells", nil, true)
expectCoins(english, "You loot some coins", nil, true)

-- Grammar codes, with the words in their place and as they are.
expectCoins(russian, "Ваша добыча: 1 золотая, 1 серебряная, 1 медная монета.", 10101)
expectCoins(russian, "Ваша добыча: 2 золотые, 2 серебряные, 2 медные монеты.", 20202)
expectShare(russian, "Ваша доля добычи: 5 золотых, 5 серебряных, 5 медных монет.", 50505)
expectCoins(russian, RUSSIAN.YOU_LOOT_MONEY:format(
  RUSSIAN.GOLD_AMOUNT:format(1) .. ", " .. RUSSIAN.SILVER_AMOUNT:format(3) .. ", " .. RUSSIAN.COPPER_AMOUNT:format(8)
), 10308)
for _, ending in ipairs({ "을", "를", "|1을;를;" }) do
  expectShare(korean, "자신의 몫으로 3 실버, 8 코퍼" .. ending .. " 분배받았습니다.", 308)
end

expectEqual("only coins in Korean", korean.onlyCoins, true)
expectEqual("only coins in English", english.onlyCoins, false)

print("gold_session_test: ok")
