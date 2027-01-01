-- Run from the repo root: luajit tests/loot_test.lua
-- Loads the files of GoldStacks.toc with stand-ins for the bags and the game's functions, loots coins and items in
-- whole sessions, opens the list of loot with the button of the tracker, also for saved sessions that a click in the
-- history has brought there, points, scrolls, drags, changes the settings, logs in and out, and looks at what the
-- window "Session Loot" shows, how large it is, where it stands, what moves in it while the player reads, and how much
-- work it does. The stand-ins stop the test at any global name they do not have.
-- The rules of a line are in tests/gold_session_test.lua, the way from a message to the amounts in
-- tests/tracker_test.lua, and the distances with real letters in tests/window_spacing_test.lua.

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

local TITLE = "Session Loot"
local NOTHING_YET = "Nothing looted yet."
local NO_SESSION = "No session / Press Start in the gold tracker." -- alone in the window, see standIns.readWords
-- The list button in the tracker, as game.button tells it, while the list shows what belongs to it, and otherwise
local PRESSED_IN, AT_REST = "Down, gold, moved by 1, framed", "Up, gold, moved by 0"
local NO_LIST = "There is no loot list for this session."
local DROPPED = "This loot list was deleted. Only your last 20 sessions keep theirs."
local CUT = "Only the last 1,000 are kept, but all loot counts."
local SECOND_MISSED = "Auction prices were off for some loot."
local NO_SECOND_PRICE = "Auction uses the vendor price for this item."
-- What pointing at the prices from TradeSkillMaster says, letter for letter, with the credit as its terms ask for it
local AUCTION_HINT = "Auction\nThe market value of your loot, before the auction house takes its cut. (gold)\n"
  .. "Soulbound and gray items, and items without an auction price, count at their vendor price. (gold)\n\n"
  .. "Pricing data from TradeSkillMaster (white)\ntradeskillmaster.com (white)"

local NOON = 1797854400 -- 21 December 2026, 12:00:00, in seconds since 1970
local DAY = 24 * 3600

-- What the game and TradeSkillMaster know of each item, by its number
local NONE, PICKED_UP, EQUIPPED, QUEST = 0, 1, 2, 4 -- how it binds
local ITEMS = {
  [2589] = { name = "Linen Cloth", quality = 1, price = 13, bind = NONE, market = 22 },
  [4306] = { name = "Silk Cloth", quality = 1, price = 150, bind = NONE, market = 285 },
  [2488] = { name = "Gladius", quality = 2, price = 10000, bind = EQUIPPED, market = 240000 },
  [6100] = { name = "Keeper's Blade", quality = 3, price = 6300, bind = PICKED_UP, market = 990000 },
  [5000] = { name = "Cracked Skull", quality = 0, price = 700, bind = NONE, market = 2000 },
  [7000] = { name = "Raptor Ear", quality = 1, price = 0, bind = QUEST },
  [8000] = { name = "Strange Dust", quality = 1, price = 0, bind = NONE, market = 3000 },
  [9000] = { name = "Odd Stone", quality = 1, price = 0, bind = NONE },
  [1100] = { name = "Cheap Gem", quality = 1, price = 800, bind = NONE, market = 500 },
}
local CLOTH, SILK, SWORD, BOUND, SKULL, EAR, DUST, STONE, GEM = 2589, 4306, 2488, 6100, 5000, 7000, 8000, 9000, 1100

local function expectEqual(name, actual, expected)
  assert(actual == expected, ("%s: expected %s, got %s"):format(name, tostring(expected), tostring(actual)))
end

-- What the game writes to the disk and reads again: other tables with the same values.
local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, member in pairs(value) do result[key] = copy(member) end
  return result
end

-- The part of a link that a line keeps. suffix: of an item "of the ...", none if left out
local function partOf(id, suffix, level)
  return ("item:%d:::::%s::%d:1491:::::::::"):format(id, suffix or "", level or 20)
end
local function linkOf(id, suffix, level)
  return ("|cnIQ1:|H%s|h[%s]|h|r"):format(partOf(id, suffix, level), ITEMS[id].name)
end

