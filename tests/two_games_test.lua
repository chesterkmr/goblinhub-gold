-- Run from the repo root: luajit tests/two_games_test.lua
-- The same player farms in two games, step by step with the same loot, prices, doors, pauses and logins. In one of them
-- somebody also clicks on sessions in the history, points at the pieces of the bar and opens the loot all the time.
-- Nothing of that may reach what is counted or saved: after each step both games have the same session, the same
-- history and the same settings, to the last field. And whenever the second one goes back to the present, it says the
-- same as the first.
-- The game around the tracker is that of gold_game.lua.

local standIns = dofile("tests/own_frames.lua")
standIns.add("session_frames", "tsm_frames", "gold_frames", "gold_game")
local newGame, linkOf, copy = standIns.newGoldGame, standIns.linkOf, standIns.copy

local STEPS = 20000
local PLACES = standIns.places
local DUNGEONS = { PLACES.STRATHOLME, PLACES.SCHOLOMANCE, PLACES.MONASTERY, PLACES.CORE, PLACES.VALLEY }
local TEXT_SIZES = { "small", "large", "huge", "gigantic", "medium" }

local function newRandom(seed) -- returns a function that returns from 1 to limit, and the same on every computer
  return function(limit)
    seed = seed * 16807 % 2147483647
    return seed % limit + 1
  end
end
-- The second one is only for the looking, so that it changes nothing of the steps.
local random, randomLook = newRandom(20270103), newRandom(20270104)

-- 24 kinds of items from number 11 on: of all rarities, every sixth without a price at a vendor, every second with one
-- at the auction house
local ITEMS, FIRST_ITEM, KINDS = {}, 11, 24
for id = FIRST_ITEM, FIRST_ITEM + KINDS - 1 do ITEMS[id] = { id % 6, id % 6 == 1 and 0 or id * 137 % 4000 + 1 } end
local function market(tsm)
  tsm.run()
  for id = FIRST_ITEM, FIRST_ITEM + KINDS - 1, 2 do tsm.prices["i:" .. linkOf(id)] = id * 311 % 9000 + 1 end
end

-- Returns where two values differ, nil if they are the same to the last field.
local function findDifference(one, other, name)
  if one == other then return end
  if type(one) ~= "table" or type(other) ~= "table" then
    return ("%s: %s and %s"):format(name, tostring(one), tostring(other))
  end
  for key, value in pairs(one) do
    local theirs = other[key]
    if value ~= theirs then
      local difference = findDifference(value, theirs, name .. "." .. tostring(key))
      if difference then return difference end
    end
  end
  for key in pairs(other) do
    if one[key] == nil then return ("%s.%s: only in the second"):format(name, tostring(key)) end
  end
end

-- What an older version leaves behind: a running session without its sums, and every second saved session with its
-- total and its lines only.
local function makeOlder(saved)
  local session = saved.character.session
  if session then session.itemSums, session.raritySums = nil, nil end
  for place = 1, #saved.account.history, 2 do
    local entry = saved.account.history[place]
    entry.coins, entry.hasShare, entry.itemSums, entry.raritySums = nil, nil, nil, nil
  end
end

-- The two games: the first one only farms.
local plain, looking = {}, {}
local both = { plain, looking }

-- Both log in. unloaded: [number of an item] = true for those that the game has to load first
local function logIn(arrival, place, unloaded)
  for _, world in ipairs(both) do
    world.game = newGame(world.saved, arrival, { market = market, place = place, items = copy(ITEMS),
      unloaded = copy(unloaded) })
  end
end

local function isSaved(world) return world.game.saved.frame:IsVisible() end -- whether the tracker shows a saved session
-- Brings the tracker to where the player can press a button of the present session.
local function goToPresent(world)
  if not world.game.window:IsVisible() then world.game.type("") end
  if isSaved(world) then world.game.press("Back") end
end
local function openHistory(world)
  if not world.game.GoldStacksHistory:IsVisible() then world.game.ns.toggleHistory(world.game.window) end
end
local function scrollTo(world, place)
  world.game.GoldStacksHistory.list:ScrollToElementData(world.game.history()[place])
end

