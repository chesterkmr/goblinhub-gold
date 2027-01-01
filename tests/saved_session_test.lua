-- Run from the repo root: luajit tests/saved_session_test.lua
-- Clicks on sessions in the history of the gold tracker and then does whatever else a player can do: each thing alone,
-- and each two of them one after the other. After each of them the title, the number, the rows, the bar, the list of
-- loot, the button in front of Total, the lit row and the button at the minimap have to belong to the session that was
-- clicked, or to the present one. Which of the two it is, and what the history has lost by then, is worked out here and
-- never asked of the addon.
-- The game around the tracker is that of gold_game.lua. What a click shows in full is in rarity_test.lua.

local standIns = dofile("tests/own_frames.lua")
standIns.add("session_frames", "tsm_frames", "gold_frames", "gold_game")
local newGame, linkOf = standIns.newGoldGame, standIns.linkOf

local STRATHOLME, SCHOLOMANCE = standIns.places.STRATHOLME, { "Western Plaguelands", "Scholomance", "party" }
-- The items of gold_game.lua by their numbers
local JAW, BELT, SWORD, CROWN = 1, 3, 4, 6
local NAMES = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary" }

local function expectEqual(name, actual, expected)
  assert(actual == expected, ("%s: expected %s, got %s"):format(name, tostring(expected), tostring(actual)))
end

-- A play is a game and what has to be there by now:
--   shown: the entry of the history that the tracker shows, nil for the present
--   ended: the entry whose amounts Reset has left in the rows, nil for none
--   loot: the entry whose loot the list shows, or "present", nil while it is closed
--   isOpen, isSmall: the tracker without a saved session
--   hasHistory: whether the history is open
--   pieceOf: whose bar the open list at a piece belongs to, an entry or the session, nil without one
--   dungeon: the last one that the character has entered. isInside: whether it is still there
--   coins: what the last loot has brought, never twice the same, so that no two sessions have the same amounts

local function getTotal(amounts) return amounts.copper or amounts.coins + amounts.items end
local function formatRate(copper, seconds) -- from 1 gold up in full silver
  local rate = math.floor(copper * 3600 / seconds)
  return ("%dc"):format(rate < 10000 and rate or rate - rate % 100)
end

-- What the button in front of Total stands for
local function getRows(play)
  if play.shown then return play.shown end
  return not play.game.session() and play.ended or "present"
end

-- The tracker no longer shows a saved session. An open list of loot goes along.
local function leave(play)
  local left = play.shown
  play.shown = nil
  if left and play.loot == left then play.loot = getRows(play) end
end

-- This entry is not in the history any more.
local function lose(play, entry)
  local wasShown = play.shown == entry
  if play.ended == entry then play.ended = nil end
  if wasShown then play.shown = nil end
  if play.loot == entry then play.loot = wasShown and play.game.session() and "present" or nil end
end

-- Returns the place of this entry in the history, and brings its row into sight.
local function findPlace(play, entry)
  play.game.GoldStacksHistory.list:ScrollToElementData(entry)
  for place, other in ipairs(play.game.history()) do
    if other == entry then return place end
  end
end

-- Parts of the windows that have no name. Looked for once in each game.
local function findParts(game)
  local parts = {}
  for _, object in ipairs(game.created) do
    if object.file == "Interface\\Buttons\\CheckButtonHilight" and object.parent.width == 20 then
      parts.goldFrame = object
    end
    if rawget(object, "front") and object.parent == game.GoldStacksLoot.content then parts.lootZone = object end
  end
  assert(parts.goldFrame and parts.lootZone, "a part is missing")
  return parts
end

