-- Run from the repo root: luajit tests/options_test.lua
-- Loads the files of GoldStacks.toc with stand-ins for the bags and the game's functions, opens the page of the
-- addon in the game's options, clicks and points at what is on it, answers its questions, and looks at what it shows
-- and saves and at what becomes of the windows. Also at the ways to the page, and in all windows and on the page at
-- whether each place with a price from TradeSkillMaster says where that comes from. And at the tooltips of these
-- windows while the game hides their size and while something is dragged. What the TOC lets the game save is copied
-- from one login to the next. The stand-ins stop the test at any global name they do not have.

local standIns = dofile("tests/own_frames.lua")
standIns.add("session_frames", "tsm_frames", "gold_frames")
local strict = standIns.strict
local toc = standIns.readToc()

local SCREEN_WIDTH, SCREEN_HEIGHT = 1365, 768
local LETTER_WIDTH = 0.5 -- of the height of the font

-- Of the game's fonts at the normal Text Size
local FONT_HEIGHTS = {
  NumberFontNormalLarge = 16, GameFontNormal = 12, GameFontHighlight = 12, GameFontHighlightOutline = 12,
  GameFontHighlightSmall = 10, GameFontDisable = 12, NumberFontNormalRight = 14,
}

local WINDOWS = { "GoldStacksTracker", "GoldStacksHistory", "GoldStacksLoot" }
local TSM = "Auction prices" -- the label of its switch
-- Where its prices come from: beside the switch while it can be used, and at the end of its explanation
local CREDIT = "Pricing data from TradeSkillMaster (tradeskillmaster.com)"
local CREDIT_BELOW = "\n\nPricing data from TradeSkillMaster\ntradeskillmaster.com"
-- How the game has TradeSkillMaster while it cannot give prices, and the note for it
local TSM_GONE = {
  ["not installed"] = { {}, "Needs the addon TradeSkillMaster, which is not installed." },
  ["switched off"] = { { isInstalled = true }, "TradeSkillMaster is turned off in the game's addon list." },
  ["not loaded"] = {
    { isInstalled = true, isSwitchedOn = true },
    "TradeSkillMaster didn't load. The game's addon list says why.",
  },
  ["without prices"] = {
    { isInstalled = true, isSwitchedOn = true, isLoaded = true },
    "TradeSkillMaster has no prices. They come from its desktop app.",
  },
  failing = {
    { isInstalled = true, isSwitchedOn = true, isLoaded = true, isBroken = true },
    "TradeSkillMaster keeps failing. Type /reload to try again.",
  },
}

local function expectEqual(name, actual, expected)
  assert(actual == expected, ("%s: expected %s, got %s"):format(name, tostring(expected), tostring(actual)))
end

local function expectSameTable(name, before, after)
  if type(before) ~= "table" then return expectEqual(name, after, before) end
  assert(type(after) == "table", name .. " is gone")
  for key, value in pairs(before) do expectSameTable(name .. "." .. tostring(key), value, after[key]) end
  for key in pairs(after) do assert(before[key] ~= nil, name .. "." .. tostring(key) .. " is new") end
end

-- What the game writes to the disk and reads again: other tables with the same values.
local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, member in pairs(value) do result[key] = copy(member) end
  return result
end

-- A paused session of half an hour with 1 gold 50 silver. fields: those that differ.
local function newSession(fields)
  local session = {
    activeSeconds = 1800, coins = 15000, items = 0, waiting = {}, isIncomplete = false, startedAt = 1797854400,
    zone = "Duskwood", lines = {}, itemSums = {}, raritySums = {},
  }
  for name, value in pairs(fields or {}) do session[name] = value end
  return session
end

