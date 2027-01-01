-- What each item and each rarity has brought in a session: counts it beside the amounts of GoldSession.lua, reads it
-- from a session or from an entry of the gold history, and brings that of a saved session in order after a login. Also
-- says which pieces the bar of the tracker has, how wide each of them is, and which items the list at a piece has.
-- Pure Lua: no WoW globals here, so all of it can be tested outside the game.
--
-- A session and an entry have two tables for it. GoldSession.lua says when one of them is missing.
--   itemSums: [item] = "<quality> <vendor> <more> <count>", all pieces of an item in one text, because a text takes
--     less memory than a table
--       item: what its link has between "|H" and "|h", without the fields in which the same item may differ. Only
--         getItem makes it.
--       quality: 0 for Poor up to 8, "?" while nobody knows it
--       vendor: copper by the vendor price. more: how much more by the second price, below 0 if less, 0 without one
--   raritySums: [quality] = copper by the vendor price of all items of that quality. What is missing in it to the
--     amount of all items has no known rarity, so together they always make that amount.
-- No amount and no line ever comes from them. If they do not fit the amounts, the amounts are right.

local _, ns = ...

local BEST_QUALITY = 8
local UNKNOWN_QUALITY = "?"
-- The fields of an item link, counted after "item", that say nothing about which item it is: the number of the single
-- piece, the level and the specialization of the character who sees it, and where it dropped. From warcraft.wiki.gg,
-- ItemLink.
local CHANGING_FIELDS = { 8, 9, 10, 12 }

-- Returns what tells an item from all others. link: also the part of it that stands in a line
local function getItem(link)
  local item = ns.getItemPart(link)
  if not item:find("^item:") then return item end
  local fields = {}
  for field in (item .. ":"):gmatch("([^:]*):") do
    table.insert(fields, field)
  end
  for _, number in ipairs(CHANGING_FIELDS) do
    if fields[number + 1] then -- "item" is the first one
      fields[number + 1] = ""
    end
  end
  return (table.concat(fields, ":"):gsub(":+$", ""))
end

-- Returns the quality as a number, nil for what is none.
local function toQuality(value)
  local quality = tonumber(value)
  if quality and quality >= 0 and quality <= BEST_QUALITY and quality % 1 == 0 then return quality end
end

-- Returns vendor, more, count and the quality, nil for an unknown one. Nothing for what cannot be read.
local function readSum(text)
  if type(text) ~= "string" then return end
  local quality, vendor, more, count = text:match("^(%S+) (%d+) (%-?%d+) (%d+)$")
  vendor, more, count = tonumber(vendor), tonumber(more), tonumber(count)
  if ns.isAmount(vendor) and ns.isAmount(count) and ns.isAmount(vendor + more) then
    return vendor, more, count, toQuality(quality)
  end
end

-- Adds pieces of one item. Reads and writes one text, however many items there are.
-- sums: a table with itemSums and raritySums. item: from getItem. quality: nil for an unknown one
local function addPieces(sums, item, vendor, more, count, quality)
  local itemSums, raritySums = sums.itemSums, sums.raritySums
  local oldVendor, oldMore, oldCount, oldQuality = readSum(itemSums[item])
  local added = vendor -- to its rarity
  if oldVendor then
    if quality and not oldQuality then
      added = added + oldVendor -- until now it was in none
    end
    vendor, more, count, quality = vendor + oldVendor, more + oldMore, count + oldCount, oldQuality or quality
  end
  itemSums[item] = ("%s %.0f %.0f %.0f"):format(quality or UNKNOWN_QUALITY, vendor, more, count)
  if quality then
    raritySums[quality] = (raritySums[quality] or 0) + added
  end
end

-- Counts an item for itself and for its rarity, after ns.countWaiting has counted it and has written its lines.
-- item: { link, count, price, second, quality }. second: its second price, nil without one. quality: may be anything
function ns.addItemSum(session, item)
  session.itemSums, session.raritySums = session.itemSums or {}, session.raritySums or {}
  local more = item.second and (item.second - item.price) * item.count or 0
  addPieces(session, getItem(item.link), item.price * item.count, more, item.count, toQuality(item.quality))