-- What the player does in both games. name = { how often, prepare(step), act(world, step) }
-- prepare: chooses whatever is random, for both alike. Returns false if the step is not possible now. May be left out.
local STEP_KINDS = {
  coins = { 40, function(step) step.copper, step.isShare = random(900), random(6) == 1 end, function(world, step)
    local text = step.isShare and "Your share of the loot is %d Silver, %d Copper." or "You loot %d Silver, %d Copper"
    world.game.fire("CHAT_MSG_MONEY", text:format(step.copper / 100, step.copper % 100), "Anna")
  end },
  items = { 60, function(step) step.id, step.count = FIRST_ITEM + random(KINDS) - 1, random(5) end,
    function(world, step) world.game.loot(step.id, step.count) end },
  answer = { 30, function(step) step.id, step.isRefused = FIRST_ITEM + random(KINDS) - 1, random(4) == 1 end,
    function(world, step) world.game.answer(step.id, step.isRefused) end },
  time = { 15, function(step) step.seconds = random(400) end,
    function(world, step) world.game.pass(step.seconds) end },
  press = { 10, function() -- mostly to go on, so that the session runs most of the time
    local session = plain.game.session()
    return not (session and session.runningSince) or random(4) == 1
  end, function(world)
    goToPresent(world)
    local window = world.game.window
    if window.state.isSmall then standIns.clickPlay(window) else world.game.press(window.mainButton.text) end
  end },
  reset = { 4, function() return plain.game.session() ~= nil end, function(world)
    goToPresent(world)
    local window = world.game.window
    if window.state.isSmall then standIns.clickSmallReset(window) else world.game.press("Reset") end
  end },
  door = { 5, function(step) step.place = DUNGEONS[random(#DUNGEONS)] end,
    function(world, step) world.game.goTo(step.place) end },
  walk = { 5, function(step) step.zone = "Zone " .. random(9) end,
    function(world, step) world.game.walk(step.zone) end },
  delete = { 3, function(step)
    step.place = #plain.game.history() > 0 and random(#plain.game.history())
    return step.place ~= false
  end, function(world, step)
    openHistory(world)
    scrollTo(world, step.place)
    world.game.deleteSaved(step.place)
  end },
  clear = { 0.05, function() return #plain.game.history() > 0 end, function(world)
    openHistory(world)
    world.game.clear()
  end },
  toggle = { 4, function(step) step.isOpen = not plain.game.window:IsVisible() end, function(world, step)
    if world.game.window:IsVisible() ~= step.isOpen then world.game.type("") end
  end },
  arrow = { 3, nil, function(world)
    goToPresent(world)
    world.game.clickArrow(world.game.window.state.isSmall and "Maximize" or "Minimize")
  end },
  textSize = { 1, function(step) step.size = TEXT_SIZES[random(#TEXT_SIZES)] end,
    function(world, step) world.game.choose(step.size) end },
  auction = { 1, function(step) step.isOn = random(2) == 1 end,
    function(world, step) world.game.switchTSM(step.isOn) end },
}
local names, totalWeight = {}, 0
for name, kind in pairs(STEP_KINDS) do
  table.insert(names, name)
  totalWeight = totalWeight + kind[1]
end
table.sort(names) -- so that each computer takes the same steps
local function chooseStep()
  local left = random(1000000) / 1000000 * totalWeight
  for _, name in ipairs(names) do
    left = left - STEP_KINDS[name][1]
    if left <= 0 then return name end
  end
  return names[#names]
end

-- What somebody does all the time in the second game. Each returns false if it is not possible now.
local LOOKS = {
  function(game) -- a click on any session, sometimes on the one that is shown
    local count = #game.history()
    if count == 0 then return false end
    openHistory(looking)
    local place = randomLook(math.min(count, 8)) -- mostly the newest, which have their lines
    if randomLook(4) == 1 then place = randomLook(count) end
    scrollTo(looking, place)
    -- Not with the mouse, because with large letters another window can lie over this row.
    local row = game.GoldStacksHistory.list:FindFrame(game.history()[place])
    row.scripts.OnMouseDown(row, "LeftButton")
    row.scripts.OnClick(row, "LeftButton", false)
  end,
  function(game) -- to a piece of the bar
    if not game.window:IsVisible() or not game.hasBar() then return false end
    local areas = {}
    for _, object in ipairs(looking.areas) do
      if object:IsVisible() then table.insert(areas, object) end
    end
    if #areas == 0 then return false end
    game.mouse.move(areas[randomLook(#areas)], randomLook(5) - 3)
  end,
  function(game) -- the wheel
    if not game.isOpen() then return false end
    game.mouse.turn(randomLook(2) * 2 - 3)
  end,
  function(game)
    if not isSaved(looking) then return false end
    game.press("Back")
  end,
  function(game) -- the loot of whatever is shown
    if not game.window:IsVisible() or game.window.state.isSmall then return false end
    game.pressList()
  end,
  function(game) game.mouse.leave() end,
  function(game)
    if randomLook(3) > 1 then return false end
    game.escape()
  end,
}

-- Everything saved has to be the same, in the middle of a game without what only the looking may change: whether the
-- tracker is open, and while it shows a saved session, its form.
local function compare(at)
  local said = {}
  for index, world in ipairs(both) do
    assert(#world.game.errors == 0, at .. ", an error")
    local lines = {}
    for _, text in ipairs(world.game.said) do -- but for that after a login, which goes by whether the tracker is open
      if not text:find("Your session is paused.", 1, true) then table.insert(lines, text) end
    end
    said[index] = table.concat(lines, "\n")
  end
  assert(said[1] == said[2], at .. ", the chat of the second game: " .. said[2])
  local ours, theirs = plain.game.readSaved(), looking.game.readSaved()
  for name, one in pairs({ account = ours.account, character = ours.character }) do
    for key, value in pairs(one) do
      if key ~= "window" then
        local difference = findDifference(value, theirs[name][key], key)
        assert(not difference, at .. ", " .. tostring(difference))
      end
    end
    for key in pairs(theirs[name]) do assert(one[key] ~= nil, at .. ", only in the second: " .. key) end
  end
  if not isSaved(looking) then
    local window, otherWindow = ours.character.window, theirs.character.window
    assert(window.isSmall == otherWindow.isSmall and window.top == otherWindow.top, at .. ", the form of the tracker")
  end
end

-- Both show the present, drawn anew, and say the same.
local function compareWindows(at)
  local texts = {}
  for index, world in ipairs(both) do
    local game = world.game
    goToPresent(world)
    game.mouse.leave()
    game.wait(0.5)
    game.type("")
    game.type("")
    texts[index] = game.readTracker():gsub(" light", "") .. "\n" .. game.place() .. "\n" .. game.pointAtMinimap()
    if game.hasBar() and not game.window.state.isSmall then
      game.lit = nil
      texts[index] = texts[index] .. "\n" .. game.settle()
    end
  end
  assert(texts[1] == texts[2], ("%s, the first game says\n%s\n\nand the second\n%s"):format(at, texts[1], texts[2]))
end

local function findAreas()
  looking.areas = {}
  for _, object in ipairs(looking.game.created) do
    if object.parent == looking.game.barBox and object.takesMouse then table.insert(looking.areas, object) end
  end
end

-- It begins with 99 saved sessions of an older version, so that the lists of items go too.
local history = {}
for index = 1, 99 do
  history[index] = {
    startedAt = 1797000000 - index * 9000, zone = "Zone " .. index % 7, character = "Berta", seconds = 60 * index,
    copper = index * 20, isIncomplete = index % 5 == 0,
    lines = index <= 20 and { ("%d %d"):format(1797000000 - index * 9000, index * 20) } or nil,
  }
end
for _, world in ipairs(both) do world.saved = { account = { history = copy(history) }, character = {} } end
logIn("login", { "Duskwood" }, {})
for _, world in ipairs(both) do
  world.game.type("")
  world.game.drag(700, 700)
end
findAreas()

local counts, savedCount, leftWhileSaved = {}, 0, 0
for number = 1, STEPS do
  local name = chooseStep()
  local step, kind = {}, STEP_KINDS[name]
  local at = ("step %d, %s"):format(number, name)
  if not kind[2] or kind[2](step) ~= false then
    counts[name] = (counts[name] or 0) + 1
    for _, world in ipairs(both) do kind[3](world, step) end
  end
  if number % 3 > 0 then -- the first of them three times as often as each other one
    LOOKS[math.max(1, randomLook(#LOOKS + 2) - 2)](looking.game)
  end
  if isSaved(looking) then savedCount = savedCount + 1 end
  local seconds = random(3) / 10
  for _, world in ipairs(both) do world.game.wait(seconds) end
  compare(at)

  if number % 200 == 0 then compareWindows(at) end
  if number % 400 == 100 then -- a logout or a reload in the middle of whatever is shown
    if isSaved(looking) then leftWhileSaved = leftWhileSaved + 1 end
    if plain.game.window:IsVisible() ~= looking.game.window:IsVisible() then looking.game.type("") end
    for _, world in ipairs(both) do world.saved = world.game.leave() end
    local difference = findDifference(plain.saved, looking.saved, "saved")
    assert(not difference, at .. ", at the logout, " .. tostring(difference))
    if number % 1200 == 100 then
      for _, world in ipairs(both) do makeOlder(world.saved) end
    end
    local unloaded = {}
    for id = FIRST_ITEM, FIRST_ITEM + KINDS - 1 do unloaded[id] = random(2) == 1 or nil end
    local zone, instance = plain.game.zone, plain.game.instance or {}
    logIn(number % 800 == 100 and "login" or "reload", { zone, instance[1], instance[2] }, unloaded)
    findAreas()
    compare(at .. ", after a login or a reload")
  end
end
for _, name in ipairs(names) do assert(counts[name], "never played: " .. name) end
assert(savedCount > STEPS / 2, "a saved session was shown in only " .. savedCount .. " steps")
assert(leftWhileSaved > 10, "only " .. leftWhileSaved .. " logouts while a saved session was shown")

print("two_games_test: ok")
