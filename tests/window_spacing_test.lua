-- Run from the repo root: luajit tests/window_spacing_test.lua
-- Sees to it that nothing collides in our windows. Loads the files of GoldStacks.toc, brings the tracker, its
-- history, the list of loot and the list at each piece of the bar into many states with the functions of the addon,
-- takes the edges of everything that the player sees there, and compares each two parts with the least distance between
-- them.
-- The distances and how wide texts are stand in tests/spacing.lua, and the sizes of the windows here. Never take a
-- number from the addon: a wrong one there has to be found here. Each pair that is too near is named once, with its
-- worst case, and the test stops at the end.

local standIns = dofile("tests/own_frames.lua")
standIns.add("session_frames", "tsm_frames", "gold_frames")
local strict = standIns.strict
local toc = standIns.readToc()
local spacing = dofile("tests/spacing.lua")
local findAll, findWords, measure = spacing.findAll, spacing.findWords, spacing.measure

-- The game with the addon in one language. Returns {
--   created: every object of the addon
--   getLineHeight(text), getLines(text): how high its letters are, and how many lines it has and how wide they are
--   setSize(word), setColorblind(isColorblind)
--   switchTSM(isOn): what the options page does with the switch for TradeSkillMaster, TSM for short. It runs and has
--     prices, but is switched off here until a test changes that.
--   playSession(session): the tracker takes over this saved session and draws it, nil for the one before
--   playHistory(entries): the history opens with these entries
--   openLoot(entry): the list of loot opens anew with this entry, nil for the session of the gold tracker
--   lootCoins(): the running session gets 5 copper
--   enter(name): the character goes into this dungeon, or out of it for nil
--   clickSaved(entry): a click on this session in the history: the tracker shows it, or the present again
--   getPieces(): the frames over the pieces of the bar that hear the mouse, from the left
--   openPiece(piece): points at one of them until its list is there. Returns that list
--   drawWords(pair, top, bottom, room, right): as ns.drawWords, in the field plain, a window with nothing else in it
--   getMoneyString(copper): as the client writes it here
--   placeAnew(width, height): on a screen of this size every open window of the three goes to its first place
--   has24Hours: how the clock of the game is set, for a test to change before openLoot
-- } and in the fields tracker, history and loot the three windows.
-- isPlain: true for a game in which the tracker does not know its two notes about another dungeon
local function newGame(language, isPlain)
  local game = { sounds = {}, isColorblind = false }
  local created, Own, createFrame = standIns.newFrames(game)
  local uiParent = createFrame()
  uiParent:SetSize(6000, 3000) -- so that no window is held at an edge
  standIns.addPlaces(game, Own, uiParent)
  local getFontInfo, getLineHeight = standIns.addFonts(Own, spacing.FONT_HEIGHTS)
  local getLines = spacing.addTexts(Own, getLineHeight)
  function Own:SetAtlas(atlas) self.atlas = atlas end
  local glide = standIns.addBars(created, Own)

  -- As in own_frames.lua, but it goes only over what has such a handler, because this runs many thousand times.
  local listeners, isListening = {}, {}
  local function addListener(object)
    if not isListening[object] and (object.scripts.OnShow or object.scripts.OnHide) then
      isListening[object] = true
      table.insert(listeners, object)
    end
  end
  for _, name in ipairs({ "SetScript", "HookScript" }) do
    local set = Own[name]
    Own[name] = function(self, ...)
      set(self, ...)
      addListener(self)
    end
  end
  function Own:SetShown(shown)
    if self.shown == shown then return end
    local script, changing = shown and "OnShow" or "OnHide", {}
    for _, object in ipairs(listeners) do
      if object.scripts[script] and object:IsVisible() ~= shown then table.insert(changing, object) end
    end
    self.shown = shown
    for _, object in ipairs(changing) do
      if object:IsVisible() == shown then object.scripts[script](object) end
    end
  end

  -- As Blizzard_SharedXML/FormattingUtil.lua:72 writes it, with the strings of the client dump for its coins
  local function getMoneyString(copper, separatesThousands)
    local parts = {}
    for index, coin in ipairs({ { 10000, "Gold" }, { 100, "Silver" }, { 1, "Copper" } }) do
      local count = math.floor(copper / coin[1])
      copper = copper % coin[1]
      if count > 0 or index == 3 and #parts == 0 then
        local digits = ("%d"):format(count)
        if separatesThousands and count > 999 then
          digits = digits:reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", ""):gsub(" ", language.separator)
        end
        table.insert(parts, digits .. (game.isColorblind and language.units[index]
          or "|TInterface\\MoneyFrame\\UI-" .. coin[2] .. "Icon:0:0:2:0|t"))
      end
    end
    return table.concat(parts, " ")
  end

  local callbacks = {}
  local function registerCallback(_, event, func, owner)
    callbacks[event] = callbacks[event] or {}
    callbacks[event][owner] = func
  end
  local function unregisterCallback(_, event, owner) callbacks[event][owner] = nil end
  local function doNothing() end
  local gold = { r = 1, g = 0.8, b = 0 }
  local tsmGlobals, tsm = standIns.newTSMGlobals()
  tsm.run()
  local globals = {
    ipairs = ipairs, pairs = pairs, next = next, type = type, tonumber = tonumber, table = table, math = math,
    UIParent = uiParent, UISpecialFrames = {}, SlashCmdList = {},
    GetTime = function() return 1000 end, GetServerTime = function() return 1797854400 end, -- 21 December 2026
    UnitName = function() return "Thornwick" end, GetRealZoneText = function() return "Duskwood" end,
    issecretvalue = function() return false end,
    -- No time passes here. Only the list at a piece of the bar gets what it waits for, see openPiece.
    C_Timer = {
      NewTicker = function() return { Cancel = doNothing } end,
      After = function(_, callback) game.awaited = callback end,
    },
    GetCursorPosition = function() -- never twice the same place
      game.mouseX = (game.mouseX or 0) + 1
      return game.mouseX, 0
    end,
    ChatFrameUtil = { DisplaySystemMessageInPrimary = doNothing },
    PlaySound = doNothing, SOUNDKIT = {},
    GetMoneyString = getMoneyString, HOURS_MINUTES_SECONDS = "%.2d:%.2d:%.2d",
    TextSizeManager = { GetScale = function() return 1 end }, GetFontInfo = getFontInfo,
    EventRegistry = {
      RegisterCallback = registerCallback, UnregisterCallback = unregisterCallback,
      TriggerEvent = standIns.newTrigger(callbacks),
    },
    CVarCallbackRegistry = { RegisterCallback = registerCallback, UnregisterCallback = unregisterCallback },
    COPPER_PER_SILVER = 100, COPPER_PER_GOLD = 10000, NORMAL_FONT_COLOR = gold,
    START = "Start", RESET = "Reset", ITEMS = "Items", TOTAL = "Total", SELL_PRICE = "Sell Price",
    RETRIEVING_ITEM_INFO = "Retrieving item information", QUEUED_STATUS_SUSPENDED = "Paused",

    ContainerFrameCombinedBags = strict("bag window", { IsVisible = function() return false end }),
    NUM_CONTAINER_FRAMES = 0,
    Enum = strict("Enum", {
      ItemQuality = { Poor = 0, Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 },
      StatusBarInterpolation = { ExponentialEaseOut = 1 },
    }),
    C_Item = strict("C_Item", { -- the two items of the language, by their numbers, and any other is still loading
      GetItemInfoInstant = function(link)
        local id = tonumber(link:match("item:(%d+)"))
        return id, "", "", "", "icon", 0, 0
      end,
      GetItemInfo = function(link)
        local name = language.items[tonumber(link:match("item:(%d+)"))]
        if name then return name, link, 1 end
      end,
    }),
    ColorManager = { GetColorDataForItemQuality = function() return gold end },
    NineSliceUtil = { UpdateCornerCropping = doNothing },
  }
  for _, more in ipairs({
    (standIns.newHistoryGlobals(createFrame, game)), standIns.newOptionsGlobals(game, createFrame, uiParent),
    standIns.newGoldGlobals(), (standIns.newTooltip(gold)), tsmGlobals, standIns.texts.English, language.texts,
  }) do
    for name, value in pairs(more) do globals[name] = value end
  end
  function globals.CreateFrame(frameType, name, parent, template)
    local frame = createFrame(frameType, name, parent, template)
    if template == "DefaultPanelFlatTemplate" then
      frame.TitleContainer.height = 20 -- Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:486-491
      frame:SetTitleOffsets(30, -24)
    end
    return frame
  end
  function globals.FormatShortDate(day, month, year)
    if language.name == "English" then return ("%d/%02d/%02d"):format(month, day, year) end
    return ("%d.%02d.%02d"):format(day, month, year)
  end

  local writable = standIns.newWritable(toc)
  standIns.addMinimap(game, globals, writable, created, uiParent)
  local environment = strict("_G", globals, writable)
  globals._G = environment
  local ns = {}
  standIns.loadFiles(game, toc, environment, ns)
  for _, object in ipairs(created) do addListener(object) end -- those that a template has given a handler
  if isPlain then ns.LAST_SAVED, ns.START_SAVES = "", "" end

  local function fire(event, ...)
    for index = 1, #created do
      local frame = created[index]
      if frame.events[event] then frame.scripts.OnEvent(frame, event, ...) end
    end
  end
  -- As after another Text Size, which measures and draws an open window anew
  local function drawAnew(window) callbacks["GoldStacks.TextSize"][window](window) end

  writable.GoldStacksDB, writable.GoldStacksCharacterDB = true, true
  globals.GoldStacksDB = {}
  local saved = { window = { isOpen = true }, trackerTSM = false }
  globals.GoldStacksCharacterDB = saved
  fire("ADDON_LOADED", "GoldStacks")
  fire("PLAYER_ENTERING_WORLD", true, false)

  game.created, game.getLineHeight, game.getLines = created, getLineHeight, getLines
  function game.settle() glide(1) end -- the bar of the tracker is where it glides to
  game.tracker, game.history, game.loot = game.GoldStacksTracker, game.GoldStacksHistory, game.GoldStacksLoot
  for _, window in ipairs({ game.tracker, game.history, game.loot }) do
    window.isPlaced = true -- dragged by the player, so that none looks for its place
  end

  function game.setSize(word)
    globals.GoldStacksDB.textSize = word
    ns.applyTextSize()
  end
  function game.setColorblind(isColorblind) game.isColorblind = isColorblind end
  game.switchTSM = ns.switchTrackerTSM
  function game.playSession(session)
    saved.session = session
    fire("PLAYER_ENTERING_WORLD", false, true) -- a reload, after which a running session goes on
    drawAnew(game.tracker)
  end
  function game.playHistory(entries)
    globals.GoldStacksDB.history = entries
    if not game.history:IsShown() then ns.toggleHistory(game.tracker) end
    drawAnew(game.history)
  end
  function game.openLoot(entry)
    game.closeLoot()
    ns.toggleLoot(game.tracker, entry)
  end
  function game.closeLoot() game.GoldStacksLoot:Hide() end
  game.clickSaved = ns.toggleSaved
  function game.lootCoins() fire("CHAT_MSG_MONEY", "You loot 5 Copper") end
  function game.enter(name)
    game.instance = name and { name, "party" }
    fire("ZONE_CHANGED_NEW_AREA")
  end
  function game.press(button) button.scripts.OnClick(button, "LeftButton", false) end
  function game.getPieces()
    return findAll(game, function(object)
      return object.parent == game.tracker.barBox and rawget(object, "takesMouse") and object:IsVisible()
    end)
  end
  local pieceList = findAll(game, function(object)
    return object.template == "TooltipBackdropTemplate" and object.parent == game.tracker
  end)[1]
  function game.openPiece(piece)
    piece.scripts.OnEnter(piece)
    if not pieceList:IsVisible() then game.awaited() end
    assert(pieceList:IsVisible(), "there is no list at the piece")
    return pieceList
  end
  game.plain = standIns.openPlain(ns, 2000, 600)
  function game.drawWords(...) ns.drawWords(game.plain, ...) end
  function game.getMoneyString(copper) return getMoneyString(copper, true) end
  function game.placeAnew(width, height)
    uiParent:SetSize(width, height)
    game.plain:Hide()
    ns.resetPlaces()
  end
  return game
