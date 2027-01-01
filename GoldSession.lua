-- Counts what a farming session brought in: its gold per hour, the items waiting for a price, and a list with one line
-- for each income. Also decides what the history keeps of it and which of its sessions is the best, shares out the bar
-- of the tracker, and reads the messages in which the game reports loot. Time and zones are counted in Sessions.lua.
-- Pure Lua: no WoW globals here. Time, zones, prices and the client's texts are passed in, so all of it can be tested
-- outside the game.
--
-- A session is one of Sessions.lua with { coins, items, waiting, isIncomplete, hasShare, lines, isCut, secondMore,
-- secondMissed, itemSums, raritySums }. Amounts are in copper.
--   waiting: [item link] = count, looted but not in items yet, because the price is still missing
--   isIncomplete: true once some loot could not be counted
--   hasShare: true once coins has a share of group coins, missing until then
--   lines: one text for each income, the oldest first and at most 1,000. Their place is their order, never the time,
--     because the clock of the game may go back. No amount ever comes from them.
--       "<time> <copper>": coins, with " s" at the end for a share of group coins
--       "<time> <vendor> <second> <count> <item>": an item
--     time: of the message, in seconds since 1970. vendor: copper for the whole count, "?" while the price is missing.
--     second: the same by the second price, "-" without one. item: what stands between "|H" and "|h" in the link, or
--     the whole link if it has no such part. It comes last, so it may hold anything.
--   isCut: true once a line went because there were more than 1,000, missing until then
--   secondMore: how much more the counted items bring by their second prices than at a vendor, below 0 if less, 0 if
--     none of them had such a price, and missing until one was counted while these prices were on. Only getSecondSum
--     makes a sum of it.
--   secondMissed: true once an item was counted without asking for its second price, missing until then
--   itemSums, raritySums: what each item and each rarity has brought. Only GoldShares.lua reads and writes them, and
--     says what they hold. No amount ever comes from them either.
--
-- An entry of the gold history is one of Sessions.lua with { copper, isIncomplete, secondMore, secondMissed, lines,
-- isCut, isDropped, coins, hasShare, raritySums, itemSums }.
--   secondMore: as above, but 0 in place of missing if the second prices were on at the end. So it is missing only if
--     they were off then and for every item.
--   secondMissed: as above, only beside secondMore
--   lines, isCut: as above, but lines is missing if there is none. Whoever shows the lines takes only what readLine
--     understands.
--   isDropped: true if its lines went because only 20 entries keep theirs
--   coins, hasShare, raritySums: as above. All three are missing in an entry of v0.2.0-alpha or older.
--   itemSums: as above, but only 100 entries keep theirs

local _, ns = ...

local SILVER, GOLD = 100, 10000 -- in copper
local MAX_LINES, MAX_LISTS = 1000, 20 -- of a session, and how many entries of the gold history keep their lines
local MAX_ITEM_LISTS = 100 -- how many of them keep the sums of their items
local MAX_DIGITS = 14 -- a longer number is not written in full by ".."
local MAX_TIME_DIGITS = 10 -- of the time in a line, up to the year 2286. From the year 3000 on there may be no date.
local WAITING, NO_SECOND = "?", "-" -- in a line, in place of a price
local MAX_PRICED_SUM = 1e12 -- 100,000,000 gold. A second price that would lift the sum above it counts as none.
-- Usual loot may lift the sum further, and only one above this counts as damaged. No higher, because a rate per hour is
-- exact only while 3,600 times the sum is below 2^53.
local MAX_SECOND_SUM = 2e12
-- The least a value above 0 gets of the bar, so that a tiny share can still be seen.
local MIN_SHARE = 0.03

-- zone, kind: where the session begins, as enterZone takes them.
function ns.startSession(now, startedAt, zone, kind)
  local session = {
    activeSeconds = 0, runningSince = now, coins = 0, items = 0, waiting = {}, isIncomplete = false,
    startedAt = startedAt, zone = zone, zones = {}, lines = {}, itemSums = {}, raritySums = {},
  }
  ns.enterZone(session, now, zone, kind)
  return session
end

-- Returns whether it is a number that an amount can be. What a damaged file has left may have no end or be no number.
function ns.isAmount(value)
  return type(value) == "number" and value >= 0 and value < math.huge
end

-- Returns copper per hour, or nil in the first minute. From 1 gold up it is rounded down to full silver.
function ns.getRate(copper, seconds)
  local exact = ns.getExactRate(copper, seconds)
  if not exact then return end
  local perHour = math.floor(exact)
  return perHour < GOLD and perHour or perHour - perHour % SILVER
end

function ns.getPerHour(session, now)
  return ns.getRate(session.coins + session.items, ns.getSeconds(session, now))
end

