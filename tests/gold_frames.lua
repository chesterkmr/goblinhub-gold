-- What more the tests of the gold tracker need, added to the stand-ins of own_frames.lua and session_frames.lua: some
-- words, the bar of the tracker while it glides, and for the list at a piece of it the time by tenths of a second, the
-- mouse with its wheel where one window lies over another, and a tooltip that hangs on that list. Also finds the parts
-- of a saved session in the tracker.
-- Not a test of its own.

local standIns = ...

-- Everything of the game that only the gold tracker needs, for the globals of a test: the words for a length of time,
-- two of the list of loot, for an item that no vendor buys and for one that is still loading, that of the button which
-- leads back from a saved session, and the rarities. And whether the client has the art of the bar by rarity.
-- lacksBarArt: true for a client that does not have it
function standIns.newGoldGlobals(lacksBarArt)
  local globals = {
    HOURS_ABBR = "%d |4Hr:Hr;", MINUTES_ABBR = "%d |4Min:Min;", TIME_UNIT_DELIMITER = " ",
    LESS_THAN_ONE_MINUTE = "< 1 minute", ITEM_UNSELLABLE = "No sell price", SEARCH_LOADING_TEXT = "Loading...",
    BACK = "Back",
    -- Not seen in the game
    C_Texture = {
      GetAtlasExists = function(atlas)
        assert(atlas == "UI-Frame-Bar-Fill-White", "the addon asks for another atlas: " .. tostring(atlas))
        return not lacksBarArt
      end,
    },
  }
  for index, name in ipairs({ "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Artifact", "Heirloom",
    "WoW Token" }) do
    globals["ITEM_QUALITY" .. index - 1 .. "_DESC"] = name
  end
  return globals
end

-- How far each bar of the tracker is filled at this moment. The client lets one glide to its value over the next
-- frames, and everything that hangs on its filling goes along. Not seen in the game: how fast. Here every bar that
-- glides goes the same part of the way that it still has to go.
-- created, Own: from newFrames
-- Returns glide(part), which goes on by this part of the way, 1 for all of it. With 0 it only gives each filling its
-- place, which has to be done before one is measured.
function standIns.addBars(created, Own)
  function Own:GetStatusBarTexture()
    self.filling = self.filling or self:CreateTexture()
    return self.filling
  end
  -- Noted on the bar and not on its filling, which is made only when somebody asks for it. Nobody does that for a row
  -- of the history, whose bar glide could not place.
  function Own:SetStatusBarTexture(atlas) self.fillingArt = atlas end
  function Own:SetValue(value, interpolation)
    self.value = value
    self.filled = interpolation and (self.filled or 0) or value
  end
  function Own:SetToTargetValue() self.filled = self.value end
  return function(part)
    for _, bar in ipairs(created) do
      if bar.filling and bar.value then
        bar.filled = part == 1 and bar.value or bar.filled + (bar.value - bar.filled) * part
        bar.filling.points = {
          TOPLEFT = { relativeTo = bar, relativePoint = "TOPLEFT", x = 0, y = 0 },
          BOTTOMRIGHT = { relativeTo = bar, relativePoint = "BOTTOMLEFT", x = bar.filled * bar:GetWidth(), y = 0 },
        }
      end
    end
  end
end