end

-- Call it again when there are new rows.
local function describeLoot(game, window)
  local parts = spacing.newParts()
  local content = window.content
  parts.add(window.title, "title", "the title")
  parts.add(window.closeButton, "corner", "the X of the window", nil, { margin = 4, sideMargin = 4 }) -- clear margins
  parts.add(window.number, "number", "the number", nil, { isCentered = true })
  spacing.addWords(parts, window)
  parts.known[window.light] = true
  local second = window.secondLine
  parts.add(second.name, "secondWord", '"Auction" below the number', second)
  parts.add(second.sum, "secondSum", "the sum below the number", second,
    { isCentered = true, startsAt = parts[#parts] })
  parts.add(window.upperLine, "thinLine", "the upper thin line")
  parts.add(window.lowerLine, "thinLine", "the lower thin line")

  local function textsIn(font) -- without the one that only measures
    return findAll(game, function(object) return object.parent == content and object.font == font end)
  end
  local zone, vendorHead = unpack(textsIn("GoldStacksFontNormal"))
  -- The other head stands in what answers to pointing at it, which has no picture of its own at rest.
  local secondHead = findAll(game, function(object)
    return object.font == "GoldStacksFontNormal" and object.text == "Auction" and object.parent ~= second
      and object.parent.parent == content
  end)[1]
  spacing.addZone(parts, zone, "the session")
  parts.add(vendorHead, "head", "the head of the first values", "heads")
  parts.add(secondHead, "head", "the head of the second values", "heads")
  parts.secondHead = secondHead
  local newButton = findAll(game, function(object)
    return object.frameType == "Button" and object.parent == content
  end)[1]
  parts.known[newButton] = true
  parts.add(newButton.arrow, "arrow", 'the arrow of "3 new"', "heads")
  parts.add(newButton.label, "newWord", '"3 new"', "heads")
  parts.newWord = newButton.label
  local allFacts = findAll(game, function(object) return object.parent == content and rawget(object, "day") end)
  spacing.addFacts(parts, allFacts[1], "the session")
  local started, note = unpack(textsIn("GoldStacksFontHighlightSmall"))
  parts.add(started, "note", "when it was started", nil, { isCentered = true })
  parts.add(textsIn("GoldStacksFontHighlight")[1], "note", "the sentence", nil, { isCentered = true })
  parts.add(note, "note", "the note", nil, { isCentered = true })

  parts.firstValues = {} -- which end a line only without TSM
  local rows = findAll(game, function(object) return object.parent == window.list and rawget(object, "parts") end)
  for _, row in ipairs(rows) do
    parts.add(row.time, "lootTime", "the time of a line", row)
    parts.add(row.icon, "listIcon", "the icon of a line", row)
    parts.add(row.name, "listName", "the name in a line", row)
    parts.add(row.count, "count", "the count in a line", row)
    parts.add(row.vendor, "value", "the first value of a line", row)
    table.insert(parts.firstValues, parts[#parts])
    parts.add(row.second, "value", "the second value of a line", row, { isAtEnd = true })
    parts.add(row.day, "fact", "a day in the list", row)
  end
  parts.list = window.list
  parts.rightMargin, parts.amountMargin = 12, 30 -- the scroll bar stands behind the values
  return parts
end

-- The list at a piece of the bar. Call it again when there are new rows.
local function describePiece(game, list)
  local parts = spacing.newParts()
  local content = findAll(game, function(object) return object.covers == list and object.frameType end)[1]
  local function findIn(parent, field, value)
    return findAll(game, function(object) return object.parent == parent and rawget(object, field) == value end)
  end
  parts.add(findIn(content, "width", 12)[1], "plate", "the plate", "top")
  parts.known[findIn(content, "width", 14)[1] ] = true -- the black edge of it
  local name, vendorHead = unpack(findIn(content, "font", "GoldStacksFontNormal"))
  local share, sentence, otherSentence = unpack(findIn(content, "font", "GoldStacksFontHighlight"))
  parts.add(name, "rarity", "the name of the piece", "top")
  parts.add(share, "share", "its share", "top")
  parts.add(findIn(content, "font", "GoldStacksFontNumber")[1], "headSum", "the first sum on top", "top")
  parts.add(vendorHead, "head", "the head of the first values", "heads")
  parts.add(sentence, "note", "the first sentence")
  parts.add(otherSentence, "note", "the second sentence")
  local secondHead = findAll(game, function(object)
    return object.text == "Auction" and object.parent.parent == content
  end)[1]
  parts.add(secondHead, "head", "the head of the second values", "heads")
  parts.add(findIn(secondHead.parent, "font", "GoldStacksFontNumber")[1], "headSum", "the second sum on top", "top")
  parts.secondHead = secondHead
  parts.list = findAll(game, function(object)
    return object.template == "WowScrollBoxList" and object.parent.parent == content
  end)[1]
  parts.add(findIn(parts.list.parent, "atlas", "UI-Character-Info-ScrollLine-Long")[1], "thinLine", "the thin line")

  parts.firstValues = {} -- which end a line only without TSM
  for _, row in ipairs(findAll(game, function(object)
    return object.parent == parts.list and rawget(object, "icon")
  end)) do
    parts.add(row.icon, "listIcon", "the icon of a line", row)
    parts.add(row.name, "listName", "the name in a line", row)
    parts.add(row.count, "count", "the count in a line", row)
    parts.add(row.vendor, "value", "the first value of a line", row)
    table.insert(parts.firstValues, parts[#parts])
    parts.add(row.second, "value", "the second value of a line", row, { isAtEnd = true })
  end
  parts.leftMargin, parts.rightMargin = 12, 28 -- the scroll bar stands behind the values
  return parts
end

-- The cases

local case -- what is played at the moment: { language, size, isColorblind, what, hasTSM }
local wrongSizes = {} -- a line for each case in which the list of loot has another size than LOOT_SIZES

local function gold(amount, silver, copper) return amount * 10000 + (silver or 0) * 100 + (copper or 0) end
local AMOUNTS = { 1, gold(99, 99, 99), gold(1234), gold(88888, 88, 88), gold(1234567) }
local AMOUNTS_IN_WORDS = {
  "1 copper", "99 gold 99 silver 99 copper", "1,234 gold", "88,888 gold 88 silver 88 copper", "1,234,567 gold",
}
local TIMES = { 59 * 60, 100 * 3600 - 1, 100 * 3600 }
local SIZES = { "small", "medium", "large", "extraLarge", "huge", "gigantic" }
-- Of the bar of the gold tracker from the left: the coins, each rarity, and what has none, as a session has them
local PIECES = { "coins", 0, 1, 2, 3, 4, 5, 6, 7, 8, "?" }
local FORMS = { "large", "small" }
-- Of the gold tracker without a session, in English and with coins: large and small, without TSM and with it. At 200%
-- the row with the usual amount is wider than the buttons. Its parts: 24 + 8 for the icon, 69 for "Coins", 16, 112 for
-- the gold, 8, 62 for the silver, 8 and 62 for the copper, and 32 for the edges. With TSM the widest name is "Auction"
-- with 90, which makes 422.
local WINDOW_SIZES = {
  medium = { { "269 254", "269 84" }, { "269 294", "269 100" } },
  gigantic = { { "401 352", "401 122" }, { "422 418", "422 152" } },
}

-- Where the words in the place of the number stand in the gold tracker at 100%, in the same order, and for the large
-- form while nothing runs: how far the middle of the first line and that of the line below it are from the upper edge
-- of the window. In the first minute there is only the first, in the middle of the number, or of number and "Auction".
local RESTING_PLACES = { { "62.5 83.5", "41 62" }, { "70.5 91.5", "49 70" } }
local FIRST_MINUTE_PLACES = { "41", "49" }

local function expectNear(name, actual, expected)
  assert(math.abs(actual - expected) < 0.01, ("%s, %s: %.3f instead of %.3f"):format(name, spacing.getCaseName(),
    actual, expected))
end

-- The words alone, without anything beside them: both lines together in the middle between two edges, each of them in
-- the middle of the window, and a line that is too wide for the room smaller but whole.
local function playWords(game)
  local window, scale = game.plain, spacing.SCALES[case.size]
  local words = window.words
  local parts = spacing.newParts()
  spacing.addWords(parts, window)
  parts.rightMargin = 14
  local FIRST_LINE, SECOND_LINE = 24 * scale + 2, 14 * scale + 2
  local LONG = "Reset in the tracker ends a session and saves it here."
  local entries = {
    { "words alone", { words = "First minute" }, 0 },
    { "a short sentence", { words = "No session", line = "Start one to count your gold." }, SECOND_LINE },
    { "a sentence that wraps", { words = "No sessions yet", text = LONG, width = 200 * scale } },
    { "a short sentence after that", { words = "Not saved", line = "Nothing was counted." }, SECOND_LINE },
  }
  for index, amount in ipairs(AMOUNTS) do
    table.insert(entries, { AMOUNTS_IN_WORDS[index] .. " per hour",
      { words = "Session saved", sum = game.getMoneyString(amount) }, SECOND_LINE })
  end
  -- Returns how wide the client tells this text to be, and how high its letters are.
  local function measureText(text) return text:GetUnboundedStringWidthForText(text.text), game.getLineHeight(text) end

  for _, entry in ipairs(entries) do
    local name, pair, secondLine = unpack(entry, 1, 3)
    case.what = name
    game.drawWords(pair, 50, 350, 1000)
    measure(game, window, parts, "the words")
    local amount = words.amount
    local second = words.sentence:IsVisible() and words.sentence or amount:IsVisible() and amount.sum
    expectNear("letters of the words", game.getLineHeight(words.first), 18 * scale)
    if not secondLine then
      local lineCount, widest = game.getLines(words.sentence)
      assert(lineCount > 1 and widest <= 200 * scale, "the long sentence does not wrap")
      expectNear("letters of the long sentence", game.getLineHeight(second), 12 * scale)
      secondLine = lineCount * 12 * scale
    elseif second then
      expectNear("letters of the second line", game.getLineHeight(second), (pair.sum and 14 or 10) * scale)
    end
    -- The content begins 20 below the upper edge of the window.
    local firstMiddle, secondMiddle = findWords(window)
    expectNear("middle of the words", firstMiddle, 20 + 200 - secondLine / 2)
    assert((secondMiddle ~= nil) == (secondLine > 0), "a second line that should not be there, or none")
    if secondMiddle then expectNear("middle of the line below", secondMiddle, 20 + 200 + FIRST_LINE / 2) end

    -- In a room in which neither line fits
    local room = 40 * scale
    game.drawWords(pair, 50, 350, room)
    case.what = name .. ", in too little room"
    measure(game, window, parts, "the words")
    local firstWidth, firstHeight = measureText(words.first)
    assert(words.first.text == pair.words and firstWidth <= room + 0.01 and firstHeight < 18 * scale, "too wide")
    if pair.line then
      local width, height = measureText(words.sentence)
      assert(words.sentence.text == pair.line and not words.sentence.width, "a short sentence that can be cut")
      assert(width <= room + 0.01 and height < 10 * scale, "a short sentence that is too wide")
    elseif pair.sum then
      local _, sumHeight = measureText(amount.sum)
      local _, perHourHeight = measureText(amount.perHour)
      assert(amount.sum.text == pair.sum and amount.perHour.text == "per hour", "a part of the amount is missing")
      expectNear("width of the amount", amount.width, room)
      expectNear("both parts of the amount get lower alike", sumHeight / 14, perHourHeight / 12)
      assert(sumHeight < 14 * scale, "the letters of the amount are not lower")
    end
    local firstAgain, secondAgain = findWords(window)
    expectNear("middle of the smaller words", firstAgain, firstMiddle)
    if secondAgain and not pair.text then expectNear("middle of the smaller line", secondAgain, secondMiddle) end

    -- Further right, as in a window with a list
    game.drawWords(pair, 50, 350, 1000, 7)
    expectNear("further right", (words.first:GetLeft() + words.first:GetRight()) / 2
      - (window.content:GetLeft() + window.content:GetRight()) / 2, 7)
  end
  game.drawWords(nil)
  assert(not words:IsVisible(), "words that nobody wants")
end

local function newSession(seconds, isRunning, fields)
  local session = { activeSeconds = seconds, runningSince = isRunning and 1000 or nil, waiting = {}, coins = 0,
    items = 0, isIncomplete = false }
  for key, value in pairs(fields or {}) do session[key] = value end
  return session
end
-- With TSM. second: its sum by the prices of TSM, amount: by those of a vendor. More in fields as for newSession
local function newSecondSession(seconds, isRunning, amount, second, fields)
  local session = newSession(seconds, isRunning, fields)
  session.items, session.secondMore, session.lines = amount, second - amount, {}
  return session
end

-- Adds what the tracker has only while it shows a saved session. parts: from describeTracker. Returns these parts.
local function addSavedParts(game, parts)
  local saved = standIns.findSaved(game.created, game.tracker)
  parts.add(saved.number, "number", "the number of a saved session", "saved number")
  parts.add(saved.perHour, "perHour", '"per hour" behind it', "saved number",
    { isCentered = true, startsAt = parts[#parts] })
  parts.add(saved.zone, "place", "the place of a saved session", "saved place")
  parts.add(saved.zone.front, "placeSign", "the sign before this place", "saved place")
  parts.add(saved.zone.behind, "placeSign", "the sign behind this place", "saved place")
  for _, name in ipairs({ "day", "length", "character", "word" }) do
    parts.add(saved.facts[name], "savedFact", "the facts of a saved session", "saved facts")
  end
  parts.add(saved.facts.sign, "yellowSign", "the yellow sign of a saved session", "saved facts")
  parts.add(saved.sentence, "note", "what stands in place of the bar", nil, { isCentered = true })
  parts.add(saved.current, "current", '"Current session"')
  parts.add(saved.state, "state", "what the present session does")
  parts.add(saved.back, "history", "Back", "buttons")
  return saved
end

-- plain: the same game without the two notes about another dungeon
local function playTracker(game, plain, language)
  local window = game.tracker
  local parts = spacing.describeTracker(game, window)
  local function measureForms(what)
    case.what = what .. (case.hasTSM and ", with TSM" or "")
    for index, form in ipairs(FORMS) do
      game.settle()
      measure(game, window, parts, ("the %s gold tracker"):format(form))
      standIns.clickArrow(window, index == 1 and "Minimize" or "Maximize")
    end
  end
  local function readSizes() -- of the large and of the small form
    local sizes = {}
    for index = 1, 2 do
      sizes[index] = window.width .. " " .. window.height
      standIns.clickArrow(window, index == 1 and "Minimize" or "Maximize")
    end
    return sizes
  end
  -- Measures both forms as above. All states with words have the same size, which is that of WINDOW_SIZES, and at 100%
  -- the words stand where they belong. places: of the words in the large and in the small form
  -- sizes: what readSizes has returned for the session whose amounts are still there, left out for the usual size
  local wordSizes = {} -- of both forms, without TSM and with it
  if WINDOW_SIZES[case.size] and case.language == "English" and not case.isColorblind then
    local without, with = unpack(WINDOW_SIZES[case.size])
    wordSizes = { without[1], without[2], with[1], with[2] }
  end
  local function measureWords(what, places, sizes)
    measureForms(what)
    for index, form in ipairs(FORMS) do
      local at = ("the %s gold tracker, %s"):format(form, spacing.getCaseName())
      local size, sizeIndex = window.width .. " " .. window.height, index + (case.hasTSM and 2 or 0)
      wordSizes[sizeIndex] = wordSizes[sizeIndex] or size
      local expected = sizes and sizes[index] or wordSizes[sizeIndex]
      assert(size == expected, ("%s: %s instead of %s"):format(at, size, expected))
      if case.size == "medium" then
        local first, second = findWords(window)
        local place = ("%g%s"):format(first, second and (" %g"):format(second) or "")
        assert(place == places[index], ("%s: the words at %s instead of %s"):format(at, place, places[index]))
      end
      standIns.clickArrow(window, index == 1 and "Minimize" or "Maximize")
    end
  end
  local function measureResting(what, sizes) measureWords(what, RESTING_PLACES[case.hasTSM and 2 or 1], sizes) end
  local function play(what, session)
    game.playSession(session)
    measureForms(what)
  end
  -- A Reset that saves this session. Its amounts stay, and the window has the size that it had with it.
  local function playSaved(what, session)
    game.playSession(session)
    local sizes = readSizes()
    game.press(window.resetButton)
    assert(window.words.amount:IsVisible(), "no amount per hour stands there: " .. what)
    measureResting("saved, " .. what, sizes)
  end
  -- What Reset leaves behind, and the first minute. Each state of the window in which it says words in place of the
  -- number
  local function playWithoutNumber()
    playSaved("12,345 gold 67 silver", newSession(3600, false, { coins = gold(12345, 67) }))
    playSaved("0 copper per hour", newSession(3600 * 24, false, { coins = 1 }))
    for what, session in pairs({ ["too short"] = newSession(59), ["nothing"] = newSession(3600) }) do
      game.playSession(session)
      game.press(window.resetButton)
      measureResting("no session after Reset, " .. what)
    end
    local place = FIRST_MINUTE_PLACES[case.hasTSM and 2 or 1]
    for what, isRunning in pairs({ running = true, paused = false }) do
      game.playSession(newSession(59, isRunning, { coins = AMOUNTS[2], isIncomplete = true }))
      measureWords("the first minute, " .. what, { place, place })
    end
  end

  -- The pieces of the bar: each alone, each two side by side, and all of them with each in turn the widest. Paused, so
  -- that the word lies on them. Together they fill the bar, which is 36 narrower than the window.
  local function playPieces()
    local function playValues(what, values) -- by their places in PIECES
      local session, sums = newSession(3600, false), {}
      for index = 1, #PIECES do
        local value = values[index] or 0
        if index == 1 then
          session.coins = value
        elseif value > 0 then
          sums["item:" .. index + 100] = ("%s %d 0 1"):format(PIECES[index], value)
          session.items = session.items + value
        end
      end
      session.itemSums = sums
      game.playSession(session)
      game.settle()
      case.what = "paused, " .. what
      measure(game, window, parts, "the large gold tracker")
      local index, finish = 0, 20 -- where the bar begins: 18 for the content, less 4 for its box, and 6 within that
      for _, part in ipairs(parts) do
        if part.kind == "piece" then
          index = index + 1
          assert((part.right - part.left > 1e-6) == (values[index] ~= nil), ("piece %d, %s"):format(index,
            spacing.getCaseName()))
          expectNear("where piece " .. index .. " begins", part.left, finish)
          finish = part.right
        end
      end
      expectNear("where the last piece ends", finish, 20 + window.width - 36)
    end
    for index, name in ipairs(PIECES) do
      playValues("only " .. name, { [index] = 500 })
      for other = index + 1, #PIECES do
        playValues(name .. " beside " .. PIECES[other], { [index] = 500, [other] = 700 })
      end
      local all = {}
      for other = 1, #PIECES do all[other] = other == index and 100000 or 1 end
      playValues("all, and the most of " .. name, all)
    end
  end

  if not game.hasPlayed then -- only once, because the addon keeps its session until Reset
    game.playSession()
    measureResting("no session after a login")
    case.hasTSM = true
    game.switchTSM(true)
    measureResting("no session after a login")
    case.hasTSM = nil
    game.switchTSM(false)
  end
  for index, amount in ipairs(AMOUNTS) do
    for _, seconds in ipairs(TIMES) do
      local what = ("%s in %d seconds"):format(AMOUNTS_IN_WORDS[index], seconds)
      play(what .. ", running", newSession(seconds, true, { coins = amount, hasShare = true }))
      play(what .. ", paused and loading", newSession(seconds, false, { items = amount, waiting = { link = 1 } }))
    end
    play(AMOUNTS_IN_WORDS[index] .. " in the first minute", newSession(30, true, { coins = amount }))
    playSaved(AMOUNTS_IN_WORDS[index], newSession(TIMES[1], false, { coins = amount, hasShare = true }))
  end
  play("1,000 hours, paused and incomplete",
    newSession(1000 * 3600, false, { coins = AMOUNTS[4], items = AMOUNTS[4], isIncomplete = true }))
  play("an hour without loot", newSession(3600))
  playPieces()
  playWithoutNumber()
  game.press(window.resetButton)

  -- With TSM: the line below the number and the row below Total, each amount once beside the same one and once beside
  -- the one from the other end of the list, and every note.
  case.hasTSM = true
  game.switchTSM(true)
  measureResting("switched on without a session")
  for index, amount in ipairs(AMOUNTS) do
    for _, other in ipairs({ index, #AMOUNTS + 1 - index }) do
      local second = AMOUNTS[other]
      local of = ("%s, and %s by TSM"):format(AMOUNTS_IN_WORDS[index], AMOUNTS_IN_WORDS[other])
      for _, seconds in ipairs(TIMES) do
        local what = ("%s, in %d seconds"):format(of, seconds)
        play(what .. ", running", newSecondSession(seconds, true, amount, second, { secondMissed = true }))
        play(what .. ", paused and loading",
          newSecondSession(seconds, false, amount, second, { waiting = { link = 1 } }))
      end
      play(of .. ", in the first minute", newSecondSession(30, true, amount, second))
      play(of .. ", in the first full minute", newSecondSession(60, true, amount, second, { hasShare = true }))
      playSaved(of, newSecondSession(TIMES[1], false, amount, second, { secondMissed = true }))
    end
    -- Saved while TSM was switched off, so the row "Auction" says "--".
    game.switchTSM(false)
    game.playSession(newSession(TIMES[1], false, { items = amount }))
    game.press(window.resetButton)
    game.switchTSM(true)
    assert(window.words.amount:IsVisible(), "no amount per hour stands there")
    measureForms(AMOUNTS_IN_WORDS[index] .. ", saved without a second value")
  end
  -- The highest sum there can be, 200,000,000 gold, in the shortest time that has a value per hour, and one too high
  play("the highest sum", newSecondSession(60, true, 1, 2e12))
  play("a sum too high", newSecondSession(3600, false, 1, 2e12, { coins = 1, isIncomplete = true }))
  playWithoutNumber()

  -- The two notes about another dungeon, without TSM and with it: right behind the door, and while a session is paused
  -- there, where the button says "Start". Neither makes the window larger than it would be without them, large and
  -- small.
  for _, hasTSM in ipairs({ false, true }) do
    case.hasTSM = hasTSM or nil
    for text, isRunning in pairs({
      ["Your last session was saved."] = true, ["Start saves this session first."] = false,
    }) do
      local sizes = {}
      for index, of in ipairs({ game, plain }) do
        of.switchTSM(hasTSM)
        if not isRunning then of.enter(language.zones[2]) end
        of.playSession(newSession(3600, isRunning, { coins = AMOUNTS[2], zones = {} }))
        if isRunning then of.enter(language.zones[2]) end
        if of == game then
          assert(window.note.text == text, "the note behind a door: " .. window.note.text)
          local word = window.mainButton.text
          assert(word == (isRunning and "Pause" or language.texts and language.texts.START or "Start"), word)
        end
        sizes[index] = ""
        for _, action in ipairs({ "Minimize", "Maximize" }) do
          sizes[index] = sizes[index] .. ("%g by %g, "):format(of.tracker.width, of.tracker.height)
          standIns.clickArrow(of.tracker, action)
        end
      end
      assert(sizes[1] == sizes[2], ("%s at %s: with the note %s, without it %s"):format(language.name, case.size,
        sizes[1], sizes[2]))
      measureForms('with "' .. text .. '"')
      for _, of in ipairs({ game, plain }) do
        of.press(of.tracker.resetButton)
        of.enter(nil)
      end
    end
  end
  addSavedParts(game, parts)
  spacing.expectAllKnown(game, window, parts)
  game.playSession()
  game.switchTSM(false)
  case.hasTSM = nil
  game.hasPlayed = true
end

-- seconds: 1 hour if left out. zones: of the entry, as standIns.spendIn takes them
local function newEntry(copper, character, isIncomplete, seconds, ...)
  return standIns.spendIn({
    startedAt = 1797854400, character = character, seconds = seconds or 3600, copper = copper,
    isIncomplete = isIncomplete or false,
  }, ...)
end

-- The tracker with saved sessions, while the present one runs, is paused, or is none: number with "per hour", place,
-- facts and the lower left, with and without an auction value, the longest place and name, and one of which only the
-- total is known or whose rarities are still missing. Whatever it shows, the window has the size that it has without a
-- saved session, apart from amounts above 88,888 gold.
local function playSavedSessions(game, language)
  local window = game.tracker
  local parts = spacing.describeTracker(game, window)
  local saved = addSavedParts(game, parts)
  spacing.expectAllKnown(game, window, parts)

  local OPEN, DUNGEON = { language.zones[1], 3600 }, { language.zones[2], 3600, "party" }
  local PLUS, VISIT = { language.zones[3], 2400 }, { "Molten Core", 1200, "raid" }
  local LONG = { language.zones[2] .. ", " .. language.zones[1], 3600, "party" } -- longer than any of the game
  local sums = {}
  for index, quality in ipairs({ 0, 1, 2, 3, 4, 5 }) do sums["item:" .. index] = quality .. " 100 0 1" end
  local entries = {}
  local function add(what, entry, fields)
    for key, value in pairs(fields or {}) do entry[key] = value end
    table.insert(entries, { what = what, entry = entry })
  end
  for index, amount in ipairs(AMOUNTS) do
    local zones = index % 2 == 0 and { DUNGEON } or { PLUS, VISIT }
    add(AMOUNTS_IN_WORDS[index], newEntry(amount, "Al", index % 2 == 0, nil, unpack(zones)),
      { coins = amount, raritySums = {}, secondMore = AMOUNTS[#AMOUNTS + 1 - index] - amount })
  end
  add("items of all rarities", newEntry(1100, "Thornwick", true, 100 * 3600 - 1, DUNGEON),
    { coins = 500, itemSums = sums, secondMore = 4321 })
  add("without an auction value", newEntry(gold(99, 99, 99), "Thornwick", false, nil, DUNGEON), { coins = 5 })
  add("with a short place", newEntry(gold(8, 8, 8), "Al", false, 60, { "Ur", 60, "party" }),
    { coins = 80808, secondMore = gold(12, 34, 56) })
  add("with a sign behind a short place", newEntry(gold(8, 8, 8), "Al", false, nil, { "Ur", 2400 }, VISIT),
    { coins = 80808, secondMore = gold(8888, 88, 88) })
  add("the longest place and name", newEntry(gold(12345, 67), "Wolfmandwarf", true, 99 * 3600 - 60, LONG),
    { coins = gold(12345, 67), secondMore = 0 })
  add("only its total", newEntry(gold(88888, 88, 88), "Grimhollow", true, nil, OPEN), { secondMore = 5 })
  local ASKED = "while the game is asked for its rarities" -- of an item that is still loading
  add(ASKED, newEntry(gold(88888, 88, 88), "Grimhollow", true, nil, OPEN),
    { coins = 5, itemSums = { ["item:99"] = "? 100 0 1" }, secondMore = 5 })
  add("nothing that a vendor buys", newEntry(0, "Al", false, nil, PLUS, VISIT), { coins = 0, secondMore = 300 })

  -- Number, place and facts stand in the middle of the window, and none of them is wider than the content.
  local function expectInside(object, what)
    local left, right = object:GetLeft() * object:GetEffectiveScale(), object:GetRight() * object:GetEffectiveScale()
    local from, to = window.content:GetLeft(), window.content:GetRight()
    expectNear("the middle of " .. what, left + right, from + to)
    assert(left >= from - 0.01 and right <= to + 0.01, what .. " is wider than the window, " .. spacing.getCaseName())
  end

  for _, hasTSM in ipairs({ false, true }) do
    case.hasTSM = hasTSM or nil
    game.switchTSM(hasTSM)
    for what, session in pairs({
      ["running"] = newSession(3600 * 99, true, { coins = 500 }), ["paused"] = newSession(3600 * 999, false),
      ["none"] = false,
    }) do
      if session then
        game.playSession(session)
      else
        game.playSession(newSession(30))
        game.press(window.resetButton)
      end
      local width, height = window.width, window.height
      for _, one in ipairs(entries) do
        local entry = one.entry
        game.clickSaved(entry)
        game.settle()
        case.what = ("a saved session, %s, the present one is %s%s"):format(one.what, what,
          hasTSM and ", with TSM" or "")
        measure(game, window, parts, "the gold tracker with a saved session")
        assert(saved.frame:IsVisible() and window.height == height, "another height, " .. spacing.getCaseName())
        local isLarge = entry.copper > AMOUNTS[4] or hasTSM and entry.copper + (entry.secondMore or 0) > AMOUNTS[4]
        assert(window.width == width or isLarge and window.width > width, ("%g wide instead of %g, %s"):format(
          window.width, width, spacing.getCaseName()))
        expectInside(saved.number.parent, "the number")
        expectInside(saved.zone.parent, "the place")
        expectInside(saved.facts, "the facts")
        local hasBar = window.barBox:IsVisible()
        assert(hasBar == (entry.coins ~= nil and one.what ~= ASKED) and hasBar ~= saved.sentence:IsVisible(),
          "bar or sentence, " .. spacing.getCaseName())
      end
      game.clickSaved(entries[#entries].entry)
      assert(not saved.frame:IsVisible() and window.width == width and window.height == height, "another size after it")
    end
  end
  game.playSession()
  game.switchTSM(false)
  case.hasTSM = nil
end

-- The list at each piece of the bar: all rarities and what has none, each amount in each column beside short and long
-- names and every count, names that are missing, and what stands there without items.
local function playPieceLists(game)
  local parts, objects
  -- Opens the list at every piece of this session.
  local function measureLists(what)
    local width
    for index, piece in ipairs(game.getPieces()) do
      local list = game.openPiece(piece)
      if objects ~= #game.created then -- there are new rows
        parts, objects = describePiece(game, list), #game.created
        spacing.expectAllKnown(game, list, parts)
      end
      for _, part in ipairs(parts.firstValues) do part.isAtEnd = not parts.secondHead:IsVisible() end
      case.what = ("%s, piece %d%s"):format(what, index, case.hasTSM and ", with TSM" or "")
      local _, _, lineCount = parts.list.takeCost()
      measure(game, list, parts, "the list at a piece", lineCount > 8)
      width = width or list.width
      expectNear("the width of the list", list.width, width)
      assert(list.width >= game.tracker.width + 8, "the list is narrower than the content of the tracker")
    end
  end
  local function play(what, itemSums, coins)
    local session, items = newSession(3600, false, { coins = coins, hasShare = true, itemSums = itemSums }), 0
    for _, text in pairs(itemSums) do items = items + tonumber(text:match("^%S+ (%d+)")) end
    session.items = items
    game.playSession(session)
    measureLists(what)
    return session
  end

  local all, count = {}, 1
  for quality = 0, 8 do
    local id = 0
    for index = 1, quality == 1 and 2 * #AMOUNTS or 2 do
      local amount = AMOUNTS[(index + quality) % #AMOUNTS + 1]
      id = id % 3 + 1
      all[("item:%d:%d"):format(id, quality * 100 + index)] = ("%d %.0f %.0f %d"):format(quality, amount,
        AMOUNTS[#AMOUNTS - index % #AMOUNTS] - amount, count)
      count = count % 1000 * 10
    end
  end
  all["item:2:99"], all["item:1:99"], all["item:1:98"] = "1 0 0 1000", "1 0 1234 5", "? 500 0 1"
  for _, hasTSM in ipairs({ false, true }) do
    case.hasTSM = hasTSM or nil
    game.switchTSM(hasTSM)
    local session = play("everything", all, AMOUNTS[4])
    session.itemSums = nil
    game.openLoot() -- anything that closes the list
    game.closeLoot()
    measureLists("without the items")
    play("short names and small amounts", { ["item:1:1"] = "2 5 0 1", ["item:1:2"] = "5 88 100 1" }, 1)
    play("long names and small amounts", { ["item:2:1"] = "4 5 0 12", ["item:2:2"] = "2 500 1 1" }, 99)
  end
  game.playSession()
  game.switchTSM(false)
  case.hasTSM = nil
end

-- "Paused" has Reset beside it in the small form, whatever the time is, and the window is as wide as without it.
-- times: in seconds. other: as spacing.expectNotWider takes it. most: how much wider it may be from 100 hours on
-- Returns by how much it is wider at most.
local LONG_TIMES = { 3600, 100 * 3600 - 1, 100 * 3600, 123 * 3600 + 45 * 60 + 7, 1000 * 3600 - 1 }
local LONGEST_TIMES = { 1000 * 3600, unpack(LONG_TIMES) }
local function playLongHours(game, times, other, most)
  local parts, widest = spacing.describeTracker(game, game.tracker), 0
  for _, hasTSM in ipairs({ false, true }) do
    for _, of in ipairs({ game, other }) do of.switchTSM(hasTSM) end
    for _, seconds in ipairs(times) do
      for _, isRunning in ipairs({ true, false }) do
        case.what = ("%d seconds, %s%s"):format(seconds, isRunning and "running" or "paused",
          hasTSM and ", with TSM" or "")
        for _, of in ipairs({ game, other }) do
          of.playSession(newSession(seconds, isRunning, { coins = AMOUNTS[2] }))
        end
        for index, form in ipairs(FORMS) do
          game.settle()
          measure(game, game.tracker, parts, ("the %s gold tracker"):format(form))
          widest = math.max(widest, spacing.expectNotWider(game.tracker, other.tracker,
            seconds < 100 * 3600 and 0 or most))
          for _, of in ipairs({ game, other }) do
            standIns.clickArrow(of.tracker, index == 1 and "Minimize" or "Maximize")
          end
        end
      end
    end
  end
  for _, of in ipairs({ game, other }) do of.switchTSM(false) end
  return widest
end

local function playHistory(game, language)
  local open, dungeon, mixed = language.zones[1], language.zones[2], language.zones[3]
  local OPEN, DUNGEON, RAID = { open, 3600 }, { dungeon, 3600, "party" }, { "Molten Core", 3600, "raid" }
  local PLUS, VISIT, RAID_VISIT = { mixed, 2400 }, { dungeon, 1200, "party" }, { "Molten Core", 1200, "raid" }
  local lists = {
    { "nothing saved", {} },
    { "one session of 1 copper", { newEntry(1, "Al", false, nil, OPEN) } },
    { "one session of 99 gold 99 silver, in a dungeon",
      { newEntry(gold(99, 99, 99), "Thornwick", true, nil, DUNGEON) } },
    { "one session of 1,234,567 gold, with a dungeon",
      { newEntry(gold(1234567), "Grimhollow", true, nil, PLUS, VISIT) } },
    { "two sessions, long in words", {
      newEntry(gold(8, 8), "Al", false, 74 * 60, OPEN), newEntry(1, "Thornwick", true, 100 * 3600 - 1, DUNGEON),
    } },
    { "four sessions", {
      newEntry(gold(1234), "Al", true, nil, PLUS, RAID_VISIT),
      newEntry(gold(88888, 88), "Grimhollow", false, nil, DUNGEON),
      newEntry(gold(0, 88, 88), "Thornwick", true, 100 * 3600, DUNGEON),
      newEntry(gold(88, 88), "Al", true, nil, DUNGEON),
    } },
    { "six sessions", {
      newEntry(gold(88, 88), "Thornwick", false, nil, OPEN), newEntry(gold(99, 99, 99), "Al", true, nil, PLUS, VISIT),
      newEntry(gold(1234, 88), "Grimhollow", true, nil, DUNGEON), newEntry(1, "Al", false, nil, RAID),
      newEntry(gold(88888, 88, 88), "Thornwick", true, 59 * 60, OPEN), newEntry(gold(0, 99), "Al", false, nil, OPEN),
    } },
    { "three sessions of 0 copper per hour", {
      newEntry(0, "Grimhollow", true, nil, PLUS, VISIT), newEntry(0, "Al", false, nil, DUNGEON),
      newEntry(1, "Thornwick", true, 100 * 3600, OPEN),
    } },
    { "one session of 8 gold 8 silver", { newEntry(gold(8, 8), "Al", false, nil, OPEN) } },
  }
  local five, twelve = {}, {}
  for index = 1, 12 do
    twelve[index] = newEntry(gold(88, 88), "Thornwick", index % 2 == 0, nil, index % 3 == 0 and DUNGEON or OPEN)
    five[index] = index <= 5 and twelve[index] or nil
  end
  table.insert(lists, { "five sessions", five })
  table.insert(lists, { "twelve sessions", twelve })
  local window, name = game.history, "the gold history"
  local parts, objects
  for _, list in ipairs(lists) do
    game.playHistory(list[2])
    if objects ~= #game.created then -- there are new rows
      parts, objects = spacing.describeHistory(game, window), #game.created
      spacing.expectAllKnown(game, window, parts)
    end
    local hasScrollBar = #list[2] > 5
    case.what = list[1]
    measure(game, window, parts, name, hasScrollBar)
    spacing.expectFoot(window, parts, #list[2])
    for index, row in ipairs(parts.list.getRows()) do
      row.scripts.OnEnter(row)
      case.what = ("%s, pointing at row %d"):format(list[1], index)
      assert(row.delete:IsVisible(), "a row without its X")
      assert(row.largerCoin.text .. row.smallerCoin.text ~= "", "a row without its amount")
      measure(game, window, parts, name, hasScrollBar)
      row.scripts.OnLeave(row)
    end
  end
end

-- The list of loot. Its sizes in English: the width with 24 hours, with 12 hours and the same two with TSM, and the
-- heights without and with it. With coins in place of letters each column is wider, because "88 88 88" is: three coins
-- of 17.75 instead of the letters of 7.5, 6.8 and 6.8, times 14 / 15, so 99.35 instead of 69.35, which is 30 more at
-- 100% and 60 at 200%. The columns leave more room than the longest note needs. With 24 hours and letters at 200% that
-- is 89 + 10 + 20 + 6 + 285 + 12 + 139 + 48.
local LOOT_SIZES = {
  medium = { letters = { 401, 420, 487, 506 }, coins = { 431, 450, 547, 566 }, heights = { 392, 412 } },
  gigantic = { letters = { 609, 648, 764, 803 }, coins = { 669, 708, 884, 923 }, heights = { 578, 612 } },
}
local EGG, PATTERN, UNKNOWN_ITEM = "item:1::::::::20:1491", "item:2::::::::20:1491", "item:3::::::::20:1491"
local LOOTED_AT = 1797854400 -- 21 December 2026

local function playLoot(game, language)
  local window, name = game.loot, "the list of loot"
  local parts, objects
  local function measureList(what, rowCount)
    if objects ~= #game.created then -- there are new rows
      parts, objects = describeLoot(game, window), #game.created
      spacing.expectAllKnown(game, window, parts)
    end
    -- By the head of the second column, because the line below the number says nothing about the lines in the list
    for _, part in ipairs(parts.firstValues) do part.isAtEnd = not parts.secondHead:IsVisible() end
    case.what = ("%s, %s hours%s"):format(what, game.has24Hours and 24 or 12, case.hasTSM and ", with TSM" or "")
    measure(game, window, parts, name, (rowCount or 0) > 10)
  end

  -- Each amount in either column, for coins, a share and an item with each of its names, from 1 to 1,000 of it
  local lines, count = {}, 1
  local function add(line) table.insert(lines, LOOTED_AT + #lines * 61 .. " " .. line) end
  for index, amount in ipairs(AMOUNTS) do
    add(amount)
    add(amount .. " s")
    for _, item in ipairs({ EGG, PATTERN, UNKNOWN_ITEM }) do
      add(("%.0f %.0f %d %s"):format(amount, AMOUNTS[#AMOUNTS + 1 - index], count, item))
      count = count % 1000 * 10
      add(("%.0f - 1 %s"):format(amount, item))
    end
  end
  for _, item in ipairs({ EGG, PATTERN }) do
    add("0 - 2 " .. item)
    add("0 1234 1 " .. item)
    add("? - 12 " .. item)
    add("x - 1 " .. item)
  end
  local function newSaved(fields, ...)
    local entry = newEntry(gold(88888, 88, 88), "Thornwick", false, nil, ...)
    for key, value in pairs(fields) do entry[key] = value end
    return entry
  end
  local OPEN, DUNGEON = { language.zones[1], 3600 }, { language.zones[2], 3600, "party" }
  local PLUS, VISIT = { language.zones[3], 2400 }, { language.zones[2], 1200, "party" }
  -- Nothing in these is wider than what there is always room for.
  local FEW = { LOOTED_AT .. " 888888", ("%d 8800 88 3 %s"):format(LOOTED_AT, PATTERN) }
  local TWO_DAYS = { LOOTED_AT .. " 5", LOOTED_AT + 3600 * 24 .. " 8888", LOOTED_AT + 3600 * 25 .. " 1 s" }
  local LOADING_LINE = LOOTED_AT .. " ? - 10 " .. UNKNOWN_ITEM

  local sizes = language.name == "English" and LOOT_SIZES[case.size]
  local function expectSize(index)
    if not sizes then return end
    local width = sizes[case.isColorblind and "letters" or "coins"][index]
    local height = sizes.heights[index > 2 and 2 or 1]
    -- At most 1 off, because each part is rounded up by itself.
    if math.abs(window.width - width) > 1 or window.height ~= height then
      table.insert(wrongSizes, ("the size of the list of loot, %s: %g %g instead of %d %d"):format(
        spacing.getCaseName(), window.width, window.height, width, height))
    end
  end

  for _, hasTSM in ipairs({ false, true }) do
    case.hasTSM = hasTSM or nil
    game.switchTSM(hasTSM)
    for _, has24Hours in ipairs({ true, false }) do
      game.has24Hours = has24Hours
      local sizeCase = (hasTSM and 2 or 0) + (has24Hours and 1 or 2)

      -- The running session. Every state with a line of the usual width, and those without one, has the same size.
      local function newLoot(isRunning, fields)
        local session = newSession(3600, isRunning, fields)
        session.startedAt, session.lines = LOOTED_AT, session.lines or FEW
        return session
      end
      for what, session in pairs({
        ["running"] = newLoot(true, { coins = 888888 }),
        ["paused, and TSM was off"] = newLoot(false, { items = 888888, secondMore = 5, secondMissed = true }),
        ["just started"] = newLoot(true, { lines = {} }),
        ["cut"] = newLoot(true, { coins = 1, isCut = true }),
        ["loading"] = newLoot(true, { coins = 88, lines = { LOADING_LINE },
          waiting = { ["|H" .. UNKNOWN_ITEM .. "|h"] = 10 } }),
        ["two days"] = newLoot(true, { coins = 8894, lines = TWO_DAYS }),
      }) do
        game.playSession(session)
        game.openLoot()
        measureList(what)
        expectSize(sizeCase)
      end
      for _, amount in ipairs(AMOUNTS) do
        game.playSession(newLoot(true, { items = amount, secondMore = 1234567 }))
        game.openLoot()
        measureList("a sum of " .. amount)
      end
      -- What waits while the player reads. Four digits only once for each language, because each one is looted here.
      local isLongest = case.size == "gigantic" and hasTSM and has24Hours
      game.playSession(newLoot(true, { items = gold(88888, 88, 88), lines = { unpack(lines) } }))
      game.openLoot()
      window.list.scroll(5)
      for index = 1, isLongest and 1000 or 3 do
        game.lootCoins()
        if index <= 3 or index == 1000 then
          measureList(index .. " new", #lines)
          assert(parts.newWord:IsVisible() and parts.newWord.text == index .. " new", "nothing waits")
        end
      end
      game.playSession(newSession(30))
      game.press(game.tracker.resetButton)
      game.openLoot()
      measureList("no session")
      expectSize(sizeCase)

      -- Saved sessions
      for what, entry in pairs({
        ["saved, incomplete"] = newSaved({ lines = FEW, isIncomplete = true, secondMore = 5 }, OPEN),
        ["saved, in a dungeon"] = newSaved({ lines = FEW, isIncomplete = true, secondMore = 5, isCut = true },
          DUNGEON),
        ["saved, with a dungeon"] = newSaved({ lines = FEW, secondMore = 5, secondMissed = true }, PLUS, VISIT),
        ["saved, its price never came"] = newSaved({ lines = { LOADING_LINE }, secondMore = 0 }, OPEN),
        ["saved without a list"] = newSaved({}, DUNGEON),
        ["dropped"] = newSaved({ isDropped = true, secondMore = 5, secondMissed = true }, PLUS, VISIT),
      }) do
        game.openLoot(entry)
        measureList(what)
      end
      game.openLoot(newSaved({ lines = lines, secondMore = 5 }, OPEN))
      for step = 0, #lines - 10, 10 do
        measureList("scrolled by " .. step, #lines)
        window.list.scroll(10)
      end
      for index, row in ipairs(window.list.getRows()) do
        row.scripts.OnEnter(row)
        measureList("pointing at line " .. index, #lines)
        row.scripts.OnLeave(row)
      end
    end
  end
  game.switchTSM(false)
  case.hasTSM = nil
  game.closeLoot()
end

for _, language in ipairs(spacing.LANGUAGES) do
  local game, plain = newGame(language), newGame(language, true)
  local other = newGame(spacing.withPausedWord(language, "i"))
  for _, size in ipairs(SIZES) do
    for _, isColorblind in ipairs({ false, true }) do
      for _, of in ipairs({ game, plain, other }) do
        of.setColorblind(isColorblind)
        of.setSize(size)
      end
      case = { language = language.name, size = size, isColorblind = isColorblind }
      spacing.case = case
      playWords(game)
      playTracker(game, plain, language)
      playLongHours(game, LONGEST_TIMES, other, 0)
      playPieceLists(game)
      playSavedSessions(game, language)
      playHistory(game, language)
      playLoot(game, language)
    end
  end
end

-- At the normal Text Size this name stands in its line as a whole. With a count behind it, it is cut.
do
  local NAME = "Knight's Breastplate of the Bear"
  local game = newGame(setmetatable({ items = { NAME } }, { __index = spacing.LANGUAGES[1] }))
  local session = newSession(3600, false, { items = 600 })
  session.startedAt, session.lines = LOOTED_AT, { LOOTED_AT .. " 300 - 12 " .. EGG, LOOTED_AT .. " 300 - 1 " .. EGG }
  game.playSession(session)
  game.openLoot()
  for index, fits in ipairs({ true, false }) do
    local name = game.loot.list.getRows()[index].name
    assert(name.text == NAME and (name:GetUnboundedStringWidthForText(NAME) <= name.width) == fits,
      ("%s has %g in line %d"):format(NAME, name.width, index))
  end
end

-- The list at a piece of the bar with the loot of a long evening in English: how wide it is, and how high at each one.
-- 12 and 28 at its sides, 26 for the icon, 208 for the widest name with its count, 12, and 100 for each sum with 16
-- between them. The widest is "Knight's Breastplate of the Bear x4": 189, 4 and 15. 8 above and below, 18 and 14 for
-- both lines on top, 8 for the thin line, and 24 for each of the lines. Each part is rounded up by itself, so the width
-- can be 1 more.
do
  local names, sums, total = {}, {}, 0
  for index, item in ipairs({
    { 0, 9683, 9683, 23, "Cracked Ghoul Jaw" }, { 0, 8586, 8586, 9, "Chipped Bone Charm" },
    { 0, 7372, 7372, 19, "Putrid Claw" }, { 0, 6624, 6624, 6, "Tarnished Buckle" },
    { 0, 4144, 4144, 14, "Frayed Burial Wrap" }, { 0, 968, 968, 8, "Worn Leather Scraps" },
    { 1, 25600, 73600, 64, "Runecloth" }, { 1, 4500, 12420, 9, "Rugged Leather" },
    { 1, 3000, 12400, 2, "Rugged Hide" }, { 1, 2750, 7040, 11, "Mageweave Cloth" },
    { 1, 1800, 4260, 6, "Thick Leather" }, { 1, 1400, 1400, 7, "Morning Glory Dew" },
    { 1, 1250, 3900, 5, "Dense Stone" }, { 1, 1000, 3600, 4, "Superior Healing Potion" },
    { 1, 600, 1050, 3, "Scroll of Protection IV" }, { 1, 240, 240, 120, "Jagged Arrow" },
    { 1, 0, 0, 1, "Blood-Stained Letter" }, { 1, 0, 0, 12, "Plagued Flesh Sample" },
    { 2, 9640, 29600, 4, "Knight's Breastplate of the Bear" }, { 2, 5000, 47500, 5, "Essence of Undeath" },
    { 2, 3936, 18600, 3, "Guard's Cloak" }, { 2, 3680, 19000, 2, "Regal Leggings of the Eagle" },
    { 2, 3444, 17600, 2, "Ranger Gauntlets of the Falcon" },
    { 2, 1250, 21500, 1, "Pattern: Flowing Gloves of the Gray Eagle" },
    { 3, 28420, 28420, 2, "Band of the Silent Watch" }, { 3, 16284, 245000, 1, "Assassin's Blade" },
    { 4, 61230, 1250000, 1, "Gravewarden's Maul" }, { 5, 48450, 48450, 1, "Ember of the First Forge" },
  }) do
    local quality, vendor, second, count, name = unpack(item)
    names[index], total = name, total + vendor
    sums["item:" .. index] = ("%d %d %d %d"):format(quality, vendor, second - vendor, count)
  end
  local game = newGame(setmetatable({ items = names }, { __index = spacing.LANGUAGES[1] }))
  for _, expected in ipairs({
    { "medium", false, 386, { 52, 200, 248, 200, 104, 80, 80 } },
    { "medium", true, 502, { 52, 200, 248, 200, 104, 80, 80 } },
    { "gigantic", false, 601, { 78, 296, 368, 296, 152, 116, 116 } },
    { "gigantic", true, 816, { 78, 296, 368, 296, 152, 116, 116 } },
  }) do
    local size, hasTSM, width, heights = unpack(expected)
    game.setSize(size)
    game.switchTSM(hasTSM)
    game.playSession(newSession(11520, false, { coins = 110550, items = total, itemSums = sums }))
    for index, piece in ipairs(game.getPieces()) do
      local list = game.openPiece(piece)
      assert(list.width - width >= 0 and list.width - width <= 1 and list.height == heights[index],
        ("piece %d at %s: %g by %g"):format(index, size, list.width, list.height))
    end
  end
end

-- On a narrow screen of 1024 by 768 the list opens beside the tracker up to the Text Size in LARGEST_BESIDE. Above that
-- it ends at the right edge of the screen and covers a part of the tracker, but never all of it. With the history
-- between them it covers the last bit of that one. In the order of LOOT_SIZES.
do
  local BESIDE = { { 293, 724 }, { 293, 743 }, { 293, 840 }, { 293, 859 } } -- both edges at the normal Text Size
  local LARGEST_BESIDE = { "huge", "huge", "large", "large" }
  local game = newGame(spacing.LANGUAGES[1])
  for index, edges in ipairs(BESIDE) do
    game.switchTSM(index > 2)
    game.has24Hours = index % 2 == 1
    local isBeside = true
    for _, size in ipairs(SIZES) do
      game.setSize(size)
      game.playSession(newSession(3600, false, { items = 888888 }))
      game.openLoot()
      game.placeAnew(1024, 768)
      local name = ("the list in case %d at %s"):format(index, size)
      local left, right, trackerRight = game.loot:GetLeft(), game.loot:GetRight(), game.tracker:GetRight()
      if isBeside then
        assert(left == trackerRight + 8 and right <= 1024, name .. " is not beside the tracker")
      else
        assert(right == 1024 and left >= game.tracker:GetLeft() + 85 and left < trackerRight, name .. " is elsewhere")
      end
      if size == "medium" then
        assert(math.abs(left - edges[1]) <= 1 and math.abs(right - edges[2]) <= 1,
          ("%s: %g to %g"):format(name, left, right))
      end
      isBeside = isBeside and size ~= LARGEST_BESIDE[index]
    end
  end

  game.switchTSM(false)
  game.setSize("medium")
  game.playHistory({ newEntry(gold(8, 8), "Al", false, nil, { "Westfall", 3600 }) })
  for index, covered in ipairs({ 4, 23 }) do
    game.has24Hours = index == 1
    game.openLoot()
    game.placeAnew(1024, 768)
    assert(game.loot:GetRight() == 1024 and math.abs(game.history:GetRight() - game.loot:GetLeft() - covered) <= 1,
      ("the list covers %g of the history"):format(game.history:GetRight() - game.loot:GetLeft()))
  end
end

-- A word for "Paused" as long as in Korean: four letters as wide as high, and a blank. Only with such a word and only
-- from 100 hours on the window gets wider, by 6 at most up to 1,000 hours.
do
  local game = newGame(spacing.withPausedWord(spacing.LANGUAGES[1], "WWW M"))
  local other = newGame(spacing.withPausedWord(spacing.LANGUAGES[1], "i"))
  local widest = 0
  for _, size in ipairs(SIZES) do
    for _, of in ipairs({ game, other }) do of.setSize(size) end
    case = { language = "a long word for Paused", size = size, isColorblind = false }
    spacing.case = case
    widest = math.max(widest, playLongHours(game, LONG_TIMES, other, 6))
  end
  assert(widest > 0, "the long word is not long enough to matter")
end

spacing.expectNoFaults(wrongSizes)
assert(#wrongSizes == 0, "the size of the list of loot:\n" .. table.concat(wrongSizes, "\n"))
print(("window_spacing_test: ok, %d cases"):format(spacing.caseCount))