-- Returns the sum of the loot by its second prices, with the vendor price where there is none, or nil if there is no
-- such sum. Nobody else may work it out.
-- amounts: a session, or an entry of the gold history. Without secondMore a session has the sum of its vendor prices,
-- and an entry has none.
function ns.getSecondSum(amounts)
  local copper, more = amounts.copper, amounts.secondMore
  if not copper then -- a session
    copper = amounts.coins + amounts.items
    if more == nil then
      more = 0
    end
  end
  if type(more) ~= "number" or more % 1 ~= 0 then return end -- infinity % 1 is no number, so infinity goes too
  local sum = copper + more
  if sum >= 0 and sum <= MAX_SECOND_SUM then return sum end
end

-- The lines. Whoever counts something counts it first and writes its line afterwards, so that an error in here can cost
-- lines and never an amount.

local function readNumber(text, maxDigits)
  if #text <= maxDigits and text:find("^%d+$") then return tonumber(text) end
end

local function readTime(text) return readNumber(text, MAX_TIME_DIGITS) end
local function readAmount(text) return readNumber(text, MAX_DIGITS) end

-- Returns { time, copper, second, count, item, isShare, isWaiting }, or nil for whatever is no line, also for what is
-- no text.
--   copper: by the vendor price, nil if isWaiting
--   second: nil without a second price
--   count, item, isWaiting: nil for coins. isShare: nil for an item
function ns.readLine(text)
  if type(text) ~= "string" then return end
  local time, copper, second, count, item = text:match("^(%S+) (%S+) (%S+) (%S+) (.+)$")
  if item then
    local line = {
      time = readTime(time), copper = readAmount(copper), second = readAmount(second), count = readAmount(count),
      item = item, isWaiting = copper == WAITING,
    }
    local isPriceKnown = line.copper or line.isWaiting
    local isSecondKnown = line.second or second == NO_SECOND
    return line.time and isPriceKnown and isSecondKnown and line.count and line or nil
  end

  local share = text:match("^(.+) s$")
  time, copper = (share or text):match("^(%S+) (%S+)$")
  if not copper then return end
  local line = { time = readTime(time), copper = readAmount(copper), isShare = share ~= nil }
  return line.time and line.copper and line or nil
end

-- copper, second: for the whole count. In place of copper also WAITING, and in place of second NO_SECOND.
local function writeItem(time, copper, second, count, item)
  return time .. " " .. copper .. " " .. second .. " " .. count .. " " .. item
end

-- Returns the part of a link from which the game makes a tooltip, or the link itself if it has no such part.
function ns.getItemPart(link)
  return link:match("|H(.-)|h") or link
end

local function addLine(session, line)
  local lines = session.lines
  table.insert(lines, line)
  if #lines > MAX_LINES then
    table.remove(lines, 1)
    session.isCut = true
  end
  return line
end

-- Gives the lines of an item their value once it is counted. From the newest back, until they are as many as were
-- counted: an item whose price is there at once is always in the last line. If some were cut, it ends at the oldest.
-- price, second: copper for one. second is nil without a second price. changed: gets [old line] = new line
local function fillLines(session, link, count, price, second, changed)
  local lines, item = session.lines, ns.getItemPart(link)
  for place = #lines, 1, -1 do
    local line = lines[place]
    local time, ownCount, ownItem = line:match("^(%d+) %? %S+ (%d+) (.+)$")
    if ownItem == item then
      lines[place] = writeItem(time, price * ownCount, second and second * ownCount or NO_SECOND, ownCount, item)
      changed[line] = lines[place]
      count = count - ownCount
      if count <= 0 then return end
    end
  end
end

-- For the saved session after a login or a reload, before anything is counted. Leaves out what is damaged in its lines
-- and in its second value, and adds what v0.1.0-alpha did not note there. Changes no amount by the vendor price.
function ns.reopenLines(session)
  -- The saved list is taken out first. Should reading it fail, the session goes on with an empty one.
  local saved = session.lines
  session.lines = {}
  session.isCut = session.isCut == true or nil
  session.secondMissed = session.secondMissed == true or nil
  if session.secondMore ~= nil and not ns.getSecondSum(session) then
    session.secondMore = nil
    if session.items > 0 then
      session.secondMissed = true
    end
  end
  -- Only v0.1.0-alpha leaves both out although an item was counted. It means that the second prices were on, and that
  -- no item had one. Noted now, because the next item that is counted while they are off sets secondMissed.
  if session.items > 0 and session.secondMore == nil and not session.secondMissed then
    session.secondMore = 0
  end

  local places = {} -- not ipairs, because a damaged list may have holes
  for place in pairs(type(saved) == "table" and saved or {}) do
    if type(place) == "number" then
      table.insert(places, place)
    end
  end
  table.sort(places)
  local isWaiting = {} -- [item part] = true
  for link in pairs(session.waiting) do
    isWaiting[ns.getItemPart(link)] = true
  end
  for _, place in ipairs(places) do
    local line = ns.readLine(saved[place])
    -- A line that waits for the price of an item that does not wait would never get it.
    if line and (not line.isWaiting or isWaiting[line.item]) then
      addLine(session, saved[place])
    end
  end
