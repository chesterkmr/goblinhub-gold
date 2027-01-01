-- A saved session in the gold tracker: whether the tracker shows one, and the parts that only such a session has there.
-- A click in the history brings it back to look at, while the present session goes on counting. So that nobody takes it
-- for that one, the title says what it is, "per hour" stands behind its number, and its place stands where the time of
-- the present one is. Day, length and character stand below the bar. In the place of Start and Reset stands what the
-- present session does meanwhile, and in that of the button for the history the one that leads back. So nothing in the
-- window can change either of the two.
-- Tracker.lua has every way in and out, and draws rows and bar with the same parts as for the present session.

local _, ns = ...
local sizes = ns.sizes

-- Sizes in UI units. The first two grow with the Text Size.
local GAP_BEFORE_PER_HOUR = 6
local PLACE_LOWER = 0.44 -- than the middle of its line, so that the sign of a dungeon does not touch the coins above it
local GAP_ABOVE_STATE = 1 -- between the two lines at the lower left

local MOST_SECONDS = 5 -- that the bar of an older session waits for its rarities

local TITLE, PER_HOUR = "Saved Session", "per hour"
local ONLY_TOTAL = "An older version saved only the total." -- in the place of the bar
local CURRENT, RUNNING, NONE_RUNNING = "Current session", "Running", "No session running"
local STATE = "%s, %s" -- a word and the counted time
local WIDEST_TIME = "000:00:00"