-- The clock of a test and C_Timer, which both go by tenths of a second. Returns {
--   getTime, C_Timer: for the globals
--   callBack(): the next frame of the game, without any time: calls back all whose time has come, but not those that
--     were added meanwhile, and returns how many there were
--   jump(seconds): so much time at once, after which each ticker runs once
--   wait(seconds, onFrame): goes on by tenths of a second, each of them a frame of the game. onFrame: runs at the
--     beginning of each, may be left out
--   countTickers()
-- }
function standIns.newTimers()
  local timers, tenths, waiting, tickers = {}, 10000, {}, {}
  function timers.getTime() return tenths / 10 end
  local function toDue(seconds) return tenths + seconds * 10 - 1e-6 end
  timers.C_Timer = standIns.strict("C_Timer", {
    After = function(seconds, callback) table.insert(waiting, { due = toDue(seconds), callback = callback }) end,
    NewTicker = function(seconds, callback)
      local ticker = { due = toDue(seconds), seconds = seconds, callback = callback }
      table.insert(tickers, ticker)
      return { Cancel = function() ticker.isCancelled = true end }
    end,
  })
  function timers.callBack()
    local due, later = {}, {}
    for _, timer in ipairs(waiting) do table.insert(timer.due <= tenths and due or later, timer) end
    waiting = later
    for _, timer in ipairs(due) do timer.callback() end
    return #due
  end
  local function runTickers(isJump)
    local running = {}
    for _, ticker in ipairs(tickers) do
      if not ticker.isCancelled then table.insert(running, ticker) end
    end
    tickers = running
    for _, ticker in ipairs({ unpack(running) }) do
      if not ticker.isCancelled and (isJump or ticker.due <= tenths) then
        ticker.due = toDue(ticker.seconds)
        ticker.callback()
      end
    end
  end
  function timers.jump(seconds)
    tenths = tenths + seconds * 10
    runTickers(true)
  end
  function timers.wait(seconds, onFrame)
    for _ = 1, math.floor(seconds * 10 + 0.5) do
      tenths = tenths + 1
      if onFrame then onFrame() end
      timers.callBack()
      runTickers()
    end
  end
  function timers.countTickers()
    local count = 0
    for _, ticker in ipairs(tickers) do
      if not ticker.isCancelled then count = count + 1 end
    end
    return count
  end
  return timers
end

-- The mouse by its place on the screen, for a test in which something of ours lies over another window of ours. What
-- hears of it is the uppermost frame there: first the strata counts, which a frame has from what it lies in, then the
-- level. Nothing below it hears of the same thing, but what it does not take goes on to what lies below.
-- Not seen in the game: that the wheel goes on like this to the next frame that wants it, in the end to the camera.
-- created, Own: from newFrames. edgesOf: from addPlaces. moveMouse: from newMouse
-- Returns the mouse: x and y, its place, nil while it is away from everything, and
--   move(object, right, down): to the middle of this frame or text, or so far from it
--   leave(): far away
--   nextFrame(): what lies under it by now hears of it. Nothing if that is still the same.
--   find(what): the frame under it that takes this: "mouse", "clicks" or "wheel". Nil for none
--   turn(value): one notch of the wheel, 1 up and -1 down. Returns "camera" if nobody wants it
--   click(): the left button. Returns what has heard of it, nil for the world
--   drag(): the left button is held and moved. Returns the window that goes along, nil for none
--   isHeld: whether the left button is held, for a test to change
local STRATAS = { MEDIUM = 1, HIGH = 2 }
function standIns.newMouseOnTop(created, Own, edgesOf, moveMouse)
  local mouse = { isHeld = false }
  function Own:EnableMouseWheel(isEnabled) self.takesWheel = isEnabled end
  local function getStrata(object)
    while object do
      if rawget(object, "strata") then return STRATAS[object.strata] end
      object = rawget(object, "parent")
    end
    return 0
  end
  local function isIn(object)
    local left, right, top, bottom = edgesOf(object)
    if not left or not mouse.x then return false end
    return mouse.x >= left and mouse.x <= right and mouse.y >= bottom and mouse.y <= top
  end
  function Own:IsMouseOver() return isIn(self) end

  local TAKES = { mouse = "takesMouse", clicks = "takesClicks", wheel = "takesWheel" }
  function mouse.find(what)
    if not mouse.x then return end
    local found, strata
    for _, object in ipairs(created) do
      if rawget(object, TAKES[what]) and object:IsVisible() and isIn(object)
        and not (rawget(object.parent, "getRows") and not isIn(object.parent)) then -- the list cuts its rows off
        local own = getStrata(object)
        if not found or own > strata or own == strata and object:GetFrameLevel() >= found:GetFrameLevel() then
          found, strata = object, own
        end
      end
    end
    return found
  end
  function mouse.nextFrame()
    local focus = mouse.find("mouse")
    if focus == mouse.focus then return end
    mouse.focus = focus
    moveMouse(focus)
  end
  function mouse.move(object, right, down)
    assert(object:IsVisible(), "the mouse goes to something that nobody can see")
    local leftEdge, rightEdge, topEdge, bottomEdge = edgesOf(object)
    mouse.x, mouse.y = (leftEdge + rightEdge) / 2 + (right or 0), (topEdge + bottomEdge) / 2 - (down or 0)
    mouse.nextFrame()
  end
  function mouse.leave()
    mouse.x, mouse.y = nil, nil
    mouse.nextFrame()
  end
  function mouse.turn(value)
    local frame = mouse.find("wheel")
    if not frame then return "camera" end
    if rawget(frame, "OnMouseWheel") then frame:OnMouseWheel(value) else frame.scripts.OnMouseWheel(frame, value) end
  end
  function mouse.click()
    local frame = mouse.find("clicks")
    local onClick = frame and not frame.isDisabled and frame.scripts.OnClick
    if onClick then onClick(frame, "LeftButton", false) end
    return frame
  end
  function mouse.drag()
    local frame = mouse.find("clicks")
    if not frame or frame.dragButton ~= "LeftButton" then return end
    frame.scripts.OnDragStart(frame, "LeftButton")
    return frame
  end
  return mouse