-- Everything in sight belongs to the session that it has to belong to. at: what has happened
local function check(play, at)
  local game, shown = play.game, play.shown
  local window, session, loot = game.window, game.session(), game.GoldStacksLoot
  local parts = play.parts
  local function expect(name, actual, expected) expectEqual(at .. ", " .. name, actual, expected) end

  expect("whether the tracker is open", window:IsVisible(), play.isOpen)
  expect("whether it is small", window.state.isSmall == true, play.isSmall and not shown)
  expect("whether the history is open", game.GoldStacksHistory:IsVisible(), play.hasHistory)
  expect("whether the list of loot is open", loot:IsVisible(), play.loot ~= nil)

  if play.isOpen then
    expect("the title", window.title.text, shown and "Saved Session" or "Gold per Hour")
    local from = shown or session or play.ended
    expect("Total", game.amountOf("Total"), from and getTotal(from) or 0)
    local coins = shown and shown.coins or not shown and from and (from.coins or 0) or 0
    expect("Coins", game.amountOf("Coins"), coins)
    expect("whether the parts of a saved session are there", game.saved.frame:IsVisible(), shown ~= nil)
    local present = { "number", "words", "clockBox", "note", "light", "mainButton", "resetButton" }
    for _, name in ipairs(shown and present or {}) do
      assert(not window[name]:IsVisible(), ("%s, %s of the present session is there"):format(at, name))
    end
    if shown then
      expect("the number", game.saved.number.text, formatRate(shown.copper, shown.seconds))
      expect("the place", game.saved.zone.text, shown.zone)
      local state = game.saved.state.text
      expect("the lower left", state:match("^%a+"),
        not session and "No" or session.runningSince and "Running" or "Paused")
    end
    if not play.isSmall or shown then
      local hasBar = shown and shown.coins ~= nil or not shown and session ~= nil
      expect("whether there is a bar", game.hasBar(), hasBar)
      if hasBar then
        local names = {}
        if from.coins > 0 then table.insert(names, "Coins") end
        for quality = 0, 5 do
          if (from.raritySums[quality] or 0) > 0 then table.insert(names, NAMES[quality]) end
        end
        game.lit = game.isOpen() and play.piece or nil
        expect("the pieces of the bar", (game.settle():gsub(" [%d%.]+", "")), table.concat(names, ", "))
      end
    end
    expect("whether the button for the loot is pressed in", parts.goldFrame:IsShown(),
      play.loot ~= nil and play.loot == getRows(play))
  end

  if play.loot then
    local entry = play.loot ~= "present" and play.loot or nil
    local of = entry or session
    expect("the sum in the list of loot", loot.number.text, of and ("%dc"):format(getTotal(of)) or "")
    expect("the place in the list of loot", parts.lootZone.text,
      entry and entry.zone or session and (session.runningSince and "Running" or "Paused") or "")
  end

  if play.hasHistory then
    local isInSight = shown and game.GoldStacksHistory.list:FindFrame(shown)
    expect("the lit row", game.litRows(), isInSight and shown.zone or "")
  end
  local text = game.pointAtMinimap()
  local state = not session and "No session" or session.runningSince and "Running: " or "Paused: "
  assert(text:find(state, 1, true), at .. ", the button at the minimap: " .. text)
  assert(text:find(play.isOpen and "<Click to hide the gold tracker>" or "<Click to show the gold tracker>", 1, true),
    at .. ", the click on the button at the minimap: " .. text)
  local seconds = session and session.activeSeconds
    + (session.runningSince and game.getTime() - session.runningSince or 0)
  if session and seconds >= 60 then
    local rate = "Gold per Hour: " .. formatRate(getTotal(session), seconds)
    assert(text:find(rate, 1, true), ("%s, the button at the minimap: expected %s, got %s"):format(at, rate, text))
  end

  if game.isOpen() then
    expect("whose list hangs at the bar", play.pieceOf, shown or session)
  else
    play.pieceOf, play.piece = nil, nil
  end
end

-- What a player can do. can(play): whether it is possible at this moment. act(play): does it, and notes what it has to
-- change. Nothing else may change then. keepsList: true if an open list at the bar of a saved session stays
local THINGS = {}
local function add(name, can, act, keepsList)
  table.insert(THINGS, { name = name, can = can, act = act, keepsList = keepsList })
end
local function always() return true end

-- Returns another session than the one that is shown, and if there is a third, not the one that Reset has just saved.
local function findOther(play)
  local found
  for _, entry in ipairs(play.game.history()) do
    if entry ~= play.shown and (not found or found == play.ended) then found = entry end
  end
  return found