-- tracker: the window. presentTitle: its title without a saved session. historyButton: the one that gives its place to
-- "Back"
-- Returns {
--   entry: the saved session that the tracker shows, nil for the present. Nothing else says which of the two it shows,
--     and only show and leave write it. None of this is saved.
--   loot: what is known of its loot, as ns.readLoot returns it, nil if only its total is known. Read once, so that what
--     the history drops meanwhile stays here.
--   show(entry), leave(): change only what the tracker shows and its form, and draw nothing. leave returns the entry
--     that was there, nil for none.
--   askRarities(redraw): asks the game for the rarities that an older version has not saved of this session, and notes
--     them in loot, never in the entry. Until each is there or refused, for some seconds at most, words stand in the
--     place of the bar. What comes later is for the next click. Call it after show, once all else is drawn.
--     redraw(): draws the bar and calls drawBarRoom. Never runs for a session that is not shown any more.
--   measure(): returns how wide the content has to be for the lower left and "Back". Call it in every state, so that
--     none of them changes the size of the window. Everything else here gets smaller letters if it is too wide.
--   swap(): shows these parts in place of those of the present, or the other way round
--   draw(perHour): writes number, place and facts. perHour: the gold per hour as a text. Call it once the window has
--     its size and the line below the number is shown or hidden.
--   drawBarRoom(): shows the bar or the words in its place. Part of draw.
--   drawPresent(session, time): what the present session does. time: what it has counted, as a text
--   backButton: for its click
-- }
function ns.createSavedView(tracker, presentTitle, historyButton)
  local view = {}
  local content = tracker.content
  local own = CreateFrame("Frame", nil, tracker.body) -- all parts, so that they come and go as one
  own:SetAllPoints(content)
  own:Hide()

  -- Number, place and facts have a frame each, which is as wide as what stands in it and can get smaller as a whole.
  local number = CreateFrame("Frame", nil, own)
  local sum = number:CreateFontString(nil, "ARTWORK", "NumberFontNormalLarge")
  local perHourWord = number:CreateFontString(nil, "ARTWORK", "GoldStacksFontHighlight")
  perHourWord:SetPoint("RIGHT", number, "RIGHT", 0, 0)
  perHourWord:SetText(PER_HOUR)
  local place = CreateFrame("Frame", nil, own)
  local zone = ns.createZone(place)
  local facts = ns.newFacts({}, true)
  local factsLine = facts.create(own)

  local sentence = own:CreateFontString(nil, "ARTWORK", "GoldStacksFontHighlightSmall")
  sentence:SetPoint("CENTER", tracker.barBox, "CENTER", 0, 0)

  local state = own:CreateFontString(nil, "ARTWORK", "GoldStacksFontHighlight")
  local current = own:CreateFontString(nil, "ARTWORK", "GoldStacksFontNormal")
  current:SetPoint("BOTTOMLEFT", state, "TOPLEFT", 0, GAP_ABOVE_STATE)
  current:SetText(CURRENT)

  -- Both are equally large, so a second click by mistake only opens or closes the history.
  local backButton = ns.createButton({ body = own }, { BACK, HISTORY })
  historyButton.words = { HISTORY, BACK }
  backButton:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", 0, 0)
  ns.addTooltip(backButton, function(frame) return ns.hangTooltip(frame, tracker) end, function()
    local session = tracker.session -- the present one
    GameTooltip_SetTitle(GameTooltip, session and "Back to your current session" or "Back to the gold tracker")
    if session then
      GameTooltip_AddNormalLine(GameTooltip,
        session.runningSince and "It has been counting all the time." or "It is paused.")
    end
  end)
  view.backButton = backButton

  local isAsking = false -- whether the game is asked for rarities of this session
  local question = 0 -- goes up whenever one begins or ends, because C_Timer.After cannot be taken back

  local function stopAsking()
    question = question + 1
    if isAsking then
      isAsking = false
      ns.awaitItems(view)
    end
  end

  function view.askRarities(redraw)
    if not view.loot then return end
    question = question + 1
    local thisQuestion = question
    local function finish()
      if question == thisQuestion then
        stopAsking()
        redraw()
      end
    end
    local hasNew, isDone = ns.askRarities(view, view.loot, function(_, isNowDone)
      if isNowDone then
        finish()
      end
    end)
    isAsking = not isDone
    if isAsking then
      C_Timer.After(MOST_SECONDS, finish)
    end
    if hasNew or isAsking then
      redraw()
    end
  end

  local wasSmall -- state.isSmall of the tracker before it showed a saved session, which needs the large form

  function view.show(entry)
    local loot = ns.readLoot(entry)
    stopAsking()
    if not view.entry then
      wasSmall = tracker.state.isSmall
    end
    view.entry, view.loot = entry, loot
    if tracker.state.isSmall then
      tracker.state.isSmall = false
      tracker.sizeButton:Maximize(nil, true) -- only the picture: no callback, no sound
    end
  end

  function view.leave()
    local entry = view.entry
    stopAsking()
    view.entry, view.loot = nil, nil
    -- If it is small by now, the player has just clicked the arrow, which changes its picture by itself.
    if entry and not tracker.state.isSmall then
      tracker.state.isSmall = wasSmall
      if wasSmall then
        tracker.sizeButton:Minimize(nil, true)
      end
    end
    return entry
  end

  function view.measure()
    ns.fitButton(backButton)
    current:SetFontHeight(ns.getNoteHeight())
    local states = {
      NONE_RUNNING, STATE:format(RUNNING, WIDEST_TIME), STATE:format(QUEUED_STATUS_SUSPENDED, WIDEST_TIME),
    }
    return math.max(ns.measureWidest(current, { CURRENT }), ns.measureWidest(state, states)) + sizes.GAP_BEFORE_HISTORY
      + backButton:GetWidth()
  end

  function view.swap()
    local isSaved = view.entry ~= nil
    tracker:SetTitle(isSaved and TITLE or presentTitle)
    own:SetShown(isSaved)
    for _, part in ipairs({ tracker.note, tracker.mainButton, tracker.resetButton, historyButton }) do
      part:SetShown(not isSaved)
    end
    if isSaved then -- these come back with ns.drawNumber
      tracker.number:Hide()
      ns.drawWords(tracker)
      tracker.clockBox:Hide()
    end
  end

  -- Puts the middle of a part there. One that is wider than the content gets smaller with all that is in it.
  -- below: how far below this point of the other frame
  local function fit(part, other, relativePoint, below)
    local scale = math.min(1, content:GetWidth() / part:GetWidth())
    part:SetScale(scale)
    part:SetPoint("CENTER", other, relativePoint, 0, -below / scale) -- an offset counts in the scale of its frame
  end

  function view.draw(perHour)
    local entry, height = view.entry, ns.scale(sizes.NUMBER_TEXT)
    sum:SetFontHeight(height)
    number:SetSize(ns.measureSums(sum, height, { perHour }) + ns.scale(GAP_BEFORE_PER_HOUR)
      + ns.measureWidest(perHourWord, { PER_HOUR }), ns.getNumberHeight())
    sum:SetText(perHour)
    ns.hangSum(sum, height, "LEFT", number, "LEFT", 0, 0)
    local top = sizes.GAP_ABOVE_NUMBER
    -- Without the line "Auction" below it, the number stands in the middle of the room for both.
    local bottom = tracker.secondLine:IsShown() and top + ns.getNumberHeight() or tracker.numberEnd
    fit(number, content, "TOP", (top + bottom) / 2)

    local placeHeight = ns.getTimeHeight()
    place:SetSize(ns.getZoneWidth(zone, entry), placeHeight)
    ns.drawZone(zone, entry, place, 0, placeHeight / 2)
    fit(place, content, "TOP", (tracker.numberEnd + tracker.timeEnd) / 2 + ns.scale(PLACE_LOWER))

    local noteHeight = ns.getNoteHeight()
    facts.measure({ entry })
    facts.draw(factsLine, entry)
    fit(factsLine, tracker.barBox, "BOTTOM", noteHeight / 2)

    view.drawBarRoom()
  end

  function view.drawBarRoom()
    local words = not view.loot and ONLY_TOTAL or isAsking and RETRIEVING_ITEM_INFO or nil
    tracker.barBox:SetShown(words == nil)
    sentence:SetShown(words ~= nil)
    if words then
      local height = ns.getNoteHeight()
      sentence:SetFontHeight(height)
      sentence:SetFontHeight(height * math.min(1, content:GetWidth() / ns.measureWidest(sentence, { words })))
      sentence:SetText(words)
    end
  end

  function view.drawPresent(session, time)
    current:SetShown(session ~= nil)
    state:ClearAllPoints()
    if session then
      state:SetText(STATE:format(session.runningSince and RUNNING or QUEUED_STATUS_SUSPENDED, time))
      state:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", 0, 0)
    else -- in the middle of the height of the buttons
      state:SetText(NONE_RUNNING)
      state:SetPoint("LEFT", content, "BOTTOMLEFT", 0, ns.getButtonHeight() / 2)
    end
  end

  return view
end