end

-- How many steps one notch of the wheel moves on a list or on a scroll bar: 2 unless the addon has set another number.
-- Blizzard_SharedXML/Shared/Scroll/ScrollController.lua:77-91, 152-154
local function getWheelFactor(part) return rawget(part, "wheelPanScalar") or 2 end

-- The list of session_frames.lua knows only the 2. So it gets the step with which a notch would go as far then.
local newHistoryGlobals = standIns.newHistoryGlobals
function standIns.newHistoryGlobals(...)
  local globals, box, boxes = newHistoryGlobals(...)
  local initList = globals.ScrollUtil.InitScrollBoxListWithScrollBar
  function globals.ScrollUtil.InitScrollBoxListWithScrollBar(list, scrollBar, view)
    initList(list, scrollBar, setmetatable({}, { __index = function(_, name)
      return name == "step" and view.step * getWheelFactor(list) / 2 or view[name]
    end }))
  end
  return globals, box, boxes
end

-- Of the game's list at a piece of the bar: the wheel, and its scroll bar, which is there only if there is something to
-- scroll, takes the mouse and the wheel, and has two arrows. A click on one of them moves one step, whatever the wheel
-- does. Blizzard_SharedXML/Shared/Scroll/ScrollController.lua:93-100, ScrollBar.lua:117-119, 261-265, 307-309,
-- ScrollBar.xml:21. Call it with the globals of newHistoryGlobals.
-- scrollBar.clickArrow(direction): 1 for the lower arrow, -1 for the upper one
function standIns.addWheel(globals)
  local initList = globals.ScrollUtil.InitScrollBoxListWithScrollBar
  function globals.ScrollUtil.InitScrollBoxListWithScrollBar(list, scrollBar, view)
    initList(list, scrollBar, view)
    local function move(steps) list.scroll(steps * view.step / view.rowHeight) end
    for _, part in ipairs({ list, scrollBar }) do
      function part.OnMouseWheel(_, value) move(-value * getWheelFactor(part)) end
      part.takesWheel = true
    end
    function scrollBar.clickArrow(direction) move(direction) end
    local isVisible = scrollBar.IsVisible
    function scrollBar.IsVisible()
      local _, _, count = list.takeCost()
      return isVisible(scrollBar) and count * (view.rowHeight or 0) > (list.height or 0)
    end
    scrollBar:SetSize(8, nil)
    scrollBar:EnableMouse()
  end
end

-- The tooltip of a line hangs on the list, in which the line lies deeper than any other tooltip of ours in its window.
local newTooltip = standIns.newTooltip
function standIns.newTooltip(gold)
  local globals, tooltip = newTooltip(gold)
  local gameTooltip = globals.GameTooltip
  globals.GameTooltip = setmetatable({}, {
    __index = function(_, name)
      if name ~= "SetPoint" then return gameTooltip[name] end
      return function(_, point, relativeTo, ...)
        if rawget(relativeTo, "template") ~= "TooltipBackdropTemplate" then
          return gameTooltip:SetPoint(point, relativeTo, ...)
        end
        gameTooltip:SetPoint(point, tooltip.owner, ...)
        tooltip.relativeTo = relativeTo
      end
    end,
    __newindex = function(_, name) error("the addon sets GameTooltip." .. tostring(name), 2) end,
  })
  return globals, tooltip