end

-- Counts looted coins. isShare: whether they are the player's share of group coins. time: of the message, in seconds
-- since 1970. Returns the line.
function ns.addCoins(session, copper, isShare, time)
  session.coins = session.coins + copper
  if isShare then
    session.hasShare = true
  end
  return addLine(session, time .. " " .. copper .. (isShare and " s" or ""))
end

-- Puts looted items on the waiting list. Only countWaiting counts them. time: as for addCoins. Returns the line, which
-- waits too.
function ns.addItem(session, link, count, time)
  session.waiting[link] = (session.waiting[link] or 0) + count
  return addLine(session, writeItem(time, WAITING, NO_SECOND, count, ns.getItemPart(link)))
end

-- Counts what an item brings more by its second price. Returns that price, nil if only the vendor price counts.
-- item: one of those that countWaiting has just counted
local function countSecond(session, item, getSecondPrice)
  local price, isOff = nil, true
  if getSecondPrice then
    price, isOff = getSecondPrice(item.link, item.quality, item.bindType)
  end
  if isOff then
    session.secondMissed = true
    return
  end

  local before = session.secondMore or 0
  session.secondMore = before -- also without a price, because it tells that the second prices were on
  if not price then return end
  session.secondMore = before + (price - item.price) * item.count
  local sum = ns.getSecondSum(session)
  if sum and sum <= MAX_PRICED_SUM then return price end
  session.secondMore = before -- the price is beyond all bounds
end

-- Counts every waiting item that has a price by now and takes it off the list.
-- getPrice(link) returns copper for one item, nil while it is still loading, 0 when there is none, then the quality of
-- the item and how it binds.
-- getSecondPrice(link, quality, bindType) returns the second price of one item, nil for none, and whether the second
-- prices are off. nil in place of the function also means that they are off.
-- Returns whether items grew, and [old line] = new line for the lines that got their value, nil if none did.
function ns.countWaiting(session, getPrice, getSecondPrice)
  -- The item event may fire inside getPrice, and whatever listens to it may change the waiting list.
  -- So the links are copied first, and each count is read only after its price.
  local links = {}
  for link in pairs(session.waiting) do
    table.insert(links, link)
  end

  local itemsBefore, counted = session.items, {}
  for _, link in ipairs(links) do
    local price, quality, bindType = getPrice(link)
    local count = session.waiting[link]
    if price and count then
      session.waiting[link] = nil
      session.items = session.items + price * count
      table.insert(counted, { link = link, count = count, price = price, quality = quality, bindType = bindType })
    end
  end

  -- Only now, when all amounts are counted: nothing that another addon does may cost one.
  local changed = {}
  for _, item in ipairs(counted) do
    item.second = countSecond(session, item, getSecondPrice)
    fillLines(session, item.link, item.count, item.price, item.second, changed)
  end
  -- Last, in a loop of its own: an error here costs the rarity of an item, and neither an amount nor a line.
  for _, item in ipairs(counted) do
    ns.addItemSum(session, item) -- from GoldShares.lua
  end
  return session.items > itemsBefore, next(changed) and changed
end

-- Returns why the session cannot be saved, nil if it can: "tooShort" with less than a minute, else "nothing" if nothing
-- was looted. What the loot is worth does not matter. Only its line tells of an item that no vendor buys. Changes
-- nothing.
-- A login draws the session before reopenLines has seen to its lines. Until then they may be damaged, and the answer
-- may still change.
function ns.whyNotSaved(session, now)
  if not ns.getPerHour(session, now) then return "tooShort" end
  local hasLine = type(session.lines) == "table" and session.lines[1]
  local hasLoot = session.coins + session.items ~= 0 or hasLine or next(session.waiting)
  if not hasLoot then return "nothing" end
end

-- Returns the session as an entry of the history, or nil and the reason from whyNotSaved.
-- finishedAt, also in seconds since 1970, stands in for a startedAt that a damaged file has lost.
-- onlyCoins: whether items are not counted in the language of the game.
-- isSecondOn: whether the second value is on. Then an entry has one also if no item had a second price.
function ns.toEntry(session, now, finishedAt, character, onlyCoins, isSecondOn)
  local reason = ns.whyNotSaved(session, now)
  if reason then return nil, reason end
  local zone, zones = ns.listZones(session, now)
  local secondMore = session.secondMore
  if secondMore == nil and isSecondOn then
    secondMore = 0
  end
  return {
    startedAt = session.startedAt or finishedAt,
    zone = zone, zones = zones,
    character = character,
    seconds = session.activeSeconds, -- up to now, because of listZones
    copper = session.coins + session.items,
    isIncomplete = session.isIncomplete or onlyCoins or next(session.waiting) ~= nil,
    secondMore = secondMore,
    secondMissed = secondMore ~= nil and session.secondMissed or nil,
    coins = session.coins, hasShare = session.hasShare, raritySums = session.raritySums,
  }