end

-- Returns everything in saved that can be read, in new tables { itemSums, raritySums }, then how much copper and how
-- many pieces that is.
local function copyItems(saved)
  local sums, copper, pieces = { itemSums = {}, raritySums = {} }, 0, 0
  for item, text in pairs(saved) do
    local vendor, more, count, quality = readSum(text)
    if vendor and type(item) == "string" then
      addPieces(sums, item, vendor, more, count, quality)
      copper, pieces = copper + vendor, pieces + count
    end
  end
  return sums, copper, pieces
end

-- Returns the sums for the rarities in saved that can be read, in a new table, or none of them if they are more than
-- all items.
local function copyRarities(saved, items)
  local raritySums, copper = {}, 0
  for quality = 0, BEST_QUALITY do
    if ns.isAmount(saved[quality]) then
      raritySums[quality] = saved[quality]
      copper = copper + saved[quality]
    end
  end
  return copper <= items and raritySums or {}
end

-- Adds up the lines of a session or an entry. Returns them as readLoot does and how many pieces they are, or nil if a
-- line is missing or cannot be read. Whoever calls it also has to compare the amounts: a line may be lost without a
-- trace. An item that waits for its price counts nothing, as everywhere.
-- qualities: [item] = quality, as far as they are known, because no line has one
local function readLines(amounts, qualities)
  local lines = amounts.lines
  if type(lines) ~= "table" or amounts.isCut then return end
  local lineCount = 0
  for _ in pairs(lines) do
    lineCount = lineCount + 1
  end

  local loot, pieces = { coins = 0, items = 0, itemSums = {}, raritySums = {} }, 0
  for place = 1, lineCount do
    local line = ns.readLine(lines[place])
    if not line then return end
    if not line.item then
      loot.coins = loot.coins + line.copper
      loot.hasShare = loot.hasShare or line.isShare or nil
    elseif line.copper then
      local item = getItem(line.item)
      local more = line.second and line.second - line.copper or 0
      addPieces(loot, item, line.copper, more, line.count, qualities[item])
      loot.items, pieces = loot.items + line.copper, pieces + line.count
    end
  end
  return loot, pieces
end

-- Returns what is known of the loot of a session or an entry, { coins, items, hasShare, raritySums, itemSums }, or nil
-- if only its total is known. Changes nothing, and all tables in it are new. itemSums is missing if the items are not
-- kept any more.
-- An entry of v0.2.0-alpha or older has only its total and its lines. If these are complete, they tell the rest.
function ns.readLoot(amounts)
  local copper, coins, items = amounts.copper, amounts.coins, amounts.items
  if copper then -- an entry
    if not ns.isAmount(coins) or coins > copper then
      local loot = readLines(amounts, {})
      return loot and loot.coins + loot.items == copper and loot or nil
    end
    items = copper - coins
  end

  local loot = { coins = coins, items = items, hasShare = amounts.hasShare == true or nil }
  if type(amounts.itemSums) == "table" then -- these and not raritySums, so that the items always make their rarity
    local sums, sum = copyItems(amounts.itemSums)
    local fits = sum <= items
    loot.itemSums, loot.raritySums = fits and sums.itemSums or {}, fits and sums.raritySums or {}
  else
    loot.raritySums = type(amounts.raritySums) == "table" and copyRarities(amounts.raritySums, items) or {}
  end
  return loot
end

-- For the saved session after a login or a reload, after ns.reopenLines and before anything is counted. Leaves out what
-- is damaged. Where the sums do not fit the amounts, the lines tell the rest, if they are complete: then an older
-- version has begun the session, or has counted in between. Changes nothing but the two tables.
function ns.reopenSums(session)
  -- The saved ones are taken out first. Should reading them fail, the session goes on with empty ones.
  local saved = session.itemSums
  session.itemSums, session.raritySums = {}, {}
  local sums, copper, pieces = copyItems(type(saved) == "table" and saved or {})
  local qualities = {}
  for item, text in pairs(sums.itemSums) do
    local _, _, _, quality = readSum(text)
    qualities[item] = quality
  end

  local listed, listedPieces = readLines(session, qualities)
  local isComplete = listed and listed.coins == session.coins and listed.items == session.items
  -- By the pieces too, because what no vendor buys is missing in no amount.
  if isComplete and (copper ~= session.items or pieces < listedPieces) then
    sums = listed
  elseif copper > session.items then
    return
  end
  session.itemSums, session.raritySums = sums.itemSums, sums.raritySums