-- options, all of which may be missing:
--   saved: { account, character }, the two saved tables. arrival: "login", also if left out, or "reload"
--   hasTSM: whether TradeSkillMaster runs and has the prices from above, or "without prices" if it gets them only with
--     game.givePrices. isOff: true if the player has never switched the second value on. If left out, a character that
--     the test has not given has it on
--   has12Hours: whether the clock of the game has AM and PM. scale: the game's Text Size, 1 if left out
--   hasCoins: for a test that wants coins and not only letters. texts: texts of the client that differ
--   unloaded: { item numbers } that the client does not know yet
--   broken: a function of the addon that raises an error
local function newGame(options)
  options = options or {}
  local game = { sounds = {}, scale = options.scale or 1, isColorblind = false, asked = {}, widths = 0, errors = 0 }
  game.has24Hours, game.hasCoins = not options.has12Hours, options.hasCoins
  game.serverTime, game.unloaded = NOON, {}
  for _, id in ipairs(options.unloaded or {}) do game.unloaded[id] = true end
  local now, tickers, callbacks = 1000, {}, {}
  local function getTime() return now end
  local after, callBack = standIns.newAfter(getTime)
  -- What the game calls of the addon. With something broken, the client shows an error and goes on.
  local function call(func, ...)
    if not options.broken then return func(...) end
    local isWithoutError, message = pcall(func, ...)
    if not isWithoutError then
      assert(message:find("broken by the test", 1, true), message)
      game.errors = game.errors + 1
    end
  end

  -- Our own frames, with sizes, places and texts that can be measured

  local created, Own, createFrame = standIns.newFrames(game)
  local uiParent = createFrame()
  uiParent:SetSize(SCREEN_WIDTH, SCREEN_HEIGHT)
  local edgesOf = standIns.addPlaces(game, Own, uiParent)
  local getFontInfo, getLineHeight = standIns.addFonts(Own, FONT_HEIGHTS)
  standIns.addLetters(Own, getLineHeight, LETTER_WIDTH)
  local getTextWidth = Own.GetUnboundedStringWidthForText
  function Own:GetUnboundedStringWidthForText(text)
    game.widths = game.widths + 1
    return getTextWidth(self, standIns.dropCoins(text))
  end
  function Own:GetUnboundedStringWidth() return self:GetUnboundedStringWidthForText(self.text or "") end
  function Own:SetAtlas(atlas) self.atlas = atlas end
  function Own:SetAlpha(alpha) self.alpha = alpha end
  function Own:SetTextColor(...) self.textColor = table.concat({ ... }, " ") end
  function Own:SetBlendMode(mode) self.blendMode = mode end
  local setText = Own.SetText
  function Own:SetText(text)
    self.writes, game.writes = (self.writes or 0) + 1, (game.writes or 0) + 1
    setText(self, text)
  end
  function Own:Restart() self.restarts = (self.restarts or 0) + 1 end
  function Own:Stop() self.restarts = 0 end

  -- For point: the number of a line in sight, "list" for the list itself, whose empty part is below the last line, or
  -- an entry of the history for its row there
  local list
  standIns.addRowMouse(game, created, Own, edgesOf, uiParent, function(index)
    if type(index) == "table" then return assert(game.GoldStacksHistory.list:FindFrame(index), "not in sight") end
    return index == "list" and list or list.getRows()[index]
  end)

  -- Money looks like "3g 40s 15c", in colorblind mode like "3 gold 40 silver 15 copper".
  local function getMoneyString(copper, separatesThousands)
    local units = game.isColorblind and { " gold", " silver", " copper" } or game.hasCoins and standIns.COINS
      or { "g", "s", "c" }
    local gold, silver, rest = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if gold > 0 then
      local digits = ("%d"):format(gold)
      if separatesThousands then digits = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "") end
      table.insert(parts, digits .. units[1])
    end
    if silver > 0 then table.insert(parts, silver .. units[2]) end
    if rest > 0 or #parts == 0 then table.insert(parts, rest .. units[3]) end
    return table.concat(parts, " ")
  end

  -- An owner has one callback per event, so a second one ends the first.
  local function registerCallback(_, event, func, owner)
    callbacks[event] = callbacks[event] or {}
    callbacks[event][owner] = func
  end
  local triggerEvent = standIns.newTrigger(callbacks)
  local function newTicker(_, callback)
    local ticker = {}
    tickers[ticker] = callback
    function ticker.Cancel() tickers[ticker] = nil end
    return ticker
  end

  local function findItem(item)
    local id = tonumber(item:match("item:(%d+)"))
    return id, ITEMS[id]
  end
  -- Colors of the qualities, which the player can change
  game.colors = {}
  for quality = 0, 5 do game.colors[quality] = { r = quality, g = quality, b = quality } end

  local function doNothing() end
  local gold = { r = 1, g = 0.8, b = 0 }
  local tooltipGlobals, tooltip = standIns.newTooltip(gold)
  local tsmGlobals, tsm = standIns.newTSMGlobals()
  if options.hasTSM then
    tsm.run()
    -- It knows an item by its link.
    setmetatable(tsm.names, { __index = function(_, link) return "i:" .. findItem(link) end })
  end
  game.tsm = tsm
  function game.givePrices()
    for id, item in pairs(ITEMS) do tsm.prices["i:" .. id] = item.market end
  end
  if options.hasTSM == "without prices" then
    tsm.prices = {}
  elseif options.hasTSM then
    game.givePrices()
  end
  local slashCommands, specialFrames = {}, {}
  local globals = {
    ipairs = ipairs, pairs = pairs, next = next, type = type, tonumber = tonumber, table = table, math = math,
    CreateFrame = createFrame, UIParent = uiParent, UISpecialFrames = specialFrames, SlashCmdList = slashCommands,
    GetTime = getTime, GetServerTime = function() return game.serverTime end,
    GetCursorPosition = function() return 0, 0 end, IsMouseButtonDown = function() return false end,
    UnitName = function() return "Anna" end, GetRealZoneText = function() return "Westfall" end,
    C_Timer = { NewTicker = newTicker, After = function(seconds, callback)
      after(seconds, function() call(callback) end)
    end },
    ChatFrameUtil = { DisplaySystemMessageInPrimary = doNothing },
    PlaySound = function(sound) table.insert(game.sounds, sound) end,
    SOUNDKIT = strict("SOUNDKIT", {
      IG_MAINMENU_OPTION_CHECKBOX_ON = "on", IG_MAINMENU_OPTION_CHECKBOX_OFF = "off", IG_MAINMENU_QUIT = "quit",
      U_CHAT_SCROLL_BUTTON = "scroll",
    }),
    GetMoneyString = getMoneyString, HOURS_MINUTES_SECONDS = "%.2d:%.2d:%.2d",
    TextSizeManager = strict("TextSizeManager", { GetScale = function() return game.scale end }),
    GetFontInfo = getFontInfo,
    EventRegistry = { RegisterCallback = registerCallback, TriggerEvent = triggerEvent },
    CVarCallbackRegistry = { RegisterCallback = registerCallback },
    COPPER_PER_SILVER = 100, COPPER_PER_GOLD = 10000, NORMAL_FONT_COLOR = gold,
    START = "Start", RESET = "Reset", ITEMS = "Items", TOTAL = "Total", SELL_PRICE = "Sell Price",
    RETRIEVING_ITEM_INFO = "Retrieving item information", QUEUED_STATUS_SUSPENDED = "Paused",
    ContainerFrameCombinedBags = strict("bag window", { IsVisible = function() return false end }),
    NUM_CONTAINER_FRAMES = 0,
    Enum = strict("Enum", {
      ItemQuality = { Poor = 0, Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 },
      AddOnEnableState = { None = 0 },
      ItemBind = strict("Enum.ItemBind", { None = 0, OnAcquire = 1, OnEquip = 2, OnUse = 3, Quest = 4 }),
      StatusBarInterpolation = { ExponentialEaseOut = 1 },
    }),
    -- Both take a whole link or the part that a line keeps: Blizzard_APIDocumentationGenerated/ItemDocumentation.lua:
    -- 626-679. The first knows an item at once, the second only once the client has loaded it.
    C_Item = strict("C_Item", {
      GetItemInfoInstant = function(link)
        local id, item = findItem(link)
        if item then return id, "type", "subtype", "", "icon " .. id, 0, 0 end
      end,
      GetItemInfo = function(link)
        local id, item = findItem(link)
        game.asked[id or 0] = (game.asked[id or 0] or 0) + 1
        if game.onAsk then game.onAsk(id) end
        if item and not game.unloaded[id] then
          return standIns.tellItem(item.name, link, item.quality, item.price, item.bind)
        end
      end,
    }),
    ColorManager = { GetColorDataForItemQuality = function(quality) return game.colors[quality] end },
    NineSliceUtil = { UpdateCornerCropping = doNothing },
  }
  local historyGlobals, _, boxes = standIns.newHistoryGlobals(createFrame, game)
  for _, values in ipairs({
    historyGlobals, standIns.newOptionsGlobals(game, createFrame, uiParent), standIns.newGoldGlobals(),
    standIns.texts.English, tooltipGlobals, tsmGlobals, options.texts or {},
  }) do
    for name, value in pairs(values) do globals[name] = value end
  end
  globals.HOURS_ABBR, globals.MINUTES_ABBR = "%d Hr", "%d Min" -- as wide as in the game, without a grammar code
  game.box = boxes.GOLDSTACKS_DELETE_SESSION
  game.boxes = boxes

  -- Loading. The saved tables are there only when the files have run, and nothing may ask for them before.

  local writable = standIns.newWritable(toc)
  standIns.addMinimap(game, globals, writable, created, uiParent)
  local environment = strict("_G", globals, writable)
  globals._G = environment
  local ns = {}
  standIns.loadFiles(game, toc, environment, ns)
  local readLine = ns.readLine
  function ns.readLine(text)
    game.reads = (game.reads or 0) + 1
    return readLine(text)
  end
  if options.broken then
    assert(ns[options.broken], "there is no function " .. options.broken)
    ns[options.broken] = function() error("broken by the test") end
  end

  function game.fire(event, ...)
    for index = 1, #created do
      local frame = created[index]
      if frame.events[event] then call(frame.scripts.OnEvent, frame, event, ...) end
    end
  end

  writable.GoldStacksDB, writable.GoldStacksCharacterDB = true, true
  local saved = options.saved or {}
  globals.GoldStacksDB = copy(saved.account)
  globals.GoldStacksCharacterDB = copy(saved.character)
    or { window = { isOpen = true }, trackerTSM = not options.isOff or nil }
  local arrival = options.arrival or "login"
  game.fire("ADDON_LOADED", "GoldStacks")
  game.fire("PLAYER_ENTERING_WORLD", arrival == "login", arrival == "reload")

  -- Logout or reload. Returns what the game has saved.
  function game.leave()
    game.fire("PLAYER_LEAVING_WORLD")
    game.fire("PLAYER_LOGOUT")
    return { account = copy(globals.GoldStacksDB), character = copy(globals.GoldStacksCharacterDB) }
  end
  standIns.addClearing(game, created, game.GoldStacksHistory, game.boxes)
  -- The tables themselves
  function game.session() return globals.GoldStacksCharacterDB.session end
  function game.entry(place) return globals.GoldStacksDB.history[place] end
  function game.history() return globals.GoldStacksDB.history end
  function game.account() return globals.GoldStacksDB end

  -- Time and loot

  function game.pass(seconds)
    now, game.serverTime = now + seconds, game.serverTime + seconds
    callBack()
    for _, callback in pairs(copy(tickers)) do call(callback) end
  end
  game.nextTimers = callBack
  -- Into a dungeon, with the events in the order of the client
  function game.enter(name)
    game.fire("PLAYER_LEAVING_WORLD")
    game.instance = { name, "party" }
    game.fire("PLAYER_ENTERING_WORLD", false, false)
    game.fire("ZONE_CHANGED_NEW_AREA")
  end
  local function formatCoins(copper)
    local parts = {}
    for _, coin in ipairs({ { 10000, "%d Gold", 1e9 }, { 100, "%d Silver", 100 }, { 1, "%d Copper", 100 } }) do
      local count = math.floor(copper / coin[1]) % coin[3]
      if count > 0 then table.insert(parts, coin[2]:format(count)) end
    end
    return table.concat(parts, ", ")
  end
  function game.lootCoins(copper) game.fire("CHAT_MSG_MONEY", "You loot " .. formatCoins(copper)) end
  function game.shareCoins(copper)
    game.fire("CHAT_MSG_MONEY", "Your share of the loot is " .. formatCoins(copper) .. ".")
  end
  function game.loot(id, count, suffix, level)
    game.fire("CHAT_MSG_LOOT", "You receive loot: " .. linkOf(id, suffix, level) .. (count and "x" .. count or ""))
  end
  -- The client has loaded the item, which it reports before the next frame.
  function game.arrive(id)
    game.unloaded[id] = nil
    game.fire("GET_ITEM_INFO_RECEIVED", id, true)
    callBack()
  end

  -- The player

  local window, tracker, history = game.GoldStacksLoot, game.GoldStacksTracker, game.GoldStacksHistory
  local function find(what, accepts)
    local found = {}
    for _, object in ipairs(created) do
      if accepts(object) then table.insert(found, object) end
    end
    return assert(found[1], "there is no " .. what), found
  end
  local function textsIn(font)
    local _, texts = find(font, function(object) return object.parent == window.content and object.font == font end)
    return texts
  end
  list = window.list
  local zone, vendorHead = unpack(textsIn("GoldStacksFontNormal"))
  local secondHead = find("head of the second values", function(object)
    return object.font == "GoldStacksFontNormal" and object.text == "Auction" and object.parent ~= window.secondLine
      and object.parent.parent == window.content
  end)
  local sentence = textsIn("GoldStacksFontHighlight")[1]
  local started, note = unpack(textsIn("GoldStacksFontHighlightSmall"))
  local facts = find("facts", function(object) return object.day and object.parent == window.content end)
  local listButton = find("list button", function(object)
    return object.frameType == "Button" and object.width == 20 and object.parent.parent == tracker.body
  end)
  local newButton = find('"3 new"', function(object)
    return object.frameType == "Button" and object.parent == window.content
  end)

  local function click(button, isClickFirst)
    assert(button:IsVisible() and not button.isDisabled, "the button cannot be pressed")
    if button.scripts.OnMouseDown then button.scripts.OnMouseDown(button, "LeftButton") end
    if isClickFirst then call(button.scripts.OnClick, button, "LeftButton", false) end
    if button.scripts.OnMouseUp then button.scripts.OnMouseUp(button, "LeftButton") end
    if not isClickFirst then call(button.scripts.OnClick, button, "LeftButton", false) end
  end
  function game.press(word)
    click(find("button " .. word, function(object)
      return object.template == "UIPanelButtonTemplate" and object.text == word
    end))
  end
  -- In which order the game calls mouse-up and click is not confirmed, so the button has to be right in both.
  function game.clickList(isClickFirst) click(listButton, isClickFirst) end
  function game.holdList(isHeld) -- the mouse button goes down or up over it, without a click
    listButton.scripts[isHeld and "OnMouseDown" or "OnMouseUp"](listButton, "LeftButton")
  end
  local moveMouse = standIns.newMouse()
  function game.pointAtList(isPointed) moveMouse(isPointed and listButton or nil) end
  -- "3 new" above the list. Before the mouse is on it, it has left the list.
  function game.pointAtNew(isPointed)
    if isPointed then game.pointAway() end
    moveMouse(isPointed and newButton or nil)
  end
  function game.holdNew(isHeld) newButton.scripts[isHeld and "OnMouseDown" or "OnMouseUp"](newButton, "LeftButton") end
  function game.clickNew() click(newButton) end
  -- A saved session in the gold history. place: in the saved list. Call openHistory before.
  function game.scrollToSaved(place) history.list:ScrollToElementData(game.entry(place)) end
  function game.clickSaved(place) -- a click on its row, which shows it in the tracker or leads back from there
    game.scrollToSaved(place)
    game.point(game.entry(place))
    game.click()
  end
  -- What the player does to read its loot: the tracker has to show it, and there is the button. An open list goes along
  -- by itself.
  function game.openSaved(place)
    if not ns.isSavedShown(game.entry(place)) then game.clickSaved(place) end
    if not ns.isLootOpen(game.entry(place)) then game.clickList() end
  end
  function game.askToDeleteSaved(place) -- a click on its X
    game.scrollToSaved(place)
    game.askToDelete(game.entry(place))
  end
  -- The zones of the rows there that have a strip
  function game.litSaved()
    local lit = {}
    for _, row in ipairs(history.list.getRows()) do
      if row.strip:IsVisible() then table.insert(lit, row.zone.text) end
    end
    return table.concat(lit, ", ")
  end
  function game.openHistory() ns.toggleHistory(tracker) end
  -- Points at the first piece of the bar in the tracker until its list is there. Returns that list.
  function game.openPiece()
    local area = find("piece of the bar", function(object)
      return object.parent == tracker.barBox and rawget(object, "takesMouse") and object:IsVisible()
    end)
    area.scripts.OnEnter(area)
    game.pass(1) -- the clock of the server knows only full seconds
    return find("list at the bar", function(object)
      return object.template == "TooltipBackdropTemplate" and object.parent == tracker and object:IsVisible()
    end)
  end
  function game.closeWithX() click(window.closeButton) end
  function game.escape()
    if game.box.escape() then return end
    for _, name in ipairs(specialFrames) do game[name]:Hide() end
  end
  function game.type(text) slashCommands.GOLDSTACKS(text) end
  function game.switchTSM(isOn) ns.switchTrackerTSM(isOn) end -- what the options page does
  function game.isTSMOn() return ns.isTrackerTSMOn() end
  function game.resetPlaces() ns.resetPlaces() end
  function game.hasMovedWindow() return ns.hasMovedWindow() end
  function game.isLootOpen(place) return ns.isLootOpen(game.entry(place)) end
  game.getEndedEntry = ns.getEndedEntry
  game.money = getMoneyString
  function game.showInterface(isShown)
    uiParent:SetShown(isShown)
    if isShown then game.escape() end
  end
  function game.openPlain(...) return standIns.openPlain(ns, ...) end
  -- left, top: from the upper left corner of the screen
  function game.drag(dragged, left, top)
    dragged.scripts.OnDragStart(dragged, dragged.dragButton)
    assert(dragged.isMoving and dragged.dragButton == "LeftButton", "the window does not follow the mouse")
    dragged.points = { TOPLEFT = {
      relativeTo = uiParent, relativePoint = "BOTTOMLEFT", x = left, y = uiParent.height - top,
    } }
    dragged.scripts.OnDragStop(dragged)
  end
  -- setting: "scale", "isColorblind" or "has24Hours"
  function game.set(setting, value)
    game[setting] = value
    triggerEvent(nil, ({
      scale = "TextSizeManager.OnTextScaleUpdated", isColorblind = "colorblindMode",
      has24Hours = "timeMgrUseMilitaryTime",
    })[setting])
  end
  function game.choose(textSize) -- what the options page does with the Text Size of our windows
    globals.GoldStacksDB.textSize = textSize
    ns.applyTextSize()
  end
  function game.changeColor(quality, value)
    game.colors[quality] = { r = value, g = value, b = value }
    triggerEvent(nil, "ColorManager.OnColorDataUpdated")
  end
  game.scroll, game.takeTooltip, game.updateTooltip = list.scroll, tooltip.take, tooltip.update
  function game.countTooltips() return tooltip.takenCount end
  function game.tooltip() return (tooltip.read():gsub("^ANCHOR_RIGHT ", "")) end

  -- The mouse at a place outside of the lines, where whatever lies on top hears of it. what: "word" or "sum" of the
  -- line below the number, "line" for its middle, "head" or "vendor head". right, down: from the middle of that.
  -- Nothing: away from all
  local pointer = standIns.newPointer(created, edgesOf, moveMouse)
  function game.moveTo(what, right, down)
    if not what then return pointer.leave() end
    pointer.move(({ word = window.secondLine.name, sum = window.secondLine.sum, line = window.secondLine,
      head = secondHead, ["vendor head"] = vendorHead })[what], right, down)
  end
  -- To where the line below the number or the second head would be, also while it is not there
  function game.moveToRoomOf(what)
    local left, right, top, bottom = edgesOf(what == "line" and window.secondLine or secondHead)
    pointer.move(window, (left + right - window:GetLeft() - window:GetRight()) / 2,
      (window:GetTop() + window:GetBottom() - top - bottom) / 2)
  end
  game.nextMouse = pointer.nextFrame -- what the mouse is on by now hears of it
  -- Whether a click or a drag where the mouse is goes to the window itself
  function game.reachesWindow() return pointer.find(true) == window end
  -- The strips in sight outside of the list and its lines: left, top, width and height of each, from the upper left
  -- corner of the content. The letters on one have to lie above it.
  function game.strips()
    local strips = {}
    for _, object in ipairs(created) do
      if object.alpha == 0.2 and object.covers and object:IsVisible() and object.parent.parent == window.content then
        local left, right, top, bottom = edgesOf(object)
        table.insert(strips, ("%g %g %g %g"):format(left - window:GetLeft() - 18, window:GetTop() - top, right - left,
          top - bottom))
        for _, text in ipairs({ window.secondLine.name, window.secondLine.sum, secondHead }) do
          local textLeft, textRight, textTop, textBottom = edgesOf(text)
          if text:IsVisible() and textLeft < right and textRight > left and textBottom < top and textTop > bottom then
            assert(text.parent:GetFrameLevel() > object:GetFrameLevel(), "the strip can hide " .. text.text)
          end
        end
      end
    end
    return table.concat(strips, ", ")
  end
  function game.sizeTooltip(width, height) tooltip.width, tooltip.height = width, height end
  -- Whether the player sees all of the tooltip and all of the window: "beside", or "over" if it covers a part. Stops
  -- the test if a part of it is not on the screen.
  function game.lookAtTooltip()
    local left, right, top, bottom = tooltip.see(edgesOf, uiParent)
    assert(left >= 0 and bottom >= 0 and right <= SCREEN_WIDTH and top <= SCREEN_HEIGHT - 25,
      "a part of the tooltip is not on the screen")
    local ownLeft, ownRight, ownTop, ownBottom = edgesOf(window)
    return left < ownRight and right > ownLeft and bottom < ownTop and top > ownBottom and "over" or "beside"
  end

  -- What the windows show

  function game.isOpen() return window:IsVisible() end
  function game.takeSounds()
    local sounds = table.concat(game.sounds, " ")
    for index = #game.sounds, 1, -1 do game.sounds[index] = nil end
    return sounds
  end
  -- The line below the number, "" without it
  local function readSecondLine(of)
    return of.secondLine:IsVisible() and of.secondLine.name.text .. " " .. of.secondLine.sum.text or ""
  end

  -- The number, the line "Auction", then what stands in the two lines below, and last whether the sums are pale and
  -- whether there is no light. Without a session only the words: then nothing else is in the window.
  function game.top()
    expectEqual("the title", window.title.text, TITLE)
    local words = standIns.readWords(window)
    for _, line in ipairs({ window.upperLine, window.lowerLine }) do
      expectEqual("a thin line", line:IsVisible(), not words)
    end
    if words then
      for _, object in ipairs({ window.secondLine, facts, vendorHead, secondHead, newButton, window.light }) do
        assert(not object:IsVisible(), "something stands beside the words")
      end
      expectEqual("the texts beside the words", zone.text .. started.text .. sentence.text .. note.text, "")
      expectEqual("the lines beside the words", #list.getRows(), 0)
      return words
    end
    local parts = { window.number.text }
    if window.secondLine:IsVisible() then table.insert(parts, readSecondLine(window)) end
    table.insert(parts, standIns.readZone(zone, created).words)
    if facts:IsVisible() then
      expectEqual("the sign and its word", facts.sign:IsVisible(), facts.word:IsVisible())
      expectEqual("a second text in the line with the facts", started.text, "")
      table.insert(parts, table.concat({
        facts.day.text, facts.length.text, facts.character.text, facts.word:IsVisible() and facts.word.text or nil,
      }, " "))
    else
      table.insert(parts, started.text)
    end
    local alpha = window.number.alpha
    if window.secondLine:IsVisible() then
      expectEqual("both sums on top are equally bright", window.secondLine.sum.alpha, alpha)
    end
    if alpha ~= 1 then
      expectEqual("how pale the sums are", alpha, 0.65)
      table.insert(parts, "pale")
    end
    if not window.light:IsVisible() then table.insert(parts, "no light") end
    return table.concat(parts, " | ")
  end

  -- A word that stands for something that is loading is pale, and nothing else.
  local function readPale(text)
    expectEqual("how pale it is: " .. text.text, text.alpha, text.text == "Loading..." and 0.65 or 1)
    return standIns.readCut(text)
  end
  function game.row(index)
    local row = list.getRows()[index]
    assert(row and row:IsVisible(), "there is no line " .. index)
    assert(not row.takesClicks and row.takesMouse, "the window cannot be dragged by this line, or it has no mouse")
    if row.element.day then
      assert(not row.parts:IsVisible(), "something beside a day")
      return row.day.text
    end
    expectEqual("a day in a line", row.day.text, "")
    local parts = {
      row.time.text .. " " .. readPale(row.name) .. (row.count.text ~= "" and " " .. row.count.text or ""),
      readPale(row.vendor),
    }
    if row.second:IsVisible() then table.insert(parts, readPale(row.second)) end
    return table.concat(parts, " | ")
  end
  -- first, last: which of the rows in sight, all if left out
  function game.rows(first, last)
    local rows = {}
    for index = first or 1, math.min(last or 11, #list.getRows()) do table.insert(rows, game.row(index)) end
    return table.concat(rows, "\n")
  end
  function game.countRows() return #list.getRows() end
  -- Of a line: its picture, the color of its frame and that of its name
  function game.look(index)
    local row = list.getRows()[index]
    local words = { ["1 0.8 0"] = "gold", ["1 1 1"] = "white", ["0.7 0.7 0.7"] = "gray" }
    return ("%s, %s, %s"):format(row.icon.file, words[row.border.tint] or row.border.tint,
      words[row.name.textColor] or row.name.textColor)
  end
  -- The lines with a strip: their names
  function game.lit()
    local lit = {}
    for _, row in ipairs(list.getRows()) do
      if row.strip:IsVisible() then
        expectEqual("brightness of the strip", row.strip.alpha, 0.2)
        table.insert(lit, row.name.text)
      end
    end
    return table.concat(lit, ", ")
  end
  function game.heads()
    local heads = {}
    for _, head in ipairs({ vendorHead, secondHead }) do
      if head:IsVisible() then table.insert(heads, head.text) end
    end
    return table.concat(heads, " | ")
  end
  function game.sentence() return sentence.text end
  function game.note() return note.text end
  -- How often the rows were drawn since the last time, and how many widths were asked for
  local drawnBefore = 0
  function game.takeWork()
    local drawn, widths = 0, game.widths
    for _, object in ipairs(created) do
      if rawget(object, "parts") and rawget(object, "day") then drawn = drawn + object.day.writes end
    end
    local result = drawn - drawnBefore
    drawnBefore, game.widths = drawn, 0
    return result, widths
  end
  function game.countObjects() return #created end

  -- What "3 new" says, "" without it
  function game.new() return newButton:IsVisible() and newButton.label.text or "" end
  -- Its arrow, the color of its text and whether it has a strip
  function game.newLook()
    local strip = newButton.strip
    if strip.shown then expectEqual("brightness of the strip", strip.alpha, 0.2) end
    local color = ({ ["1 0.8 0"] = "gold", ["1 1 1"] = "white" })[newButton.label.textColor]
    return ("%s, %s%s"):format(newButton.arrow.atlas, color, strip.shown and ", strip" or "")
  end
  -- The lines that have lit up since the last time: their numbers from the top down. Each only once
  function game.flashes()
    local flashes = {}
    for index, row in ipairs(list.getRows()) do
      local restarts = row.flash.restarts or 0
      row.flash.restarts = 0
      if restarts > 0 then
        assert(row.line, "a day lights up")
        table.insert(flashes, restarts == 1 and index or index .. " again")
      end
    end
    return table.concat(flashes, " ")
  end
  -- Of "3 new", its arrow and its text: left, top, width and height from the upper left corner of the content in the
  -- window, and how high it is to click
  function game.newPlace()
    local places = {}
    for index, object in ipairs({ newButton, newButton.arrow, newButton.label }) do
      local left, right, top, bottom = edgesOf(object)
      places[index] = ("%g %g %g %g"):format(left - window:GetLeft() - 18, window:GetTop() - top, right - left,
        top - bottom)
    end
    local insets = newButton.insets
    expectEqual("what of its width takes no click", insets[1] + insets[2], 0)
    return ("%s, arrow %s, text %s, click %g"):format(places[1], places[2], places[3],
      newButton.height - insets[3] - insets[4])
  end
  function game.isAtTop() return list.IsAtBegin() end
  -- What the client itself has done since the last time because lines came in or went: how often it has gone over all
  -- elements of the list, and how many questions about their templates it has asked
  function game.takeClientWork()
    local looked, asked, count = list.takeCost()
    return count > 0 and looked / count or 0, asked
  end
  function game.clickLoot() ns.toggleLoot(tracker) end -- as the list button, also while the tracker is closed
  -- The lines in sight as they are now: [element] = { its row, how often its texts were written, where it stands }
  function game.lines()
    local lines = {}
    for _, row in ipairs(list.getRows()) do
      local writes = row.day.writes
      for _, text in ipairs({ row.time, row.name, row.count, row.vendor, row.second }) do
        writes = writes + (text.writes or 0)
      end
      lines[row.element] = { row = row, writes = writes, top = row:GetTop() }
    end
    return lines
  end
  -- before: from game.lines. Returns how many of the lines that are in sight now and were there before have the same
  -- frame and were not drawn, and how far they have moved down. Each other one stops the test. mayChange: the number
  -- of a line that may have been drawn meanwhile, nil for none
  function game.countKept(before, mayChange)
    local count, moved = 0, nil
    for index, row in ipairs(list.getRows()) do
      local was, is = before[row.element], game.lines()[row.element]
      if was and index ~= mayChange then
        expectEqual("the frame of line " .. index, is.row, was.row)
        expectEqual("how often line " .. index .. " was drawn", is.writes, was.writes)
        expectEqual("how far line " .. index .. " has moved", was.top - is.top, moved or was.top - is.top)
        count, moved = count + 1, was.top - is.top
      end
    end
    return count .. " moved by " .. (moved or 0)
  end
  -- Whether the addon waits for items at this moment
  function game.listensToItems()
    for _, frame in ipairs(created) do
      if frame.events.GET_ITEM_INFO_RECEIVED then return true end
    end
    return false
  end

  -- The tracker: number, the line "Auction", Coins, Items, Total, the note, then "pale" if they are. With a saved
  -- session the character stands in place of the note.
  local ofSaved = standIns.findSaved(created, tracker)
  function game.readTracker()
    local isSaved = ofSaved.frame:IsVisible()
    local number = isSaved and ofSaved.number.text .. " per hour" or standIns.readWords(tracker) or tracker.number.text
    local parts = { number, readSecondLine(tracker) }
    for _, object in ipairs(created) do
      if rawget(object, "columns") and object.parent == tracker.body and object:IsShown() then
        table.insert(parts, object.gold.text .. object.silver.text .. object.copper.text)
      end
    end
    table.insert(parts, isSaved and ofSaved.facts.character.text or tracker.note.text)
    return table.concat(parts, " | ")
  end
  local function isMark(object) -- one of the lines and dots of the picture on the list button
    return object.color and object.parent and rawget(object.parent, "parent") == listButton
  end
  -- The list button: its art, whether the gold frame lies around it, how far its picture has moved and in which color
  function game.button()
    local art, frame, light, marks
    for _, object in ipairs(created) do
      local word = object.parent == listButton and (object.file or ""):match("UI%-Panel%-Button%-(%a+)$")
      if word == "Highlight" then
        light = object
      elseif word then
        assert(not art or art == word, "the pieces of the button differ")
        art = word
      elseif object.parent == listButton and (object.file or ""):find("CheckButtonHilight", 1, true) then
        frame = object
      elseif isMark(object) then
        marks = marks or {}
        table.insert(marks, object)
      end
    end
    expectEqual("the light over the button", light.blendMode .. " " .. tostring(light.covers == listButton), "ADD true")
    expectEqual("marks in the picture", #marks, 6)
    for _, mark in ipairs(marks) do expectEqual("the color of a mark", mark.color, marks[1].color) end
    local color = ({ ["1 0.8 0"] = "gold", ["1 1 1"] = "white" })[marks[1].color]
    local moved = marks[1]:GetLeft() - listButton:GetLeft() - 4
    expectEqual("how far down the picture is", listButton:GetTop() - marks[1]:GetTop() - 5, moved)
    return ("%s, %s, moved by %g%s"):format(art, color, moved, frame:IsShown() and ", framed" or "")
  end

  function game.size() return window.width .. " " .. window.height end
  -- The edges, counted from the upper left corner of the screen. frame: the list if left out
  function game.place(frame)
    local left, right, top, bottom = edgesOf(frame or window)
    return ("%g to %g, %g to %g"):format(left, right, uiParent.height - top, uiParent.height - bottom)
  end
  -- Of a part: left, top, width and height from the upper left corner of the content in the window
  local function measure(object)
    local left, right, top, bottom = edgesOf(object)
    return ("%g %g %g %g"):format(left - window:GetLeft() - 18, window:GetTop() - top, right - left, top - bottom)
  end
  -- Light, number, line "Auction", zone, facts or start, both heads, upper line, list, scroll bar, lower line, note
  function game.layout()
    local parts = {}
    for _, object in ipairs({
      window.light, window.number, window.secondLine, zone, facts:IsVisible() and facts or started, vendorHead,
      secondHead, window.upperLine, list, window.scrollBar, window.lowerLine, note,
    }) do
      if object:IsVisible() then table.insert(parts, measure(object)) end
    end
    return table.concat(parts, ", ")
  end
  -- Of a line: time, icon, name, count, and where both values end
  function game.rowLayout(index)
    local row = list.getRows()[index]
    local parts = {}
    for _, object in ipairs({ row.time, row.icon, row.name, row.count }) do table.insert(parts, measure(object)) end
    for _, value in ipairs({ row.vendor, row.second }) do
      if value:IsVisible() then
        local _, right = edgesOf(value)
        table.insert(parts, ("%g"):format(right - window:GetLeft() - 18))
      end
    end
    return table.concat(parts, ", ")
  end
  function game.partOfButton() -- left, top, width and height of the button and of its marks, from its place in Total
    local parts = {}
    local cornerLeft, cornerTop = listButton:GetLeft(), listButton:GetTop()
    for _, object in ipairs(created) do
      if isMark(object) then
        table.insert(parts, ("%g %g %g %g"):format(object:GetLeft() - cornerLeft, cornerTop - object:GetTop(),
          object.width, object.height))
      end
    end
    local icon = listButton.parent.icon
    return ("%g %g %g %g in %g %g, hit %s: %s"):format(cornerLeft - icon:GetLeft(), icon:GetTop() - cornerTop,
      listButton.width, listButton.height, icon.width, icon.height, table.concat(listButton.insets, " "),
      table.concat(parts, ", "))
  end

  -- Nothing in the lines runs into its neighbour or leaves its place, and only names are cut. With hasCoins as the
  -- player sees the sums.
  function game.expectFit(name)
    local size = game.scale
    local function see(value)
      if not game.hasCoins then return edgesOf(value) end
      return standIns.seeSum(value, edgesOf, getLineHeight)
    end
    local innerLeft, innerRight = window:GetLeft() + 18, window:GetRight() - 30
    for index, row in ipairs(list.getRows()) do
      if not row.element.day then
        local at = ("%s, line %d: %s"):format(name, index, game.row(index))
        local function expectGap(what, from, to, least)
          assert(to - from >= least - 1e-6, ("%s, %s: %g instead of %g"):format(at, what, to - from, least))
        end
        expectGap("start", innerLeft, row.time:GetLeft(), 0)
        expectGap("time and icon", row.time:GetRight(), row.icon:GetLeft(), 10)
        expectGap("icon and name", row.icon:GetRight(), row.name:GetLeft(), 6)
        local right = row.name:GetRight()
        assert(row.name:GetUnboundedStringWidthForText(standIns.readCut(row.name)) <= row.name.width + 1e-6,
          at .. ": the name is wider than its place")
        if row.count.text ~= "" then
          expectGap("name and count", right, row.count:GetLeft(), 4 * size)
          right = row.count:GetRight()
        end
        assert(right - row.name:GetLeft() <= 190 * (1 + (size - 1) / 2) + 1, at .. ": the name is too wide")
        local vendorLeft, vendorRight = see(row.vendor)
        expectGap("name and first value", right, vendorLeft, 12)
        if row.second:IsVisible() then
          local secondLeft
          secondLeft, right = see(row.second)
          expectGap("both values", vendorRight, secondLeft, 16)
        else
          right = vendorRight
        end
        expectEqual(at .. ", the end", ("%.3f"):format(math.abs(right - innerRight)), "0.000")
      end
    end
    for what, text in pairs({ note = note, sentence = sentence, start = started, ["first line"] = window.words.first,
      ["line below it"] = window.words.sentence }) do
      if text.points then -- the words have a place only once they were needed
        expectEqual(("%s, middle of the %s"):format(name, what),
          ("%.3f"):format(math.abs(text:GetLeft() + text:GetRight() - innerLeft - innerRight - 18)), "0.000")
        assert(text:GetLeft() >= innerLeft and text:GetRight() <= innerRight + 18,
          name .. ": " .. what .. " is cut off")
      end
    end
  end
  return game
end

-- A game with a running session and the list open beside the tracker
local function open(options)
  local game = newGame(options)
  game.press("Start")
  game.clickList()
  return game
end

-- "One body" and what else there is to see

do
  local game = open()
  game.pass(5)
  game.lootCoins(214)
  game.loot(SILK, 2)
  game.loot(SWORD)
  expectEqual("one body", game.rows(),
    "12:00:05 Gladius | 1g\n12:00:05 Silk Cloth x2 | 3s\n12:00:05 Coins | 2s 14c")
  expectEqual("one column, its head", game.heads(), "Sell Price")
  expectEqual("the top", game.top(), "1g 5s 14c | Running | Started 12/21/26, 12:00:00")
  expectEqual("no sentence", game.sentence(), "")
  expectEqual("no note", game.note(), "")
  expectEqual("the look of an item", game.look(1), "icon 2488, 2 2 2, 2 2 2")
  expectEqual("the look of coins", game.look(3), "Interface\\Icons\\inv_misc_coin_01, gold, gold")
  game.expectFit("one body")

  game.pass(1)
  game.loot(SILK, 3)
  expectEqual("the same item twice", game.rows(1, 3),
    "12:00:06 Silk Cloth x3 | 4s 50c\n12:00:05 Gladius | 1g\n12:00:05 Silk Cloth x2 | 3s")
  game.fire("CHAT_MSG_LOOT", "Berta receives loot: " .. linkOf(SWORD) .. ".")
  game.shareCoins(200)
  expectEqual("share of a group", game.rows(1, 2), "12:00:06 Coins, your share | 2s\n12:00:06 Silk Cloth x3 | 4s 50c")
  expectEqual("the look of a share", game.look(1), "Interface\\Icons\\inv_misc_coin_01, gold, gold")
  game.loot(EAR)
  expectEqual("no vendor price", game.row(1), "12:00:06 Raptor Ear | No sell price")
  game.loot(EAR, 4)
  expectEqual("no vendor price, several", game.row(1), "12:00:06 Raptor Ear x4 | No sell price")

  -- "Not counted"
  local rows = game.rows()
  game.fire("CHAT_MSG_LOOT", "You receive item: " .. linkOf(SWORD))
  game.press("Pause")
  game.loot(SWORD)
  game.lootCoins(500)
  expectEqual("what is not counted has no line", game.rows(), rows)
end

-- Sizes and places, written out by hand. All sizes at the top follow from the heights 8, 26, 16 + 4 with the second
-- value, 16, 14, 8, 18, 8, 240, 8, 2 and 10. With the letters of this test the time is 8 x 5 = 40 wide, with AM and PM
-- 55, "88g 88s 88c" 77, and a note of 56 letters 280. So a row has 40 + 10 + 20 + 6 + 190 + 12 + 77 = 355, and with the
-- second value 16 + 77 more.

local WIDTH, WIDER_TIME, SECOND_COLUMN = 48 + 355, 15, 93
local HEIGHT, SECOND_LINE = 392, 20
-- At 200% times and values are twice as wide, and the name has 285: 80 + 10 + 20 + 6 + 285 + 12 + 154 = 567, which is
-- more than the longest note has, and 16 + 154 more with the second value.
local WIDTH_AT_200, WIDTH_AT_200_WITH_TSM = 48 + 567, 48 + 567 + 170
local HEIGHT_AT_200, SECOND_LINE_AT_200 = 578, 34

local function playSome(game)
  game.pass(5)
  game.lootCoins(888888)
  game.loot(SILK, 2)
end
for _, hasTSM in ipairs({ false, true }) do
  local at = hasTSM and " with TSM" or ""
  local extra = hasTSM and SECOND_COLUMN or 0
  local height = HEIGHT + (hasTSM and SECOND_LINE or 0)
  local game = open({ hasTSM = hasTSM })
  expectEqual("size without a line" .. at, game.size(), WIDTH + extra .. " " .. height)
  playSome(game)
  expectEqual("size" .. at, game.size(), WIDTH + extra .. " " .. height)
  if hasTSM then
    expectEqual("places at the top" .. at, game.layout(),
      "0 25 466 82, 167 29 132 24, 170.5 54 125 16, 212 76 42 12, 168 92 130 10, 325 116 30 10, 413 116 35 10, "
      .. "0 130 466 8, -6 138 460 240, 458 138 0 240, 0 378 466 8, 233 388 0 10")
    expectEqual("places in a line" .. at, game.rowLayout(1),
      "0 145 40 10, 50 140 20 20, 76 144 60 12, 140 144 12 12, 355, 448")
  else
    expectEqual("places at the top" .. at, game.layout(),
      "0 25 373 62, 120.5 29 132 24, 165.5 56 42 12, 121.5 72 130 10, 305 96 50 10, 0 110 373 8, -6 118 367 240, "
      .. "365 118 0 240, 0 358 373 8, 186.5 368 0 10")
    expectEqual("places in a line" .. at, game.rowLayout(1),
      "0 125 40 10, 50 120 20 20, 76 124 60 12, 140 124 12 12, 355")
  end
  game.set("has24Hours", false)
  expectEqual("size with 12 hours" .. at, game.size(), WIDTH + extra + WIDER_TIME .. " " .. height)
  game.expectFit("12 hours" .. at)
  game.set("has24Hours", true)
  expectEqual("size with 24 hours again" .. at, game.size(), WIDTH + extra .. " " .. height)
  game.set("scale", 2)
  expectEqual("size at 200%" .. at, game.size(), hasTSM
    and WIDTH_AT_200_WITH_TSM .. " " .. HEIGHT_AT_200 + SECOND_LINE_AT_200 or WIDTH_AT_200 .. " " .. HEIGHT_AT_200)
  game.expectFit("200%" .. at)
  game.set("scale", 1.1) -- a row of 23.4 is 24 high, so the list has no fractions
  expectEqual("height of the list at 110%" .. at, game.layout():match("%-6 %S+ %S+ (%d+),"), "240")
  game.expectFit("110%" .. at)
  game.set("scale", 1)
  expectEqual("size at 100% again" .. at, game.size(), WIDTH + extra .. " " .. height)
end

-- A name and a value of each length: names get cut, and nothing else does.
do
  local lengths = {}
  for length = 1, 40 do
    ITEMS[length] = { name = ("Abcdefghi "):rep(4):sub(1, length), quality = 1, price = 7 * 10 ^ (length % 9), bind = 0,
      market = length % 5 > 0 and 3 * 10 ^ (length % 10) or nil }
    lengths[length] = length
  end
  for _, hasTSM in ipairs({ false, true }) do
    local game = open({ hasTSM = hasTSM, hasCoins = true })
    for length in ipairs(lengths) do game.loot(length, length % 4 > 0 and 10 ^ (length % 4 - 1) or nil) end
    for _, isColorblind in ipairs({ false, true }) do
      game.set("isColorblind", isColorblind)
      for _, scale in ipairs({ 1, 1.1, 2 }) do
        game.set("scale", scale)
        for step = 0, 30, 10 do
          game.expectFit(("names and values, %g, scrolled by %d"):format(scale, step))
          game.scroll(10)
        end
      end
    end
  end
  for length in ipairs(lengths) do ITEMS[length] = nil end
end

-- A name has 190 with its count, that is 31 letters of 6. "x12" takes 18 and the gap 4, so 168 are left, 28 letters.
do
  ITEMS[10] = { name = "Pattern: Extremely Long Shadoweave Gloves", quality = 2, price = 1000, bind = NONE }
  ITEMS[11] = { name = "Knight's Breastplate of the Owl", quality = 2, price = 1000, bind = NONE }
  local game = open()
  game.loot(10, 12)
  game.loot(10)
  game.loot(11)
  expectEqual("long names", game.rows(), "12:00:00 Knight's Breastplate of the Owl | 10s\n"
    .. "12:00:00 Pattern: Extremely Long Shad... | 10s\n12:00:00 Pattern: Extremely Long S... x12 | 1g 20s")
  ITEMS[10], ITEMS[11] = nil, nil
end

-- "Both columns": coins have the same amount in both, and each column adds up to its sum.

-- Adds up a column of the list. A word counts nothing.
local function addUp(game, column)
  local sum = 0
  for line in game.rows():gmatch("[^\n]+") do
    local vendor, second = line:match("^[^|]+| ([^|]+) | (.+)$")
    for count, unit in (column == 1 and vendor or second):gmatch("(%d+)([gsc])") do
      sum = sum + count * ({ g = 10000, s = 100, c = 1 })[unit]
    end
  end
  return sum
end

do
  local game = open({ hasTSM = true })
  game.lootCoins(214)
  for _, id in ipairs({ SILK, SWORD, BOUND, SKULL, EAR, DUST, STONE, GEM }) do
    game.loot(id, id == SILK and 3 or nil)
  end
  expectEqual("both columns", game.rows(), table.concat({
    "12:00:00 Cheap Gem | 8s | 5s", -- below the vendor price
    "12:00:00 Odd Stone | No sell price | No price",
    "12:00:00 Strange Dust | No sell price | 30s",
    "12:00:00 Raptor Ear | No sell price | No price",
    "12:00:00 Cracked Skull | 7s | 7s", -- gray
    "12:00:00 Keeper's Blade | 63s | 63s", -- binds when picked up
    "12:00:00 Gladius | 1g | 24g", "12:00:00 Silk Cloth x3 | 4s 50c | 8s 55c", "12:00:00 Coins | 2s 14c | 2s 14c",
  }, "\n"))
  expectEqual("the heads of both columns", game.heads(), "Vendor | Auction")
  expectEqual("both sums on top", game.top(), "1g 84s 64c | Auction 25g 15s 69c | Running | Started 12/21/26, 12:00:00")
  expectEqual("the first column adds up", addUp(game, 1), 18464)
  expectEqual("the second column adds up", addUp(game, 2), 251569)
  game.expectFit("both columns")

  -- What a tooltip says of the second price
  local function expectTooltip(name, row, id, hasLine)
    game.point(row)
    expectEqual("the tooltip of " .. name, game.tooltip(),
      "<" .. partOf(id) .. ">" .. (hasLine and "\n\n" .. NO_SECOND_PRICE .. " (white)" or ""))
  end
  expectTooltip("an item with a price", 7, SWORD, false)
  expectTooltip("a bound item", 6, BOUND, true)
  expectTooltip("a gray item", 5, SKULL, true)
  expectTooltip("an item without any price", 2, STONE, true)
  game.switchTSM(false)
  game.pointAway()
  expectEqual("switched off, a line", game.row(7), "12:00:00 Gladius | 1g")
  expectTooltip("a bound item without TSM", 6, BOUND, false)
end

-- "Pointing at an item", "of the Owl". The strip, the white name, and the game's own tooltip of this very item

do
  local game = open()
  game.lootCoins(10)
  game.loot(SWORD, nil, "767")
  game.loot(SILK)
  expectEqual("nothing pointed at", game.lit(), "")
  game.point(2)
  expectEqual("the item pointed at", game.lit(), "Gladius")
  expectEqual("its name", game.look(2), "icon 2488, 2 2 2, white")
  expectEqual("its tooltip", game.tooltip(), "<" .. partOf(SWORD, "767") .. ">")
  game.updateTooltip()
  expectEqual("its tooltip, built anew by the game", game.tooltip(), "<" .. partOf(SWORD, "767") .. ">")
  game.point(3)
  expectEqual("coins pointed at", game.lit(), "Coins")
  expectEqual("the name of the coins", game.look(3), "Interface\\Icons\\inv_misc_coin_01, gold, white")
  expectEqual("no tooltip for coins", game.tooltip(), "")
  expectEqual("the item is not lit any more", game.look(2), "icon 2488, 2 2 2, 2 2 2")
  game.point(1)
  game.takeTooltip()
  game.pointAway()
  expectEqual("the tooltip of someone else stays", game.tooltip(), "Hearthstone")
  expectEqual("away from all", game.lit(), "")
  game.point(1)
  game.closeWithX()
  game.clickList()
  expectEqual("closed while the mouse was on a line", game.lit() .. game.tooltip(), "")
end

-- "Color of a quality changed"
do
  local game = open()
  game.loot(SWORD)
  game.loot(SILK)
  game.point(2)
  game.changeColor(2, 0.5)
  expectEqual("the color of a quality changed", game.look(2), "icon 2488, 0.5 0.5 0.5, white")
  expectEqual("it stays lit", game.lit(), "Gladius")
  game.pointAway()
  expectEqual("the color of the name", game.look(2), "icon 2488, 0.5 0.5 0.5, 0.5 0.5 0.5")
  expectEqual("another quality", game.look(1), "icon 4306, white, white")
  game.colors[2] = nil
  game.changeColor(1, 0.4)
  expectEqual("a quality without a color", game.look(2), "icon 2488, white, white")
end

-- "An item whose price is not there yet". While the client does not have the item, its name is missing too.

do
  local game = open({ unloaded = { SILK }, hasTSM = true })
  game.lootCoins(100)
  game.loot(SILK, 1)
  game.pass(1)
  game.loot(SILK, 2)
  game.loot(SILK, 1)
  expectEqual("three lines wait", game.rows(), "12:00:01 Loading... | Loading... | Loading...\n"
    .. "12:00:01 Loading... x2 | Loading... | Loading...\n12:00:00 Loading... | Loading... | Loading...\n"
    .. "12:00:00 Coins | 1s | 1s")
  expectEqual("the look of a line that waits", game.look(1), "icon 4306, gray, white")
  expectEqual("the sums meanwhile", game.top(), "1s | Auction 1s | Running | Started 12/21/26, 12:00:00 | pale")
  game.point(2)
  expectEqual("the tooltip of an item that waits", game.tooltip(), "<" .. partOf(SILK) .. ">")
  game.expectFit("three lines wait")
  game.arrive(SILK)
  expectEqual("the price has come", game.rows(), "12:00:01 Silk Cloth | 1s 50c | 2s 85c\n"
    .. "12:00:01 Silk Cloth x2 | 3s | 5s 70c\n12:00:00 Silk Cloth | 1s 50c | 2s 85c\n12:00:00 Coins | 1s | 1s")
  expectEqual("the sums with it", game.top(), "7s | Auction 12s 40c | Running | Started 12/21/26, 12:00:00")
end

-- "A new level in between": the same item has another link.
do
  local game = open({ unloaded = { SILK } })
  game.loot(SILK, 1, nil, 20)
  game.loot(SILK, 2, nil, 21)
  game.arrive(SILK)
  expectEqual("a new level in between", game.rows(), "12:00:00 Silk Cloth x2 | 3s\n12:00:00 Silk Cloth | 1s 50c")
  expectEqual("a new level in between, the sum", game.top():match("^%S+ %S+"), "4s 50c")
end

-- "Login in between" and "After a login"
for _, arrival in ipairs({ "login", "reload" }) do
  local game = open({ unloaded = { SILK } })
  game.lootCoins(300)
  game.loot(SILK)
  local rows = game.rows()
  local back = newGame({ saved = game.leave(), arrival = arrival, unloaded = { SILK } })
  expectEqual("closed after a " .. arrival, back.isOpen(), false)
  expectEqual("the button after a " .. arrival, back.button(), "Up, gold, moved by 0")
  back.clickList()
  expectEqual("the lines after a " .. arrival, back.rows(), rows)
  expectEqual("the top after a " .. arrival, back.top(), ("3s | %s | Started 12/21/26, 12:00:00 | pale"):format(
    arrival == "login" and "Paused" or "Running"))
  back.arrive(SILK)
  expectEqual("the price after a " .. arrival, back.rows(), "12:00:00 Silk Cloth | 1s 50c\n12:00:00 Coins | 3s")
end

-- "Reset before the price": "--" in both columns, and the session is incomplete.
do
  local game = open({ unloaded = { SILK }, hasTSM = true })
  game.lootCoins(300)
  game.loot(SILK)
  game.pass(600)
  game.press("Reset")
  expectEqual("reset before the price", game.rows(), "12:00:00 Loading... | -- | --\n12:00:00 Coins | 3s | 3s")
  expectEqual("reset before the price, the top", game.top(),
    "3s | Auction 3s | Westfall | 12/21/26 10 Min Anna Incomplete")
  game.point(1)
  expectEqual("reset before the price, the tooltip", game.tooltip(), "<" .. partOf(SILK) .. ">")
  game.arrive(SILK)
  expectEqual("the name comes, the price does not", game.row(1), "12:00:00 Silk Cloth | -- | --")
end

-- "An item after a login": icon, count and value at once, and the name by itself. Only its own rows are drawn anew.

local HOUR_AGO = NOON - 3600
local function newEntry(fields)
  local entry = {
    startedAt = HOUR_AGO, zone = "Duskwood", character = "Berta", seconds = 1800, copper = 1000, isIncomplete = false,
  }
  for key, value in pairs(fields or {}) do entry[key] = value end
  return entry
end
local function lineOf(time, copper, second, count, id)
  return ("%s %s %s %s %s"):format(time, copper, second, count, partOf(id))
end
-- A game with these saved sessions and the history open. options: as for newGame
local function openHistoryWith(entries, options)
  options = options or {}
  options.saved = { account = { history = entries }, character = options.character }
  local game = newGame(options)
  if not game.GoldStacksTracker:IsShown() then game.type("") end
  game.openHistory()
  game.takeSounds()
  return game
end

do
  local entry = newEntry({ copper = 12850, secondMore = 1000, lines = {
    HOUR_AGO .. " 2100", lineOf(HOUR_AGO + 1, 300, "-", 2, SILK), lineOf(HOUR_AGO + 2, 10000, "-", 1, SWORD),
    lineOf(HOUR_AGO + 3, 450, "-", 3, SILK),
  } })
  local game = openHistoryWith({ entry }, { unloaded = { SILK, SWORD } })
  game.openSaved(1)
  expectEqual("right after a login", game.rows(), "11:00:03 Loading... x3 | 4s 50c\n11:00:02 Loading... | 1g\n"
    .. "11:00:01 Loading... x2 | 3s\n11:00:00 Coins | 21s")
  expectEqual("the look right after a login", game.look(1), "icon 4306, gray, white")
  game.expectFit("right after a login")
  game.takeWork()
  game.point(1)
  local asked = game.asked[SILK]
  game.fire("GET_ITEM_INFO_RECEIVED", SILK, false)
  game.nextTimers()
  expectEqual("an item that did not arrive draws nothing", game.takeWork(), 0)
  expectEqual("an item that did not arrive is not asked for again", game.asked[SILK], asked)
  game.arrive(SILK)
  expectEqual("only the rows of the item that has arrived", game.takeWork(), 2)
  expectEqual("the names after it", game.rows(), "11:00:03 Silk Cloth x3 | 4s 50c\n11:00:02 Loading... | 1g\n"
    .. "11:00:01 Silk Cloth x2 | 3s\n11:00:00 Coins | 21s")
  expectEqual("the line pointed at stays lit", game.lit(), "Silk Cloth")
  expectEqual("its tooltip stays", game.tooltip(), "<" .. partOf(SILK) .. ">")
  game.arrive(SILK)
  expectEqual("the same item once more draws nothing", game.takeWork(), 0)

  expectEqual("one name is still missing", game.listensToItems(), true)
  game.arrive(SWORD)
  expectEqual("the last name", game.row(2), "11:00:02 Gladius | 1g")
  expectEqual("no name is missing", game.listensToItems(), false)
end

-- An item that arrives inside the question for it, and one of a damaged line that the game does not know
do
  local game = newGame({ unloaded = { SILK } })
  game.press("Start")
  game.lootCoins(5)
  game.loot(SILK)
  function game.onAsk(id)
    if game.unloaded[id] then
      game.unloaded[id] = nil
      game.fire("GET_ITEM_INFO_RECEIVED", id, true)
    end
  end
  game.clickList()
  expectEqual("arrived inside the question", game.row(1), "12:00:00 Silk Cloth | Loading...")
  game.nextTimers() -- the price is counted in the next frame
  expectEqual("its price in the next frame", game.row(1), "12:00:00 Silk Cloth | 1s 50c")

  local lines = { HOUR_AGO .. " 5 - 1 item:31337::::", HOUR_AGO .. " 5 - 1 Hearthstone" }
  game = openHistoryWith({ newEntry({ lines = lines }) })
  game.openSaved(1)
  expectEqual("items that the game does not know", game.rows(),
    "11:00:00 Loading... | 5c\n11:00:00 Loading... | 5c")
end

-- The list button. 20 by 20 in the middle of the place of the icon, which is 24, and three lines, each with a dot

do
  local game = newGame()
  expectEqual("the parts of the button", game.partOfButton(), "2 2 20 20 in 24 24, hit -2 -2 -2 -2: "
    .. "4 5 2 2, 8 5 8 2, 4 9 2 2, 8 9 8 2, 4 13 2 2, 8 13 8 2")
  expectEqual("the button at rest", game.button(), "Up, gold, moved by 0")
  expectEqual("the tracker is as wide and high as before", game.place(game.GoldStacksTracker),
    "16 to 268, 257 to 511")
  local HINT = "TOPLEFT at BOTTOMLEFT 4 -4 " .. TITLE
    .. "\nThe loot counted in this session, and when you got it. (gold)\n"
  game.pointAtList(true)
  expectEqual("the button pointed at", game.button(), "Up, white, moved by 0")
  expectEqual("its tooltip", game.tooltip(), HINT .. "<Click to show> (green)")
  game.holdList(true)
  expectEqual("the button held", game.button(), "Down, white, moved by 1")
  game.holdList(false)
  expectEqual("the button let go", game.button(), "Up, white, moved by 0")
  for _, isClickFirst in ipairs({ false, true }) do
    game.clickList(isClickFirst)
    expectEqual("the button opens the list", game.isOpen(), true)
    expectEqual("the button of an open list", game.button(), "Down, white, moved by 1, framed")
    expectEqual("its tooltip at once", game.tooltip(), HINT .. "<Click to hide> (green)")
    expectEqual("the sound of opening", game.takeSounds(), "on")
    expectEqual("raised", game.raised, game.GoldStacksLoot)
    game.clickList(isClickFirst)
    expectEqual("the button closes the list", game.isOpen(), false)
    expectEqual("the button of a closed list", game.button(), "Up, white, moved by 0")
    expectEqual("its tooltip after closing", game.tooltip(), HINT .. "<Click to show> (green)")
    expectEqual("the sound of closing", game.takeSounds(), "quit")
  end
  game.pointAtList(false)
  expectEqual("the button left", game.button() .. game.tooltip(), "Up, gold, moved by 0")
  game.drag(game.GoldStacksTracker, 16, 500) -- in the lower half of the screen the tooltip hangs above
  game.pointAtList(true)
  expectEqual("the place of its tooltip further down", game.tooltip():match("^BOTTOMLEFT at TOPLEFT 4 6"),
    "BOTTOMLEFT at TOPLEFT 4 6")
end

-- Opening and closing

for way, close in pairs({
  X = function(game) game.closeWithX() end, Escape = function(game) game.escape() end,
  ["losing control"] = function(game) game.GoldStacksLoot:Hide() end,
  ["hiding the interface"] = function(game)
    game.showInterface(false)
    game.showInterface(true)
  end,
}) do
  local game = open()
  game.loot(SILK)
  game.openHistory()
  game.takeSounds()
  close(game)
  expectEqual("open after " .. way, game.isOpen(), false)
  expectEqual("the button after " .. way, game.button(), "Up, gold, moved by 0")
  expectEqual("the sound of " .. way, game.takeSounds(), way == "X" and "quit" or "")
  expectEqual("the tracker after " .. way, game.GoldStacksTracker:IsVisible(), true)
  expectEqual("the history after " .. way, game.GoldStacksHistory:IsVisible(), way == "X" or way == "losing control")
  game.clickList()
  expectEqual("opened again after " .. way, game.rows(), "12:00:00 Silk Cloth | 1s 50c")
end

do -- "Tracker gets small", and closed
  local game = open()
  local place = game.place()
  standIns.clickArrow(game.GoldStacksTracker, "Minimize")
  expectEqual("the button of the small tracker", pcall(game.clickList), false)
  game.pass(1)
  game.loot(SILK)
  expectEqual("the list beside a small tracker", game.rows(), "12:00:01 Silk Cloth | 1s 50c")
  game.type("")
  game.lootCoins(100)
  expectEqual("the list without the tracker", game.rows(), "12:00:01 Coins | 1s\n12:00:01 Silk Cloth | 1s 50c")
  expectEqual("the sum without the tracker", game.top():match("^%S+ %S+"), "2s 50c")
  expectEqual("the place without the tracker", game.place(), place)
  game.type("")
  standIns.clickArrow(game.GoldStacksTracker, "Maximize")
  expectEqual("the button of the large tracker", game.button(), "Down, gold, moved by 1, framed")
end

do -- "In a fight": the stand-ins stop the test at anything that is blocked there
  local game = newGame()
  game.press("Start")
  for _ = 1, 15 do game.loot(SILK) end
  game.options.isInFight = true
  game.fire("PLAYER_REGEN_DISABLED")
  game.clickList()
  game.loot(SWORD)
  game.scroll(3)
  game.point(2)
  game.drag(game.GoldStacksLoot, 500, 100)
  game.pointAway()
  expectEqual("dragged in a fight", game.place(), "500 to 903, 100 to 492")
  game.closeWithX()
  expectEqual("closed in a fight", game.isOpen(), false)
end

-- Where the list opens. The tracker is 252 by 254, the history 304 by 398 and the list 403 by 392.

local function savedAndOpen(options) -- a running session, the history with one saved session
  local game = openHistoryWith({ newEntry({ lines = { HOUR_AGO .. " 1000" } }) }, options)
  return game
end

do
  local game = open()
  expectEqual("beside the tracker", game.place(), "276 to 679, 257 to 649")
  local plain = game.openPlain(252, 333) -- another window of the addon
  expectEqual("another window goes past it", game.place(plain), "687 to 939, 257 to 590")
  game.closeWithX()
  game.drag(game.GoldStacksTracker, 1000, 100)
  game.clickList()
  -- 1000 - 8 - 403 = 589: there the other window is in the way, so it goes past that one too.
  expectEqual("on the side with more room, past another window", game.place(), "276 to 679, 257 to 649")
  game.closeWithX()
  plain:Hide()
  game.clickList()
  expectEqual("on the side with more room", game.place(), "589 to 992, 100 to 492")
end

do -- loot while the player drags the window: it gets no new anchors before the end
  local game = open()
  local window = game.GoldStacksLoot
  window.scripts.OnDragStart(window, "LeftButton")
  local points = window.points
  game.loot(SILK)
  expectEqual("the anchors during a drag", window.points, points)
  expectEqual("the lines during a drag", game.rows(), "12:00:00 Silk Cloth | 1s 50c")
  window.scripts.OnDragStop(window)
  expectEqual("the end of the drag", window.isMoving, false)
end

do
  local game = savedAndOpen()
  local history = game.place(game.GoldStacksHistory)
  expectEqual("the history beside the tracker", history, "276 to 580, 257 to 655")
  game.openSaved(1)
  expectEqual("beyond the history", game.place(), "588 to 991, 257 to 649")
  expectEqual("the history stays", game.place(game.GoldStacksHistory), history)
  -- "Dragged": it opens there again, whatever it is opened from
  game.drag(game.GoldStacksLoot, 700, 40)
  game.clickList()
  expectEqual("closed with a second click on the button", game.isOpen(), false)
  game.press("Back")
  game.clickList()
  expectEqual("where it was left", game.place(), "700 to 1103, 40 to 432")
  game.set("scale", 2) -- 48 + 567 wide, for which there is room
  expectEqual("the corner stays at 200%", game.place(), "700 to 1315, 40 to 618")
  game.set("scale", 1)
  expectEqual("the corner at 100% again", game.place(), "700 to 1103, 40 to 432")
end

-- Reset Position. movesTracker: whether that one is dragged too
for _, keepsPlacedMark in ipairs({ false, true }) do
  local at = keepsPlacedMark and ", mark kept" or ", mark not kept"
  local game = savedAndOpen()
  game.keepsPlacedMark = keepsPlacedMark
  game.openSaved(1)
  local places = {}
  local function readPlaces()
    for _, name in ipairs({ "GoldStacksTracker", "GoldStacksHistory", "GoldStacksLoot" }) do
      places[name] = game.place(game[name])
    end
    return places.GoldStacksTracker .. "; " .. places.GoldStacksHistory .. "; " .. places.GoldStacksLoot
  end
  local first = readPlaces()
  expectEqual("never moved" .. at, game.hasMovedWindow(), false)
  game.drag(game.GoldStacksLoot, 16, 257) -- where the tracker belongs
  expectEqual("only the list was moved" .. at, game.hasMovedWindow(), true)
  game.drag(game.GoldStacksTracker, 600, 300)
  game.drag(game.GoldStacksHistory, 900, 10)
  game.resetPlaces()
  expectEqual("the list beside the window it came from" .. at, readPlaces(), first)
  expectEqual("nothing counts as moved" .. at, game.hasMovedWindow(), false)
  expectEqual("the last one is raised" .. at, game.raised, game.GoldStacksLoot)

  game.press("Back") -- other loot in it, and the history is still open
  game.drag(game.GoldStacksLoot, 900, 300)
  game.resetPlaces()
  expectEqual("beyond the history with other loot" .. at, game.place(), "588 to 991, 257 to 649")
  game.openHistory()
  game.resetPlaces()
  expectEqual("the history is closed" .. at, game.place(), "276 to 679, 257 to 649")

  game.drag(game.GoldStacksLoot, 900, 300)
  game.clickList()
  game.resetPlaces()
  expectEqual("closed stays closed" .. at, game.isOpen(), false)
  game.clickList()
  expectEqual("closed during the reset" .. at, game.place(), "276 to 679, 257 to 649")
  game.drag(game.GoldStacksLoot, 900, 300)
  game.type("") -- the window that it came from is closed
  game.resetPlaces()
  expectEqual("the tracker is closed" .. at, game.place(), "16 to 419, 188 to 580")
end

-- "Text size of our windows": ours instead of the game's, at once, with the corner in place
do
  local game = open({ scale = 2 })
  playSome(game)
  expectEqual("the game's text at 200%", game.size(), WIDTH_AT_200 .. " " .. HEIGHT_AT_200)
  game.drag(game.GoldStacksLoot, 300, 20)
  game.choose("medium")
  expectEqual("ours is medium", game.size(), WIDTH .. " " .. HEIGHT)
  expectEqual("its corner", game.place():match("^%d+") .. " " .. game.place():match(", (%d+)"), "300 20")
  game.set("scale", 1.4286)
  expectEqual("the game changes, ours is medium", game.size(), WIDTH .. " " .. HEIGHT)
  game.set("scale", 1)
  game.choose("gigantic")
  expectEqual("ours is gigantic", game.size(), WIDTH_AT_200 .. " " .. HEIGHT_AT_200)
  game.clickList()
  game.choose(nil)
  game.clickList()
  expectEqual("the game's again, changed while closed", game.size(), WIDTH .. " " .. HEIGHT)
end

-- The states. With the same columns the window has the same size in all of them.

local function expectState(name, game, top, sentenceText, noteText, rows)
  expectEqual(name .. ", the top", game.top(), top)
  expectEqual(name .. ", the sentence", game.sentence(), sentenceText)
  expectEqual(name .. ", the note", game.note(), noteText)
  if rows then expectEqual(name .. ", the lines", game.rows(), rows) end
  expectEqual(name .. ", the heads", game.heads() ~= "", game.countRows() > 0)
  local hasSecond = top:find("Auction", 1, true) ~= nil
  expectEqual(name .. ", the size", game.size(),
    WIDTH + (hasSecond and SECOND_COLUMN or 0) .. " " .. HEIGHT + (hasSecond and SECOND_LINE or 0))
  game.expectFit(name)
end
-- Without a session. hasSecond: whether there is room for the second values
local function expectNoSession(name, game, hasSecond)
  expectEqual(name .. ", the words", game.top(), NO_SESSION)
  expectEqual(name .. ", the size", game.size(),
    WIDTH + (hasSecond and SECOND_COLUMN or 0) .. " " .. HEIGHT + (hasSecond and SECOND_LINE or 0))
  expectEqual(name .. ", the button", game.button(), PRESSED_IN)
  game.expectFit(name)
end

for _, hasTSM in ipairs({ false, true }) do
  local at = hasTSM and " with TSM" or ""
  local function sums(vendor, second)
    return vendor .. (hasTSM and " | Auction " .. (second or vendor) or "") .. " | "
  end
  local game = newGame({ hasTSM = hasTSM })
  game.clickList()
  expectNoSession("no session" .. at, game, hasTSM)
  -- Start begins a new list in it.
  game.press("Start")
  expectState("just started" .. at, game, sums("0c") .. "Running | Started 12/21/26, 12:00:00", NOTHING_YET, "")
  game.pass(3)
  game.lootCoins(200)
  expectState("running" .. at, game, sums("2s") .. "Running | Started 12/21/26, 12:00:00", "", "",
    "12:00:03 Coins | 2s" .. (hasTSM and " | 2s" or ""))
  game.press("Pause")
  expectState("paused" .. at, game, sums("2s") .. "Paused | Started 12/21/26, 12:00:00", "", "")
  game.press("Resume")
  game.pass(37)

  -- "Reset that saves nothing"
  game.press("Reset")
  expectNoSession("reset that saves nothing" .. at, game, hasTSM)
  expectEqual("the tracker after it" .. at, game.readTracker():match("^[^|]+"), "Not saved / It was under one minute. ")

  -- "Reset that saves": the same lines, now those of the saved session
  game.press("Start")
  game.pass(10)
  game.lootCoins(300)
  game.loot(SILK, 2)
  local rows = game.rows()
  game.pass(590)
  game.openHistory()
  expectEqual("no row is lit for the running session" .. at, game.litSaved(), "")
  game.press("Reset")
  expectState("reset that saves" .. at, game, sums("6s", "8s 70c") .. "Westfall | 12/21/26 10 Min Anna", "", "", rows)
  expectEqual("the button after a reset that saves" .. at, game.button(), PRESSED_IN)
  expectEqual("the session that is shown" .. at, game.isLootOpen(1), true)
  expectEqual("its row in the open history" .. at, game.litSaved(), "")
  -- While it shows a saved session, Start, Pause and Reset change nothing in it.
  -- Only the button belongs to the new one.
  game.takeWork()
  game.press("Start")
  expectEqual("the button with Start" .. at, game.button(), AT_REST)
  game.lootCoins(500)
  game.press("Pause")
  game.press("Resume")
  game.press("Reset")
  expectEqual("the button after a reset that saves nothing" .. at, game.button(), AT_REST)
  expectState("a saved session beside a new one" .. at, game,
    sums("6s", "8s 70c") .. "Westfall | 12/21/26 10 Min Anna", "", "", rows)
  expectEqual("no line of it was drawn" .. at, (game.takeWork()), 0)

  -- From one to the other with the button, with rows of the history and with "Back"
  game.press("Start")
  game.lootCoins(500)
  game.takeSounds()
  game.clickList()
  expectState("the running one instead" .. at, game, sums("5s") .. "Running | Started 12/21/26, 12:10:40", "", "")
  expectEqual("the button of the running one" .. at, game.button(), "Down, gold, moved by 1, framed")
  expectEqual("no saved one is shown" .. at, game.isLootOpen(1), false)
  expectEqual("no row is lit" .. at, game.litSaved(), "")
  game.clickSaved(1)
  game.pointAway()
  expectEqual("along to the saved one" .. at, game.rows(), rows)
  expectEqual("the button with the saved one" .. at, game.button(), PRESSED_IN)
  expectEqual("the row of the saved one" .. at, game.litSaved(), "Westfall")
  game.lootCoins(600)
  expectEqual("loot of the running one meanwhile" .. at, game.rows() .. game.new(), rows)
  game.press("Back")
  expectEqual("and back" .. at, game.rows(), hasTSM and "12:10:40 Coins | 6s | 6s\n12:10:40 Coins | 5s | 5s"
    or "12:10:40 Coins | 6s\n12:10:40 Coins | 5s")
  expectEqual("nothing of it waits or lights up" .. at, game.new() .. game.flashes(), "")
  expectEqual("the button with the running one again" .. at, game.button(), PRESSED_IN)
  expectEqual("no row is lit after that" .. at, game.litSaved(), "")
  expectEqual("the sounds of changing" .. at, game.takeSounds(), "on on off")
end

-- A click in the history does not open a list that is closed, and the button in the tracker opens the loot of what that
-- shows. The list stays where it is, whichever session comes into it.
for _, hasTSM in ipairs({ false, true }) do
  local at = hasTSM and " with TSM" or ""
  local game = openHistoryWith({
    newEntry({ lines = { HOUR_AGO .. " 1000" }, secondMore = 0 }), newEntry({ copper = 700, seconds = 3600,
      zone = "Felwood", lines = { HOUR_AGO .. " 700" }, secondMore = 0 }),
  }, { hasTSM = hasTSM })
  game.press("Start")
  game.lootCoins(300)
  game.takeSounds()
  for _, place in ipairs({ 1, 2, 2 }) do
    game.clickSaved(place)
    expectEqual("the closed list after a click" .. at, tostring(game.isOpen()) .. game.button(), "false" .. AT_REST)
  end
  expectEqual("the sounds of three clicks" .. at, game.takeSounds(), "on on off")
  game.clickSaved(1)
  game.clickList()
  expectEqual("the loot of the first session" .. at, game.rows(), "11:00:00 Coins | 10s" .. (hasTSM and " | 10s" or ""))
  expectEqual("its button" .. at, game.button(), PRESSED_IN)
  game.clickList()
  expectEqual("the second click on the button" .. at, tostring(game.isOpen()) .. game.button(), "false" .. AT_REST)
  game.clickList()
  game.drag(game.GoldStacksLoot, 700, 40)
  local place = game.place(game.GoldStacksLoot)
  for _, case in ipairs({ { 2, "7s" }, { 1, "10s" }, { 1, "3s" }, { 2, "7s" } }) do
    game.clickSaved(case[1])
    expectEqual("the loot that comes with a click" .. at, game.row(1):match("Coins | (%w+)"), case[2])
    expectEqual("the button goes along" .. at, game.button(), PRESSED_IN)
    expectEqual("the list stays where it is" .. at, game.place(game.GoldStacksLoot), place)
  end
end

-- "Start" while the window is closed, and Reset: nothing opens by itself.
do
  local game = newGame()
  game.press("Start")
  game.lootCoins(500)
  game.pass(600)
  game.press("Reset")
  expectEqual("open after a reset", game.isOpen(), false)
end

-- The button opens the loot of what the rows of the tracker show. After a Reset that saved that is the saved session,
-- until the next Start.
for _, hasTSM in ipairs({ false, true }) do
  local at = hasTSM and " with TSM" or ""
  local SAVED_TOP = "6s | " .. (hasTSM and "Auction 8s 70c | " or "") .. "Westfall | 12/21/26 10 Min Anna"
  local function play(seconds)
    local game = newGame({ hasTSM = hasTSM })
    game.press("Start")
    game.lootCoins(300)
    game.loot(SILK, 2)
    game.pass(seconds or 600)
    game.openHistory()
    game.press("Reset")
    game.takeSounds()
    return game
  end

  local game = play()
  expectEqual("the closed list after a reset" .. at, tostring(game.isOpen()) .. ", " .. game.button(),
    "false, " .. AT_REST)
  game.clickList()
  expectState("opened after a reset" .. at, game, SAVED_TOP, "", "")
  expectEqual("the button of the saved session" .. at, game.button(), PRESSED_IN)
  expectEqual("its row in the history" .. at, game.litSaved(), "")
  for _, lit in ipairs({ "Westfall", "" }) do -- a click on its row and "Back" lead to the same loot
    if lit ~= "" then game.clickSaved(1) else game.press("Back") end
    game.pointAway()
    expectEqual("its loot stays" .. at, game.top() .. ", " .. game.button(), SAVED_TOP .. ", " .. PRESSED_IN)
    expectEqual("its row" .. at, game.litSaved(), lit)
  end
  game.clickList()
  expectEqual("closed by the button" .. at, tostring(game.isOpen()) .. ", " .. game.button(), "false, " .. AT_REST)
  expectEqual("the sounds of all that" .. at, game.takeSounds(), "on on off quit")

  -- Start: the window stays as it is, the button belongs to the new session.
  game.clickList()
  local rows = game.rows()
  game.takeWork()
  game.press("Start")
  expectEqual("the list after Start" .. at, game.top() .. "\n" .. game.rows(), SAVED_TOP .. "\n" .. rows)
  expectEqual("no line was drawn with Start" .. at, (game.takeWork()), 0)
  expectEqual("the button after Start" .. at, game.button(), AT_REST)
  expectEqual("the row after Start" .. at, game.litSaved(), "")
  game.clickList()
  expectEqual("the new session with a click" .. at, game.sentence() .. " " .. game.button(),
    NOTHING_YET .. " " .. PRESSED_IN)

  -- After another saved session, whose loot is open, the tracker shows that after Reset again.
  game = play()
  game.clickList()
  game.press("Start")
  game.lootCoins(900)
  game.pass(60)
  game.press("Reset")
  game.openSaved(2)
  expectEqual("the one before" .. at, game.top(), SAVED_TOP)
  game.press("Back")
  expectEqual("back to the one that was just saved" .. at, game.top():match("^%S+") .. ", " .. game.button(),
    "9s, " .. PRESSED_IN)

  -- Another saved session is open at Reset: it stays, and the button leads to the new one.
  game = play()
  game.clickList()
  game.press("Start")
  game.lootCoins(50)
  game.pass(60)
  game.press("Reset")
  expectEqual("another one stays open" .. at, game.top() .. ", " .. game.button(), SAVED_TOP .. ", " .. AT_REST)
  game.clickList()
  expectEqual("the newer one with a click" .. at, game.top():match("^%S+") .. ", " .. game.button(),
    "50c, " .. PRESSED_IN)

  -- Nothing was saved: the button leads to the words that there is no session.
  game = play(40)
  game.clickList()
  expectNoSession("opened after a reset that saved nothing" .. at, game, hasTSM)
end

do -- Auction prices are switched while the list says that there is no session. Only its size changes, and with Start
  -- everything is there at once.
  local game = newGame({ hasTSM = true })
  game.clickList()
  for _ = 1, 2 do
    for _, isOn in ipairs({ true, false }) do
      game.switchTSM(isOn)
      expectNoSession("no session, auction prices " .. (isOn and "on" or "off"), game, isOn)
    end
  end
  game.switchTSM(true)
  game.press("Start")
  expectState("Start after that", game, "0c | Auction 0c | Running | Started 12/21/26, 12:00:00", NOTHING_YET, "")
  game.lootCoins(200)
  expectEqual("the first line after that", game.rows(), "12:00:00 Coins | 2s | 2s")
  game.press("Reset")
  expectNoSession("no session again", game, true)
  for _, setting in ipairs({ { "scale", 2 }, { "isColorblind", true }, { "scale", 1 } }) do
    game.set(unpack(setting))
    expectEqual("the words after another setting", game.top(), NO_SESSION)
    game.expectFit("no session, " .. setting[1])
  end
end

do -- Auction prices are switched while the tracker rests. The list has a second column only if the session was saved
  -- with such a value, and the button stays with it.
  for _, isSavedWith in ipairs({ true, false }) do
    local at = isSavedWith and ", saved with auction prices" or ", saved without them"
    local game = newGame({ hasTSM = true })
    game.switchTSM(isSavedWith)
    game.press("Start")
    game.lootCoins(300)
    game.loot(SILK, 2)
    game.pass(600)
    game.press("Reset")
    game.clickList()
    for _ = 1, 2 do
      for _, isOn in ipairs({ not isSavedWith, isSavedWith }) do
        game.switchTSM(isOn)
        expectEqual("the heads, switch " .. tostring(isOn) .. at, game.heads(),
          isOn and isSavedWith and "Vendor | Auction" or "Sell Price")
        expectEqual("the button, switch " .. tostring(isOn) .. at, game.button(), PRESSED_IN)
      end
    end
  end
end

do -- A price that comes after Reset changes neither the entry nor its list.
  local game = open({ hasTSM = true, unloaded = { SILK } })
  game.lootCoins(300)
  game.loot(SILK, 2)
  game.pass(600)
  game.press("Reset")
  local before = game.top() .. game.readTracker() .. standIns.describe(game.entry(1))
  game.arrive(SILK)
  game.nextTimers()
  game.pass(10)
  expectEqual("after the late price", game.top() .. game.readTracker() .. standIns.describe(game.entry(1)), before)
end

-- "Reset" of a session in a dungeon, with its sign, and an entry with the word "Incomplete"
do
  local game = openHistoryWith({ standIns.spendIn(newEntry({ isIncomplete = true, lines = { HOUR_AGO .. " 1000 s" } }),
    { "Deadmines", 1800, "party" }) })
  game.openSaved(1)
  expectState("a dungeon", game, "10s | [dungeon] Deadmines | 12/21/26 30 Min Berta Incomplete", "", "",
    "11:00:00 Coins, your share | 10s")
end

-- "Only loot that no vendor buys", and beside it an item without its price: played, saved and clicked in the history
for _, hasTSM in ipairs({ false, true }) do
  for _, isPriceMissing in ipairs({ false, true }) do
    local at = (hasTSM and ", with TSM" or "") .. (isPriceMissing and ", a price is missing" or "")
    local game = newGame({ hasTSM = hasTSM, unloaded = { SILK } })
    game.press("Start")
    game.loot(EAR)
    game.pass(1)
    game.loot(DUST, 2)
    game.pass(1)
    if isPriceMissing then game.loot(SILK) end
    game.pass(598)
    game.press("Reset")
    expectEqual("what Reset tells" .. at, game.readTracker():match("^[^|]+"), "Session saved / 0c per hour ")
    game.openHistory()
    game.openSaved(1)
    expectState("loot that no vendor buys" .. at, game, "0c | " .. (hasTSM and "Auction 60s | " or "")
      .. "Westfall | 12/21/26 10 Min Anna" .. (isPriceMissing and " Incomplete" or ""), "", "",
      (isPriceMissing and "12:00:02 Loading... | --" .. (hasTSM and " | --" or "") .. "\n" or "")
      .. "12:00:01 Strange Dust x2 | No sell price" .. (hasTSM and " | 60s" or "")
      .. "\n12:00:00 Raptor Ear | No sell price" .. (hasTSM and " | No price" or ""))
    expectEqual("its heads" .. at, game.heads(), hasTSM and "Vendor | Auction" or "Sell Price")
    expectEqual("its row in the history" .. at, game.litSaved(), "Westfall")
    if isPriceMissing then -- a price that was missing at Reset is never filled in later
      game.arrive(SILK)
      expectEqual("the item arrives later" .. at, game.row(1),
        "12:00:02 Silk Cloth | --" .. (hasTSM and " | --" or ""))
      expectEqual("the sum after that" .. at, game.top():match("^%w+"), "0c")
    end
  end
end

-- Saved without a list: "Lists of the last 20 sessions", "Damaged list in the history"

for name, case in pairs({
  ["a lost list"] = { {}, NO_LIST, "" },
  ["dropped"] = { { isDropped = true }, DROPPED, "" },
  ["dropped, and TSM was off"] = { { isDropped = true, secondMore = 500, secondMissed = true }, DROPPED,
    SECOND_MISSED, second = "15s" },
  ["a number"] = { { lines = 5 }, NO_LIST, "" },
  ["a text"] = { { lines = "lines" }, NO_LIST, "" },
  ["an empty list"] = { { lines = {} }, NO_LIST, "" },
  ["no line that can be read"] = { { lines = { 1, true, {}, "", "1 2 3", "a b", " " } }, NO_LIST, "" },
  ["some that can be read"] = { { lines = { "1", HOUR_AGO .. " 5", {}, HOUR_AGO + 1 .. " 6 s", "" } }, "", "",
    rows = "11:00:01 Coins, your share | 6c\n11:00:00 Coins | 5c" },
  ["times without a date"] = { { lines = {
    "999999999999 1", HOUR_AGO .. " 5", "99999999999999 2 s", lineOf(999999999999, 100, "-", 1, SILK), "99999999999 3",
  } }, "", "", rows = "11:00:00 Coins | 5c" },
  ["only times without a date"] = { { lines = { "999999999999 1", "99999999999999 2" } }, NO_LIST, "" },
  ["a hole"] = { { lines = { HOUR_AGO .. " 5", [5] = HOUR_AGO + 2 .. " 6" } }, "", "",
    rows = "11:00:00 Coins | 5c" },
  ["a damaged second value"] = { { secondMore = "text", secondMissed = true, lines = { HOUR_AGO .. " 5" } }, "", "",
    rows = "11:00:00 Coins | 5c" },
  ["cut"] = { { isCut = true, lines = { HOUR_AGO .. " 5" } }, "", CUT },
  ["TSM was off"] = { { secondMore = 5, secondMissed = true, lines = { HOUR_AGO .. " 5" } }, "", SECOND_MISSED,
    second = "10s 5c" },
  -- The price had not come at Reset, and now it cannot come any more.
  ["a line whose price never came"] = { { secondMore = 0, lines = { lineOf(HOUR_AGO, "?", "-", 1, SILK) } }, "", "",
    second = "10s", rows = "11:00:00 Silk Cloth | -- | --" },
}) do
  for _, hasTSM in ipairs({ false, true }) do
    local game = openHistoryWith({ newEntry(case[1]) }, { hasTSM = hasTSM })
    game.openSaved(1)
    local second = hasTSM and case.second
    -- Without TSM nothing says a word about it, and there is one column.
    local rows = case.rows and (second and case.rows or case.rows:gsub("%-%- | %-%-", "--"))
    expectState(name .. (hasTSM and ", with TSM" or ""), game,
      "10s | " .. (second and "Auction " .. second .. " | " or "") .. "Duskwood | 12/21/26 30 Min Berta", case[2],
      (second or case[3] ~= SECOND_MISSED) and case[3] or "", rows or nil)
  end
end

-- "Another character without TSM": the entry has a second value, the switch is off.
do
  local game = openHistoryWith({ newEntry({ secondMore = 500, lines = { HOUR_AGO .. " 1000" } }) },
    { hasTSM = true, isOff = true })
  game.openSaved(1)
  expectEqual("another character without TSM", game.top() .. ", " .. game.heads() .. ", " .. game.rows(),
    "10s | Duskwood | 12/21/26 30 Min Berta, Sell Price, 11:00:00 Coins | 10s")
  game.switchTSM(true)
  expectEqual("the switch beside a saved session", game.top() .. ", " .. game.heads() .. ", " .. game.rows(),
    "10s | Auction 15s | Duskwood | 12/21/26 30 Min Berta, Vendor | Auction, 11:00:00 Coins | 10s | 10s")
end

-- TSM comes or goes while the list is open: both columns, the sums and the size follow at once.
do
  local game = open({ hasTSM = true, isOff = true })
  game.loot(SWORD)
  expectState("switched off at first", game, "1g | Running | Started 12/21/26, 12:00:00", "", "",
    "12:00:00 Gladius | 1g")
  local tracker = game.readTracker()
  game.switchTSM(true)
  expectState("switched on in the middle", game, "1g | Auction 1g | Running | Started 12/21/26, 12:00:00", "",
    SECOND_MISSED, "12:00:00 Gladius | 1g | 1g")
  game.loot(SWORD)
  expectState("an item after it", game, "2g | Auction 25g | Running | Started 12/21/26, 12:00:00", "", SECOND_MISSED,
    "12:00:00 Gladius | 1g | 24g\n12:00:00 Gladius | 1g | 1g")
  game.type("") -- also without the tracker
  game.switchTSM(false)
  expectEqual("switched off in the middle", game.top() .. ", " .. game.rows(),
    "2g | Running | Started 12/21/26, 12:00:00, 12:00:00 Gladius | 1g\n12:00:00 Gladius | 1g")
  expectEqual("no word about auction prices", game.note() .. game.heads(), "Sell Price")
  assert(not tracker:find("Auction", 1, true), "the tracker says something about auction prices")
end

do -- TSM gets its prices later, and the tracker finds out first
  local game = newGame({ hasTSM = "without prices" })
  game.press("Start")
  game.loot(SILK)
  game.clickList()
  expectEqual("before the prices", game.heads(), "Sell Price")
  game.givePrices()
  game.pass(10)
  expectEqual("after the prices", game.heads() .. ", " .. game.rows(),
    "Vendor | Auction, 12:00:00 Silk Cloth | 1s 50c | 1s 50c")
end

do -- "TSM keeps failing": the column stays, and what comes then has its vendor price in both
  local game = open({ hasTSM = true })
  game.loot(SWORD)
  game.tsm.isBroken = true
  for _, id in ipairs({ SILK, DUST, STONE, GEM, CLOTH }) do game.loot(id) end
  game.loot(SILK)
  expectEqual("TSM keeps failing", game.rows(1, 2) .. "\n" .. game.row(7),
    "12:00:00 Silk Cloth | 1s 50c | 1s 50c\n12:00:00 Linen Cloth | 13c | 13c\n12:00:00 Gladius | 1g | 24g")
  expectEqual("the note when TSM keeps failing", game.note(), SECOND_MISSED)
end

-- "Without TSM": nothing in tracker and list says a word about it, whatever the reason is.
for name, options in pairs({
  ["not installed"] = {}, ["switched off"] = { hasTSM = true, isOff = true },
  ["without prices"] = { hasTSM = "without prices" },
}) do
  local game = open(options)
  expectEqual("the switch without TSM, " .. name, game.isTSMOn(), not options.isOff)
  playSome(game)
  expectEqual("without TSM, " .. name, game.heads() .. " " .. game.size(), "Sell Price " .. WIDTH .. " " .. HEIGHT)
  game.point(1)
  assert(not (game.top() .. game.rows() .. game.note() .. game.tooltip() .. game.readTracker()):lower()
    :find("auction", 1, true), "a word about auction prices, " .. name)
  game.pointAway()
  game.moveTo("vendor head")
  expectEqual("pointing at the only head, " .. name, game.strips() .. game.tooltip(), "")
  expectEqual("the tracker without TSM, " .. name, game.place(game.GoldStacksTracker), "16 to 268, 257 to 511")
end

-- A character who has never touched the switch: with TSM the list is as without it, for a session that was saved with a
-- second value and for the running one. Then the player switches it on.
do
  local entry = newEntry({ secondMore = 500, secondMissed = true, lines = { HOUR_AGO .. " 1000" } })
  local seen, game = {}, nil
  for index, hasTSM in ipairs({ false, true }) do
    local lines = {}
    game = openHistoryWith({ entry }, { hasTSM = hasTSM, isOff = true })
    local function look()
      table.insert(lines, table.concat({
        game.top(), game.heads(), game.rows(), game.note(), game.size(), game.readTracker(),
      }, "\n"))
      game.point(1)
      table.insert(lines, game.tooltip())
      game.pointAway()
    end
    game.openSaved(1)
    look()
    game.press("Back")
    table.insert(lines, game.top() .. game.readTracker())
    game.press("Start")
    playSome(game)
    look()
    expectEqual("the switch that was never touched", game.isTSMOn(), false)
    seen[index] = table.concat(lines, "\n")
    assert(not seen[index]:lower():find("auction", 1, true), "never switched on, a word about auction prices")
  end
  expectEqual("never switched on, with TSM as without it", seen[2], seen[1])
  game.switchTSM(true)
  expectEqual("switched on for the first time", game.top() .. ", " .. game.heads() .. ", " .. game.row(1),
    "88g 91s 88c | Auction 88g 91s 88c | Running | Started 12/21/26, 12:00:00, Vendor | Auction, "
      .. "12:00:05 Silk Cloth x2 | 3s | 3s")
  expectEqual("the note after it", game.note(), SECOND_MISSED)
end

-- "Pointing at Auction" in the list: the line on top from 6 left of the content to the end of the scroll bar, and the
-- head of the second column, 6 wider than that on both sides. All sizes as above: at 100% the columns are 355 and
-- 16 + 77 wide, at 200% 567 and 16 + 154, and the bar ends 18 behind them.
local ON_RIGHT, ON_LEFT = "TOPLEFT at TOPRIGHT 4 0 ", "TOPRIGHT at TOPLEFT -4 0 "
for _, scale in ipairs({ 1, 2 }) do
  local at = ", Text Size " .. scale
  local LINE, HEAD = "-6 54 472 16", "365 112 89 18" -- 448 - 77 - 6
  if scale == 2 then LINE, HEAD = "-6 78 761 30", "577 172 166 28" end -- 737 - 154 - 6
  local halfLine = scale == 1 and 472 / 2 or 761 / 2

  -- "In the list": the same tooltip at both, wherever the mouse is on them. hasHead: false in a list without a line
  local function expectAnswers(state, game, hasHead)
    for _, case in ipairs({
      -- The middle of the line is that of the window, 3 right of the middle of what answers.
      { "word", 0, LINE }, { "sum", 0, LINE }, { "line", 0.1 - halfLine - 3, LINE }, { "line", halfLine - 3.1, LINE },
      { "head", 0, HEAD },
    }) do
      local place, right, strip = unpack(case)
      if place ~= "head" or hasHead then
        local name = ("%s, %g right of %s%s"):format(state, right, place, at)
        game.moveTo(place, right)
        expectEqual("the strip, " .. name, game.strips(), strip)
        expectEqual("the tooltip, " .. name, game.tooltip(), ON_RIGHT .. AUCTION_HINT)
        expectEqual("what it covers, " .. name, game.lookAtTooltip(), "beside")
        expectEqual("a click or a drag, " .. name, game.reachesWindow(), true)
      end
    end
    game.moveTo("line", halfLine - 2.9)
    expectEqual("beside the line, " .. state .. at, game.strips() .. game.tooltip(), "")
    if hasHead then
      game.moveTo("vendor head")
      expectEqual("the head of the first column, " .. state .. at, game.strips() .. game.tooltip(), "")
    end
    game.moveTo()
  end

  local game = open({ hasTSM = true, scale = scale, unloaded = { SILK } })
  if scale == 2 then game.drag(game.GoldStacksLoot, 100, 50) end -- so that the tooltip has room on its right
  expectAnswers("nothing looted", game)
  -- "Empty list": nothing answers where the head would be, until the first line brings it.
  local headRight = (scale == 1 and 448 - 77 / 2 - 466 / 2 or 737 - 154 / 2 - 755 / 2)
  local headDown = scale == 1 and 121 - 62 or 186 - 93
  game.moveTo("line", headRight, headDown)
  expectEqual("no head in an empty list" .. at, game.strips() .. game.tooltip(), "")
  game.lootCoins(500)
  game.nextMouse()
  expectEqual("the head comes under the mouse" .. at, game.strips() .. game.tooltip(), HEAD .. ON_RIGHT .. AUCTION_HINT)
  expectAnswers("running", game, true)
  game.loot(SILK)
  expectAnswers("loading", game, true)
  game.press("Pause")
  expectAnswers("paused", game, true)
  game.arrive(SILK)
  game.press("Resume")
  game.pass(60)
  game.moveTo("head")
  local tooltips = game.countTooltips()
  game.press("Reset")
  expectEqual("Reset while pointing" .. at, game.strips() .. game.tooltip(), HEAD .. ON_RIGHT .. AUCTION_HINT)
  expectEqual("Reset while pointing, taken anew" .. at, game.countTooltips(), tooltips)
  expectAnswers("a saved session", game, true)

  -- "A line of the list"
  game.point(1)
  expectEqual("a line has the tooltip of its item" .. at, game.tooltip(), "<" .. partOf(SILK) .. ">")
  game.pointAway()
  game.closeWithX()
  game.press("Start")
  game.press("Reset")
  game.clickList()
  for _, place in ipairs({ "line", "head" }) do
    game.moveToRoomOf(place)
    expectEqual("without a session nothing answers where the " .. place .. " would be" .. at,
      game.strips() .. game.tooltip(), "")
    expectEqual("the window has the mouse there" .. at, game.reachesWindow(), true)
  end
  -- With Start the line comes back under the mouse.
  game.moveToRoomOf("line")
  game.press("Start")
  game.nextMouse()
  expectEqual("the line comes under the mouse" .. at, game.strips() .. game.tooltip(), LINE .. ON_RIGHT .. AUCTION_HINT)
end

do -- "List at the right edge" and where else it hangs. The list is 496 wide. Each case: its left edge, the width of the
  -- tooltip, and the place, nil for no room.
  local game = open({ hasTSM = true })
  game.lootCoins(500)
  for _, case in ipairs({
    { 869, 200, ON_LEFT }, { 700, 165, ON_RIGHT }, { 700, 166, ON_LEFT }, { 700, 696, ON_LEFT }, { 700, 697 },
    { 100, 765, ON_RIGHT }, { 100, 766 },
  }) do
    local left, width, place = unpack(case)
    game.drag(game.GoldStacksLoot, left, 100)
    game.sizeTooltip(width, 104)
    for _, part in ipairs({ "head", "line" }) do
      local at = (", %s, list at %d, tooltip %d wide"):format(part, left, width)
      game.moveTo(part)
      expectEqual("the place" .. at, game.tooltip(), (place or ON_RIGHT) .. AUCTION_HINT)
      local covers = game.lookAtTooltip()
      if place then expectEqual("what it covers" .. at, covers, "beside") end
      game.moveTo()
      expectEqual("away" .. at, game.strips() .. game.tooltip(), "")
    end
  end
end

do -- "No room at all": the list is 785 wide at 200%, so 286 are free on both sides. The tooltip is taken as 432 by 238.
  local game = open({ hasTSM = true, scale = 2 })
  game.lootCoins(500)
  game.drag(game.GoldStacksLoot, 290, 78)
  game.sizeTooltip(432, 238)
  game.moveTo("head")
  expectEqual("no room at all", game.lookAtTooltip() .. " " .. game.tooltip(), "over " .. ON_RIGHT .. AUCTION_HINT)
  game.moveTo()
  expectEqual("no room at all, away", game.strips() .. game.tooltip(), "")
end

for _, part in ipairs({ "line", "head" }) do
  local at = ", " .. part
  local LINE, HEAD = "-6 54 472 16", "365 112 89 18"
  local STRIP = part == "line" and LINE or HEAD
  local game = open({ hasTSM = true, unloaded = { SILK } })
  game.lootCoins(500)

  -- A drag that begins there: the tooltip goes, and the strip stays with the mouse.
  game.moveTo(part)
  expectEqual("the drag reaches the window" .. at, game.reachesWindow(), true)
  local loot = game.GoldStacksLoot
  loot.scripts.OnDragStart(loot, loot.dragButton)
  game.updateTooltip()
  expectEqual("during the drag" .. at, game.strips() .. game.tooltip(), STRIP)
  loot.scripts.OnDragStop(loot)
  expectEqual("after the drag" .. at, game.strips() .. game.tooltip(), STRIP)
  game.moveTo("vendor head")
  game.moveTo(part)
  expectEqual("the next pointing" .. at, game.strips() .. game.tooltip(), STRIP .. ON_RIGHT .. AUCTION_HINT)

  -- New loot comes in at once, because the mouse is not on the list. Strip and tooltip stay as they are.
  local tooltips = game.countTooltips()
  local function expectStays(name, strip, size)
    game.nextMouse()
    expectEqual(name .. at, game.strips() .. game.tooltip(), strip .. ON_RIGHT .. AUCTION_HINT)
    expectEqual(name .. ", taken anew" .. at, game.countTooltips(), tooltips)
    expectEqual(name .. ", size" .. at, game.size(), size)
  end
  local size = WIDTH + SECOND_COLUMN .. " " .. HEIGHT + SECOND_LINE
  game.lootCoins(700)
  expectEqual("new coins" .. at, game.row(1) .. game.new(), "12:00:00 Coins | 7s | 7s")
  expectStays("new coins", STRIP, size)
  for _ = 1, 12 do game.loot(SILK, 2) end
  expectStays("items without their price", STRIP, size)
  game.arrive(SILK)
  expectStays("their price", STRIP, size)
  -- Both columns get wider for "123,456g 78s 90c", which has five letters of 7 more: 355 + 16 + 77 + 70 = 518.
  ITEMS[11] = { name = "Shadowfang", quality = 4, price = 1234567890, bind = NONE }
  game.loot(11)
  expectEqual("a wide line" .. at, game.row(1), "12:00:00 Shadowfang | 123,456g 78s 90c | 123,456g 78s 90c")
  local wider = part == "line" and "-6 54 542 16" or "400 112 124 18" -- 518 - 112 - 6
  local widerSize = WIDTH + SECOND_COLUMN + 70 .. " " .. HEIGHT + SECOND_LINE
  expectStays("a wide line", wider, widerSize)
  game.updateTooltip()
  expectEqual("a moment later" .. at, game.tooltip(), ON_RIGHT .. AUCTION_HINT)
  tooltips = game.countTooltips()
  ITEMS[11] = nil

  -- TSM keeps failing: the column stays, and with it everything.
  game.tsm.isBroken = true
  for _, id in ipairs({ SWORD, DUST, STONE, GEM, CLOTH, SILK }) do game.loot(id) end -- five errors, and one more
  expectEqual("the note" .. at, game.note(), SECOND_MISSED)
  expectStays("TSM keeps failing", wider, widerSize)

  -- What takes both away at once, and what brings them back
  game.switchTSM(false)
  expectEqual("switched off" .. at, game.strips() .. game.tooltip(), "")
  game.nextMouse()
  game.updateTooltip()
  expectEqual("a moment after switching off" .. at, game.strips() .. game.tooltip(), "")
  for name, close in pairs({
    X = function() game.closeWithX() end, ["the interface"] = function() game.showInterface(false) end,
    ["the button"] = function() game.clickList() end,
  }) do
    game = open({ hasTSM = true })
    game.lootCoins(500)
    game.moveTo(part)
    assert(game.tooltip() ~= "", "no tooltip before " .. name)
    close()
    expectEqual("closed by " .. name .. at, game.strips() .. game.tooltip(), "")
  end
end

do -- The interface hides, and the list hears of it before the button under the mouse, which is then drawn once more.
  local game = open()
  game.pointAtList(true)
  game.GoldStacksTracker.shown = false
  game.GoldStacksLoot:Hide()
  expectEqual("the button after that", game.button(), "Up, white, moved by 0")
end

-- "The time in the list"

do -- "Twelve hours", and the setting changes while the list is open
  local game = open({ has12Hours = true })
  game.pass(2 * 3600 + 5 * 60 + 12)
  game.lootCoins(10)
  expectEqual("twelve hours", game.rows() .. ", " .. game.top(),
    "02:05:12 PM Coins | 10c, 10c | Running | Started 12/21/26, 12:00:00 PM")
  game.set("has24Hours", true)
  expectEqual("24 hours at once", game.rows() .. ", " .. game.top(),
    "14:05:12 Coins | 10c, 10c | Running | Started 12/21/26, 12:00:00")
end

do -- "Over midnight" and "Midnight with the list open"
  local game = open()
  game.lootCoins(10)
  game.pass(11 * 3600)
  game.lootCoins(20)
  expectEqual("one day", game.rows(), "23:00:00 Coins | 20c\n12:00:00 Coins | 10c")
  game.pass(3600 + 60)
  game.lootCoins(30)
  local rows = "12/22/26\n00:01:00 Coins | 30c\n12/21/26\n23:00:00 Coins | 20c\n12:00:00 Coins | 10c"
  expectEqual("over midnight", game.rows(), rows)
  game.expectFit("over midnight")
  game.point(1)
  expectEqual("a day is not lit", game.lit() .. game.tooltip(), "")
  game.point(2)
  expectEqual("a line below a day", game.lit(), "Coins")
  game.pointAway()
  game.pass(DAY)
  game.lootCoins(40)
  expectEqual("the third day", game.rows(), "12/23/26\n00:01:00 Coins | 40c\n" .. rows)
  local back = newGame({ saved = game.leave() })
  back.clickList()
  expectEqual("three days after a login", back.rows(), "12/23/26\n00:01:00 Coins | 40c\n" .. rows)
end

do -- The clock of the computer jumps back: the lines stay in the order in which they came.
  local game = open()
  game.lootCoins(10)
  game.serverTime = NOON - 60
  game.lootCoins(20)
  expectEqual("the clock jumps back", game.rows(), "11:59:00 Coins | 20c\n12:00:00 Coins | 10c")
end

-- What a damaged file has lost of a session

-- With 4 gold, but without its lines, and with the second value switched on
local function pausedSession(fields)
  local session = {
    activeSeconds = 1800, coins = 40000, items = 0, waiting = {}, isIncomplete = false, startedAt = HOUR_AGO,
    zone = "Westfall", zones = { { name = "Westfall", seconds = 1800 } },
  }
  for key, value in pairs(fields or {}) do session[key] = value end
  return { character = { session = session, window = { isOpen = true }, trackerTSM = true } }
end
do
  local game = newGame({ saved = pausedSession() })
  game.clickList()
  expectState("a session without its lines", game, "4g | Paused | Started 12/21/26, 11:00:00", NOTHING_YET, "", "")
  game.press("Resume")
  game.lootCoins(200)
  expectState("and loot after it", game, "4g 2s | Running | Started 12/21/26, 11:00:00", "", "",
    "12:00:00 Coins | 2s")
  game.press("Reset")
  expectState("saved", game, "4g 2s | Westfall | 12/21/26 30 Min Anna", "", "", "12:00:00 Coins | 2s")
end
for _, startedAt in ipairs({ false, "text" }) do
  local game = newGame({ saved = pausedSession({ startedAt = startedAt }) })
  game.clickList()
  expectEqual("a session without its start", game.top(), "4g | Paused | ")
end

do -- A saved list is the same after a login.
  local entry = newEntry({ lines = { HOUR_AGO .. " 1000" } })
  local game = openHistoryWith({ entry })
  local back = newGame({ saved = game.leave() })
  back.openHistory()
  back.openSaved(1)
  expectEqual("a list after a login", back.rows(), "11:00:00 Coins | 10s")
end

-- "The last 1,000 lines", "Two notes" and "Still said in the history"
do
  local game = open()
  for index = 1, 999 do game.lootCoins(index) end
  game.scroll(2000)
  expectEqual("the oldest of 999", game.row(game.countRows()), "12:00:00 Coins | 1c")
  game.lootCoins(1000)
  expectState("exactly 1,000", game, "50g 5s | Running | Started 12/21/26, 12:00:00", "", "")
  game.scroll(2000)
  expectEqual("the oldest of 1,000", game.row(game.countRows()), "12:00:00 Coins | 1c")
  game.lootCoins(1001)
  expectState("one more", game, "50g 15s 1c | Running | Started 12/21/26, 12:00:00", "", CUT)
  expectEqual("the oldest stays while the player reads", game.row(game.countRows()), "12:00:00 Coins | 1c")
  game.scroll(-2000)
  game.nextTimers()
  expectEqual("the newest", game.row(1), "12:00:00 Coins | 10s 1c")
  game.scroll(2000)
  expectEqual("the oldest of 1,001", game.row(game.countRows()), "12:00:00 Coins | 2c")
  game.session().secondMissed = true
  game.pass(60)
  game.press("Reset")
  expectState("two notes, still said in the history", game, "50g 15s 1c | Westfall | 12/21/26 1 Min Anna", "", CUT)
end

-- New loot while the list is open: "Newest first, and nothing moves while reading"

-- Reads a line of the session as the player sees it. Written out here and not taken from the addon.
local function describe(game, text)
  local time, vendor, _, count, id = text:match("^(%d+) (%S+) (%S+) (%d+) item:(%d+)")
  local name = "Coins"
  if id then
    id = tonumber(id)
    name = (game.unloaded[id] and "Loading..." or ITEMS[id].name) .. (count == "1" and "" or " x" .. count)
  else
    time, vendor = text:match("^(%d+) (%d+)")
  end
  local value = vendor == "?" and "Loading..." or vendor == "0" and "No sell price"
  if not value then
    local parts = {}
    for _, unit in ipairs({ { 10000, "g", 1e9 }, { 100, "s", 100 }, { 1, "c", 100 } }) do
      local coins = math.floor(vendor / unit[1]) % unit[3]
      if coins > 999 then coins = ("%d,%03d"):format(math.floor(coins / 1000), coins % 1000) end
      if coins ~= 0 then table.insert(parts, coins .. unit[2]) end
    end
    value = table.concat(parts, " ")
  end
  return ("%s %s | %s"):format(os.date("!%H:%M:%S", time), name, value), os.date("!%m/%d/%y", time)
end
-- What the top of the list has to show for the session, with the days
local function describeTop(game)
  local rows, lines = {}, game.session().lines
  local _, first = describe(game, lines[1])
  local hasDays, dayBefore = false, nil
  for _, text in ipairs(lines) do
    local _, day = describe(game, text)
    hasDays = hasDays or day ~= first
  end
  for place = #lines, 1, -1 do
    local row, day = describe(game, lines[place])
    if hasDays and day ~= dayBefore then table.insert(rows, day) end
    dayBefore = day
    table.insert(rows, row)
    if #rows >= 10 then break end
  end
  return table.concat(rows, "\n", 1, math.min(#rows, 10))
end

-- One by one at the top, each lights up once, and no other line is drawn or gets another frame.
do
  local game = open()
  for index = 1, 12 do
    game.takeWork()
    local before = game.lines()
    game.lootCoins(index)
    expectEqual("rows drawn for line " .. index, (game.takeWork()), 1)
    expectEqual("the others for line " .. index, game.countKept(before),
      ("%d moved by %d"):format(math.min(index - 1, 9), index > 1 and 24 or 0))
    expectEqual("what lights up for line " .. index, game.flashes(), "1")
    expectEqual("nothing waits after line " .. index, game.new(), "")
  end
  expectEqual("the lines that came one by one", game.rows(), describeTop(game))
  local before = game.lines()
  game.loot(SILK, 2)
  expectEqual("an item whose price is there", game.row(1), "12:00:00 Silk Cloth x2 | 3s")
  expectEqual("the others for that item", game.countKept(before), "9 moved by 24")
  expectEqual("what lights up for that item", game.flashes(), "1")
  game.pass(1)
  game.press("Pause")
  game.press("Resume")
  expectEqual("nothing lights up again", game.flashes(), "")
  game.expectFit("lines that came one by one")
end

-- "Three lines wait for one item" with the list open: the price changes only their own rows and the sums, also of a
-- line that is out of sight.
for _, isReading in ipairs({ false, true }) do
  local at = isReading and ", while the player reads" or ""
  local game = open({ unloaded = { SILK } })
  game.loot(SILK, 4)
  for index = 1, 7 do game.lootCoins(index) end
  game.loot(SILK, 1)
  game.pass(1)
  game.loot(SWORD)
  game.loot(SILK, 2)
  if isReading then game.point(2) end
  local before, tooltip, tooltips = game.lines(), game.tooltip(), game.countTooltips()
  game.takeWork()
  game.flashes()
  game.arrive(SILK)
  expectEqual("rows drawn for the price" .. at, (game.takeWork()), 2)
  expectEqual("the lines after the price" .. at, game.rows(), describeTop(game))
  expectEqual("the newest after the price" .. at, game.rows(1, 3),
    "12:00:01 Silk Cloth x2 | 3s\n12:00:01 Gladius | 1g\n12:00:00 Silk Cloth | 1s 50c")
  for element, line in pairs(before) do -- the two that were drawn have their old frame too
    expectEqual("the frame of a line" .. at, game.lines()[element].row, line.row)
    line.writes = game.lines()[element].writes
  end
  expectEqual("the places after the price" .. at, game.countKept(before), "10 moved by 0")
  expectEqual("the price lights nothing up" .. at, game.flashes(), "")
  expectEqual("the tooltip after the price" .. at, game.tooltip(), tooltip)
  expectEqual("the tooltip was not made anew" .. at, game.countTooltips(), tooltips)
  expectEqual("the sum after the price" .. at, game.top():match("^[^|]+"), "1g 10s 78c ")
  game.scroll(1)
  expectEqual("the line that was out of sight" .. at, game.row(10), "12:00:00 Silk Cloth x4 | 6s")
end

-- Two lines with the same text, here one in sight and one below it. Both get their value, each its own.
do
  local game = open({ unloaded = { SILK }, hasTSM = true })
  game.loot(SILK)
  for index = 1, 9 do game.lootCoins(index) end
  game.loot(SILK)
  local lines = game.session().lines
  expectEqual("the same text", lines[1], lines[11])
  game.arrive(SILK)
  expectEqual("the first of the same", game.row(1), "12:00:00 Silk Cloth | 1s 50c | 2s 85c")
  game.scroll(1)
  expectEqual("the last of the same", game.row(10), "12:00:00 Silk Cloth | 1s 50c | 2s 85c")
  expectEqual("the sum of the same", game.top():match("^[^|]+| [^|]+"), "3s 45c | Auction 6s 15c ")
end
do -- The price is there when the second one is looted, before the game has reported it: both are counted at once.
  local game = open({ unloaded = { SILK } })
  game.loot(SILK)
  game.unloaded[SILK] = nil
  game.takeWork()
  game.loot(SILK)
  expectEqual("counted at once", game.rows(), "12:00:00 Silk Cloth | 1s 50c\n12:00:00 Silk Cloth | 1s 50c")
  expectEqual("rows drawn for both", (game.takeWork()), 2)
  game.arrive(SILK)
  expectEqual("nothing is left to draw", (game.takeWork()), 0)
end

-- "Midnight with the list open": the new line, the new day and, the first time, the old day. The others stay.
do
  local game = open()
  game.pass(12 * 3600 - 5)
  for index = 1, 5 do game.lootCoins(index) end
  game.pass(10)
  local before = game.lines()
  game.takeWork()
  game.flashes()
  game.lootCoins(6)
  expectEqual("the first midnight", game.rows(1, 4),
    "12/22/26\n00:00:05 Coins | 6c\n12/21/26\n23:59:55 Coins | 5c")
  expectEqual("the lines of the first midnight", game.rows(), describeTop(game))
  expectEqual("rows drawn at the first midnight", (game.takeWork()), 3)
  expectEqual("the others at the first midnight", game.countKept(before), "5 moved by 72")
  expectEqual("what lights up at midnight", game.flashes(), "2")
  before = game.lines()
  game.lootCoins(7)
  expectEqual("the next one of that day", game.rows(1, 3), "12/22/26\n00:00:05 Coins | 7c\n00:00:05 Coins | 6c")
  expectEqual("rows drawn for the next one", (game.takeWork()), 1)
  expectEqual("the day stands still", game.lines()[next(before)] ~= nil, true)
  expectEqual("what lights up below a day", game.flashes(), "2")
  game.pass(DAY)
  game.takeWork()
  game.lootCoins(8)
  expectEqual("rows drawn at the second midnight", (game.takeWork()), 2)
  expectEqual("the lines of the second midnight", game.rows(), describeTop(game))
end

-- The oldest line goes, with its day if it was the last one of that. If then all are of one day, no day is named.
do
  local game = open()
  game.lootCoins(1)
  game.pass(DAY)
  game.lootCoins(2)
  game.pass(DAY)
  for index = 3, 1000 do game.lootCoins(index) end
  expectEqual("three days", game.row(1), "12/23/26")
  game.lootCoins(1001)
  game.scroll(2000)
  expectEqual("two days are left", game.rows(game.countRows() - 2),
    "12:00:00 Coins | 3c\n12/22/26\n12:00:00 Coins | 2c")
  game.scroll(-2000)
  local before = game.lines()
  game.takeWork()
  game.lootCoins(1002)
  expectEqual("one day is left", game.rows(1, 2), "12:00:00 Coins | 10s 2c\n12:00:00 Coins | 10s 1c")
  -- The new line gets the place of the day, so nothing else moves.
  expectEqual("rows drawn without the day", (game.takeWork()), 1)
  expectEqual("the others without the day", game.countKept(before), "9 moved by 0")
  game.scroll(2000)
  expectEqual("the oldest of one day", game.rows(game.countRows()), "12:00:00 Coins | 3c")
end

-- "Reading a tooltip": line, tooltip and strip stay, also when the game builds the tooltip anew, and the sums go on.
-- Then the lines come in, in each of the ways, once and in their order.

local NEW_ITEMS = "12:00:09 Gladius | 1g\n12:00:09 Coins | 2s"
for name, way in pairs({
  ["the mouse leaves a line"] = { row = 3, leave = function(game) game.pointAway() end },
  ["the mouse leaves the empty part"] = { row = "list", down = 100, count = 4,
    leave = function(game) game.pointAway() end },
  ["the wheel goes to the top, and the mouse leaves"] = { row = 3, scroll = 4, leave = function(game)
    game.scroll(-4)
    game.nextFrame()
    game.nextTimers()
    expectEqual("at the top with the mouse on it", game.new(), "2 new")
    game.pointAway()
  end },
  ["the scroll bar goes to the top"] = { scroll = 4, leave = function(game) game.scroll(-4) end },
  ["a click"] = { scroll = 4, isAtOnce = true, leave = function(game)
    game.pointAtNew(true)
    game.takeSounds()
    game.clickNew()
    expectEqual("the sound of the click", game.takeSounds(), "scroll")
  end },
}) do
  for _, leavesAtOnce in ipairs({ false, true }) do
    local at = ", " .. name .. (leavesAtOnce and ", heard at once" or "")
    local game = open({ hasTSM = true })
    game.leavesAtOnce = leavesAtOnce
    for index = 1, way.count or 15 do game.loot(index % 2 == 0 and SWORD or SILK) end
    game.pass(9)
    if way.scroll then game.scroll(way.scroll) end
    if way.row then game.point(way.row, 0, way.down) end
    local before, rows, lit = game.lines(), game.rows(), game.lit()
    local tooltip, tooltips, top = game.tooltip(), game.countTooltips(), game.top()
    expectEqual("the tooltip before" .. at, tooltip ~= "", type(way.row) == "number")
    game.takeWork()
    game.flashes()
    game.lootCoins(200)
    expectEqual("one waits" .. at, game.new(), "1 new")
    game.loot(SWORD)
    game.nextFrame()
    game.nextTimers()
    expectEqual("two wait" .. at, game.new(), "2 new")
    expectEqual("the lines while they wait" .. at, game.rows(), rows)
    expectEqual("rows drawn while they wait" .. at, (game.takeWork()), 0)
    expectEqual("the frames while they wait" .. at, game.countKept(before),
      ("%d moved by 0"):format(way.count or 10))
    expectEqual("the strip while they wait" .. at, game.lit(), lit)
    expectEqual("the tooltip while they wait" .. at, game.tooltip(), tooltip)
    expectEqual("the tooltip is not made anew" .. at, game.countTooltips(), tooltips)
    game.updateTooltip()
    expectEqual("the tooltip built anew by the game" .. at, game.tooltip(), tooltip)
    assert(game.top() ~= top, "the sums stand still" .. at)
    expectEqual("the sums" .. at, game.top():match("^[^|]+"), way.count and "3g 5s " or "8g 14s ")
    expectEqual("nothing lights up yet" .. at, game.flashes(), "")

    way.leave(game)
    if not way.isAtOnce then
      expectEqual("not before the next frame" .. at, game.new(), "2 new")
      game.nextTimers()
    end
    expectEqual("nothing waits any more" .. at, game.new(), "")
    expectEqual("the lines have come in" .. at, (game.rows(1, 2):gsub(" | [^|\n]+%f[\n%z]", "")), NEW_ITEMS)
    expectEqual("what lights up" .. at, game.flashes(), "1 2")
    game.scroll(100)
    expectEqual("the last line" .. at, game.row(game.countRows()), "12:00:00 Silk Cloth | 1s 50c | 2s 85c")
    expectEqual("how many lines there are" .. at, #game.session().lines, (way.count or 15) + 2)
    game.scroll(-100)
    game.pointAway()
    game.nextTimers()
    expectEqual("they came in once" .. at, game.rows(3, 3), "12:00:00 "
      .. (way.count and "Gladius | 1g | 24g" or "Silk Cloth | 1s 50c | 2s 85c"))
    expectEqual("nothing lights up again" .. at, game.flashes(), "")
    expectEqual("no timer goes on" .. at, game.nextTimers(), 0)
  end
end

-- The list at a piece of the bar lies over a line of this window. With the mouse on it nobody reads here, so a new line
-- comes in at once. With the mouse on the line itself it waits.
for _, isOpen in ipairs({ true, false }) do
  local game = open({ hasTSM = true }) -- with two columns that list is wider than the tracker
  for _ = 1, 5 do game.loot(SILK) end
  local window, tracker = game.GoldStacksLoot, game.GoldStacksTracker
  game.drag(window, tracker:GetRight() + 8, SCREEN_HEIGHT - tracker:GetTop())
  local list = isOpen and game.openPiece()
  local row = window.list.getRows()[2]
  local right = tracker:GetRight() + 20 - (row:GetLeft() + row:GetRight()) / 2 -- to a place near its left end
  game.point(2, right)
  if list then
    assert(list:GetRight() > row:GetLeft() + 12 and list:GetTop() > row:GetTop() and list:GetBottom() < row:GetBottom(),
      "the list at the bar does not lie over this line")
    assert(list.strata == "HIGH" and window.strata == "MEDIUM", "the list at the bar lies below this window")
    game.cover(true)
  end
  game.loot(SWORD)
  game.nextTimers()
  local name = isOpen and "on the list at the bar" or "on a line"
  expectEqual("what waits with the mouse " .. name, game.new(), isOpen and "" or "1 new")
  expectEqual("how many lines with the mouse " .. name, game.countRows(), isOpen and 6 or 5)
end

-- "Scrolled down", how "3 new" looks and where it stands: 17 for the arrow, 5, and 5 letters of 5, 6 more on each side
-- for the strip. In the line of the heads, which begins at 20 + 8 + 26 + 16 + 14 + 8 and is 18 high, and 24 to click.
-- At 200% it begins at 20 + 8 + 50 + 28 + 24 + 8 and is 28 high.
do
  local game = open()
  for index = 1, 30 do game.lootCoins(index) end
  game.scroll(7)
  local rows = game.rows()
  for index = 31, 33 do game.lootCoins(index) end
  expectEqual("scrolled down", game.new() .. "\n" .. game.rows(), "3 new\n" .. rows)
  expectEqual("at rest", game.newLook(), "minimal-scrollbar-small-arrow-top, gold")
  game.pointAtNew(true)
  expectEqual("pointed at", game.newLook(), "minimal-scrollbar-small-arrow-top-over, white, strip")
  game.nextTimers()
  game.holdNew(true)
  expectEqual("held", game.newLook(), "minimal-scrollbar-small-arrow-top-down, white, strip")
  game.holdNew(false)
  expectEqual("let go", game.newLook(), "minimal-scrollbar-small-arrow-top-over, white, strip")
  expectEqual("the place", game.newPlace(), "-6 92 59 18, arrow 0 95.5 17 11, text 22 96 25 10, click 24")
  game.set("scale", 2)
  expectEqual("the Text Size lets them in", game.new() .. "\n" .. game.rows(), "\n" .. describeTop(game))
  game.scroll(7)
  for index = 34, 36 do game.lootCoins(index) end
  expectEqual("the place at 200%", game.newPlace(), "-6 138 84 28, arrow 0 146.5 17 11, text 22 142 50 20, click 28")
  game.pointAtNew(true)
  game.clickNew()
  expectEqual("the top after the click", game.rows(), describeTop(game))
  expectEqual("three light up", game.flashes(), "1 2 3")
  game.scroll(7)
  game.pointAtNew(false)
  game.lootCoins(37)
  expectEqual("at rest when it comes again", game.newLook(), "minimal-scrollbar-small-arrow-top, gold")
end

-- "Reset while lines wait", and closed and opened while they wait
do
  local game = open()
  for index = 1, 12 do game.lootCoins(index) end
  game.pass(60)
  game.scroll(2)
  for index = 13, 15 do game.lootCoins(index) end
  local expected = describeTop(game)
  game.clickList()
  game.clickList()
  expectEqual("opened again", game.new() .. "\n" .. game.rows(), "\n" .. expected)
  game.scroll(2)
  for index = 16, 18 do game.lootCoins(index) end
  expectEqual("three wait before Reset", game.new(), "3 new")
  expected = describeTop(game)
  game.press("Reset")
  expectEqual("Reset lets them in", game.new() .. "\n" .. game.rows(), "\n" .. expected)
  expectEqual("the saved session has them", #game.entry(1).lines, 18)
  -- The next session begins from nothing, and a saved one shows no "new".
  game.press("Start")
  game.scroll(2)
  game.lootCoins(5)
  expectEqual("beside a saved session", game.new() .. "\n" .. game.top():match("^[^|]+"), "\n1s 71c ")
  game.clickList()
  expectEqual("the next session", game.new() .. "\n" .. game.rows(), "\n12:01:00 Coins | 5c")
end

-- Pause and Resume let nothing in, and the list stays where it is.
do
  local game = open()
  for index = 1, 12 do game.lootCoins(index) end
  game.scroll(2)
  game.lootCoins(13)
  local rows = game.rows()
  game.press("Pause")
  expectEqual("paused while one waits", game.new() .. "\n" .. game.rows(), "1 new\n" .. rows)
  game.press("Resume")
  game.lootCoins(14)
  expectEqual("resumed while one waits", game.new() .. "\n" .. game.rows(), "2 new\n" .. rows)
  game.scroll(-2)
  game.nextTimers()
  expectEqual("both have come in", game.rows(), describeTop(game))
end

-- More than ten and more than 1,000 that wait: everything is drawn anew, and what is in sight of them lights up.
for count, flashes in pairs({
  [10] = "1 2 3 4 5 6 7 8 9 10", [11] = "1 2 3 4 5 6 7 8 9 10", [1005] = "1 2 3 4 5 6 7 8 9 10",
}) do
  local game = open()
  game.lootCoins(77)
  game.lootCoins(88)
  game.point(1)
  local before = game.lines()
  for index = 1, count do game.lootCoins(index) end
  expectEqual(count .. " wait", game.new(), count .. " new")
  expectEqual("the lines while they wait, " .. count, game.countKept(before), "2 moved by 0")
  game.flashes()
  game.takeWork()
  game.takeClientWork()
  game.pointAway()
  game.nextTimers()
  expectEqual(count .. " have come in", game.rows(), describeTop(game))
  expectEqual("what lights up of them, " .. count, game.flashes(), flashes)
  expectEqual("rows drawn for them, " .. count, (game.takeWork()), 10)
  expectEqual("what the client does for them, " .. count, table.concat({ game.takeClientWork() }, " "), "1 1")
  expectEqual("the note, " .. count, game.note(), count > 1000 and CUT or "")
  game.scroll(2000)
  expectEqual("the oldest, " .. count, game.row(10), count > 1000 and "12:00:00 Coins | 6c" or "12:00:00 Coins | 77c")
end

-- "The mouse on an empty list": nothing in it could move, so the first line comes in at once. The next one waits, also
-- in a list that is too short to scroll.
for name, loot in pairs({
  ["12:00:00 Coins | 5c"] = function(game) game.lootCoins(5) end,
  ["12:00:00 Silk Cloth x3 | Loading..."] = function(game) game.loot(SILK, 3) end,
}) do
  for _, leavesAtOnce in ipairs({ false, true }) do
    local game = open({ unloaded = { SILK } })
    game.leavesAtOnce = leavesAtOnce
    game.point("list")
    expectEqual("the empty list under the mouse", game.sentence(), NOTHING_YET)
    loot(game)
    expectEqual("the first line, at once", (game.rows():gsub("Loading... x3", "Silk Cloth x3")), name)
    expectEqual("nothing is said to be new", game.new() .. game.sentence(), "")
    expectEqual("the first line lights up", game.flashes(), "1")
    game.nextFrame()
    game.nextTimers()
    local rows = game.rows()
    game.lootCoins(6)
    expectEqual("the second one waits", game.new() .. "\n" .. game.rows(), "1 new\n" .. rows)
    game.pointAway()
    game.nextTimers()
    expectEqual("the second one", game.new() .. game.row(1), "12:00:00 Coins | 6c")
    game.pass(60)
    game.press("Reset")
    game.press("Start")
    game.clickList()
    game.point("list")
    game.lootCoins(7)
    expectEqual("the first line of the next session", game.new() .. game.rows(), "12:01:00 Coins | 7c")
  end
end

do -- TSM comes while the mouse is on an empty list: the second column does not have to wait either.
  local game = open({ hasTSM = "without prices" })
  game.point("list")
  game.givePrices()
  game.pass(10)
  expectState("TSM comes to an empty list", game, "0c | Auction 0c | Running | Started 12/21/26, 12:00:00",
    NOTHING_YET, "")
end

-- No column gets narrower, and a wider one waits too: a new line and a price that needs it. 123,456g 78s 90c has
-- 16 letters of 7, five more than there is room for.
do
  ITEMS[11] = { name = "Shadowfang", quality = 4, price = 1234567890, bind = NONE }
  local wider = WIDTH + 5 * 7 .. " " .. HEIGHT
  local game = open()
  game.lootCoins(5)
  game.point(1)
  game.loot(11)
  expectEqual("a wide line waits", game.size() .. " " .. game.new(), WIDTH .. " " .. HEIGHT .. " 1 new")
  game.pointAway()
  game.nextTimers()
  expectEqual("the column gets wider with it", game.size() .. " " .. game.row(1),
    wider .. " 12:00:00 Shadowfang | 123,456g 78s 90c")
  expectEqual("the wide line lights up", game.flashes(), "1")
  game.expectFit("a wider column")
  for index = 1, 1000 do game.lootCoins(index) end
  assert(not table.concat(game.session().lines, "\n"):find("item:11", 1, true), "the wide line is still there")
  expectEqual("the column stays", game.size(), wider)
  game.takeWork()
  game.loot(11)
  expectEqual("the next one has room", (game.takeWork()), 1)

  game = open({ unloaded = { 11, SILK } })
  game.loot(SILK)
  game.loot(11)
  game.lootCoins(5)
  game.point(3)
  local before = game.lines()
  game.takeWork()
  game.arrive(11)
  expectEqual("a price without room waits", game.size() .. "\n" .. game.rows(), WIDTH .. " " .. HEIGHT
    .. "\n12:00:00 Coins | 5c\n12:00:00 Shadowfang | Loading...\n12:00:00 Loading... | Loading...")
  expectEqual("the lines around it", game.countKept(before, 2), "2 moved by 0")
  game.arrive(SILK)
  expectEqual("another price comes meanwhile", game.row(3), "12:00:00 Silk Cloth | 1s 50c")
  expectEqual("nothing is new", game.new(), "")
  game.pointAway()
  game.nextTimers()
  expectEqual("its value with the wider column", game.size() .. "\n" .. game.rows(), wider .. "\n" .. describeTop(game))
  expectEqual("nothing is new, so nothing lights up", game.flashes(), "")
  game.takeWork()
  game.lootCoins(6)
  expectEqual("the next line is one row again", (game.takeWork()), 1)

  -- At its top and without the mouse the column gets wider at once.
  game = open({ unloaded = { 11 } })
  game.loot(11)
  game.arrive(11)
  expectEqual("at once", game.size() .. " " .. game.row(1), wider .. " 12:00:00 Shadowfang | 123,456g 78s 90c")
  ITEMS[11] = nil
end

-- TSM gets its prices while the player reads: the second column waits as well. Nobody has clicked. A saved session too
for _, isSaved in ipairs({ false, true }) do
  local at = isSaved and ", a saved session" or ""
  local game = open({ hasTSM = "without prices" })
  for index = 1, 15 do game.lootCoins(index) end
  if isSaved then
    game.pass(60)
    game.press("Reset")
    game.entry(1).secondMore = 0
    game.press("Start")
  end
  game.scroll(3)
  game.point(2)
  local before = game.lines()
  game.takeWork()
  game.givePrices()
  game.pass(10)
  game.lootCoins(16)
  expectEqual("the lines when TSM comes" .. at, game.countKept(before), "10 moved by 0")
  expectEqual("rows drawn when TSM comes" .. at, (game.takeWork()), 0)
  expectEqual("the head when TSM comes" .. at, game.heads(), "Sell Price")
  expectEqual("what waits when TSM comes" .. at, game.new(), isSaved and "" or "1 new")
  game.scroll(-3)
  game.pointAway()
  game.nextTimers()
  expectEqual("the second column" .. at, game.heads() .. "\n" .. game.row(1), "Vendor | Auction\n"
    .. (isSaved and "12:00:00 Coins | 15c | 15c" or "12:00:10 Coins | 16c | 16c"))
  expectEqual("what lights up with it" .. at, game.flashes(), isSaved and "" or "1")
  game.takeWork()
  game.lootCoins(17)
  expectEqual("the next line after TSM came" .. at, (game.takeWork()), isSaved and 0 or 1)
end

-- TSM is found in the middle of a loot message, which draws the list anew: the line comes in once.
for _, isTrackerOpen in ipairs({ true, false }) do
  for _, loot in ipairs({ "lootCoins", "loot" }) do
    local game = open({ hasTSM = "without prices" })
    game.lootCoins(3)
    if not isTrackerOpen then game.type("") end
    game.givePrices()
    game[loot](loot == "loot" and SILK or 5)
    expectEqual("TSM comes with a line, " .. loot .. (isTrackerOpen and "" or ", without the tracker"), game.rows(),
      (loot == "loot" and "12:00:00 Silk Cloth | 1s 50c | 2s 85c" or "12:00:00 Coins | 5c | 5c")
        .. "\n12:00:00 Coins | 3c | 3c")
    game.lootCoins(7)
    expectEqual("the next line, " .. loot, game.row(1) .. game.countRows(), "12:00:00 Coins | 7c | 7c3")
  end
end

-- The switch for TSM while lines wait: the columns change at once, and the list starts at its top.
do
  local game = open({ hasTSM = true })
  for index = 1, 12 do game.lootCoins(index) end
  game.scroll(2)
  game.lootCoins(13)
  game.switchTSM(false)
  expectEqual("the switch lets them in", game.new() .. "\n" .. game.rows(), "\n" .. describeTop(game))
  game.lootCoins(14)
  expectEqual("the one after the switch", game.rows(), describeTop(game))
end

-- A line that is no longer kept while the player reads at the end of the list. It goes when the others come in.
do
  local game = open({ unloaded = { SILK } })
  game.loot(SILK)
  for index = 2, 1000 do game.lootCoins(index) end
  game.scroll(2000)
  game.lootCoins(1001)
  game.arrive(SILK)
  expectEqual("cut while the player reads", game.row(10), "12:00:00 Silk Cloth | Loading...")
  expectEqual("the sum has it", game.session().items, 150)
  game.clickNew()
  game.scroll(2000)
  expectEqual("gone with the next one", game.row(10), "12:00:00 Coins | 2c")
end

-- Returns what gives a number from 1 to count, the same ones everywhere, unlike math.random.
local function newRandom(seed)
  return function(count)
    seed = (seed * 16807) % 2147483647
    return seed % count + 1
  end
end

-- A whole evening at random: loot of every kind, prices that come late, pauses, midnights, the mouse on the lines, on
-- the empty part and away, the wheel, the scroll bar and the click. While the player reads, nothing moves. As soon as
-- they stop, the list shows what the session has, each line once and with its value.
do
  local random = newRandom(20261227)
  local readCount, letInCount = 0, 0
  for evening = 1, 30 do
    local game = open({ unloaded = { SILK, SWORD, DUST, EAR, SKULL } })
    game.leavesAtOnce = evening % 2 == 0
    if evening % 3 == 0 then game.type("") end
    local isPaused, onList, expectedNew = false, false, 0
    for step = 1, 120 do
      local at = ("evening %d, step %d"):format(evening, step)
      local before, tooltips = game.lines(), game.countTooltips()
      local isReading, linesBefore = onList or not game.isAtTop(), #game.session().lines
      local action, mayMove = random(16), false
      if action <= 4 then
        game.lootCoins(random(20000))
      elseif action <= 7 then
        game.loot(({ SILK, SWORD, DUST, EAR, SKULL })[random(5)], random(3))
      elseif action == 8 then
        if random(3) == 1 then game.arrive(({ SILK, SWORD, DUST, EAR, SKULL })[random(5)]) end
      elseif action == 9 then
        game.pass(random(3) == 1 and 7 * 3600 or 1)
      elseif action == 10 and evening % 3 > 0 then
        game.press(isPaused and "Resume" or "Pause")
        isPaused = not isPaused
      elseif action <= 12 then
        game.point(game.countRows() > 0 and random(game.countRows()) or "list")
        onList = true
        tooltips = game.countTooltips()
      elseif action == 13 then
        game.scroll(random(12) - 6)
        mayMove = true
      elseif action == 14 and game.new() ~= "" then
        game.pointAtNew(true)
        game.nextTimers()
        if game.new() ~= "" then game.clickNew() end
        game.pointAtNew(false)
        onList, mayMove = false, true
      else
        game.pointAway()
        onList, mayMove = false, true
      end

      if linesBefore > 0 then -- the first line never waits
        expectedNew = expectedNew + #game.session().lines - linesBefore
      end
      if isReading and not mayMove then
        for element, line in pairs(before) do -- a price or a name may have been written into its own line
          local is = game.lines()[element]
          assert(is and is.row == line.row and is.top == line.top, at .. ": a line has moved")
        end
        if onList and action <= 10 then expectEqual(at .. ", the tooltip", game.countTooltips(), tooltips) end
        readCount = readCount + 1
      end
      game.nextFrame()
      game.nextTimers()
      if onList or not game.isAtTop() then
        expectEqual(at .. ", what waits", game.new(), expectedNew > 0 and expectedNew .. " new" or "")
      else
        if expectedNew > 0 then letInCount = letInCount + 1 end
        expectedNew = 0
        expectEqual(at .. ", nothing waits", game.new(), "")
        if #game.session().lines > 0 then expectEqual(at .. ", the lines", game.rows(), describeTop(game)) end
      end
    end

    -- At the end all of it, down to the last line, is as a window that opens shows it.
    game.pointAway()
    game.scroll(-1000)
    game.nextTimers()
    local pages = {}
    for page = 0, 12 do
      pages[page] = game.rows()
      game.scroll(10)
    end
    game.closeWithX()
    game.clickLoot()
    for page = 0, 12 do
      expectEqual(("evening %d, page %d"):format(evening, page), pages[page], game.rows())
      game.scroll(10)
    end
  end
  assert(readCount > 500 and letInCount > 100, ("too little was played: %d, %d"):format(readCount, letInCount))
end

-- "Lists of the last 20 sessions". The first entry stands on top.
local function twentyLists(count)
  local entries = {}
  for index = 1, count or 20 do
    entries[index] = newEntry({ startedAt = HOUR_AGO - index * 60, copper = 1000 + index,
      lines = index <= 20 and { HOUR_AGO - index * 60 .. " " .. 1000 + index } or nil })
  end
  return entries
end
local function countLists(game)
  local count = 0
  for _, entry in ipairs(game.history()) do count = count + (entry.lines and 1 or 0) end
  return count
end
for name, case in pairs({
  -- startedAt: of the session that is saved. lost: the place of the entry that then has no list
  ["the 21st session"] = { place = 1, lost = 21 },
  ["started long ago"] = { startedAt = HOUR_AGO - 2 * DAY, place = 21, lost = 20 },
}) do
  local game = openHistoryWith(twentyLists(19))
  game.press("Start")
  game.session().startedAt = HOUR_AGO - DAY -- the 20th, whose loot stays in the window
  game.lootCoins(1020)
  game.pass(60)
  game.press("Reset")
  game.clickList()
  game.press("Start")
  game.session().startedAt = case.startedAt or NOON
  game.lootCoins(700)
  expectEqual("its list before " .. name, game.rows(), "12:00:00 Coins | 10s 20c")
  game.pass(60)
  game.press("Reset")
  expectEqual("lists after " .. name, countLists(game), 20)
  -- The window draws anew too if the session that it shows has just lost its list.
  expectState("it is shown, " .. name, game, "10s 20c | Westfall | 12/20/26 1 Min Anna", DROPPED, "")
  expectEqual("it is still the one, " .. name, game.isLootOpen(case.lost), true)
  game.askToDeleteSaved(case.lost)
  expectEqual("the question about it, " .. name, game.box.text:match("^[^\n]+"), "Delete this session?")
  game.askToDeleteSaved(case.place)
  expectEqual("the question about the new one, " .. name, game.box.text:match("^[^\n]+"),
    "Delete this session and its loot list?")
  game.openSaved(case.place)
  expectEqual("the new one has its list, " .. name, game.rows(), "12:01:00 Coins | 7s")
end
do -- One with nothing but loot that no vendor buys counts for the 20 like any other.
  local game = openHistoryWith(twentyLists())
  game.press("Start")
  game.loot(EAR)
  game.pass(60)
  game.press("Reset")
  expectEqual("sessions after one that is worth nothing", #game.history(), 21)
  expectEqual("lists after one that is worth nothing", countLists(game), 20)
  expectEqual("the oldest one has lost its list", game.entry(21).isDropped, true)
  game.openSaved(1)
  expectEqual("the one that is worth nothing", game.rows(), "12:00:00 Raptor Ear | No sell price")
end
do -- "One in between is deleted": 25 sessions, of which 20 have a list
  local game = openHistoryWith(twentyLists(25))
  game.askToDeleteSaved(3)
  game.box.press("Delete")
  expectEqual("lists while one is missing", countLists(game), 19)
  game.press("Start")
  game.lootCoins(700)
  game.pass(60)
  game.press("Reset")
  expectEqual("lists after one was deleted", countLists(game), 20)
  for place = 1, 20 do
    game.openSaved(place)
    expectEqual("a list after one was deleted, place " .. place, game.countRows(), 1)
  end
  game.openSaved(21)
  expectEqual("one that never had a list", game.sentence(), NO_LIST)
end

-- Another dungeon begins a new session, and the window goes on with it.

-- A session that runs in Stratholme, with the list open beside the tracker, or as many saved sessions as twentyLists
-- makes and the history open
local function openInStratholme(options, count)
  local game = count and openHistoryWith(twentyLists(count), options) or newGame(options)
  game.instance = { "Stratholme", "party" }
  game.press("Start")
  if not count then game.clickList() end
  return game
end

for _, hasTSM in ipairs({ false, true }) do -- "Another dungeon"
  local at = hasTSM and " with TSM" or ""
  local game = openInStratholme({ hasTSM = hasTSM })
  local none = "0c" .. (hasTSM and " | Auction 0c" or "")
  game.pass(10)
  game.lootCoins(300)
  game.loot(SILK, 2)
  game.pass(590)
  local rows = game.rows()
  game.takeSounds()
  game.enter("Scholomance")
  expectState("another dungeon" .. at, game, none .. " | Running | Started 12/21/26, 12:10:00", NOTHING_YET, "", "")
  expectEqual("another dungeon, the button" .. at, game.button(), "Down, gold, moved by 1, framed")
  expectEqual("another dungeon, sounds" .. at, game.takeSounds(), "")
  expectEqual("another dungeon, the saved session is not shown" .. at, game.isLootOpen(1), false)
  game.pass(3)
  game.lootCoins(500)
  expectEqual("loot in another dungeon" .. at, game.rows(), "12:10:03 Coins | 5s" .. (hasTSM and " | 5s" or ""))
  game.openHistory()
  game.openSaved(1)
  expectEqual("the loot of the last dungeon" .. at, game.rows(), rows)
  expectEqual("the last dungeon" .. at, game.top():match("Stratholme"), "Stratholme")
end

-- "Another dungeon while reading": one line waits at the door, and two come after it. leave: how the reading ends
for name, way in pairs({
  ["the mouse on a line"] = { row = 3, leave = function(game) game.pointAway() end },
  ["scrolled down"] = { scroll = 4, leave = function(game) game.scroll(-4) end },
  ["scrolled down, the mouse on a line"] = { scroll = 4, row = 3, leave = function(game)
    game.pointAtNew(true)
    game.clickNew()
  end },
  ["the click on Pause"] = { scroll = 4, leave = function(game)
    game.press("Pause")
    game.press("Resume")
  end },
}) do
  for _, hasTSM in ipairs({ false, true, "without prices" }) do -- the last one gets them after the door
    local at = (", %s, TSM %s"):format(name, tostring(hasTSM))
    local game = openInStratholme({ hasTSM = hasTSM })
    for index = 1, 15 do game.loot(index % 2 == 0 and SWORD or SILK) end
    game.pass(600)
    if way.scroll then game.scroll(way.scroll) end
    if way.row then game.point(way.row) end
    game.lootCoins(100)
    expectEqual("one waits at the door" .. at, game.new(), "1 new")
    local before, top, tooltip, tooltips = game.lines(), game.top(), game.tooltip(), game.countTooltips()
    local lit, size, sentence = game.lit(), game.size(), game.sentence() .. game.note()
    expectEqual("the tooltip at the door" .. at, tooltip ~= "", way.row ~= nil)
    game.takeWork()
    game.flashes()
    local function expectSame(what)
      what = what .. at
      expectEqual(what .. ", the lines", game.countKept(before), "10 moved by 0")
      expectEqual(what .. ", rows drawn", (game.takeWork()), 0)
      expectEqual(what .. ", the top", game.top(), top)
      expectEqual(what .. ", the tooltip", game.tooltip(), tooltip)
      expectEqual(what .. ", tooltips made anew", game.countTooltips(), tooltips)
      expectEqual(what .. ", the strip", game.lit(), lit)
      expectEqual(what .. ", the size", game.size(), size)
      expectEqual(what .. ", sentence and note", game.sentence() .. game.note(), sentence)
      expectEqual(what .. ", what lights up", game.flashes(), "")
      expectEqual(what .. ", the button", game.button(), "Down, gold, moved by 1, framed")
    end

    game.enter("Scholomance")
    expectEqual("nothing of the new session at the door" .. at, game.new(), "")
    expectSame("at the door")
    for _ = 1, 3 do game.pass(1) end
    expectSame("three seconds later")
    game.lootCoins(200)
    game.loot(SWORD)
    expectEqual("two of the new session" .. at, game.new(), "2 new")
    expectSame("with new loot")
    if hasTSM == "without prices" then
      game.givePrices()
      game.pass(10) -- the tracker finds out
      expectEqual("two of the new session, when TSM comes" .. at, game.new(), "2 new")
      expectSame("when TSM comes")
    end

    way.leave(game)
    game.nextTimers()
    expectEqual("nothing waits any more" .. at, game.new(), "")
    local rows = hasTSM == true and { " | 1g | 24g", " | 2s | 2s" } or hasTSM and { " | 1g | 1g", " | 2s | 2s" }
      or { " | 1g", " | 2s" }
    expectEqual("the new session" .. at, game.rows(),
      ("12:10:03 Gladius%s\n12:10:03 Coins%s"):format(unpack(rows)))
    expectEqual("the sum of the new session" .. at, game.top():match("^[^|]+"), "1g 2s ")
    expectEqual("the saved session has the line that waited" .. at, #game.entry(1).lines .. " "
      .. game.entry(1).lines[16]:match("%S+$"), "16 100")
    expectEqual("lines of the new session" .. at, #game.session().lines, 2)
    game.lootCoins(300)
    expectEqual("the next line comes in" .. at, game.row(1):match("^[^|]+") .. game.new(),
      hasTSM == "without prices" and "12:10:13 Coins " or "12:10:03 Coins ")
  end
end

do -- A second door while the player still reads: only what the last session has counts.
  local game = openInStratholme()
  for _ = 1, 15 do game.loot(SILK) end
  game.pass(600)
  game.scroll(4)
  local before, top = game.lines(), game.top()
  game.enter("Scholomance")
  game.lootCoins(200)
  game.pass(100)
  expectEqual("before a second door", game.new(), "1 new")
  game.enter("Dire Maul")
  expectEqual("at a second door", game.new(), "")
  game.lootCoins(300)
  game.lootCoins(400)
  expectEqual("after a second door", game.new(), "2 new")
  expectEqual("the lines after a second door", game.countKept(before), "10 moved by 0")
  expectEqual("the top after a second door", game.top(), top)
  game.scroll(-4)
  game.nextTimers()
  expectEqual("the session of the second door", game.rows(), "12:11:40 Coins | 4s\n12:11:40 Coins | 3s")
  expectEqual("the saved sessions", #game.history(), 2)
end

-- Paused at the door: the list stays as it is, and the click on "Start" brings the new session in at once, also while
-- the player reads. A saved session in the list stays after the click too.
for name, read in pairs({
  ["nobody reads"] = function() end, ["the mouse on a line"] = function(game) game.point(3) end,
  ["scrolled down"] = function(game) game.scroll(4) end,
}) do
  for _, hasTSM in ipairs({ false, true }) do
    local at = (", %s, TSM %s"):format(name, tostring(hasTSM))
    local game = openInStratholme({ hasTSM = hasTSM })
    for _ = 1, 15 do game.loot(SILK) end
    game.pass(600)
    game.press("Pause")
    read(game)
    local rows, top = game.rows(), game.top()
    game.enter("Scholomance")
    for _ = 1, 3 do game.pass(1) end
    expectEqual("paused in another dungeon, the lines" .. at, game.rows(), rows)
    expectEqual("paused in another dungeon, the top" .. at, game.top(), top)
    game.press("Start")
    expectState("Start in another dungeon" .. at, game,
      "0c" .. (hasTSM and " | Auction 0c" or "") .. " | Running | Started 12/21/26, 12:10:03", NOTHING_YET, "", "")
    expectEqual("Start in another dungeon, the button" .. at, game.button(), "Down, gold, moved by 1, framed")
    expectEqual("Start in another dungeon, what waits" .. at, game.new(), "")
    expectEqual("Start in another dungeon, lines of the entry" .. at, #game.entry(1).lines, 15)
  end
end
do
  local game = openInStratholme()
  game.lootCoins(800)
  game.pass(600)
  game.press("Reset")
  game.press("Start")
  game.lootCoins(700)
  game.pass(600)
  game.press("Pause")
  local rows, top = game.rows(), game.top()
  game.enter("Scholomance")
  game.press("Start")
  expectEqual("Start in another dungeon, how many are saved", #game.history(), 2)
  expectEqual("Start in another dungeon, a saved session", game.rows() .. game.top(), rows .. top)
  expectEqual("Start in another dungeon, it is still the one", game.isLootOpen(2), true)
end

-- "Reading a saved session in another dungeon", here the one that loses its list there, with a note below its lines.
for _, isReading in ipairs({ false, true }) do
  do
    local at = isReading and ", the mouse on its line" or ", without the mouse"
    local game = openInStratholme(nil, 20)
    game.entry(20).isCut = true
    game.openSaved(20)
    game.pointAway()
    if isReading then game.point(1) end
    game.lootCoins(700)
    game.pass(600)
    local function describeAll()
      return table.concat({ game.top(), game.rows(), game.note(), game.sentence(), game.new(), game.tooltip(),
        game.lit(), game.button(), game.size() }, "\n")
    end
    expectEqual("the note of a saved session" .. at, game.note(), CUT)
    game.takeWork()
    local before = describeAll()
    game.enter("Scholomance")
    game.pass(3)
    game.lootCoins(100)
    expectEqual("the saved session that has lost its list" .. at,
      tostring(game.entry(21).isDropped) .. countLists(game), "true20")
    expectEqual("a saved session in another dungeon" .. at, describeAll(), before)
    expectEqual("rows drawn of a saved session" .. at, (game.takeWork()), 0)
    expectEqual("it is still the one" .. at, game.isLootOpen(21), true)
    if isReading then game.pointAway() end
    expectEqual("the tracker still shows it" .. at, game.readTracker(), "20s 40c per hour |  |  |  | 10s20c | Berta")
    game.closeWithX()
    game.openSaved(21)
    expectEqual("its next opening" .. at, game.sentence(), DROPPED)
  end
end

-- "Deleting another one" and "Deleting the session that is shown"
do
  local game = openHistoryWith(twentyLists(2))
  game.openSaved(1)
  expectEqual("one of two is shown", tostring(game.isLootOpen(1)) .. tostring(game.isLootOpen(2)), "truefalse")
  local top, rows = game.top(), game.rows()
  game.askToDeleteSaved(2)
  game.takeSounds()
  game.takeWork()
  game.box.press("Delete")
  expectEqual("another one was deleted", game.top() .. "\n" .. game.rows(), top .. "\n" .. rows)
  expectEqual("no line was drawn for that", (game.takeWork()), 0)
  game.askToDeleteSaved(1)
  game.box.press("Delete")
  expectEqual("this one was deleted", tostring(game.isOpen()) .. #game.history(), "false0")
  expectEqual("no sound", game.takeSounds(), "")
  expectEqual("the button after that", game.button(), AT_REST)
  game.clickList()
  expectNoSession("the list after that", game)
end

-- The list shows a saved session that the tracker does not show, because Start was pressed after its Reset. It closes
-- without a sound if that one is deleted, and stays if another one is.
do
  local game = openHistoryWith(twentyLists(1))
  game.press("Start")
  game.lootCoins(300)
  game.pass(60)
  game.press("Reset")
  game.clickList()
  game.press("Start")
  game.lootCoins(400)
  game.takeSounds()
  local rows, tracker = game.rows(), game.readTracker()
  for _, case in ipairs({ { 2, true }, { 1, false } }) do
    game.askToDeleteSaved(case[1])
    game.box.press("Delete")
    expectEqual("the list after session " .. case[1] .. " is deleted", game.isOpen(), case[2])
    if case[2] then expectEqual("its lines", game.rows(), rows) end
    expectEqual("the tracker after that", game.readTracker() .. " " .. game.button(), tracker .. " " .. AT_REST)
    expectEqual("no sound of that", game.takeSounds(), "")
  end
end

-- The session that Reset has just saved is deleted with its loot in the window: that closes without a sound, the button
-- comes out, and a click on it says that there is no session. Also if something raises an error meanwhile: the session
-- is gone for good, the other one of the two lets go all the same, and the error is handed on once.
for _, broken in ipairs({ false, "closeLoot", "clearRow" }) do
  for _, isListOpen in ipairs({ true, false }) do
    local at = (", %s, the list %s"):format(broken and broken .. " broken" or "nothing broken",
      isListOpen and "open" or "closed")
    local game = openHistoryWith(twentyLists(1), { broken = broken or nil })
    game.press("Start")
    game.lootCoins(300)
    game.pass(60)
    game.press("Reset")
    game.drag(game.GoldStacksHistory, 16, 100) -- a tracker that cannot be drawn stands in the middle of the screen
    if isListOpen then game.clickList() end
    expectEqual("before the deletion" .. at, #game.history() .. ", " .. game.button(),
      "2, " .. (isListOpen and PRESSED_IN or AT_REST))
    game.takeSounds()
    game.askToDeleteSaved(1)
    game.reported = broken and {} or nil
    game.box.press("Delete")
    if broken then
      expectEqual("errors handed on" .. at, #game.reported, 1)
      assert(game.reported[1]:find("broken by the test", 1, true), game.reported[1])
      expectEqual("the list, which is closed or cannot be" .. at, game.isOpen(), broken == "closeLoot" and isListOpen)
    end
    expectEqual("what is left in the history" .. at, #game.history() .. " " .. game.entry(1).copper, "1 1001")
    expectEqual("whose amounts the tracker has" .. at, game.getEndedEntry(), nil)
    expectEqual("no sound" .. at, game.takeSounds(), "")
    if broken ~= "clearRow" then -- without it the tracker cannot be drawn
      expectEqual("the tracker" .. at, game.readTracker(), "No session / Start one to count your gold. |  |  |  |  | ")
    end
    if not broken then
      expectEqual("the list" .. at, tostring(game.isOpen()) .. ", " .. game.button(), "false, " .. AT_REST)
      game.clickList()
      expectNoSession("a click on the button" .. at, game)
    end
    -- Whatever has failed, the next session and the next login go on as always.
    game.press("Start")
    game.lootCoins(77)
    expectEqual("the next session" .. at, game.session().coins, 77)
    game = newGame({ saved = game.leave() })
    expectEqual("after the next login" .. at, #game.history() .. " " .. game.entry(1).copper, "1 1001")
  end
end

-- The whole history is deleted with the list open. It closes without a sound if it shows one of these sessions, also
-- while the names of its items are still loading. The tracker lets go of the session that Reset has just saved.
for _, form in ipairs({ "large", "small", "closed" }) do
  for _, shown in ipairs({ 1, 2 }) do -- the one that Reset has just saved, or the one before
    local at = (", the tracker %s, the list of session %d"):format(form, shown)
    local game = openHistoryWith({}, { unloaded = { SWORD, SILK } })
    local tracker = game.GoldStacksTracker
    for place, id in ipairs({ [1] = SWORD, [2] = SILK }) do
      game.press("Start")
      game.lootCoins(300)
      game.loot(id)
      game.pass(60)
      game.press("Reset")
      if place + shown == 3 then game.clickList() end
    end
    expectEqual("the names are loading" .. at, game.rows():find("Loading...", 1, true) ~= nil, true)
    expectEqual("the list listens to them" .. at, game.listensToItems(), true)
    if form == "small" then standIns.clickArrow(tracker, "Minimize") elseif form == "closed" then game.type("") end
    game.takeSounds()
    game.askToClear()
    expectEqual("the question" .. at, game.clearBox.text, "Delete all 2 sessions in your gold history?\n\n"
      .. "They are from all your characters, and their loot lists go too. You can't undo this.")
    expectEqual("the list while it asks" .. at, game.isLootOpen(shown), true)
    game.clearBox.press("Delete")
    expectEqual("what is left" .. at, #game.history(), 0)
    expectEqual("the list" .. at, game.isOpen(), false)
    expectEqual("no sound" .. at, game.takeSounds(), "")
    expectEqual("whose amounts the tracker has" .. at, game.getEndedEntry(), nil)
    game.arrive(SWORD)
    game.arrive(SILK)
    game.nextFrame()
    game.nextTimers()
    expectEqual("the list after the names have come" .. at, game.isOpen(), false)
    expectEqual("the list listens no more" .. at, game.listensToItems(), false)
    if form == "small" then
      expectEqual("the small tracker" .. at, standIns.readWords(tracker), "No session / Start one to count your gold.")
      standIns.clickArrow(tracker, "Maximize")
    elseif form == "closed" then
      game.type("")
    end
    expectEqual("the tracker" .. at, game.readTracker(), "No session / Start one to count your gold. |  |  |  |  | ")
    expectEqual("the button" .. at, game.button(), AT_REST)
    game.clickList()
    expectNoSession("the list from the button" .. at, game)
  end
end

do -- The list of what is not deleted stays open: of a running and of a paused session, and without one.
  local game = openHistoryWith(twentyLists(3))
  game.clickList()
  game.clear()
  expectNoSession("without a session, after clearing", game)
  game.press("Start")
  game.lootCoins(300)
  for _, word in ipairs({ "Pause", "Resume" }) do
    game.press("Reset")
    expectEqual("nothing is saved in the first minute", #game.history(), 0)
    game.press("Start")
    game.lootCoins(300)
    game.pass(60)
    game.press("Reset")
    expectEqual("saved", #game.history(), 1)
    game.press("Start")
    game.lootCoins(500)
    if word == "Resume" then game.press("Pause") end
    if game.isOpen() then game.closeWithX() end -- it still shows the one before
    game.clickList()
    local top, rows, fields = game.top(), game.rows(), standIns.describe(game.session())
    game.clear()
    expectEqual("the top, and then " .. word, game.top(), top)
    expectEqual("the lines, and then " .. word, game.rows(), rows)
    expectEqual("the session, and then " .. word, standIns.describe(game.session()), fields)
    if word == "Resume" then game.press("Resume") end
  end
end

-- After a door the list still shows the session before, because the player reads in it. If that very session is
-- deleted, alone or with all others, the list goes on with the running one at once, and what was looted there lights up
-- as it does when the player has read. Another deletion moves nothing. doors: how many came since.
for name, case in pairs({
  ["this one"] = { doors = 1, place = 1, goesOn = true }, ["all of them"] = { doors = 1, goesOn = true },
  ["another one"] = { doors = 1, place = 3 }, ["this one after two doors"] = { doors = 2, place = 2, goesOn = true },
  ["the one between two doors"] = { doors = 2, place = 1 }, ["all after two doors"] = { doors = 2, goesOn = true },
}) do
  local at = ", " .. name .. " is deleted"
  local game = openInStratholme({ hasTSM = true }, 3)
  game.drag(game.GoldStacksHistory, 1000, 100)
  game.clickList()
  game.drag(game.GoldStacksLoot, 300, 100)
  for _ = 1, 15 do game.loot(SILK) end
  game.pass(600)
  game.scroll(4)
  local before, top = game.lines(), game.top()
  game.enter("Scholomance")
  if case.doors == 2 then
    game.lootCoins(700)
    game.pass(100)
    game.enter("Dire Maul")
  end
  game.lootCoins(200)
  game.loot(SWORD)
  expectEqual("what waits" .. at, game.new() .. ", " .. game.top(), "2 new, " .. top)
  local count = #game.history()
  expectEqual("how many are saved" .. at, count, 3 + case.doors)
  local read = game.entry(case.doors)
  expectEqual("the session in which the player reads" .. at, #read.lines, 15)
  game.takeSounds()
  game.flashes()

  if case.place then
    game.askToDeleteSaved(case.place)
    expectEqual("nothing moves before the answer" .. at, game.countKept(before), "10 moved by 0")
    game.box.press("Delete")
  else
    game.clear()
  end
  expectEqual("how many are left" .. at, #game.history(), case.place and count - 1 or 0)
  expectEqual("no sound" .. at, game.takeSounds(), "")
  expectEqual("the window stays open" .. at, game.isOpen(), true)
  if case.goesOn then
    local time = case.doors == 2 and "12:11:40" or "12:10:00"
    expectEqual("the running session" .. at, game.top():match("^(.-) | Started"), "1g 2s | Auction 24g 2s | Running")
    expectEqual("its lines" .. at, game.rows(), time .. " Gladius | 1g | 24g\n" .. time .. " Coins | 2s | 2s")
    expectEqual("what lights up" .. at, game.flashes(), "1 2")
    expectEqual("nothing waits any more" .. at, game.new(), "")
    expectEqual("the list is at its top" .. at, game.isAtTop(), true)
  else
    expectEqual("the lines stay where they are" .. at, game.countKept(before), "10 moved by 0")
    expectEqual("the top stays" .. at, game.top(), top)
    expectEqual("the same waits" .. at, game.new(), "2 new")
    game.scroll(-4)
    game.nextTimers()
    expectEqual("the running session after reading" .. at, game.top():match("^[^|]+"), "1g 2s ")
  end
  expectEqual("the button" .. at, game.button(), PRESSED_IN)
  game.lootCoins(300)
  expectEqual("the next line comes in" .. at, game.row(1):match("| (.-) |") .. game.new(), "3s")
end

do -- What is saved while the game asks stays with its list, also if that is the one in the window.
  local game = openHistoryWith(twentyLists(3))
  game.press("Start")
  game.lootCoins(300)
  game.pass(60)
  game.askToClear()
  game.press("Reset")
  game.clickList()
  local new, fields = game.entry(1), standIns.describe(game.entry(1))
  game.clearBox.press("Delete")
  expectEqual("the one that stays", #game.history() == 1 and game.entry(1), new)
  expectEqual("the same one", standIns.describe(new), fields)
  expectEqual("its list", tostring(game.isLootOpen(1)) .. " " .. game.rows(), "true 12:00:00 Coins | 3s")
  expectEqual("whose amounts the tracker has", game.getEndedEntry(), new)
  expectEqual("the button", game.button(), PRESSED_IN)
end

-- Many short sessions at random: loot with prices that come late or only after Reset, pauses, doors of dungeons, Reset,
-- deletions of the newest, of other and of all sessions, clicks on saved ones, the list from the button, both forms,
-- and the switch for the second value. Without a session the tracker has the amounts of the last one that Reset has
-- saved, to the copper as its entry has them, or none at all. After a click on a saved one it has that one, and that
-- stays the same until the way back, whatever happens to the present one. The list button is pressed in only while the
-- list shows the same session as the tracker, and an open list always shows the saved one that the tracker does. The
-- question about all sessions stays open while others are saved: those it has counted go, and no other, and none of
-- them is there again after a login.
do
  local random = newRandom(20270102)
  local UNKNOWN = { SILK, SWORD, DUST, EAR, SKULL }
  local DUNGEONS = { "Stratholme", "Scholomance", "Blackrock Depths" }
  local counts = { saved = 0, lost = 0, late = 0, deleted = 0, others = 0, doors = 0, clicks = 0, cleared = 0,
    kept = 0, cancelled = 0, seen = 0, left = 0, seenDeleted = 0 }
  for evening = 1, 112 do
    local hasTSM = evening % 2 == 0
    local game = openHistoryWith(twentyLists(14), { hasTSM = hasTSM, unloaded = { unpack(UNKNOWN) },
      character = { window = { isOpen = true }, trackerTSM = hasTSM or nil } })
    local tracker, history = game.GoldStacksTracker, game.GoldStacksHistory
    game.drag(tracker, 16, 100) -- side by side, so that none covers another one
    game.drag(history, 1000, 100)
    game.clickList()
    game.drag(game.GoldStacksLoot, 300, 100)
    game.clickList()
    -- What has to stand in the tracker without a session: the words, and for a saved one its entry, coins and items.
    -- before: that entry in words, which nothing may change
    local told, entry, coins, items, before = "No session / Start one to count your gold."
    local counted -- the sessions that the open question about all of them has counted, nil while it is closed
    -- The saved session that the tracker shows, nil for the present, with its coins and items, and it in words
    local seen, seenCoins, seenItems, seenBefore

    local function getPlace(wanted) -- of the entry in the history, nil if it is gone
      for place, saved in ipairs(game.history()) do
        if saved == (wanted or entry) then return place end
      end
    end
    local function toRow(copper) return copper and (game.money(copper, true):gsub(" ", "")) or "--" end
    local function toRate(copper, seconds)
      local perHour = math.floor(copper * 3600 / seconds)
      return game.money(perHour < 10000 and perHour or perHour - perHour % 100, true)
    end
    local function click(place) -- on its row
      local saved = game.entry(place)
      game.clickSaved(place)
      seen = seen ~= saved and saved or nil
      if not seen then return end
      counts.seen = counts.seen + 1
      -- The old ones of this test have one line, with coins.
      seenCoins = saved.coins or saved.lines and saved.copper
      seenItems = seenCoins and saved.copper - seenCoins
      seenBefore = standIns.describe(saved)
    end
    local function goBack() -- because the buttons for the present are only there without a saved one
      if not seen then return end
      game.press("Back")
      seen, counts.left = nil, counts.left + 1
    end
    local function look(at)
      expectEqual(at .. ", whether the game asks", game.clearBox.isOpen, counted ~= nil)
      local place = entry and getPlace()
      if seen then
        assert(getPlace(seen), at .. ": the tracker shows a session that is not in the history")
        local second = game.isTSMOn() and hasTSM and seen.secondMore and seen.copper + seen.secondMore
        expectEqual(at .. ", the saved session in the tracker", game.readTracker(), table.concat({
          toRate(seen.copper, seen.seconds) .. " per hour", second and "Auction " .. toRate(second, seen.seconds) or "",
          seenCoins and toRow(seenCoins) or "", seenItems and toRow(seenItems) or "", toRow(seen.copper),
          game.isTSMOn() and hasTSM and (second and toRow(second) or "") or nil,
        }, " | ") .. " | " .. seen.character)
        if seen.lines then expectEqual(at .. ", its entry", standIns.describe(seen), seenBefore) end
        assert(not game.isOpen() or game.isLootOpen(getPlace(seen)), at .. ": the list shows another session")
      elseif game.session() then
        expectEqual(at .. ", nothing rests", game.getEndedEntry(), nil)
      else
        expectEqual(at .. ", whose amounts", game.getEndedEntry(), entry)
        local rows = " |  |  |  |  | " .. (game.isTSMOn() and hasTSM and " | " or "")
        if entry then
          assert(place, at .. ": its session is not in the history")
          expectEqual(at .. ", coins and items", coins + items, entry.copper)
          expectEqual(at .. ", the entry", standIns.describe(entry), before)
          rows = (" |  | %s | %s | %s | "):format(toRow(coins), toRow(items), toRow(entry.copper))
          if game.isTSMOn() and hasTSM then
            rows = rows .. toRow(entry.secondMore and entry.copper + entry.secondMore) .. " | "
          end
        end
        expectEqual(at .. ", the tracker", game.readTracker(), told .. rows)
      end

      local shownPlace
      for other = 1, #game.history() do
        if game.isLootOpen(other) then shownPlace = other end
      end
      if game.isOpen() and not shownPlace then
        local top = game.top()
        assert(top:find("Running", 1, true) or top:find("Paused", 1, true) or top == NO_SESSION,
          at .. ": the list shows a session that is not in the history: " .. top)
      end
      local belongsTo = seen and getPlace(seen) or not game.session() and place or nil
      expectEqual(at .. ", the button", game.button(),
        game.isOpen() and shownPlace == belongsTo and PRESSED_IN or AT_REST)
    end

    for step = 1, 200 do
      local action, session, savedCount = random(24), game.session(), #game.history()
      local at = ("evening %d, step %d, action %d"):format(evening, step, action)
      if action <= 3 then
        game.lootCoins(random(20000))
      elseif action <= 6 then
        game.loot(UNKNOWN[random(#UNKNOWN)], random(3))
      elseif action <= 8 then
        if entry and entry.isIncomplete then counts.late = counts.late + 1 end
        local id = UNKNOWN[random(#UNKNOWN)]
        game.arrive(id)
        game.unloaded[id] = random(2) == 1 or nil -- the client may have to load it once more
      elseif action <= 10 then
        game.pass(random(300))
      elseif action == 11 and session then -- Pause, Resume, or Start, which ends a paused session in another dungeon
        goBack()
        game.press(tracker.mainButton.text)
        counts.clicks = counts.clicks + #game.history() - savedCount
      elseif action <= 13 and not session then
        goBack()
        game.press("Start")
        entry = nil
      elseif action == 12 and session then
        goBack()
        local isShort = standIns.readWords(tracker) == "First minute"
        game.press("Reset")
        -- That was the same table up to the end, so it also has the price that came with the click.
        coins, items, entry = session.coins, session.items, nil
        for _, saved in ipairs(game.history()) do
          if saved.seconds == session.activeSeconds and saved.lines == session.lines then entry = saved end
        end
        expectEqual(at .. ", how many are saved", #game.history(), savedCount + (entry and 1 or 0))
        if entry then
          local perHour = math.floor(entry.copper * 3600 / entry.seconds)
          told = "Session saved / " .. game.money(perHour < 10000 and perHour or perHour - perHour % 100, true)
            .. " per hour"
          before, counts.saved = standIns.describe(entry), counts.saved + 1
        else
          told = "Not saved / " .. (isShort and "It was under one minute." or "Nothing was counted.")
          counts.lost = counts.lost + 1
        end
      elseif action <= 15 and session then
        game.enter(DUNGEONS[random(#DUNGEONS)])
        counts.doors = counts.doors + #game.history() - savedCount
      elseif action <= 18 and savedCount > 0 and (not counted or random(6) == 1) then -- or hardly a question would last
        local place = entry and random(3) == 1 and getPlace() or random(savedCount)
        local isItsOwn = entry ~= nil and game.entry(place) == entry
        if seen and random(4) == 1 then place, isItsOwn = getPlace(seen), entry == seen end
        local isSeen = seen ~= nil and game.entry(place) == seen
        game.askToDeleteSaved(place)
        counted = nil
        game.box.press("Delete")
        if isSeen then seen, counts.seenDeleted = nil, counts.seenDeleted + 1 end
        expectEqual(at .. ", how many are left", #game.history(), savedCount - 1)
        if isItsOwn then
          told, entry, counts.deleted = "No session / Start one to count your gold.", nil, counts.deleted + 1
        elseif entry then
          counts.others = counts.others + 1
        end
      elseif action <= 20 then
        if savedCount > 0 and random(2) == 1 then click(random(savedCount)) else game.clickList() end
      elseif action == 21 then
        game.switchTSM(not game.isTSMOn())
      elseif action == 23 and savedCount > 0 and random(2) == 1 then
        game.askToClear()
        counted = { unpack(game.history()) }
      elseif action == 24 and counted and random(3) == 1 then
        local all = standIns.describe(game.history())
        game.clearBox.press("Cancel")
        counted, counts.cancelled = nil, counts.cancelled + 1
        expectEqual(at .. ", nothing goes", standIns.describe(game.history()), all)
      elseif action == 24 and counted then
        local isCounted, expected = {}, {}
        for _, saved in ipairs(counted) do isCounted[saved] = true end
        for _, saved in ipairs(game.history()) do
          if not isCounted[saved] then table.insert(expected, saved) end
        end
        local fields, running = standIns.describe(expected), standIns.describe(session)
        game.clearBox.press("Delete")
        counted, counts.cleared, counts.kept = nil, counts.cleared + 1, counts.kept + #expected
        expectEqual(at .. ", how many stay", #game.history(), #expected)
        for other, saved in ipairs(expected) do
          expectEqual(at .. ", the one at place " .. other, game.entry(other), saved)
        end
        expectEqual(at .. ", what they hold", standIns.describe(game.history()), fields)
        expectEqual(at .. ", the session", standIns.describe(game.session()), running)
        if entry and isCounted[entry] then told, entry = "No session / Start one to count your gold.", nil end
        if seen and isCounted[seen] then seen = nil end
        if counts.cleared % 4 == 0 then -- the next login, of which this game knows nothing
          local relogged = newGame({ saved = { account = copy(game.account()) } })
          expectEqual(at .. ", after a login", standIns.describe(relogged.history()), fields)
        end
      else -- small and large again, or closed and opened
        seen = nil
        standIns.clickArrow(tracker, "Minimize")
        if not game.session() then expectEqual(at .. ", small", standIns.readWords(tracker), told) end
        standIns.clickArrow(tracker, "Maximize")
        game.type("")
        game.type("")
      end
      look(at)
      game.nextFrame()
      game.nextTimers()
      look(at .. ", a frame later")
    end
  end
  for name, count in pairs(counts) do assert(count >= 15, ("too little was played: %s %d"):format(name, count)) end
end

-- "Largest text in colorblind mode"
do
  local game = open({ hasTSM = true, scale = 2 })
  ITEMS[11] = { name = "Shadowfang", quality = 4, price = 1234567890, bind = EQUIPPED, market = 1234567890 }
  game.loot(11)
  game.set("isColorblind", true)
  expectEqual("largest text in colorblind mode", game.row(1),
    "12:00:00 Shadowfang | 123,456 gold 78 silver 90 copper | 123,456 gold 78 silver 90 copper")
  game.expectFit("largest text in colorblind mode")
  game.set("isColorblind", false)
  expectEqual("without it", game.row(1), "12:00:00 Shadowfang | 123,456g 78s 90c | 123,456g 78s 90c")
  ITEMS[11] = nil
end

-- No column gets narrower while the window is open, and they start anew when it opens.
do
  ITEMS[11] = { name = "Shadowfang", quality = 4, price = 1234567890, bind = NONE }
  local game = openHistoryWith({
    newEntry({ lines = { lineOf(HOUR_AGO, 1234567890, "-", 1, 11) } }), newEntry({ lines = { HOUR_AGO .. " 1000" } }),
  })
  game.openSaved(1)
  local width = game.GoldStacksLoot.width
  expectEqual("the width of a large value", width, WIDTH + (#"123,456g 78s 90c" - #"88g 88s 88c") * 7)
  game.openSaved(2)
  expectEqual("the width with another session", game.GoldStacksLoot.width, width)
  game.clickList()
  game.clickList()
  expectEqual("the width after opening it again", game.GoldStacksLoot.width, WIDTH)
  ITEMS[11] = nil
end

-- What it costs to open a list of 1,000 lines with values of every length: at most 12 rows drawn and 100 widths asked
-- for.
for _, hasTSM in ipairs({ false, true }) do
  local at = hasTSM and " with TSM" or ""
  local lines, copper = {}, 1
  for index = 1, 1000 do
    copper = copper * 1103 % 99999989 -- up to 9,999 gold
    lines[index] = index % 3 == 0 and HOUR_AGO + index .. " " .. copper
      or lineOf(HOUR_AGO + index, copper, copper * 7, index % 7 + 1, SILK)
  end
  local game = openHistoryWith({ newEntry({ lines = lines, secondMore = 5 }) }, { hasTSM = hasTSM })
  game.clickSaved(1)
  local objects = game.countObjects()
  game.takeWork()
  game.takeClientWork()
  local clock = os.clock()
  game.clickList()
  clock = os.clock() - clock
  local drawn, widths = game.takeWork()
  expectEqual("rows drawn for 1,000 lines" .. at, drawn, 10)
  expectEqual("what the client does for 1,000 lines" .. at, table.concat({ game.takeClientWork() }, " "), "1 1")
  assert(widths <= 100, ("%d widths for 1,000 lines%s"):format(widths, at))
  print(("1,000 lines%s: %d rows drawn, %d widths, %d new frames and texts, %.1f ms"):format(at, drawn, widths,
    game.countObjects() - objects, clock * 1000))
  game.expectFit("1,000 lines" .. at)
  for _ = 1, 100 do game.scroll(10) end
  game.expectFit("the end of 1,000 lines" .. at)
  expectEqual("the last of 1,000 lines" .. at, game.row(10):match("^%S+"), "11:00:01")
end

-- What each message costs in this window: the same with a list of 1 line, of 12 and of 1,000, where one goes for each
-- that comes. The tracker is closed, because its own work would be counted too.
-- Asked for are the widths of the number, of the sum below it, of the name and of the count, or of "3 new". Only a
-- value of 100 gold or more, with more digits than any in the list, needs one more for each column.
-- The client goes over all elements once and asks one question for everything that a message brings in, also for new
-- days and for the oldest line that goes, and does nothing if nothing comes in.
do
  local printed = {}
  for _, hasTSM in ipairs({ false, true }) do
    local more = hasTSM and 1 or 0 -- widths for the sum by TSM
    for _, count in ipairs({ 1, 12, 1000 }) do
      local at = (", %d lines%s"):format(count, hasTSM and " with TSM" or "")
      local lines = {}
      for index = 1, count do lines[index] = NOON - 1 .. " " .. index end
      local saved = pausedSession({ coins = count * (count + 1) / 2, lines = lines,
        runningSince = 1, startedAt = NOON - 1 })
      saved.character.window.isOpen = false
      local game = newGame({ saved = saved, arrival = "reload", hasTSM = hasTSM, unloaded = { DUST, EAR } })
      expectEqual("the tracker is closed" .. at, game.GoldStacksTracker:IsShown(), false)

      -- drawn, widths: what the messages may cost at most. Every one of them reads as many lines, however many there
      -- are, and makes no new frame once there are 12. isInPlace: whether only lines are drawn that were there before
      local function expectWork(what, act, drawn, widths, reads, isInPlace)
        game.takeWork()
        game.takeClientWork()
        game.reads, game.writes = 0, 0
        local objects = game.countObjects()
        act()
        local ownDrawn, ownWidths = game.takeWork()
        expectEqual("rows drawn, " .. what .. at, ownDrawn, drawn)
        expectEqual("widths, " .. what .. at, ownWidths, widths)
        expectEqual("lines read, " .. what .. at, game.reads, reads)
        expectEqual("what the client does, " .. what .. at, table.concat({ game.takeClientWork() }, " "),
          drawn > 0 and not isInPlace and "1 1" or "0 0")
        if count > 1 then expectEqual("new frames, " .. what .. at, game.countObjects(), objects) end
        if hasTSM and count == 1000 then
          table.insert(printed, ("%s: %d rows drawn, %d widths, %d lines read"):format(what, ownDrawn, ownWidths,
            game.reads))
        end
      end
      local function lootCoins() game.lootCoins(500) end
      local function lootItem() game.loot(SILK, 3) end

      expectWork("coins, window closed", lootCoins, 0, 0, 0)
      expectWork("an item, window closed", lootItem, 0, 0, 0)
      expectEqual("texts written while it is closed" .. at, game.writes, 0)
      game.clickLoot()
      for _ = 1, 3 do game.loot(CLOTH, 2) end -- so that the rows are there
      -- A line is read when it is asked whether its value has room, when it is put in, and when its row is drawn.
      expectWork("coins", lootCoins, 1, 2 + more, 3)
      expectWork("an item", lootItem, 1, 3 + more, 3)
      expectWork("an item without its price", function() game.loot(DUST, 2) end, 1, 3 + more, 3)
      game.loot(DUST, 5)
      expectWork("its price, two lines", function() game.arrive(DUST) end, 2, 5 + more, 4, true)
      game.pass(13 * 3600)
      expectWork("the first midnight", lootItem, 3, 3 + more, 3)
      expectWork("the next one of that day", lootItem, 1, 3 + more, 3)
      game.pass(DAY)
      expectWork("another midnight", lootItem, 2, 3 + more, 3)
      game.lootCoins(8888888888)
      expectWork("many digits for the first time", function() game.lootCoins(12340000) end, 1, 3 + 2 * more, 3)
      expectWork("many digits once more", function() game.lootCoins(56780000) end, 1, 2 + more, 3)
      -- 12,345g and 23,455g 50s: no value before has as many digits of each coin
      expectWork("an item with many digits", function() game.loot(SILK, 823000) end, 1, 4 + 2 * more, 3)

      game.loot(EAR, 2)
      game.point(3)
      expectWork("coins, while the player reads", lootCoins, 0, 2 + more, 0)
      expectWork("an item, while the player reads", lootItem, 0, 2 + more, 0)
      expectWork("a price, while the player reads", function() game.arrive(EAR) end, 1, 4 + more, 2, true)
      expectWork("both come in", function()
        game.pointAway()
        game.nextTimers()
      end, 2, 4 + more, 6)
      game.point(3)
      for index = 1, 10 do game.lootCoins(index) end
      expectWork("ten come in", function()
        game.pointAway()
        game.nextTimers()
      end, 9, 10 + more, 29) -- the day on top takes one of the ten places
      expectEqual("the lines after all of it" .. at, game.rows():gsub(" | [^|\n]+%f[\n%z]", hasTSM and "" or "%0"),
        describeTop(game))
    end
  end
  print("Each with 1,000 lines and TSM. " .. table.concat(printed, "; "))
end

-- "The amounts come first". The same evening with the window closed, open, while the player reads in it, and with an
-- error in each function of the window that the tracker calls, or in what the window needs of others: amounts, lines
-- and tracker are the same.
do
  local function playEvening(options, isClosed, isReading)
    options.hasTSM, options.unloaded = true, { SILK }
    local game = newGame(options)
    game.press("Start")
    if not isClosed then game.clickList() end
    if isReading then game.point("list") end
    game.pass(30)
    game.lootCoins(12345)
    game.loot(SILK, 2)
    game.loot(SWORD)
    game.press("Pause")
    game.arrive(SILK)
    game.press("Resume")
    game.pass(300)
    game.shareCoins(77)
    game.loot(SKULL, 3)
    local during = game.readTracker() .. "\n" .. table.concat(game.session().lines, "\n")
    game.press("Reset")
    local entry = game.entry(1)
    local result = ("%s\n%s %s %s %d\n%s"):format(during, entry.copper, entry.secondMore, entry.seconds, #entry.lines,
      game.readTracker())
    game.press("Start") -- goes on as if nothing had happened
    game.lootCoins(3)
    return result .. "\n" .. game.session().coins, game.errors
  end
  local expected = playEvening({}, true)
  -- 12345 + 77 in coins, 300 + 10000 + 2100 in items
  assert(expected:find("\n24822 ", 1, true), "the evening was not played: " .. expected)
  expectEqual("the evening with the list open", (playEvening({})), expected)
  expectEqual("the evening while the player reads", (playEvening({}, false, true)), expected)
  for _, broken in ipairs({ "followLoot", "drawLoot", "followReset", "formatDay", "drawZone", "layOutList" }) do
    local result, errors = playEvening({ broken = broken })
    expectEqual("the evening with an error in " .. broken, result, expected)
    assert(errors > 0, "no error came from " .. broken)
  end
end

print("loot_test: ok")