end

-- The parts that the tracker has only while it shows a saved session from the history, all of them in the field frame:
-- number and perHour behind it, zone, its place, facts, the line below the bar, sentence, what stands in place of the
-- bar if only the total is known, current and state, the two lines at the lower left, and back, the button.
-- created: from newFrames
function standIns.findSaved(created, tracker)
  local saved = {}
  for _, object in ipairs(created) do
    if object.text == "per hour" and object.parent.parent.parent == tracker.body then
      saved.perHour, saved.frame = object, object.parent.parent
    end
  end
  local TEXTS = {
    GoldStacksFontHighlightSmall = "sentence", GoldStacksFontHighlight = "state", GoldStacksFontNormal = "current",
  }
  for _, object in ipairs(created) do
    if object.parent == saved.frame then
      if object.template == "UIPanelButtonTemplate" then saved.back = object end
      if rawget(object, "day") then saved.facts = object elseif object.font then saved[TEXTS[object.font] ] = object end
    elseif object.parent and rawget(object.parent, "parent") == saved.frame then
      if object.font == "NumberFontNormalLarge" then saved.number = object end
      if rawget(object, "front") then saved.zone = object end
    end
  end
  return saved
end

-- The client's texts about loot, from GlobalStrings/<language>.lua in github.com/Ketho/BlizzardInterfaceResources,
-- branch "forever", build 71139. Of Russian and Korean only what the tests need.
for language, texts in pairs({
  English = {
    LOOT_ITEM = "%s receives loot: %s.",
    LOOT_MONEY = "%s loots %s.",
    LOOT_ITEM_SELF = "You receive loot: %s",
    LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d",
    LOOT_ITEM_PUSHED_SELF = "You receive item: %s",
    YOU_LOOT_MONEY = "You loot %s",
    ERR_AUTOLOOT_MONEY_S = "You loot %s",
    LOOT_MONEY_SPLIT = "Your share of the loot is %s.",
    YOU_LOOT_MONEY_GUILD = "You loot %s (%s deposited to guild bank)",
    YOU_LOOT_MONEY_MOD = "You loot %s (+%s)",
    LOOT_MONEY_SPLIT_GUILD = "Your share of the loot is %s. (%s deposited to guild bank)",
    LOOT_MONEY_SPLIT_MOD = "Your share of the loot is %s (+%s)",
    GOLD_AMOUNT = "%d Gold",
    SILVER_AMOUNT = "%d Silver",
    COPPER_AMOUNT = "%d Copper",
  },
  Russian = {
    LOOT_ITEM = "%s получает добычу: %s.",
    LOOT_MONEY = "%s получает: %s.",
    LOOT_ITEM_SELF = "Ваша добыча: %s.",
    LOOT_ITEM_SELF_MULTIPLE = "Ваша добыча: %sx%d.",
    YOU_LOOT_MONEY = "Ваша добыча: %s.",
    LOOT_MONEY_SPLIT = "Ваша доля добычи: %s.",
    YOU_LOOT_MONEY_GUILD = "Ваша добыча: %s (доля гильдейского банка: %s)",
    YOU_LOOT_MONEY_MOD = "Ваша добыча: %s (+%s)",
    LOOT_MONEY_SPLIT_GUILD = "Ваша доля добычи: %s (доля гильдейского банка: %s).",
    LOOT_MONEY_SPLIT_MOD = "Ваша доля добычи: %s (+%s)",
    GOLD_AMOUNT = "%d |4золотая:золотые:золотых;",
    SILVER_AMOUNT = "%d |4серебряная:серебряные:серебряных;",
    COPPER_AMOUNT = "%d |4медная монета:медные монеты:медных монет;",
  },
  Korean = {
    LOOT_ITEM_SELF = "아이템을 획득했습니다: %s",
    LOOT_ITEM_PUSHED_SELF = "아이템을 획득했습니다: %s",
    YOU_LOOT_MONEY = "아이템을 획득했습니다: %s",
    LOOT_MONEY_SPLIT = "자신의 몫으로 %s|1을;를; 분배받았습니다.",
    SILVER_AMOUNT = "%d 실버",
    COPPER_AMOUNT = "%d 코퍼",
  },
}) do
  standIns.addTexts(language, texts)
end
