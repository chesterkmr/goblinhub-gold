-- Run from the repo root: luajit tests/gold_shares_test.lua
-- Loads GoldShares.lua with Sessions.lua and GoldSession.lua, the way the game does, and checks what each item and each
-- rarity has brought in a session, what is known of a saved one, also of one from an older version, what a login makes
-- of damaged sums, what the history keeps, and above all that no amount, no line and no entry depends on any of it.
-- Then which pieces the bar has, how wide each is, and the items of a list at one. Also prints how large it gets in the
-- saved file.

local standIns = dofile("tests/own_frames.lua")

local function loadFiles(ns, environment)
  for _, file in ipairs({ "Shared/Sessions.lua", "GoldSession.lua", "GoldShares.lua" }) do
    setfenv(assert(loadfile(file)), environment or _G)("GoldStacks", ns)
  end
  return ns
end
local ns = loadFiles({})

local SILVER, GOLD = 100, 10000
local START = 1000000 -- any time
local LOOTED_AT = 1700000300 -- the same, in seconds since 1970
local FINISHED_AT = 1700090000

local function expectEqual(name, actual, expected)
  assert(actual == expected, ("%s: expected %s, got %s"):format(name, tostring(expected), tostring(actual)))
end

-- What the game writes to the disk and reads again: other tables with the same values.
local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, member in pairs(value) do result[key] = copy(member) end
  return result
end

local seed = 20270101
local function random(limit) -- from 1 to limit, and the same on every computer
  seed = seed * 16807 % 2147483647
  return seed % limit + 1
end

-- The part of a link that the game makes a tooltip from, as recorded in the client, and the whole link
local function getPart(number, level) return ("item:%d::::::::%d:1491:::::::::"):format(number, level or 14) end
local function toLink(part) return "|cnIQ1:|H" .. part .. "|h[Some Item]|h|r" end

local CLOTH, SWORD, FANG, LETTER = getPart(2589), getPart(2488), getPart(7073), getPart(9999)

-- Loots an item whose price is there at once. Whatever else waits goes on waiting. quality: may be left out. second:
-- its second price, nil if it has none, false while these prices are off
local function loot(session, part, count, price, quality, second)
  local link = toLink(part)
  local function getPrice(asked)
    if asked == link then return price, quality, 0 end
  end
  ns.addItem(session, link, count, LOOTED_AT)
  ns.countWaiting(session, getPrice, function()
    return second or nil, second == false
  end)
end

-- items, rarities: as listFields writes them
local function expectSums(name, sums, items, rarities)
  expectEqual(name .. ", its items", standIns.listFields(sums.itemSums), items)
  expectEqual(name .. ", its rarities", standIns.listFields(sums.raritySums), rarities)
end

-- What a find adds to its item and to its rarity

do -- finds of three qualities
  local session = ns.startSession(START)
  expectSums("a new session", session, "", "")
  ns.addCoins(session, 1 * GOLD, false, LOOTED_AT)
  loot(session, FANG, 4, 5 * SILVER, 0)
  loot(session, CLOTH, 10, 3 * SILVER, 1)
  loot(session, SWORD, 1, 50 * SILVER, 2)
  expectSums("finds of three qualities", session, "item:2488 2 5000 0 1, item:2589 1 3000 0 10, item:7073 0 2000 0 4",
    "0 2000, 1 3000, 2 5000")
  expectEqual("finds of three qualities, Total", session.coins + session.items, 2 * GOLD)
  loot(session, LETTER, 3, 0, 2)
  expectSums("one that no vendor buys", session,
    "item:2488 2 5000 0 1, item:2589 1 3000 0 10, item:7073 0 2000 0 4, item:9999 2 0 0 3", "0 2000, 1 3000, 2 5000")
end

-- What tells an item from others. Each case: the part of its link, and what is left of it
for _, case in ipairs({
  { "item:2589::::::::14:1491:::::::::", "item:2589" },
  { "item:2589::::::::15:1491:::::::::", "item:2589" }, -- a new level
  { "item:2589::::::::14:71:::::::::", "item:2589" }, -- another specialization
  { "item:2589:::::::1234567:14:1491::5:::::::", "item:2589" }, -- a single piece, and where it dropped
  { "item:2589", "item:2589" }, { "item:2589::", "item:2589" }, -- links without all their fields
  { "item:2589::::::::14", "item:2589" },
  { "item:6460::::::::14:1491:::2:1676:1677:::::", "item:6460::::::::::::2:1676:1677" }, -- "of the Bear"
  { "item:6460::::::::14:1491:::2:1676:1689:::::", "item:6460::::::::::::2:1676:1689" }, -- "of the Eagle"
  { "item:6460::::::-85::14:1491:::::::::", "item:6460::::::-85" }, -- the same as older clients write it
  { "item:6460:803:::::::14:1491:::::::::", "item:6460:803" }, -- with an enchantment
  { "item:6460::::::::14:1491:64::::::::", "item:6460::::::::::64" },
  { "item:2589::::::::14:1491::::::::: of the Owl", "item:2589:::::::::::::::::: of the Owl" },
  { "an old map", "an old map" }, { "battlepet:868:1:::::::14:", "battlepet:868:1:::::::14:" },
  { "", "" }, { "item:", "item" }, { "item", "item" },
}) do
  local part, item = unpack(case)
  local session = ns.startSession(START)
  loot(session, part, 2, 7, 1)
  expectSums("the item of " .. part, session, item .. " 1 14 0 2", "1 14")
end
do -- a link that has no part for the tooltip
  local session = ns.startSession(START)
  ns.addItem(session, "an old map", 1, LOOTED_AT)
  ns.countWaiting(session, function() return 25, 1 end)
  expectSums("a link without its part", session, "an old map 1 25 0 1", "1 25")
end

do -- the character gets another level between two finds
  local session = ns.startSession(START)
  loot(session, getPart(2589, 14), 3, 13, 1)
  loot(session, getPart(2589, 15), 2, 13, 1)
  expectSums("found at two levels", session, "item:2589 1 65 0 5", "1 65")
end

do -- two belts of one number, "of the Bear" and "of the Eagle"
  local session = ns.startSession(START)
  for bonus = 1677, 1689, 12 do loot(session, ("item:6460::::::::14:1491:::2:1676:%d:::::"):format(bonus), 1, 90, 2) end
  expectSums("two belts", session,
    "item:6460::::::::::::2:1676:1677 2 90 0 1, item:6460::::::::::::2:1676:1689 2 90 0 1", "2 180")
end

