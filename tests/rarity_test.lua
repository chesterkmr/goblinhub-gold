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
-- present one goes on meanwhile and that nothing of it gets in there, and every way in and out.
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
local VEIL = "0 0 0 0.55" -- over the pieces that step back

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
--   screen: { width, height }, 1600 by 900 if left out
--   items: more items by their numbers, as in ITEMS
local function newGame(saved, arrival, options)
  options = options or {}
  local game = { sounds = {}, asked = {}, unloaded = options.unloaded or {}, errors = {}, colors = copy(COLORS) }
  game.specialFrames, game.said = {}, {}
  do
    local place = options.place or { "Duskwood" }
    game.zone, game.instance = place[1], place[2] and { place[2], place[3] }
  end
  local timers, callbacks = standIns.newTimers(), {}
  local getTime = timers.getTime
  local known = setmetatable(options.items or {}, { __index = ITEMS })

  local created, Own, createFrame = standIns.newFrames(game)
  local uiParent = createFrame()
  uiParent:SetSize(unpack(options.screen or { 1600, 900 }))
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
  function Own:Restart() self.isPlaying = true end
  function Own:Stop() self.isPlaying = false end
  local measureText = Own.GetUnboundedStringWidthForText
  function Own:GetUnboundedStringWidthForText(text)
    game.widthCount = (game.widthCount or 0) + 1
    return measureText(self, text)
  end
  local mouse = standIns.newMouseOnTop(created, Own, edgesOf, standIns.newMouse())
  game.mouse = mouse

  local function registerCallback(_, event, func, owner)
    callbacks[event] = callbacks[event] or {}
    callbacks[event][owner] = func
  end
  local function unregisterCallback(_, event, owner) callbacks[event][owner] = nil end
  local function doNothing() end
  local function getMoneyString(copper) return (game.isColorblind and "%d copper" or "%dc"):format(copper) end

  local gold = { r = COIN_COLOR[1], g = COIN_COLOR[2], b = COIN_COLOR[3] }
  local tsmGlobals, tsm = standIns.newTSMGlobals()
  local tooltipGlobals, tooltip = standIns.newTooltip(gold)
  game.tooltip = tooltip
  local globals = {
    ipairs = ipairs, pairs = pairs, next = next, type = type, tonumber = tonumber, table = table, math = math,
    UIParent = uiParent, UISpecialFrames = game.specialFrames, SlashCmdList = {}, CreateFrame = createFrame,
    GetTime = getTime, GetServerTime = function() return 1797854400 + math.floor(getTime()) end,
    GetCursorPosition = function() return mouse.x or -1, mouse.y or -1 end,
    IsMouseButtonDown = function(button)
      assert(button == "LeftButton", "another button of the mouse")
      return mouse.isHeld
    end,
    UnitName = function() return "Anna" end, GetRealZoneText = function() return game.zone end,
    C_Timer = timers.C_Timer,
    ChatFrameUtil = { DisplaySystemMessageInPrimary = function(text) table.insert(game.said, text) end },
    PlaySound = function(sound) table.insert(game.sounds, sound) end,
    SOUNDKIT = strict("SOUNDKIT", {
      IG_MAINMENU_OPTION_CHECKBOX_ON = "on", IG_MAINMENU_OPTION_CHECKBOX_OFF = "off", IG_MAINMENU_QUIT = "quit",
      U_CHAT_SCROLL_BUTTON = "scroll",
    }),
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
        local quality, price, name = unpack(known[id])
        if isLoaded then return standIns.tellItem(name or "Item " .. id, link, quality, price, 0) end
      end,
    }),
    ColorManager = { GetColorDataForItemQuality = function(quality)
      local color = game.colors[quality]
      return color and { r = color[1], g = color[2], b = color[3] }
    end },
    NineSliceUtil = { UpdateCornerCropping = doNothing },
  }
  local historyGlobals
  historyGlobals, game.box = standIns.newHistoryGlobals(createFrame, game)
  for _, more in ipairs({
    historyGlobals, standIns.newOptionsGlobals(game, createFrame, uiParent),
    standIns.newGoldGlobals(), tooltipGlobals, tsmGlobals, standIns.texts.English, options.texts or {},
  }) do
    for name, value in pairs(more) do globals[name] = value end
  end
  standIns.addWheel(globals)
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

  game.type = globals.SlashCmdList.GOLDSTACKS
  function game.clickMinimap(isList) -- the button on its rim, or the entry in the addon list there
    local button = game.GoldStacksMinimapButton
    if isList then return environment.GoldStacksMinimapClick("GoldStacks", "LeftButton") end
    button.scripts.OnClick(button, "LeftButton", false)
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
  game.nextFrame, game.glide, game.pass, game.countTickers = timers.callBack, glide, timers.jump, timers.countTickers
  standIns.addTravel(game, created)
  function game.wait(seconds) timers.wait(seconds, mouse.nextFrame) end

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
      if button.template == "UIPanelButtonTemplate" and button.text == word
        and (button.parent == window.body or button.parent.parent == window.body) then
        assert(button:IsVisible() and not button.isDisabled, word .. " cannot be pressed")
        return button.scripts.OnClick(button, "LeftButton", false)
      end
    end
    error("there is no button " .. word)
  end
  -- The small button in front of Total
  function game.pressList()
    for _, button in ipairs(created) do
      if button.frameType == "Button" and button.width == 20 then button.scripts.OnClick(button, "LeftButton") end
    end
  end
  game.toggle, game.trigger = ns.toggleTracker, standIns.newTrigger(callbacks)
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

  -- What a row says, in copper, by its name
  function game.amountOf(name)
    for _, object in ipairs(created) do
      local row = object.text == name and rawget(object.parent, "copper") and object.parent
      if row and row.parent == window.body then
        local copper = 0
        for _, coin in ipairs({ "gold", "silver", "copper" }) do
          copper = copper + (tonumber((row[coin].text or ""):match("^(%d+)c$")) or 0)
        end
        return copper
      end
    end
  end
  function game.amounts() -- coins, items and Total
    return game.amountOf("Coins") .. " " .. game.amountOf("Items") .. " " .. game.amountOf("Total")
  end

  -- A saved session in the tracker

  game.saved = standIns.findSaved(created, window)
  -- The player clicks on a session in the history, which has to be open. place: in the saved list
  function game.clickSaved(place)
    local row = assert(game.GoldStacksHistory.list:FindFrame(game.history()[place]), "this session is not in sight")
    mouse.move(row, 0, -20) -- not in its middle, where the X of it may be
    expectEqual("what hears of a click on a row", mouse.click(), row)
    mouse.leave()
  end
  -- The zones of the rows there that are lit
  function game.litRows()
    local lit = {}
    for _, row in ipairs(game.GoldStacksHistory.list.getRows()) do
      if row.strip:IsVisible() then table.insert(lit, row.zone.text) end
    end
    return table.concat(lit, ", ")
  end
  function game.deleteSaved(place)
    local row = game.GoldStacksHistory.list:FindFrame(game.history()[place])
    row.delete.scripts.OnClick(row.delete, "LeftButton", false)
    game.box.press("Delete")
  end
  function game.escape()
    for _, name in ipairs(game.specialFrames) do game[name]:Hide() end
  end

  -- Everything that the player reads in the tracker, line by line from the top, each from left to right. Behind a name
  -- stands "(gray)" if it is. At the end the buttons in sight, and "light" if there is any, behind the number or at a
  -- row. Without the list at a piece.
  function game.readTracker()
    local lines, byMiddle, more = {}, {}, {}
    local function isIn(object)
      while object and object ~= game.list do
        if object == window then return true end
        object = rawget(object, "parent")
      end
      return false
    end
    for _, object in ipairs(created) do
      if object.template == "UIPanelButtonTemplate" and isIn(object) and object:IsVisible() then
        table.insert(more, "[" .. object.text .. "]")
      elseif object.text and object.text ~= "" and object.font and object:IsVisible() and isIn(object) then
        local left, _, top, bottom = edgesOf(object)
        local middle = math.floor((top + bottom) / 2 + 0.5)
        if not byMiddle[middle] then
          byMiddle[middle] = { middle = middle }
          table.insert(lines, byMiddle[middle])
        end
        local isGray = object.font == "GoldStacksFontDisable"
        table.insert(byMiddle[middle], { left = left, text = object.text:gsub("|4(.-):.-;", "%1")
          .. (isGray and " (gray)" or "") })
      end
      local strip = object.isPlaying and object.parent
      if strip and strip.covers and rawget(strip.covers, "columns") then table.insert(more, "light") end
    end
    if window.light:IsVisible() then table.insert(more, "light") end
    table.sort(lines, function(one, other) return one.middle > other.middle end)
    for index, line in ipairs(lines) do
      table.sort(line, function(one, other) return one.left < other.left end)
      for number, part in ipairs(line) do line[number] = part.text end
      lines[index] = table.concat(line, " ")
    end
    table.insert(lines, table.concat(more, " "))
    return table.concat(lines, "\n")
  end
  -- Left and top of the tracker on the screen, then its size
  function game.place()
    local left, right, top, bottom = edgesOf(window)
    return ("%g %g, %g %g"):format(left, top, right - left, top - bottom)
  end
  -- The player drags it: left and top from the lower left corner of the screen
  function game.drag(left, top)
    window.scripts.OnDragStart(window, "LeftButton")
    window.points = { TOPLEFT = { relativeTo = uiParent, relativePoint = "BOTTOMLEFT", x = left, y = top } }
    window.scripts.OnDragStop(window)
  end
  -- What the button at the minimap says while the player points at it
  function game.pointAtMinimap()
    local button = game.GoldStacksMinimapButton
    button.scripts.OnEnter(button)
    local text = tooltip.text:gsub("|4(.-):.-;", "%1")
    button.scripts.OnLeave(button)
    return text
  end
  function game.takeSounds()
    local sounds = table.concat(game.sounds, " ")
    game.sounds = {}
    return sounds
  end

  -- The bar

  local bars, areas, veilStrips, stripes, pausedText = {}, {}, {}, nil, nil
  for _, object in ipairs(created) do
    if object.color == VEIL then table.insert(veilStrips, object) end
    if object.parent == barBox and object.edge then table.insert(bars, object) end
    if object.parent == barBox and object.takesMouse then table.insert(areas, object) end
    if object.atlas == "RaidFrame-Shield-Overlay" and object.parent.parent == barBox then stripes = object end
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
  -- game.lit is the name of the piece that the player points at or whose list is open, nil for none. All others are
  -- dark then, and while the session is paused that one has its full color.
  function game.look()
    assert(barBox:IsVisible(), "there is no bar")
    glide(0)
    local barWidth = window.width - WINDOW_AROUND_BAR
    local isPaused = not game.saved.frame:IsVisible() and game.session().runningSince == nil
    local function getBrightness(name) return isPaused and name ~= game.lit and PAUSED or 1 end
    expectEqual("the word Paused", pausedText:IsVisible(), isPaused)

    -- The pieces that stay, how all in sight read, and the end of the one before: where it is by now, where it will be
    local there, texts, last, lastValue = {}, {}, 0, 0
    for index, bar in ipairs(bars) do
      local color = index == 1 and COIN_COLOR or index == #NAMES and UNKNOWN_COLOR or game.colors[index - 2]
        or { 1, 1, 1 }
      expectEqual("the color of " .. NAMES[index], bar.barColor, describe(color, getBrightness(NAMES[index])))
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
    expectEqual("how bright the stripes are", stripes.tint, describe({ 1, 1, 1 }, getBrightness("unknown")))

    -- The veil leaves the piece free that is pointed at, and covers everything else.
    local litPiece
    for _, piece in ipairs(there) do
      if piece.name == game.lit then litPiece = piece end
    end
    assert(litPiece or not game.lit, "there is no piece " .. tostring(game.lit))
    local veiled = {}
    for _, strip in ipairs(veilStrips) do
      expectEqual("whether there is a veil", strip.parent:IsVisible(), litPiece ~= nil and not isPaused)
      assert(strip.mask == barBox.mask, "the veil reaches out of the bar")
      assert(strip.parent:GetFrameLevel() > bars[1]:GetFrameLevel(), "the veil lies below the bar")
      assert((strip.parent.alpha or 1) == 1, "the veil needs its motion to be seen")
      if strip:IsVisible() then
        local left, right = endsOf(strip)
        table.insert(veiled, ("%.1f to %.1f"):format(left, right))
      end
    end
    local expected = {}
    if litPiece and not isPaused then
      if litPiece ~= there[1] then table.insert(expected, ("0.0 to %.1f"):format(litPiece.left)) end
      if litPiece ~= there[#there] then table.insert(expected, ("%.1f to %.1f"):format(litPiece.right, last)) end
    end
    expectEqual("what the veil covers", table.concat(veiled, ", "), table.concat(expected, ", "))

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

  -- The place of a part of the tracker on the screen: left, right, top and bottom
  game.edgesOf, game.window, game.barBox, game.uiParent, game.ns = edgesOf, window, barBox, uiParent, ns
  game.created, game.known = created, options.items
  -- Points at the middle of a piece, by its number from the left. Returns whether its own frame hears of it, and
  -- whether a press there goes to the window, which can then be dragged.
  function game.pointAtPiece(index)
    mouse.move(game.areas[index])
    return mouse.find("mouse") == game.areas[index], mouse.find("clicks") == window
  end

  -- The list at a piece

  for _, object in ipairs(created) do
    if object.template == "TooltipBackdropTemplate" and object.parent == window then game.list = object end
    if object.template == "WowScrollBoxList" and object.parent.parent.parent == game.list then
      game.scrollBox = object
    end
  end
  assert(game.list.strata == "HIGH" and not game.list.isClamped, "the list can lie behind something")
  function game.isOpen() return game.list:IsVisible() end

  -- What the player reads in the list: each line from left to right, and a line break between them. Empty without one.
  function game.read()
    if not game.isOpen() then return "" end
    local lines, byMiddle = {}, {}
    local function isInList(object)
      while object do
        if object == game.list then return true end
        object = rawget(object, "parent")
      end
      return false
    end
    for _, object in ipairs(created) do
      if object.text and object.text ~= "" and object.font and object:IsVisible() and isInList(object) then
        local left, _, top, bottom = edgesOf(object)
        local middle = math.floor((top + bottom) / 2 + 0.5)
        if not byMiddle[middle] then
          byMiddle[middle] = { middle = middle }
          table.insert(lines, byMiddle[middle])
        end
        table.insert(byMiddle[middle], { left = left, text = standIns.readCut(object) })
      end
    end
    table.sort(lines, function(one, other) return one.middle > other.middle end)
    for index, line in ipairs(lines) do
      table.sort(line, function(one, other) return one.left < other.left end)
      for number, part in ipairs(line) do line[number] = part.text end
      lines[index] = table.concat(line, " ")
    end
    return table.concat(lines, "\n")
  end
  -- Points at a piece by its name and waits until its list is there.
  function game.open(name)
    if not game.isOpen() then game.lit = nil end
    local index = 0
    for piece in game.settle():gmatch("(%w+) [%d%.]+") do
      index = index + 1
      if piece == name then
        game.pointAtPiece(index)
        game.lit = name
        game.wait(game.isOpen() and 0 or 0.2)
        assert(game.isOpen(), "no list at the piece " .. name)
        return game.read()
      end
    end
    error("there is no piece " .. name .. ": " .. game.look())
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

-- Pointing at a piece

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

do -- a green piece
  local game = startFive()
  game.pointAtPiece(4)
  game.lit = "Uncommon"
  expectEqual("the others step back at once", game.look(), FIVE)
  game.wait(0.1)
  assert(not game.isOpen(), "the list comes too early")
  game.wait(0.1)
  expectEqual("a green piece", game.read(), "Uncommon 20% 10000c\nSell Price\nItem 3 x2 10000c")
end

do -- across the bar, from the right end to the left and on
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

do -- from piece to piece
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

do -- an empty bar
  local game = start()
  game.mouse.move(game.barBox)
  game.wait(1)
  assert(not game.isOpen() and game.mouse.find("clicks") == game.window, "something happens at an empty bar")
  expectClosed("an empty bar", game)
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

-- How a list closes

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
  ["another dungeon"] = { isPaused = false, act = function(game)
    game.goTo(STRATHOLME)
    expectEqual("behind the door", game.look(), "")
  end },
  ["another word on the button"] = { isPaused = true, act = function(game) game.goTo(STRATHOLME) end },
  ["the interface hidden"] = { act = function(game) game.uiParent:Hide() end, undo = function(game)
    game.uiParent:Show()
    game.mouse.focus = nil -- the same piece appears under the mouse
  end },
  ["another text size"] = { act = function(game) game.choose("gigantic") end },
  ["colorblind mode"] = { act = function(game) game.trigger(nil, "colorblindMode") end },
  ["auction prices"] = { act = function(game) game.switchTSM(true) end },
  ["a very large amount"] = { isPaused = false, act = function(game) game.lootCoins(900000 * GOLD) end },
  ["100 hours"] = { isPaused = false, act = function(game) game.pass(100 * 3600) end },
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

do -- dragged by the bar
  local game = startFive()
  game.open("Poor")
  expectEqual("what a drag on the bar moves", game.mouse.drag(), game.window)
  assert(game.window.isMoving and not game.isOpen(), "the list stays during a drag")
  game.window.scripts.OnDragStop(game.window)
  game.wait(1)
  expectClosed("dragged by the bar", game)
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
    expectEqual("a short way out", game.read(), read)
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

-- What stands in the list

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
  expectEqual("one piece of it", game.open("Rare"), "Rare 30% 3000c\nSell Price\nBlue Sword 3000c")
  expectEqual("coins", game.open("Coins"), "Coins 16% 1600c\nOnly looted coins count, not quests or sales.")
end

do -- nothing for it at a vendor, the same value, and the same name twice
  local game = start({ items = { [31] = { 2, 0, "Ancient Map" }, [32] = { 2, 500, "Belt" }, [33] = { 2, 250, "Apron" },
    [34] = { 2, 500, "Belt" }, [35] = { 2, 0, "Zebra Hide" } } })
  for _, id in ipairs({ 35, 34, 31, 32 }) do game.loot(id) end
  game.loot(33, 2)
  expectEqual("the order", game.open("Uncommon"), "Uncommon 100% 1500c\nSell Price\nApron x2 500c\nBelt 500c\n"
    .. "Belt 500c\nAncient Map No sell price\nZebra Hide No sell price")
end

do -- more than eight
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

do -- nearly everything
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
  expectEqual("switched off", game.open("Common"), "Common 57% 400c\nSell Price\nWool x2 200c\nLinen x2 200c\n"
    .. "Recipe x2 No sell price\nOld Letter x2 No sell price")
end

-- Lists without items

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

-- List and bar stand still

do -- loot while reading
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
  expectEqual("another piece after new loot", game.open("Common"), "Common 20% 10000c\nSell Price\nItem 2 x5 10000c")
  game.mouse.leave()
  game.wait(0.4)
  game.lit = nil
  assert(not game.isOpen() and game.isGliding(), "the bar does not glide to what is new")
  game.look()
  expectEqual("the bar after reading", game.settle(),
    "Coins 24.0, Poor 50.4, Common 122.4, Uncommon 182.4, Rare 204.0, Epic 216.0")
  expectEqual("the list after reading", game.open("Uncommon"), "Uncommon 28% 25000c\nSell Price\nItem 3 x5 25000c")
end

do -- a price arrives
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

-- The wheel, lines, clicks and drags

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
  for _ = 1, 30 do expectEqual("the wheel down to the end", mouse.turn(-1), nil) end
  expectEqual("at the end", firstLine(), "Kind 113")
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

do -- a click above Reset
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

-- Where the list hangs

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

do -- a whole session, without one that runs
  local game = startSaved()
  game.clickSaved(VALE)
  expectEqual("a whole session", game.readTracker(), WHOLE .. "No session running\n[Back]")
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
  expectEqual("only the total", game.readTracker(), TOTAL_ONLY .. "Auction (gray)\nNo session running\n[Back]")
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
  expectEqual("only the total, without auction prices", game.readTracker(),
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

do -- auction prices: with and without an auction value, and switched meanwhile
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
  -- A saved session without an auction value has one column.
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

-- Nothing in it can be changed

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

  -- Two quick clicks on Back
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

-- The present goes on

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
  expectEqual("paused in another dungeon", game.readTracker(), read)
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

do -- The window gets wider for the 100th hour of the present session. Number, place and facts stay in its middle.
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

do -- the 20th and the 100th session: what is shown stays, and the next click shows what is kept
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
    expectArrow("the way back" .. at, game)
    local isSmall = way.isSmall or case.isSmall
    expectEqual("the form" .. at, game.window.state.isSmall == true, isSmall)
    if isSmall and not case.isSmall then game.clickArrow("Maximize") end
    expectEqual("what the present says" .. at, game.readTracker(), read)
    expectEqual("its place at last" .. at, game.place(), place)
    if not isSmall then expectEqual("the button for the history" .. at, game.press("History"), nil) end
  end
end)

-- After a logout in the middle of it the form is that from before, and the next login shows the present.
eachForm(function(case, at)
  local game = startForm(case)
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
end)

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

do -- a click while a list at the bar is open, of the present session and of a saved one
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

do -- right after Reset: the very session that Reset has saved, and back to its words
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

print("rarity_test: ok")