end

local function click(play, entry)
  play.game.clickSaved(findPlace(play, entry))
  if play.shown == entry then
    leave(play)
  else
    play.shown, play.isOpen = entry, true
    if play.loot then play.loot = entry end
  end
end
add("a click on another session", function(play) return play.hasHistory and findOther(play) end,
  function(play) click(play, findOther(play)) end)
add("a click on the one that Reset has saved", function(play)
  return play.hasHistory and play.ended and play.shown ~= play.ended
end, function(play) click(play, play.ended) end)
add("a second click", function(play) return play.hasHistory and play.shown end,
  function(play) click(play, play.shown) end)
add("Back", function(play) return play.isOpen and play.shown end, function(play)
  play.game.press("Back")
  leave(play)
end)
add("the arrow", function(play) return play.isOpen end, function(play)
  play.game.clickArrow((play.shown or not play.isSmall) and "Minimize" or "Maximize")
  play.isSmall = play.shown ~= nil or not play.isSmall
  leave(play)
end)

local function toggle(play)
  leave(play)
  play.isOpen = not play.isOpen
end
add("the X", function(play) return play.isOpen end, function(play)
  local button = play.game.window.closeButton
  button.scripts.OnClick(button, "LeftButton", false)
  toggle(play)
end)
add("the command", always, function(play)
  play.game.type("")
  toggle(play)
end)
add("the button at the minimap", always, function(play)
  play.game.clickMinimap()
  toggle(play)
end)
add("the addon list", always, function(play)
  play.game.clickMinimap(true)
  toggle(play)
end)

local function delete(play, entry)
  play.game.deleteSaved(findPlace(play, entry))
  lose(play, entry)
end
add("its red X", function(play) return play.hasHistory and play.shown end,
  function(play) delete(play, play.shown) end)
add("the red X of another one", function(play) return play.hasHistory and findOther(play) end,
  function(play) delete(play, findOther(play)) end, true)
add("the red X of the one that Reset has saved", function(play)
  return play.hasHistory and play.ended and play.shown ~= play.ended
end, function(play) delete(play, play.ended) end)
add("the cleared history", function(play) return play.hasHistory and #play.game.history() > 0 end, function(play)
  local entries = { unpack(play.game.history()) }
  play.game.clear()
  for _, entry in ipairs(entries) do lose(play, entry) end
end)