do -- the game tells the price only some time after the find
  local session, prices = ns.startSession(START), {}
  local function getPrice(link) return prices[link], prices[link] and 3 end
  ns.addItem(session, toLink(SWORD), 2, LOOTED_AT)
  ns.countWaiting(session, getPrice)
  expectSums("before its price", session, "", "")
  expectEqual("before its price, Items", session.items, 0)
  prices[toLink(SWORD)] = 400
  ns.countWaiting(session, getPrice)
  expectSums("with its price", session, "item:2488 3 800 0 2", "3 800")
  expectEqual("with its price, Items", session.items, 800)
  ns.countWaiting(session, getPrice)
  expectSums("counted once", session, "item:2488 3 800 0 2", "3 800")
end

do -- the second prices are switched on later
  local session = ns.startSession(START)
  loot(session, CLOTH, 10, 1 * SILVER, 1, false)
  loot(session, CLOTH, 10, 1 * SILVER, 1, 5 * SILVER)
  expectSums("second prices later", session, "item:2589 1 2000 4000 20", "1 2000") -- 60 silver by them
  expectEqual("second prices later, all of it", ns.getSecondSum(session), 60 * SILVER)
  loot(session, CLOTH, 1, 1 * SILVER, 1) -- they are on, but it has none
  loot(session, SWORD, 2, 8 * SILVER, 2, 5 * SILVER) -- less than at a vendor
  expectSums("without one, and less", session, "item:2488 2 1600 -600 2, item:2589 1 2100 4000 21", "1 2100, 2 1600")
  loot(session, LETTER, 2, 0, 1, 30 * SILVER) -- only by the second price
  loot(session, LETTER, 1, 0, 1, 1e300) -- beyond all bounds, so it has none
  expectEqual("no vendor buys it", session.itemSums["item:9999"], "1 0 6000 3")
end

-- What is no quality, and then one that is, for the same item and for another one
for index = 1, 11 do
  local quality = ({ nil, 42, -1, 1.5, 9, math.huge, -math.huge, 0 / 0, "text", {}, true })[index]
  local name = "a quality that is none, case " .. index
  local session = ns.startSession(START)
  loot(session, CLOTH, 2, 13, quality)
  expectSums(name, session, "item:2589 ? 26 0 2", "")
  loot(session, SWORD, 1, 400, 2)
  expectSums(name .. ", another item", session, "item:2488 2 400 0 1, item:2589 ? 26 0 2", "2 400")
  loot(session, CLOTH, 1, 13, 1)
  expectSums(name .. ", then a known one", session, "item:2488 2 400 0 1, item:2589 1 39 0 3", "1 39, 2 400")
  loot(session, CLOTH, 1, 13, quality)
  expectSums(name .. ", then none again", session, "item:2488 2 400 0 1, item:2589 1 52 0 4", "1 52, 2 400")
  loot(session, CLOTH, 1, 13, 4) -- the one from before counts
  expectSums(name .. ", then another one", session, "item:2488 2 400 0 1, item:2589 1 65 0 5", "1 65, 2 400")
end
for quality = 0, 8 do
  local session = ns.startSession(START)
  loot(session, CLOTH, 1, 13, quality)
  expectSums("quality " .. quality, session, ("item:2589 %d 13 0 1"):format(quality), quality .. " 13")
end

do -- large amounts are written in full
  local session = ns.startSession(START)
  for _ = 1, 3 do loot(session, CLOTH, 20, 123456789012345, 1) end
  expectSums("large amounts", session, "item:2589 1 7407407340740700 0 60", "1 7.4074073407407e+15")
  loot(session, CLOTH, 1, 1, 1)
  expectEqual("large amounts, 1 copper more", session.itemSums["item:2589"], "1 7407407340740701 0 61")
end

-- What is known of a saved session

-- Nothing in the entry may change, and no table in what is returned may be one of its own.
-- expected: { coins, items, whether there is a share, items and rarities as for expectSums, nil for no items }, or nil
-- if only the total is known
local function expectRead(name, amounts, expected)
  local before = standIns.describe(amounts)
  local read = ns.readLoot(amounts)
  expectEqual(name .. ", what was read from", standIns.describe(amounts), before)
  if not expected then return expectEqual(name, read, nil) end
  assert(read, name .. ": only the total is known")
  local coins, items, hasShare, itemSums, raritySums = unpack(expected, 1, 5)
  expectEqual(name, ("%s coins, %s items, share %s"):format(read.coins, read.items, tostring(read.hasShare)),
    ("%s coins, %s items, share %s"):format(coins, items, tostring(hasShare)))
  expectEqual(name .. ", its items", read.itemSums and standIns.listFields(read.itemSums), itemSums)
  expectEqual(name .. ", its rarities", standIns.listFields(read.raritySums), raritySums)
  assert(read.raritySums ~= amounts.raritySums and (not itemSums or read.itemSums ~= amounts.itemSums),
    name .. ": a table of the entry was handed out")
end

-- 2 gold in coins, 4 fangs, 10 cloth and a sword. By the second prices the cloth is worth more, and the sword less.
local function newLoot(isShare)
  local session = ns.startSession(START, 1700000000, "Westfall")
  ns.addCoins(session, 2 * GOLD, isShare, LOOTED_AT)
  loot(session, FANG, 4, 5 * SILVER, 0, 7 * SILVER)
  loot(session, CLOTH, 10, 3 * SILVER, 1, 4 * SILVER)
  loot(session, SWORD, 1, 50 * SILVER, 2, 40 * SILVER)
  return session
end
local NEW_ITEMS = "item:2488 2 5000 -1000 1, item:2589 1 3000 1000 10, item:7073 0 2000 800 4"
local NEW_RARITIES = "0 2000, 1 3000, 2 5000"
local OLD_ITEMS = NEW_ITEMS:gsub("(item:%d+) %d", "%1 ?") -- the same without the rarities

local function toEntry(session)
  local entry, reason = ns.toEntry(session, START + 1800, FINISHED_AT, "Anna", false, false)
  assert(entry, reason)
  ns.moveLines(entry, session)
  return entry
end

-- Takes out of a session or an entry what v0.2.0-alpha does not know.
local function makeOld(saved)
  saved.itemSums, saved.raritySums = nil, nil
  if saved.copper then saved.coins, saved.hasShare = nil, nil end
  return saved
end

for _, isShare in ipairs({ false, true }) do
  local at = isShare and ", with a share" or ""
  local entry = toEntry(newLoot(isShare))
  local known = { 20000, 10000, isShare or nil, NEW_ITEMS, NEW_RARITIES }
  expectRead("a session of this version" .. at, newLoot(isShare), known)
  expectRead("an entry of this version" .. at, entry, known)
  entry.lines = nil
  expectRead("without its lines" .. at, entry, known)
  entry.itemSums = nil
  known[4] = nil
  expectRead("without its items" .. at, entry, known)
  entry.raritySums = nil
  known[5] = ""
  expectRead("without its rarities" .. at, entry, known)
  expectRead("with every find in a line" .. at, makeOld(toEntry(newLoot(isShare))),
    { 20000, 10000, isShare or nil, OLD_ITEMS, "" })