end

-- Hands the lines of a session that was saved, and the sums of its items, over to its entry.
function ns.moveLines(entry, session)
  if session.lines[1] then
    entry.lines = session.lines
  end
  entry.isCut = session.isCut
  entry.itemSums = session.itemSums
end

-- Only 20 entries of the gold history keep their lines, and 100 the sums of their items: the newest one, wherever it
-- stands, and the first of the others. Changes nothing else of an entry.
function ns.limitLists(history, newest)
  local lists, itemLists = newest.lines and 1 or 0, newest.itemSums and 1 or 0
  for _, entry in ipairs(history) do
    if type(entry) == "table" and entry ~= newest then
      if entry.lines then
        lists = lists + 1
        if lists > MAX_LISTS then
          entry.lines, entry.isCut, entry.isDropped = nil, nil, true
        end
      end
      if entry.itemSums then
        itemLists = itemLists + 1
        if itemLists > MAX_ITEM_LISTS then
          entry.itemSums = nil
        end
      end
    end
  end
end

-- Returns the entry with the most copper per hour, among equals the first, and that amount. Nil for an empty list.
function ns.getBest(history)
  return ns.findBest(history, function(entry) return ns.getRate(entry.copper, entry.seconds) end)
end

-- Returns the part of the bar for each value, in the same order. They add up to 1, or are all 0 if every value is 0.
function ns.getShares(values)
  local total = 0
  for _, value in ipairs(values) do
    total = total + value
  end

  local shares, shareSum = {}, 0
  for index, value in ipairs(values) do
    shares[index] = value > 0 and math.max(value / total, MIN_SHARE) or 0
    shareSum = shareSum + shares[index]
  end
  if shareSum > 0 then
    for index, share in ipairs(shares) do
      shares[index] = share / shareSum
    end
  end
  return shares
end


-- texts holds the client's own texts under their names. A message that matches none of those used here is ignored.
-- Give item messages only to readItem and coin messages only to readCoins: in Russian and Korean both have the
-- same text.
function ns.createReader(texts)
  -- With a count first, or "x2" would end up in the link.
  local items = ns.toPatterns(texts, "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF")
  local ownCoins = ns.toPatterns(texts, "YOU_LOOT_MONEY", "ERR_AUTOLOOT_MONEY_S")
  local groupShare = ns.toPatterns(texts, "LOOT_MONEY_SPLIT")
  -- Own coins with a second amount, for a guild bank or as a bonus. Tried first, because the two above match some of
  -- them.
  local twoAmounts = ns.toPatterns(texts,
    "YOU_LOOT_MONEY_GUILD", "YOU_LOOT_MONEY_MOD", "LOOT_MONEY_SPLIT_GUILD", "LOOT_MONEY_SPLIT_MOD")
  local coins = {
    { worth = GOLD, patterns = ns.toPatterns(texts, "GOLD_AMOUNT") },
    { worth = SILVER, patterns = ns.toPatterns(texts, "SILVER_AMOUNT") },
    { worth = 1, patterns = ns.toPatterns(texts, "COPPER_AMOUNT") },
  }

  local reader = {
    -- Where loot reads like a purchase, items cannot be counted.
    onlyCoins = texts.LOOT_ITEM_SELF == texts.LOOT_ITEM_PUSHED_SELF,
  }

  -- Returns the link and the count of an item the player looted, or nil.
  function reader.readItem(message)
    local link, count = ns.matchWhole(message, items)
    if link then return link, tonumber(count or 1) end
  end

  -- Returns the copper the player looted, nil, and whether it is the player's share of group coins. Returns nil for a
  -- message that does not count.
  -- Returns nil and true for the player's own coins if the message has a second amount or is not fully understood.
  function reader.readCoins(message)
    if ns.matchWhole(message, twoAmounts) then return nil, true end
    local share = ns.matchWhole(message, groupShare)
    local amount = share or ns.matchWhole(message, ownCoins)
    if not amount then return end

    local copper -- stays nil when no coins are found
    for _, coin in ipairs(coins) do
      for _, pattern in ipairs(coin.patterns) do
        amount = amount:gsub(pattern, function(count)
          copper = (copper or 0) + count * coin.worth
          return ""
        end)
      end
    end
    if not copper or amount:find("%d") then return nil, true end
    return copper, nil, share ~= nil
  end

  return reader
end
