-- Run from the repo root: luajit tests/rarity_test.lua
-- Loads the files of GoldStacks.toc, plays sessions in the gold tracker and looks at its bar as the player sees it:
-- which pieces there are from the left, where each ends, its color, the lines between two of them, the stripes of what
-- has no known rarity, the word "Paused", and the frames over the pieces that hear the mouse. All of it also in the
-- middle of a glide. And what the tracker asks the game for after an update, when it does not know the rarity of older
-- loot.
-- Then points at the pieces, tenth of a second by tenth of a second, and reads the list that comes: when it opens and
-- closes, what stands in it, where it hangs, that it and the bar stand still meanwhile, and what becomes of the wheel
-- and of a click on it.
-- At last clicks on sessions in the history and reads the whole tracker: what it shows of a saved session, that the
-- present one goes on meanwhile and that nothing of it gets in there, and every way in and out. And of sessions that an
-- older version has saved, how long the bar waits for rarities that the game has to tell.
-- The game around the tracker is that of gold_game.lua, which also reads the bar and stops at one that cannot be
-- right.

local standIns = dofile("tests/own_frames.lua")
standIns.add("session_frames", "tsm_frames", "gold_frames", "gold_game")
local newGame, linkOf, copy = standIns.newGoldGame, standIns.linkOf, standIns.copy

local SILVER, GOLD = 100, 10000
local VEIL, LEAST = "0 0 0 0.55", 12 -- over the pieces that step back, and how wide each piece is at least
local KOREAN = standIns.texts.Korean
local STRATHOLME = standIns.places.STRATHOLME

-- The items of gold_game.lua by their numbers
local JAW, CLOTH, BELT, SWORD, STAFF, CROWN, LETTER, FANG = 1, 2, 3, 4, 5, 6, 7, 8
local ITEMS = standIns.ITEMS

local function expectEqual(name, actual, expected)
  assert(actual == expected, ("%s: expected %s, got %s"):format(name, tostring(expected), tostring(actual)))
end
local function expectNear(name, actual, expected)
  assert(math.abs(actual - expected) < 1e-6, ("%s: expected %.4f, got %.4f"):format(name, expected, actual))
end

local seed = 20270102
local function random(limit) -- from 1 to limit, and the same on every computer
  seed = seed * 16807 % 2147483647
  return seed % limit + 1
end

local function start(options)
  local game = newGame(nil, "login", options)
  game.toggle()
  game.press("Start")
  return game
end

-- Which pieces the bar has, and where each of them ends

do
  local game = start()
  expectEqual("before any loot", game.look(), "")
  game.lootCoins(50 * SILVER)
  expectEqual("the first coins", game.settle(), "Coins 216.0")
  game.loot(JAW)
  game.loot(SWORD)
  expectEqual("coins, a gray item and a blue one", game.settle(), "Coins 108.0, Poor 151.2, Rare 216.0")
  game.loot(LETTER)
  expectEqual("and a letter without a price", game.settle(), "Coins 108.0, Poor 151.2, Rare 216.0")
  for _ = 1, 4 do game.loot(SWORD) end
  expectEqual("five blue ones", game.settle(), "Coins 49.1, Poor 68.7, Rare 216.0")
  expectEqual("the amounts", game.amounts(), "5000 17000 22000")

  -- A press on any piece reaches the window, which can then be dragged.
  for index = 1, 3 do
    local isHeard, reachesWindow = game.pointAtPiece(index)
    assert(isHeard and reachesWindow, "a press on piece " .. index .. " does not reach the window")
  end
end

do -- a client without the art of the pieces: they are all there, with the plain white bar of the game
  local game = start({ lacksBarArt = true })
  game.lootCoins(50 * SILVER)
  game.loot(JAW)
  game.loot(SWORD)
  expectEqual("coins, a gray item and a blue one", game.settle(), "Coins 108.0, Poor 151.2, Rare 216.0")
end