end

-- An entry of v0.2.0-alpha with this list. more: what its total is above the sum of the lines
local function newOld(lines, sum, fields)
  local entry = { startedAt = 1700000000, seconds = 1800, character = "Anna", copper = sum, lines = lines }
  for key, value in pairs(fields or {}) do entry[key] = value end
  return entry
end
local function newLines(count, makeLine)
  local lines = {}
  for index = 1, count do lines[index] = makeLine and makeLine(index) or LOOTED_AT + index .. " 1" end
  return lines
end

do -- 300 lines: coins in every third one, else one of 20 items
  local lines, coins, items, sums = {}, 0, 0, {}
  for index = 1, 300 do
    if index % 3 == 0 then
      coins = coins + index
      lines[index] = ("%d %d"):format(LOOTED_AT + index, index)
    else
      local number = index % 20
      local sum = sums[number] or { 0, 0 }
      sums[number] = { sum[1] + index * 2, sum[2] + 2 }
      items = items + index * 2
      lines[index] = ("%d %d - 2 %s"):format(LOOTED_AT + index, index * 2, getPart(number, index % 7))
    end
  end
  local expected = {}
  for number, sum in pairs(sums) do expected["item:" .. number] = ("? %d 0 %d"):format(sum[1], sum[2]) end
  expectRead("300 lines", newOld(lines, coins + items), { coins, items, nil, standIns.listFields(expected), "" })
end