end

-- Returns a list of the items whose rarity nobody knows, as they stand in itemSums. Empty if the items are not kept.
-- sums: a session, or what readLoot has returned. The same for the next function.
function ns.getUnknownItems(sums)
  local unknown = {}
  for item, text in pairs(sums.itemSums or {}) do
    local vendor, _, _, quality = readSum(text)
    if vendor and not quality then
      table.insert(unknown, item)
    end
  end
  return unknown
end

-- Notes the rarity of one of these items, and from then on it counts for it. quality: may be anything. What is none
-- changes nothing, and neither does one for an item that has got its own meanwhile.
function ns.setRarity(sums, item, quality)
  addPieces(sums, item, 0, 0, 0, toQuality(quality))
end

-- Returns the pieces of the bar from the left, each as { key, copper }: the coins, what each rarity has brought by the
-- vendor price, the lowest first, and what has no known rarity. key: "coins", the quality, or "unknown". Only what is
-- worth something has a piece.
-- loot: a session, or what readLoot has returned. A login draws the session before reopenSums has seen to its sums, so
-- they may be damaged.
function ns.getPieces(loot)
  local raritySums = type(loot.raritySums) == "table" and copyRarities(loot.raritySums, loot.items) or {}
  local pieces, rest = {}, loot.items
  local function add(key, copper)
    if copper > 0 then
      table.insert(pieces, { key = key, copper = copper })
    end
  end
  add("coins", loot.coins)
  for quality = 0, BEST_QUALITY do
    local copper = raritySums[quality] or 0
    add(quality, copper)
    rest = rest - copper
  end
  add("unknown", rest)
  return pieces
end

-- Returns what the list at the piece of a rarity shows: its items, each as { item, name, icon, vendor, second, count }.
-- The most valuable by the vendor price comes first, among equals that with the higher second value, then the names
-- decide. So what no vendor buys stands at the end.
-- loot: from readLoot, with itemSums. ask(item): returns name, quality and picture of an item, as ns.askItem
-- does. Called once for each item. vendor, second: copper for all pieces of it
function ns.listItems(loot, quality, ask)
  local items = {}
  for item, text in pairs(loot.itemSums) do
    local vendor, more, count, ownQuality = readSum(text)
    if ownQuality == quality then
      local name, _, icon = ask(item)
      table.insert(items, {
        item = item, name = name, icon = icon, vendor = vendor, second = vendor + more, count = count,
      })
    end
  end
  table.sort(items, function(one, other)
    if one.vendor ~= other.vendor then return one.vendor > other.vendor end
    if one.second ~= other.second then return one.second > other.second end
    local name, otherName = one.name or one.item, other.name or other.item
    if name ~= otherName then return name < otherName end
    return one.item < other.item -- two items can have one name
  end)
  return items
end

-- Returns how wide the piece for each value is, in the same order: by its part of all of them, but never below least.
-- Together they are as wide as width. A value of 0 has a width of 0.
function ns.getWidths(values, width, least)
  local widths, rest, total = {}, width, 0
  for index, value in ipairs(values) do
    widths[index] = 0
    total = total + value
  end
  -- Each piece that gets more than its part leaves less for the others, and one of them may fall below the least by it.
  local hasChanged
  repeat
    hasChanged = false
    for index, value in ipairs(values) do
      if value > 0 and widths[index] == 0 and value / total * rest < least then
        widths[index], rest, total, hasChanged = least, rest - least, total - value, true
      end
    end
  until not hasChanged
  for index, value in ipairs(values) do
    if value > 0 and widths[index] == 0 then
      widths[index] = value / total * rest
    end
  end
  return widths
end