add("the door of a dungeon", always, function(play)
  local game = play.game
  play.dungeon = play.dungeon == STRATHOLME and SCHOLOMANCE or STRATHOLME
  local session, count = game.session(), #game.history()
  local since = session and session.runningSince
  local isSaved = since and session.activeSeconds + game.getTime() - since >= 60
  play.isInside = true
  game.goTo(play.dungeon)
  expectEqual("how many sessions a door saves", #game.history() - count, isSaved and 1 or 0)
  expectEqual("whether a door has ended the session", game.session() == session, not isSaved)
end, true)
add("another zone", always, function(play)
  play.game.walk("Zone " .. #play.game.history())
  play.isInside = false
end, true)

-- The buttons of the present session, in both forms
local function canPress(play) return play.isOpen and not play.shown end
add("Start, Pause or Resume", canPress, function(play)
  local game = play.game
  local session, count = game.session(), #game.history()
  if play.isSmall then standIns.clickPlay(game.window) else game.press(game.window.mainButton.text) end
  if not session then play.ended = nil end
  assert(game.session(), "no session after a click on the first button")
  assert(#game.history() == count or game.session() ~= session, "a session was saved that goes on")
end)
add("Reset", function(play) return canPress(play) and play.game.session() end, function(play)
  local game, isOld = play.game, {}
  for _, entry in ipairs(game.history()) do isOld[entry] = true end
  if play.isSmall then standIns.clickSmallReset(game.window) else game.press("Reset") end
  assert(not game.session(), "the session goes on after Reset")
  play.ended = nil
  for _, entry in ipairs(game.history()) do
    if not isOld[entry] then play.ended = entry end
  end
  if play.loot == "present" then play.loot = play.ended or "present" end
end)

add("loot", always, function(play)
  play.coins = play.coins + 7
  play.game.lootCoins(play.coins)
  play.game.loot(SWORD, 2)
end, true)
add("loot whose price comes late", always, function(play)
  local game = play.game
  game.unloaded[CROWN] = true
  game.loot(CROWN)
  game.answer(CROWN)
  game.nextFrame()
end, true)
local function closeList(play) -- by leaving it
  play.game.mouse.leave()
  if play.pieceOf then play.game.wait(0.5) end
  play.pieceOf, play.piece, play.game.lit = nil, nil, nil
end
add("a list at the bar", function(play)
  local game = play.game
  if not play.isOpen or play.isSmall and not play.shown or not game.hasBar() then return false end
  closeList(play)
  return game.settle() ~= ""
end, function(play)
  local game = play.game
  local names = {}
  for name in game.settle():gmatch("(%a+) [%d%.]+") do table.insert(names, name) end
  play.step = ((play.step or 0) + 1) % 5 -- never where the mouse was when the list before this one closed
  game.mouse.move(game.areas[#names], play.step - 2)
  game.lit = names[#names]
  game.wait(0.3)
  assert(game.isOpen(), "no list at a piece")
  play.pieceOf, play.piece = play.shown or game.session(), names[#names]
end)

add("the interface hidden and back", always, function(play)
  play.game.uiParent:Hide()
  play.game.pass(3)
  play.game.uiParent:Show()
  play.game.escape() -- as the game does it then
  play.hasHistory, play.loot = false, nil
end)
add("Escape", always, function(play)
  play.game.escape()
  play.hasHistory, play.loot = false, nil
end)
add("the button for the loot", function(play) return play.isOpen and (play.shown or not play.isSmall) end,
  function(play)
    play.game.pressList()
    play.loot = play.loot ~= getRows(play) and getRows(play) or nil
  end)
add("the button for the history", function(play) return canPress(play) and not play.isSmall end, function(play)
  play.game.press("History")
  play.hasHistory = not play.hasHistory
end)

local function arrive(play, arrival)
  local isHere = play.isInside and play.dungeon or { play.game.zone }
  play.game = newGame(play.game.leave(), arrival, { market = play.market, place = isHere })
  play.parts = findParts(play.game)
  play.shown, play.ended, play.loot, play.hasHistory, play.pieceOf = nil, nil, nil, false, nil
  play.game.wait(4)
end
add("/reload", always, function(play) -- and every second time a logout
  play.wasReload = not play.wasReload
  arrive(play, play.wasReload and "reload" or "login")
end)

add("another text size", always, function(play)
  play.textSize = not play.textSize and "huge" or nil
  play.game.choose(play.textSize)
end)
add("colorblind mode", always, function(play) -- there and back, so that the amounts can be read here
  for _, isColorblind in ipairs({ true, false }) do
    play.game.isColorblind = isColorblind
    play.game.trigger(nil, "colorblindMode")
  end
end)
add("the switch for auction prices", always, function(play)
  play.hasAuction = not play.hasAuction
  play.game.switchTSM(play.hasAuction)
end)

-- Does one of these things and looks at everything.
local function perform(play, thing, at)
  local hasList = play.shown and play.pieceOf and thing.keepsList
  thing.act(play)
  assert(not hasList or play.game.isOpen(), at .. thing.name .. ", the list at the bar is gone")
  check(play, at .. thing.name)
end
local byName = {}
for _, thing in ipairs(THINGS) do byName[thing.name] = thing end

local function newPlay()
  local play = { isOpen = false, isSmall = false, hasHistory = false, coins = 1000 }
  function play.market(tsm)
    tsm.run()
    tsm.prices["i:" .. linkOf(BELT)] = 20000
  end
  play.game = newGame(nil, "login", { market = play.market })
  play.parts = findParts(play.game)
  return play
end

-- Brings a play to where a saved session is shown, with at least three in the history, by nothing but these things.
-- present: "running", "paused", "ended", which is after a Reset that has saved, or "none"
local function setUp(play, present, isSmall, hasLoot)
  local function go(name) byName[name].act(play) end
  closeList(play)
  if not play.isOpen then go("the command") end
  if play.shown then go("Back") end
  if play.isSmall then go("the arrow") end
  if not play.hasHistory then go("the button for the history") end
  while #play.game.history() > 3 do delete(play, play.game.history()[#play.game.history()]) end
  -- Each is saved in a zone of its own, so that its row can be told from the others.
  local function farm()
    play.zones = (play.zones or 0) + 1
    play.game.walk("Farm " .. play.zones)
    play.isInside = false
    if not play.game.session() then go("Start, Pause or Resume") end
    if not play.game.session().runningSince then go("Start, Pause or Resume") end
    go("loot")
    play.game.loot(play.zones % 2 == 0 and JAW or BELT, play.zones % 5 + 1)
    play.game.pass(600 + play.zones)
  end
  while #play.game.history() < 3 do
    farm()
    go("Reset")
  end
  farm()
  if present == "paused" then go("Start, Pause or Resume") end
  if present == "ended" or present == "none" then go("Reset") end
  if present == "none" then go("the red X of the one that Reset has saved") end
  if (play.loot ~= nil) ~= hasLoot then go("the button for the loot") end
  if play.loot and not hasLoot then go("the button for the loot") end -- it has shown something else
  if isSmall then go("the arrow") end
  go("a click on another session")
end

-- Makes this thing possible, if anything does: with the history open, with a saved session or with the present one.
-- Returns whether it is.
local function prepare(play, thing, at)
  local function try(name)
    local way = byName[name]
    if not thing.can(play) and way.can(play) then perform(play, way, at .. thing.name .. " needs ") end
  end
  if not play.isOpen then try("the command") end
  if not play.hasHistory then
    try("Back")
    if play.isSmall then try("the arrow") end
    try("the button for the history")
  end
  try("a click on another session")
  try("Back")
  if play.isSmall then try("the arrow") end
  if not play.game.session() then try("Start, Pause or Resume") end
  return thing.can(play)
end

local STATES = { "running", "paused", "ended", "none" }

-- Each thing alone, in a game of its own
for index, thing in ipairs(THINGS) do
  local play, wasPlayed = newPlay(), false
  for number, present in ipairs(STATES) do
    setUp(play, present, number % 2 == 0, (index + number) % 4 < 2)
    if prepare(play, thing, present .. ", ") then
      perform(play, thing, present .. ", ")
      wasPlayed = true
    end
  end
  assert(wasPlayed, thing.name .. " was never possible")
end

-- And each two, one after the other, in both orders, with the four present sessions in turn. Two things are not both
-- possible where the first takes what the second needs: every session of the history, or what Reset has left.
local play = newPlay()
local impossible = {} -- [name of the first] = how many cannot come after it
for firstIndex, first in ipairs(THINGS) do
  for secondIndex, second in ipairs(THINGS) do
    local isPossible = false
    for number = 1, #STATES do
      local present = STATES[(firstIndex + 2 * secondIndex + number) % #STATES + 1]
      if not isPossible then
        setUp(play, present, (firstIndex + number) % 4 < 2, (secondIndex + number) % 4 < 2)
        if prepare(play, first, present .. ", ") then
          perform(play, first, present .. ", ")
          local at = ("%s, %s, then "):format(present, first.name)
          if prepare(play, second, at) then
            perform(play, second, at)
            isPossible = true
          end
        end
      end
    end
    if not isPossible then impossible[first.name] = (impossible[first.name] or 0) + 1 end
  end
end
for name, count in pairs({
  ["the cleared history"] = 8, -- three clicks, Back, and everything that deletes
  -- And these two need the one that Reset has saved: a click on it, and its red X.
  ["the red X of the one that Reset has saved"] = 2, ["Start, Pause or Resume"] = 2, ["/reload"] = 2,
}) do
  expectEqual("how many things cannot come after " .. name, impossible[name], count)
  impossible[name] = nil
end
expectEqual("something else that cannot come after everything", next(impossible), nil)

print("saved_session_test: ok")
