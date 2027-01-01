-- Run from the repo root: luajit tests/rarity_test.lua
-- Loads the files of GoldStacks.toc, plays sessions in the gold tracker and looks at its bar as the player sees it:
-- which pieces there are from the left, where each ends, its color, the lines between two of them, the stripes of what
-- has no known rarity, the word "Paused", and the frames over the pieces that hear the mouse. All of it also in the
-- middle of a glide. And what the tracker asks the game for after an update, when it does not know the rarity of older
-- loot.
-- All colors and sizes are written out here and never read from the addon.

local standIns = dofile("tests/own_frames.lua")
standIns.add("session_frames", "tsm_frames", "gold_frames")
local strict = standIns.strict
local toc = standIns.readToc()

local SILVER, GOLD = 100, 10000
-- The bar is 36 narrower than the window, so 216 wide in this test. It begins 6 from the left end of its box.
local WINDOW_AROUND_BAR = 36
local BOX_INSET, BOX_HEIGHT, LEAST = 6, 29, 12
local LETTER_WIDTH = 0.5 -- of the height of the font
local FONT_HEIGHTS = {
  NumberFontNormalLarge = 16, GameFontNormal = 12, GameFontHighlight = 12, GameFontHighlightOutline = 12,
  GameFontHighlightSmall = 10, GameFontDisable = 12, NumberFontNormalRight = 14,
}

-- From the left, as the player would call them. Colors of the game in this test, and that of what nobody knows
local NAMES = { "Coins", "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Artifact", "Heirloom", "Token",
  "unknown" }
local COLORS = {
  [0] = { 0.6, 0.6, 0.6 }, { 1, 1, 1 }, { 0.1, 1, 0 }, { 0, 0.4, 0.9 }, { 0.6, 0.2, 0.9 }, { 1, 0.5, 0 },
  { 0.9, 0.8, 0.5 }, { 0, 0.8, 1 }, { 0, 0.8, 0.9 },
}
local COIN_COLOR, UNKNOWN_COLOR, PAUSED = { 1, 0.8, 0 }, { 0.24, 0.23, 0.21 }, 0.45

local KOREAN = standIns.texts.Korean
local STRATHOLME = standIns.places.STRATHOLME

-- The items of this test by their numbers: rarity and price at a vendor
local JAW, CLOTH, BELT, SWORD, STAFF, CROWN, LETTER, FANG = 1, 2, 3, 4, 5, 6, 7, 8
local ITEMS = {
  [JAW] = { 0, 20 * SILVER }, [CLOTH] = { 1, 20 * SILVER }, [BELT] = { 2, 50 * SILVER }, [SWORD] = { 3, 30 * SILVER },
  [STAFF] = { 4, 40 * SILVER }, [CROWN] = { 5, 50 * SILVER }, [LETTER] = { 2, 0 }, [FANG] = { 0, 1 },
}
local function linkOf(id) return ("|cnIQ1:|Hitem:%d::::::::14:1491:::::::::|h[Item %d]|h|r"):format(id, id) end

local function expectEqual(name, actual, expected)
  assert(actual == expected, ("%s: expected %s, got %s"):format(name, tostring(expected), tostring(actual)))
end
local function expectNear(name, actual, expected)
  assert(math.abs(actual - expected) < 1e-6, ("%s: expected %.4f, got %.4f"):format(name, expected, actual))
end

-- What the game writes to the disk and reads again: other tables with the same values.
local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, member in pairs(value) do result[key] = copy(member) end
  return result
end

local seed = 20270102
local function random(limit) -- from 1 to limit, and the same on every computer
  seed = seed * 16807 % 2147483647
  return seed % limit + 1
end

