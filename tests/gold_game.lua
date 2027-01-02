-- A whole game with the gold tracker, for the tests of its bar, of the list at a piece of that and of saved sessions in
-- it: loads the files of GoldStacks.toc, lets a test loot, click and wait, and reads what the player sees in the
-- tracker, in its bar, in that list and in the history. Stops the test at a bar that cannot be right. Added to the
-- stand-ins of own_frames.lua, after session_frames.lua, tsm_frames.lua and gold_frames.lua.
-- All colors and sizes are written out here and never read from the addon.
-- Not a test of its own.

local standIns = ...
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
-- Of a piece. It is as bright at every place, which common-stat-bar-white is not: measured in the file of the game,
-- 8261163, that has 44 % of its color at 5 % of its width and 82 % at 92 %. A client without the first art gets a bar
-- with the second.
local EVEN_FILLING, PLAIN_FILLING = "UI-Frame-Bar-Fill-White", "common-stat-bar-white"

-- The items of these tests by their numbers: rarity and price at a vendor
local ITEMS = {
  [1] = { 0, 20 * SILVER }, [2] = { 1, 20 * SILVER }, [3] = { 2, 50 * SILVER }, [4] = { 3, 30 * SILVER },
  [5] = { 4, 40 * SILVER }, [6] = { 5, 50 * SILVER }, [7] = { 2, 0 }, [8] = { 0, 1 },
}
standIns.ITEMS = ITEMS
function standIns.linkOf(id) return ("|cnIQ1:|Hitem:%d::::::::14:1491:::::::::|h[Item %d]|h|r"):format(id, id) end
local linkOf = standIns.linkOf

local function expectEqual(name, actual, expected)
  assert(actual == expected, ("%s: expected %s, got %s"):format(name, tostring(expected), tostring(actual)))
end
local function expectNear(name, actual, expected)
  assert(math.abs(actual - expected) < 1e-6, ("%s: expected %.4f, got %.4f"):format(name, expected, actual))
end

-- What the game writes to the disk and reads again: other tables with the same values.
function standIns.copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, member in pairs(value) do result[key] = standIns.copy(member) end
  return result
end
local copy = standIns.copy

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
--   lacksBarArt: true if the client does not have the art of the pieces of the bar
function standIns.newGoldGame(saved, arrival, options)
  options = options or {}
  local filling = options.lacksBarArt and PLAIN_FILLING or EVEN_FILLING -- of every piece of the bar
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
  -- Both of these only make the tests quicker. Every frame has a scale, and the screen knows that it lies in nothing.
  Own.scale, uiParent.parent = 1, false
  -- And whoever comes or goes runs the same handlers as in own_frames.lua, but looks only at those that have one.
  local hearing, countThen = {}, nil -- [script] = all that have such a handler, and how many parts there were then
  for _, name in ipairs({ "SetScript", "HookScript" }) do
    local set = Own[name]
    Own[name] = function(...)
      countThen = nil
      set(...)
    end
  end
  function Own:SetShown(shown)
    assert(type(shown) == "boolean", "SetShown needs true or false")
    if self.shown == shown then return end
    if countThen ~= #created then
      hearing, countThen = { OnShow = {}, OnHide = {} }, #created
      for _, object in ipairs(created) do
        for script, objects in pairs(hearing) do
          if object.scripts[script] then table.insert(objects, object) end
        end
      end
    end
    local script, wasVisible = shown and "OnShow" or "OnHide", {}
    local objects = hearing[script]
    for index, object in ipairs(objects) do wasVisible[index] = object:IsVisible() end
    self.shown = shown
    for index, object in ipairs(objects) do
      if wasVisible[index] == not shown and object:IsVisible() == shown then object.scripts[script](object) end
    end
  end
  function Own:SetAlpha(alpha) self.alpha = alpha end
  function Own:SetStatusBarColor(...) self.barColor = table.concat({ ... }, " ") end
  function Own:SetBackdropColor(...) self.backdrop = table.concat({ ... }, " ") end
  local createTexture = Own.CreateTexture
  function Own:CreateTexture(_, layer, _, sublevel)
    local texture = createTexture(self)
    texture.layer, texture.sublevel = layer, sublevel
    return texture
  end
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
  local historyGlobals, boxes
  historyGlobals, game.box, boxes = standIns.newHistoryGlobals(createFrame, game)
  for _, more in ipairs({
    historyGlobals, standIns.newOptionsGlobals(game, createFrame, uiParent),
    standIns.newGoldGlobals(options.lacksBarArt), tooltipGlobals, tsmGlobals, standIns.texts.English,
    options.texts or {},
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
  local window = game.GoldStacksTracker
  -- The client brings a window that was dragged back to where it stood. Not seen in the game.
  if saved and saved.corner then
    window.isPlaced = true
    window.points = { TOPLEFT = {
      relativeTo = uiParent, relativePoint = "BOTTOMLEFT", x = saved.corner[1], y = saved.corner[2],
    } }
  end
  game.fire("PLAYER_ENTERING_WORLD", arrival == "login", arrival == "reload")

  -- Both saved tables themselves, in the middle of a game
  function game.readSaved()
    return { account = globals.GoldStacksDB, character = globals.GoldStacksCharacterDB }
  end
  function game.leave()
    game.fire("PLAYER_LEAVING_WORLD")
    game.fire("PLAYER_LOGOUT")
    return copy({
      account = globals.GoldStacksDB, character = globals.GoldStacksCharacterDB,
      corner = window:IsUserPlaced() and { window:GetLeft(), window:GetTop() } or nil,
    })
  end
  function game.session() return globals.GoldStacksCharacterDB.session end
  function game.history() return globals.GoldStacksDB.history end

  local barBox = window.barBox
  game.nextFrame, game.glide, game.pass, game.countTickers = timers.callBack, glide, timers.jump, timers.countTickers
  game.getTime = getTime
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

  local redButtons, listButton = {}, nil -- of the tracker, and the small one in front of Total
  for _, button in ipairs(created) do
    if button.template == "UIPanelButtonTemplate"
      and (button.parent == window.body or button.parent.parent == window.body) then
      table.insert(redButtons, button)
    end
    if button.frameType == "Button" and button.width == 20 then listButton = button end
  end
  function game.press(word)
    for _, button in ipairs(redButtons) do
      if button.text == word then
        assert(button:IsVisible() and not button.isDisabled, word .. " cannot be pressed")
        return button.scripts.OnClick(button, "LeftButton", false)
      end
    end
    error("there is no button " .. word)
  end
  function game.pressList() listButton.scripts.OnClick(listButton, "LeftButton") end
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
  standIns.addClearing(game, created, game.GoldStacksHistory, boxes) -- game.clear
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
    if object.text == globals.QUEUED_STATUS_SUSPENDED and object.parent.parent == barBox then pausedText = object end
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
      -- A piece is a part cut out of its art, wherever that is. So only with an art that is the same from left to right
      -- does it show its own color and no shade of it.
      expectEqual("the filling of " .. NAMES[index], bar.fillingArt, filling)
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

    -- Not seen in the game: what the client makes of a part that hangs on a bar without any width. So none in sight
    -- does, once all has glided to its place.
    if not game.isGliding() then
      local hanging = { unpack(veilStrips) }
      if there[#there] and there[#there].name == "unknown" then table.insert(hanging, stripes) end
      for _, part in ipairs(hanging) do
        for _, point in pairs(part:IsVisible() and part.points or {}) do
          local left, right = edgesOf(point.relativeTo)
          assert(right > left, (part == stripes and "the stripes hang" or "the veil hangs") .. " on an empty bar")
        end
      end
    end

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