-- saved: { account, character }, the two saved tables. arrival: "login", also if left out, or "reload".
-- texts: texts of the client that differ. state: how the game has TradeSkillMaster at the login, a name from TSM_GONE
-- or "works". It is not installed if left out, and game.tsm is what newTSMGlobals describes.
local function newGame(saved, arrival, texts, state)
  local game = { sounds = {}, chat = {}, scale = 1, isColorblind = false }
  local now = 1000
  local function getTime() return now end
  local after, callBack = standIns.newAfter(getTime)
  local tickers, callbacks = {}, {}
  local tsmGlobals, tsm = standIns.newTSMGlobals()
  game.tsm = tsm
  if state == "works" then tsm.run() end
  for field, value in pairs(TSM_GONE[state] and TSM_GONE[state][1] or {}) do tsm[field] = value end

  -- Our own frames, with sizes, places and texts that can be measured

  local created, Own, createFrame = standIns.newFrames(game)
  local uiParent = createFrame()
  uiParent:SetSize(SCREEN_WIDTH, SCREEN_HEIGHT)
  local edgesOf = standIns.addPlaces(game, Own, uiParent)
  local getFontInfo, getLineHeight = standIns.addFonts(Own, FONT_HEIGHTS)
  standIns.addLetters(Own, getLineHeight, LETTER_WIDTH)
  local getTextWidth = Own.GetUnboundedStringWidthForText
  function Own:GetUnboundedStringWidthForText(text)
    -- Of the words in a grammar code only one is shown.
    return getTextWidth(self, standIns.dropCoins(text:gsub("|4(.-):.-;", "%1")))
  end
  function Own:GetUnboundedStringWidth() return self:GetUnboundedStringWidthForText(self.text) end
  function Own:SetAtlas(atlas) self.atlas = atlas end
  function Own:SetTextColor(...) self.textColor = table.concat({ ... }, " ") end
  function Own:SetValue(value) self.value = value end
  function Own:SetWordWrap(wraps) self.wraps = wraps end

  local function registerCallback(_, event, func, owner)
    callbacks[event] = callbacks[event] or {}
    callbacks[event][owner] = func
  end
  local function unregisterCallback(_, event, owner)
    assert(callbacks[event][owner], "nothing is registered for " .. event)
    callbacks[event][owner] = nil
  end
  local triggerEvent = standIns.newTrigger(callbacks)

  local function newTicker(_, callback)
    local ticker = {}
    tickers[ticker] = callback
    function ticker.Cancel() tickers[ticker] = nil end
    return ticker
  end

  local function getMoneyString(copper)
    local units = game.isColorblind and { " gold", " silver", " copper" } or game.hasCoins and standIns.COINS
      or { "g", "s", "c" }
    local parts = {}
    for index, amount in ipairs({ math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100 }) do
      if amount > 0 or index == 3 and #parts == 0 then table.insert(parts, amount .. units[index]) end
    end
    return table.concat(parts, " ")
  end

  local gold = { r = 1, g = 0.8, b = 0 }
  local tooltipGlobals, tooltip = standIns.newTooltip(gold)
  local slashCommands, specialFrames = {}, {}
  local mouse = {} -- its place on the screen while the button at the minimap is dragged
  local globals = {
    GetCursorPosition = function() return mouse.x, mouse.y end, IsMouseButtonDown = function() return true end,
    ipairs = ipairs, pairs = pairs, next = next, type = standIns.getType, tonumber = tonumber, table = table,
    math = math,
    CreateFrame = createFrame, UIParent = uiParent, UISpecialFrames = specialFrames, SlashCmdList = slashCommands,
    GetTime = getTime, GetServerTime = function() return 1797854400 end,
    GetRealZoneText = function() return "Westfall" end, UnitName = function() return "Anna" end,
    C_Timer = { NewTicker = newTicker, After = after },
    ChatFrameUtil = strict("ChatFrameUtil", {
      DisplaySystemMessageInPrimary = function(text) table.insert(game.chat, text) end,
    }),
    PlaySound = function(sound) table.insert(game.sounds, sound) end,
    SOUNDKIT = strict("SOUNDKIT", {
      IG_MAINMENU_OPTION_CHECKBOX_ON = "on", IG_MAINMENU_OPTION_CHECKBOX_OFF = "off", IG_MAINMENU_QUIT = "quit",
    }),
    HOURS_MINUTES_SECONDS = "%.2d:%.2d:%.2d",
    TextSizeManager = strict("TextSizeManager", { GetScale = function() return game.scale end }),
    GetFontInfo = getFontInfo,
    EventRegistry = {
      RegisterCallback = registerCallback, UnregisterCallback = unregisterCallback, TriggerEvent = triggerEvent,
    },
    CVarCallbackRegistry = { RegisterCallback = registerCallback, UnregisterCallback = unregisterCallback },
    NORMAL_FONT_COLOR = gold,
    START = "Start", RESET = "Reset", ITEMS = "Items", TOTAL = "Total", SELL_PRICE = "Sell Price",
    RETRIEVING_ITEM_INFO = "Retrieving item information", QUEUED_STATUS_SUSPENDED = "Paused",
    GetMoneyString = getMoneyString, COPPER_PER_SILVER = 100, COPPER_PER_GOLD = 10000,
    ContainerFrameCombinedBags = strict("bag window", { IsVisible = function() return false end }),
    NUM_CONTAINER_FRAMES = 0,
    Enum = strict("Enum", {
      ItemQuality = { Poor = 0, Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 },
      ItemBind = strict("Enum.ItemBind", { None = 0, OnEquip = 2, OnUse = 3 }),
      AddOnEnableState = { None = 0 }, StatusBarInterpolation = { ExponentialEaseOut = 1 },
    }),
    C_Item = strict("C_Item", { -- every item is Common, never binds and brings 50 copper
      GetItemInfo = function(link) return standIns.tellItem("Item", link, 1, 50, 0) end,
      GetItemInfoInstant = function() return 1, "type", "subtype", "", "icon", 0, 0 end,
    }),
    ColorManager = strict("ColorManager", { GetColorDataForItemQuality = function() return gold end }),
    NineSliceUtil = { UpdateCornerCropping = function() end },
  }
  local historyGlobals, _, boxes = standIns.newHistoryGlobals(createFrame, game)
  for _, values in ipairs({
    historyGlobals, tooltipGlobals, standIns.newOptionsGlobals(game, createFrame, uiParent), tsmGlobals,
    standIns.newGoldGlobals(), standIns.texts.English, texts or {},
  }) do
    for name, value in pairs(values) do globals[name] = value end
  end

  -- Loading. The saved tables are there only when the files have run, and nothing may ask for them before.

  local writable = standIns.newWritable(toc)
  standIns.addMinimap(game, globals, writable, created, uiParent)
  local environment = strict("_G", globals, writable)
  globals._G = environment
  local ns = {}
  standIns.loadFiles(game, toc, environment, ns)

  function game.fire(event, ...)
    for index = 1, #created do
      local frame = created[index]
      if frame.events[event] then frame.scripts.OnEvent(frame, event, ...) end
    end
  end
  writable.GoldStacksDB, writable.GoldStacksCharacterDB = true, true
  globals.GoldStacksDB = copy(saved and saved.account)
  globals.GoldStacksCharacterDB = copy(saved and saved.character)
  game.fire("ADDON_LOADED", "GoldStacks")
  game.fire("PLAYER_ENTERING_WORLD", arrival ~= "reload", arrival == "reload")

  -- Logout or reload. Returns what the game has saved.
  function game.leave()
    game.fire("PLAYER_LOGOUT")
    return {
      account = toc.account.GoldStacksDB and copy(globals.GoldStacksDB),
      character = toc.character.GoldStacksCharacterDB and copy(globals.GoldStacksCharacterDB),
    }
  end
  -- The tables themselves
  function game.account() return globals.GoldStacksDB end
  function game.character() return globals.GoldStacksCharacterDB end

  -- The game around the page

  function game.pass(seconds)
    now = now + seconds
    callBack()
    for _, callback in pairs(copy(tickers)) do callback() end
  end
  function game.setScale(scale)
    game.scale = scale
    triggerEvent(nil, "TextSizeManager.OnTextScaleUpdated", scale)
  end
  -- Whether the page listens to the changes of the two settings of the game that a page can show, and to our Text Size
  function game.isPageListening()
    local page = game.options.page
    local function hears(event) return callbacks[event] ~= nil and callbacks[event][page] ~= nil end
    local isListening = hears("ColorManager.OnColorDataUpdated")
    expectEqual("the page listens to all or to none", hears("colorblindMode"), isListening)
    expectEqual("the page listens to our Text Size", hears("GoldStacks.TextSize"), isListening)
    return isListening
  end
  function game.setColorblind(isColorblind)
    game.isColorblind = isColorblind
    triggerEvent(nil, "colorblindMode")
  end
  function game.lootSilver(silver) game.fire("CHAT_MSG_MONEY", "You loot " .. silver .. " Silver") end

  -- The player

  local moveMouse, pointed = standIns.newMouse(), nil
  function game.pointAt(part) -- nil for away from all
    pointed = part
    moveMouse(part)
  end
  function Own:IsMouseOver() return self == pointed end
  game.pointer = standIns.newPointer(created, edgesOf, game.pointAt) -- by its place, where nothing overlaps
  function game.type(text) slashCommands.GOLDSTACKS(text) end
  -- Every command of the addon, as the client looks for them: it counts from 1 on and stops where one is missing.
  function game.readCommands()
    local commands = {}
    while globals["SLASH_GOLDSTACKS" .. #commands + 1] do
      table.insert(commands, globals["SLASH_GOLDSTACKS" .. #commands + 1])
    end
    return table.concat(commands, ", ")
  end
  -- What the sounds since the last call were
  function game.takeSounds()
    local sounds = table.concat(game.sounds, " ")
    for index = #game.sounds, 1, -1 do game.sounds[index] = nil end
    return sounds
  end
  local function clickButton(button, name)
    assert(button:IsVisible() and not button.isDisabled, name .. " cannot be pressed")
    button.scripts.OnClick(button, "LeftButton", false)
  end
  function game.press(word) -- a button of the tracker
    for _, object in ipairs(created) do
      if object.template == "UIPanelButtonTemplate" and object.text == word
        and object.parent == game.GoldStacksTracker.body then
        return clickButton(object, word)
      end
    end
    error("there is no button " .. word)
  end
  -- The button in front of Total, which opens the list of loot
  function game.listButton()
    for _, object in ipairs(created) do
      if object.frameType == "Button" and object.width == 20 and object:IsVisible() then return object end
    end
    error("there is no list button")
  end
  function game.clickList() clickButton(game.listButton(), "the list button") end
  -- Points at the last piece of the bar in the tracker until its list is there. Returns that list.
  function game.openPiece()
    local tracker, last = game.GoldStacksTracker, nil
    for _, object in ipairs(created) do
      if object.parent == tracker.barBox and object.takesMouse and object:IsVisible() then last = object end
    end
    game.pointAt(assert(last, "there is no piece of the bar"))
    game.pass(1)
    for _, object in ipairs(created) do
      if object.template == "TooltipBackdropTemplate" and object.parent == tracker then
        assert(object:IsVisible(), "the list at the bar does not come")
        return object
      end
    end
  end
  -- In the middle of a drag of the button at the minimap: the mouse goes toward this angle.
  function game.dragMinimapButton(angle)
    mouse.x = game.map.x + math.cos(math.rad(angle)) * 300
    mouse.y = game.map.y + math.sin(math.rad(angle)) * 300
    for _, object in ipairs(created) do
      if object.scripts.OnUpdate and object:IsVisible() then object.scripts.OnUpdate(object, 0.016) end
    end
  end
  function game.drag(window, left, top)
    window.scripts.OnDragStart(window, "LeftButton")
    window.points = { TOPLEFT = { relativeTo = uiParent, relativePoint = "BOTTOMLEFT", x = left, y = top } }
    window.scripts.OnDragStop(window)
  end
  function game.clickEntry(mouseButton) environment[toc.entry.click]("GoldStacks", mouseButton) end -- at the minimap

  -- As the game does it: first its boxes, all at once, then every window in the list for Escape and the options.
  function game.escape()
    local hasAsked = false
    for _, box in pairs(boxes) do hasAsked = box.escape() or hasAsked end
    if hasAsked then return end
    for _, name in ipairs(specialFrames) do game[name]:Hide() end
    if game.options.isOpen() then game.options.close() end
  end

  -- What the windows show

  function game.openWindows()
    local names = {}
    for _, name in ipairs(WINDOWS) do
      if game[name]:IsVisible() then table.insert(names, (name:gsub("^GoldStacks", ""))) end
    end
    return table.concat(names, " ")
  end
  -- Left and upper edge of each open window
  function game.places()
    local places = {}
    for _, name in ipairs(WINDOWS) do
      local window = game[name]
      if window:IsVisible() then
        table.insert(places, ("%s %g %g"):format(name:gsub("^GoldStacks", ""), window:GetLeft(), window:GetTop()))
      end
    end
    return table.concat(places, ", ")
  end
  -- Gold per hour in the tracker, and behind a slash the second value if it is there
  function game.readTracker()
    local window = game.GoldStacksTracker
    return window.number.text .. (window.secondLine:IsVisible() and " / " .. window.secondLine.sum.text or "")
  end
  -- The sums on top of the list of loot, then both values of its first line
  function game.readLoot()
    local window = game.GoldStacksLoot
    assert(window:IsVisible(), "the list of loot is closed")
    local line = window.list.getRows()[1]
    local second = window.secondLine:IsVisible()
    expectEqual("the second column beside the second sum", line.second:IsVisible(), second)
    return window.number.text .. (second and " / " .. window.secondLine.sum.text or "") .. ", "
      .. line.vendor.text .. (second and " / " .. line.second.text or "")
  end
  -- How high the title of the tracker and a text in one of our fonts are
  function game.textHeights()
    local text = uiParent:CreateFontString(nil, "ARTWORK", "GoldStacksFontNormal")
    return ("%g %g"):format((getLineHeight(game.GoldStacksTracker.title)), (getLineHeight(text)))
  end
  game.tooltip, game.updateTooltip = tooltip.read, tooltip.update
  -- How large the client makes it from now on, and what of that it hides from addons, see newTooltip
  function game.sizeTooltip(width, height, hides)
    tooltip.width, tooltip.height, tooltip.hides = width, height, hides
  end

  -- The page

  local page = game.options.page

  local function find(what, accepts)
    for _, object in ipairs(created) do
      if accepts(object) then return object end
    end
    error("there is no " .. what)
  end
  local function isIn(object, frame)
    while object ~= nil and object ~= frame do object = rawget(object, "parent") end
    return object ~= nil
  end
  -- label: of the row, "Preview" for that of the sample
  local function rowOf(label)
    return find("row " .. label, function(object)
      return object.font ~= nil and object.text == label and object.parent.parent == page
    end).parent
  end
  local function partOf(label, what, accepts)
    local row = rowOf(label)
    return find(what .. " of " .. label, function(object) return object.parent == row and accepts(object) end)
  end
  function game.label(label) return rowOf(label).label end
  function game.list(label)
    return partOf(label, "list", function(object) return object.template == "SettingsDropdownWithButtonsTemplate" end)
  end
  function game.half(label)
    return partOf(label, "half", function(object) return object.takesMouse and not object.template end)
  end
  function game.box(label)
    return partOf(label, "box", function(object) return object.template == "SettingsCheckboxTemplate" end)
  end
  function game.note(label)
    return partOf(label, "note", function(object) return object.font == "GameFontHighlightSmall" end).text
  end
  function game.button(word)
    return find("button " .. word, function(object)
      return object.template == "UIPanelButtonTemplate" and object.text == word and isIn(object, page)
    end)
  end
  function game.pressPage(word) clickButton(game.button(word), word) end
  function game.click(label)
    local box = game.box(label)
    assert(box:IsVisible(), "there is no box in sight")
    if box:IsEnabled() then box:Click() end -- a disabled one hears nothing of a click
  end
  function game.clickLabel(label)
    local half = game.half(label)
    assert(half:IsVisible(), "there is no label in sight")
    half.scripts.OnMouseUp(half, "LeftButton")
  end

  -- The switch for TradeSkillMaster: "on" or "off", with "gray" before it and the note in brackets while the player
  -- cannot use it. Stops if only a part of it is gray, and if the note beside one that can be used does not say where
  -- the prices come from.
  function game.readTSM()
    local box, note = game.box(TSM), game.note(TSM)
    local word, isGray = box.isChecked and "on" or "off", box.isDisabled
    expectEqual("color of the label", game.label(TSM).textColor, isGray and "0.5 0.5 0.5" or "1 0.8 0")
    expectEqual("how much color the box has lost", box.desaturation, isGray and 1 or 0)
    if isGray then return ("gray, %s (%s)"):format(word, note) end
    expectEqual("the note beside the switch " .. TSM, note, CREDIT)
    return word
  end

  -- The switch for the button at the minimap, and the button itself: "on" or "off". Stops if the two differ, if the
  -- switch is gray, or if there is a note beside it.
  function game.readMinimap()
    local box = game.box("Minimap button")
    assert(not box.isDisabled and game.note("Minimap button") == "", "the switch for the button is gray or has a note")
    expectEqual("the switch and the button", box.isChecked, game.GoldStacksMinimapButton:IsShown())
    return box.isChecked and "on" or "off"
  end
  -- Where the button stands on the rim, in degrees, 0 is right and 90 up
  function game.minimapAngle()
    local point = game.GoldStacksMinimapButton.points.CENTER
    return ("%.1f"):format(math.deg(math.atan2(point.y, point.x)) % 360)
  end

  -- What the page shows, also what it showed last when it is closed
  function game.read()
    return game.list("Text Size").read() .. ", "
      .. (game.button("Reset Position").isDisabled and "gray" or "can be reset")
  end
  -- Of a part of the page: left, top, width and height, from the upper left corner of the page
  function game.measure(object)
    local left, right, top, bottom = edgesOf(object)
    return ("%g %g %g %g"):format(left - page:GetLeft(), page:GetTop() - top, right - left, top - bottom)
  end
  -- Every part of the page that has a place, with its place, and how far down the lowest one reaches. Without the
  -- texts of the sample, which grow with our Text Size.
  function game.measureAll()
    local places, lowest = {}, 0
    for index, object in ipairs(created) do
      if isIn(object.parent, page) and (object.points or object.covers)
        and not (object.font or ""):find("^GoldStacksFont") then
        table.insert(places, index .. ": " .. game.measure(object))
        lowest = math.max(lowest, page:GetTop() - select(4, edgesOf(object)))
      end
    end
    return table.concat(places, "\n"), lowest
  end
  function game.textIn(text)
    return find("text " .. text, function(object) return object.text == text and isIn(object, page) end)
  end
  -- What lies in the row of the sample
  function game.childrenOfPreview(accepts)
    local children, row = {}, rowOf("Preview")
    for _, object in ipairs(created) do
      if isIn(object.parent, row) and accepts(object) then table.insert(children, object) end
    end
    return children
  end
  function game.sampleRow() return game.childrenOfPreview(function(object) return object.amount end)[1] end
  -- The name of the sample, its amount, and how high both texts are. Its icon has no border, as in the tracker.
  function game.sample()
    local row = game.sampleRow()
    assert(row.icon:IsVisible() and not row.border:IsVisible(), "the icon of the sample has a border")
    return ("%s, %s, %g %g"):format(row.name.text, row.amount.text, (getLineHeight(row.name)),
      (getLineHeight(row.amount)))
  end

  -- Where the player sees the right end of that amount, from the left edge of the page
  function game.sampleEnd()
    local _, right = standIns.seeSum(game.sampleRow().amount, edgesOf, getLineHeight)
    return ("%.3f"):format(right - page:GetLeft())
  end

  game.created, game.boxes, game.edgesOf = created, boxes, edgesOf
  return game
end

-- Logs in and opens the page.
local function openPage(...)
  local game = newGame(...)
  game.options.show()
  return game
end

local AT_FIRST = "Same as the game >, gray" -- as game.read() says it
local IN_A_FIGHT = "GoldStacks: You can't do that while in combat"

-- The places, written out by hand and never read from the addon. A row looks as on the game's own pages.

do
  local game = openPage()
  local page = game.options.page
  expectEqual("name of the page", game.options.name, "GoldStacks")
  expectEqual("a page below it", game.options.rowPage or game.options.gatheringPage, nil)
  expectEqual("the page at first", game.read(), AT_FIRST)
  expectEqual("size of the page", page:GetWidth() .. " " .. page:GetHeight(), "665 601")
  local title = game.textIn("GoldStacks")
  expectEqual("font of the name", title.font, "GameFontHighlightHuge")
  expectEqual("place of the name", game.measure(title), ("7 22 %g 20"):format(#"GoldStacks" * 20 * LETTER_WIDTH))
  expectEqual("Defaults of the page", game.measure(game.button("Defaults")), "533 16 96 22")
  for _, object in ipairs(game.created) do
    if object.parent == page then
      if object.atlas == "Options_HorizontalDivider" then
        expectEqual("the line of the page", game.measure(object), "17.5 50 630 1")
      end
      assert(object.font ~= "GameFontHighlightLarge", "a heading on a page that has only one part")
    end
  end

  for label, top in pairs({ ["Text Size"] = 62, ["Window positions"] = 159, ["Minimap button"] = 194,
    [TSM] = 229 }) do
    local text, half = game.label(label), game.half(label)
    expectEqual("font of " .. label, text.font, "GameFontNormal")
    expectEqual("place of " .. label, game.measure(text), ("47 %g 195.5 12"):format(top + 7))
    expectEqual(label .. " wraps", text.wraps, false)
    expectEqual("row " .. label, game.measure(half.parent), ("10 %g 635 26"):format(top))
    expectEqual("half of " .. label, game.measure(half), ("10 %g 237.5 26"):format(top))
    expectEqual("strip of " .. label, game.measure(half.parent.strip), ("0 %g 640 26"):format(top))
    expectEqual("color of the strip of " .. label, half.parent.strip.color, "1 1 1 0.1")
  end
  local list = game.list("Text Size")
  -- 3 above the middle of the row, as on the pages of the game: Blizzard_SettingControls.lua:826
  expectEqual("list of Text Size", game.measure(list.Dropdown), "281 59.5 220 25")
  expectEqual("arrow back of Text Size", game.measure(list.DecrementButton), "250 59.5 26 25")
  expectEqual("arrow forward of Text Size", game.measure(list.IncrementButton), "505 59.5 26 25")
  expectEqual("Reset Position", game.measure(game.button("Reset Position")), "287.5 161 200 22")
  for label, top in pairs({ ["Minimap button"] = 194, [TSM] = 229 }) do
    expectEqual("box of " .. label, game.measure(game.box(label)), ("247.5 %g 30 29"):format(top - 1.5))
    expectEqual("strip of the box of " .. label, game.measure(game.box(label).HoverBackground),
      ("0 %g 640 26"):format(top))
  end
  expectEqual("the switch at first", game.readMinimap(), "on")

  expectEqual("font of the preview", game.label("Preview").font, "GameFontNormalSmall")
  expectEqual("label of the preview", game.measure(game.label("Preview")), "62 118.5 180.5 10")
  local boxes = game.childrenOfPreview(function(object) return object.template == "TooltipBackdropTemplate" end)
  expectEqual("boxes of the preview", #boxes, 1)
  expectEqual("box of the preview", game.measure(boxes[1]), "250 97 281 53")

  -- "In sight": the page is 601 high. The last row ends at 229 + 26, and its box is 29 high, so it reaches 1.5 further
  -- down.
  expectEqual("the end of the last row", page:GetTop() - game.half(TSM).parent:GetBottom(), 255)
  local _, lowest = game.measureAll()
  expectEqual("the lowest edge", lowest, 256.5)
end

-- What is saved and what the page shows for it

local SIZES = { "Same as the game", "Small", "Medium", "Large", "Extra Large", "Huge", "Gigantic" }
local SIZE_WORDS = { false, "small", "medium", "large", "extraLarge", "huge", "gigantic" } -- false: nothing is saved

local function readSize(index) -- as the list shows it, with its arrows
  return (index > 1 and "< " or "") .. SIZES[index] .. (index < #SIZES and " >" or "")
end

do
  local function expectShown(value, shown)
    local game = openPage({ account = { textSize = value } })
    expectEqual("the page with textSize " .. tostring(value), game.read(), shown .. ", gray")
    game.options.close()
    expectSameTable("saved after looking at textSize " .. tostring(value), value, game.leave().account.textSize)
  end
  for index, word in ipairs(SIZE_WORDS) do expectShown(word or nil, readSize(index)) end
  for _, damaged in ipairs({ "sparkle", 1, true, false, { "large" } }) do expectShown(damaged, readSize(1)) end
end

do -- each choice, with the list and with its arrows. The default saves nothing.
  local game = openPage()
  local list, before = game.list("Text Size"), copy(game.account())
  expectEqual("the entries of Text Size", list.readEntries(), table.concat(SIZES, ", "))
  game.takeSounds()

  local function expectChoice(name, index)
    expectEqual(name .. ", saved", game.account().textSize, SIZE_WORDS[index] or nil)
    expectEqual(name .. ", shown", list.read(), readSize(index))
  end
  for from in ipairs(SIZES) do
    for to in ipairs(SIZES) do
      list.choose(SIZES[from])
      list.choose(SIZES[to])
      expectChoice(("Text Size from %s to %s"):format(SIZES[from], SIZES[to]), to)
    end
  end
  expectEqual("our sounds of Text Size", game.takeSounds(), "") -- the list has its own
  list.choose(SIZES[1])
  expectSameTable("the default of Text Size saves nothing", before, game.account())

  for index = 2, #SIZES do
    list.step(1)
    expectChoice("Text Size, arrow forward", index)
  end
  for index = #SIZES - 1, 1, -1 do
    list.step(-1)
    expectChoice("Text Size, arrow back", index)
  end
  expectSameTable("back at the default of Text Size with the arrow", before, game.account())
end

do -- "Another character"
  local game = openPage({ character = { session = newSession() } })
  game.list("Text Size").choose("Large")
  local saved = game.leave()
  local other = openPage({ account = saved.account })
  expectEqual("the page of another character", other.read(), "< Large >, gray")
  local back = openPage({ account = other.leave().account, character = saved.character })
  expectEqual("the first character again", back.read(), "< Large >, gray")
end

do -- What each choice does, while the page stays open. The title grows half as fast.
  local game = openPage({ character = { session = newSession() } })
  expectEqual("texts at first", game.textHeights(), "12 12")
  game.list("Text Size").choose("Gigantic")
  expectEqual("texts at Gigantic", game.textHeights(), "18 24")
  game.setScale(2)
  expectEqual("texts at Gigantic, the game at 200%", game.textHeights(), "18 24")
  game.list("Text Size").choose("Medium")
  expectEqual("texts at Medium, the game at 200%", game.textHeights(), "12 12")
  game.list("Text Size").choose("Same as the game")
  expectEqual("texts as in the game, which is at 200%", game.textHeights(), "18 24")
end

-- The tooltips and the light strip

local MOVES = "Moves this character's windows back to their default positions."
local NOTHING_MOVED = "You haven't moved any windows."
local EXPLANATIONS = {
  ["Text Size"] = "Sets the text size in the gold tracker, its history and the loot list. "
    .. '"Same as the game" uses the game\'s Text Scale setting under Accessibility.',
  ["Window positions"] = NOTHING_MOVED,
  ["Minimap button"] = "Puts a button for the gold tracker on the edge of your minimap. You can drag it along the edge."
    .. "\n\nIf this is off, you still find the tracker in the game's addon list at the minimap.",
  [TSM] = 'Adds a second value, "Auction", to the gold tracker, its history and the loot list: the market value of '
    .. "your loot, before the auction house takes its cut.\n\n"
    .. "Soulbound and gray items, and items without an auction price, count at their vendor price. The best session in "
    .. "the history is still picked by vendor price." .. CREDIT_BELOW,
}
for label, explanation in pairs(EXPLANATIONS) do
  local isSwitch = label == "Minimap button" or label == TSM
  expectEqual("a click on the label " .. label, openPage().half(label).scripts.OnMouseUp ~= nil, isSwitch)
  for _, way in ipairs({ "leaving", "closing the options", "choosing another page" }) do
    local game = openPage()
    local half = game.half(label)
    local control = isSwitch and game.box(label) or label == "Text Size" and game.list(label).Dropdown
      or game.button("Reset Position")
    for name, part in pairs({ ["the label"] = half, ["the control"] = control }) do
      local at = ("%s, %s, %s"):format(label, name, way)
      local strip = rawget(part, "HoverBackground") or half.parent.strip -- the box has one of its own
      game.options.show()
      expectEqual("strip before, " .. at, strip:IsVisible(), false)
      game.pointAt(part)
      local text, place, owner = game.options.readTooltip()
      expectEqual("tooltip, " .. at, text, ("%s (white)\n%s (gold)"):format(label, explanation))
      expectEqual("place of the tooltip, " .. at, place, "ANCHOR_RIGHT -10 0")
      expectEqual("owner of the tooltip, " .. at, owner, half)
      expectEqual("strip, " .. at, strip:IsVisible(), true)
      if way == "leaving" then
        game.pointAt(nil)
      elseif way == "closing the options" then
        game.options.close()
      else
        game.options.showAnother()
      end
      expectEqual("tooltip afterwards, " .. at, game.options.readTooltip(), "")
      expectEqual("strip afterwards, " .. at, strip.shown, false)
      expectEqual("the tooltip of the game, " .. at, game.tooltip(), "")
    end
  end
end
-- None of these tooltips is cut off or pushed over its own row. It stands on the upper edge of its row, and the
-- page begins 98 below the upper edge of the screen. Heights of a tooltip of the game: 10 above and below, 14 for the
-- title, 2 below it, and 12 for a line. The game breaks the lines, here at 230 wide, less than it takes.
for label, top in pairs({ ["Text Size"] = 62, ["Window positions"] = 159, ["Minimap button"] = 194,
  [TSM] = 229 }) do
  local explanation = label == "Window positions" and MOVES or EXPLANATIONS[label]
  local _, breaks = explanation:gsub("\n", "")
  local lines, width = 1 + breaks, 0
  for word in explanation:gmatch("%S+") do
    if width > 0 and width + (1 + #word) * 12 * LETTER_WIDTH > 230 then lines, width = lines + 1, 0 end
    width = width + (1 + #word) * 12 * LETTER_WIDTH
  end
  assert(36 + lines * 12 <= 98 + top, "no room for the tooltip of " .. label)
end
do
  local game = openPage()
  local button = game.button("Defaults")
  game.pointAt(button)
  local text, place, owner = game.options.readTooltip()
  expectEqual("tooltip of Defaults", text,
    "Defaults (white)\nResets the settings on this page to their defaults. (gold)")
  expectEqual("place of the tooltip of Defaults", place, "ANCHOR_BOTTOM 0 0")
  expectEqual("owner of the tooltip of Defaults", owner, button)
  game.pointAt(nil)
  expectEqual("tooltip of Defaults afterwards", game.options.readTooltip(), "")
  game.pointAt(button)
  game.options.close()
  expectEqual("tooltip of Defaults after closing", game.options.readTooltip(), "")
end

-- The gray button. A window can be dragged while the page is open, and nothing tells the page.
for _, name in ipairs({ "the label", "the button" }) do
  for _, dragged in ipairs(WINDOWS) do
    local at = ("%s, %s"):format(name, dragged)
    local game = openPage({ character = { session = newSession() } })
    game.press("History")
    game.clickList()
    local button = game.button("Reset Position")
    local part = name == "the label" and game.half("Window positions") or button
    expectEqual("the button at first", button.isDisabled, true)
    game.drag(game[dragged], 700, 600)
    game.pointAt(part)
    expectEqual("the button wakes up, by " .. at, button.isDisabled, false)
    expectEqual("tooltip after a drag, by " .. at, game.options.readTooltip(),
      "Window positions (white)\n" .. MOVES .. " (gold)")
    game.pointAt(nil)
    game.pressPage("Reset Position")
    game.boxes.GOLDSTACKS_RESET_POSITION.press("Reset")
    expectEqual("the button after the reset", button.isDisabled, true)
    game.pointAt(part)
    expectEqual("tooltip after the reset, by " .. at, game.options.readTooltip(),
      "Window positions (white)\n" .. NOTHING_MOVED .. " (gold)")
  end
end

do -- the words come from the client, ours stay English
  local game = openPage(nil, "login", {
    SETTINGS_DEFAULTS = "Standard", RESET_POSITION = "Position", PREVIEW = "Vorschau",
    HUD_EDIT_MODE_SETTING_DAMAGE_METER_TEXT_SIZE = "Schrift", ACCESSIBILITY_LABEL = "Zugang",
    ACCESSIBILITY_FONT_SIZE_LABEL = "Skala", ACCESSIBILITY_FONT_SIZE_SMALL_LABEL = "Klein",
    ACCESSIBILITY_FONT_SIZE_MEDIUM_LABEL = "Mittel", ACCESSIBILITY_FONT_SIZE_LARGE_LABEL = "Gross",
    ACCESSIBILITY_FONT_SIZE_EXTRA_LARGE_LABEL = "Sehr gross", ACCESSIBILITY_FONT_SIZE_HUGE_LABEL = "Riesig",
    ACCESSIBILITY_FONT_SIZE_GIGANTIC_LABEL = "Gigantisch", ITEMS = "Gegenstände",
  })
  expectEqual("sizes in another language", game.list("Schrift").readEntries(),
    "Same as the game, Klein, Mittel, Gross, Sehr gross, Riesig, Gigantisch")
  game.pointAt(game.half("Schrift"))
  expectEqual("the tooltip in another language", game.options.readTooltip(), "Schrift (white)\n"
    .. "Sets the text size in the gold tracker, its history and the loot list. "
    .. '"Same as the game" uses the game\'s Skala setting under Zugang. (gold)')
  for _, text in ipairs({ "Standard", "Position", "Vorschau", "Gegenstände" }) do game.textIn(text) end
end

-- The preview: the row "Items" of the tracker, "Another size"

do
  local game = openPage()
  local places, row = game.measureAll(), game.sampleRow()
  expectEqual("icon of the sample", row.icon.file, "Interface\\Icons\\Inv_misc_bag_08")
  expectEqual("place of the icon", game.measure(row.icon), "264 111.5 24 24")
  expectEqual("fonts of the sample", row.name.font .. " " .. row.amount.font,
    "GoldStacksFontNormal GoldStacksFontNumber")
  for index, size in ipairs({ 1, 0.8571, 1, 1.1429, 1.4286, 1.7143, 2 }) do
    game.list("Text Size").choose(SIZES[index])
    expectEqual("the sample at " .. SIZES[index], game.sample(),
      ("Items, 4g 20s, %g %g"):format(12 * size, 14 * size))
    expectEqual("the page at " .. SIZES[index], game.measureAll(), places)
    local _, nameRight, top, bottom = game.edgesOf(row.name)
    local amountLeft, amountRight = game.edgesOf(row.amount)
    expectEqual("right end of the amount at " .. SIZES[index], amountRight - game.options.page:GetLeft(), 517)
    assert(nameRight < amountLeft and top - bottom < 53, "the sample does not fit at " .. SIZES[index])
  end
  game.list("Text Size").choose("Same as the game")
  game.setScale(2)
  expectEqual("the sample with the game at 200%", game.sample(), "Items, 4g 20s, 24 28")
  expectEqual("the page with the game at 200%", game.measureAll(), places)

  -- With coins, which the client draws further right: they end where the sum ends without them.
  game.hasCoins = true
  game.setColorblind(false) -- draws the page
  expectEqual("right end of the coins at 200%", game.sampleEnd(), "517.000")
  game.setScale(1)
  expectEqual("right end of the coins after another text size of the game", game.sampleEnd(), "517.000")
  game.list("Text Size").choose("Huge")
  expectEqual("right end of the coins at Huge", game.sampleEnd(), "517.000")
  game.setColorblind(true)
  expectEqual("right end of the letters", game.sampleEnd(), "517.000")

  local parts = game.childrenOfPreview(function() return true end)
  assert(#parts > 3, "the preview is empty")
  for _, object in ipairs(parts) do
    assert(not object.takesMouse and not object.scripts.OnEnter and not object.scripts.OnMouseUp
      and not object.scripts.OnClick, "the preview takes the mouse")
  end
end

for _, isOpen in ipairs({ true, false }) do -- colorblind mode, while the page is open and while it is closed
  local at = isOpen and ", page open" or ", page closed"
  local game = openPage()
  local function change(isColorblind)
    if not isOpen then game.options.close() end
    game.setColorblind(isColorblind)
    if not isOpen then game.options.show() end
  end
  change(true)
  expectEqual("the sample in colorblind mode" .. at, game.sample(), "Items, 4 gold 20 silver, 12 14")
  change(false)
  expectEqual("the sample without colorblind mode" .. at, game.sample(), "Items, 4g 20s, 12 14")
end

do -- a page that is not in sight costs nothing
  local game = newGame()
  expectEqual("the page listens before it was shown", game.isPageListening(), false)
  for _, leave in ipairs({ game.options.close, game.options.showAnother }) do
    game.options.show()
    expectEqual("the page listens while it is shown", game.isPageListening(), true)
    leave()
    expectEqual("the page listens after it was shown", game.isPageListening(), false)
  end
end

-- The switch for TradeSkillMaster, "Auction prices" on the page and TSM in here

-- Logs in and opens the page. state: a name from TSM_GONE, or "works". When TSM is failing, its fifth error has come by
-- then: each drawing asks for four test items.
local function openTSMPage(state, saved, arrival)
  local game = newGame(saved, arrival, nil, state)
  game.options.show()
  if state == "failing" then game.setColorblind(false) end -- draws the page
  return game
end
local function grayWith(choice, state) return ("gray, %s (%s)"):format(choice, TSM_GONE[state][2]) end
-- What the field of the switch holds. choice: "on", or "off", which saves nothing, like a switch that was never touched
local function savedAs(choice)
  if choice == "on" then return true end
end

-- "Not installed", "Switched off in the addon list", "Out of date", "No prices" and "Keeps failing", each with the tick
-- and without it, and then with TSM back
assert(#CREDIT * 10 * LETTER_WIDTH <= 359, "the credit does not fit into one line")
for state, case in pairs(TSM_GONE) do
  assert(#case[2] * 10 * LETTER_WIDTH <= 359, "this note does not fit: " .. case[2])
  for _, choice in ipairs({ "on", "off" }) do
    local name = ("%s, switch %s"):format(state, choice)
    local game = openTSMPage(state, { character = { trackerTSM = savedAs(choice) } })
    expectEqual(name, game.readTSM(), grayWith(choice, state))
    local note = game.textIn(case[2])
    expectEqual("font of the note, " .. name, note.font, "GameFontHighlightSmall")
    expectEqual("place of the note, " .. name, game.measure(note), "286 237 359 10")

    local account, character = copy(game.account()), copy(game.character())
    game.takeSounds()
    for _, act in ipairs({ "click", "clickLabel", "click", "clickLabel" }) do
      game[act](TSM)
      expectEqual(("%s after %s"):format(name, act), game.readTSM(), grayWith(choice, state))
    end
    expectEqual(name .. ", sounds of the clicks", game.takeSounds(), "")
    expectSameTable(name .. ", the account after the clicks", account, game.account())
    expectSameTable(name .. ", the character after the clicks", character, game.character())

    for part, frame in pairs({ box = game.box(TSM), label = game.half(TSM) }) do
      local strip = rawget(frame, "HoverBackground") or frame.parent.strip
      game.pointAt(frame)
      expectEqual(("%s, tooltip at the %s"):format(name, part), game.options.readTooltip(),
        ("%s (white)\n%s (gold)"):format(TSM, EXPLANATIONS[TSM]))
      expectEqual(("%s, strip at the %s"):format(name, part), strip:IsVisible(), true)
      game.pointAt(nil)
      expectEqual(("%s, tooltip after the %s"):format(name, part), game.options.readTooltip(), "")
      expectEqual(("%s, strip after the %s"):format(name, part), strip:IsVisible(), false)
    end

    -- "Usable again", and "TSM is gone and comes back"
    local back = openTSMPage("works", game.leave())
    expectEqual(name .. ", then it is back", back.readTSM(), choice)
    note = back.textIn(CREDIT)
    expectEqual("font of the credit, " .. name, note.font, "GameFontHighlightSmall")
    expectEqual("place of the credit, " .. name, back.measure(note), "286 237 359 10")
    expectSameTable(name .. ", the account with TSM back", account, back.account())
    expectSameTable(name .. ", the character with TSM back", character, back.character())
  end
end

-- A player who has never touched it: no tick, usable with the credit beside it, and a click switches it on.
for _, act in ipairs({ "click", "clickLabel" }) do
  local game = openTSMPage("works")
  game.takeSounds()
  expectEqual("the switch that was never touched", game.readTSM(), "off")
  expectEqual("the note beside the switch that was never touched", game.note(TSM), CREDIT)
  for _, choice in ipairs({ "on", "off" }) do
    game[act](TSM)
    expectEqual(("the first times, %s, %s"):format(act, choice), game.readTSM(), choice)
    expectEqual(("the sound of the first times, %s"):format(act), game.takeSounds(), choice)
    expectEqual(("what is saved the first times, %s"):format(act), game.character().trackerTSM, savedAs(choice))
  end
end

for _, state in ipairs({ "works", "not installed" }) do -- The other switch never turns gray.
  local game = openTSMPage(state)
  local label = "Minimap button"
  expectEqual(("%s with TSM that %s, disabled"):format(label, state), game.box(label).isDisabled, false)
  expectEqual(("%s with TSM that %s, color"):format(label, state), game.label(label).textColor, "1 0.8 0")
  expectEqual(("%s with TSM that %s, art"):format(label, state), game.box(label).desaturation, 0)
end

-- A paused session of half an hour with 1 gold 60 silver, which TSM values at 90 silver more: 3 gold 20 silver an hour,
-- and 5 gold.
local VENDOR_ONLY, WITH_TSM = "3g 20s", "3g 20s / 5g"
-- choice: "on" or "off". arrival, state: as for newGame, "works" if left out. account: what is saved for the account
local function openWithTracker(choice, arrival, state, account)
  local game = openTSMPage(state or "works", { account = account, character = {
    session = newSession({ items = 1000, lines = { "1797854400 16000" }, secondMore = 9000 }),
    window = { isOpen = true }, trackerTSM = savedAs(choice),
  } }, arrival)
  game.takeSounds()
  return game
end

-- While TSM is gone the second value is too. Once it is back, so is the second value, without a click, but only for a
-- player who had switched it on.
for state in pairs(TSM_GONE) do
  for _, choice in ipairs({ "on", "off" }) do
    local at = (", TSM %s, switch %s"):format(state, choice)
    local game = openWithTracker(choice, "login", state)
    expectEqual("the tracker while TSM is gone" .. at, game.readTracker(), VENDOR_ONLY)
    local back = openTSMPage("works", game.leave())
    expectEqual("the tracker once TSM is back" .. at, back.readTracker(), choice == "on" and WITH_TSM or VENDOR_ONLY)
    expectEqual("the switch once TSM is back" .. at, back.readTSM(), choice)
  end
end

-- "Switching beside an open tracker", with the list of loot open: both follow at once, by box and by label, also beside
-- a closed tracker. Nothing else is written.
for _, choice in ipairs({ "on", "off" }) do
  for _, isTrackerOpen in ipairs({ true, false }) do
    local at = (", at first %s, tracker %s"):format(choice, isTrackerOpen and "open" or "closed")
    local game = openWithTracker(choice)
    game.clickList()
    if not isTrackerOpen then game.type("") end
    game.takeSounds()
    local account, character, windows = copy(game.account()), copy(game.character()), game.openWindows()
    local isOn = choice == "on"
    for index, act in ipairs({ "click", "clickLabel", "clickLabel", "click", "click" }) do
      game[act](TSM)
      isOn = not isOn
      expectEqual("the switch after click " .. index .. at, game.readTSM(), isOn and "on" or "off")
      expectEqual("the list after click " .. index .. at, game.readLoot(),
        isOn and "1g 60s / 2g 50s, 1g 60s / 1g 60s" or "1g 60s, 1g 60s")
      if isTrackerOpen then
        expectEqual("the tracker beside the list, click " .. index .. at, game.readTracker(),
          isOn and WITH_TSM or VENDOR_ONLY)
      end
      expectEqual("the sound beside the list, click " .. index .. at, game.takeSounds(), isOn and "on" or "off")
      character.trackerTSM = savedAs(isOn and "on" or "off")
      expectSameTable("the account after click " .. index .. at, account, game.account())
      expectSameTable("the character after click " .. index .. at, character, game.character())
    end
    expectEqual("the windows after the clicks" .. at, game.openWindows(), windows)
  end
end

do -- the same click while the tracker is closed: it follows when it opens
  local game = openWithTracker("on")
  game.type("")
  game.click(TSM)
  expectEqual("windows after a click beside a closed tracker", game.openWindows(), "")
  game.type("")
  expectEqual("the tracker that was closed", game.readTracker(), VENDOR_ONLY)
end

-- Kept after a login and a reload, but only for this character: "Another character"
for _, arrival in ipairs({ "login", "reload" }) do
  for _, choice in ipairs({ "on", "off" }) do
    local at = (" after a %s, switched %s"):format(arrival, choice)
    local game = openWithTracker(choice == "on" and "off" or "on")
    game.click(TSM)
    local saved = game.leave()
    local back = openTSMPage("works", saved, arrival)
    expectEqual("the switch" .. at, back.readTSM(), choice)
    expectEqual("the tracker" .. at, back.readTracker(), choice == "on" and WITH_TSM or VENDOR_ONLY)
    local other = openTSMPage("works", { account = saved.account }, arrival)
    expectEqual("the switch of another character" .. at, other.readTSM(), "off")
  end
end

-- What is saved. Only true counts as on, and looking changes nothing.
for _, value in ipairs({ true, 1, "on", {}, false }) do
  local game = openTSMPage("works", { character = { trackerTSM = value } })
  expectEqual("the switch of the tracker with " .. tostring(value), game.readTSM(), value == true and "on" or "off")
  game.options.close()
  expectSameTable("saved in the tracker after looking at " .. tostring(value), value,
    game.leave().character.trackerTSM)
end

-- TSM gets its prices while the page is open: the tracker finds out and then draws the page too. And then it fails five
-- times, also while the mouse is on the switch: "TSM fails for everything"
do
  local game = openTSMPage("without prices", { character = {
    session = newSession({ runningSince = 7 }), window = { isOpen = true }, trackerTSM = true,
  } }, "reload")
  game.pointAt(game.box(TSM))
  expectEqual("the switch before the prices", game.readTSM(), grayWith("on", "without prices"))
  game.tsm.run()
  game.pass(10)
  expectEqual("the switch after the prices", game.readTSM(), "on")
  for index = 1, 5 do
    local link = ("|cnIQ1:|Hitem:%d::|h[Broken]|h|r"):format(index)
    game.tsm.prices["i:" .. link] = function() error("a price that cannot be worked out") end
    game.fire("CHAT_MSG_LOOT", "You receive loot: " .. link)
  end
  game.pass(0)
  expectEqual("errors of TSM", game.tsm.errors, 5)
  expectEqual("after five errors", game.readTSM(), grayWith("on", "failing"))
  expectEqual("the tooltip after five errors", game.options.readTooltip(),
    ("%s (white)\n%s (gold)"):format(TSM, EXPLANATIONS[TSM]))
  expectEqual("the choice after five errors", game.character().trackerTSM, true)
  game.pointAt(nil)
  expectEqual("the tooltip afterwards", game.options.readTooltip(), "")
end

-- "Five errors through the tracker": the fifth comes while a page is open that nobody draws. Its switch turns gray on
-- the next frame, before that nothing changes, and from then on a click does nothing.
for _, isPageOpen in ipairs({ true, false }) do
  for _, isTrackerOpen in ipairs({ true, false }) do
    local name = ("five errors through the tracker, page %s, tracker %s"):format(isPageOpen and "open" or "closed",
      isTrackerOpen and "open" or "closed")
    local game = openTSMPage("works", { character = {
      session = newSession({ runningSince = 7 }), window = { isOpen = isTrackerOpen }, trackerTSM = true,
    } }, "reload")
    if not isPageOpen then game.options.close() end
    for index = 1, 5 do
      if isPageOpen then expectEqual(("%s, before error %d"):format(name, index), game.readTSM(), "on") end
      local link = ("|cnIQ1:|Hitem:%d::|h[Broken]|h|r"):format(index)
      game.tsm.prices["i:" .. link] = function() error("a price that cannot be worked out") end
      game.fire("CHAT_MSG_LOOT", "You receive loot: " .. link)
      expectEqual(name .. ", errors", game.tsm.errors, index)
      if index < 5 then game.pass(0) end
    end
    if isPageOpen then expectEqual(name .. ", in the same frame", game.readTSM(), "on") end
    game.pass(0)
    game.options.show()
    expectEqual(name .. ", on the next frame", game.readTSM(), grayWith("on", "failing"))
    game.takeSounds()
    game.click(TSM)
    game.clickLabel(TSM)
    expectEqual(name .. ", after the clicks", game.readTSM(), grayWith("on", "failing"))
    expectEqual(name .. ", sounds of the clicks", game.takeSounds(), "")
    expectEqual(name .. ", the vendor amounts", game.character().session.items, 250)
    expectEqual(name .. ", the lines", #game.character().session.lines, 5)
    expectEqual(name .. ", the second value stays", game.GoldStacksTracker.secondLine:IsVisible(), isTrackerOpen)
    expectEqual(name .. ", what is saved", game.character().trackerTSM, true)
  end
end

-- "TSM fails for everything", from the login on. With the switch on, an open tracker has asked before the first drawing
-- of the page, which so knows it at once. With the switch off only the page asks, four times, and knows it at its
-- second drawing.
for choice, first in pairs({ on = "failing", off = "without prices" }) do
  local game = newGame({ character = {
    session = newSession(), window = { isOpen = true }, trackerTSM = savedAs(choice),
  } }, "login", nil, "failing")
  game.options.show()
  expectEqual("TSM fails for everything, first drawing, switch " .. choice, game.readTSM(), grayWith(choice, first))
  game.setColorblind(false) -- draws the page
  expectEqual("TSM fails for everything, then, switch " .. choice, game.readTSM(), grayWith(choice, "failing"))
  expectEqual("TSM fails for everything, tracker, switch " .. choice, game.readTracker(), "3g")
  expectEqual("TSM fails for everything, errors, switch " .. choice, game.tsm.errors, 5)
end

-- How often TSM is asked. While it has no prices, each drawing of the page asks for the four test items, also with the
-- switch off. After a yes nobody asks again.
for state, counts in pairs({
  ["without prices"] = "GetCustomPriceValue 4, IsAddOnLoaded 1",
  ["not installed"] = "DoesAddOnExist 1, IsAddOnLoaded 1", works = "",
}) do
  for _, choice in ipairs({ "on", "off" }) do
    local name = ("TSM %s, switch %s"):format(state, choice)
    local game = openTSMPage(state, { character = { trackerTSM = savedAs(choice) } })
    game.tsm.takeCounts()
    game.setColorblind(true)
    expectEqual(name .. ", questions of a drawing", game.tsm.takeCounts(), counts)
    game.options.close()
    game.setColorblind(false)
    expectEqual(name .. ", questions without the page", game.tsm.takeCounts(), "")
  end
end

do -- The second value is there only after a click. Items that were counted without it count at their vendor price.
  local game = openTSMPage("works", { character = {
    session = newSession({ items = 1000 }), window = { isOpen = true },
  } })
  expectEqual("the tracker without a choice", game.readTracker(), VENDOR_ONLY)
  game.click(TSM)
  expectEqual("the tracker after the first click", game.readTracker(), VENDOR_ONLY .. " / " .. VENDOR_ONLY)
end

do -- in a fight
  local game = openWithTracker("on")
  game.options.isInFight = true
  game.fire("PLAYER_REGEN_DISABLED")
  for index, act in ipairs({ "click", "clickLabel", "clickLabel", "click" }) do
    game[act](TSM)
    expectEqual("the switch of the tracker in a fight, click " .. index, game.readTSM(),
      index % 2 == 0 and "on" or "off")
    expectEqual("the tracker in a fight, click " .. index, game.readTracker(),
      index % 2 == 0 and WITH_TSM or VENDOR_ONLY)
  end
  expectEqual("the chat after the clicks in a fight", #game.chat, 0)
end

-- "The credit for the prices", in one test over everything: each place that shows a price from TradeSkillMaster says on
-- pointing what that is and where it comes from, and where there is no such price, nothing says a word about it. If one
-- of them loses its credit, the message names it.

local PRICE_OF_LOOT = "The market value of your loot, before the auction house takes its cut. (gold)\n"
  .. "Soulbound and gray items, and items without an auction price, count at their vendor price. (gold)\n\n"
local PRICE_IN_SHORT = "\n\nAuction is the market value before the auction house cut. Loot without an auction price "
  .. "counts at its vendor price. (gold)\n"
local IN_TOOLTIP = "Pricing data from TradeSkillMaster (white)\ntradeskillmaster.com (white)"

-- rawget: the button at the minimap lies in a frame of the game, where the walk ends
local function isIn(object, window)
  return object ~= nil and (object == window or isIn(rawget(object, "parent"), window))
end
-- The texts in sight in this window that say "Auction"
local function findAuctions(game, window)
  local texts = {}
  for _, object in ipairs(game.created) do
    if object.text == "Auction" and object:IsVisible() and isIn(object, window) then table.insert(texts, object) end
  end
  return texts
end
-- The first line of the list at a piece of the bar
local function findLine(game, list)
  for _, object in ipairs(game.created) do
    if object.template == "WowScrollBoxList" and isIn(object, list) then return object.getRows()[1] end
  end
end
local function openWindow(window, open)
  if not window:IsVisible() then open() end
  return window
end
-- Every place that shows such a price, but for the switch, in the order in which the player goes there.
--   says: what stands in its tooltip, with the credit
--   go: does what brings the place into sight. Returns what the player points at, or nil without a second price
local PLACES = {
  { name = "the line of the gold tracker", says = "Auction\n" .. PRICE_OF_LOOT .. IN_TOOLTIP,
    go = function(game) return findAuctions(game, game.GoldStacksTracker.secondLine)[1] end },
  { name = "the row of the gold tracker", says = "Auction\n" .. PRICE_OF_LOOT .. IN_TOOLTIP,
    go = function(game) return findAuctions(game, game.GoldStacksTracker.body)[1] end },
  { name = "the head of the list at a piece of the bar", says = "Auction\n" .. PRICE_OF_LOOT .. IN_TOOLTIP,
    go = function(game)
      local list = game.openPiece()
      return findAuctions(game, list)[1] or findLine(game, list)
    end },
  { name = "the line of the list of loot", says = "Auction\n" .. PRICE_OF_LOOT .. IN_TOOLTIP,
    go = function(game)
      return findAuctions(game, openWindow(game.GoldStacksLoot, game.clickList).secondLine)[1]
    end },
  { name = "the heading of the list of loot", says = "Auction\n" .. PRICE_OF_LOOT .. IN_TOOLTIP,
    go = function(game)
      for _, text in ipairs(findAuctions(game, game.GoldStacksLoot)) do
        if text.parent ~= game.GoldStacksLoot.secondLine then return text end
      end
    end },
  { name = "a session of the gold history",
    says = PRICE_IN_SHORT .. IN_TOOLTIP .. "\n\n<Click to show this session> (green)",
    go = function(game)
      return openWindow(game.GoldStacksHistory, function() game.press("History") end).list.getRows()[1]
    end },
  { name = "the small gold tracker", says = PRICE_IN_SHORT .. IN_TOOLTIP,
    go = function(game)
      local tracker = game.GoldStacksTracker
      standIns.clickArrow(tracker, "Minimize")
      return tracker.number:IsVisible() and tracker.number or tracker.words.first
    end },
}
-- Those that are there without a session too, while the windows show the one that Reset has just saved
local PLACES_AFTER_RESET = { PLACES[2], PLACES[4], PLACES[5], PLACES[7] }
-- And those while the tracker shows a saved session from the history, with the row of that one
local PLACES_OF_SAVED = { PLACES[1], PLACES[2], PLACES[3], PLACES[4], PLACES[5],
  { name = "the session in the gold history that is shown",
    says = PRICE_IN_SHORT .. IN_TOOLTIP .. "\n\n<Click to go back> (green)", go = PLACES[6].go },
}
local function readAt(game, object)
  game.pointer.move(object)
  return game.tooltip()
end
-- Everything that all these windows and the button at the minimap say, in sight and on pointing at each part that takes
-- the mouse
local function readEverything(game)
  local texts = {}
  for _, name in ipairs({ "GoldStacksMinimapButton", unpack(WINDOWS) }) do
    for index = 1, #game.created do
      local object = game.created[index]
      if object:IsVisible() and isIn(object, game[name]) then
        if object.text then table.insert(texts, object.text) end
        if object.takesMouse then
          game.pointAt(object)
          table.insert(texts, game.tooltip())
          game.pointAt(nil) -- because some parts are there only while the mouse is on another one
        end
      end
    end
  end
  return table.concat(texts, "\n")
end
local function expectSilence(name, text)
  local lower = text:lower()
  local first = lower:find("auction", 1, true) or lower:find("tradeskillmaster", 1, true)
  assert(not first, ("%s says a word about auction prices: %s"):format(name, text:sub(math.max(1, (first or 1) - 40))))
end

do
  -- One session with a second value in the history, and a new one
  local game = openWithTracker("on")
  game.press("Reset")
  game.press("Start")
  game.lootSilver(50)
  game.fire("CHAT_MSG_LOOT", "You receive loot: |cnIQ1:|Hitem:1::::::::14:1491:::::::::|h[Item]|h|r")
  game.pass(120)
  game.press("Pause")
  local saved = game.leave()
  expectEqual("the saved session has a second value", saved.account.history[1].secondMore, 9000)

  -- hasPrices: whether there is a second price
  for state, case in pairs({
    works = { hasPrices = true }, ["switched off by the player"] = {}, ["not installed"] = { reason = "not installed" },
    ["switched off"] = { reason = "switched off" }, ["not loaded"] = { reason = "not loaded" },
    ["without prices"] = { reason = "without prices" }, failing = { reason = "failing" },
  }) do
    saved.character.trackerTSM = savedAs((case.hasPrices or case.reason) and "on" or "off")
    game = openTSMPage(case.reason or "works", copy(saved))
    game.options.close()

    -- expected: how often all windows together say "Auction" while there is a second price
    local function expectCredits(places, at, expected)
      for _, place in ipairs(places) do
        local name = ("%s%s, TSM: %s"):format(place.name, at, state)
        local object = place.go(game)
        if case.hasPrices then
          local text = readAt(game, assert(object, "there is no second price at " .. name))
          assert(text:find(place.says, 1, true), ("the credit is missing or wrong at %s: %s"):format(name, text))
        elseif object then
          expectSilence(name, readAt(game, object))
        end
      end
      if game.GoldStacksTracker.state.isSmall then standIns.clickArrow(game.GoldStacksTracker, "Maximize") end
      -- Whatever else says "Auction" in one of the windows, for example in a later version, has the credit too.
      local count = 0
      for _, window in ipairs(WINDOWS) do
        for _, text in ipairs(findAuctions(game, game[window])) do
          count = count + 1
          assert(readAt(game, text):find(IN_TOOLTIP, 1, true),
            ('there is an "Auction" without the credit in %s%s, TSM: %s'):format(window, at, state))
        end
      end
      expectEqual(('how often the windows say "Auction"%s, TSM: %s'):format(at, state), count,
        case.hasPrices and expected or 0)
      game.pointer.leave()
      if not case.hasPrices then
        expectEqual("the windows" .. at .. ", TSM: " .. state, game.openWindows(), "Tracker History Loot")
        expectSilence("one of the windows" .. at .. ", TSM: " .. state, readEverything(game))
      end
    end
    expectCredits(PLACES, "", 4)
    game.press("Reset")
    expectEqual("what Reset has saved, TSM: " .. state, standIns.readWords(game.GoldStacksTracker):match("^[^/]+"),
      "Session saved ")
    expectCredits(PLACES_AFTER_RESET, " after Reset", 3) -- there is no line below the words
    local row = game.GoldStacksHistory.list.getRows()[1]
    row.scripts.OnClick(row, "LeftButton", false)
    expectEqual("the tracker after a click in the history", game.GoldStacksTracker.title.text, "Saved Session")
    -- Both lie elsewhere, because the mouse of this test does not know that the list at the bar lies above them.
    game.GoldStacksLoot:Hide()
    game.GoldStacksHistory:SetPoint("TOPLEFT", game.GoldStacksTracker, "TOPRIGHT", 500, 0)
    expectCredits(PLACES_OF_SAVED, " with a saved session", 4)

    -- The switch, also a gray one: the credit in the tooltip, and beside it the credit or the reason
    game.options.show()
    expectEqual("the note beside the switch, TSM: " .. state, game.note(TSM),
      case.reason and TSM_GONE[case.reason][2] or CREDIT)
    for part, frame in pairs({ box = game.box(TSM), label = game.half(TSM) }) do
      game.pointAt(frame)
      local text = game.options.readTooltip()
      assert(text:find(CREDIT_BELOW .. " (gold)", 1, true),
        ("the credit is missing or wrong at the %s of the switch, TSM: %s: %s"):format(part, state, text))
      game.pointAt(nil)
    end
  end
end

-- The tooltips that look for a place with room: while the game hides their size, and while something is dragged

-- hangs: the first of the places at which the tooltip hangs, so that it covers nothing of its window, that of a tracker
-- if left out. window: the one that a drag moves which begins there. find: returns what the player points at.
local BELOW, ABOVE, BESIDE = "TOPLEFT at BOTTOMLEFT 4 -4 ", "BOTTOMLEFT at TOPLEFT 4 6 ", "TOPLEFT at TOPRIGHT 4 0 "
local IN_LARGE = {
  { name = "the line of the gold tracker", window = "GoldStacksTracker",
    find = function(game) return findAuctions(game, game.GoldStacksTracker.secondLine)[1] end },
  { name = "the row of the gold tracker", window = "GoldStacksTracker",
    find = function(game) return findAuctions(game, game.GoldStacksTracker.body)[1] end },
  { name = "the list button", window = "GoldStacksTracker", find = function(game) return game.listButton() end },
  { name = "the line of the list of loot", window = "GoldStacksLoot", hangs = BESIDE,
    find = function(game) return findAuctions(game, game.GoldStacksLoot.secondLine)[1] end },
  { name = "the heading of the list of loot", window = "GoldStacksLoot", hangs = BESIDE,
    find = function(game)
      local texts = findAuctions(game, game.GoldStacksLoot)
      return texts[1].parent == game.GoldStacksLoot.secondLine and texts[2] or texts[1]
    end },
}
local IN_SMALL = {
  { name = "the small gold tracker", window = "GoldStacksTracker",
    find = function(game) return game.GoldStacksTracker.number end },
  { name = "the play button of the gold tracker", window = "GoldStacksTracker",
    find = function(game) return game.GoldStacksTracker.playButton end },
  { name = "Reset in the small gold tracker", window = "GoldStacksTracker",
    find = function(game) return game.GoldStacksTracker.smallResetButton end },
}

-- Opens the tracker with a session and the list of loot, neither over the other. top: the upper edge of the tracker
local function openHanging(top)
  local game = openTSMPage("works", { character = {
    session = newSession({ items = 50, itemSums = { ["item:1"] = "1 50 20 1" } }), window = { isOpen = true },
    trackerTSM = true,
  } })
  game.options.close()
  game.clickList()
  game.drag(game.GoldStacksTracker, 16, top)
  game.drag(game.GoldStacksLoot, 562, 760)
  return game
end
-- Begins a drag of this window. Returns what ends it.
local function pickUp(game, name)
  local window = game[name]
  assert(window:IsVisible(), name .. " is closed")
  window.scripts.OnDragStart(window, "LeftButton")
  expectEqual(name .. " follows the mouse", window.isMoving, true)
  return function()
    window.scripts.OnDragStop(window)
    expectEqual(name .. " follows the mouse no more", window.isMoving, false)
  end
end

-- "Hidden size": then each hangs at its first place, whatever room that has, and nothing raises an error.
-- It still goes when the mouse leaves and at a drag, and comes back with the next pointing. hides: what is hidden
for _, hides in ipairs({ "width", "height", "both" }) do
  for top, side in pairs({ [760] = BELOW, [400] = ABOVE }) do
    local game = openHanging(top)
    game.sizeTooltip(900, 700, hides) -- so large that no place of a tracker would have room for it
    local function expectAtFirst(place)
      local name = ("%s, hidden %s, tracker up to %d"):format(place.name, hides, top)
      local object, first = place.find(game), place.hangs or side
      local text = readAt(game, object)
      expectEqual("the place at " .. name, text:sub(1, #first), first)
      for _ = 1, 2 do
        game.updateTooltip()
        expectEqual("a moment later at " .. name, game.tooltip(), text)
      end
      game.pointer.leave()
      expectEqual("the mouse has left " .. name, game.tooltip(), "")
      expectEqual("again at " .. name, readAt(game, object), text)
      local letGo = pickUp(game, place.window)
      expectEqual("a drag of " .. name, game.tooltip(), "")
      letGo()
      game.pointer.leave()
      expectEqual("after a drag of " .. name, readAt(game, object):sub(1, #first), first)
      game.pointer.leave()
    end
    for _, place in ipairs(IN_LARGE) do expectAtFirst(place) end
    standIns.clickArrow(game.GoldStacksTracker, "Minimize")
    for _, place in ipairs(IN_SMALL) do expectAtFirst(place) end
  end
end

-- The same at the list at a piece of the bar: beside it, whatever room there is. A drag of the tracker ends both.
for _, hides in ipairs({ "width", "height", "both" }) do
  for _, top in ipairs({ 760, 400 }) do
    local game = openHanging(top)
    game.sizeTooltip(900, 700, hides)
    local list = game.openPiece()
    local head, line = findAuctions(game, list)[1], findLine(game, list)
    for name, case in pairs({
      head = { head, "Auction\n" .. PRICE_OF_LOOT .. IN_TOOLTIP }, line = { line, "<item:1>" },
    }) do
      local object, says = unpack(case)
      name = ("the %s of the list at a piece, hidden %s, tracker up to %d"):format(name, hides, top)
      expectEqual(name, readAt(game, object), BESIDE .. says)
      game.updateTooltip()
      expectEqual(name .. ", a moment later", game.tooltip(), BESIDE .. says)
      game.pointer.leave()
      expectEqual("the mouse has left " .. name, game.tooltip(), "")
    end
    -- The list of loot is dragged, and the mouse crosses this list.
    local letGo = pickUp(game, "GoldStacksLoot")
    expectEqual("the head while another window is dragged", readAt(game, head), "")
    expectEqual("a line while another window is dragged", readAt(game, line), "")
    letGo()
    game.pointer.leave()
    assert(readAt(game, head) ~= "", "no tooltip after the drag")
    pickUp(game, "GoldStacksTracker")()
    assert(game.tooltip() == "" and not list:IsVisible(), "the list or its tooltip stays during a drag")
  end
end

do -- When the client fails at the place, a drag still ends the tooltip.
  local game = openHanging(760)
  game.sizeTooltip({}, {}) -- nothing that a sum takes
  assert(not pcall(readAt, game, IN_LARGE[1].find(game)), "there was no error")
  assert(game.tooltip() ~= "", "there is no tooltip")
  pickUp(game, "GoldStacksTracker")
  expectEqual("a drag after an error", game.tooltip(), "")
end

-- In the middle of a drag the mouse goes on without the window, as at the edge of the screen, and crosses what has a
-- tooltip. None comes before the next pointing after the drag. dragged: the window that the player drags
for _, isSmall in ipairs({ false, true }) do
  for _, dragged in ipairs({ "GoldStacksTracker", "GoldStacksLoot" }) do
    local game = openHanging(760)
    if isSmall then standIns.clickArrow(game.GoldStacksTracker, "Minimize") end
    local places = isSmall and IN_SMALL or IN_LARGE
    for _, place in ipairs(places) do
      local name = ("%s while %s is dragged"):format(place.name, dragged)
      local object = place.find(game)
      local letGo = pickUp(game, dragged)
      expectEqual(name, readAt(game, object), "")
      game.updateTooltip()
      expectEqual(name .. ", a moment later", game.tooltip(), "")
      letGo()
      game.pass(1)
      expectEqual(name .. ", let go", game.tooltip(), "")
      game.pointer.leave()
      assert(readAt(game, object) ~= "", "no tooltip after the drag: " .. name)
      game.pointer.leave()
    end
    -- A window that is closed in the middle of its drag ends it.
    pickUp(game, dragged)
    game[dragged]:Hide()
    if dragged == "GoldStacksTracker" then game[dragged]:Show() end
    assert(readAt(game, places[1].find(game)) ~= "", "no tooltip after a window was closed in the middle of a drag")
  end
end

-- "The switch for the button"

do -- "Off and on", with the box and with its label
  local game = openPage({ account = { minimapAngle = 33 } })
  expectEqual("the button at the minimap at first", game.readMinimap(), "on")
  for name, click in pairs({
    ["the box"] = function() game.box("Minimap button"):Click() end,
    ["the label"] = function()
      local half = game.half("Minimap button")
      half.scripts.OnMouseUp(half, "LeftButton")
    end,
  }) do
    game.takeSounds()
    click()
    expectEqual("switched off by " .. name, game.readMinimap(), "off")
    expectEqual("saved, switched off by " .. name, game.account().minimapButton, false)
    expectEqual("sound, switched off by " .. name, game.takeSounds(), "off")
    click()
    expectEqual("switched on by " .. name, game.readMinimap(), "on")
    expectEqual("saved, switched on by " .. name, game.account().minimapButton, nil)
    expectEqual("sound, switched on by " .. name, game.takeSounds(), "on")
    expectEqual("its place, switched off and on by " .. name, game.minimapAngle(), "33.0")
  end

  -- For all characters, and after a login and a reload
  game.box("Minimap button"):Click()
  local account = game.leave().account
  for _, arrival in ipairs({ "login", "reload" }) do
    local other = newGame({ account = account }, arrival)
    expectEqual("the button of another character after a " .. arrival, other.GoldStacksMinimapButton:IsVisible(),
      false)
    other.options.show()
    expectEqual("the switch of another character after a " .. arrival, other.readMinimap(), "off")
    other.box("Minimap button"):Click()
    expectEqual("the place for another character after a " .. arrival, other.minimapAngle(), "33.0")
  end
end
for _, damaged in ipairs({ true, 0, "off", {} }) do
  local game = openPage({ account = { minimapButton = damaged } })
  expectEqual("the switch with " .. tostring(damaged), game.readMinimap(), "on")
end

do -- in a fight, and without a window that was moved
  local game = openPage()
  game.options.isInFight = true
  game.box("Minimap button"):Click()
  expectEqual("switched off in a fight", game.readMinimap(), "off")
  game.box("Minimap button"):Click()
  local button = game.GoldStacksMinimapButton
  button.scripts.OnMouseDown(button, "LeftButton")
  button.scripts.OnDragStart(button, "LeftButton")
  game.dragMinimapButton(200)
  button.scripts.OnDragStop(button)
  expectEqual("dragged", game.minimapAngle(), "200.0")
  game.pointAt(game.half("Window positions"))
  expectEqual("Reset Position after the button was dragged", game.button("Reset Position").isDisabled, true)
end

-- The questions

local RESET_TEXT = "Reset the window positions?\n\nThe gold tracker, its history and the loot list go back to their "
  .. "default positions."
local DEFAULTS_TEXT = "Reset the settings on this page?\n\nAuction prices are reset for this character only. Window "
  .. "positions, the place of the minimap button, sessions, the history and loot lists are kept."
-- By the word on the button that asks
local QUESTIONS = {
  ["Reset Position"] = { "GOLDSTACKS_RESET_POSITION", RESET_TEXT },
  Defaults = { "GOLDSTACKS_DEFAULTS", DEFAULTS_TEXT },
}

-- A player who has changed everything: the Text Size, the auction prices, the place of the tracker, and the button at
-- the minimap, which was dragged and is off, with a session and a history
-- isOpen: whether the tracker is open
local function openChanged(isOpen)
  local game = openPage({
    account = {
      textSize = "gigantic", minimapButton = false, minimapAngle = 33,
      history = { {
        startedAt = 1797854400, zone = "Westfall", character = "Berta", seconds = 3600, copper = 500000,
        isIncomplete = false, lines = { "1797854400 500000" },
      } },
    },
    character = { session = newSession(), window = { isOpen = true, isSmall = true }, trackerTSM = true },
  }, "login", nil, "works")
  game.drag(game.GoldStacksTracker, 700, 600)
  if not isOpen then game.type("") end
  game.options.show()
  game.pointAt(game.half("Window positions"))
  game.pointAt(nil)
  game.takeSounds()
  return game
end
-- Every open question
local function readQuestions(game)
  local texts = {}
  for name, question in pairs(QUESTIONS) do
    if game.boxes[question[1] ].isOpen then
      expectEqual("the text of " .. name, game.boxes[question[1] ].text, question[2])
      table.insert(texts, name)
    end
  end
  assert(#texts <= 1, "two questions of the page at once")
  return texts[1] or ""
end

for name, case in pairs(QUESTIONS) do
  local game = openChanged(true)
  local before, places, windows = game.read(), game.places(), game.openWindows()
  local account, character = copy(game.account()), copy(game.character())
  local box = game.boxes[case[1] ]
  for count, answer in ipairs({ "Cancel", "Escape", "closing", "another page", "Cancel" }) do
    game.options.show()
    game.pressPage(name) -- it asks every time
    expectEqual("the question of " .. name, readQuestions(game), name)
    expectEqual("how often it asked, " .. name, box.count, count)
    expectEqual("nothing has happened yet, " .. name, game.read(), before)
    if answer == "Cancel" then
      box.press("Cancel")
      expectEqual("the options after Cancel, " .. name, game.options.isOpen(), true)
    elseif answer == "Escape" then
      game.escape()
      expectEqual("the options after the first Escape, " .. name, game.options.isOpen(), true)
    elseif answer == "closing" then
      game.options.close()
    else
      game.options.showAnother()
    end
    expectEqual(("the question of %s after %s"):format(name, answer), readQuestions(game), "")
    expectEqual(("the page of %s after %s"):format(name, answer), game.read(), before)
    expectEqual(("the places of %s after %s"):format(name, answer), game.places(), places)
    expectEqual(("the windows of %s after %s"):format(name, answer), game.openWindows(), windows)
    expectSameTable(("account, %s, %s"):format(name, answer), account, game.account())
    expectSameTable(("character, %s, %s"):format(name, answer), character, game.character())
  end

  local question = box.question
  expectEqual("buttons of " .. name, question.button1 .. " " .. question.button2, "Reset Cancel")
  expectEqual("a third button of " .. name, question.button3, nil)
  expectEqual("time limit of " .. name, question.timeout, 0)
  expectEqual("while dead, " .. name, question.whileDead, true)
  -- It takes the mouse and the keys of the whole screen, also in a fight.
  for _, flag in ipairs({ "fullScreenCover", "exclusive", "multiple" }) do
    expectEqual(flag .. " of " .. name, question[flag], nil)
  end
  expectEqual("with a gamepad it answers at once, " .. name, question.skipGamepadAutoFocus, nil) -- it deletes nothing

  -- "Both questions"
  local other = name == "Defaults" and "Reset Position" or "Defaults"
  for _, word in ipairs({ name, other, name }) do
    game.pressPage(word)
    expectEqual("the question after both buttons", readQuestions(game), word)
  end
  expectSameTable("account after both buttons", account, game.account())
end

-- "Defaults keep the sessions": confirmed on the page, and as the game does it for "All Settings", on the page, on
-- another one, with the options closed, and in a fight. It has asked by then.
for name, act in pairs({
  Confirmed = function(game)
    game.pressPage("Defaults")
    expectEqual("answer of the box", game.boxes.GOLDSTACKS_DEFAULTS.press("Reset"), nil)
    expectEqual("the question after Reset", readQuestions(game), "")
  end,
  ["All Settings"] = function(game) game.options.resetAll() end,
  ["All Settings on another page"] = function(game)
    game.options.showAnother()
    game.options.resetAll()
  end,
  ["All Settings with the options closed"] = function(game)
    game.options.close()
    game.options.resetAll()
  end,
  ["All Settings in a fight"] = function(game)
    game.options.isInFight = true
    game.options.resetAll()
  end,
}) do
  for _, isOpen in ipairs({ true, false }) do
    local at = name .. (isOpen and ", open before" or ", closed before")
    local game = openChanged(isOpen)
    expectEqual("the page before, " .. at, game.read(), "< Gigantic, can be reset")
    local account, character = game.account(), game.character()
    -- What has to stay, also the tables themselves
    local function listKept()
      return { history = account.history, session = character.session, window = character.window }
    end
    local kept, places = listKept(), game.places()
    local contents = copy(kept)

    act(game)
    expectEqual("questions, " .. at, game.boxes.GOLDSTACKS_DEFAULTS.count, name == "Confirmed" and 1 or 0)
    expectEqual("sounds, " .. at, game.takeSounds(), "")
    expectEqual("textSize after " .. at, account.textSize, nil)
    expectEqual("minimapButton after " .. at, account.minimapButton, nil)
    expectEqual("trackerTSM after " .. at, character.trackerTSM, nil)
    expectEqual("minimapAngle after " .. at, account.minimapAngle, 33)
    expectEqual("the button at the minimap after " .. at, game.GoldStacksMinimapButton:IsVisible(), true)
    expectEqual("its place after " .. at, game.minimapAngle(), "33.0")
    local left = listKept()
    for field, value in pairs(kept) do
      assert(left[field] == value, field .. " is another table after " .. at)
      expectSameTable(field .. " after " .. at, contents[field], value)
    end
    expectEqual("windows after " .. at, game.openWindows(), isOpen and "Tracker" or "")
    expectEqual("places after " .. at, game.places(), places)
    game.options.show()
    expectEqual("the page after " .. at, game.read(), "Same as the game >, can be reset")
    expectEqual("the switch after " .. at, game.readMinimap(), "on")
    expectEqual("the auction prices after " .. at, game.readTSM(), "off")
    if not isOpen then game.type("") end -- which measures it anew
    expectEqual("the texts after " .. at, game.textHeights(), "12 12")
  end
end

-- "Auction prices" for the gold tracker: Defaults and "All Settings" switch them off, in all open windows at once, and
-- also while TradeSkillMaster is missing. The amounts by the vendor price stay, and so does the choice of another
-- character.
for name, act in pairs({
  Defaults = function(game)
    game.pressPage("Defaults")
    game.boxes.GOLDSTACKS_DEFAULTS.press("Reset")
  end,
  ["All Settings"] = function(game) game.options.resetAll() end,
}) do
  local at = "after " .. name
  local game = openWithTracker("on", "login", "works", { history = { {
    startedAt = 1797854400, zone = "Westfall", character = "Berta", seconds = 3600, copper = 500000,
    isIncomplete = false, secondMore = 9000, lines = { "1797854400 500000" },
  } } })
  game.clickList()
  game.press("History")
  local function readSaved() return readAt(game, game.GoldStacksHistory.list.getRows()[1]) end
  expectEqual("the tracker before " .. name, game.readTracker(), WITH_TSM)
  expectEqual("the list before " .. name, game.readLoot(), "1g 60s / 2g 50s, 1g 60s / 1g 60s")
  assert(readSaved():find("Auction Value per Hour: 50g 90s", 1, true), "no second value in the history before " .. name)
  game.pointer.leave()
  game.takeSounds()
  act(game)
  expectEqual("the choice " .. at, game.character().trackerTSM, nil)
  expectEqual("the switch " .. at, game.readTSM(), "off")
  expectEqual("the tracker " .. at, game.readTracker(), VENDOR_ONLY)
  expectEqual("the list " .. at, game.readLoot(), "1g 60s, 1g 60s")
  expectSilence("a saved session " .. at, readSaved())
  game.pointer.leave()
  expectSilence("one of the windows " .. at, readEverything(game))
  expectEqual("the height of the tracker " .. at, game.GoldStacksTracker:GetHeight(),
    openWithTracker("off").GoldStacksTracker:GetHeight())
  expectEqual("sounds " .. at, game.takeSounds(), "")

  for state in pairs(TSM_GONE) do
    local without = openWithTracker("on", "login", state)
    act(without)
    without.setColorblind(false) -- the fifth error comes with the second drawing at the latest
    expectEqual(("the switch %s, TSM: %s"):format(at, state), without.readTSM(), grayWith("off", state))
    local back = openTSMPage("works", without.leave())
    expectEqual(("the switch once TSM is back, %s, TSM: %s"):format(at, state), back.readTSM(), "off")
    expectEqual(("the tracker once TSM is back, %s, TSM: %s"):format(at, state), back.readTracker(), VENDOR_ONLY)
  end

  local saved = openWithTracker("on").leave()
  local other = openTSMPage("works", { account = saved.account, character = { trackerTSM = true } })
  act(other)
  expectEqual("the switch of the other character " .. at, other.readTSM(), "off")
  local back = openTSMPage("works", { account = other.leave().account, character = saved.character })
  expectEqual("the switch of the first character " .. at, back.readTSM(), "on")
  expectEqual("the tracker of the first character " .. at, back.readTracker(), WITH_TSM)
end

do -- "Open windows" with another text size: all three are larger at once and stay where they are
  local game = openPage({ character = { session = newSession(), window = { isOpen = true } } })
  game.press("History")
  game.clickList()
  local function measureAll()
    local sizes = {}
    for index, name in ipairs(WINDOWS) do
      local window = game[name]
      assert(window:IsVisible(), name .. " is closed")
      sizes[index] = { height = window:GetHeight(), left = window:GetLeft(), top = window:GetTop() }
    end
    return sizes
  end
  local before = measureAll()
  game.list("Text Size").choose("Gigantic")
  for index, size in ipairs(measureAll()) do
    local name = WINDOWS[index]
    assert(size.height > before[index].height, name .. " is not larger with the largest text")
    expectEqual("left edge with the largest text, " .. name, size.left, before[index].left)
    expectEqual("upper edge with the largest text, " .. name, size.top, math.max(before[index].top, size.height))
  end
  game.list("Text Size").choose("Same as the game")
  for index, size in ipairs(measureAll()) do
    expectEqual("height with the game's text again, " .. WINDOWS[index], size.height, before[index].height)
  end
end

do -- "All Settings" when nothing was ever chosen, and the page was never shown
  local game = newGame({ character = { session = newSession() } })
  local account, character, places = copy(game.account()), copy(game.character()), game.places()
  game.options.resetAll()
  expectSameTable("account after nothing to reset", account, game.account())
  expectSameTable("character after nothing to reset", character, game.character())
  expectEqual("places after nothing to reset", game.places(), places)
end

do -- Reset Position, confirmed, with all windows dragged and open. The button at the minimap stays as it is.
  local game = openPage({ account = { minimapButton = false, minimapAngle = 33 },
    character = { session = newSession(), window = { isOpen = true } } })
  game.press("History")
  game.clickList()
  local first = game.places()
  for index, name in ipairs(WINDOWS) do game.drag(game[name], 100 * index, 760 - 50 * index) end
  assert(game.places() ~= first, "the windows have not moved")
  game.list("Text Size").choose("Medium")
  game.pressPage("Reset Position")
  game.boxes.GOLDSTACKS_RESET_POSITION.press("Reset")
  expectEqual("the question after its Reset", readQuestions(game), "")
  expectEqual("the places after the reset", game.places(), first)
  expectEqual("the page after the reset", game.read(), "< Medium >, gray")
  expectEqual("the switch after the reset", game.readMinimap(), "off")
  expectEqual("saved place of the button after the reset", game.account().minimapAngle, 33)
end

-- The ways to the page

expectEqual("the commands", newGame().readCommands(), "/goldstacks")

for name, go in pairs({
  ["By command"] = function(game) game.type("options") end,
  ["By command, in capitals"] = function(game) game.type("OPTIONS") end,
  ["Right-click"] = function(game) game.clickEntry("RightButton") end,
}) do
  local function newPlayer()
    return newGame({ character = { session = newSession(), window = { isOpen = true } } })
  end
  local game = newPlayer()
  local page, windows = game.options.page, game.openWindows()
  go(game)
  expectEqual(name .. ", the page", page:IsVisible(), true)
  expectEqual(name .. ", the chat", #game.chat, 0)
  expectEqual(name .. ", the other windows", game.openWindows(), windows)
  expectEqual(name .. ", our sounds", game.takeSounds(), "")
  go(game)
  expectEqual(name .. ", twice", page:IsVisible(), true)

  -- "In a fight": also with the options closed again, at another page, and never opened
  for state, prepare in pairs({
    ["closed"] = function() game.options.close() end,
    ["at another page"] = function() game.options.showAnother() end,
    ["never opened"] = function() end,
  }) do
    game = newPlayer()
    page = game.options.page
    if state ~= "never opened" then go(game) end
    prepare()
    local isOpen = game.options.isOpen()
    game.options.isInFight = true
    go(game)
    expectEqual(("%s in a fight, %s, the chat"):format(name, state), table.concat(game.chat, "\n"), IN_A_FIGHT)
    expectEqual(("%s in a fight, %s"):format(name, state), page:IsVisible(), false)
    game.options.isInFight = false
    game.fire("PLAYER_REGEN_ENABLED")
    game.pass(60)
    expectEqual(("%s after a fight, %s"):format(name, state), page:IsVisible(), false)
    expectEqual(("%s after a fight, %s, the options"):format(name, state), game.options.isOpen(), isOpen)
    expectEqual(("%s after a fight, %s, lines"):format(name, state), #game.chat, 1)
    go(game)
    expectEqual(("%s after a fight, asked again, %s"):format(name, state), page:IsVisible(), true)
  end
end

-- "A fight starts while the page is open", and "A fight starts" with a question
do
  local game = openPage({ character = { session = newSession({ runningSince = 7 }) } }, "reload")
  local first = game.places()
  game.options.isInFight = true
  game.fire("PLAYER_REGEN_DISABLED")
  game.pass(1)
  expectEqual("the page in a fight", game.options.page:IsVisible(), true)
  game.list("Text Size").step(1)
  expectEqual("choices in a fight", game.read(), "< Small >, gray")
  game.pressPage("Defaults")
  game.boxes.GOLDSTACKS_DEFAULTS.press("Reset")
  expectEqual("Defaults in a fight", game.read(), AT_FIRST)
  game.drag(game.GoldStacksTracker, 700, 600)
  game.pointAt(game.half("Window positions"))
  game.pressPage("Reset Position")
  game.boxes.GOLDSTACKS_RESET_POSITION.press("Reset")
  expectEqual("Reset Position in a fight", game.places(), first)

  game.options.isInFight = false
  for name, question in pairs(QUESTIONS) do
    for _, answer in ipairs({ "Cancel", "Reset" }) do
      game.drag(game.GoldStacksTracker, 700, 600)
      game.pointAt(game.half("Window positions"))
      game.pressPage(name)
      game.options.isInFight = true
      game.fire("PLAYER_REGEN_DISABLED")
      expectEqual("the question when a fight starts", readQuestions(game), name)
      game.boxes[question[1] ].press(answer)
      expectEqual("the question after an answer in a fight", readQuestions(game), "")
      game.options.isInFight = false
    end
  end
  expectEqual("the chat after all that", #game.chat, 0)
end

-- Every choice is kept, that of the auction prices also while TradeSkillMaster is missing.
for _, arrival in ipairs({ "login", "reload" }) do
  local game = openTSMPage("works")
  game.list("Text Size").step(1)
  game.click(TSM)
  expectEqual("choices before the login", game.read(), "< Small >, gray")
  game = openPage(game.leave(), arrival)
  expectEqual("choices after the login", game.read(), "< Small >, gray")
  expectEqual("TSM in the tracker after the login", game.readTSM(), grayWith("on", "not installed"))
end

-- "A clean start": what a login without any saved data leaves behind
for _, arrival in ipairs({ "login", "reload" }) do
  local saved = newGame(nil, arrival).leave()
  expectSameTable("the account at first", { history = {} }, saved.account)
  expectSameTable("the character at first", { window = { isOpen = false } }, saved.character)
end

-- A player who touches nothing keeps everything.

for name, change in pairs({
  ["open"] = function() end,
  ["closed"] = function(character) character.window.isOpen = false end,
  ["running"] = function(character) character.session.runningSince = 7 end,
  ["no session"] = function(character) character.session = nil end,
  ["nothing about the window"] = function(character) character.window = nil end,
}) do
  for _, arrival in ipairs({ "login", "reload" }) do
    local account = {
      history = {
        { startedAt = 1797854400, zone = "Felwood", character = "Anna", seconds = 3600, copper = 500000,
          isIncomplete = false },
        { startedAt = 1797854000, character = "Berta", seconds = 60.5, copper = 7, isIncomplete = true },
      },
    }
    local character = { session = newSession(), window = { isOpen = true, isSmall = true } }
    change(character)
    local saved = { account = account, character = character }
    local at = ("%s, %s"):format(name, arrival)

    local game = newGame(saved, arrival)
    game.options.show()
    for label in pairs(EXPLANATIONS) do game.pointAt(game.half(label)) end
    game.pointAt(nil)
    game.pressPage("Defaults")
    game.boxes.GOLDSTACKS_DEFAULTS.press("Cancel")
    game.options.close()
    local left = game.leave()
    -- What the login itself changes, such as pausing a session, is the same without the page.
    expectSameTable("saved without the page, " .. at, newGame(saved, arrival).leave(), left)
    expectSameTable("the account, " .. at, account, left.account)
    if name ~= "running" and name ~= "nothing about the window" then
      expectSameTable("the character, " .. at, character, left.character)
    end
  end
end

print("options_test: ok")