-- saved: what game.leave has returned, nil for a new character. arrival: "login" or "reload"
-- options: may be left out, or have
--   texts: of the client, in place of the English ones
--   unloaded: [number of an item] = true for those that the game has to load first
--   onAsk(game, id): runs inside each question for an item
--   market: a function that gets the addon TradeSkillMaster before the login
--   broken: the name of a function of ns that raises an error
--   place: where the character is, as in standIns.places, Duskwood if left out
local function newGame(saved, arrival, options)
  options = options or {}
  local game = { sounds = {}, asked = {}, unloaded = options.unloaded or {}, errors = {}, colors = copy(COLORS) }
  local place = options.place or { "Duskwood" }
  game.zone, game.instance = place[1], place[2] and { place[2], place[3] }
  local now, tickers, callbacks = 1000, {}, {}
  local function getTime() return now end
  local after, callBack = standIns.newAfter(getTime)

  local created, Own, createFrame = standIns.newFrames(game)
  local uiParent = createFrame()
  uiParent:SetSize(1600, 900)
  local edgesOf = standIns.addPlaces(game, Own, uiParent)
  local getFontInfo, getLineHeight = standIns.addFonts(Own, FONT_HEIGHTS)
  standIns.addLetters(Own, getLineHeight, LETTER_WIDTH)
  local glide = standIns.addBars(created, Own)
  function Own:SetAlpha(alpha) self.alpha = alpha end
  function Own:SetStatusBarColor(...) self.barColor = table.concat({ ... }, " ") end
  function Own:AddMaskTexture(mask) self.mask = mask end
  function Own:SetAtlas(atlas, usesItsSize, _, _, ...)
    self.atlas, self.usesItsSize, self.wraps = atlas, usesItsSize, table.concat({ ... }, " ")
  end
  function Own:SetHorizTile(isTiled) self.tilesAcross = isTiled end
  function Own:SetVertTile(isTiled) self.tilesDown = isTiled end

  local function registerCallback(_, event, func, owner)
    callbacks[event] = callbacks[event] or {}
    callbacks[event][owner] = func
  end
  local function unregisterCallback(_, event, owner) callbacks[event][owner] = nil end
  local function doNothing() end
  local function newTicker(seconds, callback)
    expectEqual("seconds between two ticks", seconds, 1)
    local ticker = {}
    tickers[ticker] = callback
    function ticker.Cancel() tickers[ticker] = nil end
    return ticker
  end
  local function getMoneyString(copper) return ("%dc"):format(copper) end

  local gold = { r = COIN_COLOR[1], g = COIN_COLOR[2], b = COIN_COLOR[3] }
  local tsmGlobals, tsm = standIns.newTSMGlobals()
  local globals = {
    ipairs = ipairs, pairs = pairs, next = next, type = type, tonumber = tonumber, table = table, math = math,
    UIParent = uiParent, UISpecialFrames = {}, SlashCmdList = {}, CreateFrame = createFrame,
    GetTime = getTime, GetServerTime = function() return 1797854400 + now end,
    UnitName = function() return "Anna" end, GetRealZoneText = function() return game.zone end,
    C_Timer = { NewTicker = newTicker, After = after },
    ChatFrameUtil = { DisplaySystemMessageInPrimary = doNothing },
    PlaySound = doNothing, SOUNDKIT = {},
    GetMoneyString = getMoneyString, HOURS_MINUTES_SECONDS = "%.2d:%.2d:%.2d",
    TextSizeManager = { GetScale = function() return 1 end }, GetFontInfo = getFontInfo,
    EventRegistry = {
      RegisterCallback = registerCallback, UnregisterCallback = unregisterCallback,
      TriggerEvent = standIns.newTrigger(callbacks),
    },
    CVarCallbackRegistry = { RegisterCallback = registerCallback, UnregisterCallback = unregisterCallback },
    COPPER_PER_SILVER = SILVER, COPPER_PER_GOLD = GOLD, NORMAL_FONT_COLOR = gold,
    START = "Start", RESET = "Reset", ITEMS = "Items", TOTAL = "Total", SELL_PRICE = "Sell Price",
    RETRIEVING_ITEM_INFO = "Retrieving item information", QUEUED_STATUS_SUSPENDED = "Paused",
    ContainerFrameCombinedBags = strict("bag window", { IsVisible = function() return false end }),
    NUM_CONTAINER_FRAMES = 0,
    Enum = strict("Enum", {
      ItemQuality = { Poor = 0, Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 },
      ItemBind = { None = 0, OnAcquire = 1, OnEquip = 2, OnUse = 3, Quest = 4 },
      AddOnEnableState = { None = 0 }, StatusBarInterpolation = { ExponentialEaseOut = 1 },
    }),
    -- Both take a whole link or a part of it. The first knows an item at once, the second only once it is loaded.
    C_Item = strict("C_Item", {
      GetItemInfoInstant = function(link)
        local id = tonumber(link:match("item:(%d+)"))
        return id, "type", "subtype", "", "icon " .. id, 0, 0
      end,
      GetItemInfo = function(link)
        local id = tonumber(link:match("item:(%d+)"))
        game.asked[id] = (game.asked[id] or 0) + 1
        local isLoaded = not game.unloaded[id]
        if options.onAsk then options.onAsk(game, id) end
        if isLoaded then return standIns.tellItem("Item " .. id, link, ITEMS[id][1], ITEMS[id][2], 0) end
      end,
    }),
    ColorManager = { GetColorDataForItemQuality = function(quality)
      local color = game.colors[quality]
      return color and { r = color[1], g = color[2], b = color[3] }
    end },
    NineSliceUtil = { UpdateCornerCropping = doNothing },
  }
  for _, more in ipairs({
    (standIns.newHistoryGlobals(createFrame, game)), standIns.newOptionsGlobals(game, createFrame, uiParent),
    standIns.newGoldGlobals(), (standIns.newTooltip(gold)), tsmGlobals, standIns.texts.English, options.texts or {},
  }) do
    for name, value in pairs(more) do globals[name] = value end
  end
  if options.market then options.market(tsm) end

  local writable = standIns.newWritable(toc)
  standIns.addMinimap(game, globals, writable, created, uiParent)
  local environment = strict("_G", globals, writable)
  globals._G = environment
  local ns = {}
  standIns.loadFiles(game, toc, environment, ns)
  if options.broken then
    assert(ns[options.broken], "there is no function " .. options.broken)
    ns[options.broken] = function() error("broken by the test") end
  end

  -- The client shows an error and goes on with the next frame.
  function game.fire(event, ...)
    for index = 1, #created do
      local frame = created[index]
      if frame.events[event] then
        local isWithoutError, message = pcall(frame.scripts.OnEvent, frame, event, ...)
        if not isWithoutError then
          assert(message:find("broken by the test", 1, true), message)
          table.insert(game.errors, event)
        end
      end
    end
  end
  -- The game has loaded this item, or refuses it, and says so.
  function game.answer(id, isRefused)
    if not isRefused then game.unloaded[id] = nil end
    game.fire("GET_ITEM_INFO_RECEIVED", id, not isRefused)
  end

  writable.GoldStacksDB, writable.GoldStacksCharacterDB = true, true
  globals.GoldStacksDB, globals.GoldStacksCharacterDB = copy(saved and saved.account), copy(saved and saved.character)
  game.fire("ADDON_LOADED", "GoldStacks")
  game.fire("PLAYER_ENTERING_WORLD", arrival == "login", arrival == "reload")

  function game.leave()
    game.fire("PLAYER_LEAVING_WORLD")
    game.fire("PLAYER_LOGOUT")
    return copy({ account = globals.GoldStacksDB, character = globals.GoldStacksCharacterDB })
  end
  function game.session() return globals.GoldStacksCharacterDB.session end
  function game.history() return globals.GoldStacksDB.history end

  local window = game.GoldStacksTracker
  local barBox = window.barBox
  game.nextFrame, game.glide = callBack, glide
  standIns.addTravel(game, created)
  function game.pass(seconds)
    now = now + seconds
    for _, callback in pairs(copy(tickers)) do callback() end
  end

  function game.lootCoins(copper)
    game.fire("CHAT_MSG_MONEY", ("You loot %d Silver, %d Copper"):format(copper / SILVER, copper % SILVER), "Anna")
  end
  function game.loot(id, count)
    game.fire("CHAT_MSG_LOOT", ("You receive loot: %sx%d"):format(linkOf(id), count or 1), "Anna")
  end
  -- How many of our frames hear of items that come
  function game.countListeners()
    local count = 0
    for _, frame in ipairs(created) do
      if frame.events.GET_ITEM_INFO_RECEIVED then count = count + 1 end
    end
    return count
  end

  function game.press(word)
    for _, button in ipairs(created) do
      if button.template == "UIPanelButtonTemplate" and button.text == word and button.parent == window.body then
        assert(button:IsVisible() and not button.isDisabled, word .. " cannot be pressed")
        return button.scripts.OnClick(button, "LeftButton", false)
      end
    end
    error("there is no button " .. word)
  end
  game.toggle = ns.toggleTracker
  function game.clickArrow(word) standIns.clickArrow(window, word) end
  function game.choose(textSize)
    globals.GoldStacksDB.textSize = textSize
    ns.applyTextSize()
  end
  game.switchTSM, game.tsm = ns.switchTrackerTSM, tsm
  -- The player gives a rarity another color in the options of the game, or the game has none for it.
  function game.setColor(quality, color)
    game.colors[quality] = color
    globals.EventRegistry:TriggerEvent("ColorManager.OnColorDataUpdated")
  end

  -- What the rows say, in copper: coins, items and Total
  function game.amounts()
    local texts = {}
    for _, name in ipairs({ "Coins", "Items", "Total" }) do
      for _, object in ipairs(created) do
        local row = object.text == name and object.parent.copper and object.parent
        if row and row.parent == window.body then
          local copper = 0
          for _, coin in ipairs({ "gold", "silver", "copper" }) do
            copper = copper + (tonumber((row[coin].text or ""):match("^(%d+)c$")) or 0)
          end
          table.insert(texts, copper)
        end
      end
    end
    return table.concat(texts, " ")
  end

  -- The bar

  local bars, areas, stripes, pausedText = {}, {}, nil, nil
  for _, object in ipairs(created) do
    if object.parent == barBox and object.edge then table.insert(bars, object) end
    if object.parent == barBox and object.takesMouse then table.insert(areas, object) end
    if object.atlas == "RaidFrame-Shield-Overlay" then stripes = object end
    if object.text == "Paused" and object.parent.parent == barBox then pausedText = object end
  end
  table.sort(bars, function(one, other) return one:GetFrameLevel() > other:GetFrameLevel() end)
  for index, bar in ipairs(bars) do
    for _, object in ipairs(created) do
      if object.parent == bar and object.color == "1 1 1 0.3" then bar.light = object end
    end
    assert(index == 1 or bar:GetFrameLevel() < bars[index - 1]:GetFrameLevel(), "two bars of one level")
  end
  expectEqual("how many bars there are", #bars, #NAMES)
  expectEqual("how many frames hear the mouse there", #areas, #NAMES)

  local function describe(color, brightness)
    return table.concat({ color[1] * brightness, color[2] * brightness, color[3] * brightness }, " ")
  end
  -- Left and right end of a part, from the left end of the bar
  local function endsOf(object)
    local left, right = edgesOf(object)
    local start = edgesOf(barBox) + BOX_INSET
    return left - start, right - start
  end

  -- What the player sees in the bar at this moment: the name and the right end of each piece from the left, "" for an
  -- empty bar. Also of one that has only begun to grow, and of one that has not gone yet. The color says which piece it
  -- is. Stops the test at whatever cannot be right, also in the middle of a glide.
  function game.look()
    assert(barBox:IsVisible(), "there is no bar")
    glide(0)
    local barWidth = window.width - WINDOW_AROUND_BAR
    local isPaused = game.session().runningSince == nil
    local brightness = isPaused and PAUSED or 1
    expectEqual("the word Paused", pausedText:IsVisible(), isPaused)

    -- The pieces that stay, how all in sight read, and the end of the one before: where it is by now, where it will be
    local there, texts, last, lastValue = {}, {}, 0, 0
    for index, bar in ipairs(bars) do
      local color = index == 1 and COIN_COLOR or index == #NAMES and UNKNOWN_COLOR or game.colors[index - 2]
        or { 1, 1, 1 }
      expectEqual("the color of " .. NAMES[index], bar.barColor, describe(color, brightness))
      local left, right = endsOf(bar.filling)
      expectNear("where the bar begins", left, 0)
      assert(bar.filling.mask == barBox.mask and right <= barWidth + 1e-6, "a bar beyond its box: " .. NAMES[index])
      assert(right >= last - 1e-6, "a piece that ends before the one before: " .. NAMES[index])
      assert(bar:IsVisible() and (bar.alpha or 1) == 1, "a bar that is not there")
      assert(bar.value >= lastValue, "a piece that will end before the one before: " .. NAMES[index])
      if bar.value > lastValue then
        table.insert(there, { name = NAMES[index], bar = bar, left = last, right = right })
      end
      if bar.value > lastValue or right > last + 1e-6 then
        table.insert(texts, ("%s %.1f"):format(NAMES[index], right))
      end
      last, lastValue = right, bar.value
      assert(pausedText.parent:GetFrameLevel() > bar:GetFrameLevel(), "a bar can hide the word Paused")
    end

    local places = {}
    for index, piece in ipairs(there) do
      -- The dark line in the end of a piece and the light one behind it, above the next piece
      local hasNext = there[index + 1] ~= nil
      local edge, light = piece.bar.edge, piece.bar.light
      assert(edge:IsShown() == hasNext and light:IsShown() == hasNext, "the lines behind " .. piece.name)
      if hasNext then
        edge.points.TOPLEFT, light.points.TOPRIGHT = nil, nil -- each hangs on one side and has a width
        local edgeLeft, edgeRight = endsOf(edge)
        local lightLeft, lightRight = endsOf(light)
        assert(edge.color == "0 0 0", "the dark line")
        expectNear("the dark line begins", edgeLeft, piece.right - 2)
        expectNear("the dark line ends", edgeRight, piece.right)
        expectNear("the light line begins", lightLeft, piece.right)
        expectNear("the light line ends", lightRight, piece.right + 1)
      end
      -- The frame that hears the mouse, where the piece will be. The outer two reach to the ends of the box.
      places[index] = {
        index == 1 and -BOX_INSET or there[index - 1].bar.value * barWidth,
        hasNext and piece.bar.value * barWidth or barWidth + BOX_INSET,
      }
    end

    -- The stripes lie over the last bar from the end of the one before, and without that piece they have no width.
    local stripesLeft, stripesRight = endsOf(stripes)
    assert(stripes.parent == bars[#bars] and stripes:IsVisible(), "the stripes go with the last bar")
    expectNear("the stripes begin", stripesLeft, (select(2, endsOf(bars[#bars - 1].filling))))
    expectNear("the stripes end", stripesRight, last)
    assert(stripes.tilesAcross and stripes.tilesDown and stripes.wraps == "REPEAT REPEAT", "the stripes are stretched")
    assert(not stripes.usesItsSize and stripes.mask == barBox.mask, "the stripes reach out of the bar")
    expectEqual("how bright the stripes are", stripes.tint, describe({ 1, 1, 1 }, brightness))

    local seen = {}
    for _, area in ipairs(areas) do
      if area:IsVisible() then table.insert(seen, area) end
    end
    table.sort(seen, function(one, other) return edgesOf(one) < edgesOf(other) end)
    expectEqual("how many pieces answer to the mouse", #seen, #there)
    for index, area in ipairs(seen) do
      local left, right, top, bottom = edgesOf(area)
      local boxLeft, _, boxTop, boxBottom = edgesOf(barBox)
      expectNear("an area begins", left - boxLeft - BOX_INSET, places[index][1])
      expectNear("an area ends", right - boxLeft - BOX_INSET, places[index][2])
      assert(top == boxTop and bottom == boxBottom and top - bottom == BOX_HEIGHT, "the height of an area")
      assert(area:GetFrameLevel() > pausedText.parent:GetFrameLevel(), "something lies over an area")
      assert(right - left >= LEAST - 1e-6, "an area that is too narrow to point at: " .. right - left)
    end
    game.areas = seen -- from the left
    return table.concat(texts, ", ")
  end
  -- The same once everything has glided to its place
  function game.settle()
    glide(1)
    return game.look()
  end
  function game.hasBar() return barBox:IsVisible() end
  function game.isGliding()
    for _, bar in ipairs(bars) do
      if bar.filled ~= bar.value then return true end
    end
    return false
  end

  local pointer = standIns.newPointer(created, edgesOf, standIns.newMouse())
  -- Points at the middle of a piece, by its number from the left. Returns whether its own frame hears of it, and
  -- whether a press there goes to the window, which can then be dragged.
  function game.pointAtPiece(index)
    pointer.move(game.areas[index])
    return pointer.find() == game.areas[index], pointer.find(true) == window
  end
  return game
end

local function start(options)
  local game = newGame(nil, "login", options)
  game.toggle()
  game.press("Start")
  return game
end

-- A piece for the coins and one for each rarity

do
  local game = start()
  expectEqual("just started", game.look(), "")
  game.lootCoins(50 * SILVER)
  expectEqual("the first coins", game.settle(), "Coins 216.0")
  game.loot(JAW)
  game.loot(SWORD)
  expectEqual("three rarities", game.settle(), "Coins 108.0, Poor 151.2, Rare 216.0")
  game.loot(LETTER)
  expectEqual("only what no vendor buys", game.settle(), "Coins 108.0, Poor 151.2, Rare 216.0")
  for _ = 1, 4 do game.loot(SWORD) end
  expectEqual("rare is worth most", game.settle(), "Coins 49.1, Poor 68.7, Rare 216.0")
  expectEqual("the amounts", game.amounts(), "5000 17000 22000")

  -- A press on any piece reaches the window, which can then be dragged.
  for index = 1, 3 do
    local isHeard, reachesWindow = game.pointAtPiece(index)
    assert(isHeard and reachesWindow, "a press on piece " .. index .. " does not reach the window")
  end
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

do -- "A tiny piece"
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
  expectEqual("without auction prices", play(false), "Coins 108.0, Uncommon 216.0")
  local bar, more = play(true)
  expectEqual("the auction price counts elsewhere", more, 10 * GOLD - 50 * SILVER)
  expectEqual("with auction prices", bar, "Coins 114.0, Uncommon 228.0") -- the word "Auction" is two letters of 6 wider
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

-- The bar in each state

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

do -- only coins count in this language, also in a session that has items from another one
  local game = start()
  game.lootCoins(50 * SILVER)
  game.loot(SWORD)
  game = newGame(game.leave(), "reload", { texts = KOREAN })
  expectEqual("only coins in Korean", game.look(), "Coins 216.0")
end

-- New loot moves the bar

do -- the first green item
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
  expectEqual("at the end", game.settle(), "Coins 74.5, Poor 126.6, Uncommon 163.9, Rare 186.2, Epic 216.0")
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

-- Items whose rarity nobody knows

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
  expectEqual("an older version in between", game.look(), "Coins 102.9, Rare 164.6, unknown 216.0")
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

print("rarity_test: ok")