expectRead("exactly 1,000 lines", newOld(newLines(1000), 1000), { 1000, 0, nil, "", "" })
do -- one more
  local session = ns.startSession(START)
  for _ = 1, 1001 do ns.addCoins(session, 1, false, LOOTED_AT) end
  session.activeSeconds, session.runningSince = 1800, nil
  local entry = makeOld(toEntry(session))
  expectEqual("1,001 finds, how many lines are left", #entry.lines, 1000)
  expectRead("1,001 finds", entry)
  entry.copper = 1000
  expectRead("1,001 finds, although the sum fits", entry)
end

do
  local LINE = ("%d 126 - 2 %s"):format(LOOTED_AT, CLOTH)
  local COINS, SHARE = LOOTED_AT .. " 200", LOOTED_AT .. " 50 s"
  local WAITING = ("%d ? - 1 %s"):format(LOOTED_AT, SWORD)
  local ITEM = "item:2589 ? 126 0 2"
  for name, case in pairs({ -- the lines, the total, and what is known
    ["as it should be"] = { { COINS, LINE }, 326, { 200, 126, nil, ITEM, "" } },
    ["with a share"] = { { COINS, SHARE, LINE, COINS }, 576, { 450, 126, true, ITEM, "" } },
    ["with one that waits"] = { { COINS, WAITING, LINE }, 326, { 200, 126, nil, ITEM, "" } },
    ["only one that waits"] = { { WAITING }, 0, { 0, 0, nil, "", "" } },
    ["only coins"] = { { COINS, COINS }, 400, { 400, 0, nil, "", "" } },
    ["only a share"] = { { SHARE }, 50, { 50, 0, true, "", "" } },
    ["only a letter without a price"] = { { LOOTED_AT .. " 0 - 3 letter" }, 0, { 0, 0, nil, "letter ? 0 0 3", "" } },
    ["with second prices"] = { { LOOTED_AT .. " 126 480 2 item:1", LOOTED_AT .. " 63 20 1 item:1" }, 189,
      { 0, 189, nil, "item:1 ? 189 311 3", "" } },
    ["1 copper too much"] = { { COINS, LINE }, 325 }, ["1 copper too little"] = { { COINS, LINE }, 327 },
    ["one that cannot be read"] = { { COINS, "text", LINE }, 326 },
    ["one that is no text"] = { { COINS, 5, LINE }, 326 }, ["a hole"] = { { COINS, nil, LINE }, 326 },
    ["one without a place"] = { { COINS, LINE, size = LINE }, 326 },
    ["no lines"] = { nil, 326 }, ["no list"] = { 5, 326 }, ["a text in place of the list"] = { COINS, 200 },
    ["an empty list"] = { {}, 326 },
  }) do
    expectRead("a list " .. name, newOld(case[1], case[2]), case[3])
    expectRead("a cut list " .. name, newOld(case[1], case[2], { isCut = true }))
  end
  expectRead("a deleted list", newOld(nil, 326, { isDropped = true }))
end

-- What each amount of an entry may be after damage. Every one is read, and never above the total.
local NO_AMOUNTS = { "text", "5", {}, true, -1, math.huge, -math.huge, 0 / 0 }
for index, damaged in ipairs(NO_AMOUNTS) do
  local name = "damage " .. index
  local entry = toEntry(newLoot())
  entry.coins = copy(damaged)
  expectRead(name .. ", the coins", entry, { 20000, 10000, nil, OLD_ITEMS, "" }) -- from the lines
  entry.lines = nil
  expectRead(name .. ", the coins, without lines", entry)
  entry = toEntry(newLoot())
  entry.hasShare = copy(damaged)
  expectRead(name .. ", the share", entry, { 20000, 10000, damaged == true or nil, NEW_ITEMS, NEW_RARITIES })

  for _, hasItems in ipairs({ true, false }) do -- with its items the sums of the rarities do not matter
    entry = toEntry(newLoot())
    if not hasItems then entry.itemSums = nil end
    entry.raritySums[1] = copy(damaged)
    expectRead(name .. ", a rarity" .. (hasItems and ", with items" or ""), entry,
      { 20000, 10000, nil, hasItems and NEW_ITEMS or nil, hasItems and NEW_RARITIES or "0 2000, 2 5000" })
    entry.raritySums = copy(damaged)
    expectRead(name .. ", the rarities" .. (hasItems and ", with items" or ""), entry,
      { 20000, 10000, nil, hasItems and NEW_ITEMS or nil,
        hasItems and NEW_RARITIES or "" })
  end
  entry = toEntry(newLoot())
  entry.itemSums["item:2589"] = copy(damaged)
  expectRead(name .. ", an item", entry,
    { 20000, 10000, nil, "item:2488 2 5000 -1000 1, item:7073 0 2000 800 4", "0 2000, 2 5000" })
  if type(damaged) ~= "table" then
    entry.itemSums = damaged
    expectRead(name .. ", the items", entry, { 20000, 10000, nil, nil, NEW_RARITIES })
  end
end
do
  local entry = toEntry(newLoot())
  entry.coins = 30001
  expectRead("more coins than the total", entry, { 20000, 10000, nil, OLD_ITEMS, "" })
  entry = toEntry(newLoot())
  entry.raritySums = { [0] = 1, [2] = 10000 } -- 1 copper more than all items
  expectRead("more rarities than items, which are there", entry, { 20000, 10000, nil, NEW_ITEMS, NEW_RARITIES })
  entry.itemSums = nil
  expectRead("more rarities than items", entry, { 20000, 10000, nil, nil, "" })
  entry.raritySums = { [0] = 0, [2] = 10000, [9] = 5, [42] = 5, [-1] = 5, [1.5] = 5, text = 5 }
  expectRead("rarities that do not exist", entry, { 20000, 10000, nil, nil, "0 0, 2 10000" })
  entry = toEntry(newLoot())
  entry.itemSums["item:1"] = "3 1 0 1"
  expectRead("more items than there can be", entry, { 20000, 10000, nil, "", "" })
end

-- Texts of an item that cannot be read, and some that can. Each case: the text, and what is left of it
local DIGITS = ("9"):rep(400) -- more than any number can be
for index, case in ipairs({
  { "" }, { " " }, { "text" }, { "1" }, { "1 10" }, { "1 10 0" }, { "1 10 0 1 " }, { " 1 10 0 1" }, { "1  10 0 1" },
  { "1 -10 0 1" }, { "1 10 0 -1" }, { "1 1.5 0 1" }, { "1 1e5 0 1" }, { "1 x 0 1" }, { "1 10 x 1" }, { "1 10 0 x" },
  { "1 inf 0 1" }, { "1 nan 0 1" }, { "1 10 inf 1" }, { "1 10 0 1 1" }, { "1 10 -11 1" },
  { "1 " .. DIGITS .. " 0 1" }, { "1 10 " .. DIGITS .. " 1" }, { "1 10 -" .. DIGITS .. " 1" },
  { "1 10 0 " .. DIGITS }, { "1 " .. DIGITS .. " -" .. DIGITS .. " 1" },
  { "1 10 0 1", "1 10 0 1" }, { "1 10 -10 1", "1 10 -10 1" }, { "? 10 5 1", "? 10 5 1" },
  { "42 10 0 1", "? 10 0 1" }, { "-1 10 0 1", "? 10 0 1" }, { "1.5 10 0 1", "? 10 0 1" }, { "x 10 0 1", "? 10 0 1" },
  { "nan 10 0 1", "? 10 0 1" }, { DIGITS .. " 10 0 1", "? 10 0 1" },
}) do
  local text, left = unpack(case, 1, 2)
  local name = ("a text of an item, case %d"):format(index)
  local entry = newOld(nil, 510, { coins = 0, itemSums = { a = text, b = "2 500 0 1" } })
  local quality = left and left:match("^%d")
  expectRead(name, entry, { 0, 510, nil, (left and "a " .. left .. ", " or "") .. "b 2 500 0 1",
    (quality and quality .. " 10, " or "") .. "2 500" })
end

-- A session after a login

local function listAmounts(session)
  return ("%s seconds, %s coins, %s items, more %s, waiting %s, lines %s, cut %s, share %s"):format(
    session.activeSeconds, session.coins, session.items, tostring(session.secondMore),
    standIns.listFields(session.waiting), table.concat(session.lines, "\n"), tostring(session.isCut),
    tostring(session.hasShare))
end

-- change(saved): what has become of the saved session. May be left out.
-- Afterwards the amounts and the lines have to be what they are without the sums, and the sums have to fit them. Then
-- it goes on: what is looted counts, and it is saved.
local function login(name, session, change)
  local saved = copy(session)
  if change then change(saved) end
  local plain = copy(saved)
  plain.itemSums, plain.raritySums = nil, nil
  ns.reopenSession(saved, 5, false)
  ns.reopenLines(saved)
  ns.reopenSums(saved)
  ns.reopenSession(plain, 5, false)
  ns.reopenLines(plain)
  expectEqual(name .. ", amounts and lines", listAmounts(saved), listAmounts(plain))

  local known, all = 0, 0
  for _, copper in pairs(saved.raritySums) do known = known + copper end
  for _, text in pairs(saved.itemSums) do
    local quality, vendor = text:match("^(%S) (%d+) %-?%d+ %d+$")
    all = all + vendor
    if quality ~= "?" then known = known - vendor end
  end
  expectEqual(name .. ", rarities less the items that have one", known, 0)
  assert(all <= saved.items, name .. ": more than all items")

  local after = copy(saved)
  ns.resumeSession(after, 5)
  loot(after, SWORD, 2, 400, 2)
  ns.addCoins(after, 100, false, LOOTED_AT)
  expectEqual(name .. ", it goes on", after.coins + after.items, saved.coins + saved.items + 900)
  local function getVendor(sums) return tonumber((sums["item:2488"] or "? 0"):match("^%S (%d+)")) end
  expectEqual(name .. ", it goes on, its item", getVendor(after.itemSums) - getVendor(saved.itemSums), 800)
  after.activeSeconds = 1800
  local read = ns.readLoot(toEntry(after))
  expectEqual(name .. ", saved", read.coins + read.items, saved.coins + saved.items + 900)
  return saved
end

do
  local session = login("a login", newLoot())
  expectSums("a login", session, NEW_ITEMS, NEW_RARITIES)
  expectSums("the next login", login("the next login", session), NEW_ITEMS, NEW_RARITIES)
end

do -- a session of v0.2.0-alpha with all its lines
  local session = login("with all its lines", newLoot(true), makeOld)
  expectSums("with all its lines", session, OLD_ITEMS, "")
  expectSums("with all its lines, the next login", login("with all its lines, the next login", session), OLD_ITEMS, "")
  loot(session, getPart(2589, 20), 1, 3 * SILVER, 1)
  expectSums("with all its lines, looted again", session, (OLD_ITEMS:gsub("item:2589 %? 3000 1000 10",
    "item:2589 1 3300 1000 11")), "1 3300")
end
do -- one that waits counts nothing until its price comes
  local session = newLoot()
  ns.addItem(session, toLink(LETTER), 1, LOOTED_AT)
  session = login("complete lines and one that waits", session, makeOld)
  expectSums("complete lines and one that waits", session, OLD_ITEMS, "")
  ns.countWaiting(session, function() return 70, 3 end)
  expectSums("its price", session, OLD_ITEMS .. ", item:9999 3 70 0 1", "3 70")
end
for name, change in pairs({ -- not every find can be read from the lines
  ["a lost line"] = function(saved) table.remove(saved.lines, 2) end,
  ["a lost line of coins"] = function(saved) table.remove(saved.lines, 1) end,
  ["a line that cannot be read"] = function(saved) saved.lines[3] = "text" end,
  ["a cut list"] = function(saved) saved.isCut = true end,
  ["no list"] = function(saved) saved.lines = nil end,
  ["one line too many"] = function(saved) table.insert(saved.lines, saved.lines[4]) end,
}) do
  local session = login(name, newLoot(), function(saved) change(makeOld(saved)) end)
  expectSums(name, session, "", "")
  loot(session, SWORD, 1, 50 * SILVER, 2)
  expectSums(name .. ", a green item", session, "item:2488 2 5000 0 1", "2 5000")
  expectSums(name .. ", a green item and a login", login(name .. ", a green item and a login", session),
    "item:2488 2 5000 0 1", "2 5000")
end

-- An older version goes on with a session of this one: it counts and writes lines, and leaves the sums as they are.
local function playOlder(session, act)
  local addItemSum = ns.addItemSum
  ns.addItemSum = function() end
  act(session)
  ns.addItemSum = addItemSum
  return session
end
local function lootForAnHour(session)
  loot(session, getPart(2589, 15), 5, 3 * SILVER, 1, false)
  loot(session, getPart(4306), 2, 63, 1, 80)
  ns.addCoins(session, 77, true, LOOTED_AT)
  loot(session, LETTER, 3, 0, 1)
end
do
  local session = login("an hour with the version before", playOlder(newLoot(), lootForAnHour))
  expectSums("an hour with the version before", session, "item:2488 2 5000 -1000 1, item:2589 1 4500 1000 15, "
    .. "item:4306 ? 126 34 2, item:7073 0 2000 800 4, item:9999 ? 0 0 3", "0 2000, 1 4500, 2 5000")
  -- No vendor buys the letter, so no amount tells of it.
  session = login("only a letter in between", playOlder(newLoot(), function(old) loot(old, LETTER, 1, 0, 1) end))
  expectSums("only a letter in between", session, NEW_ITEMS .. ", item:9999 ? 0 0 1", NEW_RARITIES)
  -- Its list is not complete: what was known stays, and the rest has no rarity.
  session = login("an hour with the version before, a cut list", playOlder(newLoot(), lootForAnHour),
    function(saved) saved.isCut = true end)
  expectSums("an hour with the version before, a cut list", session, NEW_ITEMS, NEW_RARITIES)
  expectEqual("an hour with the version before, a cut list, Items", session.items, 11626)
end

-- What damage in the sums costs: with complete lines only the rarity, and without them only what is damaged.
-- Each case: what changes the sums, the items and the rarities with complete lines, and those without
local WITHOUT_CLOTH = "item:2488 2 5000 -1000 1, item:7073 0 2000 800 4"
local CLOTH_UNKNOWN = NEW_ITEMS:gsub("item:2589 1", "item:2589 ?")
local function setCloth(text) return function(saved) saved.itemSums["item:2589"] = text end end
local CASES = {
  ["no table"] = { function(saved) saved.itemSums, saved.raritySums = nil, nil end, OLD_ITEMS, "", "", "" },
  ["an empty table"] = { function(saved) saved.itemSums = {} end, OLD_ITEMS, "", "", "" },
  ["no rarities"] = { function(saved) saved.raritySums = nil end, NEW_ITEMS, NEW_RARITIES, NEW_ITEMS, NEW_RARITIES },
  ["rarities that are too much"] = { function(saved) saved.raritySums = { 5e9, [42] = 1, text = {} } end,
    NEW_ITEMS, NEW_RARITIES, NEW_ITEMS, NEW_RARITIES },
  ["a 42nd rarity"] = { setCloth("42 3000 1000 10"), CLOTH_UNKNOWN, "0 2000, 2 5000", CLOTH_UNKNOWN, "0 2000, 2 5000" },
  ["an item is gone"] = { setCloth(nil), CLOTH_UNKNOWN, "0 2000, 2 5000", WITHOUT_CLOTH, "0 2000, 2 5000" },
  ["an item below 0"] = { setCloth("1 -3000 0 10"), CLOTH_UNKNOWN, "0 2000, 2 5000", WITHOUT_CLOTH,
    "0 2000, 2 5000" },
  ["too much of an item"] = { setCloth("1 3001 1000 10"), NEW_ITEMS, NEW_RARITIES, "", "" },
  ["an item without an end"] = { setCloth("1 " .. DIGITS .. " 0 10"), CLOTH_UNKNOWN, "0 2000, 2 5000", WITHOUT_CLOTH,
    "0 2000, 2 5000" },
  ["an item with another name"] = { function(saved) saved.itemSums[5] = "1 7 0 1" end, NEW_ITEMS, NEW_RARITIES,
    NEW_ITEMS, NEW_RARITIES },
}
for index, damaged in ipairs(NO_AMOUNTS) do
  CASES["an item, damage " .. index] = { setCloth(damaged), CLOTH_UNKNOWN, "0 2000, 2 5000", WITHOUT_CLOTH,
    "0 2000, 2 5000" }
  CASES["a rarity, damage " .. index] = { function(saved) saved.raritySums[1] = damaged end, NEW_ITEMS, NEW_RARITIES,
    NEW_ITEMS, NEW_RARITIES }
  CASES["the rarities, damage " .. index] = { function(saved) saved.raritySums = damaged end, NEW_ITEMS, NEW_RARITIES,
    NEW_ITEMS, NEW_RARITIES }
  CASES["the items, damage " .. index] = { function(saved) saved.itemSums = damaged end, OLD_ITEMS, "", "", "" }
end
for name, case in pairs(CASES) do
  local change, items, rarities, leftItems, leftRarities = unpack(case, 1, 5)
  name = "damage in the sums, " .. name
  expectSums(name, login(name, newLoot(), change), items, rarities)
  for how, lose in pairs({
    ["a cut list"] = function(saved) saved.isCut = true end, ["no lines"] = function(saved) saved.lines = nil end,
  }) do
    local at = name .. ", " .. how
    expectSums(at, login(at, newLoot(), function(saved)
      change(saved)
      lose(saved)
    end), leftItems, leftRarities)
  end
end

do -- one of 30 items
  local session = ns.startSession(START)
  for number = 1, 30 do loot(session, getPart(number), 1, number, number % 5) end
  session = login("one of 30 items", session, function(saved)
    saved.itemSums["item:7"], saved.isCut = "damaged", true
  end)
  local count = 0
  for _ in pairs(session.itemSums) do count = count + 1 end
  expectEqual("one of 30 items, how many are left", count, 29)
  expectEqual("one of 30 items, its rarities", standIns.listFields(session.raritySums), "0 105, 1 81, 2 80, 3 93, 4 99")
end

do -- should reading the sums raise an error, the session goes on with empty ones
  local session, readLine = copy(newLoot()), ns.readLine
  ns.reopenLines(session)
  ns.readLine = function() error("broken by the test") end
  expectEqual("an error while reading the sums", pcall(ns.reopenSums, session), false)
  ns.readLine = readLine
  expectSums("an error while reading the sums", session, "", "")
  loot(session, CLOTH, 1, 300, 1)
  expectSums("after an error while reading the sums", session, "item:2589 1 300 0 1", "1 300")
  expectEqual("after an error while reading the sums, Items", session.items, 10300)
end

-- What the history keeps

do
  local session = newLoot(true)
  local itemSums, raritySums = session.itemSums, session.raritySums
  local entry = ns.toEntry(session, START + 1800, FINISHED_AT, "Anna", false, false)
  expectEqual("an entry, its coins", entry.coins, 20000)
  expectEqual("an entry, its share", entry.hasShare, true)
  expectEqual("an entry, its rarities", entry.raritySums, raritySums)
  expectEqual("an entry, its items", entry.itemSums, nil)
  ns.moveLines(entry, session)
  expectEqual("an entry with its items", entry.itemSums, itemSums)
  expectSums("an entry", entry, NEW_ITEMS, NEW_RARITIES)

  session = newLoot()
  session.itemSums, session.raritySums = nil, nil -- whatever has happened to them
  entry = toEntry(session)
  expectEqual("an entry of a session without sums", entry.copper, 30000)
  expectRead("an entry of a session without sums", entry, { 20000, 10000, nil, nil, "" })
end

-- An entry that was started at this time. Every one has sums, lines only those after another 80.
local function newEntry(startedAt)
  return {
    startedAt = startedAt, seconds = 60 + startedAt, character = "Anna", copper = startedAt * 7, coins = startedAt,
    hasShare = startedAt % 2 == 0 or nil, raritySums = { [startedAt % 6] = startedAt * 6 },
    itemSums = { ["item:" .. startedAt] = ("%d %d 0 1"):format(startedAt % 6, startedAt * 6) },
    lines = startedAt > 80 and { LOOTED_AT .. " " .. startedAt } or nil,
  }
end

-- Saves an entry as Reset does. Nothing but lines and items may go. Returns the starts of those that have items.
local function save(name, history, entry)
  ns.addEntry(history, entry)
  local before = copy(history)
  ns.limitLists(history, entry)
  local listed, lineCount = {}, 0
  for place, saved in ipairs(history) do
    local at = ("%s, started at %d"):format(name, saved.startedAt)
    if saved.itemSums then
      table.insert(listed, saved.startedAt)
      expectEqual(at .. ", its items", standIns.describe(saved.itemSums), standIns.describe(before[place].itemSums))
    end
    if saved.lines then lineCount = lineCount + 1 end
    local is, was = copy(saved), before[place]
    is.itemSums, is.lines, is.isDropped = nil, nil, nil
    was.itemSums, was.lines, was.isDropped = nil, nil, nil
    expectEqual(at .. ", everything else", standIns.describe(is), standIns.describe(was))
    expectEqual(at .. ", its amount", ns.readLoot(saved).items, saved.startedAt * 6)
    expectEqual(at .. ", its rarity", ns.readLoot(saved).raritySums[saved.startedAt % 6], saved.startedAt * 6)
  end
  assert(lineCount <= 20, name .. ": too many have lines")
  return listed
end

local function newHistory(from)
  local history = {}
  for startedAt = from, 1, -1 do table.insert(history, newEntry(startedAt)) end
  return history
end
local function expectListed(name, listed, count, first, last)
  expectEqual(name .. ", which have items", ("%d, %d to %d"):format(#listed, listed[1], listed[#listed]),
    ("%d, %d to %d"):format(count, first, last))
end

expectListed("the 100th session", save("the 100th session", newHistory(99), newEntry(100)), 100, 100, 1)
do
  local history = newHistory(100)
  expectListed("one more than 100", save("one more than 100", history, newEntry(101)), 100, 101, 2)
  expectEqual("one more than 100, the oldest one", history[101].itemSums, nil)
  expectListed("the 102nd session", save("the 102nd session", history, newEntry(102)), 100, 102, 3)
end
do -- begun long ago, and saved today
  local entry = newEntry(0)
  local listed = save("an old one is saved", newHistory(100), entry)
  expectListed("an old one is saved", listed, 100, 100, 0)
  assert(entry.itemSums, "an old one is saved: it has no items")
  expectEqual("an old one is saved, the one before it", listed[99], 2)
end
do -- a file changed by hand, in which every other entry has no items
  local history = newHistory(130)
  for place = 2, 130, 2 do history[place].itemSums = nil end
  table.insert(history, 3, 5)
  table.insert(history, 5, "text")
  ns.limitLists(history, history[1])
  local count = 0
  for _, entry in ipairs(history) do count = count + (type(entry) == "table" and entry.itemSums and 1 or 0) end
  expectEqual("with entries that have none, how many have items", count, 65)
  expectEqual("with entries that are no table", #history, 132)
end

-- The amounts never go by the sums

do -- adding to the sums raises an error
  local addItemSum = ns.addItemSum
  local broken, whole = newLoot(), newLoot()
  ns.addItemSum = function() error("broken by the test") end
  for _, part in ipairs({ CLOTH, LETTER }) do ns.addItem(broken, toLink(part), 2, LOOTED_AT) end
  expectEqual("an error in the sums", pcall(ns.countWaiting, broken, function() return 45, 1, 0 end), false)
  ns.addItemSum = addItemSum
  for _, part in ipairs({ CLOTH, LETTER }) do ns.addItem(whole, toLink(part), 2, LOOTED_AT) end
  ns.countWaiting(whole, function() return 45, 1, 0 end)
  expectEqual("an error in the sums, the session", listAmounts(broken), listAmounts(whole))
  expectSums("an error in the sums", broken, NEW_ITEMS, NEW_RARITIES)
  local read = ns.readLoot(toEntry(broken))
  expectEqual("an error in the sums, saved", read.items, 10180)
end

-- The same long random session twice. In one of them the sums are lost again and again, or damaged: nothing but the
-- sums may differ.
do
  local function newSession() return ns.startSession(START, 1700000000, "Westfall") end
  local function strip(saved)
    saved = copy(saved)
    saved.itemSums, saved.raritySums = nil, nil
    return standIns.describe(saved)
  end
  local losses = {
    function(session) session.itemSums = nil end, function(session) session.raritySums = nil end,
    function(session) session.itemSums, session.raritySums = nil, nil end,
    function(session) session.itemSums = {} end, function(session) session.raritySums = {} end,
    function(session) for item in pairs(session.itemSums or {}) do session.itemSums[item] = nil end end,
    function(session) for item in pairs(session.itemSums or {}) do session.itemSums[item] = "text" end end,
    function(session) for item in pairs(session.itemSums or {}) do session.itemSums[item] = item end end,
  }
  local both, now = { newSession(), newSession() }, START
  local prices, saves = {}, 0
  local function getPrice(link)
    local number = tonumber(link:match("item:(%d+)"))
    if prices[number] then return number % 5 == 0 and 0 or number * 37, number % 6, 0 end
  end
  local function getSecondPrice(link)
    local number = tonumber(link:match("item:(%d+)"))
    if number % 3 == 0 then return nil, true end
    return number % 3 == 1 and number * 50 or nil
  end
  for step = 1, 12000 do
    local act, number, count, copper = random(10), random(40), random(20), random(500)
    now = now + random(80) / 4
    if act == 1 then prices[number] = not prices[number] or nil end
    local isSaved = random(400) == 1
    local entries = {}
    for index, session in ipairs(both) do
      if act <= 4 then
        ns.addCoins(session, copper, count > 15, LOOTED_AT + step)
      elseif act <= 9 then
        ns.addItem(session, toLink(getPart(number, step % 3)), count, LOOTED_AT + step)
        ns.countWaiting(session, getPrice, getSecondPrice)
      elseif count <= 3 then -- a login
        ns.closeSession(session, now)
        session = copy(session)
        ns.reopenSession(session, now, true)
        ns.reopenLines(session)
        ns.reopenSums(session)
        ns.countWaiting(session, getPrice, getSecondPrice)
        both[index] = session
      end
      if isSaved then
        local entry = ns.toEntry(session, now, FINISHED_AT, "Anna", false, true)
        if entry then
          ns.moveLines(entry, session)
          entries[index] = entry
        end
        both[index] = ns.startSession(now, 1700000000 + step, "Westfall")
      end
    end
    if random(5) == 1 then losses[random(#losses)](both[2]) end
    if step % 20 == 0 or isSaved then
      expectEqual("with and without the sums, step " .. step, strip(both[2]), strip(both[1]))
    end
    expectEqual("with and without the sums, whether it is saved, step " .. step, entries[2] ~= nil, entries[1] ~= nil)
    if entries[1] then
      saves = saves + 1
      expectEqual("with and without the sums, the entry of step " .. step, strip(entries[2]), strip(entries[1]))
      local read = ns.readLoot(entries[2])
      expectEqual("with and without the sums, coins and items of step " .. step, read.coins .. " " .. read.items,
        entries[1].coins .. " " .. entries[1].copper - entries[1].coins)
    end
  end
  assert(saves > 15, "too few were saved: " .. saves)
end

-- What one more find costs

-- Loots one item in a session with so many kinds of items. Counts how often a sum is read and written, and whether
-- anything goes over all of them.
local function countWork(kinds)
  local walks = 0
  local environment = setmetatable({
    pairs = function(list)
      walks = walks + 1
      return pairs(list)
    end,
    next = function(list, key)
      walks = walks + 1
      return next(list, key)
    end,
  }, { __index = _G })
  local own = {}
  for _, file in ipairs({ "Shared/Sessions.lua", "GoldSession.lua" }) do assert(loadfile(file))("GoldStacks", own) end
  setfenv(assert(loadfile("GoldShares.lua")), environment)("GoldStacks", own)

  local session = own.startSession(START)
  for number = 1, kinds do
    own.addItem(session, toLink(getPart(number)), 1, LOOTED_AT)
    own.countWaiting(session, function() return number, number % 6 end)
  end
  local reads, writes = 0, 0
  for _, name in ipairs({ "itemSums", "raritySums" }) do
    local sums = session[name]
    session[name] = setmetatable({}, {
      __index = function(_, key)
        reads = reads + 1
        return sums[key]
      end,
      __newindex = function(_, key, value)
        writes = writes + 1
        sums[key] = value
      end,
    })
  end
  walks = 0
  own.addItem(session, toLink(getPart(1)), 1, LOOTED_AT)
  own.countWaiting(session, function() return 1, 1 end)
  return ("%d read, %d written, %d walks"):format(reads, writes, walks)
end
expectEqual("one loot with 1 kind of item", countWork(1), "2 read, 2 written, 0 walks") -- its item and its rarity
expectEqual("one loot with 500 kinds of items", countWork(500), "2 read, 2 written, 0 walks")

do -- and how long one takes with 500 of them
  local session = ns.startSession(START)
  for number = 1, 500 do loot(session, getPart(number), 1, number, number % 6) end
  local item = { link = toLink(getPart(77)), count = 1, price = 5, second = 9, quality = 1 }
  local milliseconds = standIns.measureTime(function() ns.addItemSum(session, item) end, 1000)
  assert(milliseconds < 0.1, ("one item takes %.3f ms"):format(milliseconds))
end

-- The pieces of the bar

-- amounts: what getPieces takes. expected: key and copper of each piece from the left
local function expectPieces(name, amounts, expected)
  local pieces = {}
  for index, piece in ipairs(ns.getPieces(amounts)) do pieces[index] = piece.key .. " " .. piece.copper end
  expectEqual(name .. ", its pieces", table.concat(pieces, ", "), expected)
end

do -- from a session and from its entry
  local session = ns.startSession(START)
  expectPieces("nothing counted yet", session, "")
  ns.addCoins(session, 300, false, LOOTED_AT)
  expectPieces("only coins", session, "coins 300")
  loot(session, SWORD, 1, 5000, 3)
  loot(session, FANG, 2, 20, 0)
  expectPieces("coins, a gray item and a blue one", session, "coins 300, 0 40, 3 5000")
  loot(session, LETTER, 1, 0, 2)
  expectPieces("and a letter without a price", session, "coins 300, 0 40, 3 5000")
  loot(session, CLOTH, 1, 100, 2, 10 * GOLD)
  expectPieces("by the vendor price", session, "coins 300, 0 40, 2 100, 3 5000")
  ns.addItem(session, toLink(getPart(4)), 1, LOOTED_AT)
  expectPieces("one that waits for its price", session, "coins 300, 0 40, 2 100, 3 5000")
  session.activeSeconds, session.runningSince = 100, nil
  expectPieces("the saved session", ns.readLoot(toEntry(session)), "coins 300, 0 40, 2 100, 3 5000")
end
expectPieces("all that there can be", { coins = 1, items = 50, raritySums = {
  [0] = 2, [1] = 3, [2] = 4, [3] = 5, [4] = 6, [5] = 7, [6] = 8, [7] = 9, [8] = 1,
} }, "coins 1, 0 2, 1 3, 2 4, 3 5, 4 6, 5 7, 6 8, 7 9, 8 1, unknown 5")
expectPieces("partly unknown", { coins = 0, items = 70, raritySums = { [1] = 30 } }, "1 30, unknown 40")
-- What a login can draw before it has looked at the sums. Nothing is lost, it is only striped.
for name, raritySums in pairs({
  ["nothing"] = false, ["a text"] = "x", ["too much"] = { [1] = 40, [2] = 31 }, ["below 0"] = { [1] = -1 },
  ["without end"] = { [4] = math.huge }, ["no number"] = { [0] = 0 / 0 }, ["a quality that is none"] = { [9] = 70 },
}) do
  expectPieces("damaged, " .. name, { coins = 5, items = 70, raritySums = raritySums or nil }, "coins 5, unknown 70")
end

-- The items of a list: those of one rarity, the most valuable first, then by the second value, then by the name or, as
-- long as nobody knows that, by the item itself. Each is asked for once.
do
  local known = ns.readLoot({ coins = 0, items = 2610, itemSums = {
    ["item:1"] = "2 300 0 3", ["item:2"] = "2 500 0 1", ["item:3"] = "2 300 -20 1", ["item:4"] = "2 300 50 7",
    ["item:5"] = "2 0 0 2", ["item:6"] = "2 0 90 1", ["item:7"] = "2 300 0 1", ["item:8"] = "2 300 0 1",
    ["item:9"] = "1 600 0 1", ["item:10"] = "? 10 0 1", ["item:11"] = "2 what is this",
  } })
  local NAMES, asked = { ["item:1"] = "Cloak", ["item:3"] = "Belt", ["item:7"] = "Apron" }, {}
  local function ask(item)
    asked[item] = (asked[item] or 0) + 1
    return NAMES[item], 2, "picture of " .. item
  end
  local lines = {}
  for index, line in ipairs(ns.listItems(known, 2, ask)) do
    lines[index] = ("%s %s %d %d %d"):format(line.item:match("%d+"), line.name or "-", line.vendor, line.second,
      line.count)
    expectEqual("the picture of a line", line.icon, "picture of " .. line.item)
    expectEqual("how often a line is asked for", asked[line.item], 1)
  end
  expectEqual("the items of a list", table.concat(lines, ", "), "2 - 500 500 1, 4 - 300 350 7, 7 Apron 300 300 1, "
    .. "1 Cloak 300 300 3, 8 - 300 300 1, 3 Belt 300 280 1, 6 - 0 90 1, 5 - 0 0 2")
  expectEqual("an item of another rarity", asked["item:9"], nil)
  expectEqual("the items of a rarity that is not there", #ns.listItems(known, 4, ask), 0)
end

-- The bar in English is 233 wide, and no piece of it is narrower than 12.
local function expectWidths(name, values, expected, width)
  width = width or 233
  local widths, sum = ns.getWidths(values, width, 12), 0
  expectEqual(name .. ", how many", #widths, #expected)
  for index, actual in ipairs(widths) do
    sum = sum + actual
    assert(math.abs(actual - expected[index]) < 1e-9, ("%s: piece %d is %.10f wide instead of %.10f"):format(name,
      index, actual, expected[index]))
  end
  if sum > 0 then assert(math.abs(sum - width) < 1e-9, name .. ": together they are " .. sum) end
end
expectWidths("5 to 3 to 2", { 5000, 3000, 2000 }, { 120, 72, 48 }, 240)
expectWidths("most of it in the last one", { 300, 200, 1500 }, { 34.95, 23.3, 174.75 })
expectWidths("1 copper beside 100 gold", { 100 * GOLD, 1 }, { 221, 12 })
expectWidths("seven pieces, six of them too narrow", { 1, 3, 2, 1, 50 * GOLD, 4, 1 }, { 12, 12, 12, 12, 161, 12, 12 })
expectWidths("eleven pieces", { 9, 1, 1, 1, 1, 1, 1, 1, 1, 1, 90000 }, { 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 113 })
-- 520 of 10,001 would be 12.1 wide. Only beside one that gets more than its part it has too little.
expectWidths("one that falls below 12 with another", { 520, 1, 9480 }, { 12, 12, 209 })
expectWidths("one piece alone", { 7 }, { 233 })
expectWidths("only zeros", { 0, 0 }, { 0, 0 })
expectWidths("a zero among others", { 0, 100, 300 }, { 0, 58.25, 174.75 })
expectWidths("no piece", {}, {})

for _ = 1, 5000 do
  local values = {}
  for index = 1, random(11) do values[index] = random(10 ^ random(9)) - (random(8) == 1 and 1 or 0) end
  local widths, sum, perCopper = ns.getWidths(values, 233, 12), 0, nil
  for index, width in ipairs(widths) do
    sum = sum + width
    assert(values[index] == 0 and width == 0 or values[index] > 0 and width >= 12, "a piece is too narrow")
    if width > 12 then -- what has more than the least goes by its value
      perCopper = perCopper or width / values[index]
      assert(math.abs(width / values[index] / perCopper - 1) < 1e-9, "two pieces that do not go by their value")
    end
  end
  assert(sum == 0 or math.abs(sum - 233) < 1e-9, "together they are " .. sum)
  for index, width in ipairs(widths) do
    if perCopper and width == 12 then assert(values[index] * perCopper < 12 + 1e-9, "a piece could be wider") end
  end
end

-- How large it gets. Not seen in the game: the items are made up, and a line of the saved file is taken to be a name
-- with its value, without a blank in front and with one byte at its end.
local function measureSaved(name, value)
  local key = type(name) == "number" and ("[%d]"):format(name) or ('["%s"]'):format(name)
  if type(value) ~= "table" then
    return #(key .. " = " .. (type(value) == "string" and ('"%s"'):format(value) or tostring(value)) .. ",\n")
  end
  local size = #(key .. " = {\n},\n")
  for field, member in pairs(value) do size = size + measureSaved(field, member) end
  return size
end
do
  local session = ns.startSession(START)
  for index = 1, 60 do
    local number = 1000 + random(20000)
    -- Every tenth one is "of the ...".
    local part = index % 10 == 0 and ("item:%d::::::::14:1491:::2:1676:%d:::::"):format(number, 1676 + index)
      or getPart(number)
    loot(session, part, random(40), random(900), random(4) - 1, random(3) > 1 and random(5000) or nil)
  end
  session.activeSeconds, session.runningSince = 1800, nil
  local entry = toEntry(session)
  local kept = measureSaved("coins", entry.coins) + measureSaved("raritySums", entry.raritySums)
  local items = measureSaved("itemSums", entry.itemSums)
  local all = (items + kept) / 1024
  print(("60 kinds of items: %.2f KB in the saved file, %.0f KB for 100 such sessions, and %.2f KB of each stay")
    :format(all, all * 100, kept / 1024))
end

print("gold_shares_test: ok")