do -- as many as there are, whatever comes first
  for _ = 1, 20 do
    local game, left = start(), { JAW, CLOTH, BELT, SWORD, STAFF, CROWN, "coins" }
    while #left > 0 do
      local id = table.remove(left, random(#left))
      if id == "coins" then game.lootCoins(10 * SILVER) else game.loot(id) end
      game.look()
    end
    -- 2 gold 20 silver in all
    expectEqual("all seven in any order", game.settle(),
      "Coins 12.0, Poor 31.4, Common 50.9, Uncommon 99.4, Rare 128.6, Epic 167.4, Legendary 216.0")
  end
end

do -- a piece that would be too narrow to point at
  local game = start()
  game.lootCoins(99 * SILVER)
  game.loot(FANG)
  expectEqual("1 copper beside 99 silver", game.settle(), "Coins 204.0, Poor 216.0")
end

do -- an item without its price is in no piece
  local game = start({ unloaded = { [SWORD] = true } })
  game.lootCoins(50 * SILVER)
  game.loot(SWORD)
  expectEqual("while its price is missing", game.settle(), "Coins 216.0")
  game.answer(SWORD)
  game.nextFrame()
  expectEqual("with its price", game.settle(), "Coins 135.0, Rare 216.0")
end

do -- auction prices change nothing
  local function play(isOn)
    local game = start({ market = function(tsm)
      tsm.run()
      tsm.prices["i:" .. linkOf(BELT)] = 10 * GOLD
    end })
    game.switchTSM(isOn)
    game.lootCoins(50 * SILVER)
    game.loot(BELT)
    return game.settle(), game.session().secondMore
  end
  expectEqual("while they are off", play(false), "Coins 108.0, Uncommon 216.0")
  local bar, more = play(true)
  expectEqual("the auction price counts elsewhere", more, 10 * GOLD - 50 * SILVER)
  expectEqual("once they are on", bar, "Coins 114.0, Uncommon 228.0") -- the word "Auction" is two letters of 6 wider
end

-- Colors

do
  local game = start()
  game.loot(SWORD)
  game.loot(STAFF)
  local before = game.settle()
  expectEqual("blue beside purple", before, "Rare 92.6, Epic 216.0")
  game.setColor(3, { 0.3, 0.3, 1 })
  expectEqual("another color for Rare", game.look(), before) -- it has that color by now, or the look would fail
  game.setColor(4, nil)
  expectEqual("no color for Epic", game.look(), before)
  game.press("Pause")
  game.setColor(3, { 0.5, 0.25, 0 })
  expectEqual("another color while paused", game.look(), before)
  game.toggle()
  game.setColor(3, { 0, 1, 1 })
  game.toggle()
  expectEqual("another color while closed", game.look(), before)
end

-- Paused, in the small form and without a session

do
  local game = newGame(nil, "login")
  game.toggle()
  assert(not game.hasBar(), "a bar without a session")
  game.press("Start")
  game.lootCoins(50 * SILVER)
  for id = JAW, CROWN do game.loot(id) end
  local all = game.settle()
  game.press("Pause")
  expectEqual("paused, with all rarities", game.look(), all)
  game.press("Resume")
  expectEqual("resumed", game.look(), all)
  game.clickArrow("Minimize")
  assert(not game.hasBar(), "a bar in the small form")
  game.clickArrow("Maximize")
  expectEqual("large again", game.look(), all)
  game.pass(60)
  game.press("Reset")
  assert(not game.hasBar(), "a bar after Reset")
  game.press("Start")
  expectEqual("the next session", game.look(), "")
end

do -- a language in which only coins are counted, and a session that has items from another one
  local game = start()
  game.lootCoins(50 * SILVER)
  game.loot(SWORD)
  game = newGame(game.leave(), "reload", { texts = KOREAN })
  expectEqual("only coins in Korean", game.look(), "Coins 216.0")
end

-- How the bar glides to what was looted

do -- a rarity that the bar did not have before
  local game = start()
  game.lootCoins(100 * SILVER)
  game.loot(JAW)
  game.loot(SWORD)
  game.loot(JAW)
  game.loot(FANG, 1000)
  game.loot(JAW)
  local before = game.settle()
  expectEqual("before the green item", before, "Coins 108.0, Poor 183.6, Rare 216.0")
  game.loot(BELT)
  assert(game.isGliding(), "nothing glides")
  expectEqual("the moment it is looted", game.look(), "Coins 108.0, Poor 183.6, Uncommon 183.6, Rare 216.0")
  -- All ends have gone the same part of their way, and the green one has begun where the gray piece ends.
  local OLD, NEW = { 108, 183.6, 183.6, 216 }, { 86.4, 146.88, 190.08, 216 }
  local rest = 1
  for _ = 1, 8 do
    game.glide(0.3)
    rest = rest * 0.7
    local index = 0
    for right in game.look():gmatch("[%d%.]+") do
      index = index + 1
      local expected = NEW[index] + (OLD[index] - NEW[index]) * rest
      assert(math.abs(tonumber(right) - expected) < 0.051, ("piece %d ends at %s instead of %.2f"):format(index, right,
        expected))
    end
    expectEqual("how many pieces there are", index, 4)
  end
  game.loot(STAFF) -- before the others have arrived
  game.look()
  game.glide(0.5)
  game.look()
  expectEqual("with all of them", game.settle(), "Coins 74.5, Poor 126.6, Uncommon 163.9, Rare 186.2, Epic 216.0")
end

do -- what stands at once
  local game = start()
  local function expectStill(name)
    assert(not game.isGliding(), "the bar glides: " .. name)
    game.look()
  end
  game.lootCoins(100 * SILVER)
  for name, act in pairs({
    ["paused"] = function() game.press("Pause") end, ["opened"] = function() game.toggle() game.toggle() end,
    ["larger text"] = function() game.choose("gigantic") end, ["the text of before"] = function() game.choose(nil) end,
    ["large again"] = function() game.clickArrow("Minimize") game.clickArrow("Maximize") end,
  }) do
    game.loot(SWORD)
    game.glide(0.4)
    assert(game.isGliding(), "nothing glides before it is " .. name)
    act()
    expectStill(name)
    if name == "paused" then
      game.press("Resume")
      expectStill("resumed")
    end
  end
  game.toggle()
  game.loot(CROWN)
  game.toggle()
  expectStill("opened after loot")
  game.lootCoins(100 * SILVER)
  game.pass(1)
  assert(game.isGliding(), "a tick of the clock ends the glide")
end

-- Items without a known rarity

-- A session as an older version has left it: with its lines, and without the sums for items and rarities.
local OLD_LOOT = "Coins 86.4, Poor 121.0, Common 155.5, Rare 181.4, Epic 216.0"
local function newOlder()
  local game = start()
  game.lootCoins(100 * SILVER)
  for _, id in ipairs({ JAW, CLOTH, SWORD, STAFF }) do game.loot(id) end
  for _ = 1, 36 do game.loot(LETTER) end
  game.loot(JAW)
  game.loot(CLOTH)
  expectEqual("before the update", game.settle(), OLD_LOOT)
  game.pass(120)
  game.press("Pause")
  local amounts, saved = game.amounts(), game.leave()
  saved.character.session.itemSums, saved.character.session.raritySums = nil, nil
  return saved, amounts
end
local OLDER, OLDER_AMOUNTS = newOlder()
local KINDS = { JAW, CLOTH, SWORD, STAFF, LETTER }
local function newUnloaded()
  local unloaded = {}
  for _, id in ipairs(KINDS) do unloaded[id] = true end
  return unloaded
end
local function expectOld(name, game, bar, listeners)
  expectEqual(name .. ", the bar", game.look(), bar)
  expectEqual(name .. ", the amounts", game.amounts(), OLDER_AMOUNTS)
  expectEqual(name .. ", who hears of items", game.countListeners(), listeners)
end
local STRIPED = "Coins 86.4, unknown 216.0"

for _, arrival in ipairs({ "login", "reload" }) do
  -- The game knows them all.
  local game = newGame(OLDER, arrival)
  assert(not game.isGliding(), "the bar glides at the " .. arrival)
  expectOld("known at once", game, OLD_LOOT, 0)
  for _, id in ipairs(KINDS) do expectEqual("questions for item " .. id, game.asked[id], 1) end
  expectEqual("nothing is left to ask", game.nextFrame(), 0)

  -- The next login has nothing to ask.
  game = newGame(game.leave(), arrival)
  expectOld("the login after that", game, OLD_LOOT, 0)
  expectEqual("questions after that", next(game.asked), nil)

  -- One after the other. Each piece grows out of the striped one.
  game = newGame(OLDER, arrival, { unloaded = newUnloaded() })
  expectOld("nothing is known", game, STRIPED, 1)
  for index, case in ipairs({
    { SWORD, "Coins 86.4, Rare 112.3, unknown 216.0" }, { LETTER, "Coins 86.4, Rare 112.3, unknown 216.0" },
    { JAW, "Coins 86.4, Poor 121.0, Rare 146.9, unknown 216.0" },
    { STAFF, "Coins 86.4, Poor 121.0, Rare 146.9, Epic 181.4, unknown 216.0" }, { CLOTH, OLD_LOOT },
  }) do
    local id, bar = unpack(case)
    game.answer(id)
    local before = game.look()
    game.nextFrame()
    expectEqual("item " .. id .. " glides", game.isGliding(), id ~= LETTER)
    game.glide(0.5)
    game.look()
    game.glide(1)
    expectOld("item " .. id .. " has come after " .. before, game, bar, index < 5 and 1 or 0)
    expectEqual("questions for item " .. id, game.asked[id], 3) -- two before it came, and one for what it is
  end

  -- Two in one frame, one of them twice, and one that nobody has asked for
  game = newGame(OLDER, arrival, { unloaded = newUnloaded() })
  for _, id in ipairs({ SWORD, JAW, SWORD, CROWN }) do game.answer(id) end
  game.nextFrame()
  game.glide(1)
  expectOld("two in one frame", game, "Coins 86.4, Poor 121.0, Rare 146.9, unknown 216.0", 1)
  expectEqual("questions for the one that came twice", game.asked[SWORD], 3)
  expectEqual("questions for another addon's item", game.asked[CROWN], nil)

  -- Each comes inside the first question for it.
  game = newGame(OLDER, arrival, { unloaded = newUnloaded(), onAsk = function(asking, id)
    if asking.unloaded[id] then asking.answer(id) end
  end })
  assert(not game.isGliding(), "the bar glides at the " .. arrival)
  expectOld("inside the question", game, OLD_LOOT, 0)
  game.nextFrame()
  expectOld("inside the question, one frame later", game, OLD_LOOT, 0)

  -- Some are refused, and that is the end of it.
  game = newGame(OLDER, arrival, { unloaded = newUnloaded() })
  for _, id in ipairs({ SWORD, LETTER, STAFF }) do game.answer(id, true) end
  game.nextFrame()
  expectOld("three are refused", game, STRIPED, 1)
  for _, id in ipairs({ JAW, CLOTH }) do game.answer(id) end
  game.nextFrame()
  game.glide(1)
  expectOld("and two come", game, "Coins 86.4, Poor 121.0, Common 155.5, unknown 216.0", 0)
  game.answer(SWORD) -- another addon has asked for it
  game.nextFrame()
  expectOld("one of the three comes all the same", game, "Coins 86.4, Poor 121.0, Common 155.5, unknown 216.0", 0)
  expectEqual("no second question after a refusal", game.asked[SWORD], 2)
  game = newGame(game.leave(), arrival)
  expectOld("the login after a refusal asks again", game, OLD_LOOT, 0)
  expectEqual("questions for one that was known", game.asked[JAW], nil)

  -- They never come. The session goes on all the same, and new loot has its rarity at once.
  game = newGame(OLDER, arrival, { unloaded = newUnloaded() })
  game.press("Resume")
  for _ = 1, 30 do
    game.pass(10)
    game.nextFrame()
  end
  expectOld("they never come", game, STRIPED, 1)
  game.loot(BELT)
  expectEqual("new loot", game.settle(), "Coins 72.0, Uncommon 108.0, unknown 216.0")
  game.unloaded[SWORD] = nil -- the same item again, which the game knows by now
  game.loot(SWORD)
  expectEqual("the same item again", game.settle(), "Coins 65.5, Uncommon 98.2, Rare 137.5, unknown 216.0")
  game.answer(SWORD)
  game.nextFrame()
  expectEqual("and then its answer", game.settle(), "Coins 65.5, Uncommon 98.2, Rare 137.5, unknown 216.0")
  game.toggle()
  game.answer(JAW)
  game.nextFrame()
  game.toggle()
  assert(not game.isGliding(), "the bar glides at an opening")
  expectEqual("one that comes while the tracker is closed", game.look(),
    "Coins 65.5, Poor 91.6, Uncommon 124.4, Rare 163.6, unknown 216.0")

  -- After the end of the session nobody waits any more, and its entry stays as it was saved.
  local session = game.session()
  local function expectOver(name, entry)
    local before = standIns.describe(entry)
    assert(entry.raritySums == session.raritySums, "another session was saved")
    game.answer(STAFF)
    game.nextFrame()
    expectEqual(name .. ", who hears of items", game.countListeners(), 0)
    expectEqual(name .. ", the entry", standIns.describe(entry), before)
  end
  if arrival == "login" then
    game.press("Reset")
  else
    game.goTo(STRATHOLME)
    expectEqual("the new session in a dungeon", game.look(), "")
  end
  expectOver("after the end", game.history()[1])
end

do -- no coins and no known rarity: the stripes have the whole bar, until something comes before them
  local game = start()
  game.loot(JAW)
  game.loot(SWORD)
  game.pass(120)
  local saved = game.leave()
  saved.character.session.itemSums, saved.character.session.raritySums = nil, nil
  game = newGame(saved, "reload", { unloaded = newUnloaded() })
  expectEqual("only stripes", game.look(), "unknown 216.0")
  game.answer(SWORD)
  game.nextFrame()
  expectEqual("one rarity before them", game.settle(), "Rare 129.6, unknown 216.0")
  game.lootCoins(50 * SILVER)
  expectEqual("and coins", game.settle(), "Coins 108.0, Rare 172.8, unknown 216.0")
end

do -- an item that is coming while the session ends
  local game = newGame(OLDER, "reload", { unloaded = newUnloaded() })
  game.answer(SWORD)
  game.press("Reset")
  game.nextFrame()
  expectEqual("an answer for a session that is over", next(game.history()[1].raritySums), nil)
  game.press("Start")
  game.nextFrame()
  expectEqual("the next session", game.look(), "")
end

do -- without all of its lines nobody can tell what the older loot was
  local saved = copy(OLDER)
  table.remove(saved.character.session.lines, 3)
  local game = newGame(saved, "login")
  expectOld("a line is missing", game, STRIPED, 0)
  game.press("Resume")
  game.loot(BELT)
  expectEqual("a green item after the update", game.settle(), "Coins 72.0, Uncommon 108.0, unknown 216.0")
end

do -- an older version has counted a crown and another sword in between, in a session that had its rarities
  local game = start()
  game.lootCoins(100 * SILVER)
  game.loot(SWORD)
  local saved = game.leave()
  local session = saved.character.session
  for _, id in ipairs({ CROWN, SWORD }) do
    session.items = session.items + ITEMS[id][2]
    table.insert(session.lines, ("1797855500 %d - 1 item:%d::::::::14:1491:::::::::"):format(ITEMS[id][2], id))
  end
  game = newGame(saved, "reload", { unloaded = { [CROWN] = true } })
  expectEqual("played with the version before", game.look(), "Coins 102.9, Rare 164.6, unknown 216.0")
  expectEqual("no question for what is known", game.asked[SWORD], nil)
  game.answer(CROWN)
  game.nextFrame()
  expectEqual("with the last rarity", game.settle(), "Coins 102.9, Rare 164.6, Legendary 216.0")
end

-- An error in these questions costs the rarities and nothing else: neither an amount nor an event.
for _, name in ipairs({ "askItem", "awaitItems", "getUnknownItems", "setRarity" }) do
  local game = newGame(OLDER, "login", { broken = name })
  expectEqual("errors with a broken " .. name, table.concat(game.errors, " "), "PLAYER_ENTERING_WORLD")
  expectEqual("the amounts with a broken " .. name, game.amounts(), OLDER_AMOUNTS)
  expectEqual("the bar with a broken " .. name, game.look(), STRIPED)
  game.press("Resume")
  game.lootCoins(100 * SILVER)
  game.loot(BELT)
  expectEqual("what is looted with a broken " .. name, game.settle(), "Coins 108.0, Uncommon 135.0, unknown 216.0")
  expectEqual("more errors with a broken " .. name, #game.errors, 1)

  -- A reload behind the door of a dungeon: the session is saved with its amount, and the new one counts.
  local running = copy(OLDER)
  running.character.session.runningSince = 900
  game = newGame(running, "reload", { broken = name, place = STRATHOLME, unloaded = newUnloaded() })
  expectEqual("saved at a door with a broken " .. name, #game.history() .. " " .. game.history()[1].copper, "1 25000")
  game.lootCoins(3 * SILVER)
  expectEqual("the new session with a broken " .. name, game.amounts(), "300 0 300")
end

-- How a list opens

-- Five pieces that are nearly equally wide. In silver: 100 in coins, 110, 100, 100 and 90
local function startFive(options)
  local game = start(options)
  game.lootCoins(1 * GOLD)
  game.loot(JAW, 5)
  game.loot(CLOTH, 5)
  game.loot(BELT, 2)
  game.loot(SWORD, 3)
  game.loot(FANG, 1000)
  game.settle()
  return game
end
local FIVE = "Coins 43.2, Poor 90.7, Common 133.9, Uncommon 177.1, Rare 216.0"

-- Nothing is open and nothing runs but the clock of a session, and the bar moves again.
local function expectClosed(name, game)
  assert(not game.isOpen() and not game.list:IsShown(), name .. ": the list is there")
  assert(not game.tooltip.text, name .. ": a tooltip stays")
  game.lit = nil
  local isRunning = game.session() and game.session().runningSince
  expectEqual(name .. ", what runs", game.countTickers(), isRunning and game.window:IsVisible() and 1 or 0)
  expectEqual(name .. ", who hears of items", game.countListeners(), 0)
  if not isRunning then game.press(game.window.mainButton.text) end -- "Start" or "Resume"
  game.look()
  game.loot(SWORD, 20)
  assert(game.isGliding(), name .. ": the bar stands still")
  game.settle()
end

do -- the mouse comes to a piece and stays
  local game = startFive()
  game.pointAtPiece(4)
  game.lit = "Uncommon"
  expectEqual("the others step back at once", game.look(), FIVE)
  game.wait(0.1)
  assert(not game.isOpen(), "the list comes too early")
  game.wait(0.1)
  expectEqual("the list of what is green", game.read(), "Uncommon 20% 10000c\nSell Price\nItem 3 x2 10000c")
end

do -- the mouse only passes, from the right end to the left and on
  local game = startFive()
  game.pointAtPiece(5)
  game.wait(0.1)
  for index = 4, 1, -1 do game.pointAtPiece(index) end
  game.mouse.leave()
  game.lit = nil
  game.look()
  game.wait(1)
  assert(not game.isOpen(), "a list although the mouse only crossed the bar")
  -- It waits anew, and to another piece it goes on waiting.
  game.pointAtPiece(2)
  game.wait(0.1)
  game.pointAtPiece(3)
  game.wait(0.1)
  assert(game.read():find("^Common "), "the list waits anew for each piece")
end

do -- the mouse goes on to another piece while the list is open
  local items = {}
  for id = 101, 120 do items[id] = { 0, id, "Claw " .. id } end
  local game = startFive({ items = items })
  for id = 101, 120 do game.loot(id) end
  game.open("Poor")
  local width = game.list:GetWidth()
  game.mouse.turn(-1)
  assert(not game.read():find("Item 1 ", 1, true), "the list does not scroll")
  game.open("Common")
  expectEqual("the next piece at once", game.read(), "Common 19% 10000c\nSell Price\nItem 2 x5 10000c")
  game.look()
  expectEqual("its width", game.list:GetWidth(), width)
  assert(game.open("Poor"):find("Sell Price\nItem 1 x5 10000c\nItem 8 ", 1, true), "the list does not begin at its top")
  expectEqual("its width again", game.list:GetWidth(), width)
  -- Into the list and back onto its own piece
  game.mouse.turn(-1)
  local read = game.read()
  game.mouse.move(game.list)
  game.wait(1)
  game.pointAtPiece(2)
  game.wait(1)
  expectEqual("from the piece into its list and back", game.read(), read)
end

do -- a bar without any piece
  local game = start()
  game.mouse.move(game.barBox)
  game.wait(1)
  assert(not game.isOpen() and game.mouse.find("clicks") == game.window, "something happens at an empty bar")
  expectClosed("a bar without any piece", game)
end

do -- while a window of ours is dragged
  local game = startFive()
  game.ns.isDragging = true
  game.pointAtPiece(2)
  game.wait(1)
  game.look()
  assert(not game.isOpen(), "a list during a drag")
  game.ns.isDragging = false
  game.mouse.leave()
  game.pointAtPiece(2)
  game.wait(0.1)
  game.ns.isDragging = true -- with the left button held on another window, before the list is there
  game.wait(1)
  assert(not game.isOpen(), "a list that comes during a drag")
end

do -- paused: no veil, but the piece gets its full color, and "Paused" stays readable
  local game = startFive()
  game.press("Pause")
  for _, name in ipairs({ "Rare", "Coins", "Common" }) do
    game.open(name)
    game.look()
  end
end

do -- the light follows a bar that still glides, and its motion is only for the first piece
  local game = startFive()
  local veil
  for _, object in ipairs(game.created) do
    if object.color == VEIL then veil = object.parent end
  end
  local motion
  for _, object in ipairs(game.created) do
    if object.parent == veil and object.scripts and object.isPlaying ~= nil then motion = object end
  end
  game.loot(STAFF, 20)
  game.look()
  game.pointAtPiece(3)
  game.lit = "Common"
  assert(motion.isPlaying, "the veil comes at once")
  for _ = 1, 3 do
    game.glide(0.4)
    game.look()
  end
  game.pointAtPiece(5)
  game.lit = "Rare"
  assert(not motion.isPlaying, "the veil comes once more")
  game.look()
  game.wait(0.2)
  assert(not game.isGliding(), "the bar glides below an open list")
  expectEqual("the list and the bar at its end", game.read(), "Rare 7% 9000c\nSell Price\nItem 4 x3 9000c")
end

-- What closes a list

-- Everything that closes a list at once. isPaused: only in a session that runs or that is paused, nil for both
local function clickX(game) game.window.closeButton.scripts.OnClick(game.window.closeButton, "LeftButton", false) end
local WAYS = {
  ["the X"] = { act = clickX, undo = function(game) game.toggle() end },
  ["the command"] = { act = function(game) game.toggle() end, undo = function(game) game.toggle() end },
  ["the arrow"] = {
    act = function(game) game.clickArrow("Minimize") end, undo = function(game) game.clickArrow("Maximize") end,
  },
  ["Pause"] = { isPaused = false, act = function(game) game.press("Pause") end },
  ["Resume"] = { isPaused = true, act = function(game) game.press("Resume") end },
  ["Reset"] = { act = function(game) game.press("Reset") end },
  ["History"] = { act = function(game) game.press("History") end },
  ["the button for the loot"] = { act = function(game) game.pressList() end },
  ["the door of a dungeon"] = { isPaused = false, act = function(game)
    game.goTo(STRATHOLME)
    expectEqual("behind the door", game.look(), "")
  end },
  ["another word on the button"] = { isPaused = true, act = function(game) game.goTo(STRATHOLME) end },
  ["the whole interface goes"] = { act = function(game) game.uiParent:Hide() end, undo = function(game)
    game.uiParent:Show()
    game.mouse.focus = nil -- the same piece appears under the mouse
  end },
  ["another text size"] = { act = function(game) game.choose("gigantic") end },
  ["colorblind mode"] = { act = function(game) game.trigger(nil, "colorblindMode") end },
  ["auction prices switched on"] = { act = function(game) game.switchTSM(true) end },
  ["a very large amount"] = { isPaused = false, act = function(game) game.lootCoins(900000 * GOLD) end },
  ["the 100th hour"] = { isPaused = false, act = function(game) game.pass(100 * 3600) end },
}
for name, way in pairs(WAYS) do
  for _, isPaused in ipairs({ false, true }) do
    if way.isPaused == nil or way.isPaused == isPaused then
      local game = startFive({ market = function(tsm) tsm.run() end })
      game.pass(60)
      if isPaused then game.press("Pause") end
      name = name .. (isPaused and ", paused" or "")
      game.open("Poor")
      if not isPaused then game.loot(CLOTH) end
      game.lit = nil
      way.act(game)
      assert(not game.isOpen(), name .. ": the list stays")
      if way.undo then way.undo(game) end
      game.wait(1) -- with the mouse in the same place
      expectClosed(name, game)
      game.mouse.leave()
      game.open("Rare") -- and it can be opened again
    end
  end
end

do -- the player drags the window by a piece
  local game = startFive()
  game.open("Poor")
  expectEqual("what a drag on the bar moves", game.mouse.drag(), game.window)
  assert(game.window.isMoving and not game.isOpen(), "the list stays during a drag")
  game.window.scripts.OnDragStop(game.window)
  game.wait(1)
  expectClosed("after a drag by a piece", game)
end

do -- the mouse leaves both, for a shorter and for a longer time
  local items = {}
  for id = 101, 120 do items[id] = { 1, id } end
  local game = startFive({ items = items })
  for id = 101, 120 do game.loot(id) end
  game.open("Common")
  game.mouse.move(game.list)
  game.mouse.turn(-1)
  game.mouse.turn(-1)
  local read = game.read()
  game.wait(5)
  for _ = 1, 3 do
    game.mouse.leave()
    game.wait(0.3)
    game.mouse.move(game.list)
    game.wait(0.1)
    expectEqual("the mouse away for 0.3 seconds", game.read(), read)
  end
  -- While the scroll bar is dragged, the mouse may be anywhere.
  game.mouse.isHeld = true
  game.mouse.leave()
  game.wait(5)
  expectEqual("with the button held", game.read(), read)
  game.mouse.isHeld = false
  game.wait(0.3)
  expectEqual("just let go", game.read(), read)
  game.wait(0.1)
  expectClosed("left", game)
  -- But not while another window is dragged.
  game.open("Common")
  game.mouse.leave()
  game.mouse.isHeld, game.ns.isDragging = true, true
  game.wait(0.4)
  game.mouse.isHeld, game.ns.isDragging = false, false
  expectClosed("another window is dragged", game)
end

do -- a zone that changes nothing for a paused session leaves the list there
  local game = startFive()
  game.pass(60)
  game.press("Pause")
  local read = game.open("Poor")
  game.walk("Elwynn Forest")
  game.goTo({ "Westfall" })
  expectEqual("another zone in a pause", game.read(), read)
end

-- Head, lines and sentences

-- Nothing of the tracker below shines through the list. The ground of the game's tooltip template is not solid,
-- whatever color it gets, so the list has one of its own inside the border, and that of the template is not there.
do
  local game = start()
  game.loot(SWORD)
  game.open("Rare")
  expectEqual("the ground of the template, which would lie over ours", game.list.backdrop, "0 0 0 0")
  local grounds = {}
  for _, object in ipairs(game.created) do
    if object.parent == game.list and object.color then table.insert(grounds, object) end
  end
  expectEqual("how many grounds", #grounds, 1)
  local ground = grounds[1]
  expectEqual("its color, without an alpha and so solid", ground.color, "0.086 0.082 0.09")
  expectEqual("below everything else", ground.layer .. " " .. ground.sublevel, "BACKGROUND -8")
  assert(ground:IsVisible() and (ground.alpha or 1) == 1, "the ground is not there")
  local left, right, top, bottom = game.edgesOf(game.list)
  local groundLeft, groundRight, groundTop, groundBottom = game.edgesOf(ground)
  expectNear("its left edge", groundLeft - left, 3)
  expectNear("its right edge", right - groundRight, 3)
  expectNear("its upper edge", top - groundTop, 3)
  expectNear("its lower edge", groundBottom - bottom, 3)
end

do
  local game = start({ items = { [21] = { 0, 2 * SILVER, "Cracked Jaw" }, [22] = { 0, 10 * SILVER, "Old Bone" },
    [23] = { 3, 30 * SILVER, "Blue Sword" } } })
  game.loot(21, 7)
  game.loot(22)
  game.lootCoins(16 * SILVER)
  game.loot(21, 5)
  game.loot(22, 2)
  game.loot(23)
  expectEqual("Poor", game.open("Poor"), "Poor 54% 5400c\nSell Price\nOld Bone x3 3000c\nCracked Jaw x12 2400c")
  expectEqual("a single blue item", game.open("Rare"), "Rare 30% 3000c\nSell Price\nBlue Sword 3000c")
  expectEqual("coins", game.open("Coins"), "Coins 16% 1600c\nOnly looted coins count, not quests or sales.")
end

do -- two without a vendor price, and two with the same value and the same name
  local game = start({ items = { [31] = { 2, 0, "Ancient Map" }, [32] = { 2, 500, "Belt" }, [33] = { 2, 250, "Apron" },
    [34] = { 2, 500, "Belt" }, [35] = { 2, 0, "Zebra Hide" } } })
  for _, id in ipairs({ 35, 34, 31, 32 }) do game.loot(id) end
  game.loot(33, 2)
  expectEqual("the order", game.open("Uncommon"), "Uncommon 100% 1500c\nSell Price\nApron x2 500c\nBelt 500c\n"
    .. "Belt 500c\nAncient Map No sell price\nZebra Hide No sell price")
end

do -- when the list has a scroll bar
  local items = {}
  for id = 101, 120 do items[id] = { 1, id, "Kind " .. id } end
  local game = start({ items = items })
  for id = 101, 108 do game.loot(id) end
  local scrollBar = game.scrollBox.scrollBar
  game.open("Common")
  expectEqual("with eight", #game.scrollBox.getRows(), 8)
  assert(scrollBar.parent == game.scrollBox.parent and not scrollBar:IsVisible(), "a scroll bar with eight")
  game.mouse.leave()
  game.wait(1)
  for id = 109, 120 do game.loot(id) end
  game.open("Common")
  expectEqual("with twenty", #game.scrollBox.getRows(), 8)
  assert(scrollBar:IsVisible(), "no scroll bar with twenty")
end

do -- shares that are close to all and to nothing
  local game = start()
  game.lootCoins(998)
  game.loot(FANG, 2)
  expectEqual("99.8%", game.open("Coins"), "Coins 99% 998c\nOnly looted coins count, not quests or sales.")
  expectEqual("the rest", game.open("Poor"), "Poor < 1% 2c\nSell Price\nItem 8 x2 2c")
end

do -- names and pictures that are not there yet, right after a login
  local game = start({ items = {
    [41] = { 2, 300, "Cloak" }, [42] = { 2, 200, "Gloves of a very long name indeed, by far" },
    [43] = { 2, 100, "Vest" }, [44] = { 1, 100, "Silk" },
  } })
  for id = 41, 44 do game.loot(id, 2) end
  local items = game.known
  game = newGame(game.leave(), "reload", {
    items = items, unloaded = { [41] = true, [42] = true, [43] = true, [44] = true },
  })
  game.press("Pause")
  expectEqual("without names", game.open("Uncommon"),
    "Uncommon 86% 1200c\nSell Price\nLoading... x2 600c\nLoading... x2 400c\nLoading... x2 200c")
  local width = game.list:GetWidth()
  expectEqual("who waits for names", game.countListeners(), 1)
  game.answer(42)
  game.answer(43, true)
  game.nextFrame()
  expectEqual("with a name", game.read(), "Uncommon 86% 1200c\nSell Price\nLoading... x2 600c\n"
    .. "Gloves of a very long name i... x2 400c\nLoading... x2 200c")
  game.answer(44) -- of another piece
  game.nextFrame()
  expectEqual("the name of another piece", game.open("Common"), "Common 14% 200c\nSell Price\nSilk x2 200c")
  game.answer(41)
  game.nextFrame()
  expectEqual("back at the first piece", game.open("Uncommon"), "Uncommon 86% 1200c\nSell Price\nCloak x2 600c\n"
    .. "Gloves of a very long name i... x2 400c\nLoading... x2 200c")
  expectEqual("nothing moves for a name", game.list:GetWidth(), width)
  expectEqual("nobody waits any more", game.countListeners(), 0)
  game.unloaded[43] = nil
  game.mouse.leave()
  game.wait(1)
  assert(game.open("Uncommon"):find("Vest x2 200c$"), "one that was refused is asked for at the next opening")
end

-- Both prices

do
  local function play(isOn)
    local game = start({
      items = { [51] = { 1, 1 * SILVER, "Wool" }, [52] = { 1, 1 * SILVER, "Linen" }, [53] = { 1, 0, "Recipe" },
        [54] = { 1, 0, "Old Letter" }, [55] = { 0, 50, "Claw" } },
      market = function(tsm)
        tsm.run()
        tsm.prices["i:" .. linkOf(51)], tsm.prices["i:" .. linkOf(53)] = 8 * SILVER, 3 * SILVER
      end,
    })
    game.switchTSM(isOn)
    for id = 51, 55 do game.loot(id, 2) end
    game.lootCoins(2 * SILVER)
    return game
  end
  local game = play(true)
  expectEqual("both prices", game.open("Common"), "Common 57% 400c 2400c\nVendor Auction\nWool x2 200c 1600c\n"
    .. "Linen x2 200c 200c\nRecipe x2 No sell price 600c\nOld Letter x2 No sell price No price")
  expectEqual("gray items", game.open("Poor"), "Poor 14% 100c 100c\nVendor Auction\nClaw x2 100c 100c")
  expectEqual("coins have one price", game.open("Coins"),
    "Coins 29% 200c\nOnly looted coins count, not quests or sales.")
  local second = game.amountOf("Auction")
  expectEqual("the sums of both columns", second, 2400 + 100 + 200)
  game.switchTSM(false)
  -- What was worth more at the auction house still comes first of two that are equal.
  expectEqual("with them off again", game.open("Common"), "Common 57% 400c\nSell Price\nWool x2 200c\nLinen x2 200c\n"
    .. "Recipe x2 No sell price\nOld Letter x2 No sell price")
end

-- Pieces that have a sentence in place of lines

do
  local game = start()
  game.fire("CHAT_MSG_MONEY", "Your share of the loot is 5 Silver.", "Anna")
  expectEqual("a share of a group", game.open("Coins"),
    "Coins 100% 500c\nCoins include your group share.\nOnly looted coins count, not quests or sales.")
  game = newGame(OLDER, "reload", { unloaded = newUnloaded() })
  expectEqual("without a known rarity", game.open("unknown"),
    "Items 60% 15000c\nSell Price\nLooted before GoldStacks kept the rarity.")
  game.answer(SWORD)
  game.nextFrame()
  expectEqual("a rarity that comes meanwhile", game.look(), STRIPED)
  game.mouse.leave()
  game.wait(1)
  game.lit = nil
  expectEqual("and after that", game.settle(), "Coins 86.4, Rare 112.3, unknown 216.0")
  -- As a saved session of which only the sums of its rarities are left
  game = startFive()
  game.session().itemSums = nil
  expectEqual("without its items", game.open("Uncommon"), "Uncommon 20% 10000c\nSell Price\n"
    .. "These items were deleted. Only your last 100 sessions keep theirs.")
end

-- Nothing moves while a list is open

do -- new loot meanwhile
  local game = startFive()
  game.pass(50)
  local bar, read = game.look(), game.open("Uncommon")
  game.lit = "Uncommon"
  game.loot(BELT, 3)
  game.loot(CLOTH, 10)
  game.loot(STAFF)
  game.wait(12)
  expectEqual("the bar while reading", game.settle(), bar)
  expectEqual("the list while reading", game.read(), read)
  expectEqual("the amounts while reading", game.amounts(), "10000 79000 89000")
  expectEqual("the next piece, as it was read", game.open("Common"), "Common 20% 10000c\nSell Price\nItem 2 x5 10000c")
  game.mouse.leave()
  game.wait(0.4)
  game.lit = nil
  assert(not game.isOpen() and game.isGliding(), "the bar does not glide to what is new")
  game.look()
  expectEqual("the bar after reading", game.settle(),
    "Coins 24.0, Poor 50.4, Common 122.4, Uncommon 182.4, Rare 204.0, Epic 216.0")
  expectEqual("the list after reading", game.open("Uncommon"), "Uncommon 28% 25000c\nSell Price\nItem 3 x5 25000c")
end

do -- the price of a late item meanwhile
  local game = startFive({ unloaded = { [CROWN] = true } })
  game.loot(CROWN, 2)
  local bar, read = game.look(), game.open("Poor")
  game.answer(CROWN)
  game.nextFrame()
  expectEqual("the amounts with the price", game.amounts(), "10000 50000 60000")
  expectEqual("the bar with the price", game.settle(), bar)
  expectEqual("the list with the price", game.read(), read)
  game.mouse.leave()
  game.wait(0.4)
  game.lit = nil
  assert(game.settle():find("Legendary 216.0$"), "the new piece is missing")
  expectEqual("its list", game.open("Legendary"), "Legendary 17% 10000c\nSell Price\nItem 6 x2 10000c")
end

-- What the mouse can do on the list

do
  local items = {}
  for id = 101, 120 do items[id] = { 1, 1000 - id, "Kind " .. id } end
  local game = startFive({ items = items, market = function(tsm) tsm.run() end })
  game.switchTSM(true)
  for id = 101, 120 do game.loot(id) end
  game.options.isInFight = true
  local mouse = game.mouse
  local function firstLine() return game.scrollBox.getRows()[1].name.text end
  game.pointAtPiece(3)
  expectEqual("the wheel before the list is open", mouse.turn(1), nil)
  mouse.leave()
  game.open("Common")
  expectEqual("at the top", firstLine(), "Item 2")
  expectEqual("the wheel at the upper end", mouse.turn(1), nil)
  expectEqual("still at the top", firstLine(), "Item 2")
  mouse.turn(-1)
  expectEqual("one line for one notch on the piece", firstLine(), "Kind 101")
  local head
  for _, object in ipairs(game.created) do
    if object.text == "Auction" and object.parent.parent.parent == game.list then head = object end
  end
  for name, place in pairs({
    ["a line"] = { game.scrollBox }, ["the head"] = { game.list, -80, -game.list:GetHeight() / 2 + 10 },
    ["Auction"] = { head }, ["the lower edge"] = { game.list, 0, game.list:GetHeight() / 2 - 2 },
    ["the scroll bar"] = { game.scrollBox.scrollBar },
  }) do
    mouse.move(unpack(place))
    expectEqual("the wheel on " .. name, mouse.turn(-1), nil)
    expectEqual("one line down on " .. name, firstLine(), "Kind 102")
    expectEqual("the wheel back on " .. name, mouse.turn(1), nil)
    expectEqual("one line up on " .. name, firstLine(), "Kind 101")
  end
  local scrollBar = game.scrollBox.scrollBar
  scrollBar.clickArrow(1)
  expectEqual("one line down with the lower arrow of the scroll bar", firstLine(), "Kind 102")
  expectEqual("and none of the lines is cut", #game.scrollBox.getRows(), 8)
  scrollBar.clickArrow(-1)
  expectEqual("one line up with the upper arrow", firstLine(), "Kind 101")
  for _ = 1, 30 do expectEqual("the wheel down to the end", mouse.turn(-1), nil) end
  expectEqual("after the last notch", firstLine(), "Kind 113")
  game.open("Coins")
  expectEqual("where nothing can scroll", mouse.turn(-1), nil)
  mouse.move(game.list)
  expectEqual("and on that list", mouse.turn(-1), nil)
  mouse.leave()
  expectEqual("beside it", mouse.turn(-1), "camera")
end

do -- a line: its light, its tooltip and its letters
  local game = startFive()
  local mouse, tooltip = game.mouse, game.tooltip
  game.open("Poor")
  local row, other = unpack(game.scrollBox.getRows())
  local function countStrips()
    local count = 0
    for _, object in ipairs(game.created) do
      if object.covers and rawget(object.covers, "parent") == game.scrollBox and object:IsVisible()
        and object.alpha == 0.2 then
        assert(object.covers == mouse.focus, "another line is lit")
        count = count + 1
      end
    end
    return count
  end
  expectEqual("no line is lit", countStrips(), 0)
  mouse.move(row)
  expectEqual("one line is lit", countStrips(), 1)
  assert(tooltip.text:find("^<item:1>"), "the tooltip of another item: " .. tooltip.text)
  local function expectBeside(name, isRight)
    local left, right, top = tooltip.see(game.edgesOf, game.uiParent)
    local listLeft, listRight, listTop = game.edgesOf(game.list)
    expectEqual(name .. ", beside the list", isRight and left - listRight or listLeft - right, 4)
    expectEqual(name .. ", upper edges in line", top, listTop)
  end
  expectBeside("a tooltip", true)
  mouse.move(other)
  expectEqual("still one line is lit", countStrips(), 1)
  assert(tooltip.text:find("^<item:8>"), "the tooltip did not change")
  for _, line in ipairs({ row, other }) do
    expectEqual("a name is white", line.name.font, "GoldStacksFontHighlight")
    expectEqual("its count is gold", line.count.font, "GoldStacksFontNormal")
    expectEqual("its border", line.border.tint, "0.6 0.6 0.6")
    assert(line.icon.file == "icon 1" or line.icon.file == "icon 8", "another picture")
  end
  game.open("Common")
  assert(not tooltip.text and countStrips() == 0, "the line of another piece is still lit")
  -- At the right edge of the screen it hangs on the left.
  mouse.leave()
  game.wait(1)
  game.window.points = { TOPRIGHT = { relativeTo = game.uiParent, relativePoint = "TOPRIGHT", x = 0, y = 0 } }
  game.open("Poor")
  mouse.move(game.scrollBox.getRows()[1])
  expectBeside("a tooltip at the right edge", false)
end

do -- the list lies over Reset, and the player clicks there
  local game = startFive()
  game.pass(60)
  game.open("Poor")
  local session, resets = game.session(), game.window.resetButton
  local left, right, top, bottom = game.edgesOf(resets)
  local listLeft, listRight, listTop, listBottom = game.edgesOf(game.list)
  assert(left >= listLeft and right <= listRight and top <= listTop and bottom < listTop, "the list is elsewhere")
  for _, object in ipairs({ game.window.mainButton, resets, game.scrollBox.getRows()[1], game.scrollBox }) do
    game.mouse.move(object)
    local _, _, objectTop = game.edgesOf(object)
    if objectTop > listBottom then
      expectEqual("what hears of a click", game.mouse.click(), game.list)
      expectEqual("what a drag moves", game.mouse.drag(), nil)
    end
  end
  assert(game.list.scripts.OnClick == nil and game.list.scripts.OnMouseDown == nil and not game.list.dragButton,
    "the list does something with a click")
  assert(game.session() == session and session.runningSince and #game.history() == 0, "the session has ended")
  assert(game.isOpen(), "the list closes with a click")
  game.mouse.move(game.scrollBox.getRows()[1])
  game.pointAtPiece(1)
  expectEqual("a press on a piece while a list is open", game.mouse.find("clicks"), game.window)
end

-- An error while the list opens: no list, nothing that runs, and a bar that moves. The next try can go well.
for _, name in ipairs({ "readLoot", "listItems", "askItem", "awaitItems", "measureFrame", "getRowHeight" }) do
  local game = startFive()
  local original = game.ns[name]
  game.ns[name] = function() error("broken by the test") end
  game.pointAtPiece(2)
  local isWithoutError, message = pcall(game.wait, 0.2)
  assert(not isWithoutError and message:find("broken by the test", 1, true), "another error than that in " .. name)
  assert(not game.isOpen() and game.countTickers() == 1, "something stays after an error in " .. name)
  game.lit = "Poor"
  game.loot(SWORD, 20)
  assert(game.isGliding(), "the bar stands still after an error in " .. name)
  game.settle()
  game.ns[name] = original
  game.mouse.leave()
  game.lit = nil
  game.look()
  game.open("Poor")
  game.mouse.leave()
  game.wait(0.4)
  expectClosed("after an error in " .. name, game)
end

do -- an error in the counting has left a piece whose items nobody knows
  local game = startFive()
  game.session().itemSums["item:3"] = nil
  game.pointAtPiece(4)
  game.wait(1)
  expectClosed("a piece that the list does not know", game)
end

-- Its place on the screen, and its size

local function getListHeight(rows, scale)
  return 8 + (14 * scale + 4) + (10 * scale + 4) + 8 + rows * math.max(24, math.ceil(14 * scale + 8)) + 8
end
for _, screen in ipairs({ { 1024, 768 }, { 1920, 1080 } }) do
  for size, scale in pairs({ medium = 1, gigantic = 2 }) do
    for _, count in ipairs({ 1, 8, 30 }) do
      local items = {}
      for id = 201, 200 + count do items[id] = { 2, 1000 + id, "An item with a name " .. id } end
      local game = start({ screen = screen, items = items })
      game.choose(size)
      game.lootCoins(5 * SILVER)
      game.loot(SWORD)
      for id = 201, 200 + count do game.loot(id) end
      game.look()
      local width, height = game.window.width, game.window.height
      for _, x in ipairs({ 0, (screen[1] - width) / 2, screen[1] - width }) do
        for _, top in ipairs({ screen[2], (screen[2] + height) / 2, height }) do
          game.window.points = { TOPLEFT = {
            relativeTo = game.uiParent, relativePoint = "BOTTOMLEFT", x = x, y = top,
          } }
          local name = ("%d lines at %g %g of %d by %d, %s"):format(count, x, top, screen[1], screen[2], size)
          local _, _, boxTop, boxBottom = game.edgesOf(game.barBox)
          local below, above = boxBottom - 4, screen[2] - 4 - boxTop
          local highest = getListHeight(math.min(8, count), scale)
          local isBelow = highest <= below or highest > above and below >= above
          local room = isBelow and below or above
          for index, piece in ipairs({ "Uncommon", "Coins", "Rare" }) do
            game.open(piece)
            local left, right, upper, lower = game.edgesOf(game.list)
            expectNear(name .. ", at the bar", isBelow and upper or lower, isBelow and boxBottom or boxTop)
            expectNear(name .. ", left and right", left, math.max(4, math.min(x + 6, screen[1] - 4 - (right - left))))
            if index == 1 then
              local rows = #game.scrollBox.getRows()
              local fits = math.floor((room - getListHeight(0, scale)) / math.max(24, math.ceil(14 * scale + 8)))
              expectEqual(name .. ", how many lines", rows, math.min(count, 8, math.max(3, fits)))
              expectNear(name .. ", its height", upper - lower, getListHeight(rows, scale))
            end
            if room >= getListHeight(3, scale) then
              assert(lower >= 4 - 1e-6 and upper <= screen[2] - 4 + 1e-6, name .. ": beyond the screen")
            end
            assert(left >= 4 and right <= math.max(screen[1] - 4, 4 + right - left), name .. ": beyond the side")
          end
          game.mouse.leave()
          game.wait(0.4)
          game.lit = nil
        end
      end
    end
  end
end

-- However many kinds there are, an opening asks for the width of each name once at most, and for that of a sum only
-- once for all with as many digits of each coin.
do
  local items, sums, total, forms, formCount = {}, {}, 0, {}, 0
  local function addForm(copper)
    local form = ("%d %d %d"):format(#tostring(math.floor(copper / GOLD)), #tostring(math.floor(copper / 100) % 100),
      #tostring(copper % 100))
    if not forms[form] then forms[form], formCount = true, formCount + 1 end
  end
  for id = 1001, 1500 do
    local copper = id * id * id % 7919 * (id % 7 == 0 and 100000 or 7)
    items[id] = { id % 6, copper, ("x"):rep(id % 30) .. id }
    sums["item:" .. id] = ("%d %d 0 %d"):format(id % 6, copper, id % 40 + 1)
    total = total + copper
    addForm(copper)
  end
  local saved = start():leave()
  saved.character.session.items, saved.character.session.itemSums = total, sums
  local game = newGame(saved, "reload", { items = items })
  game.settle()
  game.pointAtPiece(2)
  game.widthCount = 0
  game.wait(0.2)
  assert(game.isOpen(), "no list of 500 kinds")
  -- The rest are the heads, the words in place of a sum and the counts, which do not grow with the kinds.
  assert(game.widthCount <= 500 + formCount + 45, ("%d widths for 500 kinds with %d forms"):format(game.widthCount,
    formCount))
end

-- A long play: whatever a session has, the lines of each list make its sum, the sums make Total, and the same for the
-- second values.
do
  local items, prices = {}, {}
  for id = 301, 360 do
    items[id] = { random(6) - 1, random(4) == 1 and 0 or random(3) * random(20000), "Thing " .. random(40) }
    if random(2) == 1 then prices["i:" .. linkOf(id)] = random(50000) end
  end
  for play = 1, 12 do
    local game = start({ items = items, market = function(tsm)
      tsm.run()
      for item, price in pairs(prices) do tsm.prices[item] = price end
    end })
    game.switchTSM(play % 3 > 0)
    for _ = 1, random(60) do
      if random(6) == 1 then game.lootCoins(random(5000)) else game.loot(300 + random(60), random(9)) end
    end
    local total, second = 0, 0
    for name in game.settle():gmatch("(%w+) [%d%.]+") do
      local read = game.open(name)
      local sum = tonumber(read:match(" (%d+)c"))
      total, second = total + sum, second + (tonumber(read:match("^[^\n]* %d+c (%d+)c")) or sum)
      if name ~= "Coins" then
        local vendorSum, secondSum, last, seen = 0, 0, math.huge, {}
        repeat
          local before = #seen
          for _, row in ipairs(game.scrollBox.getRows()) do
            if not seen[row.line] then
              seen[row.line] = true
              table.insert(seen, row)
              local vendor = tonumber(row.vendor.text:match("^(%d+)c$")) or 0
              assert(vendor <= last, "a more valuable item further down in " .. name)
              last = vendor
              vendorSum = vendorSum + vendor
              secondSum = secondSum + (tonumber((row.second.text or ""):match("^(%d+)c$")) or 0)
            end
          end
          for _ = 1, 8 do game.mouse.turn(-1) end
        until #seen == before
        expectEqual("the lines of " .. name, vendorSum, sum)
        if play % 3 > 0 then
          expectEqual("the second values of " .. name, secondSum, tonumber(read:match("^[^\n]* %d+c (%d+)c")))
        end
      end
    end
    expectEqual("all lists together", ("%d"):format(total), game.amounts():match("%d+$"))
    for quality = 0, 5 do -- what no vendor buys is in no list if nothing else of its rarity is worth anything
      if (game.session().raritySums[quality] or 0) == 0 then
        for _, sum in pairs(game.session().itemSums) do
          local ownQuality, more = sum:match("^(%d) 0 (%d+)")
          if tonumber(ownQuality) == quality then second = second + more end
        end
      end
    end
    if play % 3 > 0 then expectEqual("all second values together", second, game.amountOf("Auction")) end
  end
end

-- A long play: whatever is looted in whatever order, at every moment of a glide the pieces stand in their order without
-- a gap, and once it is over none is narrower than 12.
do
  local game, glides = start(), 0
  for step = 1, 1500 do
    local what = random(20)
    if what <= 8 then
      if what == 1 then game.lootCoins(random(50) * SILVER) else game.loot(random(8), random(20)) end
    elseif what <= 16 then
      if game.isGliding() then glides = glides + 1 end
      game.glide(random(9) / 10)
    elseif what == 17 then
      game.press("Pause")
      game.look()
      game.press("Resume")
    elseif what == 18 then
      game.toggle()
      game.loot(random(8))
      game.toggle()
    elseif what == 19 and step % 10 == 0 then
      game.pass(60)
      game.press("Reset")
      game.press("Start")
    end
    game.look()
    if step % 5 == 0 then
      local from = 0
      for right in game.settle():gmatch("[%d%.]+") do
        assert(tonumber(right) - from >= LEAST - 0.11, "a piece that is too narrow: " .. game.look())
        from = tonumber(right)
      end
    end
  end
  assert(glides > 200, "the bar hardly ever glides: " .. glides)
end

-- A saved session in the tracker

-- Farms and presses Reset: coins, then { [number of an item] = how many }, for as many minutes. Returns its entry.
local function save(game, minutes, coins, items)
  if not game.session() then game.press("Start") end
  if coins > 0 then game.lootCoins(coins) end
  for id, count in pairs(items or {}) do game.loot(id, count) end
  game.pass(minutes * 60)
  game.press("Reset")
  return game.history()[1]
end
-- A game with two saved sessions and the history open: in Stranglethorn Vale 42 minutes, 1 gold in coins and 2 in
-- items, and then in Duskwood 30 minutes with 20 silver in coins
local function startSaved(options, minutes)
  options = options or {}
  options.place = options.place or { "Stranglethorn Vale" }
  local game = start(options)
  save(game, minutes or 42, 1 * GOLD, { [JAW] = 5, [BELT] = 2 })
  game.walk("Duskwood")
  save(game, 30, 20 * SILVER)
  game.press("History")
  game.takeSounds()
  return game
end
local VALE, DUSKWOOD = 2, 1 -- their places in the list

local WHOLE = "Saved Session\n42800c per hour\nStranglethorn Vale\n12/21/26 42 Min Anna\nCoins 10000c\nItems 20000c\n"
  .. "Sell Price\nTotal 30000c\n"
local WHOLE_BAR = "Coins 72.0, Poor 144.0, Uncommon 216.0"
local NO_SESSION = "Gold per Hour\nNo session\nStart one to count your gold.\nCoins (gray)\nItems (gray)\nSell Price\n"
  .. "Total (gray)\n[Start] [Reset] [History]"

-- Whether a small tracker has the picture of the arrow that makes it large, and a large one the other
local function expectArrow(name, game)
  local isSmall = game.window.state.isSmall == true
  expectEqual(name .. ", the arrow", game.window.sizeButton.MaximizeButton:IsShown(), isSmall)
  expectEqual(name .. ", the other arrow", game.window.sizeButton.MinimizeButton:IsShown(), not isSmall)
  expectEqual(name .. ", the small form", game.window.smallBody:IsShown(), isSmall)
end

do -- all that is known of a saved session, while none runs
  local game = startSaved()
  game.clickSaved(VALE)
  expectEqual("everything about it", game.readTracker(), WHOLE .. "No session running\n[Back]")
  expectEqual("its bar", game.settle(), WHOLE_BAR)
  assert(not game.isGliding(), "the bar glides")
  expectEqual("the list at a piece of it", game.open("Uncommon"), "Uncommon 33% 10000c\nSell Price\nItem 3 x2 10000c")
  game.look()
  game.mouse.leave()
  game.wait(1)
  game.lit = nil
  game.clickSaved(DUSKWOOD)
  expectEqual("one with coins only", game.readTracker(), "Saved Session\n4000c per hour\nDuskwood\n"
    .. "12/21/26 30 Min Anna\nCoins 2000c\nItems 0c\nSell Price\nTotal 2000c\nNo session running\n[Back]")
  game.press("Back")
  expectEqual("back without a session", game.readTracker(),
    "Gold per Hour\nSession saved\n4000c per hour\nCoins (gray) 2000c\nItems (gray) 0c\nSell Price\n"
      .. "Total (gray) 2000c\n[Start] [Reset] [History]")
  game.press("History")
  game.toggle()
end

do -- only the total is known, and nothing there is "--"
  local saved = startSaved():leave()
  local entry = saved.account.history[VALE]
  entry.coins, entry.hasShare, entry.raritySums, entry.itemSums, entry.lines = nil, nil, nil, nil, nil
  entry.isIncomplete = true
  local game = newGame(saved, "login", { market = function(tsm) tsm.run() end })
  game.switchTSM(true)
  game.toggle()
  game.toggle()
  game.press("History")
  game.clickSaved(VALE)
  local TOTAL_ONLY = "Saved Session\n42800c per hour\nStranglethorn Vale\nAn older version saved only the total.\n"
    .. "12/21/26 42 Min Anna Incomplete\nCoins (gray)\nItems (gray)\nSell Price\nTotal 30000c\n"
  expectEqual("from an older version", game.readTracker(), TOTAL_ONLY .. "Auction (gray)\nNo session running\n[Back]")
  assert(not game.hasBar(), "a bar of a session of which only the total is known")
  game.mouse.move(game.barBox.parent, 0, -40)
  game.wait(1)
  assert(not game.isOpen(), "a list where there is no bar")
  entry = game.history()[DUSKWOOD]
  entry.secondMore = "damaged"
  game.clickSaved(DUSKWOOD)
  assert(game.readTracker():find("\nTotal 2000c\nAuction (gray)\n", 1, true), "a damaged auction value")
  game.switchTSM(false)
  game.clickSaved(VALE)
  expectEqual("from an older version, auction prices off", game.readTracker(),
    TOTAL_ONLY .. "No session running\n[Back]")
end

do -- saved where only coins are counted, and looked at there and elsewhere
  local game = startSaved({ texts = KOREAN })
  game.press("History")
  save(game, 60, 0) -- nothing, so nothing is saved
  game.press("Start")
  game.fire("CHAT_MSG_MONEY", "아이템을 획득했습니다: 50 실버", "Anna")
  game.pass(3600)
  game.press("Reset")
  game.press("History")
  game.clickSaved(1)
  local COINS_ONLY = "Saved Session\n5000c per hour\nDuskwood\n12/21/26 1 Hr Anna Incomplete\nCoins 5000c\n"
  local REST = "Total 5000c\nNo session running\n[Back]"
  expectEqual("only coins", game.readTracker(), COINS_ONLY .. "Items (gray)\nNot counted in this language\n" .. REST)
  expectEqual("the bar of it", game.settle(), "Coins 216.0")
  game = newGame(game.leave(), "login")
  game.press("History")
  game.clickSaved(1)
  expectEqual("only coins, in English", game.readTracker(), COINS_ONLY .. "Items 0c\nSell Price\n" .. REST)

  -- And the other way round: the items of a session from another language are there.
  game = newGame(startSaved():leave(), "login", { texts = KOREAN })
  game.press("History")
  game.clickSaved(VALE)
  expectEqual("items of another language", game.readTracker(), WHOLE .. "No session running\n[Back]")
end

do -- sessions with and without an auction value, and the switch for it meanwhile
  local function market(tsm)
    tsm.run()
    tsm.prices["i:" .. linkOf(BELT)] = 2 * GOLD
  end
  local game = start({ market = market, place = { "Stranglethorn Vale" } })
  save(game, 30, 20 * SILVER) -- without one
  game.switchTSM(true)
  save(game, 60, 1 * GOLD, { [BELT] = 2 })
  game.press("History")
  game.clickSaved(1)
  local place = game.place()
  local WITH = "Saved Session\n20000c per hour\nAuction 50000c\nStranglethorn Vale\n12/21/26 1 Hr Anna\nCoins 10000c\n"
    .. "Items 10000c\nSell Price\nTotal 20000c\nAuction 50000c\nNo session running\n[Back]"
  expectEqual("with an auction value", game.readTracker(), WITH)
  expectEqual("two columns", game.open("Uncommon"),
    "Uncommon 50% 10000c 40000c\nVendor Auction\nItem 3 x2 10000c 40000c")
  local _, _, top, bottom = game.edgesOf(game.saved.number)
  local _, _, windowTop = game.edgesOf(game.window)
  expectEqual("where the number stands", windowTop - (top + bottom) / 2, 41)
  game.lit = nil
  game.clickSaved(2)
  expectEqual("without an auction value", game.readTracker(), "Saved Session\n4000c per hour\nStranglethorn Vale\n"
    .. "12/21/26 30 Min Anna\nCoins 2000c\nItems 0c\nSell Price\nTotal 2000c\nAuction (gray)\nNo session running\n"
    .. "[Back]")
  expectEqual("the same size and place", game.place(), place)
  _, _, top, bottom = game.edgesOf(game.saved.number)
  expectEqual("the number in the middle of both lines", windowTop - (top + bottom) / 2, 49)
  game.clickSaved(1)
  game.open("Uncommon")
  game.switchTSM(false)
  assert(not game.isOpen(), "the list stays although the window changes its size")
  game.lit = nil
  game.mouse.leave()
  expectEqual("switched off meanwhile", game.readTracker(), (WITH:gsub("Auction 50000c\n", "")))
  expectEqual("one column", game.open("Uncommon"), "Uncommon 50% 10000c\nSell Price\nItem 3 x2 10000c")
  game.switchTSM(true)
  expectEqual("switched on meanwhile", game.readTracker(), WITH)
  expectEqual("still the same size and place", game.place(), place)
  -- One that was saved without an auction value has one column.
  game.lit = nil
  game.history()[1].secondMore = nil
  game.clickSaved(2)
  game.clickSaved(1)
  expectEqual("one column without an auction value", game.open("Uncommon"),
    "Uncommon 50% 10000c\nSell Price\nItem 3 x2 10000c")
  game.look()
end

do -- another text size and colorblind mode
  local game = startSaved()
  local before = game.place()
  game.clickSaved(VALE)
  expectEqual("the place after a click", game.place(), before)
  local read = game.readTracker()
  game.choose("gigantic")
  expectEqual("at 200%", game.readTracker(), read)
  game.choose(nil)
  game.isColorblind = true
  game.trigger(nil, "colorblindMode")
  expectEqual("in colorblind mode", game.readTracker(), (read:gsub("(%d)c", "%1 copper")))
  game.isColorblind = false
  game.trigger(nil, "colorblindMode")
  expectEqual("and without it", game.readTracker(), read)
  expectEqual("the same place after all of it", game.place(), before)
end

-- What takes a click there, and that looking changes nothing

do
  local game = startSaved()
  game.press("Start")
  local before = standIns.describe({ game.history(), game.session() })
  game.clickSaved(VALE)
  local clickable = {}
  for _, object in ipairs(game.created) do
    if object.takesClicks and object:IsVisible() then
      local top = object
      while top and top ~= game.window do top = rawget(top, "parent") end
      if top then table.insert(clickable, object) end
    end
  end
  for _, object in ipairs(clickable) do
    assert(object == game.window or object == game.saved.back or object == game.window.closeButton
      or object.width == 20 and object.parent.parent == game.window.body, "something else takes clicks")
  end
  expectEqual("how many take clicks", #clickable, 4) -- the arrow is a frame of the game with a button of its own
  for _, name in ipairs({ "mainButton", "resetButton", "playButton", "smallResetButton" }) do
    assert(not game.window[name]:IsVisible(), name .. " is there")
  end
  expectEqual("nothing has changed by looking", standIns.describe({ game.history(), game.session() }), before)

  -- The player clicks twice on Back.
  game.mouse.move(game.saved.back)
  expectEqual("the first click", game.mouse.click(), game.saved.back)
  local button = game.mouse.click()
  expectEqual("the second click", button.text, "History")
  assert(not game.GoldStacksHistory:IsVisible(), "the second click did not close the history")
  expectEqual("nothing has changed by two clicks", standIns.describe({ game.history(), game.session() }), before)
  assert(game.readTracker():find("^Gold per Hour\nFirst minute\n"), "the present is not there")
end

do -- All sessions are looked at again and again, in every way, and then the character logs out.
  local function play(isLooking)
    local game = startSaved()
    game.press("Start")
    for round = 1, 3 do
      game.lootCoins(500)
      game.loot(SWORD)
      if isLooking then
        for place = 1, 2 do
          game.clickSaved(place)
          game.pressList()
          for name in game.settle():gmatch("(%w+) [%d%.]+") do game.open(name) end
          game.lit = nil
          game.choose(round == 2 and "huge" or nil)
        end
        game.press("Back")
        game.choose(nil)
      end
    end
    return standIns.describe(game.leave().account.history)
  end
  expectEqual("every session after looking at it", play(true), play(false))
end

-- What the present session does meanwhile

for _, isPaused in ipairs({ false, true }) do
  local game = startSaved({ unloaded = { [CROWN] = true } })
  game.press("Start")
  game.lootCoins(50 * SILVER)
  game.loot(CROWN)
  game.pass(100)
  if isPaused then game.press("Pause") end
  game.clickSaved(VALE)
  local CURRENT = "Current session\n%s, 00:0%d:%d0\n[Back]"
  local word = isPaused and "Paused" or "Running"
  expectEqual("beside one that is " .. word, game.readTracker(), WHOLE .. CURRENT:format(word, 1, 4))
  assert(not game.window.light:IsVisible(), "a light behind a saved session")
  expectEqual("the button at the minimap", game.pointAtMinimap(), ("GoldStacks\n\nGold per Hour: 180000c (gold)\n"
    .. "%s: 1 Min (white)\nRetrieving item information (white)\n\n<Click to hide the gold tracker> (green)\n"
    .. "<Right-click for the options> (green)\n<Drag to move this button> (green)"):format(word))
  expectEqual("its pause sign", standIns.hasPauseSign(game, game.created), isPaused)
  game.pass(10)
  if not isPaused then
    game.lootCoins(10 * SILVER)
    game.loot(BELT)
  end
  game.answer(CROWN)
  game.nextFrame()
  expectEqual("loot and a price meanwhile, " .. word, game.readTracker(),
    WHOLE .. CURRENT:format(word, 1, isPaused and 4 or 5))
  expectEqual("the bar meanwhile, " .. word, game.look(), WHOLE_BAR)
  assert(not game.isGliding(), "the bar glides")
  expectEqual("what is counted, " .. word, game.session().coins .. " " .. game.session().items,
    isPaused and "5000 5000" or "6000 10000")
  game.press("Back")
  expectEqual("the amounts after Back, " .. word, game.amounts(), isPaused and "5000 5000 10000" or "6000 10000 16000")
  assert(not game.isGliding(), "the bar glides after Back")
  expectEqual("the bar after Back, " .. word, game.look(),
    isPaused and "Coins 108.0, Legendary 216.0" or "Coins 81.0, Uncommon 148.5, Legendary 216.0")
  local _, lights = game.readTracker():gsub("light", "")
  expectEqual("only the light of a session that runs, " .. word, lights, isPaused and 0 or 1)
end

do -- over 100 hours, and the clock goes on with every second
  local game = startSaved()
  game.press("Start")
  game.lootCoins(SILVER)
  game.pass(100 * 3600 - 2)
  game.clickSaved(VALE)
  local function expectClock(text)
    expectEqual("the clock", game.readTracker():match("Current session\n(.-)\n"), text)
  end
  expectClock("Running, 99:59:58")
  game.pass(1)
  expectClock("Running, 99:59:59")
  game.pass(1)
  expectClock("Running, 100:00:00")
  expectEqual("the saved one beside 100 hours", game.readTracker():sub(1, #WHOLE), WHOLE)
  expectEqual("its bar beside 100 hours", game.look(), game.settle())
  game.press("Back")
  assert(game.readTracker():find("\n100:00:00\n", 1, true), "the time after Back")
end

do -- another dungeon ends the present one, with a list at the bar of the saved one open
  local game = startSaved()
  game.press("Start")
  game.lootCoins(70 * SILVER)
  game.pass(1200)
  game.clickSaved(VALE)
  local list = game.open("Uncommon")
  local bar = game.look()
  game.goTo(STRATHOLME)
  expectEqual("the saved one after a door", game.readTracker(), WHOLE .. "Current session\nRunning, 00:00:03\n[Back]")
  expectEqual("its bar after a door", game.look(), bar)
  expectEqual("its list after a door", game.read(), list)
  expectEqual("how many are saved", #game.history() .. " " .. game.history()[1].copper, "3 7000")
  expectEqual("the line in the chat", game.said[#game.said],
    "GoldStacks: Your session was saved to the history. A new one started in Stratholme.")
  expectEqual("the row that is lit", game.litRows(), "Stranglethorn Vale")
  game.lit = nil
  game.press("Back")
  assert(not game.isOpen(), "the list stays after Back")
  expectEqual("the new session after Back", game.readTracker(), "Gold per Hour\nFirst minute\n00:00:03\n"
    .. "Your last session was saved.\nCoins 0c\nItems 0c\nSell Price\nTotal 0c\n[Pause] [Reset] [History] light")
end

do -- The lower left changes at the door itself and not only with the next second. And it stands at the lower edge of
  -- the buttons, or without a session in their middle, whatever it was before.
  local game = startSaved()
  local function readState()
    local _, _, top, bottom = game.edgesOf(game.saved.state)
    local _, _, buttonTop, buttonBottom = game.edgesOf(game.saved.back)
    return ("%s, %g above the lower edge of %g"):format(game.saved.state.text, bottom - buttonBottom,
      buttonTop - buttonBottom), top - bottom
  end
  for _ = 1, 2 do
    game.press("Start")
    game.lootCoins(SILVER)
    game.pass(300)
    game.clickSaved(VALE)
    expectEqual("the lower left with a session", readState(), "Running, 00:05:00, 0 above the lower edge of 22")
    game.zone, game.instance = STRATHOLME[1], { STRATHOLME[2], STRATHOLME[3] }
    game.fire("ZONE_CHANGED_NEW_AREA")
    expectEqual("the lower left at the door", readState(), "Running, 00:00:00, 0 above the lower edge of 22")
    VALE = VALE + 1 -- the place of the same session in the list
    game.press("Back")
    game.press("Reset")
    game.clickSaved(VALE)
    expectEqual("the lower left without a session", readState(), "No session running, 5 above the lower edge of 22")
    game.press("Back")
    game.walk("Duskwood")
  end
  VALE = 2
end

do -- paused, and in another dungeon a click on its button begins a new one
  local game = startSaved()
  game.press("Start")
  game.lootCoins(70 * SILVER)
  game.pass(1200)
  game.press("Pause")
  game.clickSaved(VALE)
  local read = game.readTracker()
  game.goTo(STRATHOLME)
  expectEqual("behind the door of a dungeon", game.readTracker(), read)
  expectEqual("nothing is saved by that", #game.history(), 2)
  game.press("Back")
  local now = game.readTracker()
  assert(now:find("\nStart saves this session first.\n.*\n%[Start%] %[Reset%]"), "after Back: " .. now)
end

do -- a list at the bar of a saved session stays while the character walks through doors with a paused one
  local game = startSaved()
  game.press("Start")
  game.lootCoins(70 * SILVER)
  game.pass(1200)
  game.press("Pause")
  game.clickSaved(VALE)
  local list = game.open("Poor")
  game.goTo(STRATHOLME)
  expectEqual("the list of a saved session after a door in a pause", game.read(), list)
end

do -- What the present one has does not show in the saved one: its width only as room, and no number of it is pale.
  local game = startSaved({ unloaded = { [CROWN] = true }, market = function(tsm) tsm.run() end })
  game.switchTSM(true)
  game.press("Start")
  game.lootCoins(900000 * GOLD)
  game.loot(CROWN)
  game.pass(3600)
  local place = game.place()
  local _, _, _, width = place:find("^(%S+) %S+, (%S+)")
  assert(tonumber(width) > 260, "the window is not wider for a large amount")
  local line = game.window.secondLine.sum
  expectEqual("the line Auction while a price is missing", line.alpha, 0.65)
  game.history()[VALE].secondMore = 100
  game.clickSaved(VALE)
  expectEqual("the place beside a large amount", game.place(), place)
  assert(line:IsVisible(), "no line Auction")
  expectEqual("the line Auction of a saved session", line.alpha, 1)
  for _, name in ipairs({ "Items", "Total" }) do
    for _, object in ipairs(game.created) do
      local row = object.text == name and rawget(object.parent, "copper") and object.parent
      if row and row.parent == game.window.body then
        expectEqual("the amounts of a saved session", row.copper.alpha .. row.silver.alpha .. row.gold.alpha, "111")
      end
    end
  end
  game.press("Back")
  expectEqual("the place after it", game.place(), place)
  expectEqual("pale again", line.alpha, 0.65)
end

do -- The window gets wider for the 100th hour of the present session. Number, place and facts stay in its middle, and
  -- bar and rows fill it as after another click.
  local game = startSaved({ texts = { QUEUED_STATUS_SUSPENDED = ("x"):rep(20) } })
  game.press("Start")
  game.pass(100 * 3600 - 1)
  game.clickSaved(VALE)
  local width = game.window.width
  local function expectMiddle()
    local left, right = game.edgesOf(game.window.content)
    for _, part in ipairs({ game.saved.number.parent, game.saved.zone.parent, game.saved.facts }) do
      local partLeft, partRight = game.edgesOf(part)
      expectNear("the middle of a part", partLeft + partRight, left + right)
    end
  end
  expectMiddle()
  game.pass(1)
  assert(game.window.width > width, "the window does not get wider")
  expectMiddle()
  assert(game.readTracker():find("\nRunning, 100:00:00\n", 1, true), "the time of the present session")
  -- The bar with all that answers to the mouse, and where every text of the tracker stands
  local function see()
    local places = { game.settle() }
    for _, object in ipairs(game.created) do
      local parent = object.text and object.text ~= "" and object.font and object:IsVisible() and object.parent
      while parent and parent ~= game.window.content do parent = rawget(parent, "parent") end
      if parent then
        local left, right, top = game.edgesOf(object)
        table.insert(places, ("%s %.2f %.2f %.2f"):format(object.text, left, right, top))
      end
    end
    return table.concat(places, "\n")
  end
  local seen = see()
  game.press("Back")
  game.clickSaved(VALE)
  expectEqual("everything after the 100th hour", seen, see())
end

do -- What is wider than the window gets smaller letters, and none of it is cut.
  local game = startSaved()
  local entry = game.history()[VALE]
  entry.zones = { { name = ("Long name "):rep(6), kind = "party", seconds = 2520 } }
  entry.zone, entry.character, entry.isIncomplete = entry.zones[1].name, ("W"):rep(40), true
  entry.copper, entry.coins = 999999999999, 999999999999 - 20000
  game.clickSaved(VALE)
  local left, right = game.edgesOf(game.window.content)
  for name, part in pairs({ place = game.saved.zone.parent, facts = game.saved.facts }) do
    local partLeft, partRight = game.edgesOf(part)
    expectNear("the left end of the " .. name, partLeft, left)
    expectNear("the right end of the " .. name, partRight, right)
    assert(part.scale < 1, "the letters of the " .. name .. " are not smaller")
  end
  local signLeft = game.edgesOf(game.saved.zone.front)
  local _, wordRight = game.edgesOf(game.saved.facts.word)
  assert(signLeft >= left - 1e-6 and wordRight <= right + 1e-6, "a part is outside of the window")
  game.clickSaved(DUSKWOOD)
  expectEqual("the letters of a short place", game.saved.zone.parent.scale, 1)
end

do -- pointing at Back, at the X and at the row
  local game = startSaved()
  local function readAt(part)
    game.mouse.leave()
    game.mouse.move(part)
    return game.tooltip.read()
  end
  game.clickSaved(VALE)
  expectEqual("Back without a session", readAt(game.saved.back),
    "TOPLEFT at BOTTOMLEFT 4 -4 Back to the gold tracker")
  game.press("Back")
  game.press("Start")
  game.clickSaved(VALE)
  expectEqual("Back beside a session that runs", readAt(game.saved.back), "TOPLEFT at BOTTOMLEFT 4 -4 "
    .. "Back to your current session\nIt has been counting all the time. (gold)")
  assert(readAt(game.window.closeButton):find("Your session keeps running.", 1, true), "the X of a saved session")
  game.press("Back")
  game.press("Pause")
  game.clickSaved(VALE)
  expectEqual("Back beside a paused session", readAt(game.saved.back), "TOPLEFT at BOTTOMLEFT 4 -4 "
    .. "Back to your current session\nIt is paused. (gold)")
  expectEqual("a click on it", game.mouse.click(), game.saved.back)
  expectEqual("its tooltip after the click", game.tooltip.text, nil)
end

do -- rarities of older loot that the game tells while a saved session is shown
  local old = copy(OLDER)
  old.account.history = startSaved():leave().account.history
  local game = newGame(old, "login", { unloaded = newUnloaded() })
  game.press("History")
  game.clickSaved(VALE)
  for _, id in ipairs(KINDS) do game.answer(id) end
  game.nextFrame()
  expectEqual("the bar of the saved one", game.look(), WHOLE_BAR)
  assert(not game.isGliding(), "the bar of a saved session glides")
  game.press("Back")
  expectEqual("the bar of the present one", game.look(), OLD_LOOT)
end

do -- 99 newer ones, so this one loses its items: what is shown stays, and the next click shows what is kept
  local game = startSaved()
  local kept, entry = #game.history()[VALE].lines, game.history()[VALE]
  assert(kept > 0 and entry.itemSums, "nothing is kept of the session")
  local function addNewer(index)
    game.ns.addEntry(game.history(), { startedAt = entry.startedAt + 90000 + index, zone = "Zone " .. index,
      character = "Anna", seconds = 60, copper = 1, isIncomplete = false, coins = 1, raritySums = {}, itemSums = {},
      lines = { "1 1" } })
  end
  for index = 1, 98 do addNewer(index) end
  game.press("History")
  game.press("History")
  game.GoldStacksHistory.list:ScrollToElementData(entry)
  game.clickSaved(100)
  local read = game.readTracker()
  local list = game.open("Uncommon")
  addNewer(99)
  game.ns.limitLists(game.history(), game.history()[1])
  assert(not entry.itemSums and entry.isDropped, "the session has lost nothing")
  expectEqual("the session that has lost its items", game.readTracker(), read)
  game.mouse.leave()
  game.wait(1)
  expectEqual("its list", game.open("Uncommon"), list)
  game.choose("huge")
  game.choose(nil)
  game.open("Coins") -- where the mouse was before, nothing opens, because that has closed the list
  expectEqual("its list after another text size", game.open("Uncommon"), list)
  game.press("Back")
  game.lit = nil
  game.press("History")
  game.press("History")
  game.GoldStacksHistory.list:ScrollToElementData(entry)
  game.clickSaved(101)
  expectEqual("the next click", game.readTracker(), read)
  expectEqual("its bar", game.settle(), WHOLE_BAR)
  game.open("Coins")
  expectEqual("its list with the next click", game.open("Uncommon"), "Uncommon 33% 10000c\nSell Price\n"
    .. "These items were deleted. Only your last 100 sessions keep theirs.")
end

-- Every way in and out

-- sounds: that it makes. closes: whether the tracker is closed then. isSmall: true if it is small then in any case
local LEAVES = {
  ["Back"] = { act = function(game) game.press("Back") end, sounds = "off" },
  ["a second click"] = { act = function(game) game.clickSaved(VALE) end, sounds = "off" },
  ["the arrow"] = { act = function(game) game.clickArrow("Minimize") end, sounds = "on", isSmall = true },
  ["the X"] = { act = clickX, sounds = "quit", closes = true },
  ["the command"] = { act = function(game) game.type("") end, sounds = "quit", closes = true },
  ["the button at the minimap"] = { act = function(game) game.clickMinimap() end, sounds = "quit", closes = true },
  ["the addon list"] = { act = function(game) game.clickMinimap(true) end, sounds = "quit", closes = true },
  ["its red X"] = { act = function(game) game.deleteSaved(VALE) end, sounds = "" },
}
-- The tracker with a running session, or with what Reset has left, in this form and at this place, open or closed.
-- Returns the game and what the player reads in it before the click, then its place, both also if it is closed by now.
local function startForm(case)
  local game = startSaved()
  game.tellsHeldEdges = case.isHeld
  if case.hasSession then
    game.press("Start")
    game.lootCoins(50 * SILVER)
    game.pass(100)
    game.press("Pause") -- which ends the light of the coins
    game.press("Resume")
  end
  if case.isSmall then game.clickArrow("Minimize") end
  game.drag(700, case.isLow and game.window.height or 700)
  local read, place = game.readTracker(), game.place()
  if case.isClosed then game.toggle() end
  game.takeSounds()
  return game, read, place
end
local function eachForm(play)
  for number = 0, 31 do
    local function is(bit) return math.floor(number / bit) % 2 == 1 end
    local case = { isSmall = is(1), isClosed = is(2), isLow = is(4), hasSession = is(8), isHeld = is(16) }
    local words = {}
    for name, isSo in pairs(case) do
      if isSo then table.insert(words, name) end
    end
    table.sort(words)
    play(case, ", " .. table.concat(words, " "))
  end
end
local LARGE_HEIGHT = 254

eachForm(function(case, at)
  for name, way in pairs(LEAVES) do
    at = at:gsub(";.*", "") .. "; " .. name
    local game, read, place = startForm(case)
    local left, top = place:match("^(%S+) (%S+),")
    game.clickSaved(VALE)
    assert(game.readTracker():sub(1, #WHOLE) == WHOLE, "another session" .. at .. ": " .. game.readTracker())
    expectEqual("one sound" .. at, game.takeSounds(), "on")
    expectEqual("its place" .. at, game.place(),
      ("%s %g, 252 %d"):format(left, math.max(tonumber(top), LARGE_HEIGHT), LARGE_HEIGHT))
    expectEqual("it is in front" .. at, game.raised, game.window)
    expectArrow("a saved session" .. at, game)
    game.clickSaved(DUSKWOOD) -- from one to the other
    game.clickSaved(VALE)
    expectEqual("the lit row" .. at, game.litRows(), "Stranglethorn Vale")
    game.takeSounds()

    way.act(game)
    expectEqual("the sound of the way back" .. at, game.takeSounds(), way.sounds)
    expectEqual("no row is lit" .. at, game.litRows(), "")
    expectEqual("whether it is closed" .. at, game.window:IsVisible(), not way.closes)
    if way.closes then
      assert(not game.window.state.isOpen, "it counts as open" .. at)
      game.toggle()
    end
    expectArrow("back again" .. at, game)
    local isSmall = way.isSmall or case.isSmall
    expectEqual("the form" .. at, game.window.state.isSmall == true, isSmall)
    if isSmall and not case.isSmall then game.clickArrow("Maximize") end
    expectEqual("what the present says" .. at, game.readTracker(), read)
    expectEqual("its place at last" .. at, game.place(), place)
    if not isSmall then expectEqual("the button for the history" .. at, game.press("History"), nil) end
  end
end)

-- After a logout in the middle of it, form and place are those from before, and the next login shows the present.
eachForm(function(case, at)
  local game, _, place = startForm(case)
  local before = game.window.state.isSmall
  game.clickSaved(VALE)
  local saved = game.leave()
  expectEqual("the form that is saved" .. at, saved.character.window.isSmall, before)
  expectEqual("it is saved as open" .. at, saved.character.window.isOpen, true)
  for key in pairs(saved.character) do
    assert(key == "window" or key == "session", "something else is saved: " .. key .. at)
  end
  game = newGame(saved, "reload")
  assert(game.readTracker():find("^Gold per Hour\n" .. (case.hasSession and "180000c\n00:01:40" or "No session\n")),
    "after a reload" .. at .. ": " .. game.readTracker())
  expectArrow("after a reload" .. at, game)
  expectEqual("small after a reload" .. at, game.window.state.isSmall == true, case.isSmall)
  expectEqual("its place after a reload" .. at, game.place(), place)
end)

-- The same if the tracker was closed with its X before the logout: then the next opening brings it to its place.
for _, isSmall in ipairs({ false, true }) do
  local game, _, place = startForm({ isSmall = isSmall, isLow = true })
  game.clickSaved(VALE)
  clickX(game)
  game = newGame(game.leave(), "login")
  game.toggle()
  expectEqual("its place after the X and a login", game.place(), place)
  assert(game.readTracker():find("^Gold per Hour\nNo session\n"), "not the present after the X and a login")
end

-- An error in the list of loot or in the history leaves a tracker that is right, whichever way the player goes.
for _, broken in ipairs({ "leadLoot", "markShown" }) do
  for name, way in pairs(LEAVES) do
    for _, isSmall in ipairs({ false, true }) do
      local at = (", %s is broken, %s%s"):format(broken, name, isSmall and ", small" or "")
      local game, read, place = startForm({ isSmall = isSmall, hasSession = true })
      if isSmall then game.clickArrow("Maximize") end
      game.pressList()
      if isSmall then game.clickArrow("Minimize") end
      local original = game.ns[broken]
      game.reported = {}
      local function breakIt() game.ns[broken] = function() error("broken by the test") end end
      breakIt()
      local isWithoutError, message = pcall(game.clickSaved, VALE)
      assert(not isWithoutError and message:find("broken by the test", 1, true), "no error at the click" .. at)
      assert(game.readTracker():sub(1, #WHOLE) == WHOLE, "another session after an error" .. at)
      expectArrow("an error at the click" .. at, game)
      game.ns[broken] = original
      game.ns.leadLoot(game.history()[VALE])
      breakIt()
      pcall(way.act, game)
      game.ns[broken] = original
      if way.closes then game.toggle() end
      expectArrow("an error on the way back" .. at, game)
      if way.isSmall and not isSmall then game.clickArrow("Maximize") end
      expectEqual("the present after an error" .. at, game.readTracker(), read)
      expectEqual("its place after an error" .. at, game.place(), place)
    end
  end
end

do -- what does not lead back: Escape, the history closed, the interface hidden and back
  local game = startSaved()
  game.press("Start")
  game.clickSaved(VALE)
  local read = game.readTracker()
  game.escape()
  assert(not game.GoldStacksHistory:IsVisible(), "Escape leaves the history open")
  expectEqual("after Escape", game.readTracker(), read)
  game.uiParent:Hide()
  game.pass(10)
  game.uiParent:Show()
  expectEqual("the interface hidden and back", game.readTracker(), (read:gsub("00:00:00", "00:00:10")))
  game.pass(1)
  assert(game.readTracker():find("\nRunning, 00:00:11\n", 1, true), "the clock stands still after that")
  game.press("Back")
  game.press("History")
  expectEqual("no row is lit after all of it", game.litRows(), "")
end

do -- a click in the history with an open list at the bar, of the present session and of a saved one
  local game = startSaved()
  game.press("Start")
  game.lootCoins(50 * SILVER)
  game.loot(SWORD, 3)
  game.settle()
  for _, name in ipairs({ "Rare", "Poor" }) do
    game.open(name)
    game.clickSaved(name == "Rare" and VALE or DUSKWOOD)
    assert(not game.isOpen(), "the list stays after a click in the history")
    game.lit = nil
    game.look()
    game.wait(1)
    assert(not game.isOpen(), "the list comes back after a click in the history")
  end
  game.clickSaved(VALE)
  game.open("Uncommon")
  game.deleteSaved(VALE)
  game.lit = nil
  assert(not game.isOpen(), "the list stays after its session was deleted")
  expectEqual("the bar after the deletion", game.look(), "Coins 77.1, Rare 216.0")
  game.clickSaved(DUSKWOOD)
  game.open("Coins")
  game.press("Back")
  game.lit = nil
  assert(not game.isOpen(), "the list stays after Back")
  expectEqual("the bar after it", game.look(), "Coins 77.1, Rare 216.0")
  expectClosed("after Back", game)
end

do -- the very session that Reset has just saved, and back to its words
  local game = startSaved()
  local read = game.readTracker()
  game.clickSaved(DUSKWOOD)
  expectEqual("the session of the last Reset", game.readTracker():match("^Saved Session\n(.-)\n"), "4000c per hour")
  expectEqual("with its bar", game.look(), "Coins 216.0")
  game.press("Back")
  expectEqual("its words again", game.readTracker(), read)
  game.clickSaved(VALE)
  local list = game.open("Poor")
  game.deleteSaved(DUSKWOOD)
  expectEqual("another one was deleted", game.readTracker(), WHOLE .. "No session running\n[Back]")
  expectEqual("the list at the bar after that", game.read(), list)
  game.press("Back")
  expectEqual("the words after it was deleted", game.readTracker(), NO_SESSION)
end

do -- what lights up for loot in the moment of the click does not go on behind a saved session
  local game = startSaved()
  game.press("Start")
  game.lootCoins(SILVER)
  game.loot(JAW)
  local function countLights() return select(2, game.readTracker():gsub("light", "")) end
  expectEqual("the lights for loot, and that of the session", countLights(), 3)
  game.clickSaved(VALE)
  expectEqual("the lights behind a saved session", countLights(), 0)
  game.press("Back")
  expectEqual("only the light of the session", countLights(), 1)
end

-- Saved sessions of an older version, whose rarities the game has to tell

-- The history of an older version, which saves only the total and the lines: in Stranglethorn Vale four items with a
-- price, and in Duskwood two, one of them the same.
local OLD_VALE = { JAW, CLOTH, SWORD, STAFF, LETTER }
local OLD_HISTORY = (function()
  local game = start({ place = { "Stranglethorn Vale" } })
  game.lootCoins(100 * SILVER)
  for _, id in ipairs(OLD_VALE) do game.loot(id) end
  game.pass(42 * 60)
  game.press("Reset")
  game.walk("Duskwood")
  save(game, 30, 20 * SILVER, { [SWORD] = 1, [CROWN] = 1 })
  local saved = game.leave()
  for _, entry in ipairs(saved.account.history) do
    entry.coins, entry.hasShare, entry.raritySums, entry.itemSums = nil, nil, nil, nil
  end
  return saved
end)()
local OLD_TEXT = "Saved Session\n30000c per hour\nStranglethorn Vale\n%s12/21/26 42 Min Anna\nCoins 10000c\n"
  .. "Items 10000c 1000c\nSell Price\nTotal 20000c 1000c\nNo session running\n[Back]"
local ASKING, TOLD = OLD_TEXT:format("Retrieving item information\n"), OLD_TEXT:format("")
local OLD_BAR = "Coins 102.9, Poor 123.4, Common 144.0, Rare 174.9, Epic 216.0"
local OLD_DUSKWOOD_BAR = "Coins 43.2, Rare 108.0, Legendary 216.0"

-- A login with that history, which is open then. saved: another one, left out for that. options: as for newGame, but
-- the game knows no item yet if unloaded is left out
local function startOlder(options, saved)
  options = options or {}
  if not options.unloaded then
    options.unloaded = { [CROWN] = true }
    for _, id in ipairs(OLD_VALE) do options.unloaded[id] = true end
  end
  local game = newGame(saved or OLD_HISTORY, "login", options)
  game.wait(4) -- until nothing of the login is left
  game.press("History")
  game.takeSounds()
  return game
end
local function expectAsking(name, game)
  expectEqual(name .. ", what the tracker says", game.readTracker(), ASKING)
  assert(not game.hasBar(), name .. ": there is a bar")
  expectEqual(name .. ", who hears of items", game.countListeners(), 1)
end
local function expectTold(name, game, bar)
  expectEqual(name .. ", what the tracker says", game.readTracker(), TOLD)
  assert(not game.isGliding(), name .. ": the bar glides")
  expectEqual(name .. ", the bar", game.look(), bar or OLD_BAR)
  expectEqual(name .. ", who hears of items", game.countListeners(), 0)
end
-- Nothing that was told has got into the history, whatever was clicked.
local function expectSaved(name, game, history)
  expectEqual(name .. ", what is saved", standIns.describe(game.leave().account.history),
    standIns.describe(history or OLD_HISTORY.account.history))
end

for _, isInside in ipairs({ false, true }) do -- at once: the game knows all of them, or tells each inside the question
  local game = startOlder({ unloaded = not isInside and {} or nil, onAsk = isInside and function(asking, id)
    if asking.unloaded[id] then asking.answer(id) end
  end })
  game.clickSaved(VALE)
  expectTold("told at once", game)
  for _, id in ipairs(OLD_VALE) do
    expectEqual("questions for item " .. id, game.asked[id], isInside and 2 or 1)
  end
  game.wait(10)
  expectTold("told at once, later", game)
  expectEqual("its list", game.open("Rare"), "Rare 14% 3000c\nSell Price\nItem 4 3000c")
  game.mouse.leave()
  game.wait(1)
  game.lit = nil
  game.clickSaved(DUSKWOOD)
  expectEqual("the bar of the other one", game.look(), OLD_DUSKWOOD_BAR)
  game.press("Back")
  expectSaved("told at once", game)
end

do -- after one second: the bar comes with the last answer
  local game = startOlder()
  game.clickSaved(VALE)
  expectEqual("the sounds of the click", game.takeSounds(), "on")
  expectAsking("right after the click", game)
  game.wait(1)
  for _, id in ipairs({ SWORD, JAW, LETTER, STAFF }) do
    game.answer(id)
    game.nextFrame()
    expectAsking("item " .. id .. " has come", game)
  end
  game.answer(BELT) -- for somebody else
  game.nextFrame()
  expectAsking("another item has come", game)
  game.answer(CLOTH)
  game.nextFrame()
  expectTold("all have come", game)
  game.wait(10)
  expectTold("all have come, later", game)
  game.press("Back")
  game.clickSaved(VALE)
  expectTold("the next click", game)
  expectEqual("the next click asks anew", game.asked[CLOTH], 4) -- twice, when it came, and now
  expectSaved("after one second", game)
end

do -- never and after six seconds: the bar comes after five, and what comes later is for the next click
  local game = startOlder()
  game.clickSaved(VALE)
  for _, id in ipairs({ JAW, CLOTH, STAFF, LETTER }) do game.answer(id) end
  game.wait(4.9)
  expectAsking("after 4.9 seconds", game)
  game.wait(0.1)
  local WITHOUT_SWORD = "Coins 102.9, Poor 123.4, Common 144.0, Epic 185.1, unknown 216.0"
  expectTold("after five seconds", game, WITHOUT_SWORD)
  expectEqual("the list at the striped piece", game.open("unknown"), "Items 14% 3000c\nSell Price\n"
    .. "Looted before GoldStacks kept the rarity.")
  game.wait(1)
  game.answer(SWORD)
  game.wait(1)
  expectEqual("the bar after six seconds", game.look(), WITHOUT_SWORD)
  game.mouse.leave()
  game.wait(1)
  game.lit = nil
  expectTold("an answer after six seconds", game, WITHOUT_SWORD)
  game.clickSaved(VALE)
  game.clickSaved(VALE)
  expectTold("the next click", game)
  expectSaved("after six seconds", game)
end

do -- refused: nobody waits for those, and the next click asks for them again
  local game = startOlder()
  game.clickSaved(VALE)
  game.answer(SWORD, true)
  game.answer(LETTER, true)
  game.nextFrame()
  expectAsking("two are refused", game)
  for _, id in ipairs({ JAW, CLOTH, STAFF }) do game.answer(id) end
  game.nextFrame()
  expectTold("and the others come", game, "Coins 102.9, Poor 123.4, Common 144.0, Epic 185.1, unknown 216.0")
  game.press("Back")
  game.clickSaved(VALE)
  expectAsking("the next click asks again", game)
  game.answer(SWORD)
  game.answer(LETTER)
  game.nextFrame()
  expectTold("then they come", game)
  for _, id in ipairs(OLD_VALE) do game.unloaded[id] = true end
  game.clickSaved(VALE)
  game.clickSaved(VALE)
  for _, id in ipairs(OLD_VALE) do game.answer(id, true) end
  game.nextFrame()
  expectTold("all are refused", game, "Coins 102.9, unknown 216.0")
  expectSaved("refused", game)
end

-- Away while the game is asked: neither an answer nor the end of the five seconds changes anything then. And what the
-- tracker shows next has its own five seconds.
for name, leave in pairs({
  ["a second click"] = function(game) game.clickSaved(VALE) end,
  ["Back"] = function(game) game.press("Back") end,
  ["the arrow"] = function(game) game.clickArrow("Minimize") end,
  ["the X"] = clickX,
  ["a deletion"] = function(game) game.deleteSaved(VALE) end,
  ["a cleared history"] = function(game) game.clear() end,
}) do
  for _, comesInThisFrame in ipairs({ false, true }) do
    local game = startOlder()
    local before = game.readTracker()
    game.clickSaved(VALE)
    game.wait(3)
    if comesInThisFrame then game.answer(SWORD) end
    leave(game)
    expectEqual("who hears of items after " .. name, game.countListeners(), 0)
    for _, id in ipairs(OLD_VALE) do game.answer(id) end
    game.wait(6)
    if name == "the X" then game.toggle() end
    if name == "the arrow" then game.clickArrow("Maximize") end
    expectEqual("the present after " .. name, game.readTracker(), before)
    assert(not game.hasBar(), "a bar without a session after " .. name)
    if name ~= "a cleared history" and name ~= "a deletion" then expectSaved(name, game) end
  end
end

do -- from one older session to another: each has its own questions, its own answers and its own five seconds
  local game = startOlder()
  game.clickSaved(VALE)
  game.wait(1)
  -- The game refuses the sword. In the same frame the player clicks on a session that asks for it too.
  game.answer(SWORD, true)
  game.clickSaved(DUSKWOOD)
  local read = game.readTracker()
  assert(read:find("\nDuskwood\nRetrieving item information\n", 1, true), "the second session: " .. read)
  game.nextFrame()
  game.answer(CROWN)
  game.wait(4.9)
  expectEqual("the refusal was for the session before", game.readTracker(), read)
  assert(not game.hasBar(), "the five seconds of the session before")
  for _, id in ipairs({ JAW, CLOTH, STAFF, LETTER }) do game.answer(id) end
  game.nextFrame()
  expectEqual("answers for the session before", game.readTracker(), read)
  game.answer(SWORD)
  game.nextFrame()
  expectEqual("the bar of the second one", game.look(), OLD_DUSKWOOD_BAR)
  game.clickSaved(VALE)
  expectTold("the first one again", game)
  expectSaved("from one to another", game)
end

do -- the present session of an older version waits for the same items
  local both = copy(OLD_HISTORY)
  both.character.session = copy(OLDER).character.session
  local game = startOlder(nil, both)
  game.clickSaved(VALE)
  for _, id in ipairs(OLD_VALE) do game.answer(id) end
  game.nextFrame()
  expectEqual("the bar of the saved one", game.look(), OLD_BAR)
  expectEqual("who hears of items", game.countListeners(), 0)
  game.press("Back")
  expectEqual("the bar of the present one", game.look(), OLD_LOOT)
  expectSaved("both wait", game)
end

do -- whatever draws the tracker meanwhile leaves the words there, and a hidden interface does not stop the five seconds
  local game = startOlder()
  game.clickSaved(VALE)
  game.choose("gigantic")
  expectAsking("at 200%", game)
  local left, right = game.edgesOf(game.saved.sentence)
  local contentLeft, contentRight = game.edgesOf(game.window.content)
  assert(left >= contentLeft - 1e-6 and right <= contentRight + 1e-6, "the words reach out of the window")
  game.choose(nil)
  expectAsking("at 100% again", game)
  game.uiParent:Hide()
  game.wait(2)
  game.uiParent:Show()
  expectAsking("the interface is back", game)
  game.uiParent:Hide()
  game.wait(4)
  game.uiParent:Show()
  expectTold("the interface is back after five seconds", game, "Coins 102.9, unknown 216.0")
  expectSaved("meanwhile", game)
end

do -- an item without a number, which no answer could be told from, and one whose items are not kept any more
  local saved = startSaved():leave()
  saved.account.history[VALE].itemSums["battlepet:39"] = "? 5000 0 1"
  saved.account.history[VALE].copper = 35000
  saved.account.history[DUSKWOOD].itemSums = nil
  local game = startOlder({}, saved)
  game.clickSaved(VALE)
  expectEqual("an item without a number", game.look(), "Coins 61.7, Poor 123.4, Uncommon 185.1, unknown 216.0")
  game.clickSaved(DUSKWOOD)
  expectEqual("without items", game.look(), "Coins 216.0")
  expectEqual("nobody waits", game.countListeners(), 0)
  expectSaved("nothing to ask", game, saved.account.history)
end

do -- lines that do not tell everything: more than the list has kept, one that is damaged, and another sum
  for name, damage in pairs({
    ["a list that was cut"] = function(entry) entry.isCut = true end,
    ["a line that is lost"] = function(entry) table.remove(entry.lines, 2) end,
    ["a line that cannot be read"] = function(entry) entry.lines[2] = "damaged" end,
    ["another sum"] = function(entry) entry.copper = entry.copper + 1 end,
  }) do
    local saved = copy(OLD_HISTORY)
    damage(saved.account.history[VALE])
    local game = startOlder(nil, saved)
    game.clickSaved(VALE)
    local read = game.readTracker()
    assert(read:find("\nStranglethorn Vale\nAn older version saved only the total.\n.*\nCoins %(gray%)\n"
      .. "Items %(gray%)\nSell Price\nTotal 20000c 1000c"), name .. ": " .. read)
    expectEqual("no question for " .. name, next(game.asked), nil)
    expectSaved(name, game, saved.account.history)
  end
end

do -- it has its bar as long as it has its lines: 20 newer sessions take them away
  local game = startOlder({ unloaded = {} })
  local entry = game.history()[VALE]
  for index = 1, 20 do
    if index < 20 then
      game.clickSaved(index + 1)
      expectEqual("the bar before session " .. index, game.look(), OLD_BAR)
      game.press("Back")
    end
    save(game, 1, index)
    game.press("History")
    game.press("History")
    game.GoldStacksHistory.list:ScrollToElementData(entry)
  end
  assert(not entry.lines, "the session still has its lines")
  game.clickSaved(22)
  assert(game.readTracker():find("\nAn older version saved only the total.\n", 1, true), "without its lines")
  -- The list of its loot says what it has always said.
  game.pressList()
  local texts = {}
  for _, object in ipairs(game.created) do
    if object.text and object:IsVisible() and object.text:find("loot list") then table.insert(texts, object.text) end
  end
  expectEqual("the list of loot", table.concat(texts, ", "),
    "This loot list was deleted. Only your last 20 sessions keep theirs.")
end

-- An error in these questions costs the rarities and nothing else: tracker, list of loot and history are right.
for _, name in ipairs({ "askItem", "awaitItems", "askRarities", "setRarity", "getUnknownItems" }) do
  local game = startOlder({ unloaded = {} })
  local original = game.ns[name]
  game.ns[name] = function() error("broken by the test") end
  local isWithoutError, message = pcall(game.clickSaved, VALE)
  assert(not isWithoutError and message:find("broken by the test", 1, true), "no error with a broken " .. name)
  game.mouse.leave()
  expectEqual("the tracker with a broken " .. name, game.readTracker(), TOLD)
  expectEqual("the bar with a broken " .. name, game.look(), "Coins 102.9, unknown 216.0")
  expectEqual("the lit row with a broken " .. name, game.litRows(), "Stranglethorn Vale")
  game.press("Back")
  expectEqual("no row is lit with a broken " .. name, game.litRows(), "")
  game.ns[name] = original
  game.clickSaved(VALE)
  expectTold("the next click after a broken " .. name, game)
  expectSaved("a broken " .. name, game)
end

print("rarity_test: ok")
